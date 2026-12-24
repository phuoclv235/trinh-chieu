import CoreModel
import SwiftUI

/// Sáu lớp của ô Lớp đang lên màn, theo thứ tự hàng (T1.25): Âm thanh trên đầu, rồi chồng hình từ trên xuống.
enum LayerTagKind: String, CaseIterable, Sendable {
    case audio
    case overlay
    case clip
    case zoom
    case slide
    case background

    /// Lớp hình của nhãn; Âm thanh không phải lớp hình.
    var layer: LayerKind? {
        switch self {
        case .audio: nil
        case .overlay: .overlay
        case .clip: .clip
        case .zoom: .zoom
        case .slide: .slide
        case .background: .background
        }
    }

    init?(layer: LayerKind) {
        switch layer {
        case .overlay: self = .overlay
        case .clip: self = .clip
        case .zoom: self = .zoom
        case .slide: self = .slide
        case .background: self = .background
        case .message, .mask: return nil
        }
    }

    /// Tên lớp trên giao diện.
    var title: String {
        switch self {
        case .audio: String(localized: "Âm thanh")
        case .overlay: String(localized: "Lớp phủ")
        case .clip: String(localized: "Clip/Ảnh")
        case .zoom: "Zoom"
        case .slide: String(localized: "Trang chiếu")
        case .background: String(localized: "Nền")
        }
    }

    /// Màu nhãn lớp (`--ly-*` ở `design/tokens.css`): dùng lại màu đoạn, chỉ cho biểu tượng nhỏ, không tô nền.
    var color: Color {
        switch self {
        case .audio: Palette.layerAudio
        case .overlay: Palette.layerOverlay
        case .clip: Palette.layerClip
        case .zoom: Palette.layerZoom
        case .slide: Palette.layerSlide
        case .background: Palette.layerBackground
        }
    }
}

/// Biểu tượng riêng của từng lớp, mang màu lớp (mẫu `design/live-glance.html`, nhãn `.ly`). Vẽ trên lưới 16 × 16, nét
/// 1,5; khung chữ nhật chung cho các lớp hình, mỗi lớp một dấu bên trong: lớp phủ khung nét đứt và thanh tên, clip
/// tam giác phát, trang chiếu hai dòng chữ, nền núi và mặt trời, Zoom máy quay, âm thanh loa.
struct LayerTag: View {
    let kind: LayerTagKind
    var size: CGFloat = 15
    /// Lớp trống: nhãn mờ một nửa.
    var dimmed = false

    var body: some View {
        Canvas { context, canvas in
            let scale = canvas.width / 16
            let transform = CGAffineTransform(scaleX: scale, y: scale)
            let stroke = StrokeStyle(lineWidth: 1.5 * scale, lineCap: .round, lineJoin: .round)
            let shading = GraphicsContext.Shading.color(kind.color)
            for part in Self.parts(kind) {
                let path = part.path.applying(transform)
                switch part.style {
                case .stroke:
                    context.stroke(path, with: shading, style: stroke)
                case .dashed:
                    var dashed = stroke
                    dashed.lineCap = .butt
                    dashed.dash = [2 * scale, 1.8 * scale]
                    context.stroke(path, with: shading, style: dashed)
                case .fill:
                    context.fill(path, with: shading)
                }
            }
        }
        .frame(width: size, height: size)
        .opacity(dimmed ? 0.5 : 1)
        .accessibilityHidden(true)
    }

    private enum Style { case stroke, dashed, fill }

    private struct Part {
        let path: Path
        let style: Style
    }

    private static let frame = Path(
        roundedRect: CGRect(x: 1.75, y: 2.75, width: 12.5, height: 10.5), cornerRadius: 2)

    private static func parts(_ kind: LayerTagKind) -> [Part] {
        switch kind {
        case .overlay:
            return [
                Part(path: frame, style: .dashed),
                Part(
                    path: Path(roundedRect: CGRect(x: 3.6, y: 8.9, width: 6.4, height: 2.6), cornerRadius: 0.6),
                    style: .fill),
            ]
        case .clip:
            return [
                Part(path: frame, style: .stroke),
                Part(path: polygon([(6.6, 5.7), (6.6, 10.3), (10.4, 8)]), style: .fill),
            ]
        case .slide:
            return [
                Part(path: frame, style: .stroke),
                Part(path: line([(5, 6.4), (11, 6.4)]), style: .stroke),
                Part(path: line([(4.2, 9.4), (11.8, 9.4)]), style: .stroke),
            ]
        case .background:
            return [
                Part(path: frame, style: .stroke),
                Part(path: line([(2.2, 11.6), (5.8, 8.2), (8.4, 10.4), (10.4, 8.8), (13.8, 11.4)]), style: .stroke),
                Part(path: Path(ellipseIn: CGRect(x: 9.6, y: 4.8, width: 2, height: 2)), style: .fill),
            ]
        case .zoom:
            return [
                Part(
                    path: Path(roundedRect: CGRect(x: 1.75, y: 4, width: 8.6, height: 8), cornerRadius: 2),
                    style: .stroke),
                Part(path: polygon([(10.35, 7), (14.25, 4.8), (14.25, 11.2), (10.35, 9)]), style: .stroke),
            ]
        case .audio:
            var waves = Path()
            waves.move(to: CGPoint(x: 11, y: 5.8))
            waves.addQuadCurve(to: CGPoint(x: 11, y: 10.2), control: CGPoint(x: 12.5, y: 8))
            waves.move(to: CGPoint(x: 12.8, y: 4))
            waves.addQuadCurve(to: CGPoint(x: 12.8, y: 12), control: CGPoint(x: 15.5, y: 8))
            return [
                Part(
                    path: polygon([(3, 6.2), (3, 9.8), (5.3, 9.8), (8.5, 12.5), (8.5, 3.5), (5.3, 6.2)]),
                    style: .stroke),
                Part(path: waves, style: .stroke),
            ]
        }
    }

    private static func line(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        return path
    }

    private static func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
        var path = line(points)
        path.closeSubpath()
        return path
    }
}
