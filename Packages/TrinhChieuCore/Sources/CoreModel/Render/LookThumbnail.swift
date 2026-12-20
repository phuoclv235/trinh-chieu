import Foundation

/// Hình thu nhỏ của một Cảnh đầu ra cho ô Cảnh ở dải màn hình (T1.20 PR 4): danh sách hình chữ nhật chuẩn hoá, vẽ
/// theo thứ tự, không giải mã media nào. Chữ (trang chiếu, phụ đề) là vạch, hình (nguồn vào, clip, lớp phủ, ảnh) là
/// mảng đặc, nền mờ 35%, mảng màu theo độ đục của nó.
public enum LookThumbnail {
    /// Loại hình vẽ.
    public enum Kind: Sendable, Equatable {
        /// Nền của trang: mảng mờ.
        case backdrop
        /// Vùng mang chữ: vẽ vài vạch ngang bên trong.
        case text
        /// Vùng hình: mảng đặc.
        case picture
        /// Mảng màu.
        case fill
    }

    /// Màu tô theo loại vùng (Phuoc 2026-12-20: "Có hình preview layout khung"): ô Cảnh tô mỗi vùng một màu để nhìn
    /// là biết bố cục gồm gì. Ứng dụng đổi sang màu thật; lõi chỉ phân loại.
    public enum Tint: Sendable, Equatable {
        /// Nền (ảnh/video nền): tím.
        case background
        /// Chữ trang chiếu: trắng.
        case slide
        /// Phụ đề: vàng.
        case caption
        /// Camera: xanh dương.
        case camera
        /// Hình Zoom: xanh đậm.
        case zoom
        /// Nguồn vào khác (cửa sổ, màn hình…): xám.
        case input
        /// Clip: xanh lá.
        case clip
        /// Lớp phủ, ảnh cố định: cam nhạt.
        case overlay
        /// Mảng màu: giữ màu tối trung tính.
        case fill
    }

    /// Một hình chữ nhật trong khung 0...1 (gốc trên trái), kèm độ đục 0...1.
    public struct Shape: Sendable, Equatable {
        public var kind: Kind
        public var frame: UnitRect
        public var opacity: Double
        public var tint: Tint

        public init(kind: Kind, frame: UnitRect, opacity: Double, tint: Tint? = nil) {
            self.kind = kind
            self.frame = frame
            self.opacity = opacity
            self.tint = tint ?? Self.defaultTint(for: kind)
        }

        static func defaultTint(for kind: Kind) -> Tint {
            switch kind {
            case .backdrop: .background
            case .text: .slide
            case .picture: .input
            case .fill: .fill
            }
        }
    }

    /// Độ đục của nền.
    public static let backdropOpacity = 0.35

    /// Hình của `look`, dưới lên trên. Bỏ vùng ẩn, vùng có khung không phải số hoặc rỗng; khung kẹp trong 0...1.
    /// Cảnh không có vùng nào hiện (Toàn màn có thể chỉ có nền và chữ) vẫn trả ít nhất một hình nền.
    public static func shapes(for look: OutputLook) -> [Shape] {
        var result: [Shape] = []
        for region in look.regions where region.visible {
            guard let frame = clamped(region.frame) else { continue }
            let opacity = region.opacity.isFinite ? min(max(region.opacity, 0), 1) : 1
            switch region.component {
            case .background:
                result.append(Shape(kind: .backdrop, frame: frame, opacity: backdropOpacity * opacity))
            case .slide:
                result.append(Shape(kind: .text, frame: frame, opacity: opacity, tint: .slide))
            case .captions:
                result.append(Shape(kind: .text, frame: frame, opacity: opacity, tint: .caption))
            case .input(let id):
                result.append(Shape(kind: .picture, frame: frame, opacity: opacity, tint: tint(for: id)))
            case .clip:
                result.append(Shape(kind: .picture, frame: frame, opacity: opacity, tint: .clip))
            case .foreground, .image:
                result.append(Shape(kind: .picture, frame: frame, opacity: opacity, tint: .overlay))
            case .color(let color):
                result.append(Shape(kind: .fill, frame: frame, opacity: opacity * Double(color.alpha) / 255))
            }
        }
        if !result.contains(where: { $0.kind == .backdrop }) {
            result.insert(Shape(kind: .backdrop, frame: .full, opacity: backdropOpacity), at: 0)
        }
        return result
    }

    /// Màu của một nguồn vào: camera (tiền tố `camera-`), Zoom (tiền tố `zoom`), còn lại là nguồn vào thường.
    static func tint(for id: InputSourceID) -> Tint {
        if id.isCamera { return .camera }
        if id.rawValue.hasPrefix("zoom") { return .zoom }
        return .input
    }

    /// Khung kẹp trong 0...1; `nil` khi không phải số hoặc rỗng sau khi kẹp.
    static func clamped(_ rect: UnitRect) -> UnitRect? {
        let values = [rect.x, rect.y, rect.width, rect.height]
        guard values.allSatisfy(\.isFinite) else { return nil }
        let left = min(max(rect.x, 0), 1)
        let top = min(max(rect.y, 0), 1)
        let right = min(max(rect.x + rect.width, 0), 1)
        let bottom = min(max(rect.y + rect.height, 0), 1)
        guard right - left > 0.001, bottom - top > 0.001 else { return nil }
        return UnitRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}
