import CoreModel
import Foundation
import QuartzCore
import Testing

@testable import RenderEngine

/// Bể Nền chuyển động (N7.2): nhận đuôi `.tcbg`, không mở `AVPlayer`, tệp hỏng chỉ làm lớp đó trống.
struct GeneratedBackgroundPoolTests {
    private static func video(_ media: MediaID, pausedAt: Double? = nil, startedAt: Date = Date()) -> VideoRef {
        VideoRef(
            media: MediaRef(id: media), loop: true, muted: true, playbackID: UUID(), startedAt: startedAt,
            pausedAt: pausedAt)
    }

    private static let led = VideoConsumer(role: .program)

    private static func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("N7-pool-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Chờ tới khi `availability` khác trạng thái đang đọc (tối đa 3 giây).
    private static func settle(
        _ pool: GeneratedBackgroundPool, _ media: MediaID, until expected: VideoAvailability
    ) async -> VideoAvailability {
        let ref = Self.video(media)
        var last = pool.availability(of: media, video: ref)
        for _ in 0..<60 where last != expected {
            try? await Task.sleep(for: .milliseconds(50))
            last = pool.availability(of: media, video: ref)
        }
        return last
    }

    @Test("Bố cục tham số khớp struct GeneratedParams trong Compose.metal (96 byte)")
    func paramsLayout() {
        #expect(MemoryLayout<GeneratedParams>.stride == 96)
        #expect(MemoryLayout<GeneratedParams>.offset(of: \GeneratedParams.size) == 88)
    }

    @Test("Thời gian shader: tốc độ 0 đứng ở vị trí cố định, tạm dừng đứng ở chỗ dừng, chạy thì lặp trong chu kỳ")
    func shaderTime() {
        let still = GeneratedBackground(speed: 0)
        #expect(GeneratedBackgroundPool.shaderTime(still, video: Self.video("a")) == GeneratedBackgroundPool.stillTime)
        let moving = GeneratedBackground(speed: 1)
        let paused = GeneratedBackgroundPool.shaderTime(moving, video: Self.video("a", pausedAt: 10))
        #expect(abs(paused - 10) < 0.05)
        let start = Date(timeIntervalSince1970: 1_000)
        let later = start.addingTimeInterval(GeneratedBackground.basePeriod * 3 + 5)
        let looped = GeneratedBackgroundPool.shaderTime(moving, video: Self.video("a", startedAt: start), now: later)
        #expect(abs(looped - 5) < 0.05)
    }

    @Test("Bảng màu thiếu dùng màu cuối cho các ô còn lại, không đọc ngoài mảng")
    func paramsPalette() {
        var background = GeneratedBackground(style: .silk)
        background.palette = [RGBA(red: 255, green: 0, blue: 0)]
        let params = GeneratedBackgroundPool.params(background, time: 0, size: CGSize(width: 1280, height: 720))
        #expect(params.c3 == params.c0)
        #expect(params.style == GeneratedBackground.Style.silk.shaderIndex)
        #expect(params.size == SIMD2(1280, 720))
    }

    @Test("Tệp .tcbg tốt: sẵn ngay, có khung; tệp hỏng: báo hỏng, không khung; media khác không nhận")
    func readyAndCorrupt() async throws {
        let folder = try Self.directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let good = folder.appendingPathComponent("tot.tcbg")
        try GeneratedBackground(style: .glow).encodedFile().write(to: good)
        let bad = folder.appendingPathComponent("hong.tcbg")
        try Data("{khong phai json".utf8).write(to: bad)
        let empty = folder.appendingPathComponent("rong.tcbg")
        try Data().write(to: empty)
        let movie = folder.appendingPathComponent("clip.mov")
        try Data([0, 1, 2]).write(to: movie)
        let locator = DictionaryMediaLocator(urls: ["tot": good, "hong": bad, "rong": empty, "clip": movie])
        let health = SourceHealth()
        let pool = GeneratedBackgroundPool(gpu: try GPUContext(), mediaLocator: locator, health: health)

        #expect(pool.handles("tot"))
        #expect(!pool.handles("clip"))
        #expect(!pool.handles("khong-co"))

        // Không chờ đọc tệp (vẽ bằng thông số mặc định), chỉ chờ khung đầu vẽ xong trên GPU (giữ lớp cũ, không đen).
        #expect(await Self.settle(pool, "tot", until: .ready) == .ready)
        #expect(pool.frame(of: Self.video("tot"), at: 0, consumer: Self.led) != nil)

        #expect(await Self.settle(pool, "hong", until: .failed) == .failed)
        #expect(pool.frame(of: Self.video("hong"), at: 0, consumer: Self.led) == nil)
        #expect(await Self.settle(pool, "rong", until: .failed) == .failed)
        #expect(health.drain().contains { $0.issue == .videoFailed("hong") })

        // Trình sửa đổi thông số cứu được nền hỏng ngay, không chờ đọc lại tệp.
        pool.update("hong", background: GeneratedBackground(style: .dust))
        #expect(await Self.settle(pool, "hong", until: .ready) == .ready)
        #expect(pool.frame(of: Self.video("hong"), at: 0, consumer: Self.led) != nil)
    }

    @Test("Giật 23/12: Màn LED giữ nhịp vẽ, bản xem trước chỉ đọc lại khung; LED tắt thì bên khác nhận nhịp")
    func ledHoldsClock() async throws {
        let folder = try Self.directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("nen.tcbg")
        try GeneratedBackground(style: .glow).encodedFile().write(to: file)
        let pool = GeneratedBackgroundPool(
            gpu: try GPUContext(), mediaLocator: DictionaryMediaLocator(urls: ["nen": file]))
        let video = Self.video("nen")
        #expect(await Self.settle(pool, "nen", until: .ready) == .ready)
        let preview = VideoConsumer(role: .program, audible: false, isPreview: true)
        // LED gọi trước, xem trước gọi sau cùng nhịp: cả hai nhận cùng một texture đã vẽ xong.
        let now = CACurrentMediaTime()
        let ledFrame = pool.frame(of: video, at: now + 0.016, consumer: Self.led)
        let previewFrame = pool.frame(of: video, at: now + 0.030, consumer: preview)
        #expect(ledFrame != nil)
        #expect(previewFrame != nil)
        #expect(ledFrame?.texture === previewFrame?.texture)
    }

    @Test("VideoPlayerPool giao .tcbg cho bể Nền chuyển động, không mở player")
    func playerPoolDelegates() async throws {
        let folder = try Self.directory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let good = folder.appendingPathComponent("tot.tcbg")
        try GeneratedBackground().encodedFile().write(to: good)
        let pool = VideoPlayerPool(gpu: try GPUContext(), mediaLocator: DictionaryMediaLocator(urls: ["tot": good]))
        let video = Self.video("tot")
        let consumer = VideoConsumer(role: .program, audible: false)
        let availability = pool.availability(
            of: video, for: consumer, frame: CGSize(width: 1920, height: 1080), fit: .fill)
        #expect(availability != .failed)
        let size = CGSize(width: 1920, height: 1080)
        for _ in 0..<60 where pool.availability(of: video, for: consumer, frame: size, fit: .fill) != .ready {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(pool.frame(of: video, for: consumer, at: 0) != nil)
        #expect(pool.playerCount == 0)
    }
}
