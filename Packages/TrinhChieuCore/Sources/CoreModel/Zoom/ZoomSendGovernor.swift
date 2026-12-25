/// Bậc gửi của một luồng phụ (TZ.18 mục 3.5). Chỉ hạ tần số khung, không hạ cỡ hình: Zoom chỉ nhận vài cỡ nhất định.
/// Giá trị cách quãng để chèn bậc mới mà không đổi giá trị đã lưu.
public enum ZoomSendTier: Int, Sendable, Comparable, Codable {
    /// Tạm tắt hình của dòng (người dự còn trong phòng).
    case paused = 0
    /// 8 khung mỗi giây.
    case low = 10
    /// 15 khung mỗi giây.
    case reduced = 20
    /// 25 khung mỗi giây.
    case full = 30

    public static func < (lhs: ZoomSendTier, rhs: ZoomSendTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var frameRate: Double {
        switch self {
        case .paused: return 0
        case .low: return 8
        case .reduced: return 15
        case .full: return 25
        }
    }

    var lower: ZoomSendTier {
        switch self {
        case .full: return .reduced
        case .reduced: return .low
        case .low, .paused: return .paused
        }
    }

    var higher: ZoomSendTier {
        switch self {
        case .paused: return .low
        case .low: return .reduced
        case .reduced, .full: return .full
        }
    }
}

/// Tham số của bộ điều tiết.
public struct ZoomSendTuning: Sendable, Equatable {
    /// Bậc khởi đầu của luồng phụ.
    public var startTier: ZoomSendTier
    /// Số dòng tối đa (kể cả dòng đầu).
    public var maxLines: Int

    public init(startTier: ZoomSendTier = .full, maxLines: Int = ZoomSendLineup.maxLines) {
        self.startTier = startTier
        self.maxLines = maxLines
    }

    public static let standard = ZoomSendTuning()
}

/// Lời báo của bộ điều tiết cho ô Zoom.
public enum ZoomSendNotice: Sendable, Hashable {
    case reduced(ZoomBridgeRole)
    case paused(ZoomBridgeRole)

    public func text(name: String) -> String {
        switch self {
        case .reduced: return UIText.s("Luồng \u{201C}%@\u{201D} đang gửi ít khung hơn vì máy bận", "\(name)")
        case .paused:
            return UIText.s(
                "Luồng \u{201C}%@\u{201D} tạm tắt hình vì máy bận. Hệ thống tự bật lại khi máy rảnh", "\(name)")
        }
    }
}

/// Bộ điều tiết luồng gửi phụ (TZ.18 mục 3.5): nhường LED khi máy bận. Dòng đầu (hình gửi chính) luôn `full`. Thuần:
/// thời điểm do bên gọi đưa vào.
public struct ZoomSendGovernor: Sendable {
    /// Áp lực `strained` hay tồn khung kéo dài ngần này thì hạ một bậc.
    static let lowerAfter: Duration = .seconds(5)
    /// `overloaded` ngần này thì mọi dòng phụ xuống `low`; thêm ``pauseAfterEmergency`` nữa thì `paused`.
    static let emergencyAfter: Duration = .seconds(2)
    static let pauseAfterEmergency: Duration = .seconds(3)
    /// Hai lần đổi bậc thường cách nhau ít nhất ngần này.
    static let minimumGap: Duration = .seconds(2)
    /// Chờ yên trước khi nâng; nâng hụt thì gấp đôi, tối đa ``maximumRaiseWait``.
    static let initialRaiseWait: Duration = .seconds(30)
    static let maximumRaiseWait: Duration = .seconds(600)
    /// Phải hạ lại trong ngần này sau khi nâng là nâng hụt.
    static let failedRaiseWindow: Duration = .seconds(15)
    /// Số khung tồn mỗi giây của một dòng phụ coi là kẹt.
    static let backlogLimit = 5

    private let secondaries: [ZoomBridgeRole]
    private var tiers: [ZoomBridgeRole: ZoomSendTier]
    private var strainedSince: Duration?
    private var overloadedSince: Duration?
    private var calmSince: Duration?
    private var backlogSince: [ZoomBridgeRole: Duration] = [:]
    private var lastChange: Duration?
    private var lastRaise: Duration?
    private var lastNow: Duration?
    private var raiseWait = initialRaiseWait
    private var emergencyPaused = false
    private let startTier: ZoomSendTier

    public init(roles: [ZoomBridgeRole], tuning: ZoomSendTuning = .standard) {
        secondaries = Array(roles.filter(\.isSend).sorted().prefix(max(0, tuning.maxLines - 1)))
        startTier = tuning.startTier
        tiers = Dictionary(secondaries.map { ($0, tuning.startTier) }, uniquingKeysWith: { first, _ in first })
    }

    /// Bậc của một vai; `.main` luôn `full`.
    public func tier(of role: ZoomBridgeRole) -> ZoomSendTier {
        role.isSend ? tiers[role] ?? startTier : .full
    }

    public func frameRate(of role: ZoomBridgeRole) -> Double {
        tier(of: role).frameRate
    }

    /// Lời báo: dòng đang tạm tắt trước, rồi dòng đang gửi ít khung.
    public var notice: ZoomSendNotice? {
        if let role = secondaries.first(where: { tiers[$0] == .paused }) {
            return .paused(role)
        }
        if let role = secondaries.first(where: { (tiers[$0] ?? .full) < .full }) {
            return .reduced(role)
        }
        return nil
    }

    /// Bắt đầu lại (cuộc họp mới): mọi dòng về bậc khởi đầu, quên đồng hồ.
    public mutating func reset(now: Duration) {
        for role in secondaries {
            tiers[role] = startTier
        }
        clearTimers()
        lastChange = nil
        lastRaise = nil
        raiseWait = Self.initialRaiseWait
        lastNow = now
    }

    /// `backlog`: số khung của từng dòng bị bỏ vì Cầu nối chưa kịp nhận trong 1 giây gần nhất.
    public mutating func observe(pressure: OutputPressure, backlog: [ZoomBridgeRole: Int], now: Duration) {
        guard !secondaries.isEmpty else { return }
        if let lastNow, now < lastNow {
            // Đồng hồ đi lùi: quên các mốc, giữ bậc.
            clearTimers()
            lastChange = nil
            lastRaise = nil
        }
        lastNow = now
        track(pressure: pressure, backlog: backlog, now: now)
        if emergency(now: now) { return }
        if let lastChange, now - lastChange < Self.minimumGap { return }
        if lowerForBacklog(now: now) || lowerForStrain(now: now) { return }
        raise(now: now)
    }

    // MARK: - Các bước

    private mutating func track(pressure: OutputPressure, backlog: [ZoomBridgeRole: Int], now: Duration) {
        strainedSince = pressure >= .strained ? (strainedSince ?? now) : nil
        overloadedSince = pressure == .overloaded ? (overloadedSince ?? now) : nil
        if pressure != .overloaded { emergencyPaused = false }
        var anyBacklog = false
        for role in secondaries {
            if (backlog[role] ?? 0) > Self.backlogLimit {
                backlogSince[role] = backlogSince[role] ?? now
            } else {
                backlogSince[role] = nil
            }
            if (backlog[role] ?? 0) > 0 { anyBacklog = true }
        }
        calmSince = pressure == .normal && !anyBacklog ? (calmSince ?? now) : nil
    }

    /// Quá tải: mọi dòng phụ xuống `low` sau 2 giây, `paused` sau thêm 3 giây. Không theo khoảng cách 2 giây.
    private mutating func emergency(now: Duration) -> Bool {
        guard let since = overloadedSince, now - since >= Self.emergencyAfter else { return false }
        let target: ZoomSendTier = now - since >= Self.emergencyAfter + Self.pauseAfterEmergency ? .paused : .low
        if target == .paused, emergencyPaused { return true }
        var changed = false
        for role in secondaries where (tiers[role] ?? startTier) > target {
            tiers[role] = target
            changed = true
        }
        if target == .paused { emergencyPaused = true }
        if changed { noteLowered(now: now) }
        return true
    }

    private mutating func lowerForBacklog(now: Duration) -> Bool {
        for role in secondaries.reversed() {
            guard let since = backlogSince[role], now - since >= Self.lowerAfter,
                let tier = tiers[role], tier > .paused
            else { continue }
            tiers[role] = tier.lower
            backlogSince[role] = now
            noteLowered(now: now)
            return true
        }
        return false
    }

    /// Hạ một bậc cho dòng phụ cuối cùng còn trên `paused` (dòng 3 trước, rồi dòng 2).
    private mutating func lowerForStrain(now: Duration) -> Bool {
        guard let since = strainedSince, now - since >= Self.lowerAfter,
            let role = secondaries.last(where: { (tiers[$0] ?? startTier) > .paused }),
            let tier = tiers[role]
        else { return false }
        tiers[role] = tier.lower
        strainedSince = now
        noteLowered(now: now)
        return true
    }

    /// Nâng một bậc cho dòng phụ đầu tiên chưa `full` (dòng 2 trước).
    private mutating func raise(now: Duration) {
        guard let since = calmSince, now - since >= raiseWait,
            let role = secondaries.first(where: { (tiers[$0] ?? startTier) < .full }),
            let tier = tiers[role]
        else { return }
        tiers[role] = tier.higher
        lastRaise = now
        lastChange = now
        calmSince = now
    }

    private mutating func noteLowered(now: Duration) {
        if let lastRaise, now - lastRaise <= Self.failedRaiseWindow {
            raiseWait = min(raiseWait * 2, Self.maximumRaiseWait)
            self.lastRaise = nil
        }
        lastChange = now
        calmSince = nil
    }

    private mutating func clearTimers() {
        strainedSince = nil
        overloadedSince = nil
        calmSince = nil
        backlogSince = [:]
        emergencyPaused = false
    }
}
