import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import ControlWeb

/// Đường truyền giả: trả lần lượt các mảnh đã nạp, ghi lại những gì máy chủ gửi.
actor FakeTransport: WebTransport {
    private var chunks: [[UInt8]]
    private(set) var sent = Data()
    private(set) var closed = false
    private var waiter: CheckedContinuation<[UInt8]?, Never>?
    /// Ghi thất bại sau chừng này lần (máy kia đi giữa chừng); `nil` là không bao giờ.
    var failAfterSends: Int?
    private var sends = 0

    init(_ text: String, chunkSize: Int = 7, holdOpen: Bool = false) {
        let bytes = Array(text.utf8)
        chunks = stride(from: 0, to: bytes.count, by: max(chunkSize, 1)).map {
            Array(bytes[$0..<min($0 + chunkSize, bytes.count)])
        }
        self.holdOpen = holdOpen
    }

    /// Hết mảnh thì chờ (như máy gọi chậm) thay vì báo đóng.
    let holdOpen: Bool

    func setFailAfterSends(_ count: Int) {
        failAfterSends = count
    }

    func receive(maximum: Int) async -> [UInt8]? {
        if closed {
            return nil
        }
        if !chunks.isEmpty {
            return chunks.removeFirst()
        }
        guard holdOpen else {
            return nil
        }
        return await withCheckedContinuation { waiter = $0 }
    }

    func send(_ data: Data) async -> Bool {
        guard !closed else {
            return false
        }
        sends += 1
        if let failAfterSends, sends > failAfterSends {
            return false
        }
        sent.append(data)
        return true
    }

    func close() async {
        closed = true
        waiter?.resume(returning: nil)
        waiter = nil
    }

    var text: String { String(decoding: sent, as: UTF8.self) }
}

@Suite("Giai đoạn 5 X3: phục vụ một kết nối")
struct RemoteConnectionTests {
    let clock = FakeClock()
    let random = FakeRandom()
    let peer = RemotePeer(address: "192.168.1.50", localAddresses: ["192.168.1.20"], hostName: "may-chieu")

    func makeRouter() -> ControlWebRouter {
        let clock = clock
        let random = random
        let registry = PairingRegistry(now: { clock.now }, randomBytes: { random.bytes($0) })
        return ControlWebRouter(
            registry: registry, hub: RemoteHub(now: { clock.now }), assets: .missing, now: { clock.now },
            perform: { _, _ in .applied })
    }

    func pairRequest(_ code: String) -> String {
        let body = "{\"code\":\"\(code)\",\"name\":\"iPhone GIA\"}"
        return "POST /remote/pair HTTP/1.1\r\nHost: 192.168.1.20:8717\r\nOrigin: http://192.168.1.20:8717\r\n"
            + "Content-Length: \(body.utf8.count)\r\n\r\n" + body
    }

    @Test("Ghép qua kết nối nạp từng mảnh nhỏ: trả 200 kèm mã thiết bị rồi đóng")
    func pairOverTransport() async {
        let router = makeRouter()
        let code = await router.registry.openCode()
        let transport = FakeTransport(pairRequest(code.code))
        let outcome = await RemoteConnection.serve(transport, peer: peer, router: router)
        #expect(outcome == .answered(200))
        let text = await transport.text
        #expect(text.hasPrefix("HTTP/1.1 200 OK\r\n"))
        #expect(text.contains("Connection: close\r\n"))
        #expect(text.contains("\"token\""))
        #expect(await transport.closed)
    }

    @Test("Máy ngoài mạng nội bộ: đóng ngay, không trả gì")
    func outsidePeer() async {
        let router = makeRouter()
        let transport = FakeTransport("GET /remote/ HTTP/1.1\r\nHost: 1.2.3.4\r\n\r\n")
        let outside = RemotePeer(address: "8.8.8.8", localAddresses: ["192.168.1.20"])
        #expect(await RemoteConnection.serve(transport, peer: outside, router: router) == .abandoned)
        #expect(await transport.sent.isEmpty)
    }

    @Test("Yêu cầu hỏng trả mã HTTP; đường lạ 404; máy gọi bỏ đi giữa chừng không treo")
    func badRequests() async {
        let router = makeRouter()
        let garbage = FakeTransport("\u{0}\u{1}rác không phải HTTP\r\n\r\n")
        #expect(await RemoteConnection.serve(garbage, peer: peer, router: router) == .answered(400))
        let other = FakeTransport("GET /khac HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n")
        #expect(await RemoteConnection.serve(other, peer: peer, router: router) == .answered(404))
        let half = FakeTransport("GET /remote/ HTTP/1.1\r\nHo")
        #expect(await RemoteConnection.serve(half, peer: peer, router: router) == .abandoned)
        let big = "x".repeated(5_000)
        let tooLarge = FakeTransport(
            "POST /remote/do HTTP/1.1\r\nHost: 192.168.1.20:8717\r\nContent-Length: 5000\r\n\r\n" + big)
        #expect(await RemoteConnection.serve(tooLarge, peer: peer, router: router) == .answered(413))
    }

    /// Đường `/node/…` giả: ghi lại đường, cỡ thân và trả 299.
    func nodeTakeover(maxBody: Int = 65_536) -> RemoteConnection.Takeover {
        RemoteConnection.Takeover(
            maxBody: maxBody, handles: { $0.hasPrefix("/node/") },
            serve: { request, _, transport in
                _ = await transport.send(Data("\(request.path) \(request.body.count)".utf8))
                return .answered(299)
            })
    }

    @Test("Máy con (TM.5): đường /node/ giao cho takeover, nhận thân tới trần riêng, kết nối đóng sau đó")
    func takeoverRoutes() async {
        let router = makeRouter()
        let body = "x".repeated(30_000)
        let report = FakeTransport(
            "POST /node/report HTTP/1.1\r\nHost: 192.168.1.20:8717\r\nContent-Length: 30000\r\n\r\n" + body,
            chunkSize: 4_096)
        let outcome = await RemoteConnection.serve(report, peer: peer, router: router, takeover: nodeTakeover())
        #expect(outcome == .answered(299))
        #expect(await report.text == "/node/report 30000")
        #expect(await report.closed)
        // Đường remote vẫn giữ trần 4 KB dù bộ đọc nhận được thân lớn hơn.
        let remote = FakeTransport(
            "POST /remote/do HTTP/1.1\r\nHost: 192.168.1.20:8717\r\nContent-Length: 30000\r\n\r\n" + body,
            chunkSize: 4_096)
        #expect(
            await RemoteConnection.serve(remote, peer: peer, router: router, takeover: nodeTakeover())
                == .answered(413))
        // Quá trần cứng 64 KB của bộ đọc: 413 trước khi đọc thân.
        let huge = FakeTransport("POST /node/report HTTP/1.1\r\nHost: a\r\nContent-Length: 70000\r\n\r\n")
        #expect(
            await RemoteConnection.serve(huge, peer: peer, router: router, takeover: nodeTakeover())
                == .answered(413))
    }

    @Test("Remote tắt, chỉ mở cho máy con: /remote/ trả 404, /node/ vẫn chạy")
    func remoteOff() async {
        let remote = FakeTransport("GET /remote/ HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n")
        #expect(
            await RemoteConnection.serve(remote, peer: peer, router: nil, takeover: nodeTakeover()) == .answered(404))
        let node = FakeTransport("GET /node/scene HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n")
        #expect(await RemoteConnection.serve(node, peer: peer, router: nil, takeover: nodeTakeover()) == .answered(299))
    }

    @Test("Máy gọi không gửi hết phần đầu: hết giờ thì đóng")
    func headerTimeout() async {
        let router = makeRouter()
        var policy = ConnectionPolicy()
        policy.headerTimeout = 0.1
        let slow = FakeTransport("GET /remote/ HTTP/1.1\r\n", holdOpen: true)
        let outcome = await RemoteConnection.serve(slow, peer: peer, router: router, policy: policy)
        #expect(outcome == .abandoned)
        #expect(await slow.closed)
    }

    @Test("Luồng SSE: phần đầu không có độ dài, sự kiện resync, gỡ thiết bị thì đóng")
    func eventStream() async throws {
        let router = makeRouter()
        let code = await router.registry.openCode()
        let pairing = FakeTransport(pairRequest(code.code))
        _ = await RemoteConnection.serve(pairing, peer: peer, router: router)
        let reply = await pairing.text
        let body = try #require(reply.components(separatedBy: "\r\n\r\n").last)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
        let token = try #require(object["token"] as? String)
        let deviceID = try #require(object["deviceID"] as? String)

        let stream = FakeTransport(
            "GET /remote/events?t=\(token) HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n", holdOpen: true)
        let serving = Task { await RemoteConnection.serve(stream, peer: peer, router: router) }
        for _ in 0..<200 where !(await stream.text.contains("event: resync")) {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        await router.revoke(deviceID: deviceID)
        #expect(await serving.value == .streamed)
        let text = await stream.text
        #expect(text.hasPrefix("HTTP/1.1 200 OK\r\n"))
        #expect(!text.contains("Content-Length"))
        #expect(text.contains("Content-Type: text/event-stream"))
        #expect(text.contains("event: resync"))
        #expect(text.contains("event: revoked"))
        #expect(await router.hub.connectedDevices.isEmpty)
    }

    @Test("Ghi lỗi giữa luồng (điện thoại đi): huỷ đăng ký, không giữ người nghe")
    func streamWriteFailure() async throws {
        let router = makeRouter()
        let code = await router.registry.openCode()
        let pairing = FakeTransport(pairRequest(code.code))
        _ = await RemoteConnection.serve(pairing, peer: peer, router: router)
        let body = try #require(await pairing.text.components(separatedBy: "\r\n\r\n").last)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
        let token = try #require(object["token"] as? String)
        let stream = FakeTransport(
            "GET /remote/events?t=\(token) HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n", holdOpen: true)
        await stream.setFailAfterSends(1)
        #expect(await RemoteConnection.serve(stream, peer: peer, router: router) == .streamed)
        #expect(await router.hub.connectedDevices.isEmpty)
    }

    @Test("Trang khác gắn cùng máy chủ (TP.7 PR 2): trả một lần, giữ luồng, remote tắt thì /remote là 404")
    func otherRoutes() async throws {
        let flag = ClosedFlag()
        let other: RemoteConnection.OtherRoutes = { request, _ in
            switch request.path {
            case "/":
                return .full(status: 200, headers: ["Content-Type": "text/html"], body: Data("trang".utf8))
            case "/events":
                let chunks = AsyncStream<Data> { continuation in
                    continuation.yield(Data("data: a\n\n".utf8))
                    continuation.yield(Data("data: b\n\n".utf8))
                    continuation.finish()
                }
                return .stream(headers: ["Content-Type": "text/event-stream"], chunks: chunks) {
                    await flag.mark()
                }
            default:
                return nil
            }
        }
        let page = FakeTransport("GET / HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n")
        #expect(await RemoteConnection.serve(page, peer: peer, router: nil, other: other) == .answered(200))
        #expect(await page.text.hasSuffix("trang"))

        let events = FakeTransport("GET /events HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n")
        #expect(await RemoteConnection.serve(events, peer: peer, router: nil, other: other) == .streamed)
        let text = await events.text
        #expect(!text.contains("Content-Length"))
        #expect(text.hasSuffix("data: a\n\ndata: b\n\n"))
        #expect(await events.closed)
        #expect(await flag.count == 1)

        let remote = FakeTransport("GET /remote/ HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n")
        #expect(await RemoteConnection.serve(remote, peer: peer, router: nil, other: other) == .answered(404))
        let unknown = FakeTransport("GET /khac HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n")
        #expect(await RemoteConnection.serve(unknown, peer: peer, router: nil, other: other) == .answered(404))
    }

    @Test("Trang khác nhận địa chỉ máy gọi (TI.1 PR 4: khoá người gửi lời nhắn)")
    func otherRoutesReceivePeer() async {
        let seen = PeerBox()
        let other: RemoteConnection.OtherRoutes = { _, peer in
            await seen.set(peer.address)
            return .full(status: 202, headers: [:], body: Data())
        }
        let post = FakeTransport("POST /live/messages HTTP/1.1\r\nHost: 192.168.1.20:8717\r\nContent-Length: 0\r\n\r\n")
        #expect(await RemoteConnection.serve(post, peer: peer, router: nil, other: other) == .answered(202))
        #expect(await seen.value == peer.address)
    }

    @Test("Ba trang cùng máy chủ: /node/ tới takeover, trang phụ đề tới other, trang phụ đề vẫn giữ trần 4 KB")
    func nodeWithOtherRoutes() async {
        let other: RemoteConnection.OtherRoutes = { request, _ in
            request.path == "/" ? .full(status: 200, headers: [:], body: Data("trang".utf8)) : nil
        }
        let node = FakeTransport("GET /node/scene HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n")
        #expect(
            await RemoteConnection.serve(node, peer: peer, router: nil, other: other, takeover: nodeTakeover())
                == .answered(299))
        let page = FakeTransport("GET / HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n")
        #expect(
            await RemoteConnection.serve(page, peer: peer, router: nil, other: other, takeover: nodeTakeover())
                == .answered(200))
        let body = "x".repeated(10_000)
        let large = FakeTransport(
            "POST / HTTP/1.1\r\nHost: 192.168.1.20:8717\r\nContent-Length: 10000\r\n\r\n" + body, chunkSize: 4_096)
        #expect(
            await RemoteConnection.serve(large, peer: peer, router: nil, other: other, takeover: nodeTakeover())
                == .answered(413))
    }

    @Test("Luồng của trang khác: điện thoại đi giữa chừng thì đóng và trả chỗ đúng một lần")
    func otherStreamWriteFailure() async throws {
        let flag = ClosedFlag()
        let other: RemoteConnection.OtherRoutes = { _, _ in
            let chunks = AsyncStream<Data> { continuation in
                for index in 0..<100 {
                    continuation.yield(Data("data: \(index)\n\n".utf8))
                }
            }
            return .stream(headers: [:], chunks: chunks) { await flag.mark() }
        }
        let events = FakeTransport("GET /events HTTP/1.1\r\nHost: 192.168.1.20:8717\r\n\r\n")
        await events.setFailAfterSends(3)
        #expect(await RemoteConnection.serve(events, peer: peer, router: makeRouter(), other: other) == .streamed)
        #expect(await events.closed)
        #expect(await flag.count == 1)
    }
}

/// Đếm số lần trang được báo trả chỗ.
actor ClosedFlag {
    private(set) var count = 0

    func mark() {
        count += 1
    }
}

extension String {
    fileprivate func repeated(_ count: Int) -> String {
        String(repeating: self, count: count)
    }
}

/// Giữ địa chỉ máy gọi mà trang khác nhận được, cho test.
actor PeerBox {
    private(set) var value: String?
    func set(_ address: String) { value = address }
}
