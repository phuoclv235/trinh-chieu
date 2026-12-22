import Foundation
import LocalWeb
import Testing

@testable import NodeSync

private typealias F = NodeFixtures
private typealias H = ClientHarness

@Suite("TM.11: máy chính cũ lấy lại quyền điều khiển")
struct StandbyReclaimTests {
    private let base = NodeRouterTests()
    private static let first = F.node(901).rawValue
    private static let second = F.node(902).rawValue

    /// Máy chủ có A là máy dự phòng đang nối, B là máy con thường.
    private func makeRouter() async throws -> (router: NodeRouter, standby: String, other: String) {
        let router = base.makeRouter()
        let standby = await base.pair(router, F.nodeA)
        let other = await base.pair(router, F.nodeB, from: "192.168.1.51")
        let opened = await router.respond(
            to: base.request("GET", "/node/events", token: standby), from: base.peer, now: F.t0)
        #expect(opened.status == 200)
        await router.hub.setStandby(F.nodeA)
        return (router, standby, other)
    }

    private func post(
        _ router: NodeRouter, _ body: String, path: String = StandbyPath.requestHandover, token: String,
        at seconds: TimeInterval = 0
    ) async -> (status: Int, error: String?) {
        let response = await router.respond(
            to: base.request("POST", path, body: body, token: token), from: base.peer, now: F.t0 + seconds)
        return (response.status, base.json(response)["error"] as? String)
    }

    private func setReady(_ ready: Bool, _ router: NodeRouter, token: String) async {
        let ack = StandbyAck(term: router.hub.term, seq: 1, ready: ready)
        #expect(await post(router, H.json(ack), path: StandbyPath.ack, token: token).status == 200)
    }

    private static func ask(_ id: UUID = first, cancel: Bool = false) -> String {
        H.json(StandbyHandoverRequest(id: id, isCancelled: cancel))
    }

    @Test("Thân yêu cầu: chỉ `id` bắt buộc, lý do lạ vẫn đọc, `cancel` chỉ ghi khi rút")
    func body() {
        let id = Self.first.uuidString
        #expect(Self.ask() == "{\"id\":\"\(id)\",\"reason\":\"reclaim\"}")
        #expect(Self.ask(cancel: true).contains("\"cancel\":true"))
        let odd = NodeCoding.decode(
            StandbyHandoverRequest.self, from: "{\"id\":\"\(id)\",\"reason\":\"moi\",\"cancel\":\"x\"}")
        #expect(odd == StandbyHandoverRequest(id: Self.first, reason: .other))
        #expect(NodeCoding.decode(StandbyHandoverRequest.self, from: "{\"reason\":\"reclaim\"}") == nil)
    }

    @Test("Đường đúng: ghi nhận, không tự giao; gửi lại cùng mã không đổi gì; người trực giao thì bàn giao như thường")
    func accepted() async throws {
        let (router, token, _) = try await makeRouter()
        await setReady(true, router, token: token)
        #expect(await post(router, Self.ask(), token: token).status == 202)
        let pending = try #require(await router.hub.pendingHandoverRequest(now: F.t0))
        #expect(pending.id == Self.first && pending.reason == .reclaim && !pending.name.isEmpty)
        #expect(pending.receivedAt == F.t0)
        #expect(await router.hub.handoverStatus(now: F.t0) == .none)
        #expect(await post(router, Self.ask(), token: token, at: 5).status == 202)
        #expect(await router.hub.pendingHandoverRequest(now: F.t0 + 5) == pending)

        let term = router.hub.term + 1
        #expect(await router.hub.handOver(StandbyHandover(term: term, deadline: F.t0 + 20), now: F.t0 + 10))
        #expect(await post(router, Self.ask(), token: token, at: 11).status == 202)
        let busy = await post(router, Self.ask(Self.second), token: token, at: 11)
        #expect(busy.status == 409 && busy.error == "handover")
        let accept = H.json(StandbyAck(term: term, seq: 1, ready: true))
        #expect(await post(router, accept, path: StandbyPath.ack, token: token, at: 12).status == 200)
        #expect(await router.hub.handoverStatus(now: F.t0 + 12) == .accepted(term: term))
    }

    @Test("Chưa đủ bản sao 409; máy con thường 403; thân hỏng 400, quá trần 413")
    func rejected() async throws {
        let (router, token, other) = try await makeRouter()
        let early = await post(router, Self.ask(), token: token)
        #expect(early.status == 409 && early.error == "not-ready")
        await setReady(false, router, token: token)
        #expect(await post(router, Self.ask(), token: token).error == "not-ready")
        let stranger = await post(router, Self.ask(), token: other)
        #expect(stranger.status == 403 && stranger.error == "not-standby")
        #expect(await post(router, "{rác", token: token).status == 400)
        let huge = String(repeating: " ", count: NodeRouter.handoverRequestBodyLimit + 1)
        #expect(await post(router, huge, token: token).status == 413)
        #expect(await router.hub.pendingHandoverRequest(now: F.t0) == nil)
        // Đủ rồi thì cùng yêu cầu đó được nhận.
        await setReady(true, router, token: token)
        #expect(await post(router, Self.ask(), token: token).status == 202)
    }

    @Test("Để sau, hết 60 giây, rút lại: hỏi thăm biết kết quả, mã cũ không sống lại, mã mới xin lại được")
    func closed() async throws {
        let (router, token, _) = try await makeRouter()
        await setReady(true, router, token: token)
        #expect(await post(router, Self.ask(), token: token).status == 202)
        await router.hub.declineHandoverRequest(Self.first)
        #expect(await router.hub.pendingHandoverRequest(now: F.t0 + 1) == nil)
        for second in [2.0, 3] {
            #expect(await post(router, Self.ask(), token: token, at: second).error == "declined")
        }
        #expect(await post(router, Self.ask(Self.second), token: token, at: 10).status == 202)
        #expect(await router.hub.pendingHandoverRequest(now: F.t0 + 69) != nil)
        #expect(await router.hub.pendingHandoverRequest(now: F.t0 + 70) == nil)
        #expect(await post(router, Self.ask(Self.second), token: token, at: 71).error == "expired")

        #expect(await post(router, Self.ask(), token: token, at: 80).status == 202)
        #expect(await post(router, Self.ask(cancel: true), token: token, at: 81).status == 200)
        #expect(await router.hub.pendingHandoverRequest(now: F.t0 + 81) == nil)
        // Lượt hỏi thăm tới muộn sau khi rút.
        #expect(await post(router, Self.ask(), token: token, at: 82).error == "declined")

        // Đồng hồ máy chủ lùi một giờ: không giữ hộp hỏi thêm một giờ.
        #expect(await post(router, Self.ask(Self.second), token: token, at: 90).status == 202)
        #expect(await router.hub.pendingHandoverRequest(now: F.t0 - 3_600) == nil)
        // Bỏ vai dự phòng thì yêu cầu mất theo.
        await setReady(true, router, token: token)
        #expect(await post(router, Self.ask(), token: token, at: 100).status == 202)
        await router.hub.setStandby(nil)
        #expect(await router.hub.pendingHandoverRequest(now: F.t0 + 100) == nil)
    }

    @Test("Ý định: chờ đủ bản sao mới gửi, hỏi thăm mỗi 2 giây, bị từ chối thì dừng tới khi bấm gửi lại")
    func machine() throws {
        var reclaim = StandbyReclaim(id: Self.first)
        #expect(reclaim.tick(ready: false, uptime: 10) == nil && !reclaim.isAsking)
        #expect(reclaim.tick(ready: true, uptime: 11) == StandbyHandoverRequest(id: Self.first))
        #expect(reclaim.isAsking)
        #expect(reclaim.tick(ready: true, uptime: 20) == nil)  // Đang gửi.
        reclaim.answered(.notReady, id: Self.first, uptime: 20)
        #expect(reclaim.phase == .copying && !reclaim.isAsking)
        #expect(reclaim.tick(ready: true, uptime: 21) == nil)
        #expect(reclaim.tick(ready: true, uptime: 22) != nil)
        reclaim.answered(.accepted, id: Self.first, uptime: 22)
        #expect(reclaim.phase == .waiting)
        // Máy kia vừa sửa bài nên bản sao tạm thiếu: vẫn hỏi thăm; mất một lượt không đổi gì.
        #expect(reclaim.tick(ready: false, uptime: 24) != nil)
        reclaim.answered(.failed, id: Self.first, uptime: 24)
        #expect(reclaim.phase == .waiting)
        #expect(reclaim.tick(ready: true, uptime: 26) != nil)
        reclaim.answered(.refused, id: Self.first, uptime: 26)
        #expect(reclaim.phase == .refused && !reclaim.isAsking)
        #expect(reclaim.tick(ready: true, uptime: 100) == nil)
        reclaim.retry(id: Self.second)
        let again = reclaim.tick(ready: true, uptime: 100)
        #expect(again?.id == Self.second)
        reclaim.answered(.refused, id: Self.first, uptime: 101)  // Trả lời muộn của yêu cầu cũ.
        #expect(reclaim.phase == .copying)
        reclaim.answered(.unsupported, id: Self.second, uptime: 101)
        #expect(reclaim.phase == .unsupported)
        #expect(reclaim.tick(ready: true, uptime: 200) == nil)
    }

    @Test("Đọc trả lời HTTP")
    func answers() {
        func answer(_ status: Int?, _ error: String = "") -> StandbyReclaim.Answer {
            StandbyReclaim.Answer(status: status, body: "{\"error\":\"\(error)\"}")
        }
        #expect(answer(202) == .accepted && answer(403, "not-standby") == .notReady)
        #expect(answer(409, "not-ready") == .notReady && answer(409, "handover") == .failed)
        #expect(answer(409, "declined") == .refused && answer(409, "expired") == .refused)
        #expect(answer(404, "not-found") == .unsupported && answer(nil) == .failed && answer(503) == .failed)
        #expect(StandbyReclaim.Answer(status: 409, body: "rác") == .failed)
    }

    @Test("Dấu quay lại: dấu bản cũ không xin quyền; khác máy chủ hay quá một giờ thì bỏ ý định")
    func marker() throws {
        let old = "{\"at\":1800000000000,\"masterID\":\"\(F.masterID.uuidString)\",\"term\":3}"
        let plain = try #require(NodeCoding.decode(StandbyReturnMarker.self, from: old))
        #expect(plain.wantsControl == nil && NodeCoding.encodeLine(plain) == old)
        func resume(_ marker: StandbyReturnMarker?, _ masterID: UUID?, _ now: Date) -> StandbyReclaim? {
            StandbyReclaim(resuming: marker, masterID: masterID, now: now, id: Self.first)
        }
        #expect(resume(plain, F.masterID, F.t0) == nil && resume(nil, nil, F.t0) == nil)
        let wanted = StandbyReturnMarker(
            term: 3, masterID: F.masterID, masterName: nil, address: nil, at: F.t0, wantsControl: true)
        #expect(NodeCoding.decode(StandbyReturnMarker.self, from: H.json(wanted)) == wanted)
        #expect(resume(wanted, F.masterID, F.t0 + 60) == StandbyReclaim(id: Self.first))
        #expect(resume(wanted, Self.second, F.t0 + 60) == nil && resume(wanted, nil, F.t0 + 60) == nil)
        #expect(resume(wanted, F.masterID, F.t0 + 3_601) == nil)
    }

    @Test("Yêu cầu của máy con mang mã thiết bị")
    func clientRequest() throws {
        var harness = H()
        let ask = StandbyHandoverRequest(id: Self.first)
        #expect(harness.client.standbyHandoverRequest(ask) == nil)
        _ = harness.online()
        let request = try #require(harness.client.standbyHandoverRequest(ask))
        #expect(request.method == "POST" && request.path == "/node/standby/request-handover")
        #expect(request.body == Self.ask() && request.headers["Authorization"] == "Bearer " + H.token)
    }

    @Test("Câu chữ: giành quyền chỉ khi không nối được; hộp hỏi nói rõ hạn, khoá, ghi hình")
    func texts() throws {
        let zone = try #require(TimeZone(secondsFromGMT: 7 * 3_600))
        #expect(StandbyText.returnPrompt(standbyName: "Máy B", since: nil, timeZone: zone).seize == nil)
        let gone = StandbyText.returnPrompt(standbyName: "Máy B", since: nil, isReachable: false, timeZone: zone)
        #expect(gone.seize?.title == "Giành quyền ngay (không chờ máy kia)")
        #expect(gone.seize?.detail.contains("Máy B") == true && gone.reclaim.detail.contains("Máy B"))

        let line = StandbyText.handoverRequest(from: "Máy A", isRecording: false)
        #expect(line.title == "Máy A muốn lấy lại quyền điều khiển")
        #expect(StandbyText.handoverRequest(from: "Máy A", isRecording: true).detail.contains("ghi hình"))
        #expect(!line.detail.contains("ghi hình"))
        #expect(
            StandbyText.handoverRequestFootnote(secondsLeft: 41.2, isLocked: false).contains("sau 42 giây"))
        #expect(
            StandbyText.handoverRequestFootnote(secondsLeft: 47.5, isLocked: true)
                == "Đang khoá khi đang nhóm: giữ ⌥ rồi bấm “Giao quyền”. Yêu cầu tự hết sau 48 giây.")
    }

    @Test("Câu chữ theo mẫu TM.11n: mốc giờ khi giành quyền, còn bao nhiêu tệp, tên máy kia")
    func approvedTexts() throws {
        let zone = try #require(TimeZone(secondsFromGMT: 7 * 3_600))
        func prompt(_ since: Date?) -> StandbyText.ReturnPrompt {
            StandbyText.returnPrompt(standbyName: "Máy B", since: since, isReachable: false, timeZone: zone)
        }
        let start = StandbyText.time(F.t0, timeZone: zone)
        let detail = try #require(prompt(F.t0).seize?.detail)
        #expect(detail.hasSuffix("Những gì đã đổi ở máy kia từ \(start) sẽ không có ở máy này."))
        #expect(prompt(nil).seize?.detail.contains("từ lúc nhận điều khiển sẽ") == true)
        #expect(prompt(nil).reclaim.detail.hasPrefix("Máy này làm máy dự phòng của Máy B trước, chép đủ thư viện"))

        var facts = StandbyReplicaFacts(name: "Máy A", isConnected: true)
        func line(_ phase: StandbyReclaim.Phase, isStandby: Bool = true) -> [StandbyText.Span] {
            StandbyText.reclaimLine(phase, isStandby: isStandby, masterName: "Máy B", facts: facts)
        }
        func plain(_ spans: [StandbyText.Span]) -> String { spans.map(\.text).joined() }
        let start2 = "Đang chép bản sao để lấy lại quyền điều khiển"
        #expect(plain(line(.copying)) == start2 + ". Chép xong Hệ thống tự gửi yêu cầu.")
        facts.library = StandbyAck.Library(have: 62, need: 100, bytesLeft: 0)
        #expect(plain(line(.copying)) == start2 + ", còn 38 tệp. Chép xong Hệ thống tự gửi yêu cầu.")
        facts.library?.bytesLeft = 2_600_000_000
        #expect(line(.copying).filter(\.isStrong).map(\.text) == ["38 tệp · 2,6 GB"])
        #expect(plain(line(.copying, isStandby: false)).contains("Đang chờ máy kia nhận máy này"))
        #expect(plain(line(.waiting)) == "Đã gửi yêu cầu. Chờ người trực ở Máy B bấm “Giao quyền”.")
        #expect(
            plain(line(.refused))
                == "Máy B chưa giao quyền và vẫn đang điều khiển. Bạn gửi lại khi bên đó sẵn sàng.")
        #expect(plain(line(.unsupported)).contains("Chuyển sang máy dự phòng"))
    }
}
