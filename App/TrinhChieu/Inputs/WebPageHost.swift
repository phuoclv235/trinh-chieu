import AppKit
import CoreModel
import CryptoKit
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

    /// Chỉ video (TH.2): phím cách là Phát/Dừng khi cửa sổ điều khiển đang mở, không tới trình phát YouTube.
    /// Trả `false` khi trang không ở chế độ Chỉ video: phím cách tới trang như thường.
    /// Tham số là phím giữ lặp lại (không đổi Phát/Dừng, chỉ nuốt phím).
    var onSpace: ((_ isRepeat: Bool) -> Bool)?

    /// Chỉ video, khi cửa sổ điều khiển đang mở: nuốt chuột ngay tại cửa sổ trang để không tới trình phát YouTube;
    /// một cú bấm là Phát/Dừng của Hệ thống.
    /// Không dùng `ignoresMouseEvents`: bấm xuyên qua là bấm trúng cửa sổ chính phía sau, cửa sổ điều khiển lùi ra sau
    /// (thử tay PR 676).
    /// Đọc mỗi lần có chuột: lùi về trang xem YouTube thì chuột tới trang lại (đăng nhập, bấm phát).
    var blocksPointer: () -> Bool = { false }

    override func sendEvent(_ event: NSEvent) {
        if Self.pointerEvents.contains(event.type), blocksPointer() {
            if event.type == .leftMouseDown {
                makeKey()
                // Bấm vào hình là Phát/Dừng như trình phát thường, qua máy trạng thái (không tới YouTube).
                if event.clickCount == 1 { _ = onSpace?(false) }
            }
            return
        }
        if let onSpace, event.type == .keyDown, event.keyCode == 49,
            event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty
        {
            if onSpace(event.isARepeat) { return }
        }
        super.sendEvent(event)
    }

    private static let pointerEvents: Set<NSEvent.EventType> = [
        .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel, .mouseMoved, .mouseEntered, .mouseExited,
    ]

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
///
/// Chế độ Chỉ video (TH.2): địa chỉ là video YouTube và nguồn bật Chỉ video thì nạp trang trình phát của Hệ thống
/// (``YouTubePlayerPage``) thay cho trang xem. Riêng chế độ này có cầu `tcPlayer`, chỉ nhận tin từ khung chính đúng gốc
/// trang; khung chính không được rời trang trình phát.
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
    /// Chỉ video: trạng thái phát đổi (thẻ nguồn, hàng phát).
    var onPlayback: ((YouTubePlayback) -> Void)?
    /// Chỉ video: máy trạng thái xin giữ (`true`) hay thả (`false`) hình trên các đầu ra.
    var onAutoHold: ((Bool) -> Void)?
    /// Chỉ video: trạng thái phát; `nil` khi trang thường hay đang ở trang xem lùi.
    private(set) var playback: YouTubePlayback?
    /// Đã lùi về trang xem YouTube thường (TH.2 mục 6).
    private(set) var showingWatchPage = false
    private var messageBudget = MessageBudget()
    private var bridge: PlayerBridge?

    private var loadTimeout: Task<Void, Never>?
    private let logger = Logger(.input, "WebPage")

    init(id: InputSourceID, page: WebPageRef, scale: CGFloat) {
        self.id = id
        self.page = page
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: Self.dataStoreID)
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let link = page.videoOnlyLink
        configuration.userContentController = Self.userContent(css: link == nil ? page.customCSS : "")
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
        webView.pageZoom = link == nil ? CGFloat(page.pageZoom) : 1
        setUpVideo(page)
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
        if let link = videoLink, let options = page.videoOnly {
            webView.loadHTMLString(
                YouTubePlayerPage.html(videoID: link.videoID, start: options.start), baseURL: Self.playerBaseURL)
            logger.info("Mở trình phát YouTube \(Self.logID(link.videoID), privacy: .public)")
        } else {
            webView.load(URLRequest(url: url, timeoutInterval: WebPageLifecycle.loadTimeout))
        }
        armTimeout()
    }

    func reload() {
        if videoLink != nil {
            // Trang trình phát nạp bằng chuỗi: tải lại là nạp lại từ đầu, trạng thái phát về lúc chưa sẵn sàng.
            resetPlayback()
            load()
        } else if webView.url == nil {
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
        if old.videoOnlyLink != next.videoOnlyLink || old.videoOnly?.start != next.videoOnly?.start {
            // Bật, tắt Chỉ video hay đổi video: dựng lại chế độ rồi nạp lại.
            if next.viewport != old.viewport { window.setContentSize(Self.pointSize(next.viewport, scale: scale)) }
            reconfigureContent()
            setUpVideo(next)
            load()
            return
        }
        if let options = next.videoOnly, var current = playback {
            current.update(options: options)
            playback = current
        }
        webView.pageZoom = videoLink == nil ? CGFloat(next.pageZoom) : 1
        if next.viewport != old.viewport {
            window.setContentSize(Self.pointSize(next.viewport, scale: scale))
        }
        if next.customCSS != old.customCSS, videoLink == nil, !showingWatchPage {
            webView.configuration.userContentController.removeAllUserScripts()
            for script in Self.userContent(css: next.customCSS).userScripts {
                webView.configuration.userContentController.addUserScript(script)
            }
        }
        if next.url != old.url {
            load()
        } else if next.customCSS != old.customCSS, videoLink == nil, !showingWatchPage {
            reload()
        }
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
        if bridge != nil {
            webView.configuration.userContentController.removeScriptMessageHandler(
                forName: YouTubePlayerPage.bridgeName)
            bridge = nil
        }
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
        var allowed = WebPagePolicy.allowsNavigation(to: address)
        if videoLink != nil, navigationAction.targetFrame?.isMainFrame ?? true {
            // Chỉ video: khung chính chỉ là trang trình phát (bấm logo YouTube không đưa trang đi nơi khác).
            let url = navigationAction.request.url
            allowed =
                url?.absoluteString == "about:blank" || (url?.host != nil && url?.host == Self.playerBaseURL?.host)
        }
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

    // MARK: - Chỉ video (TH.2)

    /// Gốc của trang trình phát (đặc tả mục 3).
    static let playerBaseURL = URL(string: YouTubePlayerPage.defaultBaseURL)

    /// CSS của trang xem lùi (TH.2 mục 6): chỉ ẩn phần ngoài trình phát và phóng khung trình phát đầy trang; không ẩn,
    /// không che phần nào bên trong trình phát.
    static let watchPageCSS = """
        ytd-masthead,#masthead-container,#secondary,#below,#comments,ytd-watch-metadata,tp-yt-app-drawer,\
        ytd-mini-guide-renderer{display:none!important}
        html,body,ytd-app{overflow:hidden!important;background:#000!important}
        #movie_player{position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;\
        z-index:2147483647!important}
        """

    /// Link đang phát ở chế độ Chỉ video; `nil` khi trang thường hay đã lùi về trang xem.
    var videoLink: YouTubeLink? {
        showingWatchPage ? nil : page.videoOnlyLink
    }

    /// Mã video trong nhật ký: băm 8 ký tự, không ghi mã thật (video riêng tư của Hội Thánh, repo công khai).
    static func logID(_ videoID: String) -> String {
        SHA256.hash(data: Data(videoID.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    private func setUpVideo(_ page: WebPageRef) {
        guard page.videoOnlyLink != nil, let options = page.videoOnly else {
            playback = nil
            return
        }
        showingWatchPage = false
        playback = YouTubePlayback(options: options)
        messageBudget = MessageBudget()
        if bridge == nil {
            let proxy = PlayerBridge(host: self)
            webView.configuration.userContentController.add(proxy, name: YouTubePlayerPage.bridgeName)
            bridge = proxy
        }
        webView.pageZoom = 1
        if let playback { onPlayback?(playback) }
    }

    /// Bỏ cầu, CSS riêng; nạp lại CSS của nguồn nếu là trang thường.
    private func reconfigureContent() {
        let controller = webView.configuration.userContentController
        if bridge != nil {
            controller.removeScriptMessageHandler(forName: YouTubePlayerPage.bridgeName)
            bridge = nil
        }
        controller.removeAllUserScripts()
        showingWatchPage = false
        if page.videoOnlyLink == nil {
            for script in Self.userContent(css: page.customCSS).userScripts { controller.addUserScript(script) }
            webView.pageZoom = CGFloat(page.pageZoom)
        }
        playback = nil
        onAutoHold?(false)
    }

    private func resetPlayback() {
        guard let options = page.videoOnly, playback != nil else { return }
        let wanted = playback?.phase == .playing
        playback = YouTubePlayback(options: options)
        onAutoHold?(false)
        if wanted { _ = playback?.requestPlay() }
        if let playback { onPlayback?(playback) }
    }

    fileprivate func receive(_ message: WKScriptMessage) {
        guard videoLink != nil, var current = playback else { return }
        let frame = message.frameInfo
        guard frame.isMainFrame, frame.securityOrigin.host == Self.playerBaseURL?.host else {
            logger.notice("Bỏ tin trình phát từ khung lạ")
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard messageBudget.admit(now: now) else { return }
        guard let parsed = YouTubePlayerMessage.parse(message.body) else {
            logger.notice("Bỏ tin trình phát sai lược đồ")
            return
        }
        if case .error(let code) = parsed, let link = videoLink {
            logger.notice("Trình phát YouTube \(Self.logID(link.videoID), privacy: .public) báo lỗi \(code)")
        }
        if case .state(let state, let time, _) = parsed {
            // Nhật ký đo (thử tay PR 676): trạng thái trình phát và giây video, để đối chiếu với lệnh đã gửi.
            let name = String(describing: state)
            logger.info("Trình phát báo \(name, privacy: .public) ở \(time, format: .fixed(precision: 1))")
        }
        let commands = current.handle(parsed, now: now)
        playback = current
        run(commands)
    }

    private func run(_ commands: [YouTubePlayback.Command]) {
        if !commands.isEmpty {
            logger.info("Lệnh trình phát \(String(describing: commands), privacy: .public)")
        }
        for command in commands {
            switch command {
            case .hold: onAutoHold?(true)
            case .release: onAutoHold?(false)
            default:
                if let script = YouTubePlayerPage.command(command) {
                    webView.evaluateJavaScript(script, completionHandler: nil)
                }
            }
        }
        if let playback { onPlayback?(playback) }
    }

    /// Lệnh của người điều khiển (hàng phát, menu, phím cách) và luật lên màn.
    func perform(_ change: (inout YouTubePlayback) -> [YouTubePlayback.Command]) {
        guard videoLink != nil, var current = playback else { return }
        let commands = change(&current)
        playback = current
        run(commands)
    }

    /// Lùi về trang xem YouTube thường (lỗi cấm nhúng, thiếu gốc): có thanh và thẻ của YouTube, chỉ ẩn phần ngoài
    /// trình phát.
    func openWatchPage() {
        guard let link = page.videoOnlyLink, let url = URL(string: link.watchURL) else { return }
        reconfigureContent()
        showingWatchPage = true
        for script in Self.userContent(css: Self.watchPageCSS).userScripts {
            webView.configuration.userContentController.addUserScript(script)
        }
        phase = .loading
        webView.load(URLRequest(url: url, timeoutInterval: WebPageLifecycle.loadTimeout))
        armTimeout()
        logger.info("Lùi về trang xem YouTube \(Self.logID(link.videoID), privacy: .public)")
    }

    // MARK: - WKUIDelegate

    /// Liên kết mở cửa sổ mới: mở ngay trong trang (nếu luật cho phép), không tạo cửa sổ.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if videoLink == nil, let url = navigationAction.request.url,
            WebPagePolicy.allowsNavigation(to: url.absoluteString)
        {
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

/// Cầu tin nhắn giữ yếu trang: `WKUserContentController` giữ chặt đối tượng nhận, nên không đưa thẳng trang vào.
@MainActor
private final class PlayerBridge: NSObject, WKScriptMessageHandler {
    weak var host: WebPageHost?

    init(host: WebPageHost) {
        self.host = host
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        host?.receive(message)
    }
}
