import Foundation

// Phép biến đổi vùng của Cảnh đầu ra (TB.1). Không đổi hợp đồng `RenderScene.swift`: chỉ tính toạ độ mới.

/// Hệ số co và độ dời đưa nội dung soạn trên khung `content` vào vùng `region` (điểm ảnh), căn giữa.
public struct RegionTransform: Sendable, Hashable {
    public var scale: Double
    public var offset: PixelPoint

    public init(scale: Double, offset: PixelPoint) {
        self.scale = scale
        self.offset = offset
    }

    /// Đồng nhất: không co, không dời.
    public static let identity = RegionTransform(scale: 1, offset: .zero)

    /// `k = min(R.w / C.w, R.h / C.h)` cho `.fit` và `.stretch`, `max` cho `.fill`; dời để căn giữa trong `region`.
    /// Khung nội dung không hợp lệ (không dương) thì đồng nhất.
    public init(content: PixelSize, region: PixelRect, fit: ContentFit) {
        guard content.width > 0, content.height > 0, content.width.isFinite, content.height.isFinite else {
            self = .identity
            return
        }
        let horizontal = region.width / content.width
        let vertical = region.height / content.height
        let scale = fit == .fill ? max(horizontal, vertical) : min(horizontal, vertical)
        let x = region.x + (region.width - content.width * scale) / 2
        let y = region.y + (region.height - content.height * scale) / 2
        self.init(scale: scale, offset: PixelPoint(x: x, y: y))
    }

    public var isIdentity: Bool {
        scale == 1 && offset == .zero
    }
}

/// Làm tròn tới 1/1000 điểm ảnh để giá trị ổn định giữa các máy và trong ảnh chụp cảnh.
@inline(__always) func snapped(_ value: Double) -> Double {
    let result = (value * 1000).rounded() / 1000
    return result == 0 ? 0 : result
}

extension PixelRect {
    /// Nhân `scale` rồi dời `offset`. Cạnh làm tròn tới 1/1000 điểm ảnh; rộng, cao tính từ hai cạnh đã làm tròn.
    public func transformed(scale: Double, offset: PixelPoint) -> PixelRect {
        let minX = snapped(x * scale + offset.x)
        let minY = snapped(y * scale + offset.y)
        let maxX = snapped((x + width) * scale + offset.x)
        let maxY = snapped((y + height) * scale + offset.y)
        return PixelRect(x: minX, y: minY, width: snapped(maxX - minX), height: snapped(maxY - minY))
    }
}

extension ResolvedTextStyle {
    /// Mọi kích thước tính bằng điểm ảnh nhân `scale`: cỡ chữ, giãn chữ, độ dày viền, độ nhoè và độ lệch bóng,
    /// lề và bo góc nền chữ. Khoảng cách dòng là bội số nên giữ nguyên.
    public func scaled(by scale: Double) -> ResolvedTextStyle {
        guard scale != 1 else {
            return self
        }
        var style = self
        style.fontSize = snapped(fontSize * scale)
        style.letterSpacing = snapped(letterSpacing * scale)
        style.stroke.width = snapped(stroke.width * scale)
        style.shadow.radius = snapped(shadow.radius * scale)
        style.shadow.offset = PixelPoint(x: snapped(shadow.offset.x * scale), y: snapped(shadow.offset.y * scale))
        let padding = box.padding
        style.box.padding = EdgeInsets(
            top: snapped(padding.top * scale), right: snapped(padding.right * scale),
            bottom: snapped(padding.bottom * scale), left: snapped(padding.left * scale))
        style.box.cornerRadius = snapped(box.cornerRadius * scale)
        return style
    }
}

extension TextBlock {
    /// Khối chữ với kiểu đã nhân `scale` (xem ``ResolvedTextStyle/scaled(by:)``).
    public func scaled(by scale: Double) -> TextBlock {
        var block = self
        block.style = style.scaled(by: scale)
        return block
    }
}

extension RenderItem {
    /// Mục sau phép co `scale` rồi dời `offset`: khung của mọi mục, và kích thước chữ của khối chữ.
    /// `scale` không dương hoặc không phải số thì giữ nguyên mục. `scale == 1` và không dời thì trả đúng mục cũ.
    public func transformed(scale: Double, offset: PixelPoint) -> RenderItem {
        guard scale > 0, scale.isFinite, offset.x.isFinite, offset.y.isFinite else {
            return self
        }
        guard scale != 1 || offset != .zero else {
            return self
        }
        switch self {
        case .color(let color, let frame):
            return .color(color, frame: frame.transformed(scale: scale, offset: offset))
        case .image(let media, let frame, let fit):
            return .image(media, frame: frame.transformed(scale: scale, offset: offset), fit: fit)
        case .video(let video, let frame, let fit):
            return .video(video, frame: frame.transformed(scale: scale, offset: offset), fit: fit)
        case .text(let block, let frame):
            return .text(block.scaled(by: scale), frame: frame.transformed(scale: scale, offset: offset))
        case .input(let input, let frame, let fit):
            return .input(input, frame: frame.transformed(scale: scale, offset: offset), fit: fit)
        }
    }

    /// Như ``transformed(scale:offset:)`` với một ``RegionTransform``.
    public func transformed(by transform: RegionTransform) -> RenderItem {
        transformed(scale: transform.scale, offset: transform.offset)
    }
}
