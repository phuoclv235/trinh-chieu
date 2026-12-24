import AppKit
import CoreModel
import SwiftUI

/// Bảng Phiên dịch đầy đủ ghim thành cửa sổ nổi nhỏ (T1.20 mục 3.1): bảng nổi (popover) tự đóng khi bấm ra ngoài,
/// ghim thì bảng thành cửa sổ nổi luôn trên cùng, không lấy tiêu điểm của cửa sổ chính, đóng bằng nút đóng.
@MainActor final class InterpretationPanel {
    static let shared = InterpretationPanel()

    private var panel: NSPanel?
    private var closeObserver: (any NSObjectProtocol)?

    private init() {}

    /// Mở (hoặc đưa lên trước) cửa sổ nổi Phiên dịch, đặt gần `anchor` (toạ độ màn hình) khi mở lần đầu.
    func show(environment: AppEnvironment, controller: InterpretationController, near anchor: NSPoint?) {
        if let panel {
            panel.orderFront(nil)
            return
        }
        let content = InterpretationBlock()
            .frame(width: 360)
            .environment(environment)
            .environment(controller)
            .background(Palette.bgPanel)
        let host = NSHostingView(rootView: content)
        let size = host.fittingSize
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = String(localized: "Phiên dịch")
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = host
        if let anchor {
            panel.setFrameTopLeftPoint(anchor)
        } else {
            panel.center()
        }
        panel.orderFront(nil)
        self.panel = panel
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.didClose()
            }
        }
    }

    private func didClose() {
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
        }
        closeObserver = nil
        panel = nil
    }
}
