import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.2: bảng đường /node/ của máy chủ")
struct NodeRouterTests {
    private typealias F = NodeFixtures

    let clock = FakeNodeClock()
    let random = FakeNodeRandom()
    let uuids = FakeUUIDs()
    let peer = NodePeer(address: "192.168.1.50", isLocal: true)

    func makeRouter(manifest: @escaping NodeRouter.ManifestProvider = { _ in nil }) -> NodeRouter {
        let clock = clock
        let random = random
        let uuids = uuids
        let registry = NodeRegistry(
            masterID: F.masterID, masterName: "Máy chủ", randomBytes: { random.bytes($0) }, makeUUID: { uuids.next() })
        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
        return NodeRouter(registry: registry, hub: hub, clock: { clock.now + 0.002 }, manifest: manifest)
    }

    func request(
        _ method: String, _ path: String, body: String = "", token: String? = nil, headers: [String: String] = [:]
    ) -> HTTPRequest {
        var all = headers
        if let token {
            all["authorization"] = "Bearer " + token
        }
        return HTTPRequest(method: method, path: path, headers: all, body: Array(body.utf8))
    }

    func json(_ response: NodeResponse) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any] ?? [:]
    }

    func text(_ response: NodeResponse) -> String {
        String(decoding: response.body, as: UTF8.self)
    }

    func pairBody(_ nodeID: NodeID = F.nodeA, code: String = "123456") -> String {
        NodeCoding.encodeLine(NodePairBody(nodeID: nodeID, name: "Máy sảnh", code: code, app: F.app)) ?? ""
    }

    /// Ghép trọn qua bảng đường, trả mã thiết bị.
    func pair(_ router: NodeRouter, _ nodeID: NodeID = F.nodeA, from address: String = "192.168.1.50") async
        -> String
    {
        let peer = NodePeer(address: address, isLocal: true)
        let sent = await router.respond(
            to: request("POST", "/node/pair", body: pairBody(nodeID)), from: peer, now: F.t0)
        let requestID = json(sent)["requestID"] as? String ?? ""
        let pending = await router.registry.pendingRequests(now: F.t0)
        if let id = pending.first(where: { $0.nodeID == nodeID })?.requestID {
            _ = await router.registry.approve(requestID: id, typedCode: "123456", now: F.t0)
        }
        let poll = await router.respond(to: request("GET", "/node/pair/" + requestID), from: peer, now: F.t0)
        return json(poll)["token"] as? String ?? ""
    }

    @Test("Ghép qua bảng đường: 202, 202 còn chờ, 200 mã thiết bị, rồi 410")
    func pairFlow() async throws {
        let router = makeRouter()
        let sent = await router.respond(to: request("POST", "/node/pair", body: pairBody()), from: peer, now: F.t0)
        #expect(sent.status == 202)
        print("TM2-JSON pair-202 " + text(sent))
        let requestID = try #require(json(sent)["requestID"] as? String)
        let waiting = await router.respond(to: request("GET", "/node/pair/" + requestID), from: peer, now: F.t0)
        #expect(waiting.status == 202)
        let id = try #require(UUID(uuidString: requestID))
        _ = await router.registry.approve(requestID: id, typedCode: "123456", now: F.t0 + 1)
        let done = await router.respond(to: request("GET", "/node/pair/" + requestID), from: peer, now: F.t0 + 2)
        #expect(done.status == 200)
        print(
            "TM2-JSON pair-200 "
                + text(done).replacingOccurrences(of: json(done)["token"] as? String ?? "", with: "<mã>"))
        #expect((json(done)["token"] as? String)?.count == NodeRegistry.tokenLength)
        #expect(json(done)["masterID"] as? String == F.masterID.uuidString)
        let again = await router.respond(to: request("GET", "/node/pair/" + requestID), from: peer, now: F.t0 + 3)
        #expect(again.status == 410)
        let bad = await router.respond(to: request("GET", "/node/pair/khong-phai-uuid"), from: peer, now: F.t0)
        #expect(bad.status == 400)
    }

    @Test("POST /node/pair: thân hỏng 400, mã sai dạng 400, khác phiên bản 409, quá trần 413")
    func pairErrors() async {
        let router = makeRouter()
        let garbage = await router.respond(to: request("POST", "/node/pair", body: "{rác"), from: peer, now: F.t0)
        #expect(garbage.status == 400)
        let code = await router.respond(
            to: request("POST", "/node/pair", body: pairBody(code: "12ab56")), from: peer, now: F.t0)
        #expect(code.status == 400)
        #expect(json(code)["error"] as? String == "code")
        let other = NodePairBody(
            nodeID: F.nodeA, name: nil, code: "123456", app: NodeAppInfo(version: "9", build: "9", proto: 99))
        let version = await router.respond(
            to: request("POST", "/node/pair", body: NodeCoding.encodeLine(other) ?? ""), from: peer, now: F.t0)
        #expect(version.status == 409)
        print("TM2-JSON pair-409 " + text(version))
        let huge = String(repeating: " ", count: NodeRouter.pairBodyLimit + 1)
        let tooLarge = await router.respond(to: request("POST", "/node/pair", body: huge), from: peer, now: F.t0)
        #expect(tooLarge.status == 413)
    }

    @Test("Giới hạn tốc độ ghép: tối đa 6 lần mỗi phút mỗi địa chỉ")
    func pairRateLimit() async {
        let router = makeRouter()
        for index in 0..<6 {
            let response = await router.respond(
                to: request("POST", "/node/pair", body: "{}"), from: peer, now: F.t0 + Double(index))
            #expect(response.status == 400)
        }
        let limited = await router.respond(to: request("POST", "/node/pair", body: "{}"), from: peer, now: F.t0 + 10)
        #expect(limited.status == 429)
        #expect(limited.headers["Retry-After"] == "60")
        let other = NodePeer(address: "192.168.1.51", isLocal: true)
        #expect(
            await router.respond(to: request("POST", "/node/pair", body: "{}"), from: other, now: F.t0 + 10).status
                == 400)
        let later = await router.respond(to: request("POST", "/node/pair", body: "{}"), from: peer, now: F.t0 + 61)
        #expect(later.status == 400)
    }

    @Test("Máy gọi ngoài mạng nội bộ 403; đường lạ 404; sai phương thức 405")
    func gate() async {
        let router = makeRouter()
        let outside = NodePeer(address: "8.8.8.8", isLocal: false)
        #expect(
            await router.respond(to: request("POST", "/node/pair", body: pairBody()), from: outside, now: F.t0).status
                == 403)
        #expect(await router.respond(to: request("GET", "/node/khac"), from: peer, now: F.t0).status == 404)
        #expect(await router.respond(to: request("GET", "/node/media/a/b"), from: peer, now: F.t0).status == 404)
        #expect(await router.respond(to: request("GET", "/node/pair"), from: peer, now: F.t0).status == 405)
        #expect(await router.respond(to: request("POST", "/node/events"), from: peer, now: F.t0).status == 405)
        #expect(await router.respond(to: request("DELETE", "/node/report"), from: peer, now: F.t0).status == 405)
        #expect(NodeRouter.handles("/node/events"))
        #expect(!NodeRouter.handles("/remote/"))
    }

    @Test("Thiếu hoặc sai mã thiết bị: 401 ở mọi đường cần mã")
    func unauthorized() async throws {
        let router = makeRouter()
        let token = await pair(router)
        #expect(token.count == NodeRegistry.tokenLength)
        let routes: [(String, String)] = [
            ("GET", "/node/events"), ("GET", "/node/scene"), ("POST", "/node/clock"), ("POST", "/node/report"),
            ("GET", "/node/manifest"), ("GET", "/node/media/a.mp4"),
        ]
        for (method, path) in routes {
            #expect(await router.respond(to: request(method, path), from: peer, now: F.t0).status == 401, "\(path)")
            let wrong = await router.respond(
                to: request(method, path, token: String(repeating: "A", count: 43)), from: peer, now: F.t0)
            #expect(wrong.status == 401, "\(path)")
            let notBearer = await router.respond(
                to: request(method, path, headers: ["authorization": token]), from: peer, now: F.t0)
            #expect(notBearer.status == 401, "\(path)")
        }
        await router.revoke(F.nodeA)
        #expect(
            await router.respond(to: request("GET", "/node/scene", token: token), from: peer, now: F.t0).status == 401)
    }

    @Test("Danh sách đã ghép chưa nạp được: mã lạ nhận 503 chờ, không 401 (C4)")
    func credentialsPending() async throws {
        let router = makeRouter()
        await router.setCredentialsPending(true)
        let unknown = String(repeating: "A", count: 43)
        let pending = await router.respond(to: request("GET", "/node/events", token: unknown), from: peer, now: F.t0)
        #expect(pending.status == 503)
        #expect(pending.headers["Retry-After"] == "5")
        // Không gửi mã thì vẫn 401 (không phải máy đã ghép).
        #expect(await router.respond(to: request("GET", "/node/scene"), from: peer, now: F.t0).status == 401)
        // Ghép mới vẫn chạy, mã mới dùng được ngay.
        let token = await pair(router)
        #expect(
            await router.respond(to: request("GET", "/node/scene", token: token), from: peer, now: F.t0).status != 401)
        await router.setCredentialsPending(false)
        let after = await router.respond(to: request("GET", "/node/events", token: unknown), from: peer, now: F.t0)
        #expect(after.status == 401)
    }

    @Test("GET /node/events mở luồng; GET /node/scene trả cảnh của đích được gán")
    func eventsAndScene() async throws {
        let router = makeRouter()
        let token = await pair(router)
        #expect(await router.setAssignment(nodeID: F.nodeA, displayID: "D1", target: .program, now: F.t0))
        await router.hub.publish(F.publication(5, stage: 2), now: F.t0)

        let events = await router.respond(to: request("GET", "/node/events", token: token), from: peer, now: F.t0)
        guard case .eventStream(let headers, let subscription) = events else {
            Issue.record("Phải mở luồng: \(events)")
            return
        }
        #expect(headers["Content-Type"] == "text/event-stream; charset=utf-8")
        #expect(subscription.nodeID == F.nodeA)
        let messages = await router.hub.takePending(subscription)
        #expect(messages.map(\.event) == [NodeEventName.hello, NodeEventName.assign, NodeEventName.scene])
        for message in messages {
            print("TM2-JSON event-\(message.event) " + message.data)
        }

        let scene = await router.respond(to: request("GET", "/node/scene", token: token), from: peer, now: F.t0)
        #expect(scene.status == 200)
        let snapshot = try #require(NodeCoding.decode(NodeSceneSnapshot.self, from: text(scene)))
        #expect(snapshot.epoch == F.epochA)
        #expect(snapshot.scenes.map(\.target) == [.program])
        #expect(snapshot.scenes.map(\.scene.revision) == [5])
        let status = await router.hub.status(of: F.nodeA, now: F.t0)
        #expect(status.connected)
        #expect(status.health == .online)
    }

    @Test("POST /node/clock trả đủ ba mốc; thân hỏng 400; quá trần 413")
    func clockSample() async throws {
        let router = makeRouter()
        let token = await pair(router)
        let response = await router.respond(
            to: request("POST", "/node/clock", body: "{\"t1\":1234.5678}", token: token), from: peer, now: F.t0)
        #expect(response.status == 200)
        print("TM2-JSON clock " + text(response))
        let reply = try #require(NodeCoding.decode(NodeClockReply.self, from: text(response)))
        #expect(reply.t1 == 1234.5678)
        #expect(reply.t2 == F.t0)
        #expect(abs(reply.t3.timeIntervalSince(F.t0) - 0.002) < 0.000_01)
        let sample = reply.sample(t4: 1234.5778)
        #expect(abs(sample.roundTrip - 0.008) < 0.000_01)
        for body in ["", "{}", "{\"t1\":\"x\"}", "[1]"] {
            let bad = await router.respond(
                to: request("POST", "/node/clock", body: body, token: token), from: peer, now: F.t0)
            #expect(bad.status == 400, "\(body)")
        }
        let huge = "{\"t1\":1" + String(repeating: "0", count: NodeRouter.clockBodyLimit) + "}"
        #expect(
            await router.respond(to: request("POST", "/node/clock", body: huge, token: token), from: peer, now: F.t0)
                .status == 413)
    }

    @Test("POST /node/report: đúng 200 và vào bảng tình trạng; sai nodeID 403; hỏng 400; quá trần 413")
    func report() async throws {
        let router = makeRouter()
        let token = await pair(router)
        let report = NodeReport(
            nodeID: F.nodeA, app: F.app, epoch: F.epochA, applied: [.program: 5], missingMedia: ["nen.mp4"],
            displays: [F.display("D1")],
            clock: NodeClockReport(offset: 0.25, roundTrip: 0.002, uncertainty: 0.001, samples: 8)
        )
        let body = NodeCoding.encodeLine(report) ?? ""
        print("TM2-JSON report " + body)
        let ok = await router.respond(
            to: request("POST", "/node/report", body: body, token: token), from: peer, now: F.t0 + 1)
        #expect(ok.status == 200)
        #expect(await router.hub.status(of: F.nodeA, now: F.t0 + 1).missingMediaCount == 1)
        #expect(await router.registry.node(F.nodeA)?.displays == [F.display("D1")])

        var other = report
        other.nodeID = F.nodeB
        let forged = await router.respond(
            to: request("POST", "/node/report", body: NodeCoding.encodeLine(other) ?? "", token: token), from: peer,
            now: F.t0)
        #expect(forged.status == 403)
        let broken = await router.respond(
            to: request("POST", "/node/report", body: String(body.prefix(40)), token: token), from: peer, now: F.t0)
        #expect(broken.status == 400)
        let huge = String(repeating: " ", count: NodeRouter.reportBodyLimit + 1)
        let tooLarge = await router.respond(
            to: request("POST", "/node/report", body: huge, token: token), from: peer, now: F.t0)
        #expect(tooLarge.status == 413)
    }

    @Test("GET /node/manifest: chưa có thì 404, có thì trả JSON; GET /node/media trả mô tả kèm Range")
    func manifestAndMedia() async throws {
        let empty = makeRouter()
        let token = await pair(empty)
        let missing = await empty.respond(to: request("GET", "/node/manifest", token: token), from: peer, now: F.t0)
        #expect(missing.status == 404)

        let router = makeRouter(manifest: { _ in "{\"items\":[]}" })
        let token2 = await pair(router)
        let manifest = await router.respond(to: request("GET", "/node/manifest", token: token2), from: peer, now: F.t0)
        #expect(manifest.status == 200)
        #expect(text(manifest) == "{\"items\":[]}")

        let media = await router.respond(
            to: request("GET", "/node/media/nen%20xanh.mp4", token: token2, headers: ["range": "bytes=100-"]),
            from: peer, now: F.t0)
        let expected = NodeResponse.media(
            nodeID: F.nodeA, request: NodeMediaRequest(id: MediaID("nen xanh.mp4"), range: "bytes=100-"))
        #expect(media == expected)
        for bad in ["..", "%2E%2E", "a%2Fb", "%00x", "%ZZ"] {
            let response = await router.respond(
                to: request("GET", "/node/media/" + bad, token: token2), from: peer, now: F.t0)
            #expect(response.status == 400, "\(bad)")
        }
    }

    @Test("Gỡ máy con qua bảng đường: luồng nhận revoked")
    func revokeClosesStream() async throws {
        let router = makeRouter()
        let token = await pair(router)
        let events = await router.respond(to: request("GET", "/node/events", token: token), from: peer, now: F.t0)
        guard case .eventStream(_, let subscription) = events else {
            Issue.record("Phải mở luồng")
            return
        }
        _ = await router.hub.takePending(subscription)
        let stream = await router.hub.messages(subscription)
        await router.revoke(F.nodeA)
        var names: [String] = []
        for await message in stream {
            names.append(message.event)
            print("TM2-JSON event-\(message.event) " + message.data)
        }
        #expect(names == [NodeEventName.revoked])
    }
}
