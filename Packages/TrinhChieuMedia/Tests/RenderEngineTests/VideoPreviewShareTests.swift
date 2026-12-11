import CoreGraphics
import CoreModel
import Foundation
import QuartzCore
import Testing

@testable import RenderEngine

/// Bản xem trước dùng chung nguồn khung (Phuoc báo 2026-12-11: bấm "Gửi đi" ở ô Zoom làm clip đang phát khựng).
/// Mở thêm bản xem trước giữa lúc clip đang phát không được gắn thêm hay thay `AVPlayerItemVideoOutput` trên item.
@Suite("VideoPlayerPool: bản xem trước dùng chung nguồn khung")
struct VideoPreviewShareRuleTests {
    @Test("Bản xem trước luôn xin cỡ giải mã cố định; đầu ra thật xin đúng vùng vẽ của mình")
    func previewDecodeRequestIsFixed() {
        let preview = VideoConsumer(role: .broadcast, audible: false, isPreview: true)
        let small = VideoPlayerPool.decodeRequest(
            for: preview, frame: CGSize(width: 200, height: 112), fit: .fit)
        let large = VideoPlayerPool.decodeRequest(
            for: preview, frame: CGSize(width: 640, height: 360), fit: .stretch)
        #expect(small.frame == VideoPlayerPool.previewDecodeFrame)
        #expect(small.fit == .fill)
        #expect(large.frame == small.frame)
        #expect(large.fit == small.fit)
        let output = VideoConsumer(role: .program)
        let region = CGSize(width: 1920, height: 1080)
        #expect(VideoPlayerPool.decodeRequest(for: output, frame: region, fit: .fit).frame == region)
    }

    @Test("Bản xem trước mới dùng chung nguồn của bản xem trước khác; đầu ra thật và Cửa sổ phát không dùng chung")
    func onlyPreviewsShare() {
        let programPreview = VideoConsumer(role: .program, audible: false, isPreview: true)
        let output = VideoConsumer(role: .program)
        let window = VideoConsumer(role: .broadcast, audible: false)
        let taps: [VideoConsumer: Int] = [programPreview: 1, output: 2, window: 3]
        let broadcastPreview = VideoConsumer(role: .broadcast, audible: false, isPreview: true)
        #expect(VideoPlayerPool.sharedTapOwner(for: broadcastPreview, in: taps) == programPreview)
        #expect(VideoPlayerPool.sharedTapOwner(for: window, in: taps) == nil)
        #expect(VideoPlayerPool.sharedTapOwner(for: VideoConsumer(role: .stage), in: taps) == nil)
        #expect(VideoPlayerPool.sharedTapOwner(for: programPreview, in: [programPreview: 1]) == nil)
    }
}

@Suite("VideoPlayerPool: bấm Gửi đi khi clip đang phát", .enabled(if: hasMetal), .serialized)
@MainActor
struct VideoPreviewShareTests {
    private static let frame = CGSize(width: 320, height: 180)

    private func pump(
        _ pool: VideoPlayerPool, _ video: VideoRef, _ consumers: [VideoConsumer], seconds: Double,
        until done: () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(seconds))
        while clock.now < deadline, !done() {
            for consumer in consumers {
                _ = pool.availability(of: video, for: consumer, frame: Self.frame, fit: .fill)
                _ = pool.frame(of: video, for: consumer, at: CACurrentMediaTime())
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("Bản xem trước Gửi đi mở giữa chừng: không thêm nguồn khung, vẫn có khung ngay; đầu ra giữ nguồn riêng")
    func broadcastPreviewJoinsWithoutNewOutput() async throws {
        let pool = VideoPlayerPool(gpu: try GPUContext(), mediaLocator: try await TestVideo.locator())
        defer { pool.invalidate() }
        let video = TestVideo.ref(loop: true)
        let output = VideoConsumer(role: .program, audible: false)
        let programPreview = VideoConsumer(role: .program, audible: false, isPreview: true)
        let playing = [output, programPreview]
        // CI dưới TSan chậm nhiều lần nên cho tới 30 giây để clip lên.
        try await pump(pool, video, playing, seconds: 30) {
            pool.frame(of: video, for: programPreview, at: CACurrentMediaTime()) != nil
        }
        #expect(pool.tapCount(for: video.playbackID) == 2)

        // Bấm "Gửi đi": bản xem trước của Cửa sổ phát gắn vào lúc clip đang phát.
        let broadcastPreview = VideoConsumer(role: .broadcast, audible: false, isPreview: true)
        let state = pool.availability(
            of: video, for: broadcastPreview, frame: CGSize(width: 160, height: 90), fit: .fit)
        #expect(state == .ready)
        #expect(pool.tapCount(for: video.playbackID) == 2)
        #expect(pool.frame(of: video, for: broadcastPreview, at: CACurrentMediaTime()) != nil)

        // Cả ba tiếp tục nhận khung, vẫn chỉ hai nguồn.
        try await pump(pool, video, playing + [broadcastPreview], seconds: 1) { false }
        #expect(pool.tapCount(for: video.playbackID) == 2)
        #expect(pool.frame(of: video, for: output, at: CACurrentMediaTime()) != nil)
        #expect(pool.frame(of: video, for: broadcastPreview, at: CACurrentMediaTime()) != nil)
    }
}
