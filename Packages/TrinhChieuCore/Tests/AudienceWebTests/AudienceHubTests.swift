import Foundation
import LocalWeb
import Testing

@testable import AudienceWeb

/// Đồng hồ giả: thời gian chỉ chạy khi test gọi `advance`.
final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Date(timeIntervalSince1970: 1_000)

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        value += seconds
        lock.unlock()
    }
}

func song(_ revision: Int, _ text: String) -> AudienceState {
    AudienceState(revision: revision, kind: .song, title: "Bài", lines: [text])
}

@Suite("TI.1: bộ phát trang hội chúng")
struct AudienceHubTests {
    static func subscribe(_ hub: AudienceHub, lastEventID: Int? = nil) async -> Int {
        guard case .subscribed(let id) = await hub.subscribe(lastEventID: lastEventID) else {
            Issue.record("không nối được")
            return -1
        }
        return id
    }

    @Test("Người vào sau nhận ngay trạng thái hiện tại")
    func lateJoiner() async {
        let clock = FakeClock()
        let hub = AudienceHub(now: { clock.now })
        await hub.publish(song(1, "Dòng một"))
        let id = await Self.subscribe(hub)
        let pending = await hub.takePending(id)
        #expect(pending.count == 1)
        #expect(pending.first?.event == SSEMessage.resyncEvent)
        #expect(pending.first?.data == song(1, "Dòng một").json)
        #expect(await hub.current == song(1, "Dòng một"))
    }

    @Test("Nối lại bằng Last-Event-ID nhận tiếp không lặp")
    func resume() async {
        let clock = FakeClock()
        let hub = AudienceHub(now: { clock.now })
        await hub.publish(song(1, "a"))
        clock.advance(1)
        await hub.publish(song(2, "b"))
        clock.advance(1)
        await hub.publish(song(3, "c"))
        let id = await Self.subscribe(hub, lastEventID: 2)
        let pending = await hub.takePending(id)
        #expect(pending.map(\.event) == [AudienceHub.stateEvent])
        #expect(pending.first?.data == song(3, "c").json)
    }

    @Test("revision không đổi thì bỏ qua")
    func sameRevision() async {
        let clock = FakeClock()
        let hub = AudienceHub(now: { clock.now })
        let id = await Self.subscribe(hub)
        _ = await hub.takePending(id)
        await hub.publish(song(0, "x"))
        #expect(await hub.takePending(id).isEmpty)
    }

    @Test("Người thứ maxSubscribers + 1 bị báo đầy (503)")
    func full() async {
        let hub = AudienceHub(limits: SSEFanout.Limits(maxSubscribers: 3, maxQueue: 8, replay: 4, keepAlive: 20))
        for _ in 0..<3 {
            _ = await Self.subscribe(hub)
        }
        #expect(await hub.subscribe(lastEventID: nil) == .full)
        #expect(await hub.viewerCount == 3)
        #expect(AudienceRouter.busy.status == 503)
        #expect(AudienceRouter.busy.headers["Retry-After"] == "5")
    }

    @Test("D2: rảnh 15 giây thì trang nhận sự kiện ping (không phải dòng chú thích); trang nghe ping")
    func pingWhenIdle() async throws {
        let clock = FakeClock()
        let hub = AudienceHub(now: { clock.now })
        let id = await Self.subscribe(hub)
        _ = await hub.takePending(id)
        clock.advance(16)
        await hub.sendKeepAlives()
        let pending = await hub.takePending(id)
        #expect(pending.map(\.text) == ["event: \(AudienceHub.pingEvent)\ndata: {}\n\n"])
        // Giữ kết nối phải tới trước hạn trang coi là mất kết nối (30 giây), kể cả khi tầng mạng gọi trễ 5 giây.
        #expect(AudienceHub.defaultLimits.keepAlive + 5 < 30)
        let script = try #require(AudienceAssets.bundled.script)
        let js = String(decoding: script.data, as: UTF8.self)
        #expect(js.contains("addEventListener(\"\(AudienceHub.pingEvent)\""))
    }

    @Test("closeAll gửi closed rồi đóng luồng")
    func closeAll() async {
        let hub = AudienceHub()
        let id = await Self.subscribe(hub)
        _ = await hub.takePending(id)
        await hub.closeAll()
        var events: [String] = []
        for await message in hub.messages(id) {
            events.append(message.event)
        }
        #expect(events == [AudienceHub.closedEvent])
    }

    @Test("Gộp: 10 lần đổi trong 100 ms ra không quá 2 sự kiện, sự kiện cuối là trạng thái cuối")
    func coalesce() async {
        let clock = FakeClock()
        let hub = AudienceHub(now: { clock.now })
        let id = await Self.subscribe(hub)
        _ = await hub.takePending(id)
        for revision in 1...10 {
            await hub.publish(song(revision, "dòng \(revision)"))
            clock.advance(0.01)
        }
        await hub.flush()
        let events = await hub.takePending(id).filter { $0.event == AudienceHub.stateEvent }
        #expect(events.count <= 2)
        #expect(events.last?.data == song(10, "dòng 10").json)
        #expect(await hub.current.revision == 10)
    }
}

/// Hẹn giờ thật dưới máy bận (CI-14): chạy ở bước hiệu năng, tuần tự, nên không bị bể hợp tác chặn bởi suite khác.
@Suite("AudienceHub: AudienceHubPerformanceTests đồng hồ thật", .serialized)
struct AudienceHubPerformanceTests {
    @Test("Gộp theo đồng hồ thật: trạng thái cuối tự ra sau khoảng gộp")
    func coalesceRealTime() async throws {
        let hub = AudienceHub()
        let id = await AudienceHubTests.subscribe(hub)
        _ = await hub.takePending(id)
        for revision in 1...10 {
            await hub.publish(song(revision, "dòng \(revision)"))
        }
        // Máy bận (CI chạy song song) thì hẹn giờ trễ: chờ tới 45 giây thay vì một khoảng cố định (CI-14: bể hợp tác có lúc bị chặn khoảng 20 giây đầu bước test).
        var events: [SSEMessage] = []
        let deadline = ContinuousClock.now + .seconds(45)
        while ContinuousClock.now < deadline {
            events += await hub.takePending(id).filter { $0.event == AudienceHub.stateEvent }
            if events.last?.data == song(10, "dòng 10").json {
                break
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        // Số sự kiện chính xác do test đồng hồ giả kiểm; ở đây chỉ cần có gộp.
        #expect(events.count < 10)
        #expect(events.last?.data == song(10, "dòng 10").json)
    }
}
