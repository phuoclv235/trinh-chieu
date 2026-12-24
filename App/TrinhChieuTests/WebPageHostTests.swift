import CoreModel
import Foundation
import Testing
import WebKit

@testable import TrinhChieu

/// TH.1 PR 2: cửa sổ trang của Nguồn trang web.
@Suite("Cửa sổ trang của Nguồn trang web")
@MainActor
struct WebPageHostTests {
    @Test("Cỡ cửa sổ bằng điểm cho khung chụp đúng số điểm ảnh của trang")
    func pointSize() {
        let size = WebPageHost.pointSize(PixelSize(width: 1920, height: 1080), scale: 2)
        #expect(size == NSSize(width: 960, height: 540))
        // Màn tỉ lệ 1 (hay giá trị lạ) không làm cửa sổ to gấp đôi.
        #expect(
            WebPageHost.pointSize(PixelSize(width: 1280, height: 720), scale: 0) == NSSize(width: 1280, height: 720))
    }

    @Test("CSS riêng chèn bằng chuỗi JSON, không phá được mã chèn")
    func customCSS() {
        #expect(WebPageHost.userContent(css: "").userScripts.isEmpty)
        let scripts = WebPageHost.userContent(css: "body{color:red}</style><script>alert(1)</script>\"'").userScripts
        #expect(scripts.count == 1)
        let source = scripts.first?.source ?? ""
        #expect(source.contains("s.textContent=\"body{color:red}<\\/style><script>alert(1)<\\/script>\\\"'\""))
        #expect(scripts.first?.isForMainFrameOnly == true)
    }

    @Test("Lỗi tải ra câu báo không trách người dùng, có cách xử lý")
    func messages() {
        for code in [
            NSURLErrorNotConnectedToInternet, NSURLErrorCannotFindHost, NSURLErrorTimedOut,
            NSURLErrorServerCertificateUntrusted, 999_999,
        ] {
            let text = WebPageHost.message(code)
            #expect(!text.isEmpty)
            #expect(!text.contains("bạn sai"))
        }
        #expect(WebPageHost.message(NSURLErrorTimedOut).contains("Tải lại"))
    }

    @Test("Địa chỉ không hợp lệ thì báo lỗi, không tải")
    func badAddress() {
        let host = WebPageHost(id: InputSourceID("web-test"), page: WebPageRef(url: "file:///etc/hosts"), scale: 2)
        defer { host.close() }
        host.load()
        if case .failed = host.phase {} else { Issue.record("Địa chỉ file: phải bị từ chối") }
        #expect(host.webView.url == nil)
    }

    @Test("Cửa sổ trang không bị macOS kéo về trong màn")
    func unconstrained() {
        let window = WebPageWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless], backing: .buffered,
            defer: true)
        let far = NSRect(x: -50_000, y: -50_000, width: 100, height: 100)
        #expect(window.constrainFrameRect(far, to: NSScreen.main) == far)
        #expect(window.canBecomeKey)
    }
}
