import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.10: phụ đề lớp hiệu ứng trên máy con")
struct NodeCaptionsTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    let clock = FakeNodeClock()

    func makeHub() -> NodeHub {
        let clock = clock
        return NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
    }

    static let placement = NodeCaptions.Placement(
        frame: PixelRect(x: 96, y: 760, width: 1728, height: 280), canvas: PixelSize(width: 1920, height: 1080))

    static func sample(_ text: String = "Dòng 1", only: String? = nil) -> NodeCaptions {
        NodeCaptions(vietnamese: [text], english: ["Line 1"], only: only, paragraph: true, placement: placement)
    }

    func subscribe(
        _ hub: NodeHub, _ nodeID: NodeID, _ assignment: NodeAssignment
    ) async throws -> NodeHub.Subscription {
        try #require(
            await hub.subscribe(
                nodeID: nodeID, assignment: assignment, lastEventID: nil, resumeEpoch: nil, now: F.t0))
    }

    // MARK: - Mã hoá

    @Test("NodeCaptions: JSON ổn định, vòng kín; only, placement tuỳ chọn; off chỉ một khoá")
    func coding() throws {
        let line = try #require(NodeCoding.encodeLine(Self.sample(only: "vi")))
        print("TM10-JSON captions " + line)
        let expected: String =
            "{\"en\":[\"Line 1\"],\"only\":\"vi\",\"paragraph\":true,\"placement\":{\"canvas\":{\"height\":1080,"
            + "\"width\":1920},\"frame\":{\"height\":280,\"width\":1728,\"x\":96,\"y\":760}},\"vi\":[\"Dòng 1\"]}"
        #expect(line == expected)
        #expect(NodeCoding.decode(NodeCaptions.self, from: line) == Self.sample(only: "vi"))
        let hidden = NodeCaptions(vietnamese: ["Dòng 1"], english: [], placement: nil)
        let hiddenLine = try #require(NodeCoding.encodeLine(hidden))
        #expect(hiddenLine == "{\"en\":[],\"paragraph\":false,\"vi\":[\"Dòng 1\"]}")
        #expect(NodeCoding.decode(NodeCaptions.self, from: hiddenLine) == hidden)
        #expect(!hidden.isVisible)
        #expect(NodeCoding.encodeLine(NodeCaptions.off) == "{\"off\":true}")
        #expect(NodeCoding.decode(NodeCaptions.self, from: "{\"off\":true,\"vi\":[\"x\"]}") == .off)
        #expect(Self.sample().isVisible)
        #expect(!NodeCaptions.off.isVisible)
    }

    @Test("NodeCaptions: giải mã khoan dung, trần dòng và ký tự, vùng hỏng là ẩn, ngôn ngữ lạ là hai chiều")
    func lenient() throws {
        let decoded = try #require(
            NodeCoding.decode(
                NodeCaptions.self,
                from: "{\"vi\":3,\"en\":[\"Line 1\"],\"only\":\"fr\",\"paragraph\":\"x\",\"placement\":{\"frame\":1},"
                    + "\"later\":true}"))
        #expect(decoded == NodeCaptions(vietnamese: [], english: ["Line 1"], placement: nil))
        let zeroCanvas = NodeCaptions.Placement(frame: .zero, canvas: PixelSize(width: 0, height: 1080))
        #expect(NodeCaptions(vietnamese: [], english: [], placement: zeroCanvas).placement == nil)
        let infinite = NodeCaptions.Placement(
            frame: PixelRect(x: .infinity, y: 0, width: 1, height: 1), canvas: PixelSize.fullHD)
        #expect(NodeCaptions(vietnamese: [], english: [], placement: infinite).placement == nil)
        let many = NodeCaptions(
            vietnamese: (0..<100).map { "Dòng \($0)" }, english: [String(repeating: "a", count: 10_000)],
            placement: Self.placement)
        #expect(many.vietnamese.count == NodeCaptions.maxLines)
        #expect(many.vietnamese.last == "Dòng 99")
        #expect(many.english.first?.count == NodeCaptions.maxLineLength)
        #expect(NodeCoding.decode(NodeCaptions.self, from: "[]") == nil)
    }

    @Test("NodeSceneSnapshot: không có phụ đề thì không có khoá (máy con bản cũ không thấy khác)")
    func snapshotCompatible() throws {
        let plain = try #require(NodeCoding.encodeLine(NodeSceneSnapshot(epoch: F.epochA, scenes: [])))
        #expect(!plain.contains("captions"))
        let with = try #require(
            NodeCoding.encodeLine(NodeSceneSnapshot(epoch: F.epochA, scenes: [], captions: Self.sample())))
        #expect(with.contains("\"captions\":{"))
        #expect(NodeCoding.decode(NodeSceneSnapshot.self, from: with)?.captions == Self.sample())
    }

    // MARK: - Máy chủ

    @Test("Hub: chưa đặt thì lời chào như cũ; chỉ máy con có Đầu ra chính nhận; trùng thì không phát")
    func hubFilterAndDedupe() async throws {
        let hub = makeHub()
        await hub.publish(F.publication(3, stage: 1), now: F.t0)
        let program = try await subscribe(hub, F.nodeA, NodeAssignment(displays: ["D1": .program]))
        let stage = try await subscribe(hub, F.nodeB, NodeAssignment(displays: ["D1": .stage]))
        #expect(
            await hub.takePending(program).map(\.event) == [
                NodeEventName.hello, NodeEventName.assign, NodeEventName.scene,
            ])
        _ = await hub.takePending(stage)
        await hub.setCaptions(Self.sample())
        await hub.setCaptions(Self.sample())
        await hub.setCaptions(Self.sample("Dòng 2"))
        let sent = await hub.takePending(program)
        #expect(sent.map(\.event) == [NodeEventName.captions, NodeEventName.captions])
        #expect(NodeCoding.decode(NodeCaptions.self, from: sent[1].data) == Self.sample("Dòng 2"))
        #expect(await hub.takePending(stage).isEmpty)
        #expect(await hub.currentCaptions(for: F.nodeA) == Self.sample("Dòng 2"))
        #expect(await hub.currentCaptions(for: F.nodeB) == nil)
        // Phụ đề không tính vào revision của cảnh.
        #expect(await hub.currentScenes(for: F.nodeA).map(\.scene.revision) == [3])
    }

    @Test("Hub: máy con nối mới nhận gói hiện tại ngay sau cảnh, cả gói off")
    func hubReplay() async throws {
        let hub = makeHub()
        await hub.publish(F.publication(3, stage: 1), now: F.t0)
        await hub.setCaptions(Self.sample())
        let fresh = try await subscribe(hub, F.nodeA, NodeAssignment(displays: ["D1": .program]))
        let greeting = await hub.takePending(fresh)
        #expect(
            greeting.map(\.event) == [
                NodeEventName.hello, NodeEventName.assign, NodeEventName.scene, NodeEventName.captions,
            ])
        #expect(NodeCoding.decode(NodeCaptions.self, from: greeting[3].data) == Self.sample())
        await hub.setCaptions(.off)
        let again = try await subscribe(hub, F.nodeA, NodeAssignment(displays: ["D1": .program]))
        #expect(await hub.takePending(again).last?.data == "{\"off\":true}")
    }

    @Test("Hub: đổi vai giữa chừng: được gán Đầu ra chính thì nhận gói hiện tại sau cảnh; mất vai thì thôi nhận")
    func hubRoleChange() async throws {
        let hub = makeHub()
        await hub.publish(F.publication(3, stage: 1), now: F.t0)
        await hub.setCaptions(Self.sample())
        let sub = try await subscribe(hub, F.nodeA, NodeAssignment(displays: ["D1": .stage]))
        let greeting: [String] = await hub.takePending(sub).map(\.event)
        #expect(!greeting.contains(NodeEventName.captions))
        await hub.assignmentChanged(
            nodeID: F.nodeA, assignment: NodeAssignment(displays: ["D1": .stage, "D2": .program]), now: F.t0)
        #expect(
            await hub.takePending(sub).map(\.event) == [
                NodeEventName.assign, NodeEventName.scene, NodeEventName.captions,
            ])
        await hub.assignmentChanged(nodeID: F.nodeA, assignment: NodeAssignment(displays: ["D1": .stage]), now: F.t0)
        _ = await hub.takePending(sub)
        await hub.setCaptions(Self.sample("Dòng 2"))
        #expect(await hub.takePending(sub).isEmpty)
    }

    @Test("GET /node/scene trả kèm phụ đề cho máy con có Đầu ra chính")
    func sceneRoute() async throws {
        let tests = NodeRouterTests()
        let router = tests.makeRouter()
        let token = await tests.pair(router)
        await router.hub.publish(F.publication(3, stage: 1), now: F.t0)
        _ = await router.hub.subscribe(
            nodeID: F.nodeA, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: nil,
            resumeEpoch: nil, now: F.t0)
        await router.hub.setCaptions(Self.sample())
        let reply = await router.respond(
            to: tests.request("GET", "/node/scene", token: token),
            from: NodePeer(address: "192.168.1.50", isLocal: true),
            now: F.t0)
        #expect(reply.status == 200)
        let snapshot = try #require(NodeCoding.decode(NodeSceneSnapshot.self, from: tests.text(reply)))
        #expect(snapshot.captions == Self.sample())
    }

    // MARK: - Máy con

    @Test("NodeClient: captions thành việc; khối dồn chỉ áp gói cuối, không cắt việc gộp cảnh; tin hỏng bị đếm")
    func clientEffects() {
        var harness = ClientHarness()
        let stream = harness.online()
        let one = harness.send(.streamBytes(stream, H.sse([(3, "captions", H.json(Self.sample()))])))
        #expect(one.captions == [Self.sample()])
        let events: [(Int, String, String)] = [
            (4, "scene", F.json(F.scene(4, [F.textLayer("T4")]))),
            (5, "captions", H.json(Self.sample("Dòng 2"))),
            (6, "scene", F.json(F.scene(6, [F.textLayer("T6")]))),
            (7, "captions", H.json(Self.sample("Dòng 3"))),
            (8, "captions", "{\"off\":true}"),
        ]
        let block = harness.send(.streamBytes(stream, H.sse(events)))
        #expect(block.captions == [.off])
        #expect(block.presented.map(\.revision) == [6])
        let before = harness.client.ignoredEvents
        harness.send(.streamBytes(stream, H.sse([(9, "captions", "[]")])))
        #expect(harness.client.ignoredEvents == before + 1)
        #expect(harness.client.phase == .online)
    }

    @Test("NodeClient: resync lấy lại phụ đề từ GET /node/scene; máy chủ bản cũ không có khoá thì thôi")
    func clientResync() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        let first = harness.send(.streamBytes(stream, H.sse([(3, "resync", #"{"state":1}"#)])))
        let request = try #require(first.requests.first { $0.path == "/node/scene" })
        let body = H.json(NodeSceneSnapshot(epoch: F.epochA, scenes: [], captions: Self.sample()))
        let restored = harness.send(.response(request.id, status: 200, headers: [:], body: body))
        #expect(restored.captions == [Self.sample()])
        let second = harness.send(.streamBytes(stream, H.sse([(4, "resync", #"{"state":1}"#)])))
        let old = try #require(second.requests.first { $0.path == "/node/scene" })
        let oldBody = "{\"epoch\":\"\(F.epochA.uuidString)\",\"scenes\":[],\"captions\":7}"
        let fromOld = harness.send(.response(old.id, status: 200, headers: [:], body: oldBody))
        #expect(fromOld.captions.isEmpty)
    }

    @Test("NodeClient: bị thu hồi hay máy chủ mở lại (epoch mới) thì bỏ lớp phủ; chưa hiện gì thì không báo")
    func clientClears() {
        var harness = ClientHarness()
        let stream = harness.online()
        harness.send(.streamBytes(stream, H.sse([(3, "captions", H.json(Self.sample()))])))
        let restarted = harness.send(.streamBytes(stream, H.sse([(1, "hello", H.helloJSON(epoch: F.epochB))])))
        #expect(restarted.captions == [.off])
        let again = harness.send(.streamBytes(stream, H.sse([(2, "hello", H.helloJSON(epoch: F.epochA))])))
        #expect(again.captions.isEmpty)
        harness.send(.streamBytes(stream, H.sse([(3, "captions", H.json(Self.sample()))])))
        let revoked = harness.send(.streamBytes(stream, H.sse([(4, "revoked", "{\"reason\":\"revoked\"}")])))
        #expect(revoked.captions == [.off])

        var quiet = ClientHarness()
        let other = quiet.online()
        let quietRevoked = quiet.send(.streamBytes(other, H.sse([(3, "revoked", "{}")])))
        #expect(quietRevoked.captions.isEmpty)
    }

    @Test("Máy con bản cũ (không biết captions) bỏ qua sự kiện lạ, vẫn nối")
    func oldNodeIgnores() {
        // Mô phỏng máy con cũ: sự kiện tên lạ đi đúng nhánh `default` như `captions` với bản trước TM.10.
        var harness = ClientHarness()
        let stream = harness.online()
        let before = harness.client.ignoredEvents
        let effects = harness.send(.streamBytes(stream, H.sse([(3, "captionsV2", H.json(Self.sample()))])))
        #expect(effects.captions.isEmpty)
        #expect(harness.client.ignoredEvents == before + 1)
        #expect(harness.client.phase == .online)
    }

    // MARK: - Tự mờ

    @Test("NodeCaptionExpiry: đang nối giữ mãi; mất nối thì bỏ sau 10 giây kể từ mốc muộn hơn")
    func expiry() {
        var expiry = NodeCaptionExpiry()
        #expect(expiry.deadline == nil)
        expiry.received(Self.sample(), now: 100)
        #expect(!expiry.shouldDrop(now: 10_000))
        expiry.linkChanged(online: false, now: 130)
        #expect(expiry.deadline == 140)
        #expect(!expiry.shouldDrop(now: 139.9))
        #expect(expiry.shouldDrop(now: 140))
        // Mất nối lần nữa không dời mốc; gói mới tới (nối lại rồi rớt) thì tính lại.
        expiry.linkChanged(online: false, now: 135)
        #expect(expiry.deadline == 140)
        expiry.linkChanged(online: true, now: 136)
        #expect(expiry.deadline == nil)
        expiry.received(Self.sample("Dòng 2"), now: 137)
        expiry.linkChanged(online: false, now: 137.5)
        #expect(expiry.deadline == 147.5)
        // Gói ẩn hay off: không còn gì để mờ.
        expiry.received(.off, now: 138)
        #expect(expiry.deadline == nil)
        expiry.received(Self.sample(), now: 139)
        #expect(expiry.deadline == 149)
        expiry.cleared()
        #expect(!expiry.shouldDrop(now: 1_000))
        // Rớt trước rồi mới nhận gói cũ dồn lại: tính từ lúc nhận.
        var late = NodeCaptionExpiry()
        late.linkChanged(online: false, now: 50)
        late.received(Self.sample(), now: 55)
        #expect(late.deadline == 65)
    }

    @Test("NodeCaptionExpiry.observe: luồng mở mà im quá 20 giây là mất nối, tính từ lần cuối nghe được")
    func expirySilence() {
        var expiry = NodeCaptionExpiry()
        expiry.received(Self.sample(), now: 100)
        expiry.observe(online: true, lastHeard: 100, now: 115)
        #expect(expiry.deadline == nil)
        expiry.observe(online: true, lastHeard: 101, now: 121)
        #expect(expiry.deadline == 111)
        #expect(expiry.shouldDrop(now: 121))
        // Nghe lại được: giữ tiếp.
        expiry.observe(online: true, lastHeard: 122, now: 122)
        #expect(expiry.deadline == nil)
        // Pha rời online: mất nối từ lúc này.
        expiry.observe(online: false, lastHeard: 122, now: 130)
        #expect(expiry.deadline == 140)
        // Chưa từng nghe gì mà đang online (khó xảy ra): giữ.
        var fresh = NodeCaptionExpiry()
        fresh.received(Self.sample(), now: 1)
        fresh.observe(online: true, lastHeard: nil, now: 500)
        #expect(fresh.deadline == nil)
    }
}

extension [NodeClientEffect] {
    var captions: [NodeCaptions] {
        compactMap {
            if case .captions(let value) = $0 {
                return value
            }
            return nil
        }
    }
}
