import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Đặt kiểu cửa sổ chính: thanh tiêu đề trong suốt, nội dung tràn lên vùng tiêu đề, thanh công cụ rỗng kiểu unified
/// để ba nút đỏ vàng xanh nằm giữa thanh công cụ tự vẽ cao 52 điểm (mẫu `design/live.html`).
struct WindowConfigurator: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow) -> Void

    func makeNSView(context: Context) -> ConfiguringView {
        let view = ConfiguringView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ view: ConfiguringView, context: Context) {
        view.onWindow = onWindow
    }

    final class ConfiguringView: NSView {
        var onWindow: (@MainActor (NSWindow) -> Void)?
        private var fullScreenObservers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObservingFullScreen()
            guard let window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            if window.toolbar == nil {
                window.toolbar = NSToolbar(identifier: "app.trinhchieu.main")
            }
            window.toolbarStyle = .unified
            window.tabbingMode = .disallowed
            observeFullScreen(of: window)
            onWindow?(window)
        }

        /// Toàn màn hình: macOS dời thanh công cụ rỗng sang một cửa sổ riêng có nền đặc phủ lên mép trên, che mất
        /// thanh công cụ tự vẽ (`titlebarAppearsTransparent` không còn tác dụng). Ẩn thanh công cụ rỗng khi vào toàn
        /// màn hình và hiện lại khi thoát; thanh tiêu đề vẫn trượt xuống khi đưa chuột lên mép trên như mọi app.
        private func observeFullScreen(of window: NSWindow) {
            WindowFullScreen.applyToolbar(of: window)
            let center = NotificationCenter.default
            let names: [Notification.Name] = [
                NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification,
                NSWindow.willExitFullScreenNotification, NSWindow.didExitFullScreenNotification,
            ]
            fullScreenObservers = names.map { name in
                // Chỉ bắt `entering` (Bool) và `window` (MainActor, Sendable): bắt `note` là lỗi Swift 6 (CI-10).
                let entering =
                    name == NSWindow.willEnterFullScreenNotification
                    || name == NSWindow.didEnterFullScreenNotification
                return center.addObserver(forName: name, object: window, queue: .main) { [weak window] _ in
                    MainActor.assumeIsolated { window?.toolbar?.isVisible = !entering }
                }
            }
        }

        /// Gỡ khi view rời cửa sổ (`window == nil`) hay sang cửa sổ khác.
        private func stopObservingFullScreen() {
            for observer in fullScreenObservers { NotificationCenter.default.removeObserver(observer) }
            fullScreenObservers = []
        }
    }
}

/// Trạng thái toàn màn hình của cửa sổ chứa thanh công cụ tự vẽ.
@MainActor enum WindowFullScreen {
    static func isFullScreen(_ window: NSWindow?) -> Bool {
        window?.styleMask.contains(.fullScreen) == true
    }

    /// Cửa sổ mở lại ở toàn màn hình (khôi phục trạng thái) cũng phải ẩn thanh công cụ rỗng ngay từ đầu.
    static func applyToolbar(of window: NSWindow) {
        window.toolbar?.isVisible = !isFullScreen(window)
    }
}

/// Báo cửa sổ chứa view này có đang toàn màn hình không, để thanh công cụ tự vẽ bỏ khoảng chừa cho ba nút đỏ vàng
/// xanh (toàn màn hình không có ba nút này).
struct FullScreenReader: NSViewRepresentable {
    @Binding var isFullScreen: Bool

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onChange = { value in isFullScreen = value }
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.onChange = { value in isFullScreen = value }
    }

    final class ReaderView: NSView {
        var onChange: (@MainActor (Bool) -> Void)?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers = []
            guard let window else { return }
            let initial = WindowFullScreen.isFullScreen(window)
            Task { @MainActor [weak self] in self?.onChange?(initial) }
            let names: [Notification.Name] = [
                NSWindow.willEnterFullScreenNotification, NSWindow.didExitFullScreenNotification,
            ]
            let center = NotificationCenter.default
            observers = names.map { name in
                let entering = name == NSWindow.willEnterFullScreenNotification
                return center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onChange?(entering) }
                }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Vùng kéo cửa sổ: kéo để di chuyển, bấm đúp để phóng to như thanh tiêu đề thật.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView {
        DragView()
    }

    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.performZoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }
}

/// Hộp chọn thư mục và tệp của macOS.
@MainActor enum FilePicker {
    static func folder(message: String, prompt: String, startingAt directory: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = message
        panel.prompt = prompt
        panel.directoryURL = directory
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func files(message: String, prompt: String, types: [UTType]) -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = types
        panel.message = message
        panel.prompt = prompt
        return panel.runModal() == .OK ? panel.urls : []
    }

    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

/// Bán kính góc thật của cửa sổ, để viền trạng thái vẽ sát mép (viền hồng Tập dượt) bo đúng theo góc cửa sổ thay vì
/// vuông góc rồi bị góc cửa sổ cắt mất (Phuoc 31/12: "Tập Dượt thì viền hồng chưa bo theo màn app").
///
/// macOS không có API công khai cho số này. AppKit có `_cornerRadius` trên `NSWindow`: hỏi `responds(to:)` trước rồi mới
/// gọi, nên macOS nào bỏ hàm này thì chỉ rơi về bảng dự phòng, không văng. Toàn màn hình không có góc bo: trả 0.
@MainActor enum WindowCornerRadius {
    private static let getter = NSSelectorFromString("_cornerRadius")
    private typealias Getter = @convention(c) (AnyObject, Selector) -> Double

    static func radius(of window: NSWindow) -> CGFloat {
        if WindowFullScreen.isFullScreen(window) { return 0 }
        if window.responds(to: getter) {
            let value = unsafeBitCast(window.method(for: getter), to: Getter.self)(window, getter)
            // Số lạ (âm, NaN, quá lớn) thì bỏ, dùng bảng dự phòng.
            if value.isFinite, value > 0, value < 64 { return CGFloat(value) }
        }
        return fallback(hasToolbar: window.toolbar?.isVisible == true)
    }

    /// Bảng dự phòng khi không đọc được số thật. macOS 15 trở về trước: 10 điểm. macOS 26: cửa sổ có thanh công cụ bo
    /// lớn hơn cửa sổ chỉ có thanh tiêu đề. Cần xác nhận số macOS 26 bằng ảnh phóng to trên Mac thật.
    /// Bản mới hơn 26 dùng chung số của 26 cho tới khi đo lại.
    nonisolated static let systemMajorVersion = ProcessInfo.processInfo.operatingSystemVersion.majorVersion

    nonisolated static func fallback(hasToolbar: Bool, majorVersion: Int = systemMajorVersion) -> CGFloat {
        guard majorVersion >= 26 else { return 10 }
        return hasToolbar ? 26 : 16
    }

    /// macOS 26 bo góc cửa sổ kiểu liền mạch (continuous); bản cũ bo cung tròn.
    nonisolated static var style: RoundedCornerStyle {
        systemMajorVersion >= 26 ? .continuous : .circular
    }
}

/// Viền màu chạy sát mép trong cửa sổ, bo đúng theo góc cửa sổ (vuông khi toàn màn hình). Không nhận chuột.
struct WindowEdgeBorder: View {
    let color: Color
    var lineWidth: CGFloat = 2
    @State private var radius: CGFloat = WindowCornerRadius.fallback(hasToolbar: true)

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: WindowCornerRadius.style)
            .strokeBorder(color, lineWidth: lineWidth)
            .background { WindowCornerReader(radius: $radius) }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Đọc bán kính góc của cửa sổ chứa view này, đọc lại khi vào, ra toàn màn hình, khi đổi cỡ và khi thành cửa sổ chính.
struct WindowCornerReader: NSViewRepresentable {
    @Binding var radius: CGFloat

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onChange = { value in if radius != value { radius = value } }
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.onChange = { value in if radius != value { radius = value } }
    }

    final class ReaderView: NSView {
        var onChange: (@MainActor (CGFloat) -> Void)?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers = []
            guard let window else { return }
            report(window)
            let names: [Notification.Name] = [
                NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification,
                NSWindow.willExitFullScreenNotification, NSWindow.didExitFullScreenNotification,
                NSWindow.didBecomeMainNotification,
                // Cửa sổ > Lấp đầy, xếp ô: macOS có thể đổi bán kính góc khi đổi cỡ, đọc lại (số trùng thì bỏ qua).
                NSWindow.didResizeNotification,
            ]
            let center = NotificationCenter.default
            observers = names.map { name in
                // Vào toàn màn hình: vuông ngay từ lúc bắt đầu chuyển (cờ `.fullScreen` có thể chưa bật ở `will`).
                let entering = name == NSWindow.willEnterFullScreenNotification
                return center.addObserver(forName: name, object: window, queue: .main) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window else { return }
                        if entering {
                            self.lastReported = 0
                            self.onChange?(0)
                        } else {
                            self.report(window)
                        }
                    }
                }
            }
        }

        private var lastReported: CGFloat?

        private func report(_ window: NSWindow) {
            let value = WindowCornerRadius.radius(of: window)
            // Đổi cỡ bắn nhiều lần mỗi giây: số không đổi thì không đụng SwiftUI.
            guard value != lastReported else { return }
            lastReported = value
            // Đợi qua lượt dàn trang hiện tại rồi mới đổi trạng thái SwiftUI.
            Task { @MainActor [weak self] in self?.onChange?(value) }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
