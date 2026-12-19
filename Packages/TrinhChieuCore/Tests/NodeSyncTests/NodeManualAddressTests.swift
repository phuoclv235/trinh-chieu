import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

/// Địa chỉ máy chủ nhập tay ở cửa sổ máy con (mẫu `node-pairing-manual`). Địa chỉ mẫu thuộc dải dành cho tài liệu.
@Suite("Máy con: nhập địa chỉ máy chủ")
struct NodeManualAddressTests {
    @Test("Kiểm dạng: trống, sai dạng, cổng ngoài khoảng, IPv6, mặc định cổng 8717")
    func check() {
        #expect(NodeManualAddress.check("  ") == .empty)
        #expect(NodeManualAddress.check("192.0.2.10:99999") == .invalid)
        #expect(NodeManualAddress.check("192.0.2.10:abc") == .invalid)
        #expect(NodeManualAddress.check("192.0.2.10:0") == .invalid)
        #expect(NodeManualAddress.check("máy chủ/a") == .invalid)
        #expect(NodeManualAddress.check(String(repeating: "a", count: 300)) == .invalid)
        #expect(
            NodeManualAddress.check(" 192.0.2.10:8800 \n")
                == .valid(NodeMasterEndpoint(masterID: nil, host: "192.0.2.10", port: 8800)))
        #expect(
            NodeManualAddress.check("192.0.2.10")
                == .valid(NodeMasterEndpoint(masterID: nil, host: "192.0.2.10", port: 8717)))
        #expect(
            NodeManualAddress.check("[2001:db8::1]:8717")
                == .valid(NodeMasterEndpoint(masterID: nil, host: "2001:db8::1", port: 8717)))
    }

    @Test("Yêu cầu thử: GET một yêu cầu ghép không có; chỉ 410 là máy chủ")
    func probe() {
        let endpoint = NodeMasterEndpoint(masterID: nil, host: "192.0.2.10", port: 8717)
        let nonce = UUID(uuidString: "00000000-0000-0000-0000-0000000000AB")!
        let request = NodeManualAddress.probe(endpoint, id: NodeRequestID(7), nonce: nonce)
        #expect(request.method == "GET")
        #expect(request.path == "/node/pair/00000000-0000-0000-0000-0000000000AB")
        #expect(request.body.isEmpty)
        #expect(request.headers.isEmpty)
        #expect(NodeManualAddress.isMaster(status: 410))
        for status in [nil, 200, 202, 400, 403, 404, 500] {
            #expect(!NodeManualAddress.isMaster(status: status))
        }
        #expect(NodeManualAddress.message(.unreachable).lead == "Không nối được máy chủ ở địa chỉ này.")
        #expect(NodeManualAddress.message(.invalid).help.contains("65535"))
    }

    @Test("Máy chủ thật trả 410 cho yêu cầu thử, không tạo yêu cầu ghép")
    func routerAnswers410() async throws {
        let clock = FakeNodeClock()
        let random = FakeNodeRandom()
        let uuids = FakeUUIDs()
        let registry = NodeRegistry(
            masterID: NodeFixtures.masterID, masterName: "Máy chủ", randomBytes: { random.bytes($0) },
            makeUUID: { uuids.next() })
        let hub = NodeHub(
            masterID: NodeFixtures.masterID, masterName: "Máy chủ", epoch: NodeFixtures.epochA,
            clock: { clock.now })
        let router = NodeRouter(registry: registry, hub: hub, clock: { clock.now })
        let request = NodeManualAddress.probe(
            NodeMasterEndpoint(masterID: nil, host: "192.0.2.10", port: 8717), id: NodeRequestID(1), nonce: UUID())
        let response = await router.respond(
            to: HTTPRequest(method: request.method, path: request.path, headers: [:], body: []),
            from: NodePeer(address: "192.0.2.20", isLocal: true), now: NodeFixtures.t0)
        #expect(NodeManualAddress.isMaster(status: response.status))
        #expect(await registry.pendingRequests(now: NodeFixtures.t0).isEmpty)
    }
}
