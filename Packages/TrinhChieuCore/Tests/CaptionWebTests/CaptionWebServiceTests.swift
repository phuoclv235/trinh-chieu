import Foundation
import LiveCaption
import Testing

@testable import CaptionWeb

@Suite("TP.7 PR 2: trang phụ đề gắn vào máy chủ của ứng dụng")
struct CaptionWebServiceTests {
    let clock = TestClock()

    @Test("Trang và /state trả một lần; /events mở luồng bắt đầu bằng retry và resync")
    func replies() async throws {
        let hub = CaptionBroadcastHub(clock: clock)
        let router = CaptionWebRouter(hub: hub)
        guard case .full(let status, _, _) = await router.reply(to: HTTPRequest(method: "GET", path: "/state")) else {
            Issue.record("/state phải trả một lần")
            return
        }
        #expect(status == 200)
        let reply = await router.reply(to: HTTPRequest(method: "GET", path: "/events", query: ["lang": "en"]))
        guard case .stream(let headers, let chunks, let onClose) = reply else {
            Issue.record("/events phải mở luồng")
            return
        }
        #expect(headers["Content-Type"] == "text/event-stream; charset=utf-8")
        #expect(await hub.viewerCount == 1)
        var received: [String] = []
        for await chunk in chunks {
            received.append(String(decoding: chunk, as: UTF8.self))
            if received.count == 2 { break }
        }
        #expect(received.first == "retry: 2000\n\n")
        #expect(received.last?.contains("event: resync") == true)
        await onClose()
        #expect(await hub.viewerCount == 0)
    }

    @Test("Dòng mới tới người đang xem qua luồng")
    func liveLine() async throws {
        let hub = CaptionBroadcastHub(clock: clock)
        let router = CaptionWebRouter(hub: hub)
        let reply = await router.reply(to: HTTPRequest(method: "GET", path: "/events", query: ["lang": "vi"]))
        guard case .stream(_, let chunks, let onClose) = reply else {
            Issue.record("/events phải mở luồng")
            return
        }
        await hub.update(frame: frame(vi: [line(1, "Chào mừng anh chị em")]))
        var text = ""
        for await chunk in chunks {
            text += String(decoding: chunk, as: UTF8.self)
            if text.contains("event: line") { break }
        }
        #expect(text.contains("Chào mừng anh chị em"))
        await onClose()
    }

    @Test("Đủ người xem: trả 503, không giữ chỗ")
    func busy() async {
        var limits = CaptionBroadcastHub.Limits()
        limits.maxViewers = 1
        let hub = CaptionBroadcastHub(limits: limits, clock: clock)
        let router = CaptionWebRouter(hub: hub)
        _ = await hub.subscribe(language: .vietnamese)
        let reply = await router.reply(to: HTTPRequest(method: "GET", path: "/events"))
        #expect(reply.status == 503)
        #expect(await hub.viewerCount == 1)
    }

    @Test("Trạng thái trang theo phiên dịch: chưa chạy, đang chạy, nghỉ bài hát, tắt ngắn, tắt lâu")
    func status() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(CaptionWebStatus.status(running: false, resting: false, stoppedAt: nil, now: now) == .waiting)
        #expect(CaptionWebStatus.status(running: true, resting: false, stoppedAt: nil, now: now) == .live)
        #expect(CaptionWebStatus.status(running: true, resting: true, stoppedAt: now, now: now) == .paused)
        let short = now.addingTimeInterval(-60)
        #expect(CaptionWebStatus.status(running: false, resting: false, stoppedAt: short, now: now) == .paused)
        let long = now.addingTimeInterval(-CaptionWebStatus.endedAfter)
        #expect(CaptionWebStatus.status(running: false, resting: false, stoppedAt: long, now: now) == .ended)
    }

    @Test("Lời gốc: giữ tối đa số câu, câu rỗng bỏ, cùng id thì sửa chữ")
    func sourceBuffer() {
        var buffer = SourceLineBuffer(limit: 3)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        buffer.append(id: lineID(1), text: "  ", at: date)
        #expect(buffer.lines.isEmpty)
        for number in 1...5 {
            buffer.append(id: lineID(number), text: "Câu \(number)", at: date)
        }
        #expect(buffer.lines.map(\.text) == ["Câu 3", "Câu 4", "Câu 5"])
        buffer.append(id: lineID(4), text: "Câu bốn", at: date)
        #expect(buffer.lines.map(\.text) == ["Câu 3", "Câu bốn", "Câu 5"])
        buffer.removeAll()
        #expect(buffer.lines.isEmpty)
    }
}
