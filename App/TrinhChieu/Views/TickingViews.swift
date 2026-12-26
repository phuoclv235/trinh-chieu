import AppKit
import SwiftUI

/// Ô vẽ theo đồng hồ nằm ngoài đồ thị SwiftUI: một `NSView` tự hẹn giờ và tự vẽ lại bằng Core Graphics.
///
/// Đo trên Mac Studio 26/12: mọi nhịp của một `TimelineView` (kể cả khi chỉ vẽ lại `Canvas`) đều bắt `NSHostingView`
/// của cửa sổ chính cập nhật cả đồ thị và dàn lại cửa sổ (`NSWindow.layoutIfNeeded`), nên phát nhạc với dải tua 4 nhịp
/// mỗi giây vẫn tốn 35% CPU. Ở đây nhịp chỉ gọi `needsDisplay` của ô này: SwiftUI không biết gì, cửa sổ không dàn lại.
///
/// Mốc nhịp khớp mốc chung như ``AlignedSchedule`` (các đồng hồ cùng nhịp đổi cùng lúc). Bật `TC_DIAG_NO_CLOCKS` thì
/// mỗi giờ một nhịp. Ô rời cửa sổ thì dừng hẹn giờ.
struct TickingCanvas: NSViewRepresentable {
    let interval: TimeInterval
    /// Vẽ lúc `date` vào khung `size` (gốc toạ độ ở góc trên trái).
    let draw: @MainActor (CGContext, CGSize, Date) -> Void

    func makeNSView(context: Context) -> TickingCanvasView {
        let view = TickingCanvasView()
        view.interval = interval
        view.drawer = draw
        return view
    }

    func updateNSView(_ view: TickingCanvasView, context: Context) {
        view.drawer = draw
        view.interval = interval
        view.needsDisplay = true
    }
}

final class TickingCanvasView: NSView {
    var drawer: (@MainActor (CGContext, CGSize, Date) -> Void)?
    var interval: TimeInterval = 1 {
        didSet {
            guard interval != oldValue else { return }
            restartTimer()
        }
    }
    private var timer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    /// Chỉ để xem: bấm, rê chuột đi qua tới giao diện bên dưới.
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        restartTimer()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let drawer else { return }
        drawer(context, bounds.size, Date())
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = nil
        guard window != nil else { return }
        let step = DiagnosticSwitches.noClocks ? 3_600 : max(0.05, interval.isFinite ? interval : 1)
        let now = Date().timeIntervalSinceReferenceDate
        let first = Date(timeIntervalSinceReferenceDate: ((now / step).rounded(.down) + 1) * step)
        let timer = Timer(fire: first, interval: step, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsDisplay = true }
        }
        timer.tolerance = min(0.05, step * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

}

/// Chữ đổi theo đồng hồ (giờ đang chạy, thời gian còn lại), vẽ trong ``TickingCanvas``: mỗi nhịp không đụng SwiftUI.
///
/// Chỗ đứng cố định theo `widthSample` (đo bằng chính phông vẽ), không đổi theo nội dung.
struct TickingText: View {
    let interval: TimeInterval
    let font: NSFont
    let color: Color
    /// Chuỗi rộng nhất có thể hiện (ví dụ `"00:00"` cho đồng hồ phút:giây), để giữ chỗ cố định.
    let widthSample: String
    var alignment: HorizontalAlignment = .leading
    /// Giãn chữ (điểm), như `tracking` của SwiftUI.
    var tracking: CGFloat = 0
    /// Màu đổi theo giờ (ví dụ quá giờ thì vàng); `nil` thì dùng `color`.
    var tint: ((Date) -> Color)? = nil
    let text: (Date) -> String

    var body: some View {
        let size = Self.measure(widthSample, font: font, tracking: tracking)
        let font = font
        let tracking = tracking
        let alignment = alignment
        let color = color
        let tint = tint
        let text = text
        TickingCanvas(interval: interval) { context, box, date in
            let string = NSAttributedString(
                string: text(date),
                attributes: [
                    .font: font, .kern: tracking, .foregroundColor: NSColor(tint?(date) ?? color),
                ])
            let width = ceil(string.size().width)
            let x: CGFloat =
                switch alignment {
                case .trailing: box.width - width
                case .center: (box.width - width) / 2
                default: 0
                }
            // `draw(_:)` của ô đã đặt ngữ cảnh vẽ hiện tại (lật trục như `isFlipped`), chữ vẽ thẳng vào đó.
            _ = context
            string.draw(at: CGPoint(x: x, y: (box.height - size.height) / 2))
        }
        .frame(width: size.width, height: size.height)
    }

    /// Cỡ khung cho chuỗi mẫu, làm tròn lên điểm ảnh.
    static func measure(_ sample: String, font: NSFont, tracking: CGFloat) -> CGSize {
        let size = NSAttributedString(string: sample, attributes: [.font: font, .kern: tracking]).size()
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    /// Mẫu bề rộng cho chuỗi số: mọi chữ số thành `0` (phông số đều nét nên rộng bằng nhau).
    static func digitSample(_ text: String) -> String {
        String(text.map { $0.isNumber ? "0" : $0 })
    }

    /// Phông số đều nét của hệ thống, như `Font.system(size:weight:design: .monospaced)`.
    static func mono(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }
}

/// Vạch tiến độ vẽ trong ``TickingCanvas``: mỗi nhịp không dàn lại cửa sổ như `frame(width:)` đổi theo giờ.
struct TickingProgressStripe: View {
    let interval: TimeInterval
    let track: Color
    let fill: Color
    var fillTint: ((Date) -> Color)? = nil
    let fraction: (Date) -> Double

    var body: some View {
        let track = NSColor(track).cgColor
        let fill = fill
        let fillTint = fillTint
        let fraction = fraction
        TickingCanvas(interval: interval) { context, size, date in
            let value = fraction(date)
            let clamped = value.isFinite ? min(max(0, value), 1) : 0
            context.setFillColor(track)
            context.fill(CGRect(origin: .zero, size: size))
            context.setFillColor(NSColor(fillTint?(date) ?? fill).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: size.width * clamped, height: size.height))
        }
    }
}
