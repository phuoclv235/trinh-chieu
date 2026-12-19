import AVFoundation
import CoreGraphics
import CoreModel
import CoreVideo
import CorruptCorpus
import Darwin
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import os

@testable import MediaImport

/// Chạy `body` ở nền; trả `nil` khi quá `seconds` giây (việc vẫn chạy tiếp ở nền, nhưng test không bị treo theo).
func withinDeadline<T: Sendable>(_ seconds: Double, _ body: @escaping @Sendable () async -> T) async -> T? {
    await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
        let done = OSAllocatedUnfairLock(initialState: false)
        let finish: @Sendable (T?) -> Void = { value in
            let first = done.withLock { finished -> Bool in
                if finished { return false }
                finished = true
                return true
            }
            if first { continuation.resume(returning: value) }
        }
        Task.detached { finish(await body()) }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { finish(nil) }
    }
}

/// Số luồng của tiến trình, để thấy bộ đọc có để lại luồng treo không.
func processThreadCount() -> Int? {
    var info = proc_taskinfo()
    let size = Int32(MemoryLayout<proc_taskinfo>.size)
    guard proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
    return Int(info.pti_threadnum)
}

/// Tệp mẫu hợp lệ do test tự tạo (không thêm tệp media vào kho), làm gốc cho bộ tệp hỏng.
enum CorruptMediaSamples {
    static func png(width: Int = 640, height: Int = 360) throws -> Data {
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.1, green: 0.3, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// Video H.264 1 giây, 160 x 90, 10 khung mỗi giây.
    static func movie(in directory: URL) async throws -> Data {
        let url = directory.appendingPathComponent("mau-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 90])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 160,
                kCVPixelBufferHeightKey as String: 90,
            ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        for index in 0..<10 {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
            }
            var buffer: CVPixelBuffer?
            if let pool = adaptor.pixelBufferPool {
                CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
            }
            let frame = try #require(buffer)
            CVPixelBufferLockBaseAddress(frame, [])
            if let base = CVPixelBufferGetBaseAddress(frame) {
                memset(base, Int32(index * 25), CVPixelBufferGetDataSize(frame))
            }
            CVPixelBufferUnlockBaseAddress(frame, [])
            guard adaptor.append(frame, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 10)) else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        return try Data(contentsOf: url)
    }

    /// WAV PCM 0,1 giây im lặng.
    static func wav() -> Data {
        let bytes: UInt32 = 48_000 * 4 / 10
        var data = SyntheticHeaders.wavHeader(dataBytes: bytes)
        data.append(Data(count: Int(bytes) - min(Int(bytes), 64)))
        return data
    }

    static func pdf(in directory: URL) throws -> Data {
        let url = directory.appendingPathComponent("mau-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try makePDF(at: url, pages: 2)
        return try Data(contentsOf: url)
    }

    /// Ghi mọi biến thể hỏng của `sample` ra `directory` với đuôi `fileExtension` (biến thể định dạng lạ cũng mang
    /// đuôi này: đúng trường hợp "tệp đổi đuôi"), cộng các đường dẫn khó trên hệ thống tệp.
    static func corpus(of sample: Data, fileExtension: String, in directory: URL) throws -> [(String, URL)] {
        var result: [(String, URL)] = []
        for variant in CorruptCorpus.all(for: sample, kind: .binary) {
            let url = directory.appendingPathComponent("\(variant.name).\(fileExtension)")
            try variant.data.write(to: url)
            result.append((variant.name, url))
        }
        let odd = directory.appendingPathComponent("la", isDirectory: true)
        try FileManager.default.createDirectory(at: odd, withIntermediateDirectories: true)
        let oddities = try CorruptCorpus.writeFileSystemOddities(in: odd, fileExtension: fileExtension, content: sample)
        result += oddities.map { ($0.name, $0.url) }
        return result
    }
}

/// TR.6 PR 1b: bộ tệp hỏng qua `MediaProbe` và `PDFImporter`. Hợp đồng: trả kết quả hoặc lỗi có kiểu trong 5 giây
/// mỗi tệp (nhân `TRINHCHIEU_TIME_FACTOR` dưới Thread Sanitizer), không sập, không treo.
/// Trần bộ nhớ đo đỉnh của cả tiến trình: `scripts/check.sh` chạy suite này ở bước riêng `--no-parallel` (tên bắt đầu
/// bằng `CorruptMedia` để bước đó lọc được); đổi tên thì sửa cả bộ lọc ở đó (CI-36).
@Suite("TR.6: media hỏng ở bộ nhập", .timeLimit(.minutes(5)))
struct CorruptMediaImportTests {
    static var budget: Double { CorpusBudget.mediaFileSeconds * CorpusBudget.timeFactor }

    /// Đọc thông tin và tạo ảnh thu nhỏ cho từng tệp; trả tên các tệp quá hạn.
    func probeAll(_ files: [(String, URL)], kind: MediaKind, scratch: URL) async -> [String] {
        var late: [String] = []
        for (name, url) in files {
            let thumbnail = scratch.appendingPathComponent("thu-nho-\(name).jpg")
            let stopwatch = CorpusBudget.Stopwatch()
            let outcome = await withinDeadline(Self.budget) { () -> (MediaProbeResult, Bool) in
                let result = await MediaProbe.probe(url: url, kind: kind)
                let made = await MediaProbe.makeThumbnail(for: url, kind: kind, to: thumbnail)
                return (result, made)
            }
            let measurement = stopwatch.stop()
            guard let outcome else {
                late.append(name)
                continue
            }
            let (result, made) = outcome
            // Hạn thời gian do `withinDeadline` giữ; ở đây chỉ kiểm bộ nhớ. Đồng hồ bấm đo cả lúc máy CI dừng mọi
            // luồng (đã gặp 10 giây cùng lúc ở hai test), nên không dùng làm ngưỡng.
            #expect(measurement.peakGrowthBytes <= CorpusBudget.memoryGrowthBytes, "\(name): \(measurement)")
            if let size = result.pixelSize {
                #expect(size.width >= 0 && size.height >= 0, "\(name)")
            }
            if let duration = result.duration {
                #expect(duration.isFinite && duration > 0, "\(name)")
            }
            if made, let source = CGImageSourceCreateWithURL(thumbnail as CFURL, nil),
                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                let width = properties[kCGImagePropertyPixelWidth] as? Int,
                let height = properties[kCGImagePropertyPixelHeight] as? Int
            {
                #expect(max(width, height) <= MediaProbe.thumbnailMaxPixelSize, "\(name)")
            }
        }
        return late
    }

    @Test("Ảnh hỏng, cụt, đổi đuôi, phần đầu 60.000 x 60.000: đọc thông tin và ảnh thu nhỏ đều xong đúng hạn")
    func images() async throws {
        let dir = try TemporaryDirectory()
        let files = try CorruptMediaSamples.corpus(of: CorruptMediaSamples.png(), fileExtension: "png", in: dir.url)
        let late = await probeAll(files, kind: .image, scratch: dir.url)
        #expect(late.isEmpty, "Quá hạn: \(late)")
        // Tệp thiếu, liên kết gãy, thư mục: không đọc được.
        for (name, url) in files where ["thieu", "lien-ket-gay", "lien-ket-vong", "thu-muc", "rong"].contains(name) {
            #expect(!(await MediaProbe.probe(url: url, kind: .image)).playable, "\(name)")
        }
    }

    @Test("Video hỏng, cụt, đổi đuôi, khai báo dài 10^9 giây: đọc thông tin và ảnh thu nhỏ đều xong đúng hạn")
    func videos() async throws {
        let dir = try TemporaryDirectory()
        let sample = try await CorruptMediaSamples.movie(in: dir.url)
        let files = try CorruptMediaSamples.corpus(of: sample, fileExtension: "mov", in: dir.url)
        let late = await probeAll(files, kind: .video, scratch: dir.url)
        #expect(late.isEmpty, "Quá hạn: \(late)")
        for (name, url) in files where ["thieu", "lien-ket-gay", "lien-ket-vong", "thu-muc", "rong"].contains(name) {
            #expect(!(await MediaProbe.probe(url: url, kind: .video)).playable, "\(name)")
        }
    }

    @Test("Âm thanh hỏng, cụt, khai báo 4 GB: đọc thông tin xong đúng hạn, không có ảnh thu nhỏ")
    func audio() async throws {
        let dir = try TemporaryDirectory()
        let files = try CorruptMediaSamples.corpus(of: CorruptMediaSamples.wav(), fileExtension: "wav", in: dir.url)
        let late = await probeAll(files, kind: .audio, scratch: dir.url)
        #expect(late.isEmpty, "Quá hạn: \(late)")
    }

    @Test("PDF hỏng, cụt, đổi đuôi: dựng trang trả lỗi có kiểu hoặc ảnh hợp lệ, đúng hạn")
    func pdfs() async throws {
        let dir = try TemporaryDirectory()
        let files = try CorruptMediaSamples.corpus(
            of: CorruptMediaSamples.pdf(in: dir.url), fileExtension: "pdf", in: dir.url)
        var late: [String] = []
        for (name, url) in files {
            let pages = dir.url.appendingPathComponent("trang-\(name)", isDirectory: true)
            let outcome = await withinDeadline(Self.budget) { () -> Result<[URL], any Error> in
                Result { try PDFImporter().renderPages(of: url, into: pages) }
            }
            switch outcome {
            case nil:
                late.append(name)
            case .success(let outputs)?:
                for output in outputs {
                    #expect(FileManager.default.fileExists(atPath: output.path), "\(name)")
                }
            case .failure(let error)?:
                #expect(error is PDFImportError || error is CocoaError, "\(name): \(error)")
            }
        }
        #expect(late.isEmpty, "Quá hạn: \(late)")
    }

    @Test("Đọc cả bộ video hỏng hai lần: không để lại luồng treo")
    func noLeftoverThreads() async throws {
        let dir = try TemporaryDirectory()
        let sample = try await CorruptMediaSamples.movie(in: dir.url)
        let files = try CorruptMediaSamples.corpus(of: sample, fileExtension: "mov", in: dir.url)
        // Lượt đầu làm nóng: AVFoundation tạo sẵn các luồng dùng chung của nó một lần.
        _ = await probeAll(files, kind: .video, scratch: dir.url)
        let before = try #require(processThreadCount())
        _ = await probeAll(files, kind: .video, scratch: dir.url)
        // Các luồng của hàng đợi hệ thống tự thu sau vài giây rảnh; chờ tối đa 10 giây cho số luồng lắng xuống.
        var after = processThreadCount() ?? before
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(10))
        while after > before + 4, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(200))
            after = processThreadCount() ?? after
        }
        FileHandle.standardError.write(Data("TR.6 số luồng: trước \(before), sau \(after)\n".utf8))
        // Các test khác chạy song song cũng tạo luồng, nên chỉ chặn trường hợp rõ ràng: mỗi tệp để lại một luồng.
        #expect(after < before + files.count, "trước \(before), sau \(after), \(files.count) tệp")
    }
}
