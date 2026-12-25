import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.19: máy chủ chứng minh mình (POST /node/prove)")
struct NodeProofTests {
    private typealias F = NodeFixtures

    /// Vectơ cố định, cũng ghi ở `docs/giao-thuc-may-con.md` để hai bản cài đặt so được với nhau.
    static let vectorToken = String(repeating: "A", count: 43)
    static let vectorNonce = String(repeating: "B", count: 43)

    @Test("Chuỗi được ký: tám dòng, UUID chữ thường, không có \\n cuối")
    func messageShape() {
        let text = NodeProof.message(
            status: .paired, nodeID: F.nodeA, nonce: Self.vectorNonce, masterID: F.masterID, term: 3,
            epoch: F.epochA, addr: "192.168.1.10")
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == 8)
        #expect(lines[0] == "trinhchieu-node-prove-v1")
        #expect(lines[1] == "paired")
        #expect(lines[2] == "0000000a-0000-0000-0000-00000000000a")
        #expect(lines[4] == "dddddddd-0000-0000-0000-000000000004")
        #expect(lines[5] == "3")
        #expect(lines[6] == "aaaaaaaa-0000-0000-0000-000000000001")
        #expect(lines[7] == "192.168.1.10")
        #expect(!text.hasSuffix("\n"))
    }

    @Test("Vectơ cố định: proof đúng 43 ký tự base64url, kiểm lại được, đổi một trường là hỏng")
    func fixedVector() {
        let message = NodeProof.message(
            status: .paired, nodeID: F.nodeA, nonce: Self.vectorNonce, masterID: F.masterID, term: 3,
            epoch: F.epochA, addr: "192.168.1.10")
        let proof = NodeProof.sign(token: Self.vectorToken, message: message)
        #expect(proof == "g79XH_GO2vJ4Z9nYyeHuTlyYDwbjBqdYC8X3r8r50u8")
        #expect(proof.count == NodeRegistry.tokenLength)
        let reply = NodeProveReply(
            addr: "192.168.1.10", epoch: F.epochA, masterID: F.masterID, proof: proof, status: .paired, term: 3)
        #expect(NodeProof.verify(reply, nodeID: F.nodeA, nonce: Self.vectorNonce, token: Self.vectorToken))
        var other = reply
        other.term = 4
        #expect(!NodeProof.verify(other, nodeID: F.nodeA, nonce: Self.vectorNonce, token: Self.vectorToken))
        other = reply
        other.addr = "192.168.1.11"
        #expect(!NodeProof.verify(other, nodeID: F.nodeA, nonce: Self.vectorNonce, token: Self.vectorToken))
        other = reply
        other.status = .revoked
        #expect(!NodeProof.verify(other, nodeID: F.nodeA, nonce: Self.vectorNonce, token: Self.vectorToken))
        #expect(!NodeProof.verify(reply, nodeID: F.nodeB, nonce: Self.vectorNonce, token: Self.vectorToken))
        #expect(
            !NodeProof.verify(
                reply, nodeID: F.nodeA, nonce: Self.vectorNonce, token: String(repeating: "C", count: 43)))
    }

    @Test(
        "Chuẩn hoá địa chỉ",
        arguments: [
            ("192.168.1.10", "192.168.1.10"),
            (" 10.0.0.1 ", "10.0.0.1"),
            ("::ffff:192.168.1.10", "192.168.1.10"),
            ("::FFFF:C0A8:010A", "192.168.1.10"),
            ("fe80::1%en0", "fe80:0000:0000:0000:0000:0000:0000:0001"),
            ("[2001:DB8::8:800:200C:417A]", "2001:0db8:0000:0000:0008:0800:200c:417a"),
            ("::1", "0000:0000:0000:0000:0000:0000:0000:0001"),
            ("1:2:3:4:5:6:7:8", "0001:0002:0003:0004:0005:0006:0007:0008"),
        ])
    func normalize(raw: String, expected: String) {
        #expect(NodeProof.normalizedAddress(raw) == expected)
    }

    @Test(
        "Địa chỉ không phải số thì nil",
        arguments: [
            "", "may-chu.local", "256.1.1.1", "1.2.3", "1.2.3.4.5", "1::2::3", "1:2:3:4:5:6:7:8:9", "12345::1",
            "01.2.3.4.5", ":::",
        ])
    func normalizeRejects(raw: String) {
        #expect(NodeProof.normalizedAddress(raw) == nil)
    }

    @Test("Thân trả lời: thiếu khoá, term ngoài dải, proof dài lạ thì nil")
    func replyDecode() {
        let good =
            #"{"addr":"","epoch":"AAAAAAAA-0000-0000-0000-000000000001","masterID":"DDDDDDDD-0000-0000-0000-000000000004","proof":"\#(Self.vectorToken)","status":"paired","term":0}"#
        #expect(NodeProveReply.decode(good) != nil)
        #expect(NodeProveReply.decode(good.replacingOccurrences(of: #""term":0"#, with: #""term":-1"#)) == nil)
        #expect(NodeProveReply.decode(good.replacingOccurrences(of: #","term":0"#, with: "")) == nil)
        #expect(NodeProveReply.decode(good.replacingOccurrences(of: Self.vectorToken, with: "ngan")) == nil)
        #expect(NodeProveReply.decode(good.replacingOccurrences(of: "paired", with: "la")) == nil)
        #expect(NodeProveReply.decode("rác") == nil)
    }

    // MARK: - Máy chủ

    let clock = FakeNodeClock()
    let random = FakeNodeRandom()
    let uuids = FakeUUIDs()

    func makeRouter() -> NodeRouter {
        let clock = clock
        let random = random
        let uuids = uuids
        let registry = NodeRegistry(
            masterID: F.masterID, masterName: "Máy chủ", randomBytes: { random.bytes($0) }, makeUUID: { uuids.next() })
        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
        return NodeRouter(registry: registry, hub: hub, clock: { clock.now }, manifest: nil)
    }

    func peer(_ address: String = "192.168.1.50", local: String? = "192.168.1.10") -> NodePeer {
        NodePeer(address: address, isLocal: true, localAddress: local)
    }

    func proveRequest(_ nodeID: NodeID = F.nodeA, nonce: String = vectorNonce, token: String? = nil) -> HTTPRequest {
        var headers: [String: String] = [:]
        if let token {
            headers["authorization"] = "Bearer " + token
        }
        let body = NodeCoding.encodeLine(NodeProveRequest(nodeID: nodeID, nonce: nonce)) ?? ""
        return HTTPRequest(method: "POST", path: NodeProof.path, headers: headers, body: Array(body.utf8))
    }

    func pair(_ router: NodeRouter, _ nodeID: NodeID = F.nodeA) async -> String {
        _ = await router.registry.requestPairing(
            nodeID: nodeID, name: "Máy sảnh", code: "123456", app: F.app, now: F.t0)
        let pending = await router.registry.pendingRequests(now: F.t0)
        guard let id = pending.first(where: { $0.nodeID == nodeID })?.requestID else {
            return ""
        }
        _ = await router.registry.approve(requestID: id, typedCode: "123456", now: F.t0)
        if case .approved(let token, _, _) = await router.registry.pollPairing(requestID: id, now: F.t0) {
            return token
        }
        return ""
    }

    @Test("prove: máy đã ghép nhận câu paired ký đúng, addr là địa chỉ phía máy chủ, không cần Authorization")
    func provePaired() async throws {
        let router = makeRouter()
        let token = await pair(router)
        let response = await router.respond(to: proveRequest(), from: peer(local: "::ffff:192.168.1.10"), now: F.t0)
        #expect(response.status == 200)
        let reply = try #require(NodeProveReply.decode(String(decoding: response.body, as: UTF8.self)))
        #expect(reply.status == .paired)
        #expect(reply.addr == "192.168.1.10")
        #expect(reply.masterID == F.masterID)
        #expect(reply.epoch == F.epochA)
        #expect(reply.term == 0)
        #expect(NodeProof.verify(reply, nodeID: F.nodeA, nonce: Self.vectorNonce, token: token))
        // Mã sai trong Authorization không đổi gì: đường này không đọc tiêu đề đó.
        let withBadToken = await router.respond(
            to: proveRequest(token: "sai"), from: peer(local: "::ffff:192.168.1.10"), now: F.t0)
        #expect(withBadToken.status == 200)
        // Không có địa chỉ phía máy chủ: addr rỗng, vẫn ký.
        let noLocal = await router.respond(to: proveRequest(), from: peer(local: nil), now: F.t0)
        let empty = try #require(NodeProveReply.decode(String(decoding: noLocal.body, as: UTF8.self)))
        #expect(empty.addr == "")
        #expect(NodeProof.verify(empty, nodeID: F.nodeA, nonce: Self.vectorNonce, token: token))
    }

    @Test("prove: máy lạ 404 unknown-node, nonce hỏng 400, quá trần 413, ngoài mạng 403, sai phương thức 405")
    func proveErrors() async {
        let router = makeRouter()
        _ = await pair(router)
        let unknown = await router.respond(to: proveRequest(F.nodeB), from: peer(), now: F.t0)
        #expect(unknown.status == 404)
        #expect(String(decoding: unknown.body, as: UTF8.self).contains("unknown-node"))
        for nonce in ["", "ngan", String(repeating: "B", count: 42), String(repeating: "+", count: 43)] {
            let bad = await router.respond(to: proveRequest(nonce: nonce), from: peer(), now: F.t0)
            #expect(bad.status == 400)
        }
        let junk = HTTPRequest(method: "POST", path: NodeProof.path, headers: [:], body: Array("rác".utf8))
        #expect(await router.respond(to: junk, from: peer(), now: F.t0).status == 400)
        let huge = HTTPRequest(
            method: "POST", path: NodeProof.path, headers: [:], body: Array(repeating: 0x20, count: 1_025))
        #expect(await router.respond(to: huge, from: peer(), now: F.t0).status == 413)
        let far = NodePeer(address: "8.8.8.8", isLocal: false)
        #expect(await router.respond(to: proveRequest(), from: far, now: F.t0).status == 403)
        let get = HTTPRequest(method: "GET", path: NodeProof.path, headers: [:], body: [])
        #expect(await router.respond(to: get, from: peer(), now: F.t0).status == 405)
    }

    @Test("prove: quá 30 lần mỗi phút từ một địa chỉ thì 429, địa chỉ khác và phút sau vẫn được")
    func proveRate() async {
        let router = makeRouter()
        _ = await pair(router)
        for _ in 0..<NodeRouter.proveAttemptsPerWindow {
            #expect(await router.respond(to: proveRequest(), from: peer(), now: F.t0).status == 200)
        }
        let limited = await router.respond(to: proveRequest(), from: peer(), now: F.t0)
        #expect(limited.status == 429)
        #expect(limited.headers["Retry-After"] == "60")
        #expect(await router.respond(to: proveRequest(), from: peer("192.168.1.51"), now: F.t0).status == 200)
        #expect(await router.respond(to: proveRequest(), from: peer(), now: F.t0 + 61).status == 200)
        // Bộ đếm ghép riêng: prove không làm hết lượt ghép.
        let pairBody =
            NodeCoding.encodeLine(NodePairBody(nodeID: F.nodeB, name: "B", code: "123456", app: F.app)) ?? ""
        let pairing = HTTPRequest(method: "POST", path: "/node/pair", headers: [:], body: Array(pairBody.utf8))
        #expect(await router.respond(to: pairing, from: peer(), now: F.t0).status == 202)
    }

    @Test("prove: máy đã gỡ nhận câu revoked ký bằng mã đã chết; mã đó không còn qua được xác thực")
    func proveRevoked() async throws {
        let router = makeRouter()
        let token = await pair(router)
        await router.revoke(F.nodeA)
        #expect(await router.registry.authenticate(token: token) == nil)
        let response = await router.respond(to: proveRequest(), from: peer(), now: F.t0)
        #expect(response.status == 200)
        let reply = try #require(NodeProveReply.decode(String(decoding: response.body, as: UTF8.self)))
        #expect(reply.status == .revoked)
        #expect(NodeProof.verify(reply, nodeID: F.nodeA, nonce: Self.vectorNonce, token: token))
        let events = HTTPRequest(method: "GET", path: "/node/events", headers: ["authorization": "Bearer " + token])
        #expect(await router.respond(to: events, from: peer(), now: F.t0).status == 401)
    }

    // MARK: - Dấu đã gỡ

    func registry() -> NodeRegistry {
        let random = random
        let uuids = uuids
        return NodeRegistry(
            masterID: F.masterID, masterName: "Máy chủ", randomBytes: { random.bytes($0) }, makeUUID: { uuids.next() })
    }

    func pair(_ registry: NodeRegistry, _ nodeID: NodeID, now: Date = F.t0) async -> String {
        _ = await registry.requestPairing(nodeID: nodeID, name: "Máy", code: "123456", app: F.app, now: now)
        guard let id = await registry.pendingRequests(now: now).first(where: { $0.nodeID == nodeID })?.requestID
        else {
            return ""
        }
        _ = await registry.approve(requestID: id, typedCode: "123456", now: now)
        if case .approved(let token, _, _) = await registry.pollPairing(requestID: id, now: now) {
            return token
        }
        return ""
    }

    func status(_ registry: NodeRegistry, _ nodeID: NodeID, now: Date) async -> NodeProof.Status? {
        await registry.proveReply(
            nodeID: nodeID, nonce: Self.vectorNonce, term: 0, epoch: F.epochA, addr: "", now: now)?.status
    }

    @Test("Dấu đã gỡ: hết 30 ngày thì quên, ghép lại thì xoá dấu, giữ tối đa 16")
    func revokedMarks() async {
        let registry = registry()
        _ = await pair(registry, F.nodeA)
        await registry.revoke(F.nodeA, now: F.t0)
        #expect(await status(registry, F.nodeA, now: F.t0 + 29 * 86_400) == .revoked)
        #expect(await status(registry, F.nodeA, now: F.t0 + 30 * 86_400) == nil)

        _ = await pair(registry, F.nodeB)
        await registry.revoke(F.nodeB, now: F.t0)
        _ = await pair(registry, F.nodeB)
        #expect(await status(registry, F.nodeB, now: F.t0) == .paired)
        #expect(await registry.revokedNodeIDs.isEmpty)

        for index in 0..<20 {
            _ = await pair(registry, F.node(index))
            await registry.revoke(F.node(index), now: F.t0 + Double(index))
        }
        let kept = await registry.revokedNodeIDs
        #expect(kept.count == NodeRegistry.maxRevokedMarks)
        #expect(kept.first == F.node(4))
        #expect(await status(registry, F.node(3), now: F.t0 + 20) == nil)
        #expect(await status(registry, F.node(19), now: F.t0 + 20) == .revoked)
    }

    @Test("Dấu đã gỡ đi theo bản lưu: khoá tuỳ chọn, bản cũ không có khoá, mục hỏng bị bỏ")
    func revokedArchive() async throws {
        let registry = registry()
        let token = await pair(registry, F.nodeA)
        _ = await pair(registry, F.nodeB)
        // Danh sách chưa có dấu thì bản lưu không có khoá `revoked` (không đổi so với bản cũ).
        #expect(!(await registry.archive.encoded().contains("revoked")))
        await registry.revoke(F.nodeA, now: F.t0)
        let text = await registry.archive.encoded()
        #expect(text.contains("\"revoked\""))
        #expect(!String(describing: await registry.archive.revoked).contains(token))

        let restored = self.registry()
        await restored.load(NodeRegistryArchive.decode(text))
        #expect(await status(restored, F.nodeA, now: F.t0) == .revoked)
        #expect(await restored.authenticate(token: token) == nil)

        // Mục hỏng trong `revoked` bị bỏ, phần còn lại vẫn đọc.
        let broken = text.replacingOccurrences(of: "\"revoked\":[", with: "\"revoked\":[{\"nodeID\":1},")
        let lenient = NodeRegistryArchive.decode(broken)
        #expect(lenient.nodes.count == 1)
        #expect(lenient.revoked.count == 1)
        // Bản cũ (không có khoá) đọc như trước.
        let old = #"{"nodes":[],"version":1}"#
        #expect(NodeRegistryArchive.decode(old).revoked.isEmpty)
    }

    @Test("Thẻ máy con: đang nối mà chưa chứng minh lần nào thì dòng phiên bản nhắc cập nhật")
    func proofHint() {
        let node = PairedNode(
            id: NodeFixtures.nodeA, name: "Sảnh", pairedAt: NodeFixtures.t0, lastSeen: NodeFixtures.t0,
            assignment: NodeAssignment(displays: [:]), displays: [])
        var row = NodeRow(node: node, status: nil, manifest: nil, masterVersion: "1.0", now: NodeFixtures.t0)
        let plain = row.versionText
        row.attachProofHint(proved: true, connected: true)
        #expect(row.versionText == plain)
        row.attachProofHint(proved: false, connected: false)
        #expect(row.versionText == plain)
        row.attachProofHint(proved: false, connected: true)
        #expect(row.versionText.hasSuffix(NodeHostText.updateNodeHint))
        #expect(row.versionLate)
    }

    @Test(
        "Kiểm trọn câu trả lời (máy chính dò lúc mở): sai mã, sai masterID, sai địa chỉ Bonjour là bỏ; gõ tay không so địa chỉ"
    )
    func acceptedReply() {
        let nonce = NodeProof.randomNonce()
        #expect(NodeProof.isWellFormedNonce(nonce))
        #expect(nonce != NodeProof.randomNonce())
        let token = Self.vectorToken
        func body(addr: String, masterID: UUID = F.masterID, token: String = token) -> String {
            let proof = NodeProof.sign(
                token: token,
                message: NodeProof.message(
                    status: .paired, nodeID: F.nodeA, nonce: nonce, masterID: masterID, term: 2, epoch: F.epochA,
                    addr: addr))
            let reply = NodeProveReply(
                addr: addr, epoch: F.epochA, masterID: masterID, proof: proof, status: .paired, term: 2)
            return NodeCoding.encodeLine(reply) ?? ""
        }
        let bonjour = NodeMasterEndpoint(masterID: F.masterID, name: nil, host: "192.168.1.10", port: 8717)
        var manual = bonjour
        manual.source = .manual
        func check(_ text: String, _ endpoint: NodeMasterEndpoint) -> Bool {
            NodeProof.accepted(
                text, nodeID: F.nodeA, nonce: nonce, token: token, masterID: F.masterID, endpoint: endpoint) != nil
        }
        #expect(check(body(addr: "192.168.1.10"), bonjour))
        #expect(!check(body(addr: "10.0.0.5"), bonjour))
        #expect(check(body(addr: "10.0.0.5"), manual))
        #expect(!check(body(addr: "192.168.1.10", masterID: F.epochA), bonjour))
        #expect(!check(body(addr: "192.168.1.10", token: String(repeating: "C", count: 43)), bonjour))
        #expect(!check("{}", bonjour))
    }
}
