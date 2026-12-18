import Foundation
import LocalWeb
import Testing

@testable import AudienceWeb

@Suite("TI.1 PR 3: trả lời cho máy chủ web nội bộ")
struct AudienceWebServiceTests {
    @Test("/live/events mở luồng, chữ đầu là retry, đóng thì bỏ người xem")
    func eventStream() async throws {
        let hub = AudienceHub()
        let box = SettingsBox()
        let router = AudienceRouter(hub: hub, settings: { box.settings })
        let reply = await router.reply(
            to: HTTPRequest(method: "GET", path: "/live/events", headers: [:]), peerAddress: "192.168.1.20")
        guard case .stream(let headers, let chunks, let onClose) = reply else {
            Issue.record("Không mở luồng")
            return
        }
        #expect(headers["Content-Type"]?.hasPrefix("text/event-stream") == true)
        #expect(await hub.viewerCount == 1)
        var iterator = chunks.makeAsyncIterator()
        let first = await iterator.next()
        #expect(first.map { String(decoding: $0, as: UTF8.self) } == "retry: 2000\n\n")
        await onClose()
        #expect(await hub.viewerCount == 0)
    }

    @Test("Đầy chỗ thì 503; trang tắt thì 404 trọn một lần")
    func busyAndDisabled() async {
        let hub = AudienceHub(limits: SSEFanout.Limits(maxSubscribers: 1, maxQueue: 8, replay: 4, keepAlive: 20))
        let box = SettingsBox()
        let router = AudienceRouter(hub: hub, settings: { box.settings })
        let events = HTTPRequest(method: "GET", path: "/live/events", headers: [:])
        _ = await hub.subscribe(lastEventID: nil)
        if case .full(let status, _, _) = await router.reply(to: events, peerAddress: "192.168.1.20") {
            #expect(status == 503)
        } else {
            Issue.record("Đầy chỗ mà vẫn mở luồng")
        }
        box.settings.enabled = false
        let page = HTTPRequest(method: "GET", path: "/live/", headers: [:])
        if case .full(let status, _, _) = await router.reply(to: page, peerAddress: "192.168.1.20") {
            #expect(status == 404)
        } else {
            Issue.record("Trang tắt mà vẫn mở luồng")
        }
    }
}
