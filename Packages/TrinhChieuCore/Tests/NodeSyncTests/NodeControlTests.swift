import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.7: tuỳ chọn máy con, Ảnh thử, vị trí video, rời máy chủ, trần luồng")
struct NodeControlTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    let clock = FakeNodeClock()

    func makeHub() -> NodeHub {
        let clock = clock
        return NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
    }

    // MARK: - Mã hoá, tương thích ngược

    @Test("NodeOptions: JSON ổn định; thiếu, hỏng, giá trị lạ về mặc định")
    func optionsCoding() throws {
        let line = try #require(NodeCoding.encodeLine(NodeOptions(audio: true, onMasterExit: .black)))
        print("TM7-JSON config " + line)
        #expect(line == "{\"audio\":true,\"onMasterExit\":\"black\"}")
        #expect(NodeCoding.decode(NodeOptions.self, from: "{}") == NodeOptions())
        #expect(
            NodeCoding.decode(NodeOptions.self, from: "{\"audio\":\"x\",\"onMasterExit\":\"fade\",\"later\":1}")
                == NodeOptions())
    }

    @Test("NodeTestPattern: kẹp thời hạn và số màn; mục hỏng bỏ")
    func testPatternCoding() throws {
        let line = try #require(NodeCoding.encodeLine(NodeTestPattern(displays: ["D1"], seconds: 30)))
        print("TM7-JSON testPattern " + line)
        #expect(line == "{\"displays\":[\"D1\"],\"seconds\":30}")
        #expect(NodeTestPattern(displays: ["D1"], seconds: 9_999).seconds == NodeTestPattern.maxSeconds)
        #expect(NodeTestPattern(displays: ["D1"], seconds: .nan).seconds == NodeTestPattern.defaultSeconds)
        let many = NodeTestPattern(displays: (0..<20).map { "D\($0)" })
        #expect(many.displays.count == NodeTestPattern.maxDisplays)
        let lenient = NodeCoding.decode(NodeTestPattern.self, from: "{\"displays\":[\"\",\"D2\"],\"seconds\":-5}")
        #expect(lenient == NodeTestPattern(displays: ["D2"], seconds: 0))
    }

    @Test("NodeVideoClock: mục hỏng chỉ bỏ mục đó; vị trí âm thành 0; trần 16 mục")
    func videoClockCoding() throws {
        let id = UUID(hashing: "play:v")
        let clock = NodeVideoClock(at: F.t0, items: [NodeVideoClockItem(playbackID: id, position: 12.5)])
        let line = try #require(NodeCoding.encodeLine(clock))
        print("TM7-JSON videoClock " + line)
        let raw =
            "{\"at\":1800000000000,\"items\":[{\"playbackID\":\"nope\"},{\"playbackID\":\"\(id.uuidString)\","
            + "\"position\":-3,\"paused\":false}]}"
        let decoded = try #require(NodeCoding.decode(NodeVideoClock.self, from: raw))
        #expect(decoded.items == [NodeVideoClockItem(playbackID: id, position: 0)])
        let big = NodeVideoClock(
            at: F.t0, items: (0..<40).map { NodeVideoClockItem(playbackID: UUID(hashing: "\($0)"), position: 1) })
        #expect(big.items.count == NodeVideoClock.maxItems)
    }

    @Test("NodeMediaReport: brokenCount chỉ ghi khi có; báo cáo cũ không có trường vẫn đọc")
    func brokenCount() throws {
        let plain = NodeMediaReport(manifestVersion: 2, bytesRemaining: 0, missingCount: 1, overBudgetCount: 0)
        #expect(NodeCoding.encodeLine(plain)?.contains("brokenCount") == false)
        let broken = NodeMediaReport(
            manifestVersion: 2, bytesRemaining: 0, missingCount: 1, overBudgetCount: 0, brokenCount: 1)
        let line = try #require(NodeCoding.encodeLine(broken))
        #expect(NodeCoding.decode(NodeMediaReport.self, from: line)?.brokenCount == 1)
        let old = "{\"bytesRemaining\":0,\"manifestVersion\":2,\"missingCount\":1,\"overBudgetCount\":0}"
        #expect(NodeCoding.decode(NodeMediaReport.self, from: old) == plain)
    }

    // MARK: - Máy chủ

    @Test("Hub: lời chào có config, testPattern khi đã đặt; đổi thì phát; trùng thì không")
    func hubGreeting() async throws {
        let hub = makeHub()
        await hub.publish(F.publication(3, stage: 1), now: F.t0)
        // Chưa đặt: lời chào như cũ (node-replay giữ nguyên đầu ra mẫu).
        let plain = try #require(
            await hub.subscribe(
                nodeID: F.nodeA, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: nil,
                resumeEpoch: nil, now: F.t0))
        #expect(
            await hub.takePending(plain).map(\.event) == [
                NodeEventName.hello, NodeEventName.assign, NodeEventName.scene,
            ])
        await hub.setOptions(NodeOptions(audio: true))
        await hub.setOptions(NodeOptions(audio: true))
        await hub.setTestPattern(NodeTestPattern(displays: ["D1"]), for: F.nodeA)
        let live = await hub.takePending(plain)
        #expect(live.map(\.event) == [NodeEventName.config, NodeEventName.testPattern])
        #expect(NodeCoding.decode(NodeOptions.self, from: live[0].data)?.audio == true)
        // Nối mới lại: lời chào mang cả hai.
        let fresh = try #require(
            await hub.subscribe(
                nodeID: F.nodeA, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: nil,
                resumeEpoch: nil, now: F.t0))
        #expect(
            await hub.takePending(fresh).map(\.event) == [
                NodeEventName.hello, NodeEventName.assign, NodeEventName.config, NodeEventName.testPattern,
                NodeEventName.scene,
            ])
        // Tắt Ảnh thử: gửi tin rỗng một lần.
        await hub.setTestPattern(NodeTestPattern(displays: []), for: F.nodeA)
        await hub.setTestPattern(NodeTestPattern(displays: []), for: F.nodeA)
        let off = await hub.takePending(fresh)
        #expect(off.map(\.event) == [NodeEventName.testPattern])
        #expect(await hub.testPattern(for: F.nodeA) == nil)
    }

    @Test("Hub: videoClock chỉ tới máy con có luồng mở, không gửi khi rỗng")
    func hubVideoClock() async throws {
        let hub = makeHub()
        let sub = try #require(
            await hub.subscribe(
                nodeID: F.nodeA, assignment: NodeAssignment(), lastEventID: nil, resumeEpoch: nil, now: F.t0))
        _ = await hub.takePending(sub)
        await hub.publishVideoClock(NodeVideoClock(at: F.t0, items: []))
        #expect(await hub.takePending(sub).isEmpty)
        let item = NodeVideoClockItem(playbackID: UUID(hashing: "x"), position: 3)
        await hub.publishVideoClock(NodeVideoClock(at: F.t0, items: [item]))
        let messages = await hub.takePending(sub)
        #expect(messages.map(\.event) == [NodeEventName.videoClock])
        await hub.unsubscribe(sub)
        await hub.publishVideoClock(NodeVideoClock(at: F.t0, items: [item]))
    }

    @Test("POST /node/leave: gỡ máy con ngay (mã chết); thiếu mã 401; GET 405")
    func leaveRoute() async throws {
        let router = NodeRouterTests().makeRouter()
        let token = await NodeRouterTests().pair(router)
        let peer = NodePeer(address: "192.168.1.50", isLocal: true)
        let wrong = await router.respond(
            to: HTTPRequest(method: "GET", path: "/node/leave", headers: [:], body: []), from: peer, now: F.t0)
        #expect(wrong.status == 405)
        let anonymous = await router.respond(
            to: HTTPRequest(method: "POST", path: "/node/leave", headers: [:], body: []), from: peer, now: F.t0)
        #expect(anonymous.status == 401)
        let left = await router.respond(
            to: HTTPRequest(
                method: "POST", path: "/node/leave", headers: ["authorization": "Bearer " + token], body: []),
            from: peer, now: F.t0)
        #expect(left.status == 200)
        #expect(await router.registry.nodes.isEmpty)
        let after = await router.respond(
            to: HTTPRequest(
                method: "POST", path: "/node/report", headers: ["authorization": "Bearer " + token], body: []),
            from: peer, now: F.t0)
        #expect(after.status == 401)
    }

    @Test("Lịch Ảnh thử ở máy chủ: bấm bật, bấm lần nữa tắt, tự tắt sau thời hạn")
    func schedule() {
        var schedule = NodeTestPatternSchedule(lifetime: 30)
        let on = schedule.toggle(F.nodeA, display: "D1", now: F.t0)
        #expect(on.displays == ["D1"])
        #expect(on.seconds == 30)
        #expect(schedule.isOn(F.nodeA, display: "D1", now: F.t0 + 10))
        let two = schedule.toggle(F.nodeA, display: "D2", now: F.t0 + 10)
        #expect(two.displays == ["D1", "D2"])
        let off = schedule.toggle(F.nodeA, display: "D1", now: F.t0 + 11)
        #expect(off.displays == ["D2"])
        #expect(schedule.expire(now: F.t0 + 20).isEmpty)
        let expired = schedule.expire(now: F.t0 + 41)
        #expect(expired[F.nodeA]?.displays == [])
        #expect(schedule.entries.isEmpty)
    }

    // MARK: - Máy con

    @Test("NodeClient: config, testPattern, videoClock thành việc; tin hỏng bị bỏ và đếm")
    func clientEffects() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        let options = H.json(NodeOptions(audio: true, onMasterExit: .black))
        let pattern = H.json(NodeTestPattern(displays: ["D1"], seconds: 10))
        let clock = H.json(
            NodeVideoClock(at: F.t0, items: [NodeVideoClockItem(playbackID: UUID(hashing: "v"), position: 2)]))
        let effects = harness.send(
            .streamBytes(
                stream, H.sse([(3, "config", options), (4, "testPattern", pattern), (5, "videoClock", clock)])))
        #expect(effects.contains(.options(NodeOptions(audio: true, onMasterExit: .black))))
        #expect(effects.contains(.testPattern(NodeTestPattern(displays: ["D1"], seconds: 10))))
        #expect(effects.contains { if case .videoClock = $0 { true } else { false } })
        let before = harness.client.ignoredEvents
        harness.send(.streamBytes(stream, H.sse([(6, "videoClock", "{\"items\":[]}"), (7, "config", "[]")])))
        #expect(harness.client.ignoredEvents == before + 2)
        #expect(harness.client.phase == .online)
    }

    @Test("NodeClient: lời báo rời có mã thiết bị; chưa ghép thì không có")
    func leaveRequest() throws {
        var fresh = ClientHarness()
        #expect(fresh.client.leaveRequest() == nil)
        fresh.send(.start(savedToken: nil, savedMasterID: nil))
        #expect(fresh.client.leaveRequest() == nil)
        var harness = ClientHarness()
        _ = harness.online()
        let request = try #require(harness.client.leaveRequest())
        #expect(request.method == "POST")
        #expect(request.path == "/node/leave")
        #expect(request.headers["Authorization"] == "Bearer " + H.token)
    }

    @Test("Ảnh thử ở máy con: thay cả trạng thái, tự tắt khi hết hạn")
    func testPatternState() {
        var state = NodeTestPatternState()
        state.apply(NodeTestPattern(displays: ["D1", "D2"], seconds: 5), now: 100)
        let first = state.active(now: 101)
        #expect(first == ["D1", "D2"])
        #expect(state.secondsLeft(now: 101.2) == 4)
        state.apply(NodeTestPattern(displays: ["D2"], seconds: 5), now: 102)
        let second = state.active(now: 103)
        #expect(second == ["D2"])
        let expired = state.active(now: 107)
        #expect(expired.isEmpty)
        #expect(state.secondsLeft(now: 107) == nil)
        state.apply(NodeTestPattern(displays: ["D1"], seconds: 0), now: 108)
        let zero = state.active(now: 108)
        #expect(zero.isEmpty)
        let text = NodeModeText.testPattern(
            nodeName: "Máy sảnh",
            display: NodeDisplay(id: "D1", name: "Tivi sảnh", pixelSize: PixelSize(width: 1920, height: 1080)),
            index: 0, count: 2, content: .output(.program), masterName: "Máy chủ", seconds: 12)
        #expect(text.screenLine == "Màn 1 / 2 · Tivi sảnh")
        #expect(text.roleLine.hasSuffix("1920 × 1080"))
        #expect(text.footer == "Từ máy chủ Máy chủ · tự tắt sau 12 giây")
    }

    @Test("Trần luồng SSE: vượt thì báo một lần và giữ trạng thái vượt; xử lý xong thì giảm")
    func backlog() {
        var backlog = NodeStreamBacklog(limit: 100)
        let first = backlog.received(60)
        #expect(first)
        backlog.consumed(50)
        #expect(backlog.pending == 10)
        let second = backlog.received(90)
        #expect(second)
        let over = backlog.received(1)
        #expect(!over)
        #expect(backlog.overflowed)
        backlog.consumed(1_000)
        let after = backlog.received(1)
        #expect(!after)
        #expect(backlog.pending == 0)
    }
}
