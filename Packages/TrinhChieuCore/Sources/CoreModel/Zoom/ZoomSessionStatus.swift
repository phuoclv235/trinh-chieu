import Foundation

/// Lỗi không tự hết của một lần nối phòng (mỗi loại một lời báo riêng, bảng 5.4 của kế hoạch TZ.5).
public enum ZoomFailure: Sendable, Hashable, Codable {
    /// Client ID hoặc Client Secret sai.
    case invalidCredentials
    /// Số phòng sai hoặc phòng chưa mở.
    case meetingNotFound
    case wrongPasscode
    /// Lời gọi tới Zoom quá 15 giây.
    case timedOut
    /// Cầu nối chết quá 3 lần trong 60 giây (``ZoomBridgeRestartPolicy``).
    case bridgeCrashedRepeatedly
    /// Bản cài chưa có thành phần Cầu nối Zoom (SDK tải riêng).
    case bridgeMissing
    /// Gói Cầu nối trên máy khác phiên bản bản Hệ thống này cần (TZ.16).
    case bridgeOutdated
    /// Không có thiết bị loa câm cho SDK: không nối tiếng, để SDK khỏi phát tiếng Zoom ra loa thật.
    case silentOutputMissing
    /// Mã lỗi khác của SDK.
    case sdk(code: Int)
}

/// Vì sao một Cầu nối đang ở ``ZoomSessionStatus/reconnecting(attempt:)``.
public enum ZoomReconnectCause: Sendable, Hashable {
    /// Tiến trình Cầu nối dừng, Hệ thống đang chạy lại nó.
    case bridgeRestart
    /// Cầu nối vẫn chạy, Zoom tự nối lại phòng (mạng chập chờn).
    case meeting
}

/// Trạng thái phiên Zoom của một Cầu nối, và của cả phiên khi gộp nhiều Cầu nối (TZ.6).
public enum ZoomSessionStatus: Sendable, Hashable {
    /// Chưa dán Client ID, Client Secret.
    case notConfigured
    case idle
    case joining
    case waitingRoom
    /// Đã vào phòng, chờ máy quản lý phòng cho quyền ghi cục bộ (hoặc làm đồng chủ phòng).
    case needsRecordingPermission
    case receiving
    case permissionRevoked
    case reconnecting(attempt: Int)
    case meetingEnded
    case sdkOutdated
    case failed(ZoomFailure)

    /// Mức nặng để gộp: số nhỏ nặng hơn, trạng thái nặng nhất của các Cầu nối là trạng thái chung.
    public var severity: Int {
        switch self {
        case .failed: return 0
        case .sdkOutdated: return 1
        case .notConfigured: return 2
        case .permissionRevoked: return 3
        case .meetingEnded: return 4
        case .reconnecting: return 5
        case .needsRecordingPermission: return 6
        case .waitingRoom: return 7
        case .joining: return 8
        case .idle: return 9
        case .receiving: return 10
        }
    }

    /// Trạng thái chung của mọi Cầu nối, theo thứ tự `bridges`: nặng nhất thắng, bằng nhau thì Cầu nối đứng trước.
    /// Không có Cầu nối nào thì ``idle``.
    public static func combined(_ statuses: [(ZoomBridgeRole, ZoomSessionStatus)]) -> ZoomSessionStatus {
        var best: ZoomSessionStatus?
        for (_, status) in statuses where status.severity < (best?.severity ?? .max) {
            best = status
        }
        return best ?? .idle
    }

    /// Đổi trạng thái này có phải Cầu nối rớt hay có lại không (TR.9 PR 6, sổ sự kiện và Bảng Tình trạng).
    ///
    /// - Cầu nối chết và đang được chạy lại (`cause` là ``ZoomReconnectCause/bridgeRestart``): rớt (`false`).
    /// - Zoom tự nối lại phòng (trạng thái phòng 5 của SDK, ``ZoomReconnectCause/meeting``) khi Cầu nối vẫn chạy: không
    ///   tính (`nil`), bảng Zoom đã hiện "đang nối lại" (nhật ký máy chiếu 28/12: ghi nhầm `zoom-003` dù phòng nối lại
    ///   được ngay sau đó).
    /// - Đang nhận hình hay đang nối lại mà sang hỏng: rớt thật (nối lại thất bại).
    /// - Đang nối lại mà về nhận hình: có lại (`true`; sổ bỏ qua nếu trước đó chưa ghi rớt).
    /// - Vào, rời phòng bình thường, phòng kết thúc, đổi giữa các trạng thái chờ: không tính.
    public static func linkChange(
        from old: ZoomSessionStatus, to new: ZoomSessionStatus, cause: ZoomReconnectCause = .bridgeRestart
    ) -> Bool? {
        switch (old, new) {
        case (.receiving, .failed), (.reconnecting, .failed):
            return false
        case (.receiving, .reconnecting), (.reconnecting, .reconnecting):
            return cause == .bridgeRestart ? false : nil
        case (.reconnecting, .receiving):
            return true
        default:
            return nil
        }
    }

    /// Đang nhận được hình (bảng điều khiển hiện đèn xanh).
    public var isReceiving: Bool {
        self == .receiving
    }

    /// Lời báo cho bảng Zoom; `nil` khi không cần chú ý.
    public var message: String? {
        switch self {
        case .notConfigured:
            return UIText.t("Chưa có khoá ứng dụng Zoom. Dán Client ID và Client Secret trong Cài đặt.")
        case .idle, .receiving:
            return nil
        case .joining:
            return UIText.t("Đang vào phòng Zoom…")
        case .waitingRoom:
            return UIText.t("Đang ở phòng chờ, chờ chủ phòng cho vào. ")
                + UIText.t("Chủ phòng bấm Cho vào (Admit) với Oneway Studio; Hệ thống chờ, không tính quá hạn. ")
                + UIText.t("Đăng nhập Zoom ở Phòng Zoom để lần sau tự vào thẳng.")
        case .needsRecordingPermission:
            return UIText.t("Máy quản lý phòng cần cho Oneway Studio quyền ghi cục bộ hoặc làm đồng chủ phòng.")
        case .permissionRevoked:
            return UIText.t("Chủ phòng đã tắt quyền ghi. Hình Zoom giữ khung cuối.")
        case .reconnecting(let attempt):
            return UIText.s("Mất kết nối Zoom, đang nối lại (lần %@).", "\(max(1, attempt))")
        case .meetingEnded:
            return UIText.t("Phòng Zoom đã kết thúc.")
        case .sdkOutdated:
            return UIText.t("Cần cập nhật Hệ thống để tiếp tục nhận luồng Zoom. Tạm dùng chụp cửa sổ.")
        case .failed(let failure):
            return failure.message
        }
    }
}

extension ZoomFailure {
    /// Lời báo, không bao giờ chứa khoá hay mật khẩu.
    public var message: String {
        switch self {
        case .invalidCredentials:
            return UIText.t("Zoom không nhận khoá ứng dụng. Kiểm lại Client ID và Client Secret.")
        case .meetingNotFound:
            return UIText.t("Không tìm thấy phòng Zoom. Kiểm lại số phòng và xem phòng đã mở chưa.")
        case .wrongPasscode:
            return UIText.t("Mật khẩu phòng Zoom không đúng.")
        case .timedOut:
            return UIText.t("Zoom không trả lời sau 15 giây. Kiểm lại mạng rồi thử lại.")
        case .bridgeCrashedRepeatedly:
            return UIText.t("Cầu nối Zoom dừng nhiều lần. Hệ thống đã ngừng nối lại; dùng chụp cửa sổ Zoom.")
        case .bridgeMissing:
            return UIText.t("Máy này chưa có Cầu nối Zoom. Bấm \"Cài Cầu nối Zoom\" trong Phòng Zoom hoặc Cài đặt.")
        case .bridgeOutdated:
            return UIText.t("Cầu nối Zoom trên máy chưa khớp bản Hệ thống này. Bấm \"Cập nhật Cầu nối Zoom\".")
        case .silentOutputMissing:
            return UIText.t("Chưa có loa câm cho Zoom. Tiếng Zoom vẫn đi qua ứng dụng Zoom.")
        case .sdk(let code):
            // Mã có lời riêng (vd 63: phòng của tài khoản Zoom khác) không tự hết khi nối lại: nói rõ việc cần làm.
            return ZoomJoinError.message(for: code) ?? UIText.s("Zoom báo lỗi %@. Thử nối lại.", "\(code)")
        }
    }
}

/// Tiếng gửi lên phòng Zoom theo tin `sendAudio` của Cầu nối (TR.9 PR 8, sổ sự kiện `zoom-010`).
public enum ZoomSendAudioHealth {
    /// Trạng thái có nghĩa phòng không nhận tiếng gửi: Cầu nối đang gắn lại micro ảo hay đã hỏng.
    public static func isTrouble(_ state: String?) -> Bool {
        state == "recovering" || state == "failed"
    }

    /// Đổi trạng thái này mở một đợt tiếng gửi đứng yên: chỉ lần đầu vào `recovering`/`failed` của mỗi đợt, để sổ không
    /// ghi lặp khi Cầu nối báo lại cùng trạng thái hay chuyển giữa hai trạng thái lỗi.
    public static func troubleStarted(from old: String?, to new: String?) -> Bool {
        isTrouble(new) && !isTrouble(old)
    }
}
