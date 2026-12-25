import CoreModel
import Foundation
import IOSurface
import Metal
import Testing

@testable import TrinhChieu

/// Khung Zoom vào Nguồn vào (TZ.7 PR 2): bể IOSurface, giữ khung cuối 5 giây, tin sai, đổi cỡ, dồn dập.
@Suite("Khung Zoom")
struct ZoomFeedHubTests {
    static let speaker = InputSourceID.zoomFeed(.speaker)
    static let alice = ZoomStreamKey(bridge: .main, target: .participant(7))

    @Test("Bể gửi một lần, khung sau chỉ gửi số thứ tự; Nguồn vào trả texture đúng cỡ")
    func receivesFrames() throws {
        let clock = TestClock()
        let hub = ZoomFeedHub(now: clock.read)
        hub.assign(Self.speaker, to: Self.alice)
        let pool = try Self.pool(width: 640, height: 360)
        hub.receive(bridge: .main, key: "p:7", index: 0, surfaces: pool)
        hub.receive(bridge: .main, key: "p:7", index: 1, surfaces: nil)
        let frame = try #require(hub.latestFrame(for: Self.speaker))
        #expect(frame.texture.width == 640)
        #expect(frame.texture.height == 360)
        #expect(hub.latestIndex(of: Self.alice) == 1)
        #expect(hub.latestFrame(for: InputSourceID.zoomFeed(.share)) == nil)
    }

    @Test("Mất hình: giữ khung cuối đúng 5 giây rồi trả nil")
    func holdsLastFrame() throws {
        let clock = TestClock()
        let hub = ZoomFeedHub(now: clock.read)
        hub.assign(Self.speaker, to: Self.alice)
        hub.receive(bridge: .main, key: "p:7", index: 0, surfaces: try Self.pool(width: 320, height: 180))
        clock.advance(4.9)
        #expect(hub.latestFrame(for: Self.speaker) != nil)
        hub.forget(Self.alice)
        #expect(hub.latestFrame(for: Self.speaker) != nil)
        clock.advance(0.2)
        #expect(hub.latestFrame(for: Self.speaker) == nil)
    }

    @Test("Z6: luồng đã thôi hết hạn giữ khung cuối thì trả bộ nhớ; luồng đang nhận không bị dọn")
    func prunesForgottenStreams() throws {
        let clock = TestClock()
        let hub = ZoomFeedHub(now: clock.read)
        hub.receive(bridge: .main, key: "p:7", index: 0, surfaces: try Self.pool(width: 320, height: 180))
        hub.receive(bridge: .main, key: "p:8", index: 0, surfaces: try Self.pool(width: 320, height: 180))
        hub.forget(Self.alice)
        #expect(hub.streamCount == 2)
        clock.advance(6)
        // Luồng p:8 im 6 giây (người tắt camera) vẫn giữ bể để nhận lại số thứ tự khi bật lại.
        hub.pruneExpired()
        #expect(hub.streamCount == 1)
        hub.receive(bridge: .main, key: "p:8", index: 1, surfaces: nil)
        #expect(hub.latestIndex(of: ZoomStreamKey(bridge: .main, target: .participant(8))) == 1)
    }

    @Test("Tin sai từ cầu nối: bỏ qua, không sập")
    func ignoresBadMessages() throws {
        let hub = ZoomFeedHub(now: TestClock().read)
        hub.assign(Self.speaker, to: Self.alice)
        hub.receive(bridge: .main, key: "lạ", index: 0, surfaces: try Self.pool(width: 64, height: 64))
        hub.receive(bridge: .main, key: "p:không-số", index: 0, surfaces: nil)
        hub.receive(bridge: .main, key: "p:7", index: 5, surfaces: nil)
        hub.receive(bridge: .main, key: "p:7", index: 0, surfaces: [])
        let wrongFormat = try #require(
            IOSurface(properties: [
                .width: 64, .height: 64, .bytesPerElement: 2, .pixelFormat: OSType(0x3432_3076),
            ]))
        hub.receive(bridge: .main, key: "p:7", index: 0, surfaces: [wrongFormat])
        #expect(hub.latestFrame(for: Self.speaker) == nil)
        hub.receive(bridge: .main, key: "p:7", index: 3, surfaces: try Self.pool(width: 64, height: 64))
        #expect(hub.latestFrame(for: Self.speaker) == nil)
    }

    @Test("Đổi cỡ giữa chừng: bể mới thay bể cũ")
    func resizes() throws {
        let hub = ZoomFeedHub(now: TestClock().read)
        hub.assign(Self.speaker, to: Self.alice)
        hub.receive(bridge: .main, key: "p:7", index: 2, surfaces: try Self.pool(width: 320, height: 180))
        hub.receive(bridge: .main, key: "p:7", index: 0, surfaces: try Self.pool(width: 1280, height: 720))
        let frame = try #require(hub.latestFrame(for: Self.speaker))
        #expect(frame.texture.width == 1280)
    }

    @Test("Khung dồn dập từ nhiều luồng cùng lúc với luồng vẽ: không sập, khung cuối hợp lệ")
    func burst() async throws {
        let hub = ZoomFeedHub()
        hub.assign(Self.speaker, to: Self.alice)
        let pool = try Self.pool(width: 160, height: 90)
        hub.receive(bridge: .main, key: "p:7", index: 0, surfaces: pool)
        let sendable = UncheckedBox(pool)
        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<4 {
                group.addTask {
                    for i in 0..<500 {
                        let resize = i % 100 == 0
                        hub.receive(
                            bridge: .main, key: "p:7", index: (i + worker) % 3, surfaces: resize ? sendable.value : nil)
                    }
                }
            }
            group.addTask {
                for _ in 0..<2000 { _ = hub.latestFrame(for: Self.speaker) }
            }
        }
        #expect(hub.latestFrame(for: Self.speaker)?.texture.width == 160)
    }

    @Test("Mã luồng đọc ghi hai chiều")
    func keys() {
        #expect(ZoomFeedHub.target(fromKey: "p:12") == .participant(12))
        #expect(ZoomFeedHub.target(fromKey: "s:3") == .share(3))
        #expect(ZoomFeedHub.target(fromKey: "x:3") == nil)
        #expect(ZoomFeedHub.key(for: .share(9)) == "s:9")
    }

    static func pool(width: Int, height: Int, count: Int = 3) throws -> [IOSurface] {
        try (0..<count).map { _ in
            try #require(
                IOSurface(properties: [
                    .width: width, .height: height, .bytesPerElement: 4, .pixelFormat: OSType(0x4247_5241),
                ]))
        }
    }
}

final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time: CFTimeInterval = 1000

    var read: @Sendable () -> CFTimeInterval {
        { [self] in lock.withLock { time } }
    }

    func advance(_ seconds: CFTimeInterval) {
        lock.withLock { time += seconds }
    }
}

struct UncheckedBox<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
