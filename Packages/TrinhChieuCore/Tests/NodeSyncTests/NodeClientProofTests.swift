import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

/// TM.19 mục 4.3: máy con chỉ gửi mã thiết bị tới địa chỉ đã chứng minh.
@Suite("TM.19: máy con xác minh máy chủ (NodeClient)")
struct NodeClientProofTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    static let impostor = NodeMasterEndpoint(
        masterID: F.masterID, name: "Máy chủ", host: "192.168.1.66", port: 8717, term: 99)

    /// Máy con đã ghép, tự trả lời `prove`.
    private static func manual() -> ClientHarness {
        var harness = H()
        harness.autoProve = false
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        return harness
    }

    private static func authorized(_ effects: [NodeClientEffect]) -> [NodeRequest] {
        (effects.requests + effects.streams).filter { $0.headers["Authorization"] != nil }
    }

    @Test("Chưa chứng minh thì chỉ hỏi prove, không mang Authorization; chứng minh đúng thì mở luồng, đặt secured")
    func provesFirst() throws {
        var harness = Self.manual()
        let found = harness.send(.masterFound(H.endpoint))
        let prove = try #require(found.requests.first)
        #expect(found.requests.count == 1 && found.streams.isEmpty)
        #expect(prove.path == NodeProof.path && prove.method == "POST" && prove.headers["Authorization"] == nil)
        let body = try #require(NodeCoding.decode(NodeProveRequest.self, from: prove.body))
        #expect(body.nodeID == F.nodeA && NodeProof.isWellFormedNonce(body.nonce))
        #expect(!harness.client.secured)
        let done = harness.send(
            .response(prove.id, status: 200, headers: [:], body: harness.proveBody(prove, term: 2, epoch: F.epochB)))
        #expect(done.contains(.masterSecured))
        #expect(done.contains(.termRaised(2)))
        let stream = try #require(done.streams.first)
        #expect(stream.endpoint == H.endpoint && stream.headers["Authorization"] == "Bearer " + H.token)
        #expect(harness.client.secured)
        // Mỗi lần hỏi một số mới.
        harness.send(.streamClosed(stream.id))
        harness.send(.masterFound(Self.impostor))
        let next = harness.send(.timerFired(.reconnect), after: 1)
        #expect(
            next.requests.isEmpty || next.requests.allSatisfy { $0.path != NodeProof.path || $0.body != prove.body })
    }

    @Test(
        "Trả lời không hợp lệ: sai proof, sai nonce, sai addr, sai masterID, unknown-node, rác: giữ mã, không mở luồng",
        arguments: ["proof", "nonce", "addr", "master", "unknown", "junk", "term"])
    func rejectsBadProof(kind: String) throws {
        var harness = Self.manual()
        let prove = try #require(harness.send(.masterFound(H.endpoint)).requests.first)
        let body: String
        var status = 200
        switch kind {
        case "proof": body = harness.proveBody(prove, token: String(repeating: "z", count: 43))
        case "nonce":
            var other = prove
            other.body =
                NodeCoding.encodeLine(NodeProveRequest(nodeID: F.nodeA, nonce: String(repeating: "C", count: 43)))
                ?? ""
            body = harness.proveBody(other)
        case "addr": body = harness.proveBody(prove, addr: "192.168.1.66")
        case "master": body = harness.proveBody(prove, masterID: F.epochB)
        case "unknown":
            status = 404
            body = #"{"error":"unknown-node"}"#
        case "term": body = harness.proveBody(prove, term: -1)
        default: body = "rác {"
        }
        let effects = harness.send(.response(prove.id, status: status, headers: [:], body: body))
        #expect(!effects.contains(.clearCredentials))
        #expect(effects.streams.isEmpty && Self.authorized(effects).isEmpty)
        #expect(effects.contains(.masterUnverified(kind == "unknown" ? .refused : .mismatch)))
        #expect(effects.timer(.reconnect) == 5)
        #expect(harness.client.hasCredentials)
        // Địa chỉ đó vào danh sách không tin 30 giây: Bonjour báo lại thì thôi.
        #expect(harness.send(.masterFound(H.endpoint), after: 1).isEmpty)
        // Nhịp thử lại 5, 10, 30 rồi 30 mãi; vẫn chỉ hỏi prove.
        var delays: [TimeInterval] = []
        for _ in 0..<4 {
            let retry = harness.send(.timerFired(.reconnect), after: 5)
            let again = try #require(retry.requests.first)
            #expect(Self.authorized(retry).isEmpty && again.path == NodeProof.path)
            let answer = harness.send(.response(again.id, status: status, headers: [:], body: body))
            delays.append(answer.timer(.reconnect) ?? 0)
        }
        #expect(delays == [10, 30, 30, 30])
    }

    @Test("Báo cáo đếm số lần chứng minh hỏng trong 10 phút (unverifiedMasters), kẹp 99, vắng khi 0")
    func reportsUnverified() throws {
        var harness = H()
        let stream = harness.online()
        harness.autoProve = false
        let claim = try #require(harness.send(.masterFound(Self.impostor)).requests.first)
        let effects = harness.send(.response(claim.id, status: 200, headers: [:], body: "{}"))
        // Địa chỉ thử thêm (luật 1) hỏng không làm đứt luồng đang chạy.
        #expect(!effects.contains(.closeStream(stream)))
        #expect(!effects.contains { if case .masterUnverified = $0 { true } else { false } })
        let sent = (effects + harness.send(.timerFired(.report), after: 6)).requests.last { $0.path == "/node/report" }
        let decoded = try #require(sent.flatMap { NodeCoding.decode(NodeReport.self, from: $0.body) })
        #expect(decoded.unverifiedMasters == 1)
        var later: NodeRequest?
        for _ in 0..<4 {
            later = harness.send(.timerFired(.report), after: 200).requests.last { $0.path == "/node/report" } ?? later
            harness.send(.streamBytes(stream, Data(": giữ\n\n".utf8)))
        }
        let last = try #require(later.flatMap { NodeCoding.decode(NodeReport.self, from: $0.body) })
        #expect(last.unverifiedMasters == nil)
        #expect(NodeReport(nodeID: F.nodeA, app: F.app, unverifiedMasters: 500).unverifiedMasters == 99)
        #expect(NodeReport(nodeID: F.nodeA, app: F.app, unverifiedMasters: 0).unverifiedMasters == nil)
    }

    @Test("Bonjour có term lớn không đổi highestTerm, không đóng luồng đang chạy khi không chứng minh được")
    func bonjourTermIgnored() throws {
        var harness = H()
        let stream = harness.online()
        harness.autoProve = false
        let claim = try #require(harness.send(.masterFound(Self.impostor)).requests.first)
        #expect(claim.endpoint == Self.impostor && claim.headers["Authorization"] == nil)
        // Máy lạ chuyển tiếp câu trả lời của máy chủ thật (ký địa chỉ của máy chủ thật): addr lệch, bỏ.
        let relayed = harness.send(
            .response(
                claim.id, status: 200, headers: [:], body: harness.proveBody(claim, term: 99, addr: H.endpoint.host)))
        #expect(!relayed.contains(.closeStream(stream)) && relayed.streams.isEmpty)
        #expect(harness.client.highestTerm == 0)
        // Đang hỏi thì không hỏi thêm địa chỉ thứ hai.
        harness.send(.masterFound(Self.impostor), after: 31)
        var second = Self.impostor
        second.host = "192.168.1.67"
        #expect(harness.send(.masterFound(second)).requests.isEmpty)
    }

    @Test("hello lệch lần chứng minh: không áp cảnh nào, đóng luồng, hỏi lại ngay")
    func helloMustMatch() throws {
        var harness = Self.manual()
        let prove = try #require(harness.send(.masterFound(H.endpoint)).requests.first)
        let stream = try #require(
            harness.send(.response(prove.id, status: 200, headers: [:], body: harness.proveBody(prove, term: 3)))
                .streams.first)
        harness.send(.streamOpened(stream.id))
        let scene = F.json(F.scene(4, [F.textLayer("lạ")]))
        let hello = H.json(
            NodeHello(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochB, now: F.t0, term: 3))
        let effects = harness.send(
            .streamBytes(
                stream.id,
                H.sse([
                    (1, "hello", hello), (2, "assign", H.json(NodeAssignment(displays: ["D1": .program]))),
                    (3, "scene", scene),
                ])))
        #expect(effects.contains(.closeStream(stream.id)))
        #expect(effects.presented.isEmpty)
        #expect(!effects.contains { if case .assignment = $0 { true } else { false } })
        #expect(effects.requests.contains { $0.path == NodeProof.path })
        // Nhiệm kỳ cao hơn ở lời chào không được nâng: chỉ câu chứng minh nâng nhiệm kỳ.
        let higher = H.json(NodeHello(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, now: F.t0, term: 9))
        let reprove = try #require(effects.requests.first { $0.path == NodeProof.path })
        let next = try #require(
            harness.send(.response(reprove.id, status: 200, headers: [:], body: harness.proveBody(reprove, term: 3)))
                .streams.first)
        harness.send(.streamOpened(next.id))
        harness.send(.streamBytes(next.id, H.sse([(1, "hello", higher)])))
        #expect(harness.client.highestTerm == 3)
    }

    @Test("Câu revoked có chữ ký: xoá mã, về màn ghép")
    func signedRevoke() throws {
        var harness = Self.manual()
        let prove = try #require(harness.send(.masterFound(H.endpoint)).requests.first)
        let effects = harness.send(
            .response(prove.id, status: 200, headers: [:], body: harness.proveBody(prove, status: .revoked)))
        #expect(effects.contains(.clearCredentials))
        #expect(effects.phases.contains(.revoked))
        #expect(!harness.client.hasCredentials)
        // Câu revoked ký sai thì không xoá gì.
        var other = Self.manual()
        let ask = try #require(other.send(.masterFound(H.endpoint)).requests.first)
        let forged = other.send(
            .response(
                ask.id, status: 200, headers: [:],
                body: other.proveBody(ask, status: .revoked, token: String(repeating: "z", count: 43))))
        #expect(!forged.contains(.clearCredentials) && other.client.hasCredentials)
    }

    @Test("Máy chủ bản cũ (not-found): chưa secured thì chế độ cũ; đã secured thì không hạ cấp")
    func legacyAndNoDowngrade() throws {
        var legacy = Self.manual()
        let prove = try #require(legacy.send(.masterFound(H.endpoint)).requests.first)
        let opened = legacy.send(.response(prove.id, status: 404, headers: [:], body: #"{"error":"not-found"}"#))
        #expect(opened.streams.first?.headers["Authorization"] == "Bearer " + H.token)
        #expect(opened.contains(.masterUnverified(.outdated)))
        #expect(!legacy.client.secured)

        var secured = H()
        secured.autoProve = false
        secured.send(.start(savedToken: H.token, savedMasterID: F.masterID, secured: true))
        let ask = try #require(secured.send(.masterFound(H.endpoint)).requests.first)
        let refused = secured.send(.response(ask.id, status: 404, headers: [:], body: #"{"error":"not-found"}"#))
        #expect(refused.streams.isEmpty && Self.authorized(refused).isEmpty)
        #expect(refused.contains(.masterUnverified(.outdated)))
        #expect(!refused.contains(.clearCredentials))
    }

    @Test("Lỗi mạng, 429: nối không được, theo Retry-After; không vào danh sách không tin")
    func networkErrors() throws {
        var harness = Self.manual()
        let prove = try #require(harness.send(.masterFound(H.endpoint)).requests.first)
        let failed = harness.send(.requestFailed(prove.id))
        #expect(
            failed.timer(.reconnect) != nil
                && !failed.contains { if case .masterUnverified = $0 { true } else { false } })
        let again = try #require(harness.send(.timerFired(.reconnect), after: 1).requests.first)
        let limited = harness.send(.response(again.id, status: 429, headers: ["Retry-After": "40"], body: ""))
        #expect(limited.timer(.reconnect) == 40)
        // Không bị đưa vào danh sách không tin: Bonjour báo lại thì thử ngay.
        #expect(harness.send(.masterFound(H.endpoint)).requests.first?.path == NodeProof.path)
    }

    @Test("Địa chỉ gõ tay không so addr (VPN đổi địa chỉ); Bonjour thì phải khớp")
    func manualAddress() throws {
        var harness = Self.manual()
        var typed = H.endpoint
        typed.host = "10.8.0.1"
        typed.source = .manual
        let prove = try #require(harness.send(.masterFound(typed)).requests.first)
        let done = harness.send(
            .response(prove.id, status: 200, headers: [:], body: harness.proveBody(prove, addr: "192.168.1.20")))
        #expect(done.streams.first?.endpoint == typed)
    }

    @Test("Không có yêu cầu nào mang mã tới địa chỉ chưa chứng minh, kể cả yêu cầu dựng sẵn cho ứng dụng")
    func builtRequestsNeedProof() throws {
        var harness = Self.manual()
        harness.send(.masterFound(H.endpoint))
        #expect(harness.client.leaveRequest() == nil)
        #expect(harness.client.programAudioRequest() == nil)
        #expect(harness.client.standbyRequest(path: "/node/standby/library") == nil)
        #expect(harness.client.uplinkRequestHead(InputSourceID("node-camera:x")) == nil)
    }
}
