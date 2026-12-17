import Foundation
import LocalWeb
import Testing

@testable import AudienceWeb

/// Cài đặt đổi được trong test.
final class SettingsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = AudienceSettings(enabled: true)

    var settings: AudienceSettings {
        get {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        set {
            lock.lock()
            value = newValue
            lock.unlock()
        }
    }
}

@Suite("TI.1: bảng đường trang hội chúng")
struct AudienceRouterTests {
    static func router() -> (AudienceRouter, AudienceHub, SettingsBox) {
        let hub = AudienceHub()
        let box = SettingsBox()
        return (AudienceRouter(hub: hub, settings: { box.settings }), hub, box)
    }

    static func get(_ path: String, method: String = "GET", headers: [String: String] = [:]) -> HTTPRequest {
        HTTPRequest(method: method, path: path, headers: headers)
    }

    static func respond(_ router: AudienceRouter, _ request: HTTPRequest) async -> AudienceResponse {
        await router.respond(to: request, peerAddress: "192.168.1.20")
    }

    @Test("Ba tệp trang có ETag, no-cache; ETag khớp thì 304")
    func assets() async throws {
        let (router, _, _) = Self.router()
        let files = [("/live/", "text/html"), ("/live/app.js", "text/javascript"), ("/live/app.css", "text/css")]
        for (path, type) in files {
            let response = await Self.respond(router, Self.get(path))
            #expect(response.status == 200, "\(path)")
            #expect(response.headers["Content-Type"]?.hasPrefix(type) == true)
            #expect(response.headers["Cache-Control"] == "no-cache")
            let etag = try #require(response.headers["ETag"])
            let again = await Self.respond(router, Self.get(path, headers: ["if-none-match": etag]))
            #expect(again.status == 304)
            #expect(again.body.isEmpty)
        }
        let redirect = await Self.respond(router, Self.get("/live"))
        #expect(redirect.status == 301)
        #expect(redirect.headers["Location"] == "/live/")
    }

    @Test("/live/state trả JSON, If-None-Match trùng revision thì 304")
    func state() async throws {
        let (router, hub, _) = Self.router()
        await hub.publish(song(4, "Lời"))
        let response = await Self.respond(router, Self.get("/live/state"))
        #expect(response.status == 200)
        #expect(response.headers["Content-Type"]?.hasPrefix("application/json") == true)
        let decoded = try JSONDecoder().decode(AudienceState.self, from: response.body)
        #expect(decoded == song(4, "Lời"))
        #expect(response.headers["ETag"] == "\"r4\"")
        let cached = await Self.respond(router, Self.get("/live/state", headers: ["if-none-match": "\"r4\""]))
        #expect(cached.status == 304)
    }

    @Test("/live/events mở luồng với Last-Event-ID; HEAD trả 200 không mở luồng")
    func events() async {
        let (router, hub, _) = Self.router()
        let response = await Self.respond(router, Self.get("/live/events", headers: ["last-event-id": "7"]))
        guard case .eventStream(let headers, let lastEventID) = response else {
            Issue.record("không phải luồng")
            return
        }
        #expect(lastEventID == 7)
        #expect(headers["Content-Type"]?.hasPrefix("text/event-stream") == true)
        let head = await Self.respond(router, Self.get("/live/events", method: "HEAD"))
        #expect(head.status == 200)
        #expect(head.body.isEmpty)
        #expect(await hub.viewerCount == 0)
    }

    @Test("Trang tắt: mọi đường 404; phương thức khác 405; đường lạ 404")
    func disabledAndMethods() async {
        let (router, _, box) = Self.router()
        let post = await Self.respond(router, Self.get("/live/state", method: "POST"))
        #expect(post.status == 405)
        #expect(post.headers["Allow"] == "GET, HEAD")
        let getMessages = await Self.respond(router, Self.get("/live/messages"))
        #expect(getMessages.status == 405)
        #expect(getMessages.headers["Allow"] == "POST")
        for path in ["/live/x", "/live/../app.js", "/live/%2e%2e/", "/live//", "/live/APP.JS", "/live/app.js/"] {
            #expect(await Self.respond(router, Self.get(path)).status == 404, "\(path)")
        }
        box.settings.enabled = false
        for path in ["/live/", "/live/app.js", "/live/state", "/live/events", "/live"] {
            #expect(await Self.respond(router, Self.get(path)).status == 404, "\(path)")
        }
        #expect(await Self.respond(router, Self.get("/live/", method: "POST")).status == 404)
    }

    @Test("Tiêu đề bảo mật có trên mọi trả lời")
    func securityHeaders() async {
        let (router, _, box) = Self.router()
        var responses: [AudienceResponse] = [AudienceRouter.busy, AudienceRouter.rejected(400)]
        for path in ["/live/", "/live/app.js", "/live/state", "/live/events", "/live/khong", "/live"] {
            responses.append(await Self.respond(router, Self.get(path)))
            responses.append(await Self.respond(router, Self.get(path, method: "HEAD")))
            responses.append(await Self.respond(router, Self.get(path, method: "DELETE")))
        }
        box.settings.enabled = false
        responses.append(await Self.respond(router, Self.get("/live/")))
        for response in responses {
            for (key, value) in AudienceRouter.securityHeaders {
                #expect(response.headers[key] == value, "\(key) thiếu ở \(response.status)")
            }
        }
    }

    @Test("handles chỉ nhận /live và /live/...")
    func handles() {
        #expect(AudienceRouter.handles("/live"))
        #expect(AudienceRouter.handles("/live/state"))
        #expect(!AudienceRouter.handles("/lively"))
        #expect(!AudienceRouter.handles("/"))
    }

    @Test("Yêu cầu hỏng từ bộ đọc: 400, 431, không sập")
    func malformed() async {
        let samples: [String] = [
            "GET /live/" + String(repeating: "a", count: 3_000) + " HTTP/1.1\r\n\r\n",
            "GET /live/\u{1}\u{2} HTTP/1.1\r\nHost: x\r\n\r\n",
            "GET /live/state HTTP/2.0\r\n\r\n",
            "GET /live/../../etc/passwd HTTP/1.1\r\nHost: x\r\n\r\n",
            "BLAH\r\n\r\n",
        ]
        let (router, _, _) = Self.router()
        for sample in samples {
            var parser = HTTPRequestParser()
            switch parser.feed(Array(sample.utf8)) {
            case .request(let request):
                let response = await Self.respond(router, request)
                #expect([400, 404].contains(response.status), "\(sample.prefix(40))")
            case .reject(let status):
                let response = AudienceRouter.rejected(status)
                #expect([400, 431, 505].contains(response.status))
            case .needMore:
                Issue.record("bộ đọc chưa kết luận: \(sample.prefix(40))")
            }
        }
    }

    @Test("Trang không dùng innerHTML, eval, địa chỉ ngoài")
    func pageIsSafe() throws {
        let assets = AudienceAssets.bundled
        let script = try #require(assets.script)
        let index = try #require(assets.index)
        let style = try #require(assets.style)
        let js = String(decoding: script.data, as: UTF8.self)
        for banned in ["innerHTML", "outerHTML", "eval(", "new Function", "document.write", "http://", "https://"] {
            #expect(!js.contains(banned), "app.js chứa \(banned)")
        }
        for text in [String(decoding: index.data, as: UTF8.self), String(decoding: style.data, as: UTF8.self)] {
            #expect(!text.contains("http://"))
            #expect(!text.contains("https://"))
            #expect(!text.contains("<script>"), "không mã nội tuyến")
        }
    }
}
