import CoreGraphics
import CoreModel
import Foundation
import QuartzCore
import Testing

@testable import RenderEngine

/// Tiếng video mờ dần khi video rời cảnh của vai chính, không cắt ngang (Phuoc báo 2026-12-11).
@Suite("VideoPlayerPool: tiếng mờ dần khi xoá clip", .enabled(if: hasMetal), .serialized)
@MainActor
struct VideoAudioFadePoolTests {
    private static let frame = CGSize(width: 320, height: 180)

    private static func audibleRef() -> VideoRef {
        var video = TestVideo.ref(loop: true)
        video.muted = false
        video.playbackID = UUID()
        return video
    }

    /// Hỏi như vòng dựng hình tới khi `done` hoặc hết `seconds` giây.
    private func pump(
        _ pool: VideoPlayerPool, _ video: VideoRef, _ consumer: VideoConsumer, seconds: Double,
        until done: () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(seconds))
        while clock.now < deadline, !done() {
            _ = pool.availability(of: video, for: consumer, frame: Self.frame, fit: .fill)
            _ = pool.frame(of: video, for: consumer, at: CACurrentMediaTime())
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Bể có một video đang phát có tiếng trên vai chính.
    private func playing() async throws -> (VideoPlayerPool, VideoRef, VideoConsumer) {
        let pool = VideoPlayerPool(gpu: try GPUContext(), mediaLocator: try await TestVideo.locator())
        let video = Self.audibleRef()
        let program = VideoConsumer(role: .program)
        try await pump(pool, video, program, seconds: 30) {
            pool.frame(of: video, for: program, at: CACurrentMediaTime()) != nil
        }
        pool.sweep()
        #expect(pool.isAudible(video.playbackID) == true)
        return (pool, video, program)
    }

    @Test("Xoá clip: tiếng còn trong lúc mờ dù vai chính thôi lấy khung, mờ xong thì tắt; player giữ tới khi mờ xong")
    func fadesThenMutes() async throws {
        let (pool, video, _) = try await playing()
        defer { pool.invalidate() }
        pool.programSceneDidChange(present: [], transition: .cut)
        #expect(pool.isFadingAudio(video.playbackID))
        let start = CACurrentMediaTime()
        // Quá thời gian ân hạn và quá idleTimeout mà vẫn đang mờ: còn tiếng, không bị bỏ.
        pool.sweep(now: start + VideoPlayerPool.idleTimeout + 0.5)
        #expect(pool.playerCount == 1)
        #expect(pool.isAudible(video.playbackID) == true)
        pool.stepFades(now: start + 0.75)
        #expect(pool.isFadingAudio(video.playbackID))
        pool.stepFades(now: start + VideoAudioFade.minimumDuration + 0.1)
        #expect(!pool.isFadingAudio(video.playbackID))
        #expect(pool.isAudible(video.playbackID) == false)
        // Mờ xong rồi mới bỏ player như thường.
        pool.sweep(now: start + VideoPlayerPool.idleTimeout + 3)
        #expect(pool.playerCount == 0)
    }

    @Test("Video còn trong cảnh mới: không mờ; quay lại cảnh giữa lúc mờ thì tiếng về như cũ")
    func presentKeepsOrRestores() async throws {
        let (pool, video, program) = try await playing()
        defer { pool.invalidate() }
        pool.programSceneDidChange(present: [video.playbackID], transition: .cut)
        #expect(!pool.isFadingAudio(video.playbackID))
        #expect(pool.isAudible(video.playbackID) == true)

        pool.programSceneDidChange(present: [], transition: TransitionSpec(kind: .dissolve, duration: 0.5))
        #expect(pool.isFadingAudio(video.playbackID))
        try await pump(pool, video, program, seconds: 0.1) { false }
        pool.programSceneDidChange(present: [video.playbackID], transition: .cut)
        #expect(!pool.isFadingAudio(video.playbackID))
        #expect(pool.isAudible(video.playbackID) == true)
    }

    @Test("Quay lại cảnh sau hơn programGrace giây không ai lấy khung: tiếng về ngay, không bị tắt lại (CI-61)")
    func restoresAfterIdleGrace() async throws {
        let (pool, video, _) = try await playing()
        defer { pool.invalidate() }
        pool.programSceneDidChange(present: [], transition: TransitionSpec(kind: .dissolve, duration: 2))
        #expect(pool.isFadingAudio(video.playbackID))
        // Không vẽ gì quá thời gian ân hạn của vai chính, như khi cảnh mới không còn video này.
        try await Task.sleep(for: .seconds(VideoPlayerPool.programGrace + 0.2))
        pool.programSceneDidChange(present: [video.playbackID], transition: .cut)
        #expect(!pool.isFadingAudio(video.playbackID))
        #expect(pool.isAudible(video.playbackID) == true)
        pool.sweep()
        #expect(pool.isAudible(video.playbackID) == true)
    }

    @Test("Video đang tắt tiếng rời cảnh: không mờ, vẫn tắt")
    func mutedVideoStaysMuted() async throws {
        let pool = VideoPlayerPool(gpu: try GPUContext(), mediaLocator: try await TestVideo.locator())
        defer { pool.invalidate() }
        var video = Self.audibleRef()
        video.muted = true
        let program = VideoConsumer(role: .program)
        try await pump(pool, video, program, seconds: 30) {
            pool.frame(of: video, for: program, at: CACurrentMediaTime()) != nil
        }
        pool.programSceneDidChange(present: [], transition: .cut)
        #expect(!pool.isFadingAudio(video.playbackID))
        #expect(pool.isAudible(video.playbackID) == false)
    }
}
