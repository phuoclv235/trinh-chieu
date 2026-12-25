import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

private typealias F = NodeFixtures
private typealias H = ClientHarness

@Suite("TM.11: tin giữa máy chính và máy dự phòng")
struct StandbyMessageTests {
    @Test("Không có dự phòng thì hello, assign, TXT giữ nguyên từng byte như máy bản cũ")
    func backwardCompatibleBytes() throws {
        let hello = NodeHello(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, proto: 1, now: F.t0)
        let old =
            "{\"epoch\":\"\(F.epochA.uuidString)\",\"masterID\":\"\(F.masterID.uuidString)\",\"masterName\":\"Máy chủ\","
            + "\"now\":1800000000000,\"proto\":1}"
        #expect(NodeCoding.encodeLine(hello) == old)
        #expect(NodeCoding.decode(NodeHello.self, from: old) == hello)
        var newer = hello
        newer.term = 7
        #expect(NodeCoding.encodeLine(newer) == String(old.dropLast()) + ",\"term\":7}")
        for bad in ["-1", "\"7\"", "1.5", "99999999999999999999"] {
            let line = String(old.dropLast()) + ",\"term\":\(bad)}"
            #expect(NodeCoding.decode(NodeHello.self, from: line)?.term == 0, "\(bad)")
        }
        let assignment = NodeAssignment(displays: ["D1": .program])
        let plain = try #require(NodeCoding.encodeLine(assignment))
        #expect(!plain.contains("standby"))
        var marked = assignment
        marked.standby = true
        let line = try #require(NodeCoding.encodeLine(marked))
        #expect(line.contains("\"standby\":true"))
        #expect(NodeCoding.decode(NodeAssignment.self, from: line) == marked)
        #expect(NodeCoding.decode(NodeAssignment.self, from: plain)?.standby == false)

        #expect(Set(NodeBonjour.txt(masterID: F.masterID, name: "M").keys) == ["masterID", "name", "proto"])
        let txt = NodeBonjour.txt(masterID: F.masterID, name: "M", term: 4)
        #expect(NodeBonjour.parse(txt).term == 4)
        #expect(NodeBonjour.parse(["term": "-2"]).term == 0 && NodeBonjour.parse([:]).term == 0)
    }

    @Test("beat, standby đọc khoan dung; handover, ack đọc chặt ở nhiệm kỳ")
    func decoding() throws {
        let beat = StandbyBeat(term: 7, at: F.t0, uiAge: 40, frameAge: 16, live: true)
        let line = try #require(NodeCoding.encodeLine(beat))
        #expect(line == "{\"at\":1800000000000,\"frameAge\":16,\"live\":true,\"term\":7,\"uiAge\":40}")
        #expect(NodeCoding.decode(StandbyBeat.self, from: line) == beat)
        let odd = try #require(
            NodeCoding.decode(StandbyBeat.self, from: "{\"uiAge\":-5,\"frameAge\":\"x\",\"live\":3,\"la\":1}"))
        #expect(odd.uiAge == 0 && odd.frameAge == 0 && !odd.live && odd.term == 0)

        let notice = StandbyNotice(library: 3, settings: 1, registry: 2, autoTakeover: 10)
        let encoded = try #require(NodeCoding.encodeLine(notice))
        #expect(NodeCoding.decode(StandbyNotice.self, from: encoded) == notice)
        #expect(NodeCoding.encodeLine(StandbyNotice(autoTakeover: 3))?.contains("autoTakeover") == false)
        #expect(NodeCoding.decode(StandbyNotice.self, from: "{\"autoTakeover\":1}")?.autoTakeover == nil)

        for bad in ["{\"term\":8}", "{\"deadline\":1800000000000}", "{\"term\":0,\"deadline\":1}", "{}"] {
            #expect(NodeCoding.decode(StandbyHandover.self, from: bad) == nil, "\(bad)")
        }
        #expect(NodeCoding.decode(StandbyAck.self, from: "{\"ready\":true}") == nil)
        let ack = try #require(NodeCoding.decode(StandbyAck.self, from: "{\"term\":2,\"library\":7}"))
        #expect(!ack.ready && ack.library == .init())
    }

    @Test("Ảnh chụp đi nguyên byte; cụt, thừa, quá trần thì bỏ; xuống dòng không cắt sự kiện")
    func envelope() throws {
        let raw = "{\"z\":1.50,\"a\":\"có \\\"ngoặc\\\" } và {\",\"b\":[{\"c\":null}]}"
        let state = try #require(StandbyStateEnvelope(term: 7, seq: 12, snapshot: Data(raw.utf8)))
        #expect(state.line == "{\"seq\":12,\"snapshot\":\(raw),\"term\":7}")
        #expect(StandbyStateEnvelope(line: state.line) == state)
        for length in 0..<state.line.utf8.count {
            let cut = String(decoding: Array(state.line.utf8).prefix(length), as: UTF8.self)
            #expect(StandbyStateEnvelope(line: cut) == nil, "\(cut)")
        }
        #expect(StandbyStateEnvelope(line: state.line + "}") == nil)
        #expect(StandbyStateEnvelope(term: 1, seq: 1, snapshot: Data("[1]".utf8)) == nil)
        #expect(StandbyStateEnvelope(term: 1, seq: 1, snapshot: Data()) == nil)
        let huge = Data(
            ("{\"a\":\"" + String(repeating: "x", count: StandbyStateEnvelope.maxSnapshotBytes) + "\"}").utf8)
        #expect(StandbyStateEnvelope(term: 1, seq: 1, snapshot: huge) == nil)

        let pretty = try #require(
            StandbyStateEnvelope(term: 1, seq: 1, snapshot: Data("{\n \"a\": \"x\u{2028}y\u{85}\"\r\n}".utf8)))
        var parser = SSEParser()
        let message = SSEMessage(sequence: 1, event: NodeEventName.standbyState, data: pretty.line)
        let events = parser.feed(Data(message.text.utf8))
        #expect(events.count == 1)
        let read = try #require(events.first.flatMap { StandbyStateEnvelope(line: $0.data) })
        let object = try JSONSerialization.jsonObject(with: read.snapshot) as? [String: String]
        #expect(object == ["a": "x\u{2028}y\u{85}"])

        let newer = try #require(StandbyStateEnvelope(term: 7, seq: 13, snapshot: Data("{}".utf8)))
        let nextTerm = try #require(StandbyStateEnvelope(term: 8, seq: 1, snapshot: Data("{}".utf8)))
        #expect(newer.supersedes(state) && nextTerm.supersedes(newer) && state.supersedes(nil))
        #expect(!state.supersedes(state) && !newer.supersedes(nextTerm))
    }
}

@Suite("TM.11: máy chủ phục vụ máy dự phòng")
struct StandbyHostTests {
    private let base = NodeRouterTests()

    private func state(_ seq: UInt64, term: Int = 2) -> StandbyStateEnvelope? {
        StandbyStateEnvelope(term: term, seq: seq, snapshot: Data("{\"n\":\(seq)}".utf8))
    }

    private func makeRouter(term: Int = 2) -> NodeRouter {
        let clock = base.clock
        let random = base.random
        let uuids = base.uuids
        let registry = NodeRegistry(
            masterID: F.masterID, masterName: "Máy chủ", randomBytes: { random.bytes($0) }, makeUUID: { uuids.next() })
        let hub = NodeHub(
            masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, term: term, termSince: F.t0,
            clock: { clock.now })
        return NodeRouter(registry: registry, hub: hub, clock: { clock.now })
    }

    private func respond(
        _ router: NodeRouter, _ method: String, _ path: String, body: String = "", token: String?,
        headers: [String: String] = [:], at seconds: TimeInterval = 0
    ) async -> NodeResponse {
        await router.respond(
            to: base.request(method, path, body: body, token: token, headers: headers), from: base.peer,
            now: F.t0 + seconds)
    }

    private func open(_ router: NodeRouter, token: String) async throws -> NodeHub.Subscription {
        let response = await respond(router, "GET", "/node/events", token: token)
        guard case .eventStream(_, let subscription) = response else {
            throw NodeScriptError(line: 0, message: "không mở được luồng: \(response.status)")
        }
        return subscription
    }

    private static let standbyPaths: [(String, String)] = [
        ("GET", "/node/standby/library"), ("GET", "/node/standby/file/songs/1.json"),
        ("GET", "/node/standby/settings"), ("GET", "/node/standby/registry"), ("POST", "/node/standby/ack"),
        ("POST", "/node/standby/request-handover"),
    ]

    @Test("Đường mới: 401 thiếu mã, 403 không phải máy dự phòng, 405 sai phương thức, 404 chưa có, 200 có thân")
    func statuses() async throws {
        let router = makeRouter()
        let standby = await base.pair(router, F.nodeA)
        let other = await base.pair(router, F.nodeB, from: "192.168.1.51")
        for (method, path) in Self.standbyPaths + [("GET", "/node/term")] {
            #expect(await respond(router, method, path, token: nil).status == 401, "\(path)")
            let wrong = method == "GET" ? "POST" : "GET"
            #expect(await respond(router, wrong, path, token: standby).status == 405, "\(path)")
        }
        await router.hub.register(nodeID: F.nodeA, assignment: NodeAssignment())
        for (method, path) in Self.standbyPaths {
            let early = await respond(router, method, path, token: standby)
            #expect(early.status == 403 && base.text(early) == "{\"error\":\"not-standby\"}", "\(path)")
        }
        #expect(await router.hub.setStandby(F.nodeA))
        #expect(await !router.hub.setStandby(F.node(77)))
        for (method, path) in Self.standbyPaths {
            #expect(await respond(router, method, path, token: other).status == 403, "\(path)")
        }
        for (path, error) in [
            ("library", "no-library"), ("settings", "no-settings"), ("registry", "no-registry"),
            ("file/songs/1.json", "not-in-library"),
        ] {
            let missing = await respond(router, "GET", "/node/standby/" + path, token: standby)
            #expect(missing.status == 404 && base.json(missing)["error"] as? String == error)
        }
        let term = await respond(router, "GET", "/node/term", token: other)
        #expect(
            base.text(term)
                == "{\"masterID\":\"\(F.masterID.uuidString)\",\"since\":1800000000000,\"term\":2}")
        let outside = await router.respond(
            to: base.request("GET", "/node/term", token: other), from: NodePeer(address: "8.8.8.8", isLocal: false),
            now: F.t0)
        #expect(outside.status == 403)

        let manifest = LibraryManifest(
            version: 4, items: [LibraryManifestItem(path: "bài hát/1 a.json", byteCount: 5, modifiedAt: 0, etag: "5-1")]
        )
        await router.hub.setStandbyLibrary(StandbyLibraryBundle(manifest))
        await router.hub.setStandbySettings(Data("{\"s\":1}".utf8))
        await router.hub.setStandbyRegistry(Data("{\"r\":1}".utf8))
        let library = await respond(router, "GET", StandbyPath.library, token: standby)
        #expect(NodeCoding.decode(LibraryManifest.self, from: base.text(library)) == manifest)
        #expect(base.text(await respond(router, "GET", StandbyPath.settings, token: standby)) == "{\"s\":1}")
        #expect(base.text(await respond(router, "GET", StandbyPath.registry, token: standby)) == "{\"r\":1}")
        let file = await respond(
            router, "GET", StandbyPath.file("bài hát/1 a.json"), token: standby, headers: ["range": "bytes=2-"])
        guard case .standbyFile(let nodeID, let request) = file else {
            Issue.record("phải là tệp: \(file.status)")
            return
        }
        #expect(nodeID == F.nodeA && request.item == manifest.items[0] && request.range == "bytes=2-")
    }

    @Test("Đường dẫn độc hại 400")
    func hostilePaths() async throws {
        let router = makeRouter()
        let token = await base.pair(router)
        await router.hub.register(nodeID: F.nodeA, assignment: NodeAssignment())
        await router.hub.setStandby(F.nodeA)
        for path in [
            "", "/etc/passwd", "../a", "%2e%2e/a", "a/%2E%2E/%2e%2e/b", "a%2F..%2Fb", "%2Fetc", "a%00b", "a%0Ab", "a%",
            "%ff%fe", "a//b", String(repeating: "a", count: 600),
        ] {
            let response = await respond(router, "GET", StandbyPath.file + path, token: token)
            #expect(response.status == 400, "\(path): \(response.status)")
        }
    }

    @Test("ack: tiến độ, thân hỏng, quá trần; nhận bàn giao đúng hạn 200, muộn hay không ai mời 409")
    func acks() async throws {
        let router = makeRouter()
        let token = await base.pair(router)
        await router.hub.register(nodeID: F.nodeA, assignment: NodeAssignment())
        await router.hub.setStandby(F.nodeA)
        func post(_ body: String, at seconds: TimeInterval = 0) async -> Int {
            await respond(router, "POST", StandbyPath.ack, body: body, token: token, at: seconds).status
        }
        let progress = StandbyAck(term: 2, seq: 5, library: .init(have: 1, need: 3, bytesLeft: 9), ready: true)
        #expect(await post(H.json(progress)) == 200)
        #expect(await router.hub.currentStandbyAck == progress)
        #expect(await post("{rác") == 400)
        #expect(await post(String(repeating: " ", count: NodeRouter.standbyAckBodyLimit + 1)) == 413)
        let accept = H.json(StandbyAck(term: 3, seq: 5, ready: true))
        #expect(await post(accept) == 409)

        let offer = StandbyHandover(term: 3, deadline: F.t0 + 10)
        #expect(await !router.hub.handOver(offer, now: F.t0))  // Chưa mở luồng.
        _ = try await open(router, token: token)
        #expect(await !router.hub.handOver(StandbyHandover(term: 2, deadline: F.t0 + 10), now: F.t0))
        #expect(await router.hub.handOver(offer, now: F.t0))
        #expect(await router.hub.handoverStatus(now: F.t0 + 9) == .waiting(until: F.t0 + 10))
        #expect(await post(H.json(StandbyAck(term: 3, seq: 5, ready: false)), at: 1) == 409)
        #expect(await router.hub.handoverStatus(now: F.t0 + 10) == .expired)
        #expect(await post(accept, at: 10) == 409)
        #expect(await router.hub.handOver(StandbyHandover(term: 3, deadline: F.t0 + 30), now: F.t0 + 20))
        #expect(await post(accept, at: 21) == 200)
        #expect(await post(accept, at: 31) == 200)  // Gửi lại vì mất trả lời: vẫn là đã nhận.
        #expect(await router.hub.handoverStatus(now: F.t0 + 40) == .accepted(term: 3))
    }

    @Test("Chỉ máy dự phòng nhận beat, standby, standbyState; chậm thì chỉ còn bản cuối; nối mới nhận lại")
    func events() async throws {
        let router = makeRouter()
        let hub = router.hub
        let tokenA = await base.pair(router, F.nodeA)
        let tokenB = await base.pair(router, F.nodeB, from: "192.168.1.51")
        let subA = try await open(router, token: tokenA)
        let subB = try await open(router, token: tokenB)
        #expect(await hub.takePending(subA).map(\.event).prefix(2) == ["hello", "assign"])
        _ = await hub.takePending(subB)
        await hub.setStandbyState(try #require(state(1)))
        await hub.setStandbyNotice(StandbyNotice(library: 1))
        #expect(await hub.takePending(subA).isEmpty)
        await hub.setStandby(F.nodeA)
        let marked = await hub.takePending(subA)
        #expect(marked.map(\.event) == ["assign", "standby", "standbyState"])
        #expect(marked.first?.data.contains("\"standby\":true") == true)
        for seq in UInt64(2)...60 {
            await hub.setStandbyState(try #require(state(seq)))
            await hub.beat(StandbyBeat(term: 2, at: F.t0, uiAge: 1, frameAge: 1, live: true))
        }
        await hub.setStandbyState(try #require(state(3)))  // Bản cũ tới muộn: bỏ.
        let pending = await hub.takePending(subA)
        #expect(pending.map(\.event) == ["standbyState", "beat"])
        #expect(pending.first.flatMap { StandbyStateEnvelope(line: $0.data) }?.seq == 60)
        #expect(await hub.takePending(subB).isEmpty)

        _ = await hub.handOver(StandbyHandover(term: 3, deadline: F.t0 + 10), now: F.t0)
        let again = try await open(router, token: tokenA)
        let greeting = await hub.takePending(again).map(\.event)
        #expect(greeting.filter { ["standby", "standbyState", "handover"].contains($0) }.count == 3)
        #expect(greeting.first == "hello" && !greeting.contains("beat"))

        // Đổi máy dự phòng: tối đa một.
        _ = await hub.takePending(subB)
        await hub.setStandby(F.nodeB)
        #expect(await hub.standbyNode == F.nodeB)
        let cleared = await hub.takePending(again).first { $0.event == "assign" }
        #expect(cleared?.data.contains("standby") == false)
        #expect(await hub.takePending(subB).map(\.event) == ["assign", "standby", "standbyState"])
        await hub.revoke(F.nodeB)
        #expect(await hub.standbyNode == nil)
    }

    @Test("GET /node/scene của máy dự phòng kèm ảnh chụp nguyên byte; máy khác giữ như cũ")
    func sceneSnapshot() async throws {
        let router = makeRouter()
        let tokenA = await base.pair(router, F.nodeA)
        let tokenB = await base.pair(router, F.nodeB, from: "192.168.1.51")
        await router.hub.register(nodeID: F.nodeA, assignment: NodeAssignment())
        await router.hub.setStandbyState(try #require(state(9)))
        await router.hub.setStandbyNotice(StandbyNotice(library: 5))
        let plain = base.text(await respond(router, "GET", "/node/scene", token: tokenA))
        await router.hub.setStandby(F.nodeA)
        let scene = base.text(await respond(router, "GET", "/node/scene", token: tokenA))
        #expect(scene.contains("\"standbyState\":{\"seq\":9,\"snapshot\":{\"n\":9},\"term\":2}"))
        #expect(scene.contains("\"standby\":{\"library\":5"))
        #expect(!plain.contains("standby"))
        let other = base.text(await respond(router, "GET", "/node/scene", token: tokenB))
        #expect(!other.contains("standby"))
    }

    @Test("Máy con đã theo nhiệm kỳ cao hơn thì máy chủ này biết để hỏi")
    func higherTerm() async throws {
        let router = makeRouter()
        let token = await base.pair(router)
        for bad in ["2", "x", "-1", "99999999999"] {
            _ = await respond(router, "GET", "/node/events", token: token, headers: ["x-node-term": bad])
            #expect(await router.hub.higherTermSeen == nil, "\(bad)")
        }
        _ = await respond(router, "GET", "/node/events", token: token, headers: ["x-node-term": "3"])
        #expect(await router.hub.higherTermSeen == 3)
    }

    @Test("Trả tệp thư viện: trọn, Range nối tiếp, 304, tệp đã đổi 503; liên kết trỏ ra ngoài không trả")
    func serveFile() async throws {
        let directory = TemporaryDirectory("standby-file")
        defer { directory.remove() }
        let root = directory.url.appendingPathComponent("thu-vien", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let payload = F.payload(5_000)
        try payload.write(to: root.appendingPathComponent("bài.json"))
        try payload.write(to: directory.url.appendingPathComponent("ngoai.json"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("lien-ket.json"),
            withDestinationURL: directory.url.appendingPathComponent("ngoai.json"))
        let library = StandbyLibraryFiles(root: root)
        let files = NodeMediaFiles(url: { _ in nil })
        func item(_ path: String, _ bytes: Int = 5_000) -> LibraryManifestItem {
            LibraryManifestItem(path: path, byteCount: bytes, modifiedAt: 0, etag: "5000-1")
        }
        func serve(_ request: StandbyFileRequest, _ library: StandbyLibraryFiles?) async -> (Int, Data) {
            let sent = SentBytes()
            let outcome = await NodeConnection.serveLibraryFile(
                request, library: library, files: files, send: { await sent.send($0) })
            guard case .media(let status, _) = outcome else {
                return (0, Data())
            }
            return (status, await sent.body)
        }
        let whole = await serve(StandbyFileRequest(item: item("bài.json")), library)
        #expect(whole.0 == 200 && whole.1 == payload)
        let rest = await serve(
            StandbyFileRequest(item: item("bài.json"), range: "bytes=1000-", ifRange: "\"5000-1\""), library)
        #expect(rest.0 == 206 && rest.1 == payload.dropFirst(1000))
        let same = await serve(StandbyFileRequest(item: item("bài.json"), ifNoneMatch: "\"5000-1\""), library)
        #expect(same.0 == 304 && same.1.isEmpty)
        #expect(await serve(StandbyFileRequest(item: item("bài.json", 4_999)), library).0 == 503)
        #expect(await serve(StandbyFileRequest(item: item("mat.json")), library).0 == 503)
        #expect(await serve(StandbyFileRequest(item: item("lien-ket.json")), library).0 == 503)
        #expect(await serve(StandbyFileRequest(item: item("bài.json")), nil).0 == 503)
    }
}

@Suite("TM.11: NodeClient theo nhiệm kỳ cao nhất")
struct StandbyClientTests {
    private static let other = NodeMasterEndpoint(
        masterID: F.masterID, name: "Máy chủ", host: "192.168.1.30", port: 8717, term: 7)

    private static func hello(_ term: Int, epoch: UUID = F.epochA) -> String {
        H.json(NodeHello(masterID: F.masterID, masterName: "Máy chủ", epoch: epoch, now: F.t0, term: term))
    }

    private static func standby(_ effects: [NodeClientEffect]) -> [StandbyClientEffect] {
        effects.compactMap {
            if case .standby(let effect) = $0 { effect } else { nil }
        }
    }

    private static let standbyRole: NodeAssignment = {
        var assignment = NodeAssignment(displays: ["D1": .program])
        assignment.standby = true
        return assignment
    }()

    @Test("Nhiệm kỳ tăng thì ghi đĩa; máy có nhiệm kỳ thấp hơn bị từ chối, không áp cảnh nào của nó")
    func rejectsStaleMaster() throws {
        var harness = H()
        let stream = harness.online()
        let raised = harness.send(.streamBytes(stream, H.sse([(3, "hello", Self.hello(7, epoch: F.epochB))])))
        #expect(raised.contains(.termRaised(7)))
        #expect(harness.client.highestTerm == 7)
        harness.send(.streamClosed(stream))
        let retry = harness.send(.timerFired(.reconnect), after: 5)
        let next = try #require(retry.streams.first)
        #expect(next.headers["X-Node-Term"] == "7")
        harness.send(.streamOpened(next.id))
        let scene = F.json(F.scene(9, [F.textLayer("cũ")]))
        let effects = harness.send(
            .streamBytes(next.id, H.sse([(1, "hello", Self.hello(6)), (2, "scene", scene)])))
        #expect(effects.contains(.staleMaster(term: 6)))
        #expect(effects.contains(.closeStream(next.id)) && effects.contains(.browse))
        #expect(effects.presented.isEmpty)
        #expect(!effects.contains { if case .termRaised = $0 { true } else { false } })
        #expect(harness.client.highestTerm == 7)
        #expect(effects.timer(.reconnect) ?? 0 >= 1)
        // Địa chỉ của máy cũ trong Bonjour: nó chứng minh với nhiệm kỳ thấp nên bị bỏ; máy mới thì nối ngay, không nối
        // tiếp số thứ tự của máy cũ.
        harness.hosts[H.endpoint.host] = (6, F.epochA)
        var old = H.endpoint
        old.term = 6
        #expect(harness.send(.masterFound(old)).streams.isEmpty)
        let found = try #require(harness.send(.masterFound(Self.other)).streams.first)
        #expect(found.endpoint == Self.other && found.headers["Last-Event-ID"] == nil)
    }

    @Test("Mở lại ứng dụng: nhiệm kỳ đã lưu vẫn còn hiệu lực; xoá mã thiết bị thì đếm lại từ 0")
    func savedTerm() throws {
        var harness = H()
        // TM.19: máy chính cũ (nhiệm kỳ 4) chứng minh được nhưng thấp hơn số đã lưu: không mở luồng tới nó.
        harness.masterTerm = 4
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID, savedTerm: 5))
        let found = harness.send(.masterFound(H.endpoint))
        #expect(found.contains(.staleMaster(term: 4)) && found.streams.isEmpty)
        harness.autoProve = false
        let prove = try #require(harness.send(.timerFired(.reconnect), after: 5).requests.first)
        // Máy chủ đã gỡ máy này (lời gỡ có chữ ký): xoá mã, đếm lại từ 0.
        let rejected = harness.send(
            .response(prove.id, status: 200, headers: [:], body: harness.proveBody(prove, status: .revoked, term: 4)))
        #expect(rejected.contains(.clearCredentials) && rejected.contains(.termRaised(0)))
        #expect(harness.client.highestTerm == 0)
        var fresh = H()
        fresh.send(.start(savedToken: nil, savedMasterID: nil, savedTerm: 5))
        #expect(fresh.client.highestTerm == 0)
    }

    @Test("Đang nối máy cũ mà Bonjour báo máy cùng cặp nhiệm kỳ cao hơn: sang ngay; bằng hay khác cặp thì thôi")
    func switchesToHigherTerm() throws {
        var harness = H()
        let stream = harness.online()
        // TM.19: địa chỉ mới cùng cặp chỉ được hỏi `prove`; nhiệm kỳ bằng thì luồng đang chạy giữ nguyên.
        var same = Self.other
        same.term = 0
        let asked = harness.send(.masterFound(same))
        #expect(asked.requests.map(\.path) == [NodeProof.path])
        #expect(!asked.contains(.closeStream(stream)) && asked.streams.isEmpty)
        var stranger = Self.other
        stranger.masterID = F.epochB
        #expect(harness.send(.masterFound(stranger)).isEmpty)
        // Bonjour báo nhiệm kỳ cao mà không trả lời được `prove`: không đổi gì.
        harness.autoProve = false
        let claim = try #require(harness.send(.masterFound(Self.other)).requests.first)
        let failed = harness.send(.requestFailed(claim.id))
        #expect(!failed.contains(.closeStream(stream)) && harness.client.highestTerm == 0)
        // Chứng minh được nhiệm kỳ cao hơn: sang máy mới.
        harness.autoProve = true
        harness.hosts[Self.other.host] = (7, F.epochB)
        let effects = harness.send(.masterFound(Self.other))
        #expect(effects.contains(.closeStream(stream)))
        #expect(effects.streams.first?.endpoint == Self.other)
        #expect(effects.contains(.termRaised(7)))
        // Máy mới đứt: nối lại tới đúng địa chỉ đã chứng minh, không hỏi lại; vài lần thì tìm lại Bonjour.
        var id = try #require(effects.streams.first?.id)
        var browsed = false
        for _ in 0..<3 {
            browsed = harness.send(.requestFailed(id)).contains(.browse)
            if !browsed {
                let retry = harness.send(.timerFired(.reconnect), after: 10)
                #expect(!retry.requests.contains { $0.path == NodeProof.path })
                id = try #require(retry.streams.first?.id)
            }
        }
        #expect(browsed)
        // Máy cũ (nhiệm kỳ 0) chứng minh được nhưng thấp hơn: không theo.
        var old = H.endpoint
        old.term = 0
        #expect(harness.send(.masterFound(old)).streams.isEmpty)
    }

    @Test("Máy con thường bỏ qua sự kiện dự phòng; máy dự phòng ra việc, tin hỏng thì bỏ và đếm")
    func standbyEvents() throws {
        let beat = H.json(StandbyBeat(term: 2, at: F.t0, uiAge: 1, frameAge: 1, live: true))
        let state = try #require(StandbyStateEnvelope(term: 2, seq: 4, snapshot: Data("{}".utf8)))
        var plain = H()
        let plainStream = plain.online()
        let before = plain.client.ignoredEvents
        #expect(
            plain.send(.streamBytes(plainStream, H.sse([(3, "beat", beat), (4, "standbyState", state.line)]))).isEmpty)
        #expect(plain.client.ignoredEvents == before + 2)

        var harness = H()
        let stream = harness.online()
        let role = harness.send(.streamBytes(stream, H.sse([(3, "assign", H.json(Self.standbyRole))])))
        #expect(Self.standby(role) == [.role(true), .connected(term: 0)])
        let notice = StandbyNotice(library: 1, autoTakeover: 5)
        let handover = StandbyHandover(term: 3, deadline: F.t0 + 10)
        let events = harness.send(
            .streamBytes(
                stream,
                H.sse([
                    (4, "beat", beat), (5, "beat", beat), (6, "standbyState", state.line),
                    (7, "standby", H.json(notice)),
                    (8, "handover", H.json(handover)),
                ])))
        #expect(events.count == 4)
        #expect(
            Self.standby(events)
                == [
                    .beat(StandbyBeat(term: 2, at: F.t0, uiAge: 1, frameAge: 1, live: true)), .state(state),
                    .notice(notice), .handover(handover),
                ])
        // Bản cũ tới muộn.
        #expect(harness.send(.streamBytes(stream, H.sse([(9, "standbyState", state.line)]))).isEmpty)
        let ignored = harness.client.ignoredEvents
        for (index, bad) in ["beat", "standbyState", "standby", "handover"].enumerated() {
            #expect(harness.send(.streamBytes(stream, H.sse([(10 + index, bad, "{\"cụt")]))).isEmpty)
        }
        #expect(harness.client.ignoredEvents == ignored + 4)
        // Mất vai.
        let lost = harness.send(
            .streamBytes(stream, H.sse([(20, "assign", H.json(NodeAssignment(displays: ["D1": .program])))])))
        #expect(Self.standby(lost) == [.role(false)])
    }

    @Test("Sự kiện cắt giữa dòng ghép lại đúng; nhịp dồn không làm vẽ lại cảnh đã bị thay")
    func splitEvents() throws {
        var harness = H()
        let stream = harness.online(assignment: Self.standbyRole)
        let state = try #require(StandbyStateEnvelope(term: 0, seq: 1, snapshot: Data("{\"a\":\"ế\"}".utf8)))
        let data = H.sse([(3, "standbyState", state.line)])
        var got: [StandbyClientEffect] = []
        for byte in data {
            got += Self.standby(harness.send(.streamBytes(stream, Data([byte]))))
        }
        #expect(got == [.state(state)])
        let beat = H.json(StandbyBeat(term: 0, at: F.t0, uiAge: 1, frameAge: 1, live: true))
        let burst = harness.send(
            .streamBytes(
                stream,
                H.sse([
                    (4, "scene", F.json(F.scene(1, [F.textLayer("1")]))), (5, "beat", beat),
                    (6, "scene", F.json(F.scene(2, [F.textLayer("2")]))),
                ])))
        #expect(burst.presented.map(\.revision) == [2])
    }

    @Test("resync: máy dự phòng lấy lại ảnh chụp và số phiên bản từ GET /node/scene")
    func resync() throws {
        var harness = H()
        let stream = harness.online(assignment: Self.standbyRole)
        let asked = harness.send(.streamBytes(stream, H.sse([(3, "resync", #"{"state":1}"#)])))
        let request = try #require(asked.requests.first { $0.path == "/node/scene" })
        let state = try #require(StandbyStateEnvelope(term: 0, seq: 8, snapshot: Data("{\"x\":[1,2]}".utf8)))
        var snapshot = NodeSceneSnapshot(epoch: F.epochA, scenes: [])
        snapshot.standby = StandbyNotice(library: 2)
        let response = NodeRouter.scene(snapshot, standbyState: state)
        let effects = harness.send(
            .response(
                request.id, status: 200, headers: [:], body: String(decoding: response.body, as: UTF8.self)))
        #expect(Self.standby(effects) == [.notice(StandbyNotice(library: 2)), .state(state)])
    }

    @Test("Yêu cầu của máy dự phòng mang mã thiết bị, đường dẫn đã mã hoá")
    func requests() throws {
        var harness = H()
        #expect(harness.client.standbyRequest(path: StandbyPath.library) == nil)
        _ = harness.online()
        let file = try #require(
            harness.client.standbyRequest(path: StandbyPath.file("bài/1 a.json"), headers: ["Range": "bytes=5-"]))
        #expect(file.path == "/node/standby/file/b%C3%A0i/1%20a.json")
        #expect(file.headers == ["Range": "bytes=5-", "Authorization": "Bearer " + H.token])
        let ack = try #require(harness.client.standbyAckRequest(StandbyAck(term: 1, seq: 2, ready: true)))
        #expect(ack.method == "POST" && ack.path == "/node/standby/ack" && !ack.body.isEmpty)
    }
}
