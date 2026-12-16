import AppKit

/// Cửa sổ Màn chắn của một màn đầu ra: không viền, phủ kín màn, luôn nằm ngay dưới cửa sổ đầu ra của Hệ thống
/// (mức `.screenSaver` trừ 1). Lúc Hệ thống sống nó bị che kín nên WindowServer không ghép; Hệ thống chết thì hình
/// giữ đã có sẵn trên màn (TR.3 mục 1.4). Bỏ qua chuột, không nhận phím, không vào Mission Control.
@MainActor
final class HoldWindow {
    let displayUUID: String
    private let window: NSWindow
    private let imageLayer = CALayer()

    init(displayUUID: String, screen: NSScreen) {
        self.displayUUID = displayUUID
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: screen.frame.size), styleMask: .borderless, backing: .buffered,
            defer: false)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue - 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.title = "TrinhChieu Curtain"
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        imageLayer.backgroundColor = CGColor(gray: 0, alpha: 1)
        imageLayer.contentsGravity = .resize
        imageLayer.contentsScale = screen.backingScaleFactor
        imageLayer.actions = ["contents": NSNull()]
        view.layer = imageLayer
        view.wantsLayer = true
        window.contentView = view
        window.setFrame(screen.frame, display: false)
        self.window = window
        window.orderFrontRegardless()
    }

    func setImage(_ image: CGImage?) {
        imageLayer.contents = image
    }

    /// Màn đổi cỡ, đổi chỗ trong sắp xếp màn.
    func move(to screen: NSScreen) {
        window.setFrame(screen.frame, display: false)
        imageLayer.contentsScale = screen.backingScaleFactor
    }

    func bringForward() {
        window.orderFrontRegardless()
    }

    func close() {
        window.orderOut(nil)
        window.close()
    }

    /// UUID của màn (như `OutputRouter` của Hệ thống); `nil` khi không đọc được.
    static func uuid(of screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
            let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}
