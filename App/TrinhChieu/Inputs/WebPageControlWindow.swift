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
                hold: { [weak self] in self?.toggleHold() }))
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
        bar.addChildWindow(host.window, ordered: .above)
        bar.addChildWindow(border, ordered: .below)
        // ⌘. khi trang đang nhận phím: phím tắt của thanh trên không tới cửa sổ trang (thử tay 25/12).
        host.window.onHoldShortcut = { [weak self] in self?.toggleHold() }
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

    private func update() {
        let webView = host.webView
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
    }

    @Bindable var model: WebPageControlModel
    let actions: Actions
    @State private var typing = ""
    @FocusState private var addressFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            // Chừa chỗ cho ba nút đèn của cửa sổ.
            Spacer().frame(width: 62)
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
            status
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
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.bgPanel)
        .onAppear { typing = model.address }
        .onChange(of: model.address) { _, next in if !addressFocused { typing = next } }
    }

    @ViewBuilder private var status: some View {
        if model.isHeld {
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
