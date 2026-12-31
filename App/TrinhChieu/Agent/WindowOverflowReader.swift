import AppKit
import SwiftUI

/// Đo phần một khung tràn quá mép phải của cửa sổ (điểm). Màn Trực tiếp ở bề rộng nhỏ nhất có thể rộng hơn cửa sổ;
/// thẻ nổi gắn ở mép phải dùng số này để lùi vào cho nút luôn bấm được. Không tràn thì 0.
struct WindowOverflowReader: NSViewRepresentable {
    let onChange: @MainActor (CGFloat) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.onChange = onChange
        view.measureLater()
    }

    final class ReaderView: NSView {
        var onChange: (@MainActor (CGFloat) -> Void)?
        private var lastValue: CGFloat = -1
        private var resizeObserver: NSObjectProtocol?

        /// Chỉ đo, không nhận chuột. Khung này nằm sau lớp phủ phủ kín cửa sổ chính (`AgentApprovalOverlay`); NSView mặc
        /// định nhận cú bấm nên 0.9.50 nuốt mọi cú bấm dưới thanh công cụ (Phuoc 2026-12-30 "chỉ bấm được các nút trên
        /// toolbar thôi, vùng dưới không thao tác được").
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// Gỡ theo dõi khi rời cửa sổ (`window == nil`) hay sang cửa sổ khác, như `WindowConfigurator`.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
            resizeObserver = nil
            guard let window else { return }
            resizeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.measureLater() }
            }
            measureLater()
        }

        override func layout() {
            super.layout()
            measureLater()
        }

        /// Đo sau lượt dựng hiện tại, không đổi trạng thái SwiftUI giữa lúc đang dựng.
        func measureLater() {
            DispatchQueue.main.async { [weak self] in self?.measure() }
        }

        private func measure() {
            guard let window, let content = window.contentView else { return }
            let frame = convert(bounds, to: nil)
            let overflow = max(0, (frame.maxX - content.bounds.maxX).rounded(.up))
            guard overflow != lastValue else { return }
            lastValue = overflow
            onChange?(overflow)
        }
    }
}
