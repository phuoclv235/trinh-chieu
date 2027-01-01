import Foundation
import Testing

@testable import CoreModel

@Suite("Nguồn trang web (TH.1): luật địa chỉ")
struct WebPagePolicyTests {
    func accepted(_ text: String) -> String? {
        if case .success(let url) = WebPagePolicy.evaluate(text) { return url }
        return nil
    }

    func rejection(_ text: String) -> WebPagePolicy.Rejection? {
        if case .failure(let reason) = WebPagePolicy.evaluate(text) { return reason }
        return nil
    }

    @Test("Gõ thiếu lược đồ thì thêm https; viết thường lược đồ và máy chủ, giữ đường dẫn")
    func normalizes() {
        #expect(accepted("kahoot.it") == "https://kahoot.it")
        #expect(accepted("  HTTPS://Kahoot.IT/Join?pin=123  ") == "https://kahoot.it/Join?pin=123")
        #expect(accepted("slido.com:8443/event") == "https://slido.com:8443/event")
        // P27: máy nội bộ gõ thiếu lược đồ thì dùng http.
        #expect(accepted("localhost:8080/remote") == "http://localhost:8080/remote")
        #expect(accepted("192.168.1.20/score") == "http://192.168.1.20/score")
    }

    @Test("http chỉ cho máy này và mạng nội bộ")
    func httpOnlyLocal() {
        for local in [
            "http://localhost:8080", "http://127.0.0.1", "http://10.0.0.5", "http://172.16.1.1", "http://172.31.9.9",
            "http://192.168.1.20/score", "http://169.254.3.3", "http://bang-diem.local", "http://[::1]:9000",
            "http://[fd12::1]", "http://[fe80::1]",
        ] {
            #expect(accepted(local) != nil, "\(local)")
        }
        for remote in [
            "http://kahoot.it", "http://172.32.0.1", "http://8.8.8.8", "http://[2001:db8::1]", "http://192.169.0.1",
            // P27: số 0 đứng đầu là hệ tám; nhóm đầu IPv6 rỗng không phải fc00::/7.
            "http://010.1.2.3", "http://[::fc00:1]",
        ] {
            #expect(rejection(remote) == .insecureRemote, "\(remote)")
        }
    }

    @Test("Cấm lược đồ lạ, địa chỉ có mật khẩu, rỗng, quá dài, ký tự lạ")
    func rejects() {
        #expect(rejection("file:///etc/passwd") == .scheme("file"))
        #expect(rejection("javascript:alert(1)") == .scheme("javascript"))
        #expect(rejection("data:text/html,<b>x</b>") == .scheme("data"))
        #expect(rejection("blob:https://a.b/1") == .scheme("blob"))
        #expect(rejection("https://ten:matkhau@kahoot.it") == .credentials)
        #expect(rejection("   ") == .empty)
        #expect(rejection("https://a.b/" + String(repeating: "x", count: 3_000)) == .tooLong)
        #expect(rejection("kahoot .it") == .malformed)
        #expect(rejection("https://") == .malformed)
        for reason in [
            WebPagePolicy.Rejection.empty, .tooLong, .malformed, .scheme("file"), .insecureRemote, .credentials,
        ] {
            #expect(!reason.message.isEmpty)
        }
    }

    @Test("Đi tới liên kết: https, http nội bộ, about:blank; cấm file và javascript")
    func navigation() {
        #expect(WebPagePolicy.allowsNavigation(to: "https://kahoot.it/x"))
        #expect(WebPagePolicy.allowsNavigation(to: "about:blank"))
        #expect(WebPagePolicy.allowsNavigation(to: "http://192.168.1.2/"))
        #expect(!WebPagePolicy.allowsNavigation(to: "http://example.com"))
        #expect(!WebPagePolicy.allowsNavigation(to: "file:///Users"))
        #expect(!WebPagePolicy.allowsNavigation(to: "javascript:void(0)"))
        #expect(!WebPagePolicy.allowsNavigation(to: "https://a:b@kahoot.it"))
    }

    @Test("Nhật ký chỉ ghi tên máy chủ; trang Zoom bị nhận là phần mềm họp")
    func hostAndMeeting() {
        #expect(WebPagePolicy.logHost("https://kahoot.it/join?pin=123456") == "kahoot.it")
        #expect(WebPagePolicy.logHost("không phải địa chỉ") == "?")
        #expect(WebPagePolicy.isMeeting("https://us02web.zoom.us/wc/123"))
        #expect(WebPagePolicy.isMeeting("https://zoom.us"))
        #expect(!WebPagePolicy.isMeeting("https://notzoom.us"))
        #expect(!WebPagePolicy.isMeeting("https://kahoot.it"))
    }
}

@Suite("Nguồn trang web (TH.1): lưu và ngân sách")
struct WebPageSourceTests {
    @Test("Kẹp cỡ khung, thu phóng, CSS; giá trị lạ về mặc định")
    func clamps() {
        let page = WebPageRef(
            url: " https://kahoot.it ", viewport: PixelSize(width: 100, height: 9_000), pageZoom: 9,
            customCSS: String(repeating: "a", count: 5_000))
        #expect(page.url == "https://kahoot.it")
        #expect(page.viewport == PixelSize(width: 320, height: 3_840))
        #expect(page.pageZoom == 3)
        #expect(page.customCSS.count == WebPageRef.maxCustomCSS)
        let broken = WebPageRef(url: "https://a.b", viewport: PixelSize(width: .nan, height: .infinity), pageZoom: .nan)
        #expect(broken.viewport == WebPageRef.defaultViewport && broken.pageZoom == 1)
    }

    @Test("Khứ hồi JSON; chỉ ghi trường khác mặc định")
    func roundTrip() throws {
        let source = InputSource(
            id: InputSource.newWebPageID(), name: "Kahoot",
            kind: .webPage(WebPageRef(url: "https://kahoot.it", pageZoom: 1.5, muted: true, keepAlive: true)))
        #expect(source.id.isWebPage && !source.id.isCamera)
        let data = try JSONEncoder().encode(source)
        let decoded = try JSONDecoder().decode(InputSource.self, from: data)
        #expect(decoded == source)
        let plain = try JSONEncoder().encode(WebPageRef(url: "https://kahoot.it"))
        #expect(String(decoding: plain, as: UTF8.self) == #"{"url":"https:\/\/kahoot.it"}"#)
    }

    @Test("Đọc khoan dung: trường lạ kiểu thì lấy mặc định, thiếu url thì hỏng")
    func lenientDecoding() throws {
        let json = #"{"url":"https://kahoot.it","viewport":"to","pageZoom":"x","muted":1,"keepAlive":true}"#
        let page = try JSONDecoder().decode(WebPageRef.self, from: Data(json.utf8))
        #expect(page.viewport == WebPageRef.defaultViewport && page.pageZoom == 1 && !page.muted && page.keepAlive)
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(WebPageRef.self, from: Data(#"{"muted":true}"#.utf8))
        }
    }

    @Test("Trang Zoom trên web mang hình họp; trang khác không")
    func meetingGate() {
        let zoom = InputSource(name: "Zoom web", kind: .webPage(WebPageRef(url: "https://app.zoom.us/wc")))
        let kahoot = InputSource(name: "Kahoot", kind: .webPage(WebPageRef(url: "https://kahoot.it")))
        #expect(zoom.showsMeetingApp && !kahoot.showsMeetingApp)
        #expect(kahoot.kind.isWebPage && !kahoot.kind.isCamera)
    }

    @Test("Trang web có ngân sách riêng, không tranh chỗ bắt hình và camera")
    func separateBudget() {
        func scene(_ ids: [String]) -> RenderScene {
            let items: [RenderItem] = ids.map {
                .input(InputRef(id: InputSourceID($0)), frame: PixelRect(size: .fullHD), fit: .fill)
            }
            return RenderScene(
                canvasSize: .fullHD, layers: [RenderLayer(kind: .background, contentID: UUID(), items: items)])
        }
        let demand = InputDemand.required(
            program: scene(["web-a", "capture-1", "camera-a"]), broadcast: scene(["web-b", "capture-2"]),
            preview: scene(["web-c"]))
        #expect(demand.denied == [InputSourceID("web-c")])
        #expect(demand.active.count == 5)
        let none = InputDemand.required(program: scene(["web-a"]), broadcast: nil, preview: nil, webPageLimit: 0)
        #expect(none.active.isEmpty && none.denied == [InputSourceID("web-a")])
    }

    @Test("Trang Luôn chạy sẵn lấp chỗ trống sau trang trong cảnh")
    func keepAlive() {
        let list = InputSourceList(sources: [
            InputSource(
                id: InputSourceID("web-a"), name: "A", kind: .webPage(WebPageRef(url: "https://a.b", keepAlive: true))),
            InputSource(id: InputSourceID("web-b"), name: "B", kind: .webPage(WebPageRef(url: "https://b.c"))),
            InputSource(
                id: InputSourceID("web-c"), name: "C", kind: .webPage(WebPageRef(url: "https://c.d", keepAlive: true))),
        ])
        #expect(list.keepAliveWebPages == [InputSourceID("web-a"), InputSourceID("web-c")])
        let result = InputDemand.webPages(inScenes: [InputSourceID("web-b")], keepAlive: list.keepAliveWebPages)
        #expect(result.active == [InputSourceID("web-b"), InputSourceID("web-a")] && result.denied.isEmpty)
        #expect(result.waiting == [InputSourceID("web-c")])
    }

    @Test("Nguồn Chỉ video luôn chạy sẵn (TH.2), kể cả khi chưa bật Luôn chạy sẵn; trang thường thì không")
    func videoOnlyRunsAhead() {
        let video = WebPageRef(url: "https://youtu.be/aBcD3fG7hJk", videoOnly: VideoOnlyOptions())
        #expect(video.runsAhead)
        #expect(!WebPageRef(url: "https://youtu.be/aBcD3fG7hJk").runsAhead)
        #expect(!WebPageRef(url: "https://a.b", videoOnly: VideoOnlyOptions()).runsAhead)
        let list = InputSourceList(sources: [
            InputSource(id: InputSourceID("web-v"), name: "V", kind: .webPage(video)),
            InputSource(id: InputSourceID("web-b"), name: "B", kind: .webPage(WebPageRef(url: "https://b.c"))),
        ])
        #expect(list.keepAliveWebPages == [InputSourceID("web-v")])
    }
}

@Suite("Canh khung đen (TH.1 mục 9)")
struct BlackFrameWatchTests {
    @Test("Đen liền 3 giây thì báo một lần; có hình thì gỡ")
    func turnsBlackAndRecovers() {
        var watch = BlackFrameWatch()
        let start = Date(timeIntervalSince1970: 0)
        #expect(watch.observe(meanLuma: 0, deviation: 0, at: start) == nil)
        #expect(watch.observe(meanLuma: 0.01, deviation: 0.001, at: start + 2.9) == nil)
        #expect(watch.observe(meanLuma: 0, deviation: 0, at: start + 3) == .turnedBlack)
        #expect(watch.observe(meanLuma: 0, deviation: 0, at: start + 10) == nil)
        #expect(watch.isBlack)
        #expect(watch.observe(meanLuma: 0.4, deviation: 0.2, at: start + 11) == .recovered)
        #expect(!watch.isBlack)
    }

    @Test("Một khung sáng giữa chừng tính lại từ đầu; nền tối có chi tiết không phải khung đen; NaN không phải đen")
    func resetsOnLight() {
        var watch = BlackFrameWatch()
        let start = Date(timeIntervalSince1970: 0)
        _ = watch.observe(meanLuma: 0, deviation: 0, at: start)
        _ = watch.observe(meanLuma: 0.3, deviation: 0.1, at: start + 2)
        #expect(watch.observe(meanLuma: 0, deviation: 0, at: start + 4) == nil)
        #expect(!BlackFrameWatch.isBlackFrame(meanLuma: 0.015, deviation: 0.05))
        #expect(!BlackFrameWatch.isBlackFrame(meanLuma: .nan, deviation: 0))
        watch.reset()
        #expect(!watch.isBlack)
    }
}
