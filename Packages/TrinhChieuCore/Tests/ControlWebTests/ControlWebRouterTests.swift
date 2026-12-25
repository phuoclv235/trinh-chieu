import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import ControlWeb

/// Ghi lại các hành động đã chạy.
actor PerformLog {
    var actions: [ControlAction] = []
    var result = RemoteActionResult.applied

    func record(_ action: ControlAction) -> RemoteActionResult {
        actions.append(action)
        return result
    }

    func setResult(_ value: RemoteActionResult) {
        result = value
    }
}

@Suite("Giai đoạn 5 X2: bảng đường remote")
struct ControlWebRouterTests {
    let clock = FakeClock()
    let random = FakeRandom()
    let log = PerformLog()
    static let host = "192.168.1.20:8717"
    let peer = RemotePeer(address: "192.168.1.50", localAddresses: ["192.168.1.20"], hostName: "may-chieu")

    func makeRouter(assets: RemoteAssets = .missing) -> ControlWebRouter {
        let clock = clock
        let random = random
        let log = log
        let registry = PairingRegistry(now: { clock.now }, randomBytes: { random.bytes($0) })
        let hub = RemoteHub(now: { clock.now })
        return ControlWebRouter(
            registry: registry, hub: hub, assets: assets, now: { clock.now },
            perform: { action, _ in await log.record(action) }
        )
    }

    func request(
        _ method: String, _ target: String, body: String = "", token: String? = nil, origin: String? = nil,
        host: String = ControlWebRouterTests.host
    ) -> HTTPRequest {
        var headers = ["host": host]
        if method == "POST" {
            headers["origin"] = origin ?? "http://" + host
        }
        if let token {
            headers["authorization"] = "Bearer " + token
        }
        let pieces = target.split(separator: "?", maxSplits: 1)
        var query: [String: String] = [:]
        if pieces.count == 2 {
            for pair in pieces[1].split(separator: "&") {
                let keyValue = pair.split(separator: "=", maxSplits: 1)
                query[String(keyValue[0])] = keyValue.count == 2 ? String(keyValue[1]) : ""
            }
        }
        return HTTPRequest(
            method: method, path: String(pieces[0]), query: query, headers: headers, body: Array(body.utf8))
    }

    func json(_ response: RemoteResponse) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any] ?? [:]
    }

    /// Ghép một thiết bị, trả mã thiết bị.
    func pairDevice(_ router: ControlWebRouter, role: RemoteRole = .advance) async -> String {
        let code = await router.registry.openCode()
        let response = await router.respond(
            to: request("POST", "/remote/pair", body: "{\"code\":\"\(code.code)\",\"name\":\"iPhone GIA\"}"), from: peer
        )
        let token = json(response)["token"] as? String ?? ""
        if role != .advance, let id = json(response)["deviceID"] as? String {
            await router.setRole(role, deviceID: id)
        }
        return token
    }

    @Test("Ghép qua POST /remote/pair: 200 kèm mã thiết bị; mã sai 403")
    func pair() async {
        let router = makeRouter()
        let token = await pairDevice(router)
        #expect(token.count == 64)
        let wrong = await router.respond(to: request("POST", "/remote/pair", body: "{\"code\":\"999999\"}"), from: peer)
        #expect(wrong.status == 403)
    }

    @Test("Máy gọi ngoài mạng nội bộ 403; Host lạ 421; Origin lạ 403")
    func guards() async {
        let router = makeRouter()
        let outside = RemotePeer(address: "8.8.8.8", localAddresses: ["192.168.1.20"])
        #expect(await router.respond(to: request("GET", "/remote/"), from: outside).status == 403)
        #expect(
            await router.respond(to: request("GET", "/remote/", host: "evil.example:8717"), from: peer).status == 421)
        let post = request("POST", "/remote/pair", body: "{\"code\":\"1\"}", origin: "http://evil.example")
        #expect(await router.respond(to: post, from: peer).status == 403)
    }

    @Test("Quyền Chỉ sang trang: next chạy, clearAll 403; hành động ngoài danh sách cho phép 403 với mọi quyền")
    func permissions() async {
        let router = makeRouter()
        let token = await pairDevice(router)
        let next = await router.respond(
            to: request("POST", "/remote/do", body: "{\"seq\":1,\"action\":{\"type\":\"next\"}}", token: token),
            from: peer)
        #expect(next.status == 200 && json(next)["result"] as? String == "applied")
        let clear = await router.respond(
            to: request("POST", "/remote/do", body: "{\"seq\":2,\"action\":{\"type\":\"clearAll\"}}", token: token),
            from: peer)
        #expect(clear.status == 403)
        let full = await pairDevice(router, role: .operator)
        let lock = await router.respond(
            to: request("POST", "/remote/do", body: "{\"seq\":1,\"action\":{\"type\":\"toggleLock\"}}", token: full),
            from: peer)
        #expect(lock.status == 403)
        #expect(await log.actions == [.next])
    }

    @Test("seq lặp không chạy hai lần; seq cũ trả stale kèm lastSeq")
    func dedup() async {
        let router = makeRouter()
        let token = await pairDevice(router)
        let body = "{\"seq\":7,\"action\":{\"type\":\"next\"}}"
        for _ in 0..<3 {
            let response = await router.respond(to: request("POST", "/remote/do", body: body, token: token), from: peer)
            #expect(response.status == 200)
        }
        #expect(await log.actions.count == 1)
        let old = await router.respond(
            to: request("POST", "/remote/do", body: "{\"seq\":3,\"action\":{\"type\":\"next\"}}", token: token),
            from: peer)
        #expect(json(old)["reason"] as? String == "stale")
        #expect(json(old)["lastSeq"] as? Int == 7)
    }

    @Test("Kết quả bị bỏ qua (Khoá) đi nguyên về trang")
    func ignoredResult() async {
        let router = makeRouter()
        await log.setResult(.ignored("locked"))
        let token = await pairDevice(router)
        let response = await router.respond(
            to: request("POST", "/remote/do", body: "{\"seq\":1,\"action\":{\"type\":\"next\"}}", token: token),
            from: peer)
        #expect(json(response)["result"] as? String == "ignored")
        #expect(json(response)["reason"] as? String == "locked")
    }

    @Test("Thân rác, hành động lạ, không mã thiết bị: mã lỗi, không ném")
    func garbage() async {
        let router = makeRouter()
        let token = await pairDevice(router)
        let bodies = [
            "", "{", "null", "{\"seq\":1}", "{\"seq\":0,\"action\":{\"type\":\"next\"}}",
            "{\"seq\":1,\"action\":{\"type\":\"formatDisk\"}}", "{\"seq\":\"x\",\"action\":{\"type\":\"next\"}}",
            String(repeating: "[", count: 3_000),
        ]
        for body in bodies {
            let response = await router.respond(to: request("POST", "/remote/do", body: body, token: token), from: peer)
            #expect(response.status == 400, "thân \(body.prefix(20))")
        }
        let noToken = await router.respond(
            to: request("POST", "/remote/do", body: "{\"seq\":1,\"action\":{\"type\":\"next\"}}"), from: peer)
        #expect(noToken.status == 401)
        #expect(await log.actions.isEmpty)
    }

    @Test("Trang chưa có trong gói: 503; có thì 200 kèm tiêu đề an toàn; đường lạ 404, sai phương thức 405")
    func assets() async {
        let missing = makeRouter()
        #expect(await missing.respond(to: request("GET", "/remote/"), from: peer).status == 503)
        let router = makeRouter(assets: RemoteAssets(index: Data("<p>".utf8), script: Data(), style: Data()))
        guard case .full(200, let headers, _) = await router.respond(to: request("GET", "/remote/"), from: peer) else {
            Issue.record("phải trả trang")
            return
        }
        #expect(headers["Cache-Control"] == "no-store")
        #expect(headers["Content-Security-Policy"] == "default-src 'self'")
        #expect(await router.respond(to: request("GET", "/remote/../etc/passwd"), from: peer).status == 404)
        #expect(await router.respond(to: request("GET", "/remote/do"), from: peer).status == 405)
    }

    @Test("Luồng sự kiện: mã đúng mở luồng, bắt đầu bằng resync; gỡ thiết bị thì nhận revoked rồi đóng")
    func events() async {
        let router = makeRouter()
        let token = await pairDevice(router)
        #expect(await router.respond(to: request("GET", "/remote/events?t=GIA"), from: peer).status == 401)
        guard
            case .eventStream(_, let subscription) = await router.respond(
                to: request("GET", "/remote/events?t=" + token), from: peer)
        else {
            Issue.record("phải mở luồng")
            return
        }
        var stream = await router.hub.messages(subscription).makeAsyncIterator()
        #expect(await stream.next()?.event == "resync")
        await router.revoke(deviceID: subscription.deviceID)
        #expect(await stream.next()?.event == "revoked")
        #expect(await stream.next() == nil)
        let state = await router.respond(to: request("GET", "/remote/state", token: token), from: peer)
        #expect(state.status == 401)
    }

    @Test("Danh sách đã ghép chưa nạp được: mã lạ nhận 503 chờ, không 401 (D10); tắt remote đóng mọi luồng (D4)")
    func credentialsPendingAndCloseAll() async {
        let router = makeRouter()
        let token = await pairDevice(router)
        await router.setCredentialsPending(true)
        let pending = await router.respond(to: request("GET", "/remote/state", token: "GIA"), from: peer)
        #expect(pending.status == 503)
        #expect(await router.respond(to: request("GET", "/remote/events?t=GIA"), from: peer).status == 503)
        await router.setCredentialsPending(false)
        guard
            case .eventStream(_, let subscription) = await router.respond(
                to: request("GET", "/remote/events?t=" + token), from: peer)
        else {
            Issue.record("phải mở luồng")
            return
        }
        var stream = await router.hub.messages(subscription).makeAsyncIterator()
        #expect(await stream.next()?.event == "resync")
        await router.hub.closeAll()
        #expect(await stream.next()?.event == "closed")
        #expect(await stream.next() == nil)
    }
}

@Suite("Giai đoạn 5 X2: trạng thái đẩy về remote")
struct RemoteStateTests {
    let input = RemoteStateInput(
        itemID: UUID(uuidString: "00000000-0000-0000-0000-000000000001"), itemTitle: "Thánh ca 1",
        slideIndex: 2, slideCount: 6, slideText: String(repeating: "Chúa ", count: 100), nextText: "Hallelujah",
        layers: [.slide: "Thánh ca 1", .background: "Nền xanh"], frozen: false, locked: true, rehearsal: false,
        audio: RemoteAudio(name: "Nhạc dạo", paused: true), warnings: 2)

    @Test("Chỉ sang trang chỉ nhận trang và ba cờ; chữ cắt 300 ký tự")
    func advanceRole() {
        let payload = RemoteStateBuilder.state(
            input, role: .advance, rev: 1, serverTime: Date(timeIntervalSince1970: 0))
        #expect(payload.layers == nil && payload.audio == nil && payload.itemID == nil && payload.warnings == nil)
        #expect(payload.locked && payload.slideIndex == 2)
        #expect(payload.slideText?.count == RemoteStateBuilder.slideTextLength)
        #expect(RemoteStateBuilder.content(RemoteContentInput(), role: .advance, rev: 1) == nil)
    }

    @Test("Điều khiển đầy đủ nhận lớp, âm thanh; JSON khoá xếp theo chữ cái, một dòng")
    func operatorRole() {
        let payload = RemoteStateBuilder.state(
            input, role: .operator, rev: 1, serverTime: Date(timeIntervalSince1970: 0))
        #expect(payload.layers?["background"] == "Nền xanh")
        let text = RemoteStateBuilder.json(payload)
        #expect(!text.contains("\n"))
        #expect(text.hasPrefix("{\"activeQuickSlots\""))
    }

    @Test("Hub chỉ phát state khi gói của quyền đó đổi")
    func hubDedup() async {
        let hub = RemoteHub()
        let device = RemoteDevice(
            id: "d1", token: String(repeating: "ab", count: 32), name: "GIA", role: .advance, pairedAt: Date(),
            lastSeen: Date())
        guard let subscription = await hub.subscribe(device: device, lastEventID: nil) else {
            Issue.record("phải nối được")
            return
        }
        var stream = await hub.messages(subscription).makeAsyncIterator()
        #expect(await stream.next()?.event == "resync")
        await hub.update(input)
        var changedAudio = input
        changedAudio.audio = RemoteAudio(name: "Khác", paused: false)
        // Quyền Chỉ sang trang không thấy âm thanh nên không nhận sự kiện mới.
        await hub.update(changedAudio)
        var nextSlide = changedAudio
        nextSlide.slideIndex = 3
        await hub.update(nextSlide)
        let first = await stream.next()
        let second = await stream.next()
        #expect(first?.event == "state" && second?.event == "state")
        #expect(second?.data.contains("\"slideIndex\":3") == true)
        await hub.unsubscribe(subscription)
        #expect(await stream.next() == nil)
    }
}

@Suite("Trang điều khiển từ xa tiếng Anh (TQ.1)")
struct RemoteAssetsLanguageTests {
    @Test("en đặt <html lang=\"en\">; vi và mã lạ giữ nguyên trang")
    func localizedSetsLanguage() {
        let page = RemoteAssets(
            index: Data("<!doctype html>\n<html lang=\"vi\">\n<head>".utf8), script: nil, style: nil)
        let english = String(decoding: page.localized("en").index ?? Data(), as: UTF8.self)
        #expect(english.contains("<html lang=\"en\">"))
        #expect(page.localized("vi") == page)
        #expect(page.localized("fr") == page)
        #expect(RemoteAssets.missing.localized("en") == .missing)
    }

    @Test("Trang đóng gói có thẻ lang=\"vi\" để đổi được")
    func bundledPageHasLanguageTag() {
        let index = String(decoding: RemoteAssets.bundled.index ?? Data(), as: UTF8.self)
        #expect(index.contains("<html lang=\"vi\">"))
        let script = String(decoding: RemoteAssets.bundled.script ?? Data(), as: UTF8.self)
        #expect(script.contains("translatePage()"))
    }
}
