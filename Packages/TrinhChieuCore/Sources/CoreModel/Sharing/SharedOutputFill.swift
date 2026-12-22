import Foundation

/// Kiểu nền của một Hình chia sẻ (TX.1, ĐC15): lớp nào của cảnh được giữ lại khi gửi sang app khác.
///
/// Khác ``asOutput`` thì bộ trộn xoá khung bằng màu trong suốt (alpha 0) thay vì đen, nên vùng không có nội dung
/// thành trong suốt. Tên case là hợp đồng với cài đặt đã lưu.
public enum SharedOutputFill: String, Sendable, Hashable, Codable, CaseIterable {
    /// Như màn chiếu: mọi lớp, nền đục như đầu ra gốc.
    case asOutput
    /// Bỏ lớp Nền (ảnh, video, màu nền); giữ Zoom, Clip, chữ, lớp phủ.
    case noBackground
    /// Chỉ chữ và lớp phủ: lớp Trang chiếu, Lớp phủ, Thông báo. Dùng để đè lời lên camera.
    case textAndOverlays

    /// Khung có vùng trong suốt (bộ trộn xoá bằng alpha 0).
    public var isTransparent: Bool { self != .asOutput }

    /// Lớp `kind` có được giữ ở kiểu nền này không. Lớp `mask` (che có chủ ý) luôn giữ.
    public func keeps(_ kind: LayerKind) -> Bool {
        switch self {
        case .asOutput:
            return true
        case .noBackground:
            return kind != .background
        case .textAndOverlays:
            switch kind {
            case .slide, .overlay, .message, .mask:
                return true
            case .background, .zoom, .clip:
                return false
            }
        }
    }
}

extension RenderScene {
    /// Cảnh chỉ còn các lớp mà `fill` giữ (TX.1). Giữ nguyên `revision`, khung vẽ, chuyển cảnh và thứ tự lớp, nên
    /// bộ trộn vẫn hoà tan đúng giữa hai cảnh. ``SharedOutputFill/asOutput`` trả lại đúng cảnh cũ.
    public func filtered(for fill: SharedOutputFill) -> RenderScene {
        guard fill != .asOutput else { return self }
        var copy = self
        copy.layers = layers.filter { fill.keeps($0.kind) }
        return copy
    }
}
