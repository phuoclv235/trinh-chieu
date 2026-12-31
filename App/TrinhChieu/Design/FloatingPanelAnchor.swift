import AppKit
import SwiftUI

// Bảng nổi neo dưới nút thanh công cụ, dùng chung cho Đồng hồ (Phuoc 2026-12-30 "Bảng nổi cho đồng hồ đếm ngược luôn",
// chọn A của mẫu `design/timers-popover.html`: kéo ra được thành cửa sổ nổi riêng) và Kiểm tra (mẫu
// `design/status-popover.html`, không kéo ra; trước dùng NSPopover, đổi sang đây 31/12 cho cùng một mũi nhọn rõ).
//
// Không dùng NSPopover vì Mac Studio thử 30/12 thấy hai lỗi: NSPopover chỉ giữ bảng
// trong màn hình nên nút sát góc phải làm bảng thò 149 điểm ra ngoài cửa sổ ở khổ 1180; và kéo đầu bảng để tách không
// chắc ăn (cú bấm rơi xuống cửa sổ chính). Ở đây bảng là một NSPanel không viền, con của cửa sổ chính:
// - Đặt ngay dưới nút, ép nằm gọn trong cửa sổ (lề 8 điểm); mũi nhọn vẽ liền với nền, luôn chỉ đúng tâm nút dù bảng bị đẩy sang trái.
//   Cửa sổ chính dời hay đổi cỡ thì bảng đi theo.
// - Kéo vùng đầu bảng (`FloatingPanelDragArea`) quá 3 điểm: bảng rời cửa sổ chính, mất mũi nhọn, thành cửa sổ nổi trên
//   cùng, đặt đâu cũng được. Tự theo chuột (không dựa vào `performDrag`), nên đầu bảng luôn nhận cú bấm.
// - `takesKeyOnClick == false` (Đồng hồ): bấm nút trong bảng không lấy phím khỏi cửa sổ chính, nên Space, mũi tên, F1… vẫn điều khiển
//   trình chiếu ngay sau khi bấm bảng. Bảng chỉ nhận phím khi gõ chữ (đổi tên khe: `beginTyping`, `endTyping`); lúc đó
//   Esc huỷ gõ. `takesKeyOnClick == true` (Kiểm tra): bấm vào bảng là bảng nhận phím, Esc đóng bảng như bản NSPopover.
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
    /// Cho kéo đầu bảng (`FloatingPanelDragArea`) để tách thành cửa sổ nổi riêng.
    var detachable = true
    /// Bấm vào bảng là bảng nhận phím (Esc đóng được); `false` thì phím ở lại cửa sổ chính trừ lúc gõ chữ.
    var takesKeyOnClick = false
    let content: () -> Content

    func makeCoordinator() -> FloatingPanelCoordinator<Content> { FloatingPanelCoordinator() }

    func makeNSView(context: Context) -> AnchorView { AnchorView() }

    func updateNSView(_ view: AnchorView, context: Context) {
        let coordinator = context.coordinator
        coordinator.detachable = detachable
        coordinator.takesKeyOnClick = takesKeyOnClick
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

    /// Cửa sổ chính để trả phím về sau khi gõ chữ xong.
    weak var home: NSWindow?

    /// Bảng đang hiện dưới con trỏ chuột (Kiểm tra và Đồng hồ có thể cùng mở; người dùng vừa bấm vào bảng cần gõ).
    @MainActor static var underMouse: FloatingPanelWindow? {
        let panels = NSApp.windows.compactMap { $0 as? FloatingPanelWindow }.filter(\.isVisible)
        let mouse = NSEvent.mouseLocation
        return panels.first { $0.frame.contains(mouse) } ?? panels.first
    }

    /// Bắt đầu gõ chữ trong bảng (đổi tên khe): lấy phím ngay, khỏi phải bấm thêm lần nữa (Mac Studio 31/12).
    @MainActor static func beginTyping() {
        guard let panel = underMouse, !panel.isKeyWindow else { return }
        panel.makeKey()
    }

    /// Gõ xong: trả phím về cửa sổ chính để Space, mũi tên điều khiển trình chiếu tiếp.
    @MainActor static func endTyping() {
        guard let panel = NSApp.keyWindow as? FloatingPanelWindow else { return }
        panel.home?.makeKey()
    }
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
    var detachable = true
    var takesKeyOnClick = false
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
        panel.becomesKeyOnlyIfNeeded = !takesKeyOnClick
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        panel.contentViewController = host
        panel.onUserDrag = detachable ? { [weak self] in self?.detach() } : nil
        panel.home = parent
        self.host = host
        self.panel = panel
        self.parent = parent
        isDetached = false
        chrome.arrowX = 40
        parent.addChildWindow(panel, ordered: .above)
        // `addChildWindow` và `removeChildWindow` đưa mức cửa sổ về thường (Mac Studio 31/12: bảng tách có level 0, bấm
        // cửa sổ chính là bị che): đặt lại `.floating` sau mỗi lần.
        panel.level = .floating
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
        panel.level = .floating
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

/// Khung vẽ của bảng: thân bo góc 10 nền `bgOverlay` liền với mũi nhọn (khi còn neo) thành một hình, viền sáng mảnh như
/// NSPopover. Mũi nhọn là một phần của nền (không phải hình rời nằm ngoài khung), nên luôn hiện (Mac Studio 31/12: bản
/// trước không thấy mũi nhọn ở cỡ nào).
struct FloatingPanelFrame<Content: View>: View {
    let chrome: FloatingPanelChrome
    let content: Content

    // Mũi nhọn cao 10, chân 20 (Mac Studio 31/12: bản 8 × 16 cùng màu nền gần như không thấy); viền sáng 14% liền một
    // nét từ thân lên mũi nhọn, rõ hơn viền 8% của NSPopover.
    static var arrowHeight: CGFloat { 10 }
    static var arrowWidth: CGFloat { 20 }
    static var radius: CGFloat { 10 }

    var body: some View {
        let shape = CalloutShape(
            arrowX: chrome.arrowX, arrowWidth: Self.arrowWidth, arrowHeight: Self.arrowHeight, radius: Self.radius)
        content
            .clipShape(RoundedRectangle(cornerRadius: Self.radius))
            .padding(.top, Self.arrowHeight)
            .background(shape.fill(Palette.bgOverlay))
            .overlay(shape.inset(by: 0.5).stroke(Color.white.opacity(0.14), lineWidth: 1))
            .fixedSize()
    }
}

/// Thân bo góc với mũi nhọn chỉ lên ở `arrowX` (tính từ mép trái); `arrowX == nil` thì chỉ còn thân, phần trên trống.
struct CalloutShape: InsettableShape {
    var arrowX: CGFloat?
    var arrowWidth: CGFloat
    var arrowHeight: CGFloat
    var radius: CGFloat
    /// Thụt vào cho nét viền nằm trọn trong khung (nửa nét ngoài không bị cắt ở đỉnh mũi nhọn).
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> CalloutShape {
        var shape = self
        shape.insetAmount += amount
        return shape
    }

    func path(in frame: CGRect) -> Path {
        let rect = frame.insetBy(dx: insetAmount, dy: insetAmount)
        let radius = max(0, self.radius - insetAmount)
        let arrowX = self.arrowX.map { $0 - insetAmount }
        let body = CGRect(
            x: rect.minX, y: rect.minY + arrowHeight, width: rect.width, height: rect.height - arrowHeight)
        guard let arrowX else { return Path(roundedRect: body, cornerRadius: radius) }
        // Một đường viền liền (thân + mũi nhọn), để nét viền không cắt ngang chân mũi nhọn. Mũi nhọn tránh hai góc bo.
        let half = arrowWidth / 2
        let x = min(max(rect.minX + arrowX, body.minX + radius + half), body.maxX - radius - half)
        var path = Path()
        path.move(to: CGPoint(x: body.minX + radius, y: body.minY))
        path.addLine(to: CGPoint(x: x - half, y: body.minY))
        path.addLine(to: CGPoint(x: x, y: rect.minY))
        path.addLine(to: CGPoint(x: x + half, y: body.minY))
        path.addArc(
            tangent1End: CGPoint(x: body.maxX, y: body.minY), tangent2End: CGPoint(x: body.maxX, y: body.maxY),
            radius: radius)
        path.addArc(
            tangent1End: CGPoint(x: body.maxX, y: body.maxY), tangent2End: CGPoint(x: body.minX, y: body.maxY),
            radius: radius)
        path.addArc(
            tangent1End: CGPoint(x: body.minX, y: body.maxY), tangent2End: CGPoint(x: body.minX, y: body.minY),
            radius: radius)
        path.addArc(
            tangent1End: CGPoint(x: body.minX, y: body.minY), tangent2End: CGPoint(x: body.maxX, y: body.minY),
            radius: radius)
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
