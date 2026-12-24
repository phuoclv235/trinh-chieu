import Foundation

/// Canh tiếng gửi lên phòng Zoom từ phía Hệ thống (sự cố 16/12 và 17/12/2026: phòng Zoom mất tiếng giữa buổi mà màn
/// điều khiển không báo gì). Cầu nối tự gắn lại micro ảo; kiểu này chỉ quyết khi nào màn điều khiển phải báo và báo gì.
/// Không đọc đồng hồ thật.
public struct ZoomAudioSendWatch: Sendable, Equatable {
    /// Chưa vào trạng thái gửi quá ngần này (kể từ lúc muốn gửi trong phòng, hay từ lần đổi trạng thái cuối) thì báo.
    public static let grace: Duration = .seconds(8)

    /// Điều màn điều khiển cần báo.
    public enum Problem: Sendable, Equatable {
        /// Cầu nối thấy tiếng ngừng (Zoom không nhận gói, đổi phòng) và đang tự gắn lại micro ảo.
        case recovering(reason: String?)
        /// Không gắn được micro ảo (mã lỗi SDK).
        case failed(code: Int?)
        /// Thiếu loa câm (BlackHole) nên Cầu nối không nối tiếng được.
        case noMuteSpeaker
        /// Đã quá ``ZoomAudioSendWatch/grace`` mà Zoom vẫn chưa cho gửi.
        case notSending

        /// Lời báo trên thanh cảnh báo của màn điều khiển.
        public var message: String {
            switch self {
            case .recovering(let reason):
                let cause =
                    switch reason {
                    case "roomChange": UIText.t("Cầu nối vừa bị chuyển phòng (phòng phụ)")
                    case "stalled": UIText.t("Zoom ngừng nhận tiếng")
                    default: UIText.t("tiếng chưa lên phòng")
                    }
                return UIText.s(
                    "Tiếng gửi Zoom bị ngắt: %@. Hệ thống đang tự gắn lại micro ảo của Cầu nối.", "\(cause)")
            case .failed(let code):
                let suffix = code.map { UIText.s(" (mã %@)", "\($0)") } ?? ""
                return UIText.s(
                    "Cầu nối không gắn được micro ảo%@; Hệ thống đang thử lại. Phòng Zoom chưa có tiếng.", "\(suffix)")
            case .noMuteSpeaker:
                return UIText.t(
                    "Không gửi được tiếng lên Zoom: thiếu loa câm (BlackHole) cho Cầu nối. Phòng Zoom chưa có tiếng.")
            case .notSending:
                return UIText.t(
                    "Phòng Zoom chưa nhận tiếng của Hệ thống. Xem chủ phòng có tắt micro hay xếp Cầu nối vào phòng ")
                    + UIText.t("phụ không; Hệ thống đang tự gắn lại.")
            }
        }
    }

    private var state: String?
    private var since: Duration?
    /// Lý do (`failure`) và mã (`code`) của tin `sendAudio` cuối, ghi bằng ``noteDetail(reason:code:)``.
    private var lastReason: String?
    private var lastCode: Int?

    public init() {}

    /// Ghi kèm lý do và mã của tin `sendAudio` vừa tới.
    public mutating func noteDetail(reason: String?, code: Int?) {
        lastReason = reason
        lastCode = code
    }

    /// Gọi mỗi nhịp kiểm (mỗi giây). `state` là tin `sendAudio` cuối của Cầu nối (`nil` khi chưa có tin nào).
    /// Trả `nil` khi không cần báo.
    public mutating func update(wanted: Bool, inMeeting: Bool, state: String?, at now: Duration) -> Problem? {
        guard wanted, inMeeting else {
            self.state = nil
            since = nil
            return nil
        }
        if since == nil || state != self.state {
            self.state = state
            since = now
        }
        switch state {
        case "sending":
            return nil
        case "recovering":
            return .recovering(reason: lastReason)
        case "noMuteSpeaker":
            return .noMuteSpeaker
        case "failed":
            return .failed(code: lastCode)
        default:
            guard let since, now - since >= Self.grace else { return nil }
            return .notSending
        }
    }
}
