import CoreGraphics
import CoreModel
import Foundation
import QuartzCore
import Testing
import os

@testable import RenderEngine

/// Báo phát hết, hỏng của bể video (T1.19 PR 3). Dùng video mẫu 2 giây của `TestVideo`.
@Suite("VideoPlayerPool: khi phát hết", .enabled(if: hasMetal), .serialized)
@MainActor
struct VideoEndTests {
    /// Các lần báo đã nhận, theo thứ tự.
    private final class Recorder: Sendable {
        private let events = OSAllocatedUnfairLock<[(UUID, Bool)]>(initialState: [])
        var all: [(UUID, Bool)] { events.withLock { $0 } }
        func record(_ id: UUID, _ failed: Bool) { events.withLock { $0.append((id, failed)) } }
    }

    private static let frame = CGSize(width: 320, height: 180)

    private func makePool(_ recorder: Recorder) async throws -> VideoPlayerPool {
        let pool = VideoPlayerPool(gpu: try GPUContext(), mediaLocator: try await TestVideo.locator())
        pool.setEndHandler { id, failed in recorder.record(id, failed) }
        return pool
    }

    /// Hỏi như vòng dựng hình (khung và trạng thái) tới khi `done` hoặc hết `seconds` giây.
    private func pump(
        _ pool: VideoPlayerPool, _ videos: [(VideoRef, VideoConsumer)], seconds: Double,
        until done: () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(seconds))
        while clock.now < deadline, !done() {
            for (video, consumer) in videos {
                _ = pool.availability(of: video, for: consumer, frame: Self.frame, fit: .fill)
                _ = pool.frame(of: video, for: consumer, at: CACurrentMediaTime())
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("Video không lặp chạy hết: báo đúng một lần, không hỏng; bên dùng gắn vào sau lúc hết vẫn có khung cuối")
    func endsOnceAndHolds() async throws {
        let recorder = Recorder()
        let pool = try await makePool(recorder)
        defer { pool.invalidate() }
        let video = TestVideo.ref(loop: false)
        let program = VideoConsumer(role: .program, audible: false)
        // Video 2 giây; CI dưới TSan chậm nhiều lần nên cho tới 30 giây.
        try await pump(pool, [(video, program)], seconds: 30) { !recorder.all.isEmpty }
        // Hỏi thêm một lúc sau khi hết: không báo lần hai.
        try await pump(pool, [(video, program)], seconds: 1) { false }
        let events = recorder.all
        #expect(events.count == 1)
        #expect(events.first?.0 == video.playbackID)
        #expect(events.first?.1 == false)
        #expect(pool.frame(of: video, for: program, at: CACurrentMediaTime()) != nil)

        // Cửa sổ phát mở sau lúc hết: không được chờ mãi.
        let late = VideoConsumer(role: .program, audible: false)
        var state = VideoAvailability.pending
        try await pump(pool, [(video, program)], seconds: 15) {
            state = pool.availability(of: video, for: late, frame: Self.frame, fit: .fill)
            return state == .ready
        }
        #expect(state == .ready)
        #expect(pool.frame(of: video, for: late, at: CACurrentMediaTime()) != nil)
        #expect(recorder.all.count == 1)
    }

    @Test("Video lặp không bao giờ báo hết")
    func loopNeverEnds() async throws {
        let recorder = Recorder()
        let pool = try await makePool(recorder)
        defer { pool.invalidate() }
        let video = TestVideo.ref(loop: true)
        let program = VideoConsumer(role: .program, audible: false)
        try await pump(pool, [(video, program)], seconds: 5) { false }
        #expect(recorder.all.isEmpty)
    }

    @Test("Tắt lặp giữa chừng: chạy hết vòng rồi báo hết, không khởi động lại")
    func stopLoopingEndsAfterLap() async throws {
        let recorder = Recorder()
        let pool = try await makePool(recorder)
        defer { pool.invalidate() }
        let looping = TestVideo.ref(loop: true)
        let program = VideoConsumer(role: .program, audible: false)
        try await pump(pool, [(looping, program)], seconds: 10) {
            pool.frame(of: looping, for: program, at: CACurrentMediaTime()) != nil
        }
        let once = TestVideo.ref(loop: false)
        try await pump(pool, [(once, program)], seconds: 30) { !recorder.all.isEmpty }
        #expect(recorder.all.count == 1)
        #expect(recorder.all.first?.1 == false)
    }

    @Test("Tệp không có: báo hỏng đúng một lần")
    func missingFileReportsFailure() async throws {
        let recorder = Recorder()
        let pool = try await makePool(recorder)
        defer { pool.invalidate() }
        let video = TestVideo.ref(TestVideo.missingID, loop: false)
        let program = VideoConsumer(role: .program, audible: false)
        try await pump(pool, [(video, program)], seconds: 10) { !recorder.all.isEmpty }
        try await pump(pool, [(video, program)], seconds: 0.5) { false }
        #expect(recorder.all.count == 1)
        #expect(recorder.all.first?.0 == video.playbackID)
        #expect(recorder.all.first?.1 == true)
    }
}
