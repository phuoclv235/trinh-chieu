import Foundation

// Tệp nguy hiểm: định dạng tệp (trường `role` của `media/<id>.json`; docs/dinh-dang-tep.md mục 20).

/// Ngăn media (T1.23): lớp mà một ảnh hoặc video thuộc về trong khung Media. Bấm thẻ là lên đúng lớp này; mỗi media
/// chỉ thuộc một ngăn. Âm thanh không có ngăn (luôn ở lớp Âm thanh).
public enum MediaRole: String, Sendable, Hashable, Codable, CaseIterable {
    /// Nền: dưới chữ, ghim qua các trang.
    case background
    /// Clip: phủ kín trên chữ, dưới Lớp phủ.
    case clip
    /// Lớp phủ: trên cùng.
    case overlay

    /// Ngăn gợi ý khi media chưa được xếp tay (đặc tả T1.23 mục 4). Hàm thuần, tính lúc chạy, không ghi xuống tệp.
    ///
    /// - Âm thanh: `nil`.
    /// - Ảnh có kênh trong suốt: Lớp phủ; ảnh khác: Nền.
    /// - Video có tiếng, hoặc dài hơn ``EndAction/backgroundLoopMaxDuration``: Clip.
    /// - Video còn lại (không tiếng hoặc chưa biết, tới ngưỡng hoặc chưa biết thời lượng): Nền.
    ///
    /// `hasAlpha` chỉ biết lúc chạy (ứng dụng đọc từ ảnh); `nil` coi như không trong suốt.
    public static func suggested(kind: MediaKind, duration: Double?, hasAudio: Bool?, hasAlpha: Bool?) -> MediaRole? {
        switch kind {
        case .audio:
            return nil
        case .image:
            return hasAlpha == true ? .overlay : .background
        case .video:
            if hasAudio == true {
                return .clip
            }
            if let duration, duration.isFinite, duration > EndAction.backgroundLoopMaxDuration {
                return .clip
            }
            return .background
        }
    }

    /// Lớp trình chiếu của ngăn.
    public var layer: LayerKind {
        switch self {
        case .background: return .background
        case .clip: return .clip
        case .overlay: return .overlay
        }
    }
}

extension MediaAssetInfo {
    /// Ngăn đang có hiệu lực: xếp tay, không thì gợi ý. Âm thanh luôn `nil` (kể cả tệp lạ có ghi `role`).
    public func effectiveRole(hasAlpha: Bool?) -> MediaRole? {
        guard kind != .audio else { return nil }
        return role ?? MediaRole.suggested(kind: kind, duration: duration, hasAudio: hasAudio, hasAlpha: hasAlpha)
    }
}
