import SwiftUI

/// Chữ đổi theo đồng hồ (giờ đang chạy, thời gian còn lại) mà không làm SwiftUI dàn lại cả cửa sổ mỗi nhịp.
///
/// Chỗ đứng do `widthSample` quyết định, không đổi theo nội dung; chữ đang chạy vẽ trong một `Canvas` phủ lên chỗ đó,
/// nên mỗi nhịp chỉ vẽ lại ô nhỏ này. Trước 26/12, một `Text` đổi nội dung 4 lần mỗi giây trong `TimelineView` làm
/// `NSHostingView` của cửa sổ chính dàn lại toàn bộ: phát nhạc tốn 43–46% CPU trên Mac Studio, khựng 0,3–0,5 giây
/// khoảng 30 giây một lần (đo với `TC_DIAG_NO_CLOCKS=1`: 7,3%, không khựng).
struct TickingText: View {
    let interval: TimeInterval
    let font: Font
    let color: Color
    /// Chuỗi rộng nhất có thể hiện (ví dụ `"00:00"` cho đồng hồ phút:giây), để giữ chỗ cố định.
    let widthSample: String
    var alignment: HorizontalAlignment = .leading
    /// Màu đổi theo giờ (ví dụ quá giờ thì vàng); `nil` thì dùng `color`.
    var tint: ((Date) -> Color)? = nil
    let text: (Date) -> String

    var body: some View {
        Text(verbatim: widthSample)
            .font(font)
            .lineLimit(1)
            .fixedSize()
            .hidden()
            .overlay {
                TimelineView(DiagnosticSwitches.periodic(by: interval)) { context in
                    let value = text(context.date)
                    let style = tint?(context.date) ?? color
                    Canvas { graphics, size in
                        let resolved = graphics.resolve(Text(verbatim: value).font(font).foregroundStyle(style))
                        let x: CGFloat =
                            switch alignment {
                            case .trailing: size.width
                            case .center: size.width / 2
                            default: 0
                            }
                        let anchor: UnitPoint =
                            switch alignment {
                            case .trailing: .trailing
                            case .center: .center
                            default: .leading
                            }
                        graphics.draw(resolved, at: CGPoint(x: x, y: size.height / 2), anchor: anchor)
                    }
                }
            }
    }

    /// Mẫu bề rộng cho chuỗi số: mọi chữ số thành `0` (phông số đều nét nên rộng bằng nhau).
    static func digitSample(_ text: String) -> String {
        String(text.map { $0.isNumber ? "0" : $0 })
    }
}

/// Vạch tiến độ vẽ trong `Canvas` theo đồng hồ: không đổi bố cục mỗi nhịp như `frame(width:)` (xem ``TickingText``).
struct TickingProgressStripe: View {
    let interval: TimeInterval
    let track: Color
    let fill: Color
    let fraction: (Date) -> Double

    var body: some View {
        TimelineView(DiagnosticSwitches.periodic(by: interval)) { context in
            let value = min(max(0, fraction(context.date)), 1)
            Canvas { graphics, size in
                graphics.fill(Path(CGRect(origin: .zero, size: size)), with: .color(track))
                graphics.fill(
                    Path(CGRect(x: 0, y: 0, width: size.width * value, height: size.height)), with: .color(fill))
            }
        }
    }
}
