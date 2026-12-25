import AppKit
import CoreModel
import Foundation
import WebKit
import os

/// Cửa sổ trang của Nguồn trang web (TH.1): không viền, không bị macOS kéo về màn khi đặt ra ngoài (bản thử lượt 4 cần
/// đặt chính xác để chỉ chạm một góc màn điều khiển), nhận phím khi người điều khiển kéo vào để thao tác.
final class WebPageWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Giữ/Thả hình (⌘.) khi cửa sổ điều khiển trang đang mở; `nil` khi trang đang đỗ.
    var onHoldShortcut: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let onHoldShortcut, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
            event.charactersIgnoringModifiers == "."
        {
            onHoldShortcut()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// ⌘. cũng là "Huỷ" của macOS: WebKit có thể nhận qua `cancelOperation` thay vì phím tắt.
    override func cancelOperation(_ sender: Any?) {
        if let onHoldShortcut, NSApp.currentEvent?.modifierFlags.contains(.command) == true {
            onHoldShortcut()
            return
        }
        super.cancelOperation(sender)
    }
}

/// Một trang đang chạy (TH.1 mục 3, 5, 6): `WKWebView` trong ``WebPageWindow`` đỗ ở góc màn điều khiển, tắt phát hiện
/// che của WebKit để trang vẽ tiếp khi bị che; bộ chụp ScreenCaptureKit sẵn có chụp cửa sổ này.
///
/// Độ bền: tải có hạn 15 giây, lỗi tải chỉ đổi trạng thái (khung cuối giữ ở bộ trộn); tiến trình nội dung sập thì tải
/// lại theo ``WebPageLifecycle``; hộp thoại của trang không bao giờ chặn luồng chính.
/// Bảo mật: không có cầu JavaScript về Hệ thống, chỉ đi tới địa chỉ ``WebPagePolicy`` cho phép, từ chối camera, micro,
/// tải tệp, cửa sổ mới (liên kết mở cửa sổ mới thì mở ngay trong trang).
@MainActor
final class WebPageHost: NSObject, WKNavigationDelegate, WKUIDelegate {
    enum Phase: Equatable {
        case loading
        case running
        /// Lỗi tải (câu báo không trách người dùng); trang vẫn giữ để bấm Tải lại.
        case failed(String)
        /// Tiến trình nội dung sập quá 5 lần, đã thôi tải lại.
        case crashed
    }

    /// Kho dữ liệu riêng cho mọi Nguồn trang web (giữ đăng nhập Kahoot giữa các lần mở), tách khỏi cửa sổ Hướng dẫn.
    static let dataStoreID = UUID(uuidString: "6D0F3C1E-7B52-4C7A-9C55-2E1A4B8F0D21") ?? UUID()

    let id: InputSourceID
    let window: WebPageWindow
    let webView: WKWebView
    private(set) var page: WebPageRef
    private(set) var phase = Phase.loading {
        didSet { if phase != oldValue { onPhase?(phase) } }
    }
    /// Lời `alert` gần nhất của trang (hiện ở cửa sổ điều khiển trang, không mở hộp chặn).
    private(set) var lastAlert: String?
    /// Lắp được lệnh tắt phát hiện che của WebKit; không thì trang dừng vẽ khi bị che (cảnh báo chế độ chậm).
    private(set) var occlusionOff = false
    var onPhase: ((Phase) -> Void)?
    var onCrash: (() -> Void)?

    private var loadTimeout: Task<Void, Never>?
    private let logger = Logger(.input, "WebPage")

    init(id: InputSourceID, page: WebPageRef, scale: CGFloat) {
        self.id = id
        self.page = page
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: Self.dataStoreID)
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.userContentController = Self.userContent(css: page.customCSS)
        let size = Self.pointSize(page.viewport, scale: scale)
        webView = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        window = WebPageWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.title = "TrinhChieu web \(id.rawValue)"
        window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.contentView = webView
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.pageZoom = CGFloat(page.pageZoom)
        occlusionOff = Self.setOcclusionDetection(webView, enabled: false)
        if !occlusionOff { logger.notice("Bản WebKit này không tắt được phát hiện che") }
    }

    /// Cỡ cửa sổ bằng điểm để khung chụp đúng `viewport` điểm ảnh.
    static func pointSize(_ viewport: PixelSize, scale: CGFloat) -> NSSize {
        let factor = max(scale, 1)
        return NSSize(width: viewport.width / factor, height: viewport.height / factor)
    }

    /// CSS riêng của nguồn chèn khi tải xong khung (tối đa 4.096 ký tự đã kẹp ở lõi). Không có cầu nào từ trang về.
    static func userContent(css: String) -> WKUserContentController {
        let controller = WKUserContentController()
        guard !css.isEmpty, let data = try? JSONEncoder().encode(css), let literal = String(data: data, encoding: .utf8)
        else { return controller }
        let source =
            "(function(){var s=document.createElement('style');s.textContent=\(literal);"
            + "(document.head||document.documentElement).appendChild(s);})();"
        controller.addUserScript(
            WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        return controller
    }

    /// Lệnh nội bộ của WebKit (đặc tả mục 3, đường A), gọi có kiểm tra tồn tại; `false` khi bản WebKit không còn lệnh.
    static func setOcclusionDetection(_ webView: WKWebView, enabled: Bool) -> Bool {
        let selector = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        guard webView.responds(to: selector), let method = class_getInstanceMethod(type(of: webView), selector) else {
            return false
        }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        let setter = unsafeBitCast(method_getImplementation(method), to: Setter.self)
        setter(webView, selector, enabled)
        return true
    }

    /// PID tiến trình nội dung của trang (lệnh nội bộ, đọc có kiểm tồn tại), để thu tiếng đúng tiến trình.
    var webProcessID: pid_t? {
        guard webView.responds(to: NSSelectorFromString("_webProcessIdentifier")),
            let number = webView.value(forKey: "_webProcessIdentifier") as? NSNumber, number.int32Value > 0
        else { return nil }
        return pid_t(number.int32Value)
    }

    /// Bộ nhớ thật tiến trình nội dung đang dùng (`ri_phys_footprint`), byte; `nil` khi chưa có tiến trình hay không đọc
    /// được.
    var memoryFootprint: UInt64? {
        guard let pid = webProcessID else { return nil }
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info.ri_phys_footprint : nil
    }

    private var audioMuted: Bool?

    /// Tắt, mở tiếng ngay trong trang (lệnh nội bộ `_setPageMuted:`, có kiểm tồn tại). Bản WebKit không còn lệnh thì
    /// tạm dừng mọi media của trang khi tắt.
    func setAudioMuted(_ muted: Bool) {
        guard audioMuted != muted else { return }
        audioMuted = muted
        let selector = NSSelectorFromString("_setPageMuted:")
        if webView.responds(to: selector), let method = class_getInstanceMethod(type(of: webView), selector) {
            typealias Setter = @convention(c) (AnyObject, Selector, UInt) -> Void
            let setter = unsafeBitCast(method_getImplementation(method), to: Setter.self)
            // `_WKMediaAudioMuted` = 1.
            setter(webView, selector, muted ? 1 : 0)
        } else if muted {
            webView.pauseAllMediaPlayback(completionHandler: nil)
        }
    }

    // MARK: - Tải

    func load() {
        guard case .success(let address) = WebPagePolicy.evaluate(page.url), let url = URL(string: address) else {
            phase = .failed(String(localized: "Địa chỉ trang không dùng được. Mở Thiết lập nguồn để sửa."))
            return
        }
        phase = .loading
        webView.load(URLRequest(url: url, timeoutInterval: WebPageLifecycle.loadTimeout))
        armTimeout()
    }

    func reload() {
        if webView.url == nil {
            load()
        } else {
            phase = .loading
            webView.reload()
            armTimeout()
        }
    }

    /// Đổi tham số trang (thu phóng, CSS, cỡ khung) mà không tạo lại: cỡ khung, CSS đổi thì tải lại.
    func apply(_ next: WebPageRef, scale: CGFloat) {
        let old = page
        page = next
        webView.pageZoom = CGFloat(next.pageZoom)
        if next.viewport != old.viewport {
            window.setContentSize(Self.pointSize(next.viewport, scale: scale))
        }
        if next.customCSS != old.customCSS {
            webView.configuration.userContentController.removeAllUserScripts()
            for script in Self.userContent(css: next.customCSS).userScripts {
                webView.configuration.userContentController.addUserScript(script)
            }
        }
        if next.url != old.url { load() } else if next.customCSS != old.customCSS { reload() }
    }

    private func armTimeout() {
        loadTimeout?.cancel()
        loadTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(WebPageLifecycle.loadTimeout))
            guard !Task.isCancelled, let self, self.phase == .loading else { return }
            // Trang vẫn có thể tải xong sau đó; chỉ báo, không dừng.
            self.phase = .failed(String(localized: "Trang chưa tải xong sau 15 giây. Kiểm mạng rồi bấm Tải lại."))
        }
    }

    /// Đặt cửa sổ ở khung `frame` (điểm, toạ độ macOS) và đưa lên trước, không lấy tiêu điểm.
    func place(_ frame: CGRect) {
        window.setFrame(frame, display: false)
        window.orderFront(nil)
    }

    func close() {
        loadTimeout?.cancel()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        window.orderOut(nil)
        window.close()
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        let address = navigationAction.request.url?.absoluteString ?? ""
        let allowed = WebPagePolicy.allowsNavigation(to: address)
        if !allowed {
            logger.notice("Chặn điều hướng tới \(WebPagePolicy.logHost(address), privacy: .public)")
        }
        decisionHandler(navigationAction.shouldPerformDownload ? .cancel : (allowed ? .allow : .cancel))
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        // Không tải tệp xuống: thứ trang không hiện được thì bỏ.
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadTimeout?.cancel()
        phase = .running
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        failed(error)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error
    ) {
        failed(error)
    }

    private func failed(_ error: any Error) {
        let code = (error as NSError).code
        // Điều hướng bị chính Hệ thống huỷ (bấm liên kết khác, chặn theo luật): không phải lỗi.
        if code == NSURLErrorCancelled || code == 102 { return }
        loadTimeout?.cancel()
        logger.notice("Trang \(WebPagePolicy.logHost(self.page.url), privacy: .public) lỗi tải, mã \(code)")
        phase = .failed(Self.message(code))
    }

    static func message(_ code: Int) -> String {
        switch code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
            return String(localized: "Máy chưa có mạng. Có mạng lại thì bấm Tải lại.")
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
            return String(localized: "Không tìm thấy trang này. Kiểm lại địa chỉ.")
        case NSURLErrorTimedOut:
            return String(localized: "Trang chưa tải xong sau 15 giây. Kiểm mạng rồi bấm Tải lại.")
        case NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
            NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasUnknownRoot:
            return String(localized: "Trang có chứng chỉ không hợp lệ nên Hệ thống không mở.")
        default:
            return String(localized: "Trang không tải được. Bấm Tải lại để thử lần nữa.")
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        logger.error("Tiến trình nội dung của trang \(WebPagePolicy.logHost(self.page.url), privacy: .public) sập")
        onCrash?()
    }

    func markCrashed() {
        phase = .crashed
    }

    // MARK: - WKUIDelegate

    /// Liên kết mở cửa sổ mới: mở ngay trong trang (nếu luật cho phép), không tạo cửa sổ.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url, WebPagePolicy.allowsNavigation(to: url.absoluteString) {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.deny)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor () -> Void
    ) {
        lastAlert = String(message.prefix(300))
        completionHandler()
    }

    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (Bool) -> Void
    ) {
        lastAlert = String(message.prefix(300))
        completionHandler(false)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void
    ) {
        completionHandler(nil)
    }

    func webView(
        _ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor ([URL]?) -> Void
    ) {
        completionHandler(nil)
    }
}
