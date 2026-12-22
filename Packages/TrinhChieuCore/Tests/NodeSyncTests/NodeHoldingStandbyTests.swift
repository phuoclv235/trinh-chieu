import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

/// Trang chờ (TM.18) khi có máy dự phòng (TM.11): máy chủ nhiệm kỳ thấp không được tính là "nghe được máy chủ".
@Suite("TM.18, TM.11: Trang chờ và máy chủ cũ")
struct NodeHoldingStandbyTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    private static func hello(_ term: Int, epoch: UUID) -> String {
        H.json(NodeHello(masterID: F.masterID, masterName: "Máy chủ", epoch: epoch, now: F.t0, term: term))
    }

    private static let config: String = {
        var value = NodeOptions()
        value.link = .far
        return H.json(value)
    }()

    /// Máy con đường xa, đang theo máy dự phòng đã nhận quyền (nhiệm kỳ `term`), Trang chờ cấp sẵn sau 30 giây.
    private static func following(term: Int = 7) -> (ClientHarness, NodeRequestID) {
        var harness = H()
        let stream = harness.online()
        harness.send(
            .streamBytes(
                stream,
                H.sse([
                    (3, "hello", hello(term, epoch: F.epochB)),
                    (4, "assign", H.json(NodeAssignment(displays: ["D1": .program]))), (5, "config", config),
                    (6, "scene", F.json(F.scene(1, [F.textLayer("Trang 1")]), epoch: F.epochB)),
                ])))
        #expect(harness.client.highestTerm == term)
        return (harness, stream)
    }

    private static func lose(_ harness: inout ClientHarness, _ stream: NodeRequestID) {
        harness.send(.streamClosed(stream))
    }

    /// Lần nối kế tiếp được trả `200`; trả mã luồng.
    private static func reopen(_ harness: inout ClientHarness, after: TimeInterval = 0) throws -> NodeRequestID {
        let stream = try #require(harness.send(.timerFired(.reconnect), after: after).streams.first?.id)
        harness.send(.streamOpened(stream))
        return stream
    }

    @Test("Đang hiện Trang chờ, máy chủ cũ trả lời: giữ Trang chờ dù lời chào tới chậm; máy đúng về thì thôi ngay")
    func keepsHolding() throws {
        var (harness, stream) = Self.following()
        Self.lose(&harness, stream)
        #expect(harness.send(.timerFired(.holding), after: 30).holdings == ["hiện"])

        let old = try Self.reopen(&harness)
        // Lời chào của máy cũ còn trên đường (đường xa phải gửi lại gói): chưa biết là ai thì chưa thôi.
        #expect(harness.send(.timerFired(.holding), after: 1).holdings.isEmpty)
        let refused = harness.send(
            .streamBytes(old, H.sse([(1, "hello", Self.hello(6, epoch: F.epochA))])), after: 0.2)
        #expect(refused.contains(.staleMaster(term: 6)))
        #expect(refused.holdings.isEmpty && refused.timer(.holding) == nil)
        #expect(harness.client.isHolding)

        let back = try Self.reopen(&harness, after: 5)
        let shown = harness.send(
            .streamBytes(
                back,
                H.sse([
                    (1, "hello", Self.hello(7, epoch: F.epochB)),
                    (2, "scene", F.json(F.scene(2, [F.textLayer("Trang 2")]), epoch: F.epochB)),
                ])))
        #expect(shown.holdings == ["thôi"] && shown.presented.map(\.revision) == [2])
    }

    @Test("Máy chủ cũ cứ trả lời rồi bị từ chối: vẫn đủ 30 giây thì hiện Trang chờ, sau đó giữ nguyên")
    func staleMasterDoesNotResetTimer() throws {
        var (harness, stream) = Self.following()
        Self.lose(&harness, stream)
        let start = harness.time
        var due = start + 30
        var shown: [TimeInterval] = []
        var left = 0
        while harness.time < start + 120 {
            let old = try Self.reopen(&harness, after: 2)
            // Yêu cầu đo đồng hồ, báo cáo gửi lúc mở luồng cũng được máy cũ trả lời.
            let effects = harness.send(
                .streamBytes(old, H.sse([(1, "hello", Self.hello(6, epoch: F.epochA))])), after: 0.05)
            #expect(effects.contains(.staleMaster(term: 6)))
            guard harness.time >= due else {
                continue
            }
            let fired = harness.send(.timerFired(.holding))
            shown += fired.holdings.filter { $0 == "hiện" }.map { _ in harness.time - start }
            left += fired.holdings.filter { $0 == "thôi" }.count
            due = fired.timer(.holding).map { harness.time + $0 } ?? .infinity
        }
        #expect(shown.count == 1 && (shown.first ?? 0) < 33, "\(shown)")
        #expect(left == 0)
    }

    @Test("Máy chủ mới đã báo thoát: máy chủ cũ trả lời không làm Trang chờ hiện ra")
    func byeStays() throws {
        var (harness, stream) = Self.following()
        harness.send(.streamBytes(stream, H.sse([(7, "bye", #"{"reason":"shutdown"}"#)])))
        let old = try Self.reopen(&harness)
        harness.send(.streamBytes(old, H.sse([(1, "hello", Self.hello(6, epoch: F.epochA))])))
        #expect(harness.send(.timerFired(.holding), after: 600).holdings.isEmpty)
    }

    @Test("Nối tiếp đúng máy chủ mà chưa có gì mới: thôi Trang chờ sau dòng giữ kết nối đầu tiên")
    func silentResume() throws {
        var (harness, stream) = Self.following()
        Self.lose(&harness, stream)
        #expect(harness.send(.timerFired(.holding), after: 30).holdings == ["hiện"])
        let same = try Self.reopen(&harness)
        #expect(harness.send(.timerFired(.holding), after: 1).holdings.isEmpty)
        harness.send(.streamBytes(same, Data(SSEMessage.keepAlive.text.utf8)), after: 14)
        #expect(harness.send(.timerFired(.holding), after: 1).holdings == ["thôi"])
    }

    @Test("Nối tiếp được trước hạn 30 giây mà chưa có gì mới: không hiện Trang chờ dù quá hạn")
    func silentResumeBeforeDeadline() throws {
        var (harness, stream) = Self.following()
        Self.lose(&harness, stream)
        let same = try Self.reopen(&harness, after: 20)
        let waiting = harness.send(.timerFired(.holding), after: 11)
        #expect(waiting.holdings.isEmpty && waiting.timer(.holding) == 1)
        harness.send(.streamBytes(same, Data(SSEMessage.keepAlive.text.utf8)), after: 0.5)
        let later = harness.send(.timerFired(.holding), after: 0.5)
        #expect(later.holdings.isEmpty && (later.timer(.holding) ?? 0) > 29)
    }

    @Test("Chưa từng có máy dự phòng (nhiệm kỳ 0): luồng vừa mở là nghe được, như trước")
    func withoutStandby() throws {
        var (harness, stream) = Self.following(term: 0)
        Self.lose(&harness, stream)
        #expect(harness.send(.timerFired(.holding), after: 30).holdings == ["hiện"])
        _ = try Self.reopen(&harness)
        #expect(harness.send(.timerFired(.holding), after: 1).holdings == ["thôi"])
    }

    @Test("Hub thật: máy chủ cũ mở đầu bằng hello nên bị từ chối; nối tiếp đúng máy thì không có hello")
    func realHubs() async throws {
        func bytes(_ hub: NodeHub, lastEventID: Int?) async throws -> Data {
            let subscription = try #require(
                await hub.subscribe(
                    nodeID: F.nodeA, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: lastEventID,
                    resumeEpoch: F.epochB, now: F.t0))
            return Data(await hub.takePending(subscription).map(\.text).joined().utf8)
        }
        let old = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, term: 6)
        let new = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochB, term: 7)
        var harness = H()
        var stream = harness.online()
        let greeting = try await bytes(new, lastEventID: nil)
        harness.send(.streamBytes(stream, greeting))
        harness.send(.streamBytes(stream, H.sse([(3, "config", Self.config)])))
        #expect(harness.client.highestTerm == 7)
        Self.lose(&harness, stream)
        #expect(harness.send(.timerFired(.holding), after: 30).holdings == ["hiện"])

        stream = try Self.reopen(&harness)
        let refused = harness.send(.streamBytes(stream, try await bytes(old, lastEventID: 3)))
        #expect(refused.contains(.staleMaster(term: 6)) && refused.holdings.isEmpty)
        #expect(harness.client.isHolding)
        var parser = SSEParser()
        #expect(parser.feed(greeting).first?.event == NodeEventName.hello)
        let last = try #require(parser.lastEventID)
        #expect(try await bytes(new, lastEventID: last).isEmpty)
    }
}
