import AppKit
import SwiftUI

// Bảng nổi neo dưới nút thanh công cụ, dùng chung cho Kiểm tra (Phuoc 2026-12-30 "Thay đổi cửa sổ của Kiểm tra thành
// bảng nổi để hiện đúng chỗ ngay dưới nút", mẫu `design/status-popover.html`) và Đồng hồ (Phuoc 2026-12-30 "Bảng nổi cho
// đồng hồ đếm ngược luôn", chọn A của mẫu `design/timers-popover.html`). NSPopover neo dưới nút, mũi nhọn chỉ vào nút.
// Kiểu đóng `.applicationDefined`: bấm vào cửa sổ chính không đóng bảng và cú bấm đi thẳng vào app (không bị "nuốt" như
// kiểu `.transient`), nên lúc đang chiếu không mất thao tác. Đóng bằng nút mở, Esc hay nút × của bảng.
//
// `detachable`: kéo đầu bảng ra khỏi nút thì bảng tách thành cửa sổ nhỏ nổi trên cùng (cách Lịch, Ghi chú của macOS làm),
// để không che dải màn hình xem trước. Bảng tách vẫn là bảng đang mở: bấm nút mở lần nữa là đóng.

/// Neo của bảng nổi: một NSView trong suốt nằm sau nút (không nhận chuột), mở hay đóng NSPopover theo `isPresented`.
struct PopoverAnchor<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    /// Cho kéo bảng ra thành cửa sổ nổi riêng.
    var detachable = false
    let content: () -> Content

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AnchorView { AnchorView() }

    func updateNSView(_ view: AnchorView, context: Context) {
        let coordinator = context.coordinator
        coordinator.detachable = detachable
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
        var detachable = false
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

        func popoverShouldDetach(_ popover: NSPopover) -> Bool { detachable }

        /// Bảng đã tách: giữ cửa sổ nổi trên cửa sổ chính như cửa sổ Đồng hồ cũ (PR 382), để khi bấm vào app nó không
        /// chìm xuống dưới.
        func popoverDidDetach(_ popover: NSPopover) {
            popover.contentViewController?.view.window?.level = .floating
        }

        func popoverDidClose(_ notification: Notification) {
            popover = nil
            host = nil
            onClose?()
        }
    }
}
