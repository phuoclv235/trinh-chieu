import CoreGraphics
import CoreModel
import CorruptCorpus
import Foundation
import Testing
import os

@testable import RenderEngine

/// Chạy `body` ở nền; trả `nil` khi quá `seconds` giây (việc vẫn chạy tiếp ở nền, nhưng test không bị treo theo).
private func withinDeadline<T: Sendable>(_ seconds: Double, _ body: @escaping @Sendable () async -> T) async -> T? {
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

/// Bộ tệp hỏng cho lõi dựng hình: ảnh PNG và video mẫu do test tự tạo, mọi biến thể ghi vào một thư mục tạm.
private final class CorruptRenderCorpus: Sendable {
    let directory: URL
    let images: [(name: String, url: URL)]
    let videos: [(name: String, url: URL)]
    let goodVideo: URL

    init() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TR6-render-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let png = directory.appendingPathComponent("mau.png")
        try PNG.write(
            PNG.makeSplitImage(width: 640, height: 360, left: SceneKit.red, right: SceneKit.blue), to: png)
        // Dùng chung tệp video mẫu của `TestVideo` (tạo một lần cho cả tiến trình): bộ mã hoá H.264 của máy ảo CI
        // từ chối nhiều phiên ghi cùng lúc (lỗi -12905 dưới Thread Sanitizer khi ba test cùng tạo video).
        let sharedLocator = try await TestVideo.locator()
        let shared = try #require(sharedLocator.url(for: TestVideo.id))
        goodVideo = directory.appendingPathComponent("mau.mov")
        try FileManager.default.copyItem(at: shared, to: goodVideo)
        images = try Self.write(Data(contentsOf: png), fileExtension: "png", into: directory)
        videos = try Self.write(Data(contentsOf: goodVideo), fileExtension: "mov", into: directory)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private static func write(
        _ sample: Data, fileExtension: String, into root: URL
    ) throws -> [(name: String, url: URL)] {
        let directory = root.appendingPathComponent(fileExtension, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var result: [(name: String, url: URL)] = []
        for variant in CorruptCorpus.all(for: sample, kind: .binary) {
            let url = directory.appendingPathComponent("\(variant.name).\(fileExtension)")
            try variant.data.write(to: url)
            result.append((name: variant.name, url: url))
        }
        let odd = directory.appendingPathComponent("la", isDirectory: true)
        try FileManager.default.createDirectory(at: odd, withIntermediateDirectories: true)
        let oddities = try CorruptCorpus.writeFileSystemOddities(in: odd, fileExtension: fileExtension, content: sample)
        return result + oddities.map { (name: $0.name, url: $0.url) }
    }

    func mediaID(_ prefix: String, _ name: String) -> MediaID { MediaID("\(prefix)-\(name)") }

    var locator: DictionaryMediaLocator {
        var urls: [MediaID: URL] = [:]
        for (name, url) in images { urls[mediaID("anh", name)] = url }
        for (name, url) in videos { urls[mediaID("video", name)] = url }
        urls[mediaID("video", "tot")] = goodVideo
        return DictionaryMediaLocator(urls: urls)
    }
}

/// TR.6 PR 1b: bộ tệp hỏng qua đường giải mã ảnh và video của lõi dựng hình. Hợp đồng (`plans/do-ben/README.md`
/// mục 5): lỗi của một tệp chỉ làm hỏng phần tử của nó, các lớp khác vẫn vẽ, xong trong 5 giây mỗi tệp, không sập.
/// Trần bộ nhớ đo đỉnh của cả tiến trình: `scripts/check.sh` chạy suite này ở bước riêng `--no-parallel` (tên bắt đầu
/// bằng `CorruptMedia` để bước đó lọc được); đổi tên thì sửa cả bộ lọc ở đó (CI-36).
@Suite("TR.6: media hỏng ở lõi dựng hình", .timeLimit(.minutes(5)))
struct CorruptMediaRenderTests {
    static var budget: Double { CorpusBudget.mediaFileSeconds * CorpusBudget.timeFactor }

    @Test("ImageLoader: ảnh hỏng, cụt, đổi đuôi, khai báo 60.000 x 60.000 trả nil hoặc ảnh không lớn hơn khung")
    func imageLoader() async throws {
        let corpus = try await CorruptRenderCorpus()
        var late: [String] = []
        for (name, url) in corpus.images {
            let stopwatch = CorpusBudget.Stopwatch()
            let outcome = await withinDeadline(Self.budget) { () -> (width: Int, height: Int)? in
                ImageLoader.load(url: url, frame: CGSize(width: 1920, height: 1080), fit: .fill)
                    .map { (width: $0.width, height: $0.height) }
            }
            let measurement = stopwatch.stop()
            guard let outcome else {
                late.append(name)
                continue
            }
            // Hạn thời gian do `withinDeadline` giữ; ở đây chỉ kiểm bộ nhớ. Đồng hồ bấm đo cả lúc máy CI dừng mọi
            // luồng (đã gặp 10 giây cùng lúc ở hai test), nên không dùng làm ngưỡng.
            #expect(measurement.peakGrowthBytes <= CorpusBudget.memoryGrowthBytes, "\(name): \(measurement)")
            if let size = outcome {
                #expect(size.width >= 1 && size.height >= 1, "\(name)")
                #expect(max(size.width, size.height) <= 1920, "\(name): \(size)")
            }
        }
        #expect(late.isEmpty, "Quá hạn: \(late)")
    }

    @Test("Dựng cảnh có ảnh hoặc video hỏng: chữ vẫn vẽ, xong đúng hạn", .enabled(if: hasMetal))
    func offscreenScenes() async throws {
        let corpus = try await CorruptRenderCorpus()
        let locator = corpus.locator
        let cases =
            corpus.images.map { (name: "anh-\($0.name)", item: Self.imageItem(corpus.mediaID("anh", $0.name))) }
            + corpus.videos.map { (name: "video-\($0.name)", item: Self.videoItem(corpus.mediaID("video", $0.name))) }
        var late: [String] = []
        for (name, item) in cases {
            let scene = SceneKit.scene([
                SceneKit.background(SceneKit.navy, id: 1),
                RenderLayer(kind: .slide, contentID: SceneKit.id(2), items: [item]),
                SceneKit.text("Ha-lê-lu-gia", id: 100),
            ])
            let outcome = await withinDeadline(Self.budget) { () -> Result<Bool, any Error> in
                do {
                    let image = try await RenderEngine.renderOffscreen(
                        scene, size: PixelSize(width: 480, height: 270), at: 0.5, mediaLocator: locator)
                    // Chữ trắng vẫn có trên khung, dù phần tử hỏng không vẽ hoặc vẽ một phần.
                    return .success(PixelImage(image).inkBounds(background: SceneKit.navy) != nil)
                } catch {
                    return .failure(error)
                }
            }
            switch outcome {
            case nil:
                late.append(name)
            case .success(let hasText)?:
                #expect(hasText, "\(name)")
            case .failure(let error)?:
                Issue.record("\(name): dựng cảnh ném lỗi \(error)")
            }
        }
        #expect(late.isEmpty, "Quá hạn: \(late)")
    }

    @Test(
        "VideoPlayerPool: video hỏng báo hỏng trong thời hạn mở, không sập; video tốt cùng lúc không bị ảnh hưởng",
        .enabled(if: hasMetal))
    @MainActor
    func livePool() async throws {
        let corpus = try await CorruptRenderCorpus()
        let health = SourceHealth()
        let gpu = try GPUContext()
        // Thời hạn mở 2 giây cho test nhanh; mặc định 5 giây.
        let openTimeout: TimeInterval = 2
        let pool = VideoPlayerPool(gpu: gpu, mediaLocator: corpus.locator, health: health, openTimeout: openTimeout)
        defer { pool.invalidate() }
        let consumer = VideoConsumer(role: .program, audible: false)
        var refs: [String: VideoRef] = [:]
        for (index, (name, _)) in corpus.videos.enumerated() {
            refs[name] = Self.videoRef(corpus.mediaID("video", name), playback: 1_000 + index)
        }
        let good = Self.videoRef(corpus.mediaID("video", "tot"), playback: 999)
        var states: [String: VideoAvailability] = [:]
        var goodState = VideoAvailability.pending
        let frame = CGSize(width: 320, height: 180)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(openTimeout + Self.budget))
        while clock.now < deadline {
            for (name, ref) in refs where states[name] != .failed {
                states[name] = pool.availability(of: ref, for: consumer, frame: frame, fit: .fill)
            }
            if goodState != .ready {
                goodState = pool.availability(of: good, for: consumer, frame: frame, fit: .fill)
            }
            let settled = refs.keys.allSatisfy { states[$0] != .pending }
            if settled, goodState == .ready { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let failed = states.filter { $0.value == .failed }.keys.sorted()
        let pending = states.filter { $0.value == .pending }.keys.sorted()
        FileHandle.standardError.write(
            Data("TR.6 VideoPlayerPool: hỏng \(failed); vẫn chờ \(pending); video tốt \(goodState)\n".utf8))
        #expect(goodState == .ready)
        // Không biến thể nào chờ mãi: hoặc phát được, hoặc báo hỏng (tệp không có thì ngay, còn lại khi hết hạn mở).
        #expect(pending.isEmpty, "Vẫn chờ: \(pending)")
        for name in ["thieu", "lien-ket-gay", "lien-ket-vong", "rong", "chi-rac", "van-ban"] {
            #expect(states[name] == .failed, "\(name): \(String(describing: states[name]))")
        }
        let reported = Set(health.drain().map(\.issue))
        for name in failed {
            #expect(reported.contains(.videoFailed(corpus.mediaID("video", name))), "\(name)")
        }
    }

    @Test(
        "VideoPlayerPool: máy chậm hơn thời hạn mở thì video tốt vẫn lên, tệp hỏng vẫn báo hỏng",
        .enabled(if: hasMetal))
    @MainActor
    func slowOpen() async throws {
        // CI macOS dưới TSan (chậm khoảng 10 lần) mở video tốt quá 2 giây, bản cũ bỏ player và báo hỏng vĩnh viễn.
        // Ở đây ép thời hạn mở 50 ms, ngắn hơn mọi lần mở thật, để luôn đi qua nhánh "mở muộn".
        let corpus = try await CorruptRenderCorpus()
        let health = SourceHealth()
        let gpu = try GPUContext()
        let pool = VideoPlayerPool(
            gpu: gpu, mediaLocator: corpus.locator, health: health, openTimeout: 0.05, hardOpenTimeout: 30)
        defer { pool.invalidate() }
        let consumer = VideoConsumer(role: .program, audible: false)
        let good = Self.videoRef(corpus.mediaID("video", "tot"), playback: 2_000)
        let junk = Self.videoRef(corpus.mediaID("video", "chi-rac"), playback: 2_001)
        let frame = CGSize(width: 320, height: 180)
        var goodState = VideoAvailability.pending
        var junkState = VideoAvailability.pending
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(Self.budget))
        while clock.now < deadline {
            goodState = pool.availability(of: good, for: consumer, frame: frame, fit: .fill)
            junkState = pool.availability(of: junk, for: consumer, frame: frame, fit: .fill)
            if goodState == .ready, junkState == .failed { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        FileHandle.standardError.write(Data("TR.6 mở muộn: video tốt \(goodState), rác \(junkState)\n".utf8))
        #expect(goodState == .ready)
        #expect(junkState == .failed)
        #expect(Set(health.drain().map(\.issue)).contains(.videoFailed(corpus.mediaID("video", "chi-rac"))))
    }

    @Test("VideoPlayerPool: quá thời hạn bỏ hẳn thì tệp hỏng giữ trạng thái hỏng", .enabled(if: hasMetal))
    @MainActor
    func hardOpenTimeout() async throws {
        let corpus = try await CorruptRenderCorpus()
        let health = SourceHealth()
        let gpu = try GPUContext()
        let pool = VideoPlayerPool(
            gpu: gpu, mediaLocator: corpus.locator, health: health, openTimeout: 0.05, hardOpenTimeout: 0.2)
        defer { pool.invalidate() }
        let consumer = VideoConsumer(role: .program, audible: false)
        let junk = Self.videoRef(corpus.mediaID("video", "chi-rac"), playback: 2_002)
        let frame = CGSize(width: 320, height: 180)
        _ = pool.availability(of: junk, for: consumer, frame: frame, fit: .fill)
        // Hỏi đều như vòng dựng hình (giữ mục khỏi bị dọn vì không ai dùng) tới khi hỏng hẳn. Không đặt hạn cứng
        // 1 giây: CI macOS chạy song song nặng có lúc trễ các lần kiểm trên luồng chính quá 1 giây (main 6ca5ef1).
        let clock = ContinuousClock()
        let until = clock.now.advanced(by: .seconds(15))
        var state = VideoAvailability.pending
        var failedAt: ContinuousClock.Instant?
        while clock.now < until {
            state = pool.availability(of: junk, for: consumer, frame: frame, fit: .fill)
            if state == .failed, failedAt == nil { failedAt = clock.now }
            // Hỏng rồi thì hỏi thêm một khoảng quá thời hạn bỏ hẳn: phải giữ trạng thái hỏng.
            if let failedAt, clock.now - failedAt > .milliseconds(400) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(failedAt != nil)
        #expect(state == .failed)
        let messages = health.drain().filter { $0.issue == .videoFailed(corpus.mediaID("video", "chi-rac")) }
        #expect(!messages.isEmpty)
    }

    static func imageItem(_ id: MediaID) -> RenderItem {
        .image(MediaRef(id: id), frame: PixelRect(x: 0, y: 0, width: 960, height: 540), fit: .fill)
    }

    static func videoItem(_ id: MediaID) -> RenderItem {
        .video(videoRef(id, playback: 900), frame: PixelRect(x: 960, y: 540, width: 960, height: 540), fit: .fill)
    }

    static func videoRef(_ id: MediaID, playback: Int) -> VideoRef {
        VideoRef(
            media: MediaRef(id: id), loop: true, muted: true, playbackID: SceneKit.id(playback),
            startedAt: Date(timeIntervalSince1970: 0))
    }
}
