import AppKit
import Metal
import QuartzCore

/// Cửa sổ đầu ra: không viền, phủ kín một màn hình, nằm trên mọi cửa sổ khác, ẩn con trỏ khi rê vào.
@MainActor
public final class OutputWindow {
    public private(set) var screen: NSScreen
    public let window: NSWindow
    public let metalLayer: CAMetalLayer
    private let contentView: OutputContentView

    /// - Parameter acceptsKeys: cửa sổ nhận phím (chỉ công cụ đo, để bấm Esc dừng sớm). App để `false`: bấm chuột lạc
    ///   sang màn LED trước đây làm cửa sổ đầu ra thành cửa sổ nhận phím, phím sang trang chết tới khi bấm lại màn điều
    ///   khiển (dò lỗi 25/12, M2).
    public init(screen: NSScreen, device: any MTLDevice, acceptsKeys: Bool = false) {
        self.screen = screen

        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.framebufferOnly = true
        layer.maximumDrawableCount = 3
        layer.isOpaque = true
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
        layer.contentsScale = screen.backingScaleFactor
        layer.drawableSize = CGSize(
            width: screen.frame.width * screen.backingScaleFactor,
            height: screen.frame.height * screen.backingScaleFactor
        )
        self.metalLayer = layer

        let window = OutputNSWindow(
            contentRect: NSRect(origin: .zero, size: screen.frame.size),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.acceptsKeys = acceptsKeys
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.title = "TrinhChieu Output"

        let view = OutputContentView(frame: NSRect(origin: .zero, size: screen.frame.size))
        // View "layer-hosting": gán layer trước rồi mới bật wantsLayer.
        view.layer = layer
        view.wantsLayer = true
        window.contentView = view
        window.setFrame(screen.frame, display: false)
        self.contentView = view
        self.window = window
    }

    /// Kích thước drawable theo điểm ảnh.
    public var pixelSize: CGSize { metalLayer.drawableSize }

    /// Tần số tối đa của màn hình (Hz).
    public var maximumFramesPerSecond: Int { screen.maximumFramesPerSecond }

    public func show() {
        window.alphaValue = 1
        window.orderFrontRegardless()
    }

    /// Đưa lên màn nhưng trong suốt: vòng vẽ chạy, hình bên dưới (Màn chắn) vẫn hiện. Gọi ``reveal()`` để hiện.
    public func showTransparent() {
        window.alphaValue = 0
        window.orderFrontRegardless()
    }

    /// Màn đổi chỗ trong sắp xếp màn (cùng cỡ): dời cửa sổ theo, không dựng lại.
    func move(to screen: NSScreen) {
        self.screen = screen
        window.setFrame(screen.frame, display: false)
        window.orderFrontRegardless()
    }

    /// Hiện lại con trỏ nếu cửa sổ này đang ẩn nó.
    func showCursor() {
        contentView.releaseCursor()
    }

    public func reveal() {
        window.alphaValue = 1
    }

    /// Chuyển view sang chế độ toàn màn hình của AppKit trên đúng màn này
    /// (cho phép hệ thống trình chiếu trực tiếp, bỏ qua bộ ghép hình khi đủ điều kiện).
    public func enterFullScreenMode() {
        guard !contentView.isInFullScreenMode else { return }
        _ = contentView.enterFullScreenMode(screen, withOptions: [.fullScreenModeAllScreens: false])
    }

    /// Chuyển cửa sổ sang toàn màn hình gốc của macOS (Space riêng, như bấm nút xanh),
    /// khác `enterFullScreenMode` vốn chỉ phủ view lên màn.
    public func enterNativeFullScreen() {
        guard !window.styleMask.contains(.fullScreen) else { return }
        window.level = .normal
        window.collectionBehavior = [.fullScreenPrimary]
        window.toggleFullScreen(nil)
    }

    public func close() {
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
        if contentView.isInFullScreenMode {
            contentView.exitFullScreenMode(options: nil)
        }
        contentView.releaseCursor()
        window.orderOut(nil)
        window.close()
    }
}

/// Cửa sổ không viền mặc định không nhận phím. Chỉ công cụ đo bật `acceptsKeys` để bắt phím Esc; cửa sổ đầu ra của app
/// không bao giờ lấy phím của màn điều khiển (M2).
final class OutputNSWindow: NSWindow {
    var acceptsKeys = false
    override var canBecomeKey: Bool { acceptsKeys }
    override var canBecomeMain: Bool { false }
}

private final class OutputContentView: NSView {
    private var cursorHidden = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    override func mouseEntered(with event: NSEvent) {
        guard !cursorHidden else { return }
        NSCursor.hide()
        cursorHidden = true
    }

    override func mouseExited(with event: NSEvent) {
        releaseCursor()
    }

    func releaseCursor() {
        guard cursorHidden else { return }
        NSCursor.unhide()
        cursorHidden = false
    }
}
