import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

/// Ghi lại byte máy chủ gửi; có thể giả máy kia đi sau vài lần ghi.
actor SentBytes {
    private(set) var data = Data()
    private(set) var sends = 0
    var failAfter: Int?

    init(failAfter: Int? = nil) {
        self.failAfter = failAfter
    }

    func send(_ chunk: Data) -> Bool {
        sends += 1
        if let failAfter, sends > failAfter {
            return false
        }
        data.append(chunk)
        return true
    }

    var text: String { String(decoding: data, as: UTF8.self) }

    /// Phần thân sau dòng trống đầu tiên.
    var body: Data {
        guard let range = data.range(of: Data("\r\n\r\n".utf8)) else {
            return Data()
        }
        return data[range.upperBound...]
    }
}

@Suite("TM.5: phục vụ một kết nối /node/ của máy chủ")
struct NodeConnectionTests {
    private typealias F = NodeFixtures

    let clock = FakeNodeClock()
    let peer = NodePeer(address: "192.168.1.50", isLocal: true)

    func makeRouter() -> NodeRouter {
        let clock = clock
        let random = FakeNodeRandom()
        let uuids = FakeUUIDs()
        let registry = NodeRegistry(
            masterID: F.masterID, masterName: "Máy chủ", randomBytes: { random.bytes($0) }, makeUUID: { uuids.next() })
        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
        return NodeRouter(registry: registry, hub: hub, clock: { clock.now })
    }

    func pair(_ router: NodeRouter) async -> String {
        _ = await router.registry.requestPairing(
            nodeID: F.nodeA, name: "Máy sảnh", code: "123456", app: F.app, now: F.t0)
        let pending = await router.registry.pendingRequests(now: F.t0)
        guard let id = pending.first?.requestID else { return "" }
        _ = await router.registry.approve(requestID: id, typedCode: "123456", now: F.t0)
        if case .approved(let token, _, _) = await router.registry.pollPairing(requestID: id, now: F.t0) {
            return token
        }
        return ""
    }

    func request(_ method: String, _ path: String, token: String? = nil, headers: [String: String] = [:])
        -> HTTPRequest
    {
        var all = headers
        if let token {
            all["authorization"] = "Bearer " + token
        }
        return HTTPRequest(method: method, path: path, headers: all)
    }

    func noFiles() -> NodeMediaFiles {
        NodeMediaFiles(url: { _ in nil })
    }

    @Test("Trả một lần: mã, tiêu đề an toàn, thân JSON; máy ngoài mạng 403")
    func fullAnswer() async {
        let router = makeRouter()
        let sent = SentBytes()
        let outcome = await NodeConnection.serve(
            request("GET", "/node/scene"), peer: peer, router: router, files: noFiles(), now: F.t0,
            send: { await sent.send($0) })
        #expect(outcome == .answered(401))
        let text = await sent.text
        #expect(text.hasPrefix("HTTP/1.1 401 "))
        #expect(text.contains("Cache-Control: no-store"))
        #expect(text.hasSuffix(#"{"error":"token"}"#))

        let outside = SentBytes()
        let blocked = await NodeConnection.serve(
            request("GET", "/node/scene"), peer: NodePeer(address: "8.8.8.8", isLocal: false), router: router,
            files: noFiles(), now: F.t0, send: { await outside.send($0) })
        #expect(blocked == .answered(403))
    }

    @Test("Luồng sự kiện: ghi phần đầu SSE rồi hello; máy con đi thì huỷ đăng ký")
    func eventStream() async {
        let router = makeRouter()
        let token = await pair(router)
        // Phần đầu và hello ghi được, assign thì máy con đã đi.
        let sent = SentBytes(failAfter: 2)
        let outcome = await NodeConnection.serve(
            request("GET", "/node/events", token: token), peer: peer, router: router, files: noFiles(), now: F.t0,
            send: { await sent.send($0) })
        #expect(outcome == .streamed)
        let text = await sent.text
        #expect(text.hasPrefix("HTTP/1.1 200 "))
        #expect(text.contains("Content-Type: text/event-stream"))
        #expect(text.contains("event: hello"))
        #expect(!text.contains("event: assign"))
        let statuses = await router.hub.statuses(now: F.t0)
        #expect(statuses.first?.connected == false)
    }

    @Test("Gỡ máy con giữa lúc luồng mở: nhận revoked rồi luồng đóng")
    func revokeEndsStream() async {
        let router = makeRouter()
        let token = await pair(router)
        let sent = SentBytes()
        let peer = peer
        let task = Task {
            await NodeConnection.serve(
                request("GET", "/node/events", token: token), peer: peer, router: router,
                files: NodeMediaFiles(url: { _ in nil }), now: F.t0, send: { await sent.send($0) })
        }
        for _ in 0..<200 where await !sent.text.contains("event: assign") {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        await router.revoke(F.nodeA)
        let outcome = await task.value
        #expect(outcome == .streamed)
        #expect(await sent.text.contains("event: revoked"))
    }

    @Test("Tệp media: 206 đúng đoạn byte, 200 cả tệp, 304, ngoài danh sách 404")
    func mediaRanges() async throws {
        let directory = TemporaryDirectory()
        defer { directory.remove() }
        let payload = F.payload(1_000_000)
        let url = directory.url.appendingPathComponent("nen.mp4")
        try payload.write(to: url)
        let item = F.item("nen", bytes: payload.count, etag: "1000000-5")
        let files = NodeMediaFiles(url: { $0 == "nen" ? url : nil })

        let partial = SentBytes()
        let first = await NodeConnection.serveMedia(
            NodeMediaRequest(id: "nen", range: "bytes=400-299999", ifRange: "\"1000000-5\""), item: item,
            files: files, send: { await partial.send($0) })
        #expect(first == .media(status: 206, bytes: 299_600))
        #expect(await partial.body == payload[400...299_999])
        #expect(await partial.text.contains("Content-Range: bytes 400-299999/1000000"))

        let whole = SentBytes()
        let second = await NodeConnection.serveMedia(
            NodeMediaRequest(id: "nen"), item: item, files: files, send: { await whole.send($0) })
        #expect(second == .media(status: 200, bytes: payload.count))
        #expect(await whole.body == payload)

        let cached = SentBytes()
        let third = await NodeConnection.serveMedia(
            NodeMediaRequest(id: "nen", ifNoneMatch: "\"1000000-5\""), item: item, files: files,
            send: { await cached.send($0) })
        #expect(third == .media(status: 304, bytes: 0))

        let outside = SentBytes()
        let fourth = await NodeConnection.serveMedia(
            NodeMediaRequest(id: "khac"), item: nil, files: files, send: { await outside.send($0) })
        #expect(fourth == .media(status: 404, bytes: 0))
        #expect(await outside.text.hasSuffix(#"{"error":"not-in-manifest"}"#))
    }

    @Test("Tệp mất hay đổi cỡ sau khi lập danh sách: 503 stale, báo lập lại, không sập")
    func staleFile() async throws {
        let directory = TemporaryDirectory()
        defer { directory.remove() }
        let url = directory.url.appendingPathComponent("doi.mp4")
        try F.payload(500).write(to: url)
        let stale = StaleRecorder()
        let files = NodeMediaFiles(url: { _ in url }, onStale: { id in stale.note(id) })

        let changed = SentBytes()
        let outcome = await NodeConnection.serveMedia(
            NodeMediaRequest(id: "doi"), item: F.item("doi", bytes: 800), files: files,
            send: { await changed.send($0) })
        #expect(outcome == .media(status: 503, bytes: 0))
        #expect(await changed.text.contains("Retry-After: 5"))
        #expect(stale.ids == ["doi"])

        let missing = SentBytes()
        let gone = await NodeConnection.serveMedia(
            NodeMediaRequest(id: "mat"), item: F.item("mat", bytes: 10),
            files: NodeMediaFiles(url: { _ in directory.url.appendingPathComponent("khong-co.mp4") }),
            send: { await missing.send($0) })
        #expect(gone == .media(status: 503, bytes: 0))
    }

    @Test("Máy con đi giữa chừng: thôi đọc, trả lượt tải cho người khác")
    func clientLeaves() async throws {
        let directory = TemporaryDirectory()
        defer { directory.remove() }
        let payload = F.payload(NodeConnection.chunkSize * 3)
        let url = directory.url.appendingPathComponent("dai.mp4")
        try payload.write(to: url)
        let throttle = NodeMediaThrottle(limits: .live)
        let files = NodeMediaFiles(url: { _ in url }, throttle: throttle)
        let sent = SentBytes(failAfter: 2)
        let outcome = await NodeConnection.serveMedia(
            NodeMediaRequest(id: "dai"), item: F.item("dai", bytes: payload.count), files: files,
            send: { await sent.send($0) })
        #expect(outcome == .media(status: 200, bytes: NodeConnection.chunkSize))
        #expect(await throttle.active == 0)
    }

    @Test("Đang chiếu: chỉ một lượt tải, lượt thứ hai nhận 503 busy")
    func busyWhileLive() async throws {
        let directory = TemporaryDirectory()
        defer { directory.remove() }
        let url = directory.url.appendingPathComponent("a.mp4")
        try F.payload(100).write(to: url)
        let throttle = NodeMediaThrottle(limits: .live)
        #expect(await throttle.acquire())
        let sent = SentBytes()
        let outcome = await NodeConnection.serveMedia(
            NodeMediaRequest(id: "a"), item: F.item("a", bytes: 100),
            files: NodeMediaFiles(url: { _ in url }, throttle: throttle), send: { await sent.send($0) })
        #expect(outcome == .media(status: 503, bytes: 0))
        #expect(await sent.text.contains(#"{"error":"busy"}"#))
        await throttle.release()
        #expect(await throttle.active == 0)
    }

    @Test("Bộ hãm: không giới hạn khi rảnh; khi chiếu giữ tốc độ chung, cho gửi trước 0,25 giây")
    func throttlePacing() async {
        let clock = FakeNodeClock()
        let throttle = NodeMediaThrottle(limits: .idle, clock: { clock.now })
        #expect(await throttle.delay(afterSending: 50_000_000) == 0)
        var granted = 0
        for _ in 0..<4 where await throttle.acquire() {
            granted += 1
        }
        #expect(granted == 3)
        await throttle.setLimits(NodeMediaThrottle.Limits(maxConcurrent: 1, bytesPerSecond: 1_000_000))
        // 0,1 giây đầu nằm trong phần cho gửi trước.
        #expect(await throttle.delay(afterSending: 100_000) == 0)
        // Tổng 0,5 giây dữ liệu ở cùng một lúc: chờ 0,25 giây.
        let wait = await throttle.delay(afterSending: 400_000)
        #expect(abs(wait - 0.25) < 0.000_1)
        clock.advance(1)
        #expect(await throttle.delay(afterSending: 100_000) == 0)
    }
}

final class StaleRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [MediaID] = []

    func note(_ id: MediaID) {
        lock.lock()
        list.append(id)
        lock.unlock()
    }

    var ids: [MediaID] {
        lock.lock()
        defer { lock.unlock() }
        return list
    }
}
