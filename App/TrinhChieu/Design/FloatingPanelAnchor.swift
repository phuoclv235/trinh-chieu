import AppKit
import SwiftUI

// Bảng nổi neo dưới nút thanh công cụ, kéo ra được thành cửa sổ nổi riêng (Đồng hồ, Phuoc 2026-12-30 "Bảng nổi cho đồng hồ
// đếm ngược luôn", chọn A của mẫu `design/timers-popover.html`).
//
// Không dùng NSPopover như bảng Kiểm tra (`PopoverAnchor`) vì Mac Studio thử 30/12 thấy hai lỗi: NSPopover chỉ giữ bảng
// trong màn hình nên nút sát góc phải làm bảng thò 149 điểm ra ngoài cửa sổ ở khổ 1180; và kéo đầu bảng để tách không
// chắc ăn (cú bấm rơi xuống cửa sổ chính). Ở đây bảng là một NSPanel không viền, con của cửa sổ chính:
// - Đặt ngay dưới nút, ép nằm gọn trong cửa sổ (lề 8 điểm); mũi nhọn tự vẽ, luôn chỉ đúng tâm nút dù bảng bị đẩy sang trái.
//   Cửa sổ chính dời hay đổi cỡ thì bảng đi theo.
// - Kéo vùng đầu bảng (`FloatingPanelDragArea`) quá 3 điểm: bảng rời cửa sổ chính, mất mũi nhọn, thành cửa sổ nổi trên
//   cùng, đặt đâu cũng được. Tự theo chuột (không dựa vào `performDrag`), nên đầu bảng luôn nhận cú bấm.
// - `becomesKeyOnlyIfNeeded`: bấm nút trong bảng không lấy phím khỏi cửa sổ chính, nên Space, mũi tên, F1… vẫn điều khiển
//   trình chiếu ngay sau khi bấm bảng. Bảng chỉ nhận phím khi gõ chữ (đổi tên khe); lúc đó Esc huỷ gõ.
// - Bảng đã tách vẫn là bảng đang mở: bấm nút mở lần nữa là đóng; mở lại thì về dưới nút.

/// Mũi nhọn và trạng thái tách của bảng, đọc bởi phần vẽ SwiftUI.
@MainActor @Observable
final class FloatingPanelChrome {
    /// Tâm mũi nhọn tính từ mép trái bảng; `nil` khi bảng đã tách (không còn chỉ vào nút).
    var arrowX: CGFloat? = 40
}

/// Neo: một NSView trong suốt nằm sau nút (không nhận chuột), mở hay đóng bảng theo `isPresented`.
struct FloatingPanelAnchor<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let content: () -> Content

    func makeCoordinator() -> FloatingPanelCoordinator<Content> { FloatingPanelCoordinator() }

    func makeNSView(context: Context) -> AnchorView { AnchorView() }

    func updateNSView(_ view: AnchorView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onClose = { [binding = $isPresented] in
            if binding.wrappedValue { binding.wrappedValue = false }
        }
        if isPresented {
            coordinator.show(content(), anchor: view)
        } else {
            coordinator.close()
        }
    }

    static func dismantleNSView(_ view: AnchorView, coordinator: FloatingPanelCoordinator<Content>) {
        coordinator.close()
    }

    /// Không nhận chuột: nút phía trên vẫn nhận cú bấm như cũ.
    final class AnchorView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Cửa sổ của bảng: không viền, không lấy phím trừ khi gõ chữ, báo cho bộ điều phối khi người dùng bắt đầu kéo.
final class FloatingPanelWindow: NSPanel {
    /// Người dùng vừa kéo đầu bảng quá ngưỡng.
    var onUserDrag: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor final class FloatingPanelCoordinator<Content: View>: NSObject {
    /// Lề giữ bảng trong cửa sổ chính.
    static var margin: CGFloat { 8 }
    /// Khoảng từ đáy nút tới đỉnh mũi nhọn.
    static var gap: CGFloat { 2 }

    private var panel: FloatingPanelWindow?
    private var host: NSHostingController<FloatingPanelFrame<Content>>?
    private let chrome = FloatingPanelChrome()
    private weak var anchor: NSView?
    private weak var parent: NSWindow?
    private var isDetached = false
    private var observers: [NSObjectProtocol] = []
    var onClose: (() -> Void)?

    func show(_ content: Content, anchor view: NSView) {
        anchor = view
        let root = FloatingPanelFrame(chrome: chrome, content: content)
        if let host, panel != nil {
            host.rootView = root
            return
        }
        // Neo chưa vào cửa sổ (đang đổi thanh công cụ): đợi lần cập nhật sau, không mở bảng lơ lửng.
        guard let parent = view.window else { return }
        let host = NSHostingController(rootView: root)
        host.sizingOptions = [.preferredContentSize]
        let size = host.view.fittingSize
        let panel = FloatingPanelWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.contentViewController = host
        panel.onUserDrag = { [weak self] in self?.detach() }
        self.host = host
        self.panel = panel
        self.parent = parent
        isDetached = false
        chrome.arrowX = 40
        parent.addChildWindow(panel, ordered: .above)
        place()
        panel.orderFront(nil)
        observe(parent: parent, panel: panel)
    }

    func close() {
        guard let panel else { return }
        stopObserving()
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        self.panel = nil
        host = nil
    }

    /// Đặt bảng ngay dưới nút, gọn trong cửa sổ chính; mũi nhọn chỉ tâm nút.
    private func place() {
        guard !isDetached, let panel, let anchor, let parent, anchor.window === parent else { return }
        let button = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let size = panel.frame.size
        let frame = Self.frame(size: size, below: button, inside: parent.frame)
        chrome.arrowX = button.midX - frame.minX
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    /// Khung bảng (toạ độ màn hình) dưới nút `button`, ép nằm trong `window` với lề `margin`.
    static func frame(size: CGSize, below button: CGRect, inside window: CGRect) -> CGRect {
        let lowest = window.minX + margin
        let highest = max(lowest, window.maxX - margin - size.width)
        let x = min(max(button.midX - size.width / 2, lowest), highest)
        return CGRect(x: x, y: button.minY - gap - size.height, width: size.width, height: size.height)
    }

    /// Người dùng kéo đầu bảng: rời cửa sổ chính, bỏ mũi nhọn, thành cửa sổ nổi đứng riêng.
    private func detach() {
        guard !isDetached, let panel else { return }
        isDetached = true
        parent?.removeChildWindow(panel)
        chrome.arrowX = nil
        panel.invalidateShadow()
    }

    private func observe(parent: NSWindow, panel: NSWindow) {
        let center = NotificationCenter.default
        for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification] {
            observers.append(
                center.addObserver(forName: name, object: parent, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.place() }
                })
        }
        // Nội dung đổi cao (đổi tên khe, hàng đặt nhanh xuống hai dòng): đặt lại cho đỉnh bảng vẫn sát nút.
        observers.append(
            center.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.place() }
            })
        // Cửa sổ chính đóng (thoát app, đổi chế độ): đóng bảng theo.
        observers.append(
            center.addObserver(forName: NSWindow.willCloseNotification, object: parent, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated {
                    self?.close()
                    self?.onClose?()
                }
            })
    }

    private func stopObserving() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
    }
}

/// Khung vẽ của bảng: mũi nhọn (khi còn neo) trên thân bo góc 10 nền `bgOverlay`, viền sáng mảnh như NSPopover.
struct FloatingPanelFrame<Content: View>: View {
    let chrome: FloatingPanelChrome
    let content: Content

    static var arrowHeight: CGFloat { 8 }
    static var arrowWidth: CGFloat { 16 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                Color.clear.frame(height: Self.arrowHeight)
                if let x = chrome.arrowX {
                    PanelArrow()
                        .fill(Palette.bgOverlay)
                        .frame(width: Self.arrowWidth, height: Self.arrowHeight)
                        .offset(x: x - Self.arrowWidth / 2)
                }
            }
            content
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        }
        .fixedSize()
    }
}

/// Mũi nhọn chỉ lên.
struct PanelArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Vùng kéo ở đầu bảng: kéo quá 3 điểm thì bảng tách (lần đầu) rồi đi theo chuột. Tự theo chuột thay vì `performDrag` để
/// cú bấm chắc chắn thuộc về bảng (Mac Studio 30/12: kéo đầu NSPopover thì cú bấm rơi xuống cửa sổ chính).
struct FloatingPanelDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSView {
        /// Ngưỡng chuột phải đi được trước khi coi là kéo (một cú bấm thường không làm bảng tách).
        static let threshold: CGFloat = 3
        private var start: NSPoint?
        private var origin: NSPoint?
        private var dragging = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }

        override func mouseDown(with event: NSEvent) {
            start = NSEvent.mouseLocation
            origin = window?.frame.origin
            dragging = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start, let origin, let window else { return }
            let now = NSEvent.mouseLocation
            let dx = now.x - start.x
            let dy = now.y - start.y
            if !dragging {
                guard hypot(dx, dy) > Self.threshold else { return }
                dragging = true
                NSCursor.closedHand.set()
                (window as? FloatingPanelWindow)?.onUserDrag?()
            }
            window.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
        }

        override func mouseUp(with event: NSEvent) {
            if dragging { NSCursor.openHand.set() }
            start = nil
            origin = nil
            dragging = false
        }
    }
}
