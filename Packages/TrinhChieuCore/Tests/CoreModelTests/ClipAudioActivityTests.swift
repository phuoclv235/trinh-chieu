import Foundation
import Testing

@testable import CoreModel

/// Tiếng clip trên Zoom không theo Trễ tiếng của camera (Phuoc chọn "Chỉnh riêng" 2026-12-30).
@Suite("Trễ tiếng gửi Zoom: bỏ trễ khi clip có tiếng đang phát")
struct ClipAudioActivityTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    private func window(
        duration: Double = 10, loops: Bool = false, paused: Bool = false, audible: Bool = true
    ) -> ClipAudioActivity.Window {
        .init(startedAt: start, duration: duration, loops: loops, isPaused: paused, audible: audible)
    }

    @Test("Clip có tiếng đang phát thì trễ về 0; không có thì theo camera")
    func delayRule() {
        let camera = CameraAudioDelayTests.camera("camera-a", delay: 120)
        let running: Set<InputSourceID> = [camera.id]
        #expect(InputSource.sendAudioDelay(of: [camera], running: running, clipAudioPlaying: false) == 120)
        #expect(InputSource.sendAudioDelay(of: [camera], running: running, clipAudioPlaying: true) == 0)
    }

    @Test("Đang phát chỉ khi có tiếng, không dừng, trong độ dài; lặp thì luôn phát")
    func playing() {
        let mid = start.addingTimeInterval(5)
        let after = start.addingTimeInterval(11)
        #expect(window().isPlaying(at: mid))
        #expect(!window().isPlaying(at: after))
        #expect(!window().isPlaying(at: start.addingTimeInterval(-1)))
        #expect(window(loops: true).isPlaying(at: after))
        #expect(!window(paused: true).isPlaying(at: mid))
        #expect(!window(audible: false).isPlaying(at: mid))
        #expect(window(duration: .nan).isPlaying(at: after))
        #expect(ClipAudioActivity.isPlaying([window(audible: false), window()], at: mid))
        #expect(!ClipAudioActivity.isPlaying([], at: mid))
    }

    @Test("Mốc đổi kế tiếp: lúc clip không lặp phát hết")
    func nextChange() {
        let mid = start.addingTimeInterval(5)
        #expect(ClipAudioActivity.nextChange([window()], after: mid) == start.addingTimeInterval(10))
        #expect(ClipAudioActivity.nextChange([window(loops: true)], after: mid) == nil)
        #expect(ClipAudioActivity.nextChange([window(paused: true)], after: mid) == nil)
        #expect(ClipAudioActivity.nextChange([window()], after: start.addingTimeInterval(-2)) == start)
    }
}
