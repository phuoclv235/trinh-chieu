import CoreGraphics
import CoreModel
import Foundation
import QuartzCore
import Testing

@testable import RenderEngine

/// Loa đã chọn vắng (Wing rút dây): clip vẫn lên hình, không báo "không giải mã được" (Phuoc báo 2026-12-15).
@Suite("VideoPlayerPool: loa đã chọn vắng", .enabled(if: hasMetal), .serialized)
@MainActor
struct AbsentAudioDevicePoolTests {
    private static let frame = CGSize(width: 320, height: 180)

    @Test("Player mới khi đang im lặng thì theo hệ thống; có lại thiết bị thì gắn đúng thiết bị")
    func outputDeviceRule() {
        #expect(VideoPlayerPool.outputDevice("wing", silenced: true) == nil)
        #expect(VideoPlayerPool.outputDevice("wing", silenced: false) == "wing")
        #expect(VideoPlayerPool.outputDevice(nil, silenced: false) == nil)
    }

    @Test("Lỗi -12746 báo loa vắng, lỗi khác báo không giải mã được")
    func failureReason() {
        let underlying = NSError(domain: NSOSStatusErrorDomain, code: -12746)
        let absent = NSError(
            domain: "AVFoundationErrorDomain", code: -11800, userInfo: [NSUnderlyingErrorKey: underlying])
        #expect(VideoPlayerPool.failureReason(for: absent).contains("Loa"))
        #expect(VideoPlayerPool.failureReason(for: NSError(domain: "x", code: 1)) == "Không giải mã được video")
        #expect(VideoPlayerPool.failureReason(for: nil) == "Không giải mã được video")
    }

    @Test("Thiết bị đã chọn không có mặt và đang im lặng: clip vẫn ra khung")
    func playsWhileDeviceAbsent() async throws {
        let pool = VideoPlayerPool(gpu: try GPUContext(), mediaLocator: try await TestVideo.locator())
        defer { pool.invalidate() }
        pool.setAudioOutputDevice("khong-co-thiet-bi-nay")
        pool.setAudioSilenced(true)
        var video = TestVideo.ref(loop: true)
        video.playbackID = UUID()
        let program = VideoConsumer(role: .program)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(30))
        var got = false
        while clock.now < deadline, !got {
            _ = pool.availability(of: video, for: program, frame: Self.frame, fit: .fill)
            got = pool.frame(of: video, for: program, at: CACurrentMediaTime()) != nil
            if !got { try await Task.sleep(for: .milliseconds(20)) }
        }
        #expect(got)
        #expect(pool.isAudible(video.playbackID) == false)
    }
}
