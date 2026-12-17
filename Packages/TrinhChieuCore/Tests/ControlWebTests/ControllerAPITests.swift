import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import ControlWeb

/// N11.2b: đường `/api/v1/…` cho Bộ điều khiển (Companion, kịch bản).
@Suite("Bộ điều khiển: /api/v1")
struct ControllerAPITests {
    let base = ControlWebRouterTests()

    func apiRequest(_ method: String, _ path: String, body: String = "", token: String?, origin: String? = nil)
        -> HTTPRequest
    {
        var headers = ["host": ControlWebRouterTests.host]
        if let token { headers["authorization"] = "Bearer " + token }
        if let origin { headers["origin"] = origin }
        return HTTPRequest(method: method, path: path, query: [:], headers: headers, body: Array(body.utf8))
    }

    func controllerToken(_ router: ControlWebRouter) async throws -> String {
        let device = try #require(await router.registry.createController(name: "Companion"))
        #expect(device.kind == .controller)
        #expect(device.role == .operator)
        return device.token
    }

    @Test("Không cần seq, không cần Origin; mã sai 401; thân rác 400; hành động không an toàn 403")
    func doAction() async throws {
        let router = base.makeRouter()
        let token = try await controllerToken(router)
        let ok = await router.respond(
            to: apiRequest("POST", "/api/v1/do", body: #"{"action":{"type":"clearAll"}}"#, token: token),
            from: base.peer)
        #expect(ok.status == 200)
        #expect(base.json(ok)["result"] as? String == "applied")
        let wrong = await router.respond(
            to: apiRequest(
                "POST", "/api/v1/do", body: #"{"action":{"type":"next"}}"#, token: String(repeating: "a", count: 64)),
            from: base.peer)
        #expect(wrong.status == 401)
        let junk = await router.respond(
            to: apiRequest("POST", "/api/v1/do", body: "rác", token: token), from: base.peer)
        #expect(junk.status == 400)
        let lock = await router.respond(
            to: apiRequest("POST", "/api/v1/do", body: #"{"action":{"type":"toggleLock"}}"#, token: token),
            from: base.peer)
        #expect(lock.status == 403)
        let evil = await router.respond(
            to: apiRequest(
                "POST", "/api/v1/do", body: #"{"action":{"type":"next"}}"#, token: token, origin: "http://evil.example"),
            from: base.peer)
        #expect(evil.status == 403)
        #expect(await base.log.actions == [.clearAll])
    }

    @Test("Chống dội 150 ms cho cùng hành động; hành động khác vẫn chạy; sau 150 ms chạy lại")
    func debounce() async throws {
        let router = base.makeRouter()
        let token = try await controllerToken(router)
        func send(_ type: String) async -> RemoteResponse {
            await router.respond(
                to: apiRequest("POST", "/api/v1/do", body: "{\"action\":{\"type\":\"\(type)\"}}", token: token),
                from: base.peer)
        }
        _ = await send("next")
        let bounced = await send("next")
        #expect(base.json(bounced)["reason"] as? String == "debounced")
        _ = await send("previous")
        base.clock.advance(0.2)
        _ = await send("next")
        #expect(await base.log.actions == [.next, .previous, .next])
    }

    @Test("Trần 30 lần mỗi giây mỗi thiết bị")
    func rate() async throws {
        let router = base.makeRouter()
        let token = try await controllerToken(router)
        var limited = 0
        for index in 0..<40 {
            let response = await router.respond(
                to: apiRequest(
                    "POST", "/api/v1/do", body: "{\"action\":{\"type\":\"goToSlide\",\"index\":\(index)}}", token: token
                ),
                from: base.peer)
            if response.status == 429 { limited += 1 }
        }
        #expect(limited == 10)
    }

    @Test("Trạng thái và luồng sự kiện bằng mã ở tiêu đề; sự kiện show đi qua luồng")
    func stateAndEvents() async throws {
        let router = base.makeRouter()
        let token = try await controllerToken(router)
        let state = await router.respond(to: apiRequest("GET", "/api/v1/state", token: token), from: base.peer)
        #expect(state.status == 200)
        #expect(await router.respond(to: apiRequest("GET", "/api/v1/state", token: nil), from: base.peer).status == 401)
        let stream = await router.respond(to: apiRequest("GET", "/api/v1/events", token: token), from: base.peer)
        guard case .eventStream(_, let subscription) = stream else {
            Issue.record("không mở được luồng")
            return
        }
        _ = await router.hub.takePending(subscription)
        await router.hub.publish(showEvents: [.slideChanged(index: 1, count: 4, itemTitle: "Thánh ca")])
        let pending = await router.hub.takePending(subscription)
        let show = try #require(pending.first { $0.event == "show" })
        #expect(show.data.contains("\"type\":\"slide\""))
        #expect(show.data.contains("\"index\":1"))
    }

    @Test("Trần thiết bị tính cả Bộ điều khiển; danh sách cũ không có kind đọc thành trang remote")
    func limitsAndLegacy() async throws {
        let router = base.makeRouter()
        for _ in 0..<8 { _ = await router.registry.createController(name: nil) }
        #expect(await router.registry.createController(name: nil) == nil)
        let legacy =
            #"{"id":"ab","token":"\#(String(repeating: "c", count: 64))","name":"iPhone","role":"advance","pairedAt":0,"lastSeen":0}"#
        let device = try JSONDecoder().decode(RemoteDevice.self, from: Data(legacy.utf8))
        #expect(device.kind == .browser)
        #expect(ControlWebRouter.handles("/api/v1/do"))
        #expect(!ControlWebRouter.handles("/api/v2/do"))
    }
}
