import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

/// Máy chủ giả cho ``NodeMediaSyncer``: trả theo kịch bản từng lượt, ghi lại yêu cầu.
final class FakeMediaTransport: NodeMediaTransport, @unchecked Sendable {
    enum Reply {
        case response(status: Int, headers: [String: String], chunks: [Data], failAfter: Bool = false)
        case networkError
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private(set) var requests: [NodeMediaFetch] = []

    init(_ replies: [Reply]) {
        self.replies = replies
    }

    var sent: [NodeMediaFetch] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    private func take(_ request: NodeMediaFetch) -> Reply {
        lock.lock()
        defer { lock.unlock() }
        requests.append(request)
        return replies.isEmpty ? Reply.networkError : replies.removeFirst()
    }

    func fetch(_ request: NodeMediaFetch) async -> NodeMediaFetchResponse? {
        switch take(request) {
        case .networkError:
            return nil
        case .response(let status, let headers, let chunks, let failAfter):
            let body = AsyncThrowingStream<Data, any Error> { continuation in
                for chunk in chunks {
                    continuation.yield(chunk)
                }
                if failAfter {
                    continuation.finish(throwing: URLError(.networkConnectionLost))
                } else {
                    continuation.finish()
                }
            }
            return NodeMediaFetchResponse(status: status, headers: headers, body: body)
        }
    }
}

final class StatusLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [NodeMediaSyncStatus] = []

    func add(_ status: NodeMediaSyncStatus) {
        lock.lock()
        items.append(status)
        lock.unlock()
    }

    var last: NodeMediaSyncStatus? {
        lock.lock()
        defer { lock.unlock() }
        return items.last
    }
}

@Suite("TM.6: chế độ máy con (phần thuần)", .serialized)
struct NodeModeTests {
    private typealias F = NodeFixtures
    private static let endpoint = NodeMasterEndpoint(
        masterID: F.masterID, name: "Máy chủ", host: "192.168.1.20", port: 8717)
    private static let token = String(repeating: "a", count: 43)

    // MARK: - Màn của máy con

    @Test("Chia màn: ghép phủ mọi màn trừ màn cửa sổ; có vai thì vẽ đầu ra; đã ghép chưa vai thì màn chờ")
    func screenPlan() {
        let ids = ["D1", "D2", "D3"]
        let pairing = NodeScreenPlan.plan(
            displayIDs: ids, controlDisplayID: "D1", phase: .pairing(code: "123456"), hasCredentials: false,
            assignment: NodeAssignment())
        #expect(pairing == ["D1": .unused, "D2": .pairing, "D3": .pairing])
        // Bị gỡ: màn đang có vai (kể cả màn cửa sổ) về màn ghép.
        let revoked = NodeScreenPlan.plan(
            displayIDs: ids, controlDisplayID: "D1", phase: .pairing(code: "123456"), hasCredentials: false,
            assignment: NodeAssignment(displays: ["D1": .stage]))
        #expect(revoked["D1"] == .pairing)
        let online = NodeScreenPlan.plan(
            displayIDs: ids, controlDisplayID: "D1", phase: .online, hasCredentials: true,
            assignment: NodeAssignment(displays: ["D2": .program, "D1": .stage]))
        #expect(online == ["D1": .output(.stage), "D2": .output(.program), "D3": .unused])
        let waiting = NodeScreenPlan.plan(
            displayIDs: ids, controlDisplayID: "D1", phase: .online, hasCredentials: true, assignment: NodeAssignment())
        #expect(waiting == ["D1": .unused, "D2": .waiting, "D3": .waiting])
        // Mất liên lạc: vai giữ nguyên, đầu ra giữ hình.
        let lost = NodeScreenPlan.plan(
            displayIDs: ids, controlDisplayID: nil, phase: .reconnecting(attempt: 3), hasCredentials: true,
            assignment: NodeAssignment(displays: ["D2": .program]))
        #expect(lost["D2"] == .output(.program))
        // Máy một màn (máy sảnh): màn ghép phủ cả màn có cửa sổ.
        let single = NodeScreenPlan.plan(
            displayIDs: ["D1"], controlDisplayID: "D1", phase: .searching, hasCredentials: false,
            assignment: NodeAssignment())
        #expect(single == ["D1": .pairing])
        // Màn rút ra (không còn trong danh sách) không có mục.
        let unplugged = NodeScreenPlan.plan(
            displayIDs: ["D2"], controlDisplayID: nil, phase: .online, hasCredentials: true,
            assignment: NodeAssignment(displays: ["D9": .program, "D2": .stage]))
        #expect(unplugged == ["D2": .output(.stage)])
    }

    @Test("Màn cửa sổ máy con bị phủ (màn ghép, màn chờ, đầu ra, Ảnh thử) thì phải nâng cửa sổ lên trên")
    func controlScreenCovered() {
        // Máy một màn đang ghép: màn ghép đen phủ cả màn có cửa sổ (lỗi Phuoc báo 2026-12-21).
        let single = NodeScreenPlan.plan(
            displayIDs: ["D1"], controlDisplayID: "D1", phase: .searching, hasCredentials: false,
            assignment: NodeAssignment())
        #expect(NodeScreenPlan.coversControl(single, controlDisplayID: "D1"))
        let singleWaiting = NodeScreenPlan.plan(
            displayIDs: ["D1"], controlDisplayID: "D1", phase: .online, hasCredentials: true,
            assignment: NodeAssignment())
        #expect(NodeScreenPlan.coversControl(singleWaiting, controlDisplayID: "D1"))
        // Hai màn, màn cửa sổ trống: không nâng.
        let pairing = NodeScreenPlan.plan(
            displayIDs: ["D1", "D2"], controlDisplayID: "D1", phase: .pairing(code: "123456"), hasCredentials: false,
            assignment: NodeAssignment())
        #expect(!NodeScreenPlan.coversControl(pairing, controlDisplayID: "D1"))
        // Màn cửa sổ được gán vai: cửa sổ đầu ra phủ lên.
        let online = NodeScreenPlan.plan(
            displayIDs: ["D1", "D2"], controlDisplayID: "D1", phase: .online, hasCredentials: true,
            assignment: NodeAssignment(displays: ["D1": .program]))
        #expect(NodeScreenPlan.coversControl(online, controlDisplayID: "D1"))
        // Ảnh thử trên màn cửa sổ, kể cả khi màn đó không dùng.
        #expect(NodeScreenPlan.coversControl(pairing, controlDisplayID: "D1", testPatternDisplays: ["D1"]))
        #expect(!NodeScreenPlan.coversControl(pairing, controlDisplayID: "D1", testPatternDisplays: ["D2"]))
        // Chưa biết màn cửa sổ, hay màn đã rút: không nâng.
        #expect(!NodeScreenPlan.coversControl(single, controlDisplayID: nil, testPatternDisplays: ["D1"]))
        #expect(!NodeScreenPlan.coversControl(single, controlDisplayID: "D9"))
    }

    @Test("Màn ghép: mã tách 3 + 3, còn mấy phút; đang tìm thì chưa có mã; màn chờ chỉ đường ở máy chủ")
    func cards() throws {
        let display = NodeDisplay(id: "D1", name: "Tivi sảnh", pixelSize: .fullHD, refreshRate: 60)
        let card = try #require(
            NodeModeText.card(
                content: .pairing, nodeName: "Mac mini sảnh", display: display, index: 0, count: 2,
                phase: .pairing(code: "481072"), code: "481072", masterName: "Mac mini hội trường", secondsLeft: 252))
        #expect(card.screenLine == "Màn 1 / 2 · Tivi sảnh · 1920 × 1080")
        #expect(card.code == ["481", "072"])
        #expect(card.status == "Đã thấy máy chủ: Mac mini hội trường")
        #expect(card.countdown == "còn 4:12")
        #expect(card.dot == .ok)
        let search = try #require(
            NodeModeText.card(
                content: .pairing, nodeName: "Mac mini sảnh", display: display, index: 0, count: 1,
                phase: .searching, code: nil, masterName: nil, secondsLeft: nil))
        #expect(search.code == nil)
        #expect(search.status == "Đang tìm máy chủ trong mạng…")
        #expect(search.dot == .idle)
        let waiting = try #require(
            NodeModeText.card(
                content: .waiting, nodeName: "Mac mini sảnh", display: display, index: 0, count: 2, phase: .online,
                code: nil, masterName: "Mac mini hội trường", secondsLeft: nil))
        #expect(waiting.waiting == "Đã ghép. Chờ máy chủ chọn nội dung cho màn này.")
        #expect(waiting.waitingDetail == "Ở máy chủ Mac mini hội trường: Cài đặt › Máy con › Mac mini sảnh › Tivi sảnh")
        #expect(waiting.status == "Đang nối với Mac mini hội trường")
        #expect(
            NodeModeText.card(
                content: .output(.program), nodeName: "x", display: display, index: 0, count: 1, phase: .online,
                code: nil, masterName: nil, secondsLeft: nil) == nil)
        #expect(NodeModeText.codeHalves("12a456") == nil)
        let weird = NodeDisplay(id: "D", name: "Lạ", pixelSize: PixelSize(width: .nan, height: .infinity))
        #expect(NodeModeText.size(weird.pixelSize) == "0 × 0")
    }

    @Test("Cửa sổ máy con: đang nối, chờ ghép, mất liên lạc, khác phiên bản")
    func window() {
        let base = NodeWindowInput(
            nodeName: "Mac mini sảnh", phase: .online, hasCredentials: true, masterName: "Mac mini hội trường",
            masterHost: "192.168.1.20",
            clock: ClockEstimate(offset: 5, uncertainty: 0.0004, roundTrip: 0.0008, sampleCount: 8),
            media: NodeMediaReport(manifestVersion: 3, bytesRemaining: 10, missingCount: 4, overBudgetCount: 0),
            manifestCount: 42, appVersion: "0.9.17")
        let online = NodeModeText.window(base)
        #expect(online.tone == .ok && online.pill == "Đang nối")
        #expect(online.subtitle == ["Đang nối với máy chủ ", "Mac mini hội trường", " · 192.168.1.20"])
        #expect(online.facts.map(\.value) == ["Đang nhận cảnh", "lệch 0,4 ms", "38 / 42", "0.9.17"])
        #expect(online.canLeave && online.notice == nil)

        var pairing = base
        pairing.phase = .pairing(code: "481072")
        pairing.hasCredentials = false
        let pairText = NodeModeText.window(pairing)
        #expect(pairText.pill == "Đang chờ ghép" && pairText.tone == .idle)
        #expect(pairText.facts.map(\.value) == ["Chờ ghép", "Chưa đo", "Chưa chép", "0.9.17"])
        #expect(!pairText.canLeave)

        var lost = base
        lost.phase = .reconnecting(attempt: 4)
        lost.lostSince = "9:41:06"
        lost.retryIn = 5
        let lostText = NodeModeText.window(lost)
        #expect(lostText.tone == .lost && lostText.pill == "Mất liên lạc, đang thử lại")
        #expect(lostText.subtitle == ["Mất liên lạc với máy chủ ", "Mac mini hội trường", " từ 9:41:06"])
        #expect(lostText.facts.map(\.value) == ["Thử lại sau 5 giây", "—", "38 / 42", "0.9.17"])
        #expect(lostText.holdsLastFrame && lostText.notice != nil)

        var version = base
        version.phase = .incompatible(masterProto: 2)
        let versionText = NodeModeText.window(version)
        #expect(versionText.tone == .late && versionText.pill == "Khác phiên bản")
        #expect(versionText.facts[3].tone == .late)
        #expect(versionText.notice?.contains("bản 2") == true)

        var unreadable = base
        unreadable.unreadableScenes = 1
        #expect(NodeModeText.window(unreadable).pill == "Khác phiên bản")
        #expect(NodeModeText.leaveBody(displayCount: 2).hasPrefix("2 màn của máy này sẽ về màn ghép"))
    }

    // MARK: - Địa chỉ

    @Test("Địa chỉ máy chủ: IPv4, IPv6 có vùng mạng, nhập tay, cổng hỏng")
    func endpoints() {
        #expect(Self.endpoint.baseURLString == "http://192.168.1.20:8717")
        let v6 = NodeMasterEndpoint(masterID: nil, host: "fe80::1%en0", port: 8718)
        #expect(v6.baseURLString == "http://[fe80::1%25en0]:8718")
        #expect(NodeMasterEndpoint(masterID: nil, host: "a", port: 0).baseURLString == nil)
        #expect(NodeMasterEndpoint(masterID: nil, host: "a/b", port: 80).baseURLString == nil)
        #expect(NodeMasterEndpoint.parse(manual: "192.168.1.5")?.port == 8717)
        #expect(NodeMasterEndpoint.parse(manual: " 10.0.0.2:8720 ")?.host == "10.0.0.2")
        #expect(NodeMasterEndpoint.parse(manual: "10.0.0.2:8720")?.port == 8720)
        #expect(NodeMasterEndpoint.parse(manual: "[fe80::2]:9000")?.host == "fe80::2")
        #expect(NodeMasterEndpoint.parse(manual: "10.0.0.2:abc") == nil)
        #expect(NodeMasterEndpoint.parse(manual: "") == nil)
        #expect(NodeMasterEndpoint.parse(manual: "[fe80::2") == nil)
    }

    // MARK: - Ghép kèm địa chỉ, số màn; đổi tên

    @Test("Yêu cầu ghép mang địa chỉ và số màn; ghép xong máy con có sẵn danh sách màn")
    func pairingInfo() async throws {
        let registry = NodeRegistry(masterID: F.masterID, masterName: "Máy chủ")
        let displays = [F.display("D1"), F.display("D2")]
        let result = await registry.requestPairing(
            nodeID: F.nodeA, name: "Mac mini phòng trẻ", code: "123456", app: F.app, address: "::ffff:192.168.1.34",
            displays: displays, now: F.t0)
        guard case .accepted(let requestID) = result else {
            Issue.record("không nhận yêu cầu")
            return
        }
        let info = try #require(await registry.pendingRequests(now: F.t0 + 48).first)
        #expect(info.address == "192.168.1.34")
        #expect(info.displayCount == 2)
        #expect(NodeHostText.pairingDetail(info) == "Hệ thống 1.0 · 192.168.1.34 · 2 màn")
        guard case .approved(let node) = await registry.approve(requestID: requestID, typedCode: "123456", now: F.t0)
        else {
            Issue.record("không ghép được")
            return
        }
        #expect(node.displays == displays)
        #expect(await registry.rename(F.nodeA, to: "  Tivi sảnh\u{0007} "))
        #expect(await registry.nodes.first?.name == "Tivi sảnh")
        // Máy con bản cũ: không địa chỉ, không màn.
        _ = await registry.requestPairing(nodeID: F.nodeB, name: nil, code: "654321", app: F.app, now: F.t0)
        let old = try #require(await registry.pendingRequests(now: F.t0).first { $0.nodeID == F.nodeB })
        #expect(old.address == nil && old.displayCount == nil)
        #expect(NodeHostText.pairingDetail(old) == "Hệ thống 1.0")
        #expect(NodeRegistry.cleanAddress("192.168.1.5\n") == nil)
        #expect(NodeRegistry.cleanAddress("fe80::1%en0") == "fe80::1%en0")
    }

    @Test("C8: máy lạ mượn nodeID không xoá được yêu cầu đã duyệt hay yêu cầu từ địa chỉ khác")
    func spoofedPairKeepsRequests() async throws {
        let registry = NodeRegistry(masterID: F.masterID, masterName: "Máy chủ")
        let real = await registry.requestPairing(
            nodeID: F.nodeA, name: "Thật", code: "123456", app: F.app, address: "192.168.1.34", now: F.t0)
        guard case .accepted(let requestID) = real else {
            Issue.record("không nhận yêu cầu")
            return
        }
        _ = await registry.requestPairing(
            nodeID: F.nodeA, name: "Lạ", code: "111111", app: F.app, address: "192.168.1.99", now: F.t0 + 1)
        #expect(await registry.pendingRequests(now: F.t0 + 2).count == 2)
        guard case .approved = await registry.approve(requestID: requestID, typedCode: "123456", now: F.t0 + 3) else {
            Issue.record("không ghép được")
            return
        }
        _ = await registry.requestPairing(
            nodeID: F.nodeA, name: "Lạ", code: "222222", app: F.app, address: "192.168.1.34", now: F.t0 + 4)
        guard case .approved = await registry.pollPairing(requestID: requestID, now: F.t0 + 5) else {
            Issue.record("yêu cầu đã duyệt bị xoá")
            return
        }
    }

    @Test("Thân POST /node/pair: máy chủ bản cũ đọc được (trường lạ bỏ qua), máy con bản cũ không có displays")
    func pairBodyCompatibility() throws {
        let body = NodePairBody(nodeID: F.nodeA, name: "Máy", code: "123456", app: F.app, displays: [F.display("D1")])
        let line = try #require(NodeCoding.encodeLine(body))
        #expect(line.contains("\"displays\""))
        let old =
            "{\"app\":{\"build\":\"100\",\"proto\":1,\"version\":\"1.0\"},\"code\":\"123456\",\"name\":\"Máy\","
            + "\"nodeID\":\"0000000A-0000-0000-0000-00000000000A\"}"
        let decoded = try #require(NodeCoding.decode(NodePairBody.self, from: old))
        #expect(decoded.displays == nil)
    }

    @Test("NodeClient gửi màn đang cắm kèm yêu cầu ghép (tối đa 8)")
    func clientSendsDisplays() throws {
        var harness = ClientHarness()
        harness.send(.start(savedToken: nil, savedMasterID: nil))
        harness.send(.displaysChanged((1...10).map { F.display("D\($0)") }))
        let pair = try #require(harness.send(.masterFound(ClientHarness.endpoint)).requests.first)
        let body = try #require(NodeCoding.decode(NodePairBody.self, from: pair.body))
        #expect(body.displays?.count == NodeClient.pairDisplayLimit)
    }

    @Test("Router chuyển địa chỉ máy gọi vào yêu cầu ghép")
    func routerPassesAddress() async throws {
        let registry = NodeRegistry(masterID: F.masterID, masterName: "Máy chủ")
        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA)
        let router = NodeRouter(registry: registry, hub: hub)
        let body =
            NodeCoding.encodeLine(
                NodePairBody(nodeID: F.nodeA, name: "Máy", code: "123456", app: F.app, displays: [F.display("D1")]))
            ?? ""
        let request = HTTPRequest(method: "POST", path: "/node/pair", headers: [:], body: Array(body.utf8))
        let response = await router.respond(
            to: request, from: NodePeer(address: "192.168.1.34", isLocal: true), now: F.t0)
        #expect(response.status == 202)
        let info = try #require(await registry.pendingRequests(now: F.t0).first)
        #expect(info.address == "192.168.1.34" && info.displayCount == 1)
    }

    // MARK: - Tải media

    @Test("Luật trả lời tải: 206 đúng vị trí, 200 khi nối tiếp, 416, 503 Retry-After, 404, 401")
    func responseRules() {
        typealias R = NodeMediaSyncRules
        #expect(R.action(status: 200, headers: [:], resumeOffset: 0) == .append)
        #expect(R.action(status: 200, headers: [:], resumeOffset: 400) == .restartWithBody)
        #expect(R.action(status: 206, headers: ["content-range": "bytes 400-999/1000"], resumeOffset: 400) == .append)
        #expect(
            R.action(status: 206, headers: ["content-range": "bytes 0-999/1000"], resumeOffset: 400)
                == .discardAndRetry)
        #expect(R.action(status: 206, headers: [:], resumeOffset: 400) == .discardAndRetry)
        #expect(R.action(status: 416, headers: [:], resumeOffset: 400) == .discardAndRetry)
        #expect(R.action(status: 503, headers: ["retry-after": "7"], resumeOffset: 0) == .wait(7))
        #expect(R.action(status: 503, headers: ["retry-after": "9999"], resumeOffset: 0) == .wait(120))
        #expect(R.action(status: 503, headers: [:], resumeOffset: 0) == .wait(5))
        #expect(R.action(status: 404, headers: [:], resumeOffset: 0) == .skip)
        #expect(R.action(status: 401, headers: [:], resumeOffset: 0) == .unauthorized)
        #expect(R.action(status: 500, headers: [:], resumeOffset: 0) == .failed)
        let download = MediaDownload(id: "a1", fileExtension: "mp4", etag: "1000-5", expectedBytes: 1000)
        #expect(R.headers(token: "t", download: download, offset: 0) == ["Authorization": "Bearer t"])
        #expect(
            R.headers(token: "t", download: download, offset: 400) == [
                "Authorization": "Bearer t", "Range": "bytes=400-", "If-Range": "\"1000-5\"",
            ])
    }

    private func syncer(
        _ dir: TemporaryDirectory, _ transport: FakeMediaTransport, log: StatusLog, clock: FakeNodeClock
    ) -> (NodeMediaSyncer, NodeMediaStore) {
        let store = NodeMediaStore(root: dir.cache, now: F.t0)
        let syncer = NodeMediaSyncer(
            store: store, transport: transport, now: { clock.now }, onChange: { log.add($0) })
        return (syncer, store)
    }

    @Test("Chép media: tải đủ, đứt giữa chừng rồi nối tiếp bằng Range, máy chủ trả 200 thì ghi lại từ 0")
    func syncResume() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let data = F.payload(1_000)
        let other = F.payload(300, seed: 3)
        let transport = FakeMediaTransport([
            .response(status: 200, headers: [:], chunks: [data.prefix(400)], failAfter: true),
            .response(
                status: 206, headers: ["Content-Range": "bytes 400-999/1000"], chunks: [data.subdata(in: 400..<1000)]),
            // Tệp thứ hai: dở 100 byte, máy chủ đã đổi tệp nên trả 200 cả tệp.
            .response(status: 200, headers: [:], chunks: [other.prefix(100)], failAfter: true),
            .response(status: 200, headers: [:], chunks: [other]),
        ])
        let clock = FakeNodeClock(F.t0)
        let log = StatusLog()
        let (syncer, store) = syncer(dir, transport, log: log, clock: clock)
        #expect(await syncer.step() == .idle)
        await syncer.setSource(endpoint: Self.endpoint, token: Self.token)
        await syncer.setManifest(
            MediaManifest(
                version: 1,
                items: [
                    F.item("vid", bytes: 1_000, etag: "1000-5", priority: .onAir),
                    F.item("pic", bytes: 300, etag: "300-1", ext: "png"),
                ]))
        guard case .waiting = await syncer.step() else {
            Issue.record("đứt giữa chừng phải chờ")
            return
        }
        clock.advance(1)
        #expect(await syncer.step() == .finished("vid"))
        #expect(try Data(contentsOf: try #require(await store.url(for: "vid"))) == data)
        guard case .waiting = await syncer.step() else {
            Issue.record("đứt giữa chừng phải chờ")
            return
        }
        clock.advance(1)
        #expect(await syncer.step() == .finished("pic"))
        #expect(try Data(contentsOf: try #require(await store.url(for: "pic"))) == other)
        #expect(await syncer.step() == .upToDate)
        let sent = transport.sent
        #expect(sent.count == 4)
        #expect(sent[0].path == "/node/media/vid" && sent[0].headers["Range"] == nil)
        #expect(sent[1].headers["Range"] == "bytes=400-" && sent[1].headers["If-Range"] == "\"1000-5\"")
        #expect(sent[3].headers["Range"] == "bytes=100-")
        #expect(sent.allSatisfy { $0.headers["Authorization"] == "Bearer " + Self.token })
        let status = try #require(log.last)
        #expect(status.available == ["vid", "pic"])
        #expect(status.report?.missingCount == 0)
        #expect(status.files["vid"]?.lastPathComponent == "vid.mp4")
    }

    @Test("C13: dọn bộ đệm xong thì bảng tệp bỏ tệp vừa xoá")
    func evictionRefreshesFiles() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let transport = FakeMediaTransport([
            .response(status: 200, headers: [:], chunks: [F.payload(600)]),
            .response(status: 200, headers: [:], chunks: [F.payload(600, seed: 2)]),
        ])
        let clock = FakeNodeClock(F.t0)
        let log = StatusLog()
        let store = NodeMediaStore(root: dir.cache, now: F.t0)
        let syncer = NodeMediaSyncer(
            store: store, transport: transport, limits: MediaSyncLimits(maxCacheBytes: 1_000), now: { clock.now },
            onChange: { log.add($0) })
        await syncer.setSource(endpoint: Self.endpoint, token: Self.token)
        await syncer.setManifest(MediaManifest(version: 1, items: [F.item("a", bytes: 600)]))
        #expect(await syncer.step() == .finished("a"))
        #expect(log.last?.files["a"] != nil)
        await syncer.setManifest(MediaManifest(version: 2, items: [F.item("b", bytes: 600, priority: .onAir)]))
        _ = await syncer.step()
        #expect(await store.url(for: "a") == nil)
        #expect(log.last?.files["a"] == nil)
    }

    @Test("TM.7: tệp giải mã hỏng bị gỡ khỏi bộ đệm, tải lại một lần; hỏng lần hai thì thôi tải và báo brokenCount")
    func syncQuarantine() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let data = F.payload(200)
        let transport = FakeMediaTransport([
            .response(status: 200, headers: [:], chunks: [data]),
            .response(status: 200, headers: [:], chunks: [data]),
        ])
        let clock = FakeNodeClock(F.t0)
        let log = StatusLog()
        let (syncer, _) = syncer(dir, transport, log: log, clock: clock)
        await syncer.setSource(endpoint: Self.endpoint, token: Self.token)
        await syncer.setManifest(MediaManifest(version: 1, items: [F.item("vid", bytes: 200, etag: "200-1")]))
        #expect(await syncer.step() == .finished("vid"))
        #expect(await syncer.quarantine("vid"))
        #expect(log.last?.files["vid"] == nil)
        #expect(await syncer.step() == .finished("vid"))
        #expect(log.last?.files["vid"] != nil)
        #expect(!(await syncer.quarantine("vid")))
        #expect(await syncer.step() == .upToDate)
        #expect(log.last?.files["vid"] == nil)
        #expect(log.last?.report?.brokenCount == 1)
        #expect(transport.sent.count == 2)
    }

    @Test("Chép media: 503 chờ theo Retry-After, 404 bỏ qua, lỗi mạng chờ theo nhịp nối lại, mất mã thì thôi")
    func syncFailures() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let transport = FakeMediaTransport([
            .response(status: 503, headers: ["Retry-After": "5"], chunks: []),
            .response(status: 404, headers: [:], chunks: []),
            .networkError,
            .response(status: 401, headers: [:], chunks: []),
        ])
        let clock = FakeNodeClock(F.t0)
        let log = StatusLog()
        let (syncer, _) = syncer(dir, transport, log: log, clock: clock)
        await syncer.setSource(endpoint: Self.endpoint, token: Self.token)
        await syncer.setManifest(
            MediaManifest(version: 1, items: [F.item("a", bytes: 10), F.item("b", bytes: 10)]))
        #expect(await syncer.step() == .waiting(until: F.t0 + 5))
        #expect(await syncer.step() == .waiting(until: F.t0 + 5))
        #expect(transport.sent.count == 1)
        clock.advance(5)
        #expect(await syncer.step() == .skipped("a"))
        #expect(await syncer.step() == .waiting(until: F.t0 + 5.5))
        clock.advance(1)
        #expect(await syncer.step() == .idle)
        #expect(transport.sent.map(\.path) == ["/node/media/a", "/node/media/a", "/node/media/b", "/node/media/b"])
        // Danh sách mới: bỏ danh sách mã bỏ qua, có mã lại thì tải tiếp.
        await syncer.setSource(endpoint: Self.endpoint, token: Self.token + "b")
        #expect(await syncer.step() == .waiting(until: F.t0 + 6.5))
    }

    @Test("Chép media: chạy run rồi huỷ không treo, chỉ mục được ghi")
    func syncRunCancel() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let transport = FakeMediaTransport([.response(status: 200, headers: [:], chunks: [F.payload(10)])])
        let clock = FakeNodeClock(F.t0)
        let log = StatusLog()
        let (syncer, store) = syncer(dir, transport, log: log, clock: clock)
        await syncer.setSource(endpoint: Self.endpoint, token: Self.token)
        await syncer.setManifest(MediaManifest(version: 1, items: [F.item("a", bytes: 10)]))
        let task = Task { await syncer.run(idlePoll: 0.05) }
        for _ in 0..<100 where await store.has("a") == false {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        task.cancel()
        await task.value
        #expect(await store.has("a"))
        #expect(dir.allFiles().contains("cache/index.json"))
    }
}
