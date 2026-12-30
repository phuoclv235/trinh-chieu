import AppKit
import SwiftUI

// Bảng nổi neo dưới nút thanh công cụ của Kiểm tra (Phuoc 2026-12-30 "Thay đổi cửa sổ của Kiểm tra thành bảng nổi để
// hiện đúng chỗ ngay dưới nút", mẫu `design/status-popover.html`). NSPopover neo dưới nút, mũi nhọn chỉ vào nút.
// Bảng cần kéo ra thành cửa sổ (Đồng hồ) dùng `FloatingPanelAnchor`: NSPopover canh giữa theo màn hình nên tràn mép
// phải cửa sổ ở nút sát góc, và cách tách của NSPopover không chắc ăn với nội dung SwiftUI.
// Kiểu đóng `.applicationDefined`: bấm vào cửa sổ chính không đóng bảng và cú bấm đi thẳng vào app (không bị "nuốt" như
// kiểu `.transient`), nên lúc đang chiếu không mất thao tác. Đóng bằng nút mở, Esc hay nút × của bảng.

/// Neo của bảng nổi: một NSView trong suốt nằm sau nút (không nhận chuột), mở hay đóng NSPopover theo `isPresented`.
struct PopoverAnchor<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let content: () -> Content

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AnchorView { AnchorView() }

    func updateNSView(_ view: AnchorView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onClose = { [binding = $isPresented] in
            if binding.wrappedValue { binding.wrappedValue = false }
        }
        if isPresented {
            coordinator.show(content(), relativeTo: view)
        } else {
            coordinator.close()
        }
    }

    static func dismantleNSView(_ view: AnchorView, coordinator: Coordinator) {
        coordinator.close()
    }

    /// Không nhận chuột: nút phía trên vẫn nhận cú bấm như cũ.
    final class AnchorView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    @MainActor final class Coordinator: NSObject, NSPopoverDelegate {
        private var popover: NSPopover?
        private var host: NSHostingController<Content>?
        var onClose: (() -> Void)?

        func show(_ rootView: Content, relativeTo view: NSView) {
            if let host {
                host.rootView = rootView
            }
            if let popover, popover.isShown { return }
            // Neo chưa vào cửa sổ (đang đổi thanh công cụ): đợi lần cập nhật sau, không mở bảng lơ lửng.
            guard view.window != nil else { return }
            let host = NSHostingController(rootView: rootView)
            host.sizingOptions = [.preferredContentSize]
            let popover = NSPopover()
            popover.behavior = .applicationDefined
            popover.animates = true
            popover.contentViewController = host
            popover.delegate = self
            self.host = host
            self.popover = popover
            popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        }

        func close() {
            guard let popover else { return }
            self.popover = nil
            host = nil
            if popover.isShown { popover.performClose(nil) }
        }

        func popoverDidClose(_ notification: Notification) {
            popover = nil
            host = nil
            onClose?()
        }
    }
}
