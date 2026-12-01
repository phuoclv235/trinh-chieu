import AppKit
import CoreModel
import Metal
import QuartzCore

/// Bề mặt của một đầu ra: màn phủ kín (`OutputWindow`) hoặc cửa sổ phát (`BroadcastWindow`).
@MainActor
public protocol OutputSurface: AnyObject {
    var metalLayer: CAMetalLayer { get }
    func show()
    func close()
}

extension OutputWindow: OutputSurface {}

/// Tình trạng của cửa sổ phát, để giao diện báo đèn "Phát".
public enum BroadcastHealth: Equatable, Sendable {
    /// Đang hiện, đủ lớn.
    case live
    /// Cửa sổ nhỏ hơn 1280×720 điểm ảnh thật: chữ phía người dự họp sẽ mờ.
    case tooSmall(PixelSize)
    /// Cửa sổ không còn hiện trên màn: Zoom có thể mất hình.
    case hidden
}

/// Cửa sổ phát: một cửa sổ 16:9 có thanh tiêu đề mang hình của đầu ra chính, để Zoom hay phần mềm họp khác chia sẻ
/// bằng "Chia sẻ, Cửa sổ" (TZ.1).
///
/// Drawable có cỡ cố định theo cỡ hình đã chọn (1920×1080 hoặc 1280×720), không theo cỡ cửa sổ; lớp co giãn bằng
/// `resizeAspect`. Không thu nhỏ, không đóng bằng nút: chỉ tắt trong Cài đặt.
@MainActor
public final class BroadcastWindow: NSObject, OutputSurface, NSWindowDelegate {
    /// Cỡ nhỏ nhất (điểm ảnh thật) để chữ còn đọc rõ phía người dự họp.
    public nonisolated static let minimumPixelSize = PixelSize(width: 1280, height: 720)

    public let window: NSWindow
    public let metalLayer: CAMetalLayer
    /// Cỡ hình cố định của drawable.
    public let pixelSize: PixelSize

    /// Gọi khi tình trạng đổi (đủ lớn, quá nhỏ, bị ẩn).
    public var onHealthChange: ((BroadcastHealth) -> Void)?
    /// Gọi khi cửa sổ dời hoặc đổi cỡ (khung theo toạ độ màn hình), để lưu vị trí.
    public var onFrameChange: ((CGRect) -> Void)?

    private var lastHealth: BroadcastHealth?
    private var observers: [any NSObjectProtocol] = []

    /// - Parameters:
    ///   - title: tiêu đề cửa sổ, cũng là tên hiện trong bảng chọn cửa sổ của Zoom.
    ///   - frame: khung đã lưu (toạ độ màn hình); `nil` thì đặt góc dưới phải của `screen`.
    public init(title: String, pixelSize: PixelSize, frame: CGRect?, screen: NSScreen?, device: any MTLDevice) {
        self.pixelSize = pixelSize

        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.framebufferOnly = true
        layer.maximumDrawableCount = 3
        layer.isOpaque = true
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
        layer.drawableSize = pixelSize.cgSize
        layer.contentsGravity = .resizeAspect
        metalLayer = layer

        let target = screen ?? NSScreen.main
        let scale = target?.backingScaleFactor ?? 2
        let size = Self.defaultContentSize(pixelSize: pixelSize, backingScale: scale)
        let rect = frame ?? Self.defaultFrame(contentSize: size, in: target?.visibleFrame)
        let window = BroadcastNSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.level = .normal
        window.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        window.isExcludedFromWindowsMenu = true
        window.hidesOnDeactivate = false
        window.canHide = false
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.contentAspectRatio = NSSize(width: 16, height: 9)
        window.contentMinSize = NSSize(width: 320, height: 180)
        window.animationBehavior = .none

        let view = NSView(frame: NSRect(origin: .zero, size: size))
        view.layer = layer
        view.wantsLayer = true
        window.contentView = view
        if frame != nil {
            window.setFrame(rect, display: false)
        } else {
            window.setFrameOrigin(rect.origin)
        }
        self.window = window
        super.init()
        window.delegate = self
        // Bị che bởi cửa sổ khác không sao (Zoom vẫn chụp được cửa sổ); chỉ ẩn cả ứng dụng mới mất hình.
        for name in [NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.reportHealth() }
                })
        }
    }

    /// Cỡ nội dung mặc định (điểm) để cửa sổ có đúng `pixelSize` điểm ảnh thật trên màn có `backingScale`.
    public nonisolated static func defaultContentSize(pixelSize: PixelSize, backingScale: CGFloat) -> CGSize {
        let scale = max(backingScale, 1)
        return CGSize(width: pixelSize.width / scale, height: pixelSize.height / scale)
    }

    /// Khung mặc định: góc dưới phải của vùng nhìn thấy, cách mép 24 điểm.
    public nonisolated static func defaultFrame(contentSize: CGSize, in visible: CGRect?) -> CGRect {
        guard let visible else { return CGRect(origin: .zero, size: contentSize) }
        let margin: CGFloat = 24
        let width = min(contentSize.width, visible.width - margin * 2)
        let height = width * contentSize.height / max(contentSize.width, 1)
        return CGRect(x: visible.maxX - width - margin, y: visible.minY + margin, width: width, height: height)
    }

    /// Tình trạng theo cỡ nội dung (điểm ảnh thật) và việc cửa sổ có đang hiện không.
    public nonisolated static func health(contentPixels: PixelSize, isVisible: Bool) -> BroadcastHealth {
        guard isVisible else { return .hidden }
        if contentPixels.width < minimumPixelSize.width || contentPixels.height < minimumPixelSize.height {
            return .tooSmall(contentPixels)
        }
        return .live
    }

    /// Hiện cửa sổ phía sau cửa sổ chính (không giành phím).
    public func show() {
        if let key = NSApp.keyWindow ?? NSApp.mainWindow, key !== window {
            window.order(.below, relativeTo: key.windowNumber)
        } else {
            window.orderFrontRegardless()
        }
        reportHealth()
    }

    public func close() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        window.delegate = nil
        window.orderOut(nil)
        window.close()
    }

    /// Tình trạng hiện tại: cỡ nội dung theo điểm ảnh thật, cửa sổ có còn trên màn không.
    ///
    /// `canHide = false` nên ⌘H ẩn Hệ thống vẫn để cửa sổ phát trên màn (thử trên macOS 27); chỉ khi
    /// cửa sổ thật sự rời màn mới báo `.hidden`.
    public var health: BroadcastHealth {
        let backing = window.convertToBacking(window.contentLayoutRect).size
        let pixels = PixelSize(width: backing.width.rounded(), height: backing.height.rounded())
        return Self.health(contentPixels: pixels, isVisible: window.isVisible)
    }

    /// Báo tình trạng qua `onHealthChange` khi nó đổi (gọi khi đổi cỡ, đổi màn, ứng dụng bị ẩn hay hiện lại).
    public func reportHealth() {
        let current = health
        guard current != lastHealth else { return }
        lastHealth = current
        onHealthChange?(current)
    }

    // MARK: - NSWindowDelegate

    public func windowDidResize(_ notification: Notification) {
        reportHealth()
        onFrameChange?(window.frame)
    }

    public func windowDidMove(_ notification: Notification) {
        onFrameChange?(window.frame)
    }

    public func windowDidChangeBackingProperties(_ notification: Notification) {
        reportHealth()
    }
}

/// Cửa sổ phát không nhận phím: phím vẫn về cửa sổ chính để điều khiển trình chiếu.
private final class BroadcastNSWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
