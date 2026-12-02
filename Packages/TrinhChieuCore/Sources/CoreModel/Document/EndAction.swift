import Foundation

// Tệp nguy hiểm: định dạng tệp (trường `endAction` của `media/<id>.json`; docs/dinh-dang-tep.md mục 16).

/// Khi phát hết (T1.19): việc một video làm với lớp của nó khi chạy tới cuối. Chỉ đụng đúng lớp đó, không bao giờ đổi
/// trang. Mã hoá JSON với khoá phân biệt `"type"`: `{"type":"loop"}`, `{"type":"hold"}`, `{"type":"clear"}`,
/// `{"type":"cue","mediaID":"<mã>"}`.
public enum EndAction: Sendable, Hashable, Codable {
    /// Lặp: nền chuyển động.
    case loop
    /// Dừng ở khung cuối: clip nội dung; màn không tự đổi.
    case hold
    /// Trả lớp: lớp mờ dần theo ``ShowSettings/clearFadeDuration``; nền về theo trang, lớp phủ trống.
    case clear
    /// Phát tiếp media này trên cùng lớp ("cue clip khác").
    case cue(MediaID)

    /// Video không tiếng dài tới chừng này giây (kể cả) thì mặc định là nền chuyển động (Lặp).
    public static let backgroundLoopMaxDuration: Double = 90

    /// Mặc định khi media chưa đặt gì (đặc tả T1.19 mục 5). Hàm thuần, tính lúc chạy, không ghi xuống tệp: đổi ngưỡng
    /// thì mọi media chưa đặt tay đều theo.
    ///
    /// - Video có tiếng: Dừng ở khung cuối.
    /// - Video dài hơn ``backgroundLoopMaxDuration`` (kể cả không tiếng): Dừng ở khung cuối.
    /// - Còn lại (không tiếng hoặc chưa biết có tiếng, tới ngưỡng hoặc chưa biết thời lượng): Lặp, đúng hành vi trước
    ///   T1.19 cho media đã nhập.
    /// - Ảnh, âm thanh: không áp dụng; trả Dừng ở khung cuối (ảnh không hết, lớp Âm thanh có quy tắc riêng).
    public static func suggested(kind: MediaKind, duration: Double?, hasAudio: Bool?) -> EndAction {
        guard kind == .video else {
            return .hold
        }
        if hasAudio == true {
            return .hold
        }
        if let duration, duration.isFinite, duration > backgroundLoopMaxDuration {
            return .hold
        }
        return .loop
    }

    /// Bản dùng được cho media `owner`: "Phát tiếp" trỏ về chính nó là Lặp.
    public func normalized(for owner: MediaID) -> EndAction {
        if case .cue(owner) = self {
            return .loop
        }
        return self
    }

    /// Media đích của "Phát tiếp", nếu có.
    public var cueTarget: MediaID? {
        if case .cue(let target) = self {
            return target
        }
        return nil
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case mediaID
    }

    private enum Kind: String, Codable {
        case loop
        case hold
        case clear
        case cue
    }

    /// `type` lạ (bản Hệ thống mới hơn ghi) ném lỗi; nơi đọc (``MediaAssetInfo``) bỏ qua thành `nil`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .loop:
            self = .loop
        case .hold:
            self = .hold
        case .clear:
            self = .clear
        case .cue:
            self = .cue(try container.decode(MediaID.self, forKey: .mediaID))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .loop:
            try container.encode(Kind.loop, forKey: .type)
        case .hold:
            try container.encode(Kind.hold, forKey: .type)
        case .clear:
            try container.encode(Kind.clear, forKey: .type)
        case .cue(let target):
            try container.encode(Kind.cue, forKey: .type)
            try container.encode(target, forKey: .mediaID)
        }
    }
}
