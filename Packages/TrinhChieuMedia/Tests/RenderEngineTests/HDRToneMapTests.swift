import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import Metal
import QuartzCore
import Testing
import VideoToolbox

@testable import RenderEngine

/// Video HDR lên LED phải chuyển tông về SDR Rec.709 (dò lỗi 25/12, M10). Test dựng một clip HEVC 10 bit HLG
/// (BT.2020) gồm các dải xám, màu da và đỏ bão hoà, đọc khung qua `AVPlayerItemVideoOutput` với thiết lập của
/// ``VideoPlayerPool/outputSettings(size:)``, rồi vẽ qua bộ vẽ với cờ nâng tông HLG như lên LED. In giá trị điểm ảnh
/// để đối chiếu trên Mac.
@Suite("Video HDR chuyển tông về SDR Rec.709", .serialized)
struct HDRToneMapTests {
    private static let width = 320
    private static let height = 180

    struct Pixel: CustomStringConvertible {
        let red: Int
        let green: Int
        let blue: Int
        var description: String { "(\(red), \(green), \(blue))" }
    }

    @Test("Thiết lập đầu ra đặt màu Rec.709 và tắt màu rộng; cỡ giải mã đi theo")
    func settingsAskRec709() throws {
        let settings = VideoPlayerPool.outputSettings(size: CGSize(width: 640, height: 360))
        let color = try #require(settings[AVVideoColorPropertiesKey] as? [String: String])
        #expect(color[AVVideoColorPrimariesKey] == AVVideoColorPrimaries_ITU_R_709_2)
        #expect(color[AVVideoTransferFunctionKey] == AVVideoTransferFunction_ITU_R_709_2)
        #expect(color[AVVideoYCbCrMatrixKey] == AVVideoYCbCrMatrix_ITU_R_709_2)
        #expect(settings[AVVideoAllowWideColorKey] as? Bool == false)
        #expect(settings[kCVPixelBufferWidthKey as String] as? Int == 640)
        #expect(VideoPlayerPool.outputSettings(size: nil)[kCVPixelBufferWidthKey as String] == nil)
    }

    @Test("Clip HLG qua bộ vẽ: trắng tham chiếu lên gần trắng SDR, các mức sáng hơn vẫn tách nhau, màu không bạc")
    @MainActor
    func hlgClipIsToneMapped() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hlg-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        guard try await Self.writeHLGClip(to: url, bands: Self.measureBands) else {
            // Máy không có bộ mã HEVC 10 bit: không đo được, không tính là lỗi.
            print("HDR M10: máy không ghi được HEVC 10 bit HLG, bỏ qua phép đo")
            return
        }
        #expect(await VideoPlayerPool.isHLG(url))
        let gpu = try GPUContext()
        let compositor = try Compositor(gpu: gpu)
        let buffer = try #require(await Self.frame(of: url, settings: VideoPlayerPool.outputSettings(size: nil)))
        let decoded = Self.bandPixels(bgra: buffer)
        let texture = try #require(Self.texture(of: buffer, gpu: gpu))
        let drawn = try #require(
            Self.composite(texture.texture, gpu: gpu, compositor: compositor, mask: LayerCompositor.lifted(nil)))
        let bands = Self.bandPixels(bytes: drawn.bytes, width: texture.texture.width, height: texture.texture.height)
        print(
            "HDR M10: giải mã \(zip(Self.measureNames, decoded).map { "\($0) \($1)" }.joined(separator: ", "))")
        print("HDR M10: lên LED \(zip(Self.measureNames, bands).map { "\($0) \($1)" }.joined(separator: ", "))")
        let white = bands[2]
        // Trắng tham chiếu HLG là trắng của SDR: mỗi kênh gần 255. Đọc thẳng giá trị HDR thì khoảng 191 (75%),
        // AVFoundation một mình cho 154.
        #expect(min(white.red, white.green, white.blue) >= 205, "trắng \(white), giải mã \(decoded[2])")
        // Trắng vẫn trung tính.
        #expect(abs(white.red - white.blue) <= 12, "trắng \(white)")
        // Dải xám tăng dần, các mức sáng hơn trắng tham chiếu (85%, 95%, 100%) không dính thành một màu trắng.
        let grays = bands[0...5].map(\.green)
        for (lower, upper) in zip(grays, grays.dropFirst()) {
            #expect(upper - lower >= 4, "dải xám \(grays)")
        }
        // Đỏ vẫn là đỏ rõ (không bạc thành hồng xám); da giữ thứ tự đỏ > lục > lam.
        let red = bands[7]
        #expect(red.red - max(red.green, red.blue) >= 120, "đỏ \(red)")
        let skin = bands[6]
        #expect(skin.red > skin.green && skin.green > skin.blue, "da \(skin)")
    }

    @Test("Video SDR (cờ nâng tông tắt) vẽ ra y như trước: không đổi một điểm ảnh nào")
    @MainActor
    func sdrDrawUnchanged() throws {
        let gpu = try GPUContext()
        let compositor = try Compositor(gpu: gpu)
        let source = try #require(Self.gradient(gpu: gpu))
        let everywhere = MaskParams(rect: CGRect(x: -1e6, y: -1e6, width: 2e6, height: 2e6), radius: 0, opacity: 1)
        let plain = try #require(Self.composite(source.texture, gpu: gpu, compositor: compositor, mask: nil))
        let masked = try #require(Self.composite(source.texture, gpu: gpu, compositor: compositor, mask: everywhere))
        let lifted = try #require(
            Self.composite(source.texture, gpu: gpu, compositor: compositor, mask: LayerCompositor.lifted(nil)))
        #expect(plain.bytes == source.bytes, "vẽ không mặt nạ lệch \(Self.maxDifference(plain.bytes, source.bytes))")
        #expect(masked.bytes == source.bytes, "vẽ có mặt nạ lệch \(Self.maxDifference(masked.bytes, source.bytes))")
        // Cờ bật thì có đổi (để chắc phép so ở trên không so hai thứ cùng hỏng).
        #expect(lifted.bytes != source.bytes)
        #expect(LayerCompositor.lifted(nil).lift == 1)
        #expect(everywhere.lift == 0)
    }

    @Test("Shader nâng tông khớp bản Swift; đường cong liền, tăng dần, giữ đen và đỉnh")
    @MainActor
    func liftMatchesSwift() throws {
        #expect(HLGLift.apply(0) == 0)
        #expect(abs(HLGLift.apply(1) - 1) < 1e-9)
        #expect(HLGLift.apply(154.0 / 255) * 255 >= 205)
        var previous = -1.0
        for code in 0...255 {
            let value = HLGLift.apply(Double(code) / 255)
            #expect(value > previous || code == 0, "mã \(code)")
            previous = value
        }
        let gpu = try GPUContext()
        let compositor = try Compositor(gpu: gpu)
        let source = try #require(Self.gradient(gpu: gpu))
        let lifted = try #require(
            Self.composite(source.texture, gpu: gpu, compositor: compositor, mask: LayerCompositor.lifted(nil)))
        var worst = 0
        for index in stride(from: 0, to: source.bytes.count, by: 4) {
            for channel in 0..<3 {
                let expected = Int((HLGLift.apply(Double(source.bytes[index + channel]) / 255) * 255).rounded())
                worst = max(worst, abs(Int(lifted.bytes[index + channel]) - expected))
            }
        }
        #expect(worst <= 2, "lệch lớn nhất \(worst)")
    }

    @Test("Thời gian GPU một khung 4K qua shader nâng tông (in số, không chấm đạt)")
    @MainActor
    func liftCost4K() throws {
        let gpu = try GPUContext()
        let compositor = try Compositor(gpu: gpu)
        let source = try #require(Self.gradient(gpu: gpu, width: 3840, height: 2160))
        func median(_ mask: MaskParams?) -> (median: Double, p95: Double) {
            var times: [Double] = []
            for _ in 0..<40 {
                if let run = Self.composite(source.texture, gpu: gpu, compositor: compositor, mask: mask, read: false) {
                    times.append(run.gpuMilliseconds)
                }
            }
            let warm = times.dropFirst(5).sorted()
            guard !warm.isEmpty else { return (0, 0) }
            return (warm[warm.count / 2], warm[Int(Double(warm.count - 1) * 0.95)])
        }
        let off = median(nil)
        let on = median(LayerCompositor.lifted(nil))
        print(
            "HDR M10: GPU 4K vẽ thường trung vị \(String(format: "%.3f", off.median)) ms p95 \(String(format: "%.3f", off.p95)) ms; "
                + "nâng tông trung vị \(String(format: "%.3f", on.median)) ms p95 \(String(format: "%.3f", on.p95)) ms")
    }

    @Test("Nhận HLG theo hàm truyền của track hình; Rec.709 và PQ không nâng tông")
    func detectsHLG() throws {
        func description(_ transfer: CFString) throws -> CMFormatDescription {
            var description: CMFormatDescription?
            let extensions =
                [kCMFormatDescriptionExtension_TransferFunction as String: transfer as String] as CFDictionary
            CMVideoFormatDescriptionCreate(
                allocator: nil, codecType: kCMVideoCodecType_HEVC, width: 64, height: 64, extensions: extensions,
                formatDescriptionOut: &description)
            return try #require(description)
        }
        let hlg = try description(kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG)
        let rec709 = try description(kCMFormatDescriptionTransferFunction_ITU_R_709_2)
        let pq = try description(kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ)
        #expect(VideoPlayerPool.isHLG(hlg))
        #expect(!VideoPlayerPool.isHLG(rec709))
        #expect(!VideoPlayerPool.isHLG(pq))
    }

    /// Dải đo: xám HLG 25%, 50%, 75% (trắng tham chiếu), 85%, 95%, 100%, một màu da và đỏ bão hoà, mỗi dải 1/8 bề ngang.
    static let measureBands: [Band] = [
        .gray(0.25), .gray(0.5), .gray(0.75), .gray(0.85), .gray(0.95), .gray(1.0),
        .rgb(0.62, 0.47, 0.40), .rgb(0.75, 0, 0),
    ]
    static let measureNames = ["xám 25%", "xám 50%", "trắng 75%", "85%", "95%", "100%", "da", "đỏ"]

    private static func bandPixels(bgra buffer: CVPixelBuffer) -> [Pixel] {
        let count = measureBands.count
        return (0..<count).map { pixel(buffer, x: Double(2 * $0 + 1) / Double(2 * count)) }
    }

    // MARK: - Vẽ qua bộ vẽ

    /// Texture BGRA (có giữ đệm) từ đệm điểm ảnh của AVFoundation.
    static func texture(of buffer: CVPixelBuffer, gpu: GPUContext) -> (texture: any MTLTexture, retain: CVMetalTexture)?
    {
        var texture: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, gpu.textureCache, buffer, nil, .bgra8Unorm, CVPixelBufferGetWidth(buffer),
            CVPixelBufferGetHeight(buffer), 0, &texture)
        guard let texture, let metal = CVMetalTextureGetTexture(texture) else { return nil }
        return (metal, texture)
    }

    /// Texture BGRA mỗi kênh chạy qua đủ 256 mức (lam ngược chiều), kèm byte gốc.
    static func gradient(gpu: GPUContext, width: Int = 256, height: Int = 4) -> (
        texture: any MTLTexture, bytes: [UInt8]
    )? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderRead]
        guard let texture = gpu.device.makeTexture(descriptor: descriptor) else { return nil }
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                let code = UInt8((x * 256 / width) % 256)
                bytes[index] = 255 - code
                bytes[index + 1] = code
                bytes[index + 2] = UInt8((Int(code) + y * 61) % 256)
            }
        }
        texture.replace(
            region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4)
        return (texture, bytes)
    }

    /// Vẽ `texture` phủ kín một đích BGRA cùng cỡ qua ``Compositor/drawQuad(_:texture:rect:targetSize:fit:opacity:mask:)``
    /// (như LayerCompositor vẽ khung video), chờ GPU xong, đọc lại byte BGRA và thời gian GPU.
    static func composite(
        _ texture: any MTLTexture, gpu: GPUContext, compositor: Compositor, mask: MaskParams?, read: Bool = true
    ) -> (bytes: [UInt8], gpuMilliseconds: Double)? {
        let width = texture.width
        let height = texture.height
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let target = gpu.device.makeTexture(descriptor: descriptor),
            let commands = gpu.commandQueue.makeCommandBuffer()
        else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        let size = CGSize(width: width, height: height)
        compositor.drawQuad(
            encoder, texture: texture, rect: CGRect(origin: .zero, size: size), targetSize: size, mask: mask)
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        let milliseconds = (commands.gpuEndTime - commands.gpuStartTime) * 1000
        guard read else { return ([], milliseconds) }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return (bytes, milliseconds)
    }

    /// Điểm giữa mỗi dải đo ở hàng giữa của byte BGRA.
    static func bandPixels(bytes: [UInt8], width: Int, height: Int) -> [Pixel] {
        let count = measureBands.count
        return (0..<count).map { band in
            let x = (width * (2 * band + 1)) / (2 * count)
            let index = ((height / 2) * width + x) * 4
            return Pixel(red: Int(bytes[index + 2]), green: Int(bytes[index + 1]), blue: Int(bytes[index]))
        }
    }

    static func maxDifference(_ a: [UInt8], _ b: [UInt8]) -> Int {
        zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 0
    }

    // MARK: - Dựng clip

    private static func writeHLGClip(to url: URL, bands: [Band]) async throws -> Bool {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let hlg: [String: String] = [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
        ]
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: hlg,
            AVVideoCompressionPropertiesKey: [
                kVTCompressionPropertyKey_ProfileLevel as String: kVTProfileLevel_HEVC_Main10_AutoLevel as String
            ],
        ]
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else { return false }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let format = kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: format,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ])
        guard writer.canAdd(input) else { return false }
        writer.add(input)
        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)
        for index in 0..<10 {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
            }
            let frame = try #require(
                makeFrame(adaptor.pixelBufferPool, format: format, width: width, height: height, bands: bands))
            guard adaptor.append(frame, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 10)) else {
                return false
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        return writer.status == .completed
    }

    /// Một dải màu theo tín hiệu HLG BT.2020 (R', G', B' từ 0 tới 1).
    enum Band {
        case gray(Double)
        case rgb(Double, Double, Double)

        /// Mã Y, Cb, Cr 10 bit dải hẹp theo ma trận BT.2020. Trắng tham chiếu HLG (75%): Y 721, Cb = Cr = 512.
        var codes: (y: UInt16, cb: UInt16, cr: UInt16) {
            let (r, g, b): (Double, Double, Double)
            switch self {
            case .gray(let v): (r, g, b) = (v, v, v)
            case .rgb(let rr, let gg, let bb): (r, g, b) = (rr, gg, bb)
            }
            let y = 0.2627 * r + 0.6780 * g + 0.0593 * b
            let cb = (b - y) / 1.8814
            let cr = (r - y) / 1.4746
            func code(_ value: Double) -> UInt16 { UInt16(min(1023, max(0, value.rounded()))) }
            return (code(64 + y * 876), code(512 + cb * 896), code(512 + cr * 896))
        }
    }

    /// Khung 10 bit 4:2:0 (giá trị ở 10 bit cao của mỗi mẫu 16 bit), các dải dọc đều nhau theo `bands`, kèm thẻ màu
    /// BT.2020 HLG.
    static func makeFrame(
        _ pool: CVPixelBufferPool?, format: OSType, width: Int, height: Int, bands: [Band]
    ) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
        } else {
            let attributes: [String: Any] = [
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ]
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, format, attributes as CFDictionary, &buffer)
        }
        guard let buffer, !bands.isEmpty else { return nil }
        CVBufferSetAttachment(
            buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_2020, .shouldPropagate)
        CVBufferSetAttachment(
            buffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_2100_HLG, .shouldPropagate)
        CVBufferSetAttachment(
            buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_2020, .shouldPropagate)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let codes = bands.map(\.codes)
        if let luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) {
            let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
            let planeWidth = CVPixelBufferGetWidthOfPlane(buffer, 0)
            for y in 0..<CVPixelBufferGetHeightOfPlane(buffer, 0) {
                let line = luma.advanced(by: y * row).assumingMemoryBound(to: UInt16.self)
                for x in 0..<planeWidth {
                    line[x] = codes[min(codes.count - 1, x * codes.count / planeWidth)].y << 6
                }
            }
        }
        if let chroma = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) {
            let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
            let chromaWidth = CVPixelBufferGetWidthOfPlane(buffer, 1)
            for y in 0..<CVPixelBufferGetHeightOfPlane(buffer, 1) {
                let line = chroma.advanced(by: y * row).assumingMemoryBound(to: UInt16.self)
                for x in 0..<chromaWidth {
                    let code = codes[min(codes.count - 1, x * codes.count / chromaWidth)]
                    line[x * 2] = code.cb << 6
                    line[x * 2 + 1] = code.cr << 6
                }
            }
        }
        return buffer
    }

    // MARK: - Đọc khung

    /// Một khung phát qua `AVPlayerItemVideoOutput` với `settings`.
    @MainActor
    private static func frame(of url: URL, settings: [String: any Sendable]) async -> CVPixelBuffer? {
        let item = AVPlayerItem(url: url)
        let output = AVPlayerItemVideoOutput(outputSettings: settings)
        item.add(output)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.play()
        defer { player.pause() }
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if item.status == .readyToPlay,
                let buffer = output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil)
            {
                return buffer
            }
            if item.status == .failed { return nil }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }

    private static func pixel(_ buffer: CVPixelBuffer, x fraction: Double) -> Pixel {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return Pixel(red: -1, green: -1, blue: -1) }
        let x = Int(Double(CVPixelBufferGetWidth(buffer)) * fraction)
        let y = CVPixelBufferGetHeight(buffer) / 2
        let p = base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer) + x * 4).assumingMemoryBound(to: UInt8.self)
        return Pixel(red: Int(p[2]), green: Int(p[1]), blue: Int(p[0]))
    }
}
