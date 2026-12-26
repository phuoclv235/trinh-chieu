import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

/// TM.8: màn máy con có Cảnh đầu ra riêng (kênh riêng). Tên, màn và chữ đều là mẫu trung tính.
@Suite("TM.8: kênh cảnh và Cảnh đầu ra riêng trên máy con")
struct NodeChannelsTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    static let lookA = UUID(uuidString: "5A000000-0000-0000-0000-00000000000A")!
    static let lookB = UUID(uuidString: "5B000000-0000-0000-0000-00000000000B")!
    static let privateA = NodeChannel(target: .program, look: lookA)
    static let privateB = NodeChannel(target: .program, look: lookB)

    let clock = FakeNodeClock()

    func makeHub() -> NodeHub {
        let clock = clock
        return NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
    }

    func subscribe(
        _ hub: NodeHub, _ nodeID: NodeID, _ assignment: NodeAssignment, looks: Bool = true,
        lastEventID: Int? = nil, resumeEpoch: UUID? = nil
    ) async throws -> NodeHub.Subscription {
        try #require(
            await hub.subscribe(
                nodeID: nodeID, assignment: assignment, lastEventID: lastEventID, resumeEpoch: resumeEpoch,
                acceptsLooks: looks, now: F.t0))
    }

    /// Các cảnh trong hàng chờ: (kênh, revision, chữ đầu tiên).
    func scenes(_ messages: [SSEMessage]) -> [(NodeChannel, UInt64, String)] {
        messages.filter { $0.event == NodeEventName.scene }.compactMap { message in
            guard let envelope = NodeCoding.decode(NodeSceneEnvelope.self, from: message.data) else {
                return nil
            }
            return (envelope.channel, envelope.scene.revision, Self.firstText(envelope.scene))
        }
    }

    static func firstText(_ scene: RenderScene) -> String {
        for item in scene.layers.flatMap(\.items) {
            if case .text(let block, _) = item {
                return block.string
            }
        }
        return ""
    }

    static func lookScene(_ text: String) -> RenderScene {
        RenderScene(canvasSize: F.canvas, layers: [F.textLayer(text)])
    }

    // MARK: - Mã hoá

    @Test("NodeAssignment: không có Cảnh riêng thì JSON giống từng byte bản cũ; có thì thêm khoá looks; đọc khoan dung")
    func assignmentCoding() throws {
        let plain = NodeAssignment(displays: ["D1": .program, "D2": .stage])
        #expect(NodeCoding.encodeLine(plain) == "{\"displays\":{\"D1\":\"program\",\"D2\":\"stage\"}}")
        let old = try #require(
            NodeCoding.decode(NodeAssignment.self, from: "{\"displays\":{\"D1\":\"program\",\"D2\":\"stage\"}}"))
        #expect(old == plain)
        #expect(old.looks.isEmpty)
        #expect(old.channels == [.shared(.program), .shared(.stage)])

        let withLook = NodeAssignment(displays: ["D1": .program, "D2": .program], looks: ["D2": Self.lookA])
        let line = try #require(NodeCoding.encodeLine(withLook))
        #expect(
            line
                == "{\"displays\":{\"D1\":\"program\",\"D2\":\"program\"},\"looks\":{\"D2\":\"\(Self.lookA.uuidString)\"}}"
        )
        #expect(NodeCoding.decode(NodeAssignment.self, from: line) == withLook)
        #expect(withLook.channels == [.shared(.program), Self.privateA])
        #expect(withLook.privateChannels == [Self.privateA])
        #expect(withLook.legacyChannels == [.shared(.program)])
        #expect(withLook.targets == [.program])

        // Cảnh của màn không dùng, mã hỏng, khoá looks hỏng: bỏ riêng phần đó.
        let lenient = try #require(
            NodeCoding.decode(
                NodeAssignment.self,
                from: "{\"displays\":{\"D1\":\"program\",\"D2\":\"later\"},\"looks\":{\"D1\":\"x\",\"D9\":\""
                    + Self.lookA.uuidString + "\"}}"))
        #expect(lenient == NodeAssignment(displays: ["D1": .program]))
        #expect(
            NodeCoding.decode(NodeAssignment.self, from: "{\"displays\":{\"D1\":\"program\"},\"looks\":7}")
                == NodeAssignment(displays: ["D1": .program]))
        // Cảnh của màn không còn trong `displays` không ghi ra.
        var stale = withLook
        stale.displays["D2"] = nil
        #expect(NodeCoding.encodeLine(stale) == "{\"displays\":{\"D1\":\"program\"}}")
    }

    @Test("NodeSceneEnvelope: kênh chung giống từng byte bản cũ; kênh riêng thêm look; phần đầu đọc được kênh")
    func envelopeCoding() throws {
        let scene = F.scene(5, [F.textLayer("A")])
        let shared = try #require(
            NodeCoding.encodeLine(NodeSceneEnvelope(epoch: F.epochA, target: .program, scene: scene, sentAt: F.t0)))
        #expect(!shared.contains("look"))
        #expect(shared.hasPrefix("{\"epoch\":\"\(F.epochA.uuidString)\",\"scene\":"))
        let mine = try #require(
            NodeCoding.encodeLine(
                NodeSceneEnvelope(epoch: F.epochA, channel: Self.privateA, scene: scene, sentAt: F.t0)))
        #expect(mine.contains("\"look\":\"\(Self.lookA.uuidString)\""))
        #expect(NodeCoding.decode(NodeSceneEnvelope.self, from: mine)?.channel == Self.privateA)
        #expect(NodeCoding.decode(NodeSceneHeader.self, from: mine)?.channel == Self.privateA)
        #expect(NodeCoding.decode(NodeSceneHeader.self, from: shared)?.channel == .shared(.program))
        #expect(
            NodeCoding.encodeLine(Self.privateA) == "{\"look\":\"\(Self.lookA.uuidString)\",\"target\":\"program\"}")
        #expect(NodeCoding.encodeLine(NodeChannel.shared(.stage)) == "{\"target\":\"stage\"}")
        #expect(
            [Self.privateB, .shared(.stage), Self.privateA, .shared(.program)].sorted() == [
                .shared(.program), Self.privateA, Self.privateB, .shared(.stage),
            ])
    }

    @Test("NodeCaptions: gói kênh riêng mang look; gói chung giữ JSON cũ; off theo kênh")
    func captionsCoding() throws {
        let base = NodeCaptionsTests.sample()
        #expect(try #require(NodeCoding.encodeLine(base)).contains("look") == false)
        let place = NodeCaptions.Placement(
            frame: PixelRect(x: 0, y: 0, width: 100, height: 50), canvas: PixelSize(width: 400, height: 200))
        let mine = base.forLook(Self.lookA, placement: place)
        #expect(mine.look == Self.lookA)
        #expect(mine.placement == place)
        #expect(base.forLook(Self.lookA, placement: nil).isVisible == false)
        let line = try #require(NodeCoding.encodeLine(mine))
        #expect(NodeCoding.decode(NodeCaptions.self, from: line) == mine)
        let off = NodeCaptions.off.forLook(Self.lookA)
        let offLine = try #require(NodeCoding.encodeLine(off))
        #expect(offLine == "{\"look\":\"\(Self.lookA.uuidString)\",\"off\":true}")
        #expect(NodeCoding.decode(NodeCaptions.self, from: offLine) == off)
        // Gói chung đang ẩn: kênh riêng cũng ẩn.
        let hidden = NodeCaptions(vietnamese: ["x"], english: [], placement: nil)
        #expect(hidden.forLook(Self.lookA, placement: place).placement == nil)
    }

    // MARK: - Máy chủ

    @Test("Hub: máy con chỉ nhận kênh được gán; máy con bản cũ nhận vai gốc thay cho Cảnh riêng")
    func onlyAssignedChannels() async throws {
        let hub = makeHub()
        let a = try await subscribe(
            hub, F.nodeA, NodeAssignment(displays: ["D1": .program, "D2": .program], looks: ["D2": Self.lookA]))
        let b = try await subscribe(hub, F.nodeB, NodeAssignment(displays: ["D1": .program], looks: ["D1": Self.lookB]))
        let old = try await subscribe(
            hub, F.node(3), NodeAssignment(displays: ["D1": .program], looks: ["D1": Self.lookA]), looks: false)
        for subscription in [a, b, old] {
            _ = await hub.takePending(subscription)
        }
        #expect(await hub.privateChannels == [Self.privateA, Self.privateB])
        await hub.publish(F.publication(1, stage: 1), now: F.t0)
        await hub.publish(
            lookScenes: [Self.privateA: Self.lookScene("Lời A"), Self.privateB: Self.lookScene("Lời B")], now: F.t0)
        let gotA = scenes(await hub.takePending(a))
        let gotB = scenes(await hub.takePending(b))
        let gotOld = scenes(await hub.takePending(old))
        #expect(gotA.map(\.0) == [.shared(.program), Self.privateA])
        #expect(gotA.last?.2 == "Lời A")
        #expect(gotB.map(\.0) == [Self.privateB])
        #expect(gotOld.map(\.0) == [.shared(.program)])

        // Kênh chưa ai được gán: hub bỏ qua.
        let stray = NodeChannel(target: .stage, look: Self.lookA)
        await hub.publish(lookScenes: [stray: Self.lookScene("lạc")], now: F.t0)
        #expect(await hub.publishedScene(for: stray) == nil)

        // Phía máy con: cổng của máy hiểu kênh riêng chỉ áp kênh được gán.
        var gate = NodeSceneGate(assignedChannels: [Self.privateB])
        let mine =
            NodeCoding.encodeLine(
                NodeSceneEnvelope(epoch: F.epochA, channel: Self.privateA, scene: F.scene(1, []), sentAt: F.t0)) ?? ""
        #expect(gate.receive(mine, hasMedia: { _ in true }) == .unassigned)
    }

    @Test("revision đếm riêng theo kênh; cùng nội dung không tăng, không gửi; không ảnh hưởng vai gốc")
    func revisionPerChannel() async throws {
        let hub = makeHub()
        let a = try await subscribe(
            hub, F.nodeA, NodeAssignment(displays: ["D1": .program, "D2": .program], looks: ["D2": Self.lookA]))
        let b = try await subscribe(hub, F.nodeB, NodeAssignment(displays: ["D1": .stage], looks: ["D1": Self.lookB]))
        _ = await hub.takePending(a)
        _ = await hub.takePending(b)
        let stageB = NodeChannel(target: .stage, look: Self.lookB)
        await hub.publish(lookScenes: [Self.privateA: Self.lookScene("1")], now: F.t0)
        await hub.publish(lookScenes: [Self.privateA: Self.lookScene("2")], now: F.t0)
        await hub.publish(lookScenes: [Self.privateA: Self.lookScene("2")], now: F.t0)
        var withRevision = Self.lookScene("2")
        withRevision.revision = 99
        await hub.publish(lookScenes: [Self.privateA: withRevision], now: F.t0)
        await hub.publish(F.publication(40, stage: 40), now: F.t0)
        await hub.publish(lookScenes: [Self.privateA: Self.lookScene("3"), stageB: Self.lookScene("x")], now: F.t0)
        let gotA = scenes(await hub.takePending(a)).filter { $0.0 == Self.privateA }
        #expect(gotA.map(\.1) == [1, 2, 3])
        #expect(await hub.publishedScene(for: .shared(.program))?.revision == 40)
        let gotB = scenes(await hub.takePending(b))
        #expect(gotB.count == 1)
        // Kênh mới bắt đầu sau số lớn nhất từng cấp: gán lại sau khi bị quên cũng không lùi.
        #expect((gotB.first?.1 ?? 0) > 3)
    }

    @Test("Đổi kênh giữa chừng: nhận ngay cảnh của kênh mới (đã có), về kênh chung nhận ngay cảnh chung")
    func switchChannel() async throws {
        let router = NodeRouterTests().makeRouter()
        let hub = router.hub
        let registry = router.registry
        for nodeID in [F.nodeA, F.nodeB] {
            _ = await registry.requestPairing(
                nodeID: nodeID, name: "Máy", code: "123456", app: F.app, address: nil, displays: [], now: F.t0)
            if let request = await registry.pendingRequests(now: F.t0).first(where: { $0.nodeID == nodeID }) {
                _ = await registry.approve(requestID: request.requestID, typedCode: "123456", now: F.t0)
            }
        }
        #expect(
            await router.setChannel(nodeID: F.nodeB, displayID: "D1", channel: Self.privateB, now: F.t0) == .applied)
        #expect(await router.setAssignment(nodeID: F.nodeA, displayID: "D1", target: .program, now: F.t0))
        let a = try await subscribe(hub, F.nodeA, try #require(await registry.node(F.nodeA)?.assignment))
        _ = await hub.takePending(a)
        await hub.publish(F.publication(7, stage: 1), now: F.t0)
        await hub.publish(lookScenes: [Self.privateB: Self.lookScene("Lời B")], now: F.t0)
        _ = await hub.takePending(a)

        #expect(
            await router.setChannel(nodeID: F.nodeA, displayID: "D1", channel: Self.privateB, now: F.t0) == .applied)
        let switched = await hub.takePending(a)
        #expect(switched.first?.event == NodeEventName.assign)
        #expect(scenes(switched).map(\.0) == [Self.privateB])
        #expect(scenes(switched).first?.2 == "Lời B")
        // Đổi vai gốc giữ Cảnh riêng của màn.
        #expect(await router.setAssignment(nodeID: F.nodeA, displayID: "D1", target: .stage, now: F.t0))
        #expect(
            await registry.node(F.nodeA)?.assignment.channel(for: "D1") == NodeChannel(target: .stage, look: Self.lookB)
        )
        #expect(
            await router.setChannel(nodeID: F.nodeA, displayID: "D1", channel: .shared(.program), now: F.t0) == .applied
        )
        let back = scenes(await hub.takePending(a))
        #expect(back.map(\.0) == [.shared(.program)])
        #expect(back.first?.1 == 7)
        // Không dùng: bỏ cả Cảnh riêng.
        #expect(await router.setChannel(nodeID: F.nodeB, displayID: "D1", channel: nil, now: F.t0) == .applied)
        #expect(await registry.node(F.nodeB)?.assignment == NodeAssignment())
        #expect(await hub.privateChannels.isEmpty)
    }

    @Test("Trần 4 kênh riêng trên cả hệ thống: kênh thứ năm bị từ chối có lỗi rõ, không đổi gì")
    func privateChannelCap() async throws {
        let router = NodeRouterTests().makeRouter()
        let registry = router.registry
        for nodeID in [F.nodeA, F.nodeB] {
            _ = await registry.requestPairing(
                nodeID: nodeID, name: "Máy", code: "123456", app: F.app, address: nil, displays: [], now: F.t0)
            if let request = await registry.pendingRequests(now: F.t0).first(where: { $0.nodeID == nodeID }) {
                _ = await registry.approve(requestID: request.requestID, typedCode: "123456", now: F.t0)
            }
        }
        let looks = (1...5).map { UUID(uuidString: String(format: "5C000000-0000-0000-0000-%012d", $0))! }
        for index in 0..<3 {
            let channel = NodeChannel(target: .program, look: looks[index])
            #expect(
                await router.setChannel(nodeID: F.nodeA, displayID: "D\(index)", channel: channel, now: F.t0)
                    == .applied)
        }
        let fourth = NodeChannel(target: .stage, look: looks[3])
        #expect(await router.setChannel(nodeID: F.nodeB, displayID: "D1", channel: fourth, now: F.t0) == .applied)
        // Kênh đã có người dùng thì không tính thêm.
        let reused = NodeChannel(target: .program, look: looks[0])
        #expect(await router.setChannel(nodeID: F.nodeB, displayID: "D2", channel: reused, now: F.t0) == .applied)
        let fifth = NodeChannel(target: .program, look: looks[4])
        let before = await registry.node(F.nodeB)?.assignment
        #expect(
            await router.setChannel(nodeID: F.nodeB, displayID: "D3", channel: fifth, now: F.t0)
                == .tooManyPrivateChannels(limit: 4))
        #expect(await registry.node(F.nodeB)?.assignment == before)
        #expect(await router.hub.privateChannels.count == 4)
        // Đổi vai gốc thành kênh riêng mới cũng bị chặn (B·D2 dùng chung kênh với A nên kênh cũ vẫn còn).
        #expect(!(await router.setAssignment(nodeID: F.nodeB, displayID: "D2", target: .broadcast, now: F.t0)))
        // Đổi vai gốc mà kênh cũ không còn ai dùng thì vẫn đủ 4.
        #expect(await router.setAssignment(nodeID: F.nodeB, displayID: "D1", target: .broadcast, now: F.t0))
        // Hub tự chặn cả khi gọi thẳng; vai lưu cũ vượt trần thì bị cắt bớt Cảnh riêng.
        var over = try #require(await registry.node(F.nodeB)?.assignment)
        over.displays["X"] = .program
        over.looks["X"] = looks[4]
        #expect(await router.hub.assignmentChanged(nodeID: F.nodeB, assignment: over, now: F.t0) != .applied)
        let hub = makeHub()
        let many = NodeAssignment(
            displays: Dictionary(uniqueKeysWithValues: (0..<5).map { ("D\($0)", OutputTarget.program) }),
            looks: Dictionary(uniqueKeysWithValues: (0..<5).map { ("D\($0)", looks[$0]) }))
        await hub.register(nodeID: F.nodeA, assignment: many)
        #expect(await hub.privateChannels.count == NodeHub.maxPrivateChannels)
    }

    @Test(
        "Nối lại theo kênh: Last-Event-ID nhận tiếp không lặp; nối mới nhận lại cảnh mọi kênh; GET /node/scene theo kênh"
    )
    func reconnectAndSnapshot() async throws {
        let hub = makeHub()
        let assignment = NodeAssignment(displays: ["D1": .program, "D2": .program], looks: ["D2": Self.lookA])
        let first = try await subscribe(hub, F.nodeA, assignment)
        await hub.publish(F.publication(1, stage: 1), now: F.t0)
        await hub.publish(lookScenes: [Self.privateA: Self.lookScene("1")], now: F.t0)
        let pending = await hub.takePending(first)
        let lastID = try #require(pending.last?.sequence)
        await hub.unsubscribe(first)
        await hub.publish(lookScenes: [Self.privateA: Self.lookScene("2")], now: F.t0)
        let resumed = try await subscribe(hub, F.nodeA, assignment, lastEventID: lastID, resumeEpoch: F.epochA)
        let tail = await hub.takePending(resumed)
        #expect(tail.allSatisfy { $0.event != NodeEventName.hello })
        #expect(scenes(tail).map(\.1) == [2])
        await hub.unsubscribe(resumed)
        let fresh = try await subscribe(hub, F.nodeA, assignment)
        let greeting = scenes(await hub.takePending(fresh))
        #expect(greeting.map(\.0) == [.shared(.program), Self.privateA])
        #expect(greeting.map(\.1) == [1, 2])

        #expect(await hub.currentScenes(for: F.nodeA).map(\.channel) == [.shared(.program), Self.privateA])
        #expect(await hub.currentScenes(for: F.nodeA, acceptsLooks: false).map(\.channel) == [.shared(.program)])

        // Qua bảng đường: tiêu đề X-Node-Channels quyết định.
        let tests = NodeRouterTests()
        let router = tests.makeRouter()
        let token = await tests.pair(router)
        #expect(
            await router.setChannel(nodeID: F.nodeA, displayID: "D1", channel: Self.privateA, now: F.t0) == .applied)
        await router.hub.publish(F.publication(3, stage: 1), now: F.t0)
        await router.hub.publish(lookScenes: [Self.privateA: Self.lookScene("x")], now: F.t0)
        let peer = NodePeer(address: "192.168.1.50", isLocal: true)
        let withHeader = await router.respond(
            to: tests.request("GET", "/node/scene", token: token, headers: ["x-node-channels": "1"]), from: peer,
            now: F.t0)
        let aware = try #require(NodeCoding.decode(NodeSceneSnapshot.self, from: tests.text(withHeader)))
        #expect(aware.scenes.map(\.channel) == [Self.privateA])
        let plain = await router.respond(to: tests.request("GET", "/node/scene", token: token), from: peer, now: F.t0)
        let legacy = try #require(NodeCoding.decode(NodeSceneSnapshot.self, from: tests.text(plain)))
        #expect(legacy.scenes.map(\.channel) == [.shared(.program)])
        #expect(!tests.text(plain).contains("look"))
    }

    @Test("Phụ đề theo kênh: máy có Cảnh riêng của Đầu ra chính nhận gói có look và vùng của Cảnh; không vùng thì ẩn")
    func captionsPerChannel() async throws {
        let hub = makeHub()
        let a = try await subscribe(hub, F.nodeA, NodeAssignment(displays: ["D1": .program], looks: ["D1": Self.lookA]))
        let b = try await subscribe(hub, F.nodeB, NodeAssignment(displays: ["D1": .program], looks: ["D1": Self.lookB]))
        let shared = try await subscribe(hub, F.node(3), NodeAssignment(displays: ["D1": .program]))
        for subscription in [a, b, shared] {
            _ = await hub.takePending(subscription)
        }
        let place = NodeCaptions.Placement(
            frame: PixelRect(x: 10, y: 10, width: 500, height: 100), canvas: PixelSize(width: 3840, height: 1080))
        let base = NodeCaptionsTests.sample()
        await hub.setCaptions(base, lookPlacements: [Self.lookA: place])
        func captions(_ subscription: NodeHub.Subscription) async -> [NodeCaptions] {
            await hub.takePending(subscription).filter { $0.event == NodeEventName.captions }.compactMap {
                NodeCoding.decode(NodeCaptions.self, from: $0.data)
            }
        }
        #expect(await captions(a) == [base.forLook(Self.lookA, placement: place)])
        let gotB = await captions(b)
        #expect(gotB.count == 1)
        #expect(gotB.first?.look == Self.lookB)
        #expect(gotB.first?.isVisible == false)
        #expect(await captions(shared) == [base])
        // Gói trùng không gửi lại; chỉ đổi vùng của một Cảnh thì chỉ kênh đó nhận.
        await hub.setCaptions(base)
        #expect(await captions(a).isEmpty)
        await hub.setCaptions(base, lookPlacements: [Self.lookA: place, Self.lookB: place])
        #expect(await captions(a).isEmpty)
        #expect(await captions(b) == [base.forLook(Self.lookB, placement: place)])
        #expect(await captions(shared).isEmpty)
        #expect(await hub.currentCaptions(for: F.nodeA) == nil)
        #expect(await hub.currentLookCaptions(for: F.nodeA) == [base.forLook(Self.lookA, placement: place)])
        #expect(await hub.currentLookCaptions(for: F.nodeA, acceptsLooks: false).isEmpty)
        #expect(await hub.currentCaptions(for: F.nodeA, acceptsLooks: false) == base)
    }

    @Test("NodeInputPlanner và Danh sách cần có tính cả cảnh của kênh riêng")
    func plannerAndManifest() async throws {
        let hub = makeHub()
        let a = try await subscribe(hub, F.nodeA, NodeAssignment(displays: ["D1": .program], looks: ["D1": Self.lookA]))
        _ = await hub.takePending(a)
        let camera = InputSourceID("cam-1")
        let image = MediaID("logo-sanh")
        let scene = RenderScene(canvasSize: F.canvas, layers: [F.inputLayer(camera), F.imageLayer(image)])
        await hub.publish(lookScenes: [Self.privateA: scene], now: F.t0)
        #expect(await hub.connectedChannels == [Self.privateA])
        let scenes = await hub.publishedScenes(for: await hub.connectedTargets)
        #expect(scenes.count == 1)
        #expect(NodeInputPlanner.plan(scenes: scenes).selected == [camera])
        #expect(await hub.publishedScenes(for: [Self.privateA]).count == 1)
        let groups = NodeManifestSources.groups(
            scenes: [], lookScenes: scenes, planItems: [], liveItemID: nil, extra: [])
        #expect(groups.onAir == [image])
    }

    // MARK: - Máy con

    @Test("NodeClient: máy hiểu kênh riêng gửi X-Node-Channels, áp cảnh theo kênh; máy bản cũ không gửi, chỉ vai gốc")
    func clientChannels() throws {
        var harness = ClientHarness(acceptsLooks: true)
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        let opened = harness.send(.masterFound(H.endpoint))
        let stream = try #require(opened.streams.first)
        #expect(stream.headers[NodeChannel.header] == "1")
        harness.send(.streamOpened(stream.id))
        let assignment = NodeAssignment(displays: ["D1": .program, "D2": .program], looks: ["D2": Self.lookA])
        harness.send(.streamBytes(stream.id, H.sse([(1, "hello", H.helloJSON()), (2, "assign", H.json(assignment))])))
        #expect(harness.client.gate.assignedChannels == [.shared(.program), Self.privateA])
        let lookJSON =
            NodeCoding.encodeLine(
                NodeSceneEnvelope(
                    epoch: F.epochA, channel: Self.privateA, scene: F.scene(1, [F.textLayer("L")]), sentAt: F.t0))
            ?? ""
        // Một khối: cảnh chung r5, r6 và cảnh riêng r1: mỗi kênh áp cảnh mới nhất của nó.
        let block = harness.send(
            .streamBytes(
                stream.id,
                H.sse([
                    (3, "scene", F.json(F.scene(5, [F.textLayer("T5")]))), (4, "scene", lookJSON),
                    (5, "scene", F.json(F.scene(6, [F.textLayer("T6")]))),
                ])))
        #expect(block.presented.map(\.channel) == [Self.privateA, .shared(.program)])
        #expect(block.presented.map(\.revision) == [1, 6])
        // Báo cáo `applied` chỉ có kênh chung (máy chủ so với revision của vai gốc).
        #expect(harness.client.gate.appliedRevisions == [.program: 6])
        #expect(harness.client.gate.appliedChannelRevisions == [.shared(.program): 6, Self.privateA: 1])
        // resync: yêu cầu cảnh cũng mang tiêu đề; thân có cảnh riêng và phụ đề riêng.
        let resync = harness.send(.streamBytes(stream.id, H.sse([(6, "resync", #"{"state":1}"#)])))
        let request = try #require(resync.requests.first { $0.path == "/node/scene" })
        #expect(request.headers[NodeChannel.header] == "1")
        let mine = NodeCaptionsTests.sample().forLook(Self.lookA, placement: NodeCaptionsTests.placement)
        let body = H.json(
            NodeSceneSnapshot(
                epoch: F.epochA,
                scenes: [
                    NodeSceneEnvelope(
                        epoch: F.epochA, channel: Self.privateA, scene: F.scene(2, [F.textLayer("L2")]), sentAt: F.t0)
                ], lookCaptions: [mine]))
        let restored = harness.send(.response(request.id, status: 200, headers: [:], body: body))
        #expect(restored.presented.map(\.channel) == [Self.privateA])
        #expect(restored.captions == [mine])
        // Thu hồi: bỏ lớp phủ của kênh riêng đang hiện.
        let revoked = harness.send(.streamBytes(stream.id, H.sse([(7, "revoked", "{}")])))
        #expect(revoked.captions == [NodeCaptions.off.forLook(Self.lookA)])

        var old = ClientHarness()
        old.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        let oldOpened = old.send(.masterFound(H.endpoint))
        let oldStream = try #require(oldOpened.streams.first)
        #expect(oldStream.headers[NodeChannel.header] == nil)
        old.send(.streamOpened(oldStream.id))
        old.send(.streamBytes(oldStream.id, H.sse([(1, "hello", H.helloJSON()), (2, "assign", H.json(assignment))])))
        #expect(old.client.gate.assignedChannels == [.shared(.program)])
        let ignored = old.send(
            .streamBytes(
                oldStream.id, H.sse([(3, "scene", lookJSON), (4, "captions", H.json(mine))])))
        #expect(ignored.presented.isEmpty)
        #expect(ignored.captions.isEmpty)
    }
}

/// Cảnh đầu ra riêng dựng ở máy chủ (`NodeLookScenes`).
@MainActor
@Suite("TM.8: dựng cảnh kênh riêng ở máy chủ")
struct NodeLookScenesTests {
    let library = LookLibrary()

    @Test("Cảnh riêng theo Cảnh đầu ra; cùng nội dung với vai gốc; revision 0; kênh chung bị bỏ qua")
    func render() throws {
        let scenes = NodeLookScenes()
        let root = SceneResolver().resolve(state: library.state, provider: library.provider, now: library.now)
        let output = scenes.render(
            channels: [library.textOnly, .shared(.program)], state: library.state, provider: library.provider,
            now: library.now)
        #expect(Array(output.keys) == [library.textOnly])
        let result = try #require(output[library.textOnly])
        #expect(!result.missingLook)
        #expect(result.scene.revision == 0)
        #expect(result.scene != root.program)
        #expect(result.scene.canvasSize == LookLibrary.wide)
        // Cảnh "chỉ có lời" không có nền: không có lớp nền, vẫn có chữ của trang đang chiếu.
        #expect(!result.scene.layers.contains { $0.kind == .background })
        #expect(NodeChannelsTests.firstText(result.scene) == "Ân điển")
        // Gọi lại cùng trạng thái: cùng cảnh.
        let again = scenes.render(
            channels: [library.textOnly], state: library.state, provider: library.provider, now: library.now)
        #expect(again[library.textOnly] == result)
    }

    @Test("Cảnh đầu ra đã bị xoá: rơi về cảnh của vai gốc kèm cờ missingLook, không đen")
    func missingLook() throws {
        let gone = NodeChannel(target: .program, look: UUID(uuidString: "DEAD0000-0000-0000-0000-000000000001")!)
        let root = SceneResolver().resolve(state: library.state, provider: library.provider, now: library.now)
        let output = NodeLookScenes().render(
            channels: [gone], state: library.state, provider: library.provider, now: library.now)
        let result = try #require(output[gone])
        #expect(result.missingLook)
        var expected = root.program
        expected.revision = 0
        #expect(result.scene == expected)
        #expect(!result.scene.layers.isEmpty)
        #expect(NodeLookScenes.lookExists(gone, provider: library.provider) == false)
        #expect(NodeLookScenes.lookExists(library.textOnly, provider: library.provider))
        // Bố cục dựng sẵn luôn "còn".
        let builtIn = NodeChannel(target: .program, look: OutputLook.fullScreenID)
        #expect(NodeLookScenes.lookExists(builtIn, provider: library.provider))
    }

    @Test("Vùng phụ đề theo kênh: Cảnh có vùng phụ đề thì theo vùng đó trên khung vẽ của nó; không có thì nil")
    func captionPlacement() throws {
        let scenes = NodeLookScenes()
        #expect(scenes.captionPlacement(for: library.textOnly, state: library.state, provider: library.provider) == nil)
        let placement = try #require(
            scenes.captionPlacement(for: library.withCaptions, state: library.state, provider: library.provider))
        #expect(placement.canvas == LookLibrary.wide)
        #expect(placement.frame.y > 0)
        let all = scenes.captionPlacements(
            channels: [library.textOnly, library.withCaptions], state: library.state, provider: library.provider)
        #expect(Array(all.keys) == [LookLibrary.captionsLookID])
        // Kênh chung: vùng của vai gốc.
        #expect(
            scenes.captionPlacement(for: .shared(.program), state: library.state, provider: library.provider) != nil)
    }

    @Test("Đóng băng: giữ cảnh đã dựng của Đầu ra chính; Màn hình nhắc vẫn chạy; kênh thôi dùng bị quên")
    func frozen() throws {
        let scenes = NodeLookScenes()
        let first = scenes.render(
            channels: [library.textOnly], state: library.state, provider: library.provider, now: library.now)
        var frozen = library.state
        frozen.isFrozen = true
        frozen.layers[.slide] = nil
        let held = scenes.render(
            channels: [library.textOnly], state: frozen, provider: library.provider, now: library.now)
        #expect(held == first)
        var live = frozen
        live.isFrozen = false
        let moved = scenes.render(
            channels: [library.textOnly], state: live, provider: library.provider, now: library.now)
        #expect(moved != first)
    }
}

/// Chương trình mẫu nhỏ cho `NodeLookScenes`: một trang chữ đang chiếu trên nền màu, hai Cảnh đầu ra riêng.
@MainActor
struct LookLibrary {
    static let wide = PixelSize(width: 3840, height: 1080)
    static let textOnlyID = UUID(uuidString: "10000000-0000-0000-0000-0000000000A1")!
    static let captionsLookID = UUID(uuidString: "10000000-0000-0000-0000-0000000000A2")!
    let provider: InMemoryContentProvider
    let state: ShowState
    let now = Date(timeIntervalSince1970: 1_800_000_100)

    var textOnly: NodeChannel { NodeChannel(target: .program, look: Self.textOnlyID) }
    var withCaptions: NodeChannel { NodeChannel(target: .program, look: Self.captionsLookID) }

    init(slides: Int = 1) {
        let slideID = UUID(uuidString: "20000000-0000-0000-0000-000000000001")!
        var list = [Slide(id: slideID, elements: [.text(TextElement(slot: .body, text: "Ân điển"))])]
        for index in 1..<max(slides, 1) {
            list.append(Slide(elements: [.text(TextElement(slot: .body, text: "Trang \(index)"))]))
        }
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let presentation = Presentation(
            id: UUID(uuidString: "30000000-0000-0000-0000-000000000001")!, kind: .song, title: "Bài mẫu",
            createdAt: created, modifiedAt: created,
            groups: [SlideGroup(label: GroupLabel(kind: .verse, number: 1), slides: list)])
        let textOnly = OutputLook(
            id: Self.textOnlyID, name: "Chỉ có lời", canvasSize: Self.wide,
            regions: [
                LookRegion(component: .color(.black)),
                LookRegion(component: .slide, frame: UnitRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)),
            ])
        let captions = OutputLook(
            id: Self.captionsLookID, name: "Có phụ đề", canvasSize: Self.wide,
            regions: [
                LookRegion(component: .background),
                LookRegion(component: .slide),
                LookRegion(component: .captions, frame: UnitRect(x: 0.05, y: 0.7, width: 0.9, height: 0.25)),
            ])
        provider = InMemoryContentProvider(presentations: [presentation], looks: [textOnly, captions])
        let live = LivePosition(
            source: .presentation(id: presentation.id, arrangementID: nil), slideIndex: 0, slideID: slideID,
            wentLiveAt: Date(timeIntervalSince1970: 1_800_000_000))
        state = ShowState(
            live: live,
            layers: [
                .background: .background(.color(RGBA(red: 20, green: 40, blue: 90)), origin: slideID),
                .slide: .slide(slideID: slideID),
            ])
    }
}
