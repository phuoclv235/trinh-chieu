/// Cách một Cầu nối vào phòng (TZ.18 mục 3.6). `account`: bằng ZAK như TZ.17; `guest`: như khách (đường đã đo).
public enum ZoomJoinIdentity: String, Sendable, Codable {
    case account
    case guest
}

/// Một bước vào phòng của đội hình gửi.
public struct ZoomSendJoinStep: Sendable, Hashable {
    public var role: ZoomBridgeRole
    public var name: String
    public var identity: ZoomJoinIdentity
    /// Kể từ lúc Cầu nối Chính vào phòng xong.
    public var delay: Duration
    /// Chỉ Cầu nối Chính nối tiếng.
    public var connectsAudio: Bool
    /// Chỉ Cầu nối Chính nhận hình.
    public var receivesVideo: Bool

    public init(
        role: ZoomBridgeRole, name: String, identity: ZoomJoinIdentity, delay: Duration, connectsAudio: Bool,
        receivesVideo: Bool
    ) {
        self.role = role
        self.name = name
        self.identity = identity
        self.delay = delay
        self.connectsAudio = connectsAudio
        self.receivesVideo = receivesVideo
    }
}

/// Kế hoạch vào phòng: Cầu nối Chính trước; Cầu nối gửi chỉ vào sau khi Chính đã ở trong phòng, cách nhau 2 giây.
/// Chính không vào được thì không Cầu nối gửi nào vào (bên chạy kế hoạch lo việc đó).
public enum ZoomSendJoinPlan {
    /// Khoảng cách giữa hai Cầu nối gửi.
    public static let spacing: Duration = .seconds(2)

    public static func steps(
        lineup: ZoomSendLineup, base: String, cameraNames: [InputSourceID: String], mainIdentity: ZoomJoinIdentity,
        sendIdentity: ZoomJoinIdentity = .guest, reserved: Set<String>
    ) -> [ZoomSendJoinStep] {
        let names = lineup.names(base: base, cameraNames: cameraNames, reserved: reserved)
        var steps: [ZoomSendJoinStep] = []
        var sends = 0
        for role in lineup.activeRoles {
            switch role {
            case .main:
                steps.append(
                    ZoomSendJoinStep(
                        role: .main, name: base, identity: mainIdentity, delay: .zero, connectsAudio: true,
                        receivesVideo: true))
            case .send(let number):
                steps.append(
                    ZoomSendJoinStep(
                        role: role, name: names[number] ?? role.participantName(base: base), identity: sendIdentity,
                        delay: spacing * sends, connectsAudio: false, receivesVideo: false))
                sends += 1
            case .grid:
                continue
            }
        }
        return steps
    }
}

/// Lý do một Cầu nối gửi bị từ chối.
public enum ZoomSendRejection: Sendable, Hashable {
    case signInRequired
    case removedByHost
    case roomLocked
    case other
}

/// Trạng thái một dòng gửi.
public enum ZoomSendLineStatus: Sendable, Hashable {
    /// Dòng tắt, hoặc chưa vào phòng.
    case off
    case joining
    /// Đang ở phòng chờ, cần chủ phòng cho vào.
    case waitingRoom
    /// Đã vào, chờ Zoom cho gửi.
    case waitingToSend
    case sending(width: Int, height: Int, tier: ZoomSendTier)
    /// Đang gửi thẻ tên vì camera chưa sẵn sàng.
    case sourceMissing
    case rejected(ZoomSendRejection)
    /// Hết lượt thử lại.
    case failed

    /// Câu hướng dẫn cho giao diện; `nil` khi không cần chú ý.
    public func guidance(name: String) -> String? {
        switch self {
        case .waitingRoom:
            return UIText.s("Đang ở phòng chờ. Nhờ chủ phòng cho \u{201C}%@\u{201D} vào", "\(name)")
        case .rejected(.signInRequired):
            return UIText.t(
                "Phòng chỉ cho người đã đăng nhập. Tắt mục đó trong cài đặt phòng Zoom, hoặc chỉ gửi một luồng")
        case .rejected(.removedByHost):
            return UIText.s("Chủ phòng đã mời \u{201C}%@\u{201D} ra. Hệ thống không tự vào lại", "\(name)")
        case .rejected(.roomLocked):
            return UIText.t("Phòng đã khoá")
        case .rejected(.other):
            return UIText.s("Zoom từ chối \u{201C}%@\u{201D}", "\(name)")
        case .failed:
            return UIText.s("\u{201C}%@\u{201D} không vào được phòng sau nhiều lần thử", "\(name)")
        case .sourceMissing:
            return UIText.s("Camera của \u{201C}%@\u{201D} chưa sẵn sàng: đang gửi thẻ tên", "\(name)")
        case .off, .joining, .waitingToSend, .sending:
            return nil
        }
    }

    /// Bị chủ phòng mời ra thì không tự vào lại (khác với sập).
    public var allowsAutomaticRejoin: Bool {
        self != .rejected(.removedByHost)
    }

    var isSending: Bool {
        if case .sending = self { return true }
        return false
    }

    var needsAttention: Bool {
        switch self {
        case .waitingRoom, .rejected, .failed: return true
        default: return false
        }
    }
}

/// Tóm tắt đội hình gửi cho ô Zoom.
public struct ZoomSendSummary: Sendable, Hashable {
    /// Số dòng đang bật.
    public let activeCount: Int
    public let sendingCount: Int
    public let needsAttention: Bool

    public init(lineup: ZoomSendLineup, statuses: [ZoomBridgeRole: ZoomSendLineStatus]) {
        let roles = lineup.activeRoles
        activeCount = roles.count
        sendingCount = roles.filter { statuses[$0]?.isSending == true }.count
        needsAttention = roles.contains { statuses[$0]?.needsAttention == true }
    }

    /// "Đang gửi 3 luồng", "Đang gửi 2 trên 3 luồng", "Không gửi".
    public var title: String {
        if sendingCount == 0 { return UIText.t("Không gửi") }
        if sendingCount == activeCount { return UIText.s("Đang gửi %@ luồng", "\(sendingCount)") }
        return UIText.s("Đang gửi %@ trên %@ luồng", "\(sendingCount)", "\(activeCount)")
    }
}
