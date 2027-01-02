import Foundation

/// Cầu nối đang ở phòng phụ (breakout room) của Zoom hay không, theo tin `room` của Cầu nối. Thử thật 2/1/2027: chủ phòng
/// không cho tự về phòng chính thì Cầu nối ở lại phòng phụ, ô Zoom ghi "Đã vào phòng, chưa có ai bật camera", người điều
/// khiển không biết là đang ở phòng phụ.
public enum ZoomBreakoutPresence: Equatable, Sendable {
    /// Ở phòng chính (hay chưa vào phòng).
    case none
    /// Vừa bị xếp vào phòng phụ, Cầu nối đang tự về phòng chính.
    case returning
    /// Ở lại phòng phụ: chủ phòng không cho tự về, hoặc thử hết cách vẫn không về được.
    case held
    /// Vừa về phòng chính, Cầu nối đang xin lại quyền ghi, chưa có hình (thử thật 2/1/2027: khoảng 2 giây ô Zoom báo
    /// "cần quyền ghi cục bộ" rồi "chưa có ai bật camera" dù đang về). Cầu nối tự bỏ sau ``regainWindow``.
    case regaining

    /// Quá lâu sau khi về mà vẫn chưa có hình thì thôi báo "đang nhận lại hình", về lời báo thường.
    public static let regainWindow: Duration = .seconds(8)

    /// Đang ở phòng phụ (chưa về phòng chính).
    public var inBreakout: Bool { self == .returning || self == .held }

    /// Trạng thái sau một tin `room` (`state`, `code` như Cầu nối gửi).
    public func after(room state: String?, code: Int?) -> ZoomBreakoutPresence {
        switch state {
        case "switched":
            // 14 vào phòng phụ, 16 vào hậu trường hội thảo; 15, 17 là ra.
            switch code {
            case 14, 16: return .returning
            case 15, 17: return inBreakout ? .regaining : .none
            default: return self
            }
        case "stuckInBreakout": return .held
        case "rejoinMain": return .regaining
        default: return self
        }
    }

    /// Câu cho khung ô Zoom khi chưa có hình; `nil` ở phòng chính.
    public var message: String? {
        switch self {
        case .none: nil
        case .returning: UIText.t("Đang ở phòng phụ, Hệ thống đang đưa Oneway Studio về phòng chính…")
        case .held: UIText.t("Đang ở phòng phụ, chờ chủ phòng đưa về phòng chính.")
        case .regaining: UIText.t("Đã về phòng chính, đang nhận lại hình…")
        }
    }
}
