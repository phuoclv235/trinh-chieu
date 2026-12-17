import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.2: ghép máy con và mã thiết bị")
struct NodeRegistryTests {
    private typealias F = NodeFixtures

    let random = FakeNodeRandom()
    let uuids = FakeUUIDs()

    func makeRegistry(_ limits: NodeRegistry.Limits = .init()) -> NodeRegistry {
        let random = random
        let uuids = uuids
        return NodeRegistry(
            masterID: F.masterID, masterName: "Máy chủ hội trường", limits: limits,
            randomBytes: { random.bytes($0) }, makeUUID: { uuids.next() }
        )
    }

    func requestID(_ result: NodePairingRequestResult) -> UUID? {
        if case .accepted(let id) = result {
            return id
        }
        return nil
    }

    /// Ghép trọn một máy con, trả mã thiết bị.
    func pair(_ registry: NodeRegistry, _ nodeID: NodeID, code: String = "123456", at now: Date = F.t0) async
        -> String?
    {
        let result = await registry.requestPairing(nodeID: nodeID, name: "Máy", code: code, app: F.app, now: now)
        guard let id = requestID(result) else {
            return nil
        }
        _ = await registry.approve(requestID: id, typedCode: code, now: now)
        if case .approved(let token, _, _) = await registry.pollPairing(requestID: id, now: now) {
            return token
        }
        return nil
    }

    @Test("Ghép đúng: yêu cầu chờ, duyệt, lấy mã thiết bị đúng một lần")
    func pairHappyPath() async throws {
        let registry = makeRegistry()
        let result = await registry.requestPairing(
            nodeID: F.nodeA, name: "  MacBook\u{0007} phòng trẻ\n", code: "048213", app: F.app, now: F.t0)
        let id = try #require(requestID(result))
        let pending = await registry.pendingRequests(now: F.t0 + 10)
        #expect(pending.count == 1)
        #expect(pending.first?.name == "MacBook phòng trẻ")
        #expect(pending.first?.secondsLeft == 290)
        #expect(await registry.pollPairing(requestID: id, now: F.t0 + 11) == .pending)

        let approval = await registry.approve(requestID: id, typedCode: "048 213", now: F.t0 + 12)
        guard case .approved(let node) = approval else {
            Issue.record("Phải duyệt được: \(approval)")
            return
        }
        #expect(node.id == F.nodeA)
        #expect(await registry.pendingRequests(now: F.t0 + 12).isEmpty)

        let poll = await registry.pollPairing(requestID: id, now: F.t0 + 13)
        guard case .approved(let token, let masterID, let masterName) = poll else {
            Issue.record("Phải trả mã thiết bị: \(poll)")
            return
        }
        #expect(token.count == NodeRegistry.tokenLength)
        #expect(NodeRegistry.isWellFormedToken(token))
        #expect(masterID == F.masterID)
        #expect(masterName == "Máy chủ hội trường")
        #expect(await registry.pollPairing(requestID: id, now: F.t0 + 14) == .gone)
        #expect(await registry.authenticate(token: token) == F.nodeA)
    }

    @Test("Sai mã 3 lần thì huỷ yêu cầu")
    func wrongCodeThreeTimes() async throws {
        let registry = makeRegistry()
        let id = try #require(
            requestID(await registry.requestPairing(nodeID: F.nodeA, name: nil, code: "111111", app: F.app, now: F.t0)))
        #expect(await registry.approve(requestID: id, typedCode: "111112", now: F.t0) == .wrongCode(attemptsLeft: 2))
        #expect(await registry.approve(requestID: id, typedCode: "", now: F.t0) == .wrongCode(attemptsLeft: 1))
        #expect(await registry.approve(requestID: id, typedCode: "999999", now: F.t0) == .cancelled)
        #expect(await registry.approve(requestID: id, typedCode: "111111", now: F.t0) == .notFound)
        #expect(await registry.pollPairing(requestID: id, now: F.t0) == .gone)
        #expect(await registry.nodes.isEmpty)
    }

    @Test("Quá 5 phút thì hết hạn")
    func expiry() async throws {
        let registry = makeRegistry()
        let id = try #require(
            requestID(await registry.requestPairing(nodeID: F.nodeA, name: nil, code: "111111", app: F.app, now: F.t0)))
        #expect(await registry.approve(requestID: id, typedCode: "111111", now: F.t0 + 300) == .expired)
        #expect(await registry.pollPairing(requestID: id, now: F.t0 + 301) == .gone)

        // Duyệt rồi mà máy con không lấy mã trong 5 phút: yêu cầu mất, máy con vẫn đã ghép.
        let second = try #require(
            requestID(await registry.requestPairing(nodeID: F.nodeB, name: nil, code: "222222", app: F.app, now: F.t0)))
        _ = await registry.approve(requestID: second, typedCode: "222222", now: F.t0 + 10)
        #expect(await registry.pollPairing(requestID: second, now: F.t0 + 310) == .gone)
        #expect(await registry.nodes.map(\.id) == [F.nodeB])
    }

    @Test("Mã không phải 6 chữ số thì từ chối")
    func invalidCodes() async {
        let registry = makeRegistry()
        for code in ["12345", "1234567", "12a456", "１２３４５６", "", " 123456", "12345\u{0}"] {
            let result = await registry.requestPairing(nodeID: F.nodeA, name: nil, code: code, app: F.app, now: F.t0)
            #expect(result == .invalidCode, "\(code)")
        }
    }

    @Test("Khác phiên bản giao thức thì từ chối kèm phiên bản của máy chủ")
    func versionMismatch() async {
        let registry = makeRegistry()
        let other = NodeAppInfo(version: "2.0", build: "200", proto: NodeProtocolVersion.current + 1)
        let result = await registry.requestPairing(nodeID: F.nodeA, name: nil, code: "123456", app: other, now: F.t0)
        #expect(result == .versionMismatch(expected: NodeProtocolVersion.current))
    }

    @Test("Đủ 8 yêu cầu: bỏ yêu cầu cũ nhất đã quá 30 giây, không thì từ chối")
    func pendingFull() async {
        let registry = makeRegistry()
        for index in 1...8 {
            let result = await registry.requestPairing(
                nodeID: F.node(index), name: nil, code: "123456", app: F.app, now: F.t0 + Double(index))
            #expect(requestID(result) != nil)
        }
        let busy = await registry.requestPairing(
            nodeID: F.node(9), name: nil, code: "123456", app: F.app, now: F.t0 + 20)
        #expect(busy == .busy)
        let accepted = await registry.requestPairing(
            nodeID: F.node(9), name: nil, code: "123456", app: F.app, now: F.t0 + 32)
        #expect(requestID(accepted) != nil)
        let pending = await registry.pendingRequests(now: F.t0 + 32)
        #expect(pending.count == 8)
        #expect(!pending.contains { $0.nodeID == F.node(1) })
    }

    @Test("Đủ 8 máy con thì từ chối máy mới; máy đã ghép xin lại vẫn được")
    func nodesFull() async {
        let registry = makeRegistry()
        for index in 1...8 {
            #expect(await pair(registry, F.node(index)) != nil)
        }
        let full = await registry.requestPairing(nodeID: F.node(9), name: nil, code: "123456", app: F.app, now: F.t0)
        #expect(full == .full)
        let oldToken = await pair(registry, F.node(2))
        #expect(oldToken != nil)
        #expect(await registry.nodes.count == 8)
    }

    @Test("Cùng nodeID gửi lại thì thay yêu cầu cũ")
    func sameNodeReplaces() async throws {
        let registry = makeRegistry()
        let first = try #require(
            requestID(await registry.requestPairing(nodeID: F.nodeA, name: "A", code: "111111", app: F.app, now: F.t0)))
        let second = try #require(
            requestID(
                await registry.requestPairing(nodeID: F.nodeA, name: "A2", code: "222222", app: F.app, now: F.t0 + 1)))
        #expect(first != second)
        let pending = await registry.pendingRequests(now: F.t0 + 1)
        #expect(pending.map(\.requestID) == [second])
        #expect(await registry.pollPairing(requestID: first, now: F.t0 + 1) == .gone)
        #expect(
            await registry.approve(requestID: second, typedCode: "111111", now: F.t0 + 2) == .wrongCode(attemptsLeft: 2)
        )
    }

    @Test("authenticate: đúng, sai, sai dạng, sau khi gỡ")
    func authenticate() async throws {
        let registry = makeRegistry()
        let tokenA = try #require(await pair(registry, F.nodeA))
        let tokenB = try #require(await pair(registry, F.nodeB))
        #expect(await registry.authenticate(token: tokenA) == F.nodeA)
        #expect(await registry.authenticate(token: tokenB) == F.nodeB)
        var wrong = Array(tokenA)
        wrong[wrong.count - 1] = wrong.last == "A" ? "B" : "A"
        #expect(await registry.authenticate(token: String(wrong)) == nil)
        #expect(await registry.authenticate(token: "") == nil)
        #expect(await registry.authenticate(token: tokenA + "x") == nil)
        #expect(await registry.revoke(F.nodeA))
        #expect(await registry.authenticate(token: tokenA) == nil)
        #expect(await registry.authenticate(token: tokenB) == F.nodeB)
        #expect(!(await registry.revoke(F.nodeA)))
    }

    @Test("Gán vai và gỡ vai theo UUID màn; đổi tên; cập nhật màn")
    func assignment() async throws {
        let registry = makeRegistry()
        _ = try #require(await pair(registry, F.nodeA))
        let first = await registry.setAssignment(nodeID: F.nodeA, displayID: "D1", target: .program)
        #expect(first?.displays == ["D1": .program])
        let second = await registry.setAssignment(nodeID: F.nodeA, displayID: "D2", target: .stage)
        #expect(second?.targets == [.program, .stage])
        let removed = await registry.setAssignment(nodeID: F.nodeA, displayID: "D1", target: nil)
        #expect(removed?.displays == ["D2": .stage])
        #expect(await registry.setAssignment(nodeID: F.nodeB, displayID: "D1", target: .program) == nil)
        #expect(await registry.setAssignment(nodeID: F.nodeA, displayID: "", target: .program) == nil)
        #expect(await registry.rename(F.nodeA, to: "Sảnh\n"))
        await registry.updateDisplays(F.nodeA, displays: [F.display("D2")])
        let node = try #require(await registry.node(F.nodeA))
        #expect(node.name == "Sảnh")
        #expect(node.displays == [F.display("D2")])
        #expect(node.assignment.displays == ["D2": .stage])
    }

    @Test("Lưu rồi đọc lại bằng nhau, mã thiết bị vẫn dùng được")
    func archiveRoundTrip() async throws {
        let registry = makeRegistry()
        let token = try #require(await pair(registry, F.nodeA))
        _ = try #require(await pair(registry, F.nodeB))
        await registry.setAssignment(nodeID: F.nodeA, displayID: "D1", target: .broadcast)
        await registry.updateDisplays(F.nodeA, displays: [F.display("D1")])
        let archive = await registry.archive
        let text = archive.encoded()
        #expect(!text.contains("\n"))
        let decoded = NodeRegistryArchive.decode(text)
        #expect(decoded == archive)

        let restored = makeRegistry()
        #expect(await restored.load(decoded) == 0)
        #expect(await restored.nodes == (await registry.nodes))
        #expect(await restored.authenticate(token: token) == F.nodeA)
    }

    @Test("Dữ liệu lưu hỏng không làm sập: cụt, không phải JSON, phiên bản lạ, một mục hỏng")
    func archiveCorrupt() async throws {
        let registry = makeRegistry()
        _ = try #require(await pair(registry, F.nodeA))
        _ = try #require(await pair(registry, F.nodeB))
        let text = await registry.archive.encoded()
        #expect(NodeRegistryArchive.decode(String(text.prefix(text.count / 2))).nodes.isEmpty)
        #expect(NodeRegistryArchive.decode("không phải JSON").nodes.isEmpty)
        #expect(NodeRegistryArchive.decode("").nodes.isEmpty)
        #expect(NodeRegistryArchive.decode("{\"nodes\":[],\"version\":99}").nodes.isEmpty)
        #expect(NodeRegistryArchive.decode("{\"nodes\":7,\"version\":1}").nodes.isEmpty)

        // Hỏng mục đầu (mất trường `token`): chỉ bỏ mục đó.
        let broken = text.replacingOccurrences(of: "\"token\"", with: "\"tok\"", options: [], range: nil)
        let firstOnly = text.range(of: "\"token\"").map { range in
            text.replacingCharacters(in: range, with: "\"tok\"")
        }
        #expect(NodeRegistryArchive.decode(broken).nodes.isEmpty)
        let partial = NodeRegistryArchive.decode(try #require(firstOnly))
        #expect(partial.nodes.count == 1)

        // Mã sai dạng hay trùng: `load` bỏ mục đó.
        var archive = await registry.archive
        archive.nodes[0].token = "ngắn"
        archive.nodes.append(archive.nodes[1])
        let restored = makeRegistry()
        #expect(await restored.load(archive) == 2)
        #expect(await restored.nodes.count == 1)
    }

    @Test("Mã thiết bị không lộ trong description, debugDescription")
    func noTokenInDescription() async throws {
        let registry = makeRegistry()
        let token = try #require(await pair(registry, F.nodeA))
        let archive = await registry.archive
        let texts = [
            String(describing: archive), String(reflecting: archive), "\(archive)",
            String(describing: archive.nodes[0]), String(reflecting: archive.nodes[0]),
            String(describing: await registry.nodes),
        ]
        for text in texts {
            #expect(!text.contains(token))
        }
    }

    @Test("Mã thiết bị là base64url của 32 byte")
    func tokenEncoding() {
        #expect(NodeRegistry.base64URL([0xfb, 0xff, 0xfe]) == "-__-")
        #expect(NodeRegistry.base64URL([UInt8](repeating: 0, count: 32)).count == 43)
        #expect(NodeRegistry.cleanName(nil) == NodeRegistry.defaultName)
        #expect(NodeRegistry.cleanName(String(repeating: "á", count: 100)).count == 64)
    }
}
