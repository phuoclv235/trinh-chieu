import AppKit
import CoreModel
import Observation
import SwiftUI

/// Trạng thái thanh trên của cửa sổ điều khiển trang, làm mới 2 lần mỗi giây khi cửa sổ đang mở.
@MainActor
@Observable
final class WebPageControlModel {
    var title = ""
    var address = ""
    var canGoBack = false
    var canGoForward = false
    var pageZoom = 1.0
    var isLive = false
    var isHeld = false
    var alert: String?
    var addressError: String?
    /// Lúc bật Giữ hình (để nhắc khi quá 2 phút, không tự thả).
    var heldSince: Date?
    /// Chỉ video (TH.2): trạng thái phát; có thì thanh trên là hàng phát thay cho ô địa chỉ.
    var video: YouTubePlayback?
}

/// Lệnh từ hàng phát của cửa sổ điều khiển (TH.2 mục 8).
enum WebPageVideoAction {
    case toggle
    case restart
    case skip(Double)
    case seek(Double)
}

/// Cửa sổ điều khiển trang (TH.1 mục 8.3, mẫu `design/web-source.html` phương án A): kéo chính cửa sổ trang vào màn
/// điều khiển, thêm một thanh trên (lùi, tới, tải lại, ô địa chỉ, thu phóng, Giữ hình) và một viền màu quanh cả hai:
/// cam đất khi trang đang lên màn, xanh băng khi đang Giữ hình. Thanh và viền là cửa sổ riêng gắn với cửa sổ trang
/// nên không lọt vào khung chụp, cỡ khung chụp cũng không đổi. Đóng thanh trên là trang về chỗ đỗ, trang vẫn chạy.
@MainActor
final class WebPageControlWindow: NSObject, NSWindowDelegate {
    static let barHeight: CGFloat = 46
    static let borderWidth: CGFloat = 3

    let host: WebPageHost
    let model = WebPageControlModel()
    private let bar: NSWindow
    private let border: NSWindow
    private var refresh: Task<Void, Never>?
    var onClose: (() -> Void)?
    var onHold: ((Bool) -> Void)?
    var onZoom: ((Double) -> Void)?
    var isLive: () -> Bool = { false }
    /// Chỉ video: trạng thái phát hiện tại (`nil` khi trang thường).
    var video: () -> YouTubePlayback? = { nil }
    var onVideo: ((WebPageVideoAction) -> Void)?

    init(host: WebPageHost) {
        self.host = host
        bar = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: Self.barHeight),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        border = NSWindow(
            contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        super.init()
        bar.isReleasedWhenClosed = false
        bar.titlebarAppearsTransparent = true
        bar.titleVisibility = .hidden
        // Hàng nút nằm trong vùng thanh tiêu đề: kéo thanh tua không được kéo luôn cửa sổ (thử tay PR 676). Cửa sổ do
        // Hệ thống đặt chỗ, không cần kéo.
        bar.isMovable = false
        bar.delegate = self
        border.isReleasedWhenClosed = false
        border.ignoresMouseEvents = true
        border.hasShadow = false
        border.isOpaque = false
        border.backgroundColor = .clear
        let view = WebPageControlBar(
            model: model,
            actions: .init(
                back: { [weak self] in self?.host.webView.goBack() },
                forward: { [weak self] in self?.host.webView.goForward() },
                reload: { [weak self] in self?.host.reload() },
                go: { [weak self] text in self?.go(text) },
                zoom: { [weak self] value in self?.zoom(value) },
                hold: { [weak self] in self?.toggleHold() },
                video: { [weak self] action in self?.onVideo?(action) }))
        bar.contentView = NSHostingView(rootView: view)
        border.contentView = NSHostingView(rootView: WebPageControlBorder(model: model))
    }

    /// Đưa trang vào giữa vùng dùng được của `screen` (màn điều khiển), thanh trên ngay trên trang.
    func show(on screen: NSScreen?) {
        let visible =
            screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // macOS có thể nới cửa sổ có thanh tiêu đề cao hơn `barHeight` (thử tay 25/12: 46 thành 56, chồng lên trang 10
        // điểm): đặt thử rồi tính chỗ theo chiều cao thật.
        bar.setFrame(NSRect(x: visible.minX, y: visible.minY, width: 640, height: Self.barHeight), display: false)
        let barHeight = max(Double(Self.barHeight), Double(bar.frame.height))
        let layout = WebPagePark.controlLayout(page: host.window.frame.size, barHeight: barHeight, visible: visible)
        bar.setFrame(layout.bar, display: false)
        host.window.setFrame(layout.page, display: false)
        border.setFrame(
            layout.page.union(layout.bar).insetBy(dx: -Self.borderWidth, dy: -Self.borderWidth), display: false)
        bar.makeKeyAndOrderFront(nil)
        // Trang cao hơn màn (1920 × 1080 trên màn 1080, thử tay PR 676): trang nằm dưới thanh để không đè hàng phát.
        // Khung chụp là chụp riêng cửa sổ trang nên bị che vẫn không ảnh hưởng LED.
        bar.addChildWindow(host.window, ordered: .below)
        bar.addChildWindow(border, ordered: .below)
        // Chỉ video: bấm vào hình không tới trình phát YouTube (bấm là YouTube tự phát, dừng, lệch với hàng phát).
        host.window.blocksPointer = { [weak host] in host?.videoLink != nil }
        // ⌘. khi trang đang nhận phím: phím tắt của thanh trên không tới cửa sổ trang (thử tay 25/12).
        host.window.onHoldShortcut = { [weak self] in self?.toggleHold() }
        host.window.onSpace = { [weak self] isRepeat in
            guard let self, self.host.videoLink != nil else { return false }
            if !isRepeat { self.onVideo?(.toggle) }
            return true
        }
        host.window.makeKey()
        update()
        refresh?.cancel()
        refresh = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                self?.update()
            }
        }
    }

    func bringToFront() {
        bar.makeKeyAndOrderFront(nil)
        host.window.makeKey()
    }

    /// Tháo thanh và viền khỏi cửa sổ trang (trang về chỗ đỗ do ``WebPageSources`` đặt).
    func detach() {
        refresh?.cancel()
        host.window.onHoldShortcut = nil
        host.window.onSpace = nil
        host.window.blocksPointer = { false }
        bar.removeChildWindow(host.window)
        bar.removeChildWindow(border)
        border.orderOut(nil)
        bar.delegate = nil
        bar.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }

    func setHeld(_ held: Bool) {
        model.isHeld = held
        model.heldSince = held ? (model.heldSince ?? Date()) : nil
    }

    /// Trạng thái phát đổi: làm mới hàng phát ngay, không chờ nhịp 500 ms.
    func refreshVideo() {
        model.video = video()
    }

    private func update() {
        let webView = host.webView
        model.video = video()
        model.title = webView.title ?? ""
        if let url = webView.url?.absoluteString, model.addressError == nil { model.address = url }
        model.canGoBack = webView.canGoBack
        model.canGoForward = webView.canGoForward
        model.pageZoom = Double(webView.pageZoom)
        model.isLive = isLive()
        model.alert = host.lastAlert
        bar.title = model.title
    }

    private func go(_ text: String) {
        switch WebPagePolicy.evaluate(text) {
        case .success(let address):
            model.addressError = nil
            guard let url = URL(string: address) else { return }
            host.webView.load(URLRequest(url: url, timeoutInterval: WebPageLifecycle.loadTimeout))
        case .failure(let rejection):
            model.addressError = rejection.message
        }
    }

    private func zoom(_ value: Double) {
        let clamped = min(max(value, WebPageRef.pageZoomRange.lowerBound), WebPageRef.pageZoomRange.upperBound)
        host.webView.pageZoom = CGFloat(clamped)
        model.pageZoom = clamped
        onZoom?(clamped)
    }

    func toggleHold() {
        onHold?(!model.isHeld)
    }
}

private struct WebPageControlBorder: View {
    let model: WebPageControlModel

    var body: some View {
        let color: Color = model.isHeld ? Palette.freeze : (model.isLive ? Palette.accent : Palette.lineStrong)
        RoundedRectangle(cornerRadius: 4).strokeBorder(color, lineWidth: WebPageControlWindow.borderWidth)
    }
}

struct WebPageControlBar: View {
    struct Actions {
        let back: () -> Void
        let forward: () -> Void
        let reload: () -> Void
        let go: (String) -> Void
        let zoom: (Double) -> Void
        let hold: () -> Void
        let video: (WebPageVideoAction) -> Void
    }

    @Bindable var model: WebPageControlModel
    let actions: Actions
    @State private var typing = ""
    @FocusState private var addressFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            // Chừa chỗ cho ba nút đèn của cửa sổ.
            Spacer().frame(width: 62)
            if let video = model.video {
                WebPageVideoTransport(video: video, act: actions.video)
            } else {
                browserControls
            }
            status
            holdButton
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.bgPanel)
        // Cửa sổ có thanh tiêu đề trong suốt: bỏ vùng an toàn để hàng nút nằm cùng hàng ba nút đèn, không bị đẩy
        // xuống sát mép trang (thử tay PR 676: hàng phát bị trang che nửa dưới).
        .ignoresSafeArea()
        .onAppear { typing = model.address }
        .onChange(of: model.address) { _, next in if !addressFocused { typing = next } }
    }

    @ViewBuilder private var browserControls: some View {
        iconButton("chevron.left", label: "Lùi", enabled: model.canGoBack, action: actions.back)
        iconButton("chevron.right", label: "Tới", enabled: model.canGoForward, action: actions.forward)
        iconButton("arrow.clockwise", label: "Tải lại", enabled: true, action: actions.reload)
        VStack(alignment: .leading, spacing: 1) {
            TextField(String(localized: "Địa chỉ trang"), text: $typing)
                .onSubmit { actions.go(typing) }
                .textFieldStyle(.roundedBorder).font(.system(size: 12))
                .focused($addressFocused)
            if let error = model.addressError {
                Text(verbatim: error).font(.system(size: 10)).foregroundStyle(Palette.late).lineLimit(1)
            } else if let alert = model.alert {
                Text(verbatim: UIText.s("Trang báo: %@", "\(alert)")).font(.system(size: 10))
                    .foregroundStyle(Palette.text3).lineLimit(1)
            }
        }
        .frame(minWidth: 120)
        iconButton("minus.magnifyingglass", label: "Chữ nhỏ hơn", enabled: true) {
            actions.zoom(model.pageZoom - 0.1)
        }
        Text(verbatim: "\(Int((model.pageZoom * 100).rounded()))%").font(.system(size: 11).monospacedDigit())
            .foregroundStyle(Palette.text2).frame(width: 38)
        iconButton("plus.magnifyingglass", label: "Chữ to hơn", enabled: true) {
            actions.zoom(model.pageZoom + 0.1)
        }
    }

    private var holdButton: some View {
        Button(action: actions.hold) {
            Label(
                model.isHeld ? String(localized: "Thả hình") : String(localized: "Giữ hình"),
                systemImage: model.isHeld ? "play.fill" : "pause.fill")
        }
        .keyboardShortcut(".", modifiers: .command)
        .tint(Palette.freeze)
        .help(
            model.isHeld
                ? Text("Thả hình: màn chiếu đổi theo trang lại (⌘.)")
                : Text("Giữ hình: màn chiếu đứng ở khung hiện tại để bạn thao tác riêng (⌘.)"))
    }

    @ViewBuilder private var status: some View {
        if model.video != nil {
            // Hàng phát đã có chữ trạng thái; chỉ báo khi đang lên màn.
            if model.isLive, !model.isHeld {
                Pill(
                    text: String(localized: "Đang lên màn LED"), foreground: Palette.onAccent,
                    background: Palette.accent)
            }
        } else if model.isHeld {
            Pill(
                text: String(localized: "Đang giữ hình · LED đứng ở khung trước"), foreground: Palette.freeze,
                background: Palette.freezeSoft)
        } else if model.isLive {
            Pill(text: String(localized: "Đang lên màn LED"), foreground: Palette.onAccent, background: Palette.accent)
        }
    }

    private func iconButton(
        _ symbol: String, label: LocalizedStringKey, enabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 18, height: 18)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(Text(label))
        .accessibilityLabel(Text(label))
    }
}

/// Hàng phát của nguồn Chỉ video (mẫu `design/youtube-video-only.html` mục 3): về đầu, lùi 10 giây, phát hay dừng
/// (phím cách), tới 10 giây, thời gian, thanh tua có vạch Dừng sớm.
struct WebPageVideoTransport: View {
    let video: YouTubePlayback
    let act: (WebPageVideoAction) -> Void
    @State private var scrub: Double?

    private var isPlaying: Bool {
        video.phase == .playing || video.phase == .buffering
    }

    private var usable: Bool {
        switch video.phase {
        case .loading, .failed: false
        default: true
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            button("backward.end.fill", label: "Về đầu") { act(.restart) }
            button("gobackward.10", label: "Lùi 10 giây") { act(.skip(-10)) }
            Button {
                act(.toggle)
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill").frame(width: 22, height: 22)
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(!usable)
            .help(isPlaying ? Text("Dừng (phím cách)") : Text("Phát (phím cách)"))
            .accessibilityLabel(isPlaying ? Text("Dừng") : Text("Phát"))
            button("goforward.10", label: "Tới 10 giây") { act(.skip(10)) }
            if video.isLive {
                Text("Trực tiếp").font(.system(size: 11)).foregroundStyle(Palette.text2)
                Spacer(minLength: 0)
            } else {
                Text(verbatim: YouTubePlayback.clock(scrub ?? video.shownTime))
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.text2)
                bar
                Text(verbatim: YouTubePlayback.clock(video.duration))
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.text3)
            }
            Text(verbatim: video.statusText(now: ProcessInfo.processInfo.systemUptime))
                .font(.system(size: 11)).foregroundStyle(statusColor).lineLimit(1)
                .frame(maxWidth: 190, alignment: .leading)
        }
    }

    private var statusColor: Color {
        if case .failed = video.phase { return Palette.warn }
        return Palette.text3
    }

    /// Thanh tua; vạch vàng là chỗ Dừng sớm (LED giữ khung từ đó, không lên thẻ cuối của YouTube).
    private var bar: some View {
        let total = max(video.duration, 1)
        return Slider(
            value: Binding(get: { scrub ?? video.shownTime }, set: { scrub = $0 }), in: 0...total,
            onEditingChanged: { editing in
                if !editing, let target = scrub {
                    act(.seek(target))
                    scrub = nil
                }
            }
        )
        .controlSize(.small)
        .disabled(!usable)
        .frame(minWidth: 120)
        .overlay(alignment: .leading) {
            if let stop = video.stopPoint, video.duration > 0 {
                GeometryReader { proxy in
                    Rectangle().fill(Palette.late).frame(width: 2, height: 10)
                        .offset(x: proxy.size.width * stop / total - 1, y: (proxy.size.height - 10) / 2)
                }
                .allowsHitTesting(false)
            }
        }
        .help(Text("Vạch vàng: chỗ Dừng sớm, màn chiếu giữ khung từ đây"))
        .accessibilityLabel(Text("Vị trí phát"))
    }

    private func button(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 18, height: 18)
        }
        .buttonStyle(.borderless)
        .disabled(!usable)
        .help(Text(label))
        .accessibilityLabel(Text(label))
    }
}
