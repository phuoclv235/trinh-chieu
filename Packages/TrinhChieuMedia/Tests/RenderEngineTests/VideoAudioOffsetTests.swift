import CoreGraphics
import CoreModel
import Foundation
import QuartzCore
import Testing

@testable import RenderEngine

/// Lệch tiếng của clip (Phuoc 2026-12-30): clip có lệch mà không dựng được bản dời rãnh tiếng (không có tiếng, tệp
/// lạ) vẫn lên hình như tệp gốc; đổi lệch giữa lúc phát không làm mất hình.
@Suite("VideoPlayerPool: Lệch tiếng của clip", .enabled(if: hasMetal), .serialized)
@MainActor
struct VideoAudioOffsetTests {
    private static let frame = CGSize(width: 320, height: 180)

    /// Bộ tìm media có Lệch tiếng đổi được giữa test.
    final class OffsetLocator: MediaAudioOffsetLocator, @unchecked Sendable {
        let base: DictionaryMediaLocator
        var offset: Int

        init(base: DictionaryMediaLocator, offset: Int) {
            self.base = base
            self.offset = offset
        }

        func url(for id: MediaID) -> URL? { base.url(for: id) }
        func audioOffsetMilliseconds(for id: MediaID) -> Int { offset }
    }

    private func firstFrame(
        _ pool: VideoPlayerPool, _ video: VideoRef, _ consumer: VideoConsumer, seconds: Double = 30
    ) async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(seconds))
        while clock.now < deadline {
            _ = pool.availability(of: video, for: consumer, frame: Self.frame, fit: .fill)
            if pool.frame(of: video, for: consumer, at: CACurrentMediaTime()) != nil { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    @Test("Tệp không có rãnh tiếng: không dựng bản dời, trả nil")
    func noAudioTrack() async throws {
        let base = try await TestVideo.locator()
        let url = try #require(base.url(for: TestVideo.id))
        #expect(await VideoPlayerPool.audioOffsetItem(url: url, milliseconds: 120) == nil)
    }

    @Test("Clip có lệch mà không dựng được bản dời vẫn lên hình; đổi lệch giữa lúc phát vẫn giữ hình")
    func fallsBackAndRebuilds() async throws {
        let locator = OffsetLocator(base: try await TestVideo.locator(), offset: 80)
        let pool = VideoPlayerPool(gpu: try GPUContext(), mediaLocator: locator)
        defer { pool.invalidate() }
        var video = TestVideo.ref(loop: true)
        video.playbackID = UUID()
        let program = VideoConsumer(role: .program)
        #expect(try await firstFrame(pool, video, program))
        locator.offset = -40
        pool.audioOffsetsDidChange()
        // Các bên dùng giữ khung cũ trong lúc dựng lại: hỏi ngay vẫn có khung.
        _ = pool.availability(of: video, for: program, frame: Self.frame, fit: .fill)
        #expect(pool.frame(of: video, for: program, at: CACurrentMediaTime()) != nil)
        #expect(try await firstFrame(pool, video, program))
        #expect(pool.playerCount == 1)
    }
}
