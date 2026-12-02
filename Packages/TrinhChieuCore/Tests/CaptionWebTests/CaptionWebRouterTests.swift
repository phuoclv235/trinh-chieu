import Foundation
import Testing

@testable import CaptionWeb

@Suite("TP.7: bảng đường và trang điện thoại")
struct CaptionWebRouterTests {
    static func router() -> (CaptionWebRouter, CaptionBroadcastHub) {
        let hub = CaptionBroadcastHub(clock: TestClock())
        return (CaptionWebRouter(hub: hub), hub)
    }

    static func get(_ path: String, query: [String: String] = [:], headers: [String: String] = [:]) -> HTTPRequest {
        HTTPRequest(method: "GET", path: path, query: query, headers: headers)
    }

    @Test("Ba tệp trang, healthz; tiêu đề an toàn trên mọi trả lời")
    func staticRoutes() async {
        let (router, _) = Self.router()
        for (path, type) in [("/", "text/html"), ("/app.js", "text/javascript"), ("/app.css", "text/css")] {
            let response = await router.respond(to: Self.get(path))
            #expect(response.status == 200, "\(path)")
            #expect(response.headers["Content-Type"]?.hasPrefix(type) == true)
            #expect(response.headers["ETag"] != nil)
        }
        let health = await router.respond(to: Self.get("/healthz"))
        #expect(health == .full(status: 200, headers: health.headers, body: Data("ok".utf8)))
        for path in ["/", "/healthz", "/state", "/events", "/khong-co"] {
            let response = await router.respond(to: Self.get(path))
            #expect(response.headers["Content-Security-Policy"] == "default-src 'self'")
            #expect(response.headers["X-Content-Type-Options"] == "nosniff")
            #expect(response.headers["Referrer-Policy"] == "no-referrer")
        }
    }

    @Test("ETag khớp thì 304 không thân; HEAD trả tiêu đề, độ dài, không thân")
    func etagAndHead() async throws {
        let (router, _) = Self.router()
        let first = await router.respond(to: Self.get("/app.js"))
        let etag = try #require(first.headers["ETag"])
        let again = await router.respond(to: Self.get("/app.js", headers: ["if-none-match": etag]))
        #expect(again.status == 304)
        guard case .full(_, _, let body) = again else {
            Issue.record("không phải trả trọn")
            return
        }
        #expect(body.isEmpty)
        let head = await router.respond(to: HTTPRequest(method: "HEAD", path: "/"))
        guard case .full(let status, let headers, let headBody) = head, case .full(_, _, let full) = first else {
            Issue.record("không phải trả trọn")
            return
        }
        #expect(status == 200 && headBody.isEmpty)
        #expect(headers["Content-Length"] == String(PhoneAssets.bundled.index?.data.count ?? -1))
        #expect(!full.isEmpty)
    }

    @Test("HEAD /events chỉ trả tiêu đề, không mở luồng")
    func headEventsDoesNotStream() async {
        let (router, _) = Self.router()
        let head = await router.respond(to: HTTPRequest(method: "HEAD", path: "/events", query: ["lang": "vi"]))
        guard case .full(let status, let headers, let body) = head else {
            Issue.record("HEAD không được mở luồng")
            return
        }
        #expect(status == 200 && body.isEmpty)
        #expect(headers["Content-Type"]?.hasPrefix("text/event-stream") == true)
    }

    @Test("Phương thức khác GET, HEAD: 405 kèm Allow")
    func methodNotAllowed() async {
        let (router, _) = Self.router()
        for method in ["POST", "PUT", "DELETE", "OPTIONS", "PATCH", "CONNECT", "XYZ"] {
            let response = await router.respond(to: HTTPRequest(method: method, path: "/state"))
            #expect(response.status == 405)
            #expect(response.headers["Allow"] == "GET, HEAD")
        }
    }

    @Test("/state trả JSON trạng thái và dòng cuối, không lưu đệm; lang sai thì 400")
    func stateEndpoint() async throws {
        let (router, hub) = Self.router()
        await hub.setStatus(.live)
        await hub.update(frame: frame(vi: [line(1, "Vì Đức Chúa Trời yêu thương thế gian")]))
        let response = await router.respond(to: Self.get("/state", query: ["lang": "vi"]))
        guard case .full(200, let headers, let body) = response else {
            Issue.record("sai trả lời \(response)")
            return
        }
        #expect(headers["Cache-Control"] == "no-store")
        let snapshot = try JSONDecoder().decode(WebSnapshot.self, from: body)
        #expect(snapshot.state == .live && snapshot.lines.map(\.text) == ["Vì Đức Chúa Trời yêu thương thế gian"])
        let bad = await router.respond(to: Self.get("/state", query: ["lang": "fr"]))
        #expect(bad.status == 400)
    }

    @Test("/events mở luồng với ngôn ngữ và Last-Event-ID; mặc định tiếng Việt")
    func eventsEndpoint() async {
        let (router, _) = Self.router()
        let response = await router.respond(
            to: Self.get("/events", query: ["lang": "src"], headers: ["last-event-id": "17"]))
        guard case .eventStream(let headers, let language, let lastEventID) = response else {
            Issue.record("không mở luồng")
            return
        }
        #expect(language == .source && lastEventID == 17)
        #expect(headers["Content-Type"] == "text/event-stream; charset=utf-8")
        #expect(headers["Cache-Control"] == "no-store")
        let plain = await router.respond(to: Self.get("/events", headers: ["last-event-id": "abc"]))
        #expect(plain == .eventStream(headers: plain.headers, language: .vietnamese, lastEventID: nil))
    }

    @Test("Đông người: 503 kèm Retry-After; dòng trạng thái HTTP đúng định dạng")
    func busyAndHead() {
        let busy = CaptionWebRouter.busy
        #expect(busy.status == 503 && busy.headers["Retry-After"] == "60")
        let head = CaptionWebRouter.head(status: 503, headers: ["X-A": "1"], contentLength: 3)
        let text = String(decoding: head, as: UTF8.self)
        #expect(text == "HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\nContent-Length: 3\r\nX-A: 1\r\n\r\n")
        #expect(CaptionWebRouter.rejected(431).status == 431)
    }

    @Test("Thiếu tệp trang: đường đó trả 503, máy chủ vẫn chạy")
    func missingAssets() async {
        let hub = CaptionBroadcastHub(clock: TestClock())
        let router = CaptionWebRouter(hub: hub, assets: PhoneAssets(index: nil, script: nil, style: nil))
        #expect(await router.respond(to: Self.get("/")).status == 503)
        #expect(await router.respond(to: Self.get("/healthz")).status == 200)
    }
}

@Suite("TP.7: ba tệp của trang điện thoại")
struct PhoneAssetsTests {
    static func text(_ asset: PhoneAssets.Asset?) -> String {
        asset.map { String(decoding: $0.data, as: UTF8.self) } ?? ""
    }

    @Test("Có đủ ba tệp, tổng dưới 60 KB")
    func present() throws {
        let assets = PhoneAssets.bundled
        let sizes = [assets.index, assets.script, assets.style].map { $0?.data.count ?? 0 }
        #expect(sizes.allSatisfy { $0 > 0 })
        #expect(sizes.reduce(0, +) < 60_000)
    }

    @Test("Không tải gì từ ngoài, không mã nội tuyến, không innerHTML")
    func selfContained() {
        let assets = PhoneAssets.bundled
        let html = Self.text(assets.index)
        let script = Self.text(assets.script)
        let style = Self.text(assets.style)
        // Không gian tên SVG chỉ là định danh, trình duyệt không tải.
        let allowed = "http://www.w3.org/2000/svg"
        for source in [html, script, style] {
            let cleaned = source.replacingOccurrences(of: allowed, with: "")
            #expect(!cleaned.contains("http://") && !cleaned.contains("https://"))
            #expect(!cleaned.contains("@import"))
        }
        #expect(!script.contains("innerHTML") && !script.contains("insertAdjacentHTML") && !script.contains("eval("))
        // Không có thuộc tính xử lý sự kiện nội tuyến (onclick=, onload=...).
        #expect(html.range(of: #"\son[a-z]+\s*="#, options: .regularExpression) == nil)
        // Mỗi thẻ <script> đều có src (không mã nội tuyến), và không có thẻ <style> nội tuyến.
        let scripts = html.components(separatedBy: "<script").dropFirst()
        #expect(!scripts.isEmpty)
        #expect(scripts.allSatisfy { $0.hasPrefix(" src=") })
        #expect(!html.contains("<style") && !html.contains("style=\""))
    }

    @Test("Trang giữ lời văn và năm trạng thái của mẫu đã duyệt")
    func approvedCopy() {
        let page = Self.text(PhoneAssets.bundled.index) + Self.text(PhoneAssets.bundled.script)
        for copy in [
            "Tiếng Việt", "English", "Lời gốc", "Chưa bắt đầu", "Buổi nhóm chưa bắt đầu", "Trực tiếp", "Tạm dừng",
            "Mất kết nối", "Về dòng mới nhất", "Phụ đề dịch tự động, có thể chưa chính xác.",
        ] {
            #expect(page.contains(copy), "\(copy)")
        }
    }
}

@Suite("TP.7: địa chỉ cho mã QR")
struct JoinInfoTests {
    @Test("Ưu tiên 192.168, rồi 10, rồi 172.16 đến 31; bỏ 169.254, loopback, IPv6, chuỗi sai")
    func picksPrivateAddress() {
        #expect(JoinInfo.bestAddress(["127.0.0.1", "10.0.0.5", "192.168.1.20"]) == "192.168.1.20")
        #expect(JoinInfo.bestAddress(["169.254.3.4", "172.20.1.1", "10.1.1.1"]) == "10.1.1.1")
        #expect(JoinInfo.bestAddress(["172.32.0.1", "172.31.255.1"]) == "172.31.255.1")
        #expect(JoinInfo.bestAddress(["fe80::1", "::1", "169.254.1.1", "127.0.0.1"]) == nil)
        #expect(JoinInfo.bestAddress(["1.2.3", "256.1.1.1", "+1.2.3.4", "a.b.c.d", "01234.1.1.1"]) == nil)
        #expect(JoinInfo.bestAddress(["203.0.113.9"]) == "203.0.113.9")
        #expect(JoinInfo.bestAddress(["192.168.1.3", "192.168.1.2"]) == "192.168.1.3")
    }

    @Test("URL có cổng; cổng sai thì nil; cổng mặc định 8717 đến 8726")
    func joinURL() {
        let url = JoinInfo.url(addresses: ["192.168.1.20"], port: 8_717)
        #expect(url?.absoluteString == "http://192.168.1.20:8717/")
        #expect(JoinInfo.url(addresses: ["192.168.1.20"], port: 0) == nil)
        #expect(ConnectionPolicy.standard.ports == 8_717...8_726)
        #expect(ConnectionPolicy.standard.maxConnectionsPerAddress == 8)
    }
}
