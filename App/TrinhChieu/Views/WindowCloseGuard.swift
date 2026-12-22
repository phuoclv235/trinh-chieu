import AppKit
import SwiftUI

/// Chặn đóng cửa sổ chứa view này khi `shouldClose` trả `false` (nút đỏ và `⌘W`), để hỏi bạn trước (T1.14, hộp đóng
/// Cửa sổ Soạn thảo). Không thay `delegate` của cửa sổ, vì SwiftUI giữ `delegate` riêng: chỉ đổi đích nút đóng và nghe
/// `⌘W` khi cửa sổ đang nhận phím. Được đóng thì gọi `close()` như cũ.
struct WindowCloseGuard: NSViewRepresentable {
    let shouldClose: @MainActor () -> Bool
    let onBlocked: @MainActor () -> Void

    func makeNSView(context: Context) -> WindowCloseGuardView {
        let view = WindowCloseGuardView()
        view.shouldClose = shouldClose
        view.onBlocked = onBlocked
        return view
    }

    func updateNSView(_ view: WindowCloseGuardView, context: Context) {
        view.shouldClose = shouldClose
        view.onBlocked = onBlocked
    }

    static func dismantleNSView(_ view: WindowCloseGuardView, coordinator: ()) {
        view.detach()
    }
}

final class WindowCloseGuardView: NSView {
    var shouldClose: (@MainActor () -> Bool)?
    var onBlocked: (@MainActor () -> Void)?
    private var monitor: Any?
    private weak var guardedWindow: NSWindow?
    private var originalTarget: AnyObject?
    private var originalAction: Selector?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        detach()
        guard let window else { return }
        guardedWindow = window
        if let button = window.standardWindowButton(.closeButton) {
            originalTarget = button.target
            originalAction = button.action
            button.target = self
            button.action = #selector(closeRequested(_:))
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let key = event.charactersIgnoringModifiers?.lowercased()
            let number = event.windowNumber
            let consumed = MainActor.assumeIsolated {
                self?.handleKey(flags: flags, key: key, windowNumber: number) ?? false
            }
            return consumed ? nil : event
        }
    }

    /// Trả nút đóng về như cũ và thôi nghe phím.
    func detach() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let button = guardedWindow?.standardWindowButton(.closeButton), button.target === self {
            button.target = originalTarget
            button.action = originalAction
        }
        guardedWindow = nil
        originalTarget = nil
        originalAction = nil
    }

    private func handleKey(flags: NSEvent.ModifierFlags, key: String?, windowNumber: Int) -> Bool {
        guard flags == .command, key == "w", !KeyRecorder.isRecording, let window, window.isKeyWindow,
            window.windowNumber == windowNumber, window.attachedSheet == nil
        else { return false }
        closeRequested(nil)
        return true
    }

    @objc func closeRequested(_ sender: Any?) {
        guard let window else { return }
        if shouldClose?() ?? true {
            window.close()
        } else {
            onBlocked?()
        }
    }
}
