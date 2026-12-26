import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.2: phát cảnh tới máy con và bảng tình trạng")
struct NodeHubTests {
    private typealias F = NodeFixtures

    let clock = FakeNodeClock()

    func makeHub(maxQueue: Int = 32) -> NodeHub {
        let clock = clock
        return NodeHub(
            masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA,
            limits: SSEFanout.Limits(maxSubscribers: NodeHub.maxConnectionsPerNode, maxQueue: maxQueue),
            clock: { clock.now }
        )
    }

    static let programOnly = NodeAssignment(displays: ["D1": .program])
    static let stageOnly = NodeAssignment(displays: ["D1": .stage])

    func subscribe(
        _ hub: NodeHub, _ nodeID: NodeID, _ assignment: NodeAssignment, lastEventID: Int? = nil,
        resumeEpoch: UUID? = nil
    ) async -> NodeHub.Subscription? {
        await hub.subscribe(
            nodeID: nodeID, assignment: assignment, lastEventID: lastEventID, resumeEpoch: resumeEpoch, now: F.t0)
    }

    func scenes(_ messages: [SSEMessage]) -> [NodeSceneEnvelope] {
        messages.filter { $0.event == NodeEventName.scene }.compactMap {
            NodeCoding.decode(NodeSceneEnvelope.self, from: $0.data)
        }
    }

    @Test("Nối mới: hello, assign rồi cảnh hiện tại của đích được gán")
    func greeting() async throws {
        let hub = makeHub()
        await hub.publish(F.publication(3, stage: 7), now: F.t0)
        let sub = try #require(await subscribe(hub, F.nodeA, Self.programOnly))
        let messages = await hub.takePending(sub)
        #expect(messages.map(\.event) == [NodeEventName.hello, NodeEventName.assign, NodeEventName.scene])
        let hello = try #require(NodeCoding.decode(NodeHello.self, from: messages[0].data))
        #expect(hello.epoch == F.epochA)
        #expect(hello.masterID == F.masterID)
        #expect(NodeCoding.decode(NodeAssignment.self, from: messages[1].data) == Self.programOnly)
        let scene = try #require(scenes(messages).first)
        #expect(scene.target == .program)
        #expect(scene.scene.revision == 3)
        #expect(scene.applyAt == nil)
        #expect(await hub.currentScenes(for: F.nodeA).map(\.scene.revision) == [3])
    }

    @Test("Máy con chỉ nhận cảnh của đích được gán; cảnh không đổi thì không gửi lại")
    func onlyAssignedTargets() async throws {
        let hub = makeHub()
        let subA = try #require(await subscribe(hub, F.nodeA, Self.programOnly))
        let subB = try #require(await subscribe(hub, F.nodeB, Self.stageOnly))
        _ = await hub.takePending(subA)
        _ = await hub.takePending(subB)
        await hub.publish(F.publication(1, stage: 1), now: F.t0 + 1)
        await hub.publish(F.publication(1, stage: 2), now: F.t0 + 2)
        await hub.publish(F.publication(1, stage: 2), now: F.t0 + 3)
        let toA = scenes(await hub.takePending(subA))
        let toB = scenes(await hub.takePending(subB))
        #expect(toA.map(\.target) == [.program])
        #expect(toA.map(\.scene.revision) == [1])
        #expect(toA.first?.sentAt == F.t0 + 1)
        #expect(toB.map(\.target) == [.stage, .stage])
        #expect(toB.map(\.scene.revision) == [1, 2])
    }

    @Test("Nối lại bằng Last-Event-ID cùng epoch: nhận tiếp không lặp không sót")
    func resume() async throws {
        let hub = makeHub()
        let first = try #require(await subscribe(hub, F.nodeA, Self.programOnly))
        await hub.publish(F.publication(1, stage: 1), now: F.t0)
        let seen = await hub.takePending(first)
        let last = try #require(seen.last?.sequence)
        await hub.unsubscribe(first)
        for revision in 2...5 {
            await hub.publish(F.publication(UInt64(revision), stage: 1), now: F.t0)
        }
        let second = try #require(
            await subscribe(hub, F.nodeA, Self.programOnly, lastEventID: last, resumeEpoch: F.epochA))
        let missed = await hub.takePending(second)
        #expect(missed.map(\.event) == Array(repeating: NodeEventName.scene, count: 4))
        #expect(scenes(missed).map(\.scene.revision) == [2, 3, 4, 5])
        #expect(missed.map(\.sequence) == Array((last + 1)...(last + 4)))

        // Epoch khác (hay không gửi) thì coi như nối mới: hello trước.
        await hub.unsubscribe(second)
        let third = try #require(
            await subscribe(hub, F.nodeA, Self.programOnly, lastEventID: last, resumeEpoch: F.epochB))
        let fresh = await hub.takePending(third)
        #expect(fresh.first?.event == NodeEventName.hello)
        #expect(scenes(fresh).map(\.scene.revision) == [5])
    }

    @Test("Máy con không đọc nhận resync; máy con khác không bị ảnh hưởng")
    func slowNode() async throws {
        let hub = makeHub(maxQueue: 4)
        let slow = try #require(await subscribe(hub, F.nodeA, Self.programOnly))
        let fast = try #require(await subscribe(hub, F.nodeB, Self.programOnly))
        _ = await hub.takePending(fast)
        var received: [UInt64] = []
        for revision in 1...20 {
            await hub.publish(F.publication(UInt64(revision), stage: 0), now: F.t0)
            received += scenes(await hub.takePending(fast)).map(\.scene.revision)
        }
        #expect(received == Array(1...20))
        let backlog = await hub.takePending(slow)
        #expect(backlog.first?.event == NodeEventName.resync)
        #expect(backlog.count <= 4)
        let notice = try #require(NodeCoding.decode(NodeResyncNotice.self, from: backlog[0].data))
        #expect(notice.epoch == F.epochA)
        #expect(notice.scene == "/node/scene")
        #expect(await hub.currentScenes(for: F.nodeA).map(\.scene.revision) == [20])
    }

    @Test("C6: máy con không đọc, hơn 8 tin có lẫn đổi vai, tuỳ chọn, tắt Ảnh thử, Danh sách: đọc hết thì bằng máy chủ")
    func overflowKeepsState() async throws {
        let hub = makeHub(maxQueue: 8)
        await hub.setOptions(NodeOptions(audio: false))
        await hub.setTestPattern(NodeTestPattern(displays: ["D1"]), for: F.nodeA)
        let slow = try #require(await subscribe(hub, F.nodeA, Self.programOnly))
        _ = await hub.takePending(slow)
        for revision in 1...6 {
            await hub.publish(F.publication(UInt64(revision), stage: 0), now: F.t0)
        }
        _ = await hub.assignmentChanged(nodeID: F.nodeA, assignment: Self.stageOnly, now: F.t0)
        await hub.setOptions(NodeOptions(audio: true))
        await hub.setTestPattern(NodeTestPattern(displays: []), for: F.nodeA)
        await hub.setManifest(MediaManifest(version: 3, items: [F.item("clip", bytes: 10)]))
        for revision in 7...20 {
            await hub.publish(F.publication(UInt64(revision), stage: UInt64(revision)), now: F.t0)
        }
        let backlog = await hub.takePending(slow)
        #expect(backlog.first?.event == NodeEventName.resync)
        let notice = try #require(NodeCoding.decode(NodeResyncNotice.self, from: backlog[0].data))
        #expect(notice.state == 1)
        // Máy con dựng lại trạng thái từ những gì đọc được.
        var assignment: NodeAssignment?
        var options: NodeOptions?
        var pattern: NodeTestPattern?
        var manifest: Int?
        for message in backlog {
            switch message.event {
            case NodeEventName.assign: assignment = NodeCoding.decode(NodeAssignment.self, from: message.data)
            case NodeEventName.config: options = NodeCoding.decode(NodeOptions.self, from: message.data)
            case NodeEventName.testPattern: pattern = NodeCoding.decode(NodeTestPattern.self, from: message.data)
            case NodeEventName.manifest:
                manifest = NodeCoding.decode(NodeManifestNotice.self, from: message.data).map { Int($0.version) }
            default: break
            }
        }
        #expect(assignment?.displays == Self.stageOnly.displays)
        #expect(options?.audio == true)
        #expect(pattern?.displays.isEmpty == true)
        #expect(manifest == 3)
    }

    @Test("Đổi gán vai gửi assign và cảnh của đích mới")
    func reassign() async throws {
        let hub = makeHub()
        await hub.publish(F.publication(4, stage: 9), now: F.t0)
        let sub = try #require(await subscribe(hub, F.nodeA, Self.programOnly))
        _ = await hub.takePending(sub)
        let both = NodeAssignment(displays: ["D1": .program, "D2": .stage])
        await hub.assignmentChanged(nodeID: F.nodeA, assignment: both, now: F.t0 + 1)
        let messages = await hub.takePending(sub)
        #expect(messages.map(\.event) == [NodeEventName.assign, NodeEventName.scene])
        #expect(scenes(messages).map(\.target) == [.stage])
        #expect(scenes(messages).map(\.scene.revision) == [9])
        await hub.publish(F.publication(4, stage: 10), now: F.t0 + 2)
        #expect(scenes(await hub.takePending(sub)).map(\.scene.revision) == [10])
    }

    @Test("revoke đóng luồng bằng revoked; shutdown gửi bye")
    func revokeAndBye() async throws {
        let hub = makeHub()
        let subA = try #require(await subscribe(hub, F.nodeA, Self.programOnly))
        let subB = try #require(await subscribe(hub, F.nodeB, Self.programOnly))
        // Tầng mạng mở luồng ngay khi nối, trước khi bị gỡ.
        let stream = await hub.messages(subA)
        await hub.revoke(F.nodeA)
        var events: [String] = []
        for await message in stream {
            events.append(message.event)
        }
        #expect(events == [NodeEventName.revoked])
        #expect(await hub.statuses(now: F.t0).map(\.nodeID) == [F.nodeB])

        _ = await hub.takePending(subB)
        await hub.shutdown()
        var bye: [String] = []
        for await message in await hub.messages(subB) {
            bye.append(message.event)
        }
        #expect(bye == [NodeEventName.bye])
    }

    @Test("Kết nối thừa của cùng máy con: đóng cái cũ nhất")
    func extraConnections() async throws {
        let hub = makeHub()
        var subs: [NodeHub.Subscription] = []
        for _ in 0..<4 {
            subs.append(try #require(await subscribe(hub, F.nodeA, Self.programOnly)))
        }
        #expect(await hub.takePending(subs[0]).isEmpty)
        #expect(!(await hub.takePending(subs[3]).isEmpty))
        for index in 1...8 {
            _ = await subscribe(hub, F.node(index), Self.programOnly)
        }
        // nodeA và 7 máy đầu đã đủ 8: máy thứ 9 bị từ chối.
        #expect(await subscribe(hub, F.node(8), Self.programOnly) == nil)
    }

    @Test("Tình trạng: offline sau 10 giây, behind, khác epoch, cảnh báo")
    func statuses() async throws {
        let hub = makeHub()
        await hub.register(nodeID: F.nodeB, assignment: Self.stageOnly)
        _ = try #require(await subscribe(hub, F.nodeA, Self.programOnly))
        await hub.publish(F.publication(10, stage: 2), now: F.t0)
        let report = NodeReport(
            nodeID: F.nodeA, app: F.app, epoch: F.epochA, applied: [.program: 6],
            missingMedia: ["a.mp4", "b.jpg"], missingFonts: ["Inter"], unsupportedInputs: [InputSourceID("zoom")])
        await hub.record(report: report, now: F.t0 + 1)

        let all = await hub.statuses(now: F.t0 + 2)
        #expect(all.map(\.nodeID) == [F.nodeA, F.nodeB])
        let a = try #require(all.first)
        #expect(a.health == .online)
        #expect(a.connected)
        #expect(a.behind == [.program: 4])
        #expect(!a.epochMismatch)
        #expect(!a.incompatible)
        #expect(a.missingMediaCount == 2)
        let expected: [NodeWarning] = [
            .lagging(F.nodeA), .missingMedia(F.nodeA, count: 2), .missingFonts(F.nodeA, ["Inter"]),
            .noInputs(F.nodeA, [InputSourceID("zoom")]),
        ]
        #expect(a.warnings == expected)
        let b = try #require(all.last)
        #expect(b.health == .offline)
        #expect(!b.connected)
        #expect(b.warnings == [.offline(F.nodeB)])

        #expect(await hub.status(of: F.nodeA, now: F.t0 + 5).health == .lagging)
        #expect(await hub.status(of: F.nodeA, now: F.t0 + 11).warnings == [.offline(F.nodeA)])

        var old = report
        old.epoch = F.epochB
        old.applied = [.program: 10]
        old.incompatibleScenes = 1
        await hub.record(report: old, now: F.t0 + 12)
        let mismatch = await hub.status(of: F.nodeA, now: F.t0 + 12)
        #expect(mismatch.epochMismatch)
        #expect(mismatch.behind.isEmpty)
        #expect(mismatch.incompatible)
        #expect(mismatch.warnings.contains(.versionMismatch(F.nodeA)))
    }

    @Test("Vòng kín với phía máy con: SSEParser rồi NodeSceneGate vẽ đúng cảnh máy chủ phát")
    func closedLoop() async throws {
        let hub = makeHub()
        await hub.publish(F.publication(1, stage: 1), now: F.t0)
        let sub = try #require(await subscribe(hub, F.nodeA, NodeAssignment(displays: ["D1": .program, "D2": .stage])))
        var parser = SSEParser()
        var gate = NodeSceneGate(assignedTargets: [.program, .stage])
        var drawn: [OutputTarget: RenderScene] = [:]
        var expected: [OutputTarget: RenderScene] = [:]

        func pump() async {
            let text = await hub.takePending(sub).map(\.text).joined()
            let bytes = Array(text.utf8)
            // Cắt luồng thành mẩu 7 byte như mạng thật.
            for start in stride(from: 0, to: bytes.count, by: 7) {
                let chunk = Data(bytes[start..<min(start + 7, bytes.count)])
                for message in parser.feed(chunk) where message.event == NodeEventName.scene {
                    if case .apply(let presented) = gate.receive(message.data, hasMedia: { _ in true }) {
                        drawn[presented.target] = presented.scene
                    }
                }
            }
        }

        await pump()
        for step in 2...30 {
            let publication = F.publication(UInt64(step), stage: UInt64(step / 3 + 10), text: " bước")
            await hub.publish(publication, now: F.t0 + Double(step))
            expected[.program] = publication.program
            expected[.stage] = publication.stage
            if step % 4 == 0 {
                await pump()
            }
        }
        await pump()
        #expect(drawn == expected)
        let report = gate.makeReport(nodeID: F.nodeA, app: F.app, displays: [])
        await hub.record(report: report, now: F.t0 + 31)
        #expect(await hub.status(of: F.nodeA, now: F.t0 + 31).behind.isEmpty)
    }
}
