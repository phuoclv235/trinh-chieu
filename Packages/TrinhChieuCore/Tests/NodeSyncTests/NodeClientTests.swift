import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

/// Bộ sinh mã ghép giả: 123456, 234567, ...
final class FakeCodeSource: @unchecked Sendable {
    private let lock = NSLock()
    private var value: UInt64 = 12_345

    func next() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        value += 111_111
        return value
    }
}

/// Một `NodeClient` với đồng hồ đơn điệu giả để đưa sự kiện và soát việc ra.
struct ClientHarness {
    static let token = String(repeating: "a", count: 43)
    static let endpoint = NodeMasterEndpoint(
        masterID: NodeFixtures.masterID, name: "Máy chủ", host: "192.168.1.20", port: 8717)

    var client: NodeClient
    var time: TimeInterval = 100

    /// TM.19: harness đóng vai máy chủ thật trả lời `POST /node/prove` ngay trong cùng lần `send`, ký bằng mã thiết bị
    /// máy con đang giữ. Trạng thái máy chủ theo `hello` gần nhất đưa qua luồng (máy chủ mở lại, đổi nhiệm kỳ). Tắt
    /// `autoProve` để tự trả lời trong test TM.19.
    var autoProve = true
    var masterTerm = 0
    var masterEpoch = NodeFixtures.epochA
    var masterID = NodeFixtures.masterID
    /// Máy chủ ở một địa chỉ cụ thể (máy chính cũ còn chạy ở địa chỉ cũ): ký theo nhiệm kỳ, `epoch` riêng.
    var hosts: [String: (term: Int, epoch: UUID)] = [:]
    /// Mã thiết bị máy con đang giữ (theo `start` và `saveCredentials`).
    var heldToken: String?
    /// Luồng cũ mà harness đã nối lại sau khi `hello` lệch lần chứng minh: sự kiện sau gửi theo mã cũ đi sang luồng mới.
    var aliases: [NodeRequestID: NodeRequestID] = [:]

    init(acceptsLooks: Bool = false) {
        let codes = FakeCodeSource()
        client = NodeClient(
            nodeID: NodeFixtures.nodeA, name: "Máy thử", app: NodeFixtures.app, acceptsLooks: acceptsLooks,
            random: { codes.next() })
    }

    @discardableResult
    mutating func send(_ event: NodeClientEvent, after seconds: TimeInterval = 0) -> [NodeClientEffect] {
        time += seconds
        var event = event
        switch event {
        case .start(let token, _, _, _):
            heldToken = token
            aliases = [:]
        case .streamOpened(let id):
            event = .streamOpened(alias(id))
        case .streamBytes(let id, let data):
            event = .streamBytes(alias(id), data)
            noteHello(in: data)
        case .streamClosed(let id):
            event = .streamClosed(alias(id))
        case .requestFailed(let id):
            event = .requestFailed(alias(id))
        case .response(let id, let status, let headers, let body):
            event = .response(alias(id), status: status, headers: headers, body: body)
        default:
            break
        }
        let effects = client.handle(event, now: NodeClientTime(uptime: time))
        var all = effects
        all += follow(effects, after: event)
        return all
    }

    private func alias(_ id: NodeRequestID) -> NodeRequestID {
        var current = id
        while let next = aliases[current] {
            current = next
        }
        return current
    }

    /// `hello` mang trạng thái máy chủ (TM.19 luật 5): harness ký theo đúng trạng thái đó ở lần hỏi sau.
    private mutating func noteHello(in data: Data) {
        var parser = SSEParser(maxEventBytes: NodeClient.maxBodyBytes)
        for message in parser.feed(data) where message.event == NodeEventName.hello {
            if let hello = NodeCoding.decode(NodeHello.self, from: message.data) {
                // Lời chào nhiệm kỳ thấp hơn là máy chính cũ trả lời; máy con tự bỏ, harness giữ máy chủ đúng.
                if hello.term >= masterTerm {
                    masterTerm = hello.term
                    masterEpoch = hello.epoch
                    masterID = hello.masterID
                }
            }
        }
    }

    /// Trả lời `prove` như máy chủ thật; luồng mở lại sau `hello` lệch thì mở luồng mới và đưa lại các byte vừa gửi.
    private mutating func follow(_ effects: [NodeClientEffect], after event: NodeClientEvent) -> [NodeClientEffect] {
        for effect in effects {
            if case .saveCredentials(let token, _) = effect {
                heldToken = token
            }
            if case .clearCredentials = effect {
                heldToken = nil
            }
        }
        guard autoProve else {
            return []
        }
        var all: [NodeClientEffect] = []
        for request in effects.requests where request.path == NodeProof.path {
            guard let token = heldToken, let body = NodeCoding.decode(NodeProveRequest.self, from: request.body)
            else {
                continue
            }
            let addr = NodeProof.normalizedAddress(request.endpoint.host) ?? ""
            let state = hosts[request.endpoint.host] ?? (masterTerm, masterEpoch)
            let message = NodeProof.message(
                status: .paired, nodeID: body.nodeID, nonce: body.nonce, masterID: masterID, term: state.term,
                epoch: state.epoch, addr: addr)
            let reply = NodeProveReply(
                addr: addr, epoch: state.epoch, masterID: masterID,
                proof: NodeProof.sign(token: token, message: message),
                status: .paired, term: state.term)
            let answered = client.handle(
                .response(request.id, status: 200, headers: [:], body: Self.json(reply)),
                now: NodeClientTime(uptime: time))
            all += answered
            all += follow(answered, after: event)
            // `hello` lệch làm máy con đóng luồng rồi hỏi lại: mở luồng mới, đưa lại các byte đang gửi.
            if case .streamBytes(let old, let data) = event, let fresh = answered.streams.first {
                aliases[old] = fresh.id
                let opened = client.handle(.streamOpened(fresh.id), now: NodeClientTime(uptime: time))
                let replayed = client.handle(.streamBytes(fresh.id, data), now: NodeClientTime(uptime: time))
                all += opened + replayed
                all += follow(opened + replayed, after: .streamOpened(fresh.id))
            }
        }
        return all
    }

    /// Thân `200` của `POST /node/prove` cho `request`, ký bằng `token` (mặc định mã máy con đang giữ).
    func proveBody(
        _ request: NodeRequest, status: NodeProof.Status = .paired, term: Int = 0, epoch: UUID = NodeFixtures.epochA,
        masterID: UUID = NodeFixtures.masterID, addr: String? = nil, token: String? = nil
    ) -> String {
        let body = NodeCoding.decode(NodeProveRequest.self, from: request.body)
        let addr = addr ?? NodeProof.normalizedAddress(request.endpoint.host) ?? ""
        let message = NodeProof.message(
            status: status, nodeID: body?.nodeID ?? NodeFixtures.nodeA, nonce: body?.nonce ?? "", masterID: masterID,
            term: term, epoch: epoch, addr: addr)
        let proof = NodeProof.sign(token: token ?? heldToken ?? "", message: message)
        return Self.json(
            NodeProveReply(addr: addr, epoch: epoch, masterID: masterID, proof: proof, status: status, term: term))
    }

    /// Đã ghép, luồng đang mở, đã nhận `hello` (epoch A) và `assign` program. Trả mã luồng.
    mutating func online(assignment: NodeAssignment = NodeAssignment(displays: ["D1": .program])) -> NodeRequestID {
        send(.start(savedToken: Self.token, savedMasterID: NodeFixtures.masterID))
        let opened = send(.masterFound(Self.endpoint))
        guard let stream = opened.streams.first else {
            return NodeRequestID(0)
        }
        send(.streamOpened(stream.id))
        send(.streamBytes(stream.id, Self.sse([(1, "hello", Self.helloJSON()), (2, "assign", Self.json(assignment))])))
        return stream.id
    }

    static func helloJSON(epoch: UUID = NodeFixtures.epochA, proto: Int = NodeProtocolVersion.current) -> String {
        json(
            NodeHello(
                masterID: NodeFixtures.masterID, masterName: "Máy chủ", epoch: epoch, proto: proto, now: NodeFixtures.t0
            ))
    }

    static func json<T: Encodable>(_ value: T) -> String {
        NodeCoding.encodeLine(value) ?? "{}"
    }

    static func sse(_ events: [(Int, String, String)]) -> Data {
        Data(events.map { SSEMessage(sequence: $0.0, event: $0.1, data: $0.2).text }.joined().utf8)
    }
}

extension [NodeClientEffect] {
    var requests: [NodeRequest] {
        compactMap {
            if case .request(let request) = $0 {
                return request
            }
            return nil
        }
    }

    var streams: [NodeRequest] {
        compactMap {
            if case .openStream(let request) = $0 {
                return request
            }
            return nil
        }
    }

    var presented: [NodePresentedScene] {
        compactMap {
            if case .present(let scene) = $0 {
                return scene
            }
            return nil
        }
    }

    func timer(_ kind: NodeTimer) -> TimeInterval? {
        for effect in self {
            if case .setTimer(let timer, let after) = effect, timer == kind {
                return after
            }
        }
        return nil
    }

    var phases: [NodeClientPhase] {
        compactMap {
            if case .phaseChanged(let phase) = $0 {
                return phase
            }
            return nil
        }
    }

    var codes: [String] {
        compactMap {
            if case .showPairingCode(let code, _) = $0 {
                return code
            }
            return nil
        }
    }
}

@Suite("TM.4: NodeClient, máy trạng thái phía máy con")
struct NodeClientTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    // MARK: - Ghép

    @Test("Ghép đúng: mã 6 số, hỏi mỗi 2 giây, nhận mã thiết bị rồi mở luồng có Authorization")
    func pairing() throws {
        var harness = ClientHarness()
        let started = harness.send(.start(savedToken: nil, savedMasterID: nil))
        #expect(started == [.browse])
        let found = harness.send(.masterFound(H.endpoint))
        let code = try #require(found.codes.first)
        #expect(code.count == 6 && code.allSatisfy(\.isNumber))
        #expect(harness.client.phase == .pairing(code: code))
        let pair = try #require(found.requests.first)
        #expect(pair.method == "POST" && pair.path == "/node/pair")
        #expect(pair.headers["Authorization"] == nil)
        let body = try #require(NodeCoding.decode(NodePairBody.self, from: pair.body))
        #expect(body.code == code && body.nodeID == F.nodeA)

        let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000009") ?? UUID()
        let accepted = harness.send(
            .response(pair.id, status: 202, headers: [:], body: H.json(NodePairPending(requestID: requestID))))
        #expect(accepted.timer(.pairPoll) == 2)
        let poll = try #require(harness.send(.timerFired(.pairPoll), after: 2).requests.first)
        #expect(poll.path == "/node/pair/" + requestID.uuidString)
        #expect(harness.send(.response(poll.id, status: 202, headers: [:], body: "{}")).timer(.pairPoll) == 2)

        let poll2 = try #require(harness.send(.timerFired(.pairPoll), after: 2).requests.first)
        let approved = NodePairApproved(token: H.token, masterID: F.masterID, masterName: "Máy chủ")
        let done = harness.send(.response(poll2.id, status: 200, headers: [:], body: H.json(approved)))
        #expect(done.contains(.saveCredentials(token: H.token, masterID: F.masterID)))
        #expect(done.contains(.hidePairingCode))
        let stream = try #require(done.streams.first)
        #expect(stream.path == "/node/events")
        #expect(stream.headers["Authorization"] == "Bearer " + H.token)
        #expect(stream.headers["Last-Event-ID"] == nil)
        #expect(harness.client.phase == .connecting)
        #expect(harness.client.hasCredentials)
    }

    @Test("410 khi hỏi: mã mới, gửi lại ngay")
    func pairingGone() throws {
        var harness = ClientHarness()
        harness.send(.start(savedToken: nil, savedMasterID: nil))
        let found = harness.send(.masterFound(H.endpoint))
        let first = try #require(found.codes.first)
        let pair = try #require(found.requests.first)
        let pending = NodePairPending(requestID: F.epochB)
        harness.send(.response(pair.id, status: 202, headers: [:], body: H.json(pending)))
        let poll = try #require(harness.send(.timerFired(.pairPoll), after: 2).requests.first)
        let gone = harness.send(.response(poll.id, status: 410, headers: [:], body: "{\"error\":\"gone\"}"))
        let second = try #require(gone.codes.first)
        #expect(second != first)
        let again = try #require(gone.requests.first)
        #expect(again.path == "/node/pair")
        #expect(NodeCoding.decode(NodePairBody.self, from: again.body)?.code == second)
    }

    @Test("409 khác phiên bản khi ghép: incompatible, thử lại sau 60 giây")
    func pairingVersion() throws {
        var harness = ClientHarness()
        harness.send(.start(savedToken: nil, savedMasterID: nil))
        let pair = try #require(harness.send(.masterFound(H.endpoint)).requests.first)
        let effects = harness.send(
            .response(pair.id, status: 409, headers: [:], body: "{\"error\":\"version\",\"proto\":2}"))
        #expect(harness.client.phase == .incompatible(masterProto: 2))
        #expect(effects.timer(.pairRetry) == 60)
        let retry = harness.send(.timerFired(.pairRetry), after: 60)
        #expect(retry.requests.first?.path == "/node/pair")
    }

    @Test("429 chờ theo Retry-After, có trần 120 giây; thiếu thì 30")
    func pairingRateLimited() throws {
        for (header, expected) in [("45", 45.0), ("1000", 120.0), ("rác", 30.0)] {
            var harness = ClientHarness()
            harness.send(.start(savedToken: nil, savedMasterID: nil))
            let pair = try #require(harness.send(.masterFound(H.endpoint)).requests.first)
            let effects = harness.send(
                .response(pair.id, status: 429, headers: ["Retry-After": header], body: "{\"error\":\"rate\"}"))
            #expect(effects.timer(.pairRetry) == expected)
        }
    }

    // MARK: - Nối

    @Test("401 khi mở luồng (TM.19): giữ mã, bỏ lần chứng minh, nối lại thì hỏi prove trước")
    func unauthorized() throws {
        var harness = ClientHarness()
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        let stream = try #require(harness.send(.masterFound(H.endpoint)).streams.first)
        let effects = harness.send(.response(stream.id, status: 401, headers: [:], body: "{\"error\":\"token\"}"))
        #expect(!effects.contains(.clearCredentials))
        #expect(effects.codes.isEmpty)
        #expect(harness.client.hasCredentials)
        #expect(effects.timer(.reconnect) != nil)
        harness.autoProve = false
        let retry = harness.send(.timerFired(.reconnect), after: 1)
        #expect(retry.requests.map(\.path) == [NodeProof.path])
        #expect(retry.streams.isEmpty)
    }

    @Test("401 ở chế độ cũ (máy chủ bản cũ, chưa từng xác minh): xoá mã thiết bị, về ghép với mã mới")
    func unauthorizedLegacy() throws {
        var harness = ClientHarness()
        harness.autoProve = false
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        let prove = try #require(harness.send(.masterFound(H.endpoint)).requests.first)
        let legacy = harness.send(.response(prove.id, status: 404, headers: [:], body: "{\"error\":\"not-found\"}"))
        #expect(legacy.contains(.masterUnverified(.outdated)))
        let stream = try #require(legacy.streams.first)
        #expect(stream.headers["Authorization"] == "Bearer " + H.token)
        let effects = harness.send(.response(stream.id, status: 401, headers: [:], body: "{\"error\":\"token\"}"))
        #expect(effects.contains(.clearCredentials))
        #expect(!effects.codes.isEmpty)
        #expect(effects.requests.first?.path == "/node/pair")
        #expect(!harness.client.hasCredentials)
    }

    @Test("Máy chủ khác masterID đã lưu thì bỏ qua")
    func otherMaster() {
        var harness = ClientHarness()
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        let other = NodeMasterEndpoint(masterID: F.epochB, host: "192.168.1.30", port: 8717)
        #expect(harness.send(.masterFound(other)).isEmpty)
        #expect(harness.client.phase == .searching)
    }

    @Test("Nối lại 0,5, 1, 2, 4 rồi 5 giây mãi; hello đặt lại nhịp; nối lại gửi Last-Event-ID và X-Node-Epoch")
    func reconnectSequence() throws {
        var harness = ClientHarness()
        var stream = harness.online()
        var delays: [TimeInterval] = []
        for attempt in 1...6 {
            let closed = harness.send(.streamClosed(stream))
            #expect(harness.client.phase == .reconnecting(attempt: attempt))
            delays.append(try #require(closed.timer(.reconnect)))
            let retry = try #require(harness.send(.timerFired(.reconnect), after: 1).streams.first)
            #expect(retry.headers["Last-Event-ID"] == "2")
            #expect(retry.headers["X-Node-Epoch"] == F.epochA.uuidString)
            stream = retry.id
        }
        #expect(delays == [0.5, 1, 2, 4, 5, 5])
        harness.send(.streamOpened(stream))
        harness.send(.streamBytes(stream, H.sse([(1, "hello", H.helloJSON(epoch: F.epochB))])))
        #expect(harness.client.phase == .online)
        #expect(harness.send(.streamClosed(stream)).timer(.reconnect) == 0.5)
    }

    @Test("Nối lại mãi không được: cứ 3 lần hỏi Bonjour lại, máy chủ ở địa chỉ mới thì nối tới đó (C5)")
    func rediscoversNewAddress() throws {
        var harness = ClientHarness()
        var stream = harness.online()
        var browses = 0
        for _ in 1...6 {
            if harness.send(.streamClosed(stream)).contains(.browse) { browses += 1 }
            stream = try #require(harness.send(.timerFired(.reconnect), after: 10).streams.first?.id)
        }
        #expect(browses == 2)
        harness.send(.streamClosed(stream))
        var moved = H.endpoint
        moved.host = "192.168.1.77"
        let effects = harness.send(.masterFound(moved), after: 0.1)
        #expect(effects.streams.first?.endpoint == moved)
    }

    @Test("503 khi mở luồng: chờ theo Retry-After")
    func busy() throws {
        var harness = ClientHarness()
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        let stream = try #require(harness.send(.masterFound(H.endpoint)).streams.first)
        let effects = harness.send(.response(stream.id, status: 503, headers: ["retry-after": "5"], body: "{}"))
        #expect(effects.timer(.reconnect) == 5)
    }

    @Test("Máy chủ hiện lại khi đang chờ nối lại: thử ngay")
    func masterFoundWhileReconnecting() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        harness.send(.streamClosed(stream))
        let effects = harness.send(.masterFound(H.endpoint), after: 0.1)
        #expect(effects.contains(.cancelTimer(.reconnect)))
        #expect(effects.streams.count == 1)
    }

    // MARK: - Luồng

    @Test("hello khác phiên bản: đóng luồng, incompatible")
    func helloVersion() throws {
        var harness = ClientHarness()
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        let stream = try #require(harness.send(.masterFound(H.endpoint)).streams.first)
        harness.send(.streamOpened(stream.id))
        let effects = harness.send(.streamBytes(stream.id, H.sse([(1, "hello", H.helloJSON(proto: 9))])))
        #expect(effects.contains(.closeStream(stream.id)))
        #expect(harness.client.phase == .incompatible(masterProto: 9))
        #expect(effects.timer(.reconnect) == 60)
    }

    @Test("scene được gán thì vẽ; resync lấy GET /node/scene rồi đưa từng cảnh qua cổng")
    func sceneAndResync() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        let scene1 = F.json(F.scene(1, [F.textLayer("Một")]))
        let applied = harness.send(.streamBytes(stream, H.sse([(3, "scene", scene1)])))
        #expect(applied.presented.map(\.revision) == [1])
        // Cảnh của đích không được gán thì không vẽ.
        let stage = F.json(F.scene(1, [F.textLayer("Nhắc")]), target: .stage)
        #expect(harness.send(.streamBytes(stream, H.sse([(4, "scene", stage)]))).presented.isEmpty)

        let resync = harness.send(.streamBytes(stream, H.sse([(5, "resync", #"{"state":1}"#)])))
        let request = try #require(resync.requests.first { $0.path == "/node/scene" })
        let envelope = NodeSceneEnvelope(
            epoch: F.epochA, target: .program, scene: F.scene(4, [F.textLayer("Bốn")]), sentAt: F.t0)
        let broken = "{\"epoch\":\"\(F.epochA.uuidString)\",\"target\":\"stage\",\"scene\":5}"
        let body = "{\"epoch\":\"\(F.epochA.uuidString)\",\"scenes\":[\(H.json(envelope)),\(broken)]}"
        let effects = harness.send(.response(request.id, status: 200, headers: [:], body: body))
        #expect(effects.presented.map(\.revision) == [4])
        #expect(harness.client.gate.incompatibleCount == 1)
    }

    @Test(
        "C6: resync của máy chủ bản cũ (không có state): lấy cảnh xong thì nối mới không Last-Event-ID, 60 giây một lần"
    )
    func oldMasterResyncReopens() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        let old = "{\"epoch\":\"\(F.epochA.uuidString)\",\"scene\":\"/node/scene\"}"
        let asked = harness.send(.streamBytes(stream, H.sse([(5, "resync", old)])))
        let request = try #require(asked.requests.first { $0.path == "/node/scene" })
        let body = "{\"epoch\":\"\(F.epochA.uuidString)\",\"scenes\":[]}"
        let reopened = harness.send(.response(request.id, status: 200, headers: [:], body: body))
        #expect(reopened.contains(.closeStream(stream)))
        let fresh = try #require(reopened.streams.first)
        #expect(fresh.headers["Last-Event-ID"] == nil)
        #expect(harness.client.phase == .online)
        harness.send(.streamOpened(fresh.id))
        harness.send(.streamBytes(fresh.id, H.sse([(1, "hello", H.helloJSON())])))
        // Lần hai trong 60 giây: chỉ lấy cảnh, không nối lại.
        let second = harness.send(.streamBytes(fresh.id, H.sse([(6, "resync", old)])), after: 30)
        let again = try #require(second.requests.first { $0.path == "/node/scene" })
        #expect(harness.send(.response(again.id, status: 200, headers: [:], body: body)).streams.isEmpty)
        // Máy chủ mới (có state): không nối lại.
        let third = harness.send(.streamBytes(fresh.id, H.sse([(7, "resync", #"{"state":1}"#)])), after: 60)
        let latest = try #require(third.requests.first { $0.path == "/node/scene" })
        #expect(harness.send(.response(latest.id, status: 200, headers: [:], body: body)).streams.isEmpty)
    }

    @Test("Nhiều cảnh dồn trong một khối: chỉ vẽ cảnh mới nhất của mỗi đích")
    func coalesce() {
        var harness = ClientHarness()
        let stream = harness.online()
        let events = (3...12).map { (Int($0), "scene", F.json(F.scene(UInt64($0), [F.textLayer("T\($0)")]))) }
        let effects = harness.send(.streamBytes(stream, H.sse(events)))
        #expect(effects.presented.map(\.revision) == [12])
    }

    @Test("revoked: xoá mã thiết bị, về ghép, KHÔNG xoá cảnh đang vẽ")
    func revoked() {
        var harness = ClientHarness()
        let stream = harness.online()
        harness.send(.streamBytes(stream, H.sse([(3, "scene", F.json(F.scene(7, [F.textLayer("Bảy")])))])))
        let effects = harness.send(.streamBytes(stream, H.sse([(4, "revoked", "{\"reason\":\"revoked\"}")])))
        #expect(effects.contains(.clearCredentials))
        #expect(effects.contains(.closeStream(stream)))
        let phases = effects.phases
        #expect(phases.first == .revoked)
        #expect(phases.last.map { if case .pairing = $0 { true } else { false } } == true)
        #expect(effects.presented.isEmpty)
        #expect(harness.client.gate.appliedRevisions[.program] == 7)
        #expect(!harness.client.hasCredentials)
    }

    @Test("bye: báo ứng dụng, đóng luồng, nối lại theo nhịp; sự kiện sau bye trong cùng khối bị bỏ")
    func bye() {
        var harness = ClientHarness()
        let stream = harness.online()
        let scene = F.json(F.scene(3, [F.textLayer("Sau")]))
        let effects = harness.send(
            .streamBytes(stream, H.sse([(3, "bye", "{\"reason\":\"shutdown\"}"), (4, "scene", scene)])))
        #expect(effects.contains(.masterSaysBye))
        #expect(effects.contains(.closeStream(stream)))
        #expect(effects.timer(.reconnect) == 0.5)
        #expect(effects.presented.isEmpty)
    }

    @Test("Im lặng 35 giây: đóng luồng, nối lại; có byte thì hẹn lại phần còn lại")
    func silence() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        harness.send(.streamBytes(stream, Data(": giữ kết nối\n\n".utf8)), after: 20)
        let rearm = harness.send(.timerFired(.silence), after: 15)
        #expect(rearm.timer(.silence) == 20)
        let dead = harness.send(.timerFired(.silence), after: 20)
        #expect(dead.contains(.closeStream(stream)))
        #expect(harness.client.phase == .reconnecting(attempt: 1))
    }

    @Test("Sự kiện lạ bị bỏ qua (máy chủ mới hơn)")
    func unknownEvent() {
        var harness = ClientHarness()
        let stream = harness.online()
        let before = harness.client.ignoredEvents
        let effects = harness.send(.streamBytes(stream, H.sse([(3, "laterEvent", "{\"x\":1}")])))
        #expect(effects.isEmpty)
        #expect(harness.client.ignoredEvents == before + 1)
        #expect(harness.client.phase == .online)
    }

    @Test("Luồng byte cắt ở mọi vị trí cho cùng việc ra như nạp một lần")
    func splitBytes() {
        var whole = ClientHarness()
        let streamA = whole.online()
        let events = [
            (3, "scene", F.json(F.scene(1, [F.textLayer("Chữ có dấu: Ánh sáng")]))),
            (4, "manifest", "{\"version\":3}"),
            (5, "scene", F.json(F.scene(2, [F.textLayer("Hai")]), target: .stage)),
        ]
        let bytes = H.sse(events)
        let expected = whole.send(.streamBytes(streamA, bytes))
        for cut in stride(from: 1, to: bytes.count, by: 7) {
            var split = ClientHarness()
            let streamB = split.online()
            var effects = split.send(.streamBytes(streamB, bytes.prefix(cut)))
            effects += split.send(.streamBytes(streamB, bytes.suffix(from: cut)))
            #expect(effects == expected, "cắt ở byte \(cut)")
        }
    }

    // MARK: - Trần, đồng hồ, báo cáo, media

    @Test("Thân trả lời quá 4 MB coi như hỏng")
    func oversizedBody() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        let effects = harness.send(.streamBytes(stream, H.sse([(3, "resync", #"{"state":1}"#)])))
        let request = try #require(effects.requests.first { $0.path == "/node/scene" })
        let huge = String(repeating: " ", count: NodeClient.maxBodyBytes + 1)
        let result = harness.send(.response(request.id, status: 200, headers: [:], body: huge))
        #expect(result.presented.isEmpty)
        #expect(harness.client.inFlightCount < NodeClient.maxInFlight)
    }

    @Test("Đồng hồ: POST /node/clock theo nhịp đo dồn; t1, t4 là uptime; trả lời hỏng bị bỏ")
    func clockSamples() throws {
        var harness = ClientHarness()
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        let stream = try #require(harness.send(.masterFound(H.endpoint)).streams.first)
        harness.send(.streamOpened(stream.id))
        let hello = harness.send(.streamBytes(stream.id, H.sse([(1, "hello", H.helloJSON())])))
        let first = try #require(hello.requests.first { $0.path == "/node/clock" })
        #expect(NodeCoding.decode(NodeClockRequest.self, from: first.body)?.t1 == harness.time)
        // Máy chủ lệch: giờ máy chủ = uptime + 1 799 999 000; đường đi 1 ms mỗi chiều.
        let t1 = harness.time
        let offset: TimeInterval = 1_799_999_000
        let reply = NodeClockReply(
            t1: t1, t2: Date(timeIntervalSince1970: t1 + 0.001 + offset),
            t3: Date(timeIntervalSince1970: t1 + 0.001 + offset))
        let answered = harness.send(.response(first.id, status: 200, headers: [:], body: H.json(reply)), after: 0.002)
        #expect(answered.timer(.clock) == ClockEstimator.burstDelay)
        let estimate = try #require(harness.client.clock.estimate)
        #expect(abs(estimate.offset - offset) < 1e-4)

        let second = try #require(
            harness.send(.timerFired(.clock), after: 0.05).requests.first { $0.path == "/node/clock" })
        harness.send(.response(second.id, status: 200, headers: [:], body: "{\"t1\":\"rác\"}"))
        #expect(harness.client.clock.estimate?.sampleCount == 1)
    }

    @Test("Báo cáo: gửi ngay khi đổi đáng kể, không dày hơn 4 lần mỗi giây, rồi 2 giây một lần")
    func reportCadence() throws {
        var harness = ClientHarness()
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        let stream = try #require(harness.send(.masterFound(H.endpoint)).streams.first)
        let opened = harness.send(.streamOpened(stream.id))
        let firstReport = try #require(opened.requests.first { $0.path == "/node/report" })
        harness.send(.response(firstReport.id, status: 200, headers: [:], body: "{\"result\":\"ok\"}"))
        let events = [
            (1, "hello", H.helloJSON()), (2, "assign", H.json(NodeAssignment(displays: ["D1": .program]))),
            (3, "scene", F.json(F.scene(1, [F.textLayer("A")]))),
        ]
        let scene = harness.send(.streamBytes(stream.id, H.sse(events)), after: 0.05)
        #expect(scene.requests.first { $0.path == "/node/report" } == nil)
        #expect(abs((scene.timer(.report) ?? 0) - 0.2) < 1e-9)
        let fired = harness.send(.timerFired(.report), after: 0.2)
        let report = try #require(fired.requests.first { $0.path == "/node/report" })
        let body = try #require(NodeCoding.decode(NodeReport.self, from: report.body))
        #expect(body.nodeID == F.nodeA && body.applied[.program] == 1 && body.epoch == F.epochA)
        #expect(fired.timer(.report) == NodeClient.reportInterval)
        harness.send(.response(report.id, status: 200, headers: [:], body: "{\"result\":\"ok\"}"))
        // Đổi tiếp ngay: chưa đủ 0,25 giây thì hẹn, không gửi.
        let soon = harness.send(.displaysChanged([F.display("D1")]), after: 0.1)
        #expect(soon.requests.isEmpty)
        #expect(abs((soon.timer(.report) ?? 0) - 0.15) < 1e-9)
    }

    @Test("Báo cáo chờ quá 5 giây bị bỏ để gửi cái mới")
    func staleReport() throws {
        var harness = ClientHarness()
        harness.online()
        let fired = harness.send(.timerFired(.report), after: 6)
        let cancelled = fired.contains {
            if case .cancelRequest = $0 { true } else { false }
        }
        #expect(cancelled)
        #expect(fired.requests.contains { $0.path == "/node/report" })
    }

    @Test("mediaChanged: tệp tới thì vẽ lại cảnh thật")
    func mediaArrives() {
        var harness = ClientHarness()
        let stream = harness.online()
        let scene = F.json(F.scene(2, [F.imageLayer("nen"), F.textLayer("Chữ")]))
        let first = harness.send(.streamBytes(stream, H.sse([(3, "scene", scene)])))
        #expect(first.presented.first?.pendingMedia == ["nen"])
        let arrived = harness.send(.mediaChanged(available: ["nen"], plan: nil), after: 1.5)
        let shown = arrived.presented
        #expect(shown.count == 1 && shown.first?.isComplete == true && shown.first?.revision == 2)
    }

    @Test("manifest mới: tự lấy GET /node/manifest rồi phát manifestReceived")
    func manifest() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        let notice = harness.send(.streamBytes(stream, H.sse([(3, "manifest", "{\"version\":4}")])))
        let request = try #require(notice.requests.first { $0.path == "/node/manifest" })
        #expect(request.headers["Authorization"] == "Bearer " + H.token)
        let manifest = MediaManifest(version: 4, items: [F.item("nen", bytes: 10)])
        let effects = harness.send(.response(request.id, status: 200, headers: [:], body: H.json(manifest)))
        #expect(effects.contains(.manifestReceived(manifest)))
        // Cùng phiên bản thì không lấy lại.
        #expect(harness.send(.streamBytes(stream, H.sse([(4, "manifest", "{\"version\":4}")]))).requests.isEmpty)
    }

    @Test("Mất máy chủ, đứt mạng, epoch mới: không bao giờ có việc xoá màn, cảnh giữ nguyên")
    func neverBlank() {
        var harness = ClientHarness()
        let stream = harness.online()
        harness.send(.streamBytes(stream, H.sse([(3, "scene", F.json(F.scene(5, [F.textLayer("Năm")])))])))
        harness.send(.masterLost)
        harness.send(.streamClosed(stream))
        let retry = harness.send(.timerFired(.reconnect), after: 0.5).streams.first?.id ?? NodeRequestID(0)
        harness.send(.streamOpened(retry))
        let effects = harness.send(.streamBytes(retry, H.sse([(1, "hello", H.helloJSON(epoch: F.epochB))])))
        #expect(effects.presented.isEmpty)
        #expect(harness.client.gate.appliedRevisions[.program] == 5)
    }

    @Test("Kết quả trễ của yêu cầu đã huỷ hay lạ bị bỏ qua")
    func staleResults() {
        var harness = ClientHarness()
        harness.online()
        #expect(harness.send(.response(NodeRequestID(999), status: 200, headers: [:], body: "{}")).isEmpty)
        #expect(harness.send(.streamBytes(NodeRequestID(999), Data("event: x\n".utf8))).isEmpty)
        #expect(harness.send(.timerFired(.pairPoll)).isEmpty)
    }
}
