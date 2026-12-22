/// Bậc vẽ của các Hình chia sẻ (TX.1 mục 3.3): chỉ hạ nhịp, không hạ cỡ, để app nhận không phải dựng lại nguồn.
public enum SharedOutputTier: Int, Sendable, Comparable, Codable {
    /// Tạm dừng: app nhận giữ khung cuối.
    case paused = 0
    /// 15 khung mỗi giây.
    case reduced = 10
    /// Nhịp đã chọn (30 hoặc 60).
    case full = 20

    public static func < (lhs: SharedOutputTier, rhs: SharedOutputTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Nhịp thật của bậc với nhịp đã chọn `chosen`.
    public func frameRate(chosen: Int) -> Int {
        switch self {
        case .paused: return 0
        case .reduced: return min(chosen, 15)
        case .full: return chosen
        }
    }
}

/// Bộ canh Hình chia sẻ: nhường màn LED khi máy bận (TX.1 mục 3.3). Dùng chung thước ``OutputPressure`` với luồng gửi
/// Zoom phụ và tách nền. Thuần: thời điểm do bên gọi đưa vào. Không bao giờ hạ màn LED, không tự bật chia sẻ khi người
/// dùng đã tắt (bên gọi chỉ hỏi bộ canh khi công tắc bật).
public struct SharedOutputGovernor: Sendable {
    /// `strained` liền ngần này thì hạ `full` xuống `reduced`.
    static let reduceAfter: Duration = .seconds(3)
    /// Ở `reduced` mà vẫn `strained` ngần này, hay `overloaded` ngần này, thì tạm dừng.
    static let pauseAfterReduced: Duration = .seconds(10)
    static let pauseWhenOverloaded: Duration = .seconds(2)
    /// Chờ yên trước khi nâng một bậc; nâng hụt thì gấp đôi, tối đa ``maximumRaiseWait``.
    static let initialRaiseWait: Duration = .seconds(30)
    static let maximumRaiseWait: Duration = .seconds(600)
    /// Phải hạ lại trong ngần này sau khi nâng là nâng hụt.
    static let failedRaiseWindow: Duration = .seconds(15)

    public private(set) var tier: SharedOutputTier = .full
    private var strainedSince: Duration?
    private var overloadedSince: Duration?
    private var calmSince: Duration?
    private var lastChange: Duration?
    private var lastRaise: Duration?
    private var lastNow: Duration?
    private var raiseWait = initialRaiseWait

    public init() {}

    /// Lời báo cho màn điều khiển, `nil` khi chạy đủ nhịp.
    public var notice: String? { SharedOutputText.governorNotice(tier) }

    /// Bật lại công tắc, đổi cài đặt hay người dùng bấm "Chạy lại": về đủ nhịp, quên đồng hồ.
    public mutating func reset(now: Duration) {
        tier = .full
        strainedSince = nil
        overloadedSince = nil
        calmSince = nil
        lastChange = nil
        lastRaise = nil
        raiseWait = Self.initialRaiseWait
        lastNow = now
    }

    /// Gọi mỗi giây khi có Hình chia sẻ đang vẽ. Trả `true` khi bậc đổi.
    @discardableResult
    public mutating func observe(pressure: OutputPressure, now: Duration) -> Bool {
        if let lastNow, now < lastNow {
            strainedSince = nil
            overloadedSince = nil
            calmSince = nil
            lastChange = nil
            lastRaise = nil
        }
        lastNow = now
        strainedSince = pressure >= .strained ? (strainedSince ?? now) : nil
        overloadedSince = pressure == .overloaded ? (overloadedSince ?? now) : nil
        calmSince = pressure == .normal ? (calmSince ?? now) : nil

        if let since = overloadedSince, now - since >= Self.pauseWhenOverloaded, tier > .paused {
            return lower(to: .paused, now: now)
        }
        if let since = strainedSince {
            switch tier {
            case .full where now - since >= Self.reduceAfter:
                return lower(to: .reduced, now: now)
            case .reduced:
                let start = max(since, lastChange ?? since)
                if now - start >= Self.pauseAfterReduced { return lower(to: .paused, now: now) }
            default:
                break
            }
            return false
        }
        guard tier < .full, let calm = calmSince, now - calm >= raiseWait else { return false }
        tier = tier == .paused ? .reduced : .full
        lastChange = now
        lastRaise = now
        calmSince = now
        return true
    }

    private mutating func lower(to target: SharedOutputTier, now: Duration) -> Bool {
        if let lastRaise, now - lastRaise < Self.failedRaiseWindow {
            raiseWait = min(raiseWait * 2, Self.maximumRaiseWait)
        }
        lastRaise = nil
        tier = target
        lastChange = now
        calmSince = nil
        return true
    }
}
