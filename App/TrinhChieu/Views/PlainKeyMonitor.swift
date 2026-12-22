import AppKit
import SwiftUI

/// Nghe một phím trơn (không `⌘ ⌥ ⌃ ⇧`) trong cửa sổ chứa view này, khi cửa sổ đang nhận phím, không có hộp thoại và
/// con trỏ gõ không ở ô chữ: như phím `/` vào ô tìm (T1.26). `keyboardShortcut` không dùng được cho phím trơn vì nó
/// cũng chặn chữ đang gõ trong ô nhập.
struct PlainKeyMonitor: NSViewRepresentable {
    let keyCode: UInt16
    let action: @MainActor () -> Void

    func makeNSView(context: Context) -> PlainKeyMonitorView {
        let view = PlainKeyMonitorView()
        view.keyCode = keyCode
        view.action = action
        return view
    }

    func updateNSView(_ view: PlainKeyMonitorView, context: Context) {
        view.keyCode = keyCode
        view.action = action
    }

    static func dismantleNSView(_ view: PlainKeyMonitorView, coordinator: ()) {
        view.stopMonitoring()
    }
}

final class PlainKeyMonitorView: NSView {
    var keyCode: UInt16 = 0
    var action: (@MainActor () -> Void)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopMonitoring()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let code = event.keyCode
            let flags = event.modifierFlags
            let number = event.windowNumber
            let consumed = MainActor.assumeIsolated {
                self?.handle(keyCode: code, flags: flags, windowNumber: number) ?? false
            }
            return consumed ? nil : event
        }
    }

    func stopMonitoring() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(keyCode code: UInt16, flags: NSEvent.ModifierFlags, windowNumber: Int) -> Bool {
        guard code == keyCode, flags.intersection([.command, .option, .control, .shift]).isEmpty,
            !KeyRecorder.isRecording, let window, window.isKeyWindow, window.windowNumber == windowNumber,
            window.attachedSheet == nil, let action
        else { return false }
        if let text = window.firstResponder as? NSTextView, text.isEditable { return false }
        action()
        return true
    }
}
