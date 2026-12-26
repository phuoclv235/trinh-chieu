import Foundation
import Testing

@testable import LocalWeb

/// Đồng hồ giả cho test giữ kết nối.
private final class FakeClock: @unchecked Sendable {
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

@Suite("Giai đoạn 5 X1: phát SSE tới nhiều người nghe")
struct SSEFanoutTests {
    private func subscribe(_ fanout: SSEFanout, lastEventID: Int? = nil) async -> Int {
        guard case .subscribed(let id) = await fanout.subscribe(lastEventID: lastEventID) else {
            Issue.record("không nối được")
            return -1
        }
        return id
    }

    /// Chờ tới khi lời gọi `next` đã đăng ký chờ (tối đa vài nghìn lượt nhường).
    private func waitUntilWaiting(_ fanout: SSEFanout, _ id: Int) async {
        var turns = 0
        while turns < 10_000, !(await fanout.isWaiting(id)) {
            turns += 1
            await Task.yield()
        }
    }

    @Test("Người mới vào nhận resync mang ảnh chụp, rồi các sự kiện theo thứ tự")
    func newListener() async {
        let fanout = SSEFanout()
        await fanout.setSnapshot("{\"slide\":1}")
        let id = await subscribe(fanout)
        await fanout.publish(event: "state", data: "{\"slide\":2}")
        await fanout.publish(event: "state", data: "{\"slide\":3}")
        let messages = await fanout.takePending(id)
        #expect(messages.map(\.event) == ["resync", "state", "state"])
        #expect(messages[0].data == "{\"slide\":1}")
        #expect(messages.map(\.sequence) == [0, 1, 2])
    }

    @Test("Nối lại bằng Last-Event-ID còn trong bộ đệm: không lặp, không sót")
    func reconnect() async {
        let fanout = SSEFanout(limits: .init(replay: 8))
        for index in 1...5 {
            await fanout.publish(event: "state", data: "\(index)")
        }
        let id = await subscribe(fanout, lastEventID: 3)
        #expect(await fanout.takePending(id).map(\.sequence) == [4, 5])
        let upToDate = await subscribe(fanout, lastEventID: 5)
        #expect(await fanout.takePending(upToDate).isEmpty)
    }

    @Test("Last-Event-ID quá cũ hoặc lạ: bắt đầu bằng resync")
    func staleReconnect() async {
        let fanout = SSEFanout(limits: .init(replay: 4))
        for index in 1...10 {
            await fanout.publish(event: "state", data: "\(index)")
        }
        for stale in [1, 99, -3] {
            let id = await subscribe(fanout, lastEventID: stale)
            let messages = await fanout.takePending(id)
            #expect(messages.map(\.event) == ["resync"], "Last-Event-ID \(stale)")
            #expect(messages.first?.sequence == 10)
        }
    }

    @Test("Người nghe chậm: hàng đầy thì thay bằng một resync, không phình bộ nhớ")
    func slowListener() async {
        let fanout = SSEFanout(limits: .init(maxQueue: 4))
        let id = await subscribe(fanout)
        _ = await fanout.takePending(id)
        for index in 1...50 {
            await fanout.setSnapshot("{\"n\":\(index)}")
            await fanout.publish(event: "state", data: "\(index)")
        }
        #expect(await fanout.queuedCount(id) <= 4)
        let messages = await fanout.takePending(id)
        #expect(messages.contains { $0.event == SSEMessage.resyncEvent })
        #expect(messages.last?.data == "50")
    }

    @Test("D21: luồng cho tầng mạng chỉ kéo khi được đọc, nên mạng chậm vẫn chạm trần hàng đợi")
    func streamPullsOnDemand() async {
        let fanout = SSEFanout(limits: .init(maxQueue: 4))
        let id = await subscribe(fanout)
        var iterator = fanout.messages(id).makeAsyncIterator()
        #expect(await iterator.next()?.event == SSEMessage.resyncEvent)
        for index in 1...20 {
            await fanout.publish(event: "state", data: "\(index)")
        }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await fanout.queuedCount(id) <= 4)
        #expect(await iterator.next()?.event == SSEMessage.resyncEvent)
        await fanout.unsubscribe(id)
        #expect(await iterator.next() == nil)
    }

    @Test("D26: số khởi đầu theo lần mở; trang giữ số của lần mở trước nhận resync")
    func firstSequenceAfterRelaunch() async {
        let fanout = SSEFanout(limits: .init(firstSequence: 1_000))
        #expect(await fanout.publish(event: "state", data: "1") == 1_001)
        let id = await subscribe(fanout, lastEventID: 5)
        #expect(await fanout.takePending(id).first?.event == SSEMessage.resyncEvent)
        let earlier = SSEFanout.launchSequenceBase(now: Date(timeIntervalSince1970: 1_790_000_000))
        let later = SSEFanout.launchSequenceBase(now: Date(timeIntervalSince1970: 1_790_000_001))
        #expect(later - earlier == 1_000)
        #expect(SSEFanout.launchSequenceBase(now: Date(timeIntervalSince1970: 0)) == 0)
    }

    @Test("C6: bỏ hàng thì resync rồi các sự kiện kèm đúng thứ tự, cùng số; tin sau xếp sau; kèm hết hạn thì bỏ")
    func companionsAfterOverflow() async {
        let clock = FakeClock()
        let fanout = SSEFanout(limits: .init(maxQueue: 8), now: { clock.now })
        let id = await subscribe(fanout)
        _ = await fanout.takePending(id)
        await fanout.setSnapshot(
            "{\"s\":1}",
            companions: [
                SSECompanion(event: "assign", data: "a"),
                SSECompanion(event: "handover", data: "h", until: clock.now.addingTimeInterval(10)),
                SSECompanion(event: "config", data: "c"),
            ])
        for index in 1...9 { await fanout.publish(event: "scene", data: "\(index)") }
        await fanout.publish(event: "scene", data: "10")
        let messages = await fanout.takePending(id)
        #expect(messages.map(\.event) == ["resync", "assign", "handover", "config", "scene"])
        #expect(messages.prefix(4).allSatisfy { $0.sequence == 9 })
        #expect(messages.last?.data == "10" && messages.last?.sequence == 10)
        // Nối lại bằng số của sự kiện kèm: nhận tiếp đúng sau nó, không lặp, không sót.
        let again = await subscribe(fanout, lastEventID: 9)
        #expect(await fanout.takePending(again).map(\.data) == ["10"])
        await fanout.unsubscribe(again)
        // Lời mời quá hạn không đi kèm.
        clock.advance(11)
        for index in 11...19 { await fanout.publish(event: "scene", data: "\(index)") }
        #expect(await fanout.takePending(id).map(\.event) == ["resync", "assign", "config"])
        // Gọi kiểu cũ: không còn sự kiện kèm.
        await fanout.setSnapshot("{}")
        for index in 20...28 { await fanout.publish(event: "scene", data: "\(index)") }
        #expect(await fanout.takePending(id).map(\.event) == ["resync"])
    }

    @Test("Đủ người nghe: trả full; huỷ một người thì nối được")
    func full() async {
        let fanout = SSEFanout(limits: .init(maxSubscribers: 2))
        let first = await subscribe(fanout)
        _ = await subscribe(fanout)
        #expect(await fanout.subscribe() == .full)
        await fanout.unsubscribe(first)
        await fanout.unsubscribe(first)
        #expect(await fanout.subscriberCount == 1)
        if case .full = await fanout.subscribe() {
            Issue.record("phải nối được sau khi có chỗ")
        }
    }

    @Test("D22: đổi trần người nghe khi đang chạy: người mới theo trần mới, người cũ giữ")
    func raiseLimit() async {
        let fanout = SSEFanout(limits: .init(maxSubscribers: 1))
        _ = await subscribe(fanout)
        #expect(await fanout.subscribe() == .full)
        await fanout.setMaxSubscribers(2)
        _ = await subscribe(fanout)
        #expect(await fanout.subscriberCount == 2)
        await fanout.setMaxSubscribers(1)
        #expect(await fanout.subscriberCount == 2)
        #expect(await fanout.subscribe() == .full)
    }

    @Test("Sự kiện cuối (revoked): gửi riêng một người rồi đóng luồng của họ")
    func finalEvent() async {
        let fanout = SSEFanout()
        let target = await subscribe(fanout)
        let other = await subscribe(fanout)
        _ = await fanout.takePending(target)
        _ = await fanout.takePending(other)
        await fanout.sendFinal(event: "revoked", data: "{}", to: target)
        await fanout.publish(event: "state", data: "1")
        #expect(await fanout.next(target)?.event == "revoked")
        #expect(await fanout.next(target) == nil)
        #expect(await fanout.subscriberCount == 1)
        #expect(await fanout.takePending(other).map(\.event) == ["state"])
    }

    @Test("Người đang chờ nhận ngay sự kiện mới; huỷ đăng ký trả nil")
    func waiting() async {
        let fanout = SSEFanout()
        let id = await subscribe(fanout)
        _ = await fanout.takePending(id)
        async let received = fanout.next(id)
        await waitUntilWaiting(fanout, id)
        await fanout.publish(event: "state", data: "x")
        #expect(await received?.data == "x")

        async let ended = fanout.next(id)
        await waitUntilWaiting(fanout, id)
        await fanout.unsubscribe(id)
        #expect(await ended == nil)
    }

    @Test("Dòng giữ kết nối chỉ gửi khi im lặng quá hạn")
    func keepAlive() async {
        let clock = FakeClock()
        let fanout = SSEFanout(limits: .init(keepAlive: 15), now: { clock.now })
        let id = await subscribe(fanout)
        _ = await fanout.next(id)
        clock.advance(10)
        await fanout.sendKeepAlives()
        #expect(await fanout.takePending(id).isEmpty)
        clock.advance(6)
        await fanout.sendKeepAlives()
        let messages = await fanout.takePending(id)
        #expect(messages.count == 1 && messages[0].isKeepAlive)
        #expect(messages[0].text == ": giữ kết nối\n\n")
    }

    @Test("D2: giữ kết nối dạng sự kiện có tên: trang nghe được, không có id nên không đổi Last-Event-ID")
    func namedKeepAlive() async {
        let clock = FakeClock()
        let fanout = SSEFanout(limits: .init(keepAlive: 15, keepAliveEvent: "ping"), now: { clock.now })
        let id = await subscribe(fanout)
        _ = await fanout.next(id)
        clock.advance(16)
        await fanout.sendKeepAlives()
        let messages = await fanout.takePending(id)
        #expect(messages.count == 1 && messages[0].isKeepAlive)
        #expect(messages[0].text == "event: ping\ndata: {}\n\n")
        #expect(!messages[0].text.contains("id:"))
        // Trình đọc SSE của app vẫn nhận ra (không phải sự kiện state/resync).
        #expect(SSEMessage.keepAlive(event: "a\nb").text == "event: a b\ndata: {}\n\n")
        #expect(SSEFanout.Limits(keepAliveEvent: "").keepAliveEvent == nil)
    }

    @Test("Định dạng SSE: xuống dòng trong data bị làm phẳng, không bẻ được sự kiện")
    func format() {
        let message = SSEMessage(sequence: 7, event: "state", data: "{\"a\":1}\nevent: giả\n\ndata: x")
        #expect(message.text.hasPrefix("id: 7\nevent: state\ndata: "))
        #expect(message.text.hasSuffix("\n\n"))
        #expect(message.text.components(separatedBy: "\n\n").count == 2)
    }
}
