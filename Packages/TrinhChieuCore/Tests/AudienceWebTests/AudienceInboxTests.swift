import Foundation
import LocalWeb
import Testing

@testable import AudienceWeb

@Suite("TI.1 PR 2: hộp lời nhắn hội chúng")
struct AudienceInboxTests {
    static func inbox(_ clock: FakeClock, limits: AudienceInbox.Limits = .init()) async -> AudienceInbox {
        let inbox = AudienceInbox(limits: limits, now: { clock.now })
        await inbox.open(sessionCode: "abc123")
        return inbox
    }

    static func accepted(_ result: AudienceInbox.SubmitResult) -> Bool {
        if case .accepted = result { return true }
        return false
    }

    @Test("Nhận; sai mã; đang đóng; loại lạ; rỗng")
    func basics() async {
        let clock = FakeClock()
        let inbox = await Self.inbox(clock)
        let ok = await inbox.submit(
            kind: "prayer", text: "Xin cầu thay cho buổi họp tuần sau", name: "Bạn A", code: "ABC123",
            peerAddress: "192.168.1.5")
        #expect(Self.accepted(ok))
        #expect(await inbox.waitingCount == 1)
        #expect(
            await inbox.submit(kind: "prayer", text: "x", name: nil, code: "ZZZ999", peerAddress: "192.168.1.6")
                == .closed)
        #expect(
            await inbox.submit(kind: "prayer", text: "x", name: nil, code: nil, peerAddress: "192.168.1.6") == .closed)
        #expect(
            await inbox.submit(kind: "vote", text: "x", name: nil, code: "abc123", peerAddress: "192.168.1.6")
                == .invalid("kind"))
        #expect(
            await inbox.submit(kind: "thanks", text: " \u{200B}\n\t ", name: nil, code: "abc123", peerAddress: "a")
                == .invalid("text"))
        await inbox.close()
        #expect(
            await inbox.submit(kind: "thanks", text: "Cảm tạ Chúa", name: nil, code: "abc123", peerAddress: "b")
                == .closed)
    }

    @Test("Quá nhịp: lần 2 trong 10 giây, lần 4 trong 5 phút, lần 16 của buổi")
    func rateLimits() async {
        let clock = FakeClock()
        let inbox = await Self.inbox(clock)
        func send(_ text: String) async -> AudienceInbox.SubmitResult {
            await inbox.submit(kind: "question", text: text, name: nil, code: "ABC123", peerAddress: "10.0.0.9")
        }
        #expect(Self.accepted(await send("Câu một")))
        #expect(await send("Câu hai") == .tooSoon(retryAfter: 10))
        clock.advance(11)
        #expect(Self.accepted(await send("Câu hai")))
        clock.advance(11)
        #expect(Self.accepted(await send("Câu ba")))
        clock.advance(11)
        guard case .tooSoon(let wait) = await send("Câu bốn") else {
            Issue.record("lần 4 trong 5 phút phải bị chặn")
            return
        }
        #expect(wait > 200 && wait <= 300)
        // Người khác không bị ảnh hưởng.
        #expect(
            Self.accepted(
                await inbox.submit(kind: "thanks", text: "Cảm tạ", name: nil, code: "ABC123", peerAddress: "10.0.0.8")))

        var count = 3
        for index in 0..<30 {
            clock.advance(301)
            let result = await send("Câu số \(index)")
            if Self.accepted(result) {
                count += 1
            } else {
                #expect(result == .tooMany)
                break
            }
        }
        #expect(count == 15)
    }

    @Test("Hộp đầy; 5 000 ký tự cắt 500; ký tự điều khiển, đổi hướng chữ bị bỏ; tối đa 6 dòng")
    func cleaning() async {
        let clock = FakeClock()
        let inbox = await Self.inbox(clock, limits: .init(maxWaiting: 2))
        let long = String(repeating: "á", count: 5_000)
        #expect(
            Self.accepted(await inbox.submit(kind: "prayer", text: long, name: nil, code: "abc123", peerAddress: "1")))
        let odd = "Dòng\u{0007} một\u{202E}đảo\n\n2\n3\n4\n5\n6\n7\n8"
        #expect(
            Self.accepted(
                await inbox.submit(
                    kind: "prayer", text: odd, name: "  Tên\u{200F}  rất   dài " + String(repeating: "x", count: 80),
                    code: "abc123", peerAddress: "2")))
        #expect(
            await inbox.submit(kind: "prayer", text: "Ba", name: nil, code: "abc123", peerAddress: "3") == .full)
        let messages = await inbox.messages()
        #expect(messages[0].text.count == AudienceInbox.maxText)
        #expect(messages[1].text == "Dòng mộtđảo\n2\n3\n4\n5\n6 7 8")
        #expect(messages[1].name?.hasPrefix("Tên rất dài x") == true)
        #expect((messages[1].name?.count ?? 0) <= AudienceInbox.maxName)
    }

    @Test("Trùng lời nhắn không thêm dòng; muteSender ẩn lời nhắn chờ và chặn tiếp")
    func duplicatesAndMute() async throws {
        let clock = FakeClock()
        let inbox = await Self.inbox(clock)
        let first = await inbox.submit(kind: "question", text: "Hỏi", name: nil, code: "abc123", peerAddress: "7")
        let again = await inbox.submit(kind: "question", text: "Hỏi", name: nil, code: "abc123", peerAddress: "7")
        #expect(first == again)
        #expect(await inbox.messages().count == 1)
        guard case .accepted(let id) = first else {
            Issue.record("không nhận")
            return
        }
        await inbox.muteSender(of: id)
        #expect(await inbox.waitingCount == 0)
        clock.advance(400)
        let blocked = await inbox.submit(kind: "question", text: "Hỏi nữa", name: nil, code: "abc123", peerAddress: "7")
        #expect(Self.accepted(blocked))
        #expect(await inbox.messages().count == 1)
        await inbox.setStatus(.read, id: id)
        #expect(await inbox.messages().first?.status == .read)
        await inbox.clear()
        #expect(await inbox.messages().isEmpty)
    }

    @Test("senderKey không chứa địa chỉ thô; mở buổi mới thì khoá khác")
    func senderKeys() async {
        let clock = FakeClock()
        let inbox = await Self.inbox(clock)
        let key = await inbox.senderKey("192.168.1.77")
        #expect(!key.contains("192.168.1.77"))
        // Khoá là chữ hex băm có muối ngẫu nhiên, có thể tình cờ chứa "192"; chỉ kiểm phần có dấu chấm (CI-54).
        #expect(!key.contains("168.1.77") && !key.contains("."))
        #expect(await inbox.senderKey("192.168.1.77") == key)
        await inbox.open(sessionCode: "XYZ789")
        #expect(await inbox.senderKey("192.168.1.77") != key)
        let code = AudienceInbox.randomCode()
        #expect(code.count == 6)
        #expect(!code.contains("0") && !code.contains("O") && !code.contains("I") && !code.contains("1"))
    }

    @Test("Lời nhắn có <script> lưu nguyên chữ; JSON cho màn điều khiển thoát đúng")
    func scriptText() async throws {
        let clock = FakeClock()
        let inbox = await Self.inbox(clock)
        let text = "<script>alert(1)</script> \"trích\""
        _ = await inbox.submit(kind: "question", text: text, name: nil, code: "abc123", peerAddress: "9")
        let messages = await inbox.messages()
        #expect(messages.first?.text == text)
        let data = try JSONEncoder().encode(messages)
        let decoded = try JSONDecoder().decode([AudienceMessage].self, from: data)
        #expect(decoded == messages)
        #expect(!String(decoding: data, as: UTF8.self).contains("\"trích\""))
    }

    @Test("updates báo số lời nhắn chờ")
    func updates() async {
        let clock = FakeClock()
        let inbox = await Self.inbox(clock)
        var iterator = await inbox.updates.makeAsyncIterator()
        #expect(await iterator.next() == 0)
        _ = await inbox.submit(kind: "thanks", text: "Cảm tạ", name: nil, code: "abc123", peerAddress: "1")
        #expect(await iterator.next() == 1)
    }

    @Test("1 000 lần gửi ngẫu nhiên có hạt giống từ 50 địa chỉ: không vượt trần, không sập")
    func fuzz() async {
        struct LCG: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return state
            }
        }
        let clock = FakeClock()
        let inbox = await Self.inbox(clock, limits: .init(maxWaiting: 40))
        var rng = LCG(state: 42)
        let kinds = ["question", "thanks", "prayer", "khac", ""]
        let pieces = ["Xin", "cầu", "thay", "\u{202E}", "<b>", "\n", "  ", "🙏", "\u{0000}", "Chúa"]
        for _ in 0..<1_000 {
            clock.advance(Double(Int.random(in: 0...20, using: &rng)))
            let text = (0..<Int.random(in: 0...40, using: &rng)).map { _ in pieces.randomElement(using: &rng) ?? "" }
                .joined()
            _ = await inbox.submit(
                kind: kinds.randomElement(using: &rng) ?? "", text: text, name: nil,
                code: Bool.random(using: &rng) ? "abc123" : "bad",
                peerAddress: "10.0.0.\(Int.random(in: 1...50, using: &rng))")
            #expect(await inbox.waitingCount <= 40)
        }
    }
}

@Suite("TI.1 PR 2: POST /live/messages")
struct AudienceMessageRouteTests {
    static func router(messages: Bool = true) async -> (AudienceRouter, AudienceInbox) {
        let inbox = AudienceInbox()
        await inbox.open(sessionCode: "ABC123")
        let settings = AudienceSettings(enabled: true, messagesEnabled: messages)
        return (AudienceRouter(hub: AudienceHub(), inbox: inbox, settings: { settings }), inbox)
    }

    static func post(
        _ body: String, type: String = "application/json", origin: String? = "http://192.168.1.10:8717"
    ) -> HTTPRequest {
        var headers = ["host": "192.168.1.10:8717", "content-type": type]
        headers["origin"] = origin
        return HTTPRequest(method: "POST", path: "/live/messages", headers: headers, body: Array(body.utf8))
    }

    @Test(
        "202 khi nhận; 403 sai mã, đóng, Origin lạ; 429 kèm Retry-After; 400 sai dạng, sai Content-Type; 413 quá 4 KB")
    func responses() async {
        let (router, inbox) = await Self.router()
        let good = #"{"kind":"prayer","text":"Xin cầu thay","name":"A","code":"ABC123"}"#
        let accepted = await router.respond(to: Self.post(good), peerAddress: "192.168.1.20")
        #expect(accepted.status == 202)
        #expect(await inbox.waitingCount == 1)
        let quick = await router.respond(
            to: Self.post(#"{"kind":"prayer","text":"Thêm","code":"ABC123"}"#), peerAddress: "192.168.1.20")
        #expect(quick.status == 429)
        #expect(quick.headers["Retry-After"] != nil)
        let wrongCode = await router.respond(
            to: Self.post(#"{"kind":"prayer","text":"x","code":"NOPE00"}"#), peerAddress: "192.168.1.21")
        #expect(wrongCode.status == 403)
        #expect(
            await router.respond(to: Self.post(good, origin: "http://evil.example"), peerAddress: "x").status == 403)
        #expect(await router.respond(to: Self.post(good, origin: nil), peerAddress: "x").status == 403)
        #expect(await router.respond(to: Self.post(good, type: "text/plain"), peerAddress: "x").status == 400)
        #expect(await router.respond(to: Self.post("{khong phai json"), peerAddress: "x").status == 400)
        #expect(
            await router.respond(to: Self.post(#"{"kind":"vote","text":"x","code":"ABC123"}"#), peerAddress: "y")
                .status == 400)
        let big = #"{"kind":"prayer","text":""# + String(repeating: "a", count: 5_000) + #"","code":"ABC123"}"#
        #expect(await router.respond(to: Self.post(big), peerAddress: "z").status == 413)
        // Bộ đọc của tầng nối với trần 4 KB trả 413 trước khi tới bảng đường.
        var parser = HTTPRequestParser(maxBody: AudienceRouter.messageBodyLimit)
        let raw = "POST /live/messages HTTP/1.1\r\nHost: a\r\nContent-Length: 5000\r\n\r\n"
        #expect(parser.feed(Array(raw.utf8)) == .reject(413))
        for response in [accepted, quick, wrongCode] {
            #expect(response.headers["X-Content-Type-Options"] == "nosniff")
        }
    }

    @Test("Tắt nhận lời nhắn trong cài đặt: 403")
    func disabled() async {
        let (router, _) = await Self.router(messages: false)
        let response = await router.respond(
            to: Self.post(#"{"kind":"prayer","text":"x","code":"ABC123"}"#), peerAddress: "a")
        #expect(response.status == 403)
    }

    @Test("Một máy hai dạng địa chỉ (IPv4, ::ffff:, vùng %en0) là một người gửi: vẫn bị chặn gửi dồn")
    func canonicalAddress() async {
        let clock = FakeClock()
        let inbox = await AudienceInboxTests.inbox(clock)
        #expect(AudienceInbox.canonicalAddress("::FFFF:192.168.1.5") == "192.168.1.5")
        #expect(AudienceInbox.canonicalAddress("fe80::1%en0") == "fe80::1")
        #expect(AudienceInbox.canonicalAddress("::ffff:abcd") == "::ffff:abcd")
        let first = await inbox.submit(
            kind: "question", text: "Câu hỏi bịa số một", name: nil, code: "abc123", peerAddress: "192.168.1.5")
        #expect(AudienceInboxTests.accepted(first))
        let second = await inbox.submit(
            kind: "question", text: "Câu hỏi bịa số hai", name: nil, code: "abc123", peerAddress: "::ffff:192.168.1.5")
        guard case .tooSoon = second else {
            Issue.record("mong đợi tooSoon, nhận \(second)")
            return
        }
    }
}
