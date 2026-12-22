import Foundation

/// Ai chọn "Độ trễ phát" của một máy con đường xa (TM.16).
public enum NodePlayoutMode: String, Sendable, Hashable, Codable, CaseIterable {
    /// "Tự chỉnh": Hệ thống chọn theo đường truyền (mặc định).
    case auto
    /// Người điều khiển kéo thanh trượt.
    case manual
}

/// Máy chủ chọn độ trễ phát của một máy con (TM.16, mục 5), thuần: mỗi máy con một bộ, tầng ứng dụng gọi vài giây một lần
/// rồi đưa kết quả vào ``NodeHub/setPlayout(_:for:)``.
///
/// - Mạng nội bộ: luôn 0.
/// - Tự chỉnh, không LIVE: theo đề nghị khi chênh từ ``minChange`` về cùng một phía suốt ``settleAfter`` giây.
/// - Tự chỉnh, đang LIVE: chỉ tăng, mỗi lần tối đa ``maxRaise``, cách nhau ít nhất ``raiseInterval`` giây.
/// - Chỉnh tay: không tự đổi, chỉ báo mức nên dùng khi đang đặt thấp.
public struct NodePlayoutAdvisor: Sendable {
    /// Khoảng chọn được cho máy con đường xa (mili giây).
    public static let range = 500...3000
    /// Sàn khi tự chỉnh: che được hai lần TCP gửi lại liên tiếp.
    public static let defaultDelayMs = 1000
    public static let step = 100
    /// Dư cho nén, giải nén, hàng chờ gửi (giây).
    static let processing: TimeInterval = 0.25
    static let jitterFactor = 4.0
    /// Số khứ hồi dư cho TCP gửi lại.
    static let retransmitRoundTrips = 2.0
    public static let minChange = 200
    public static let settleAfter: TimeInterval = 30
    public static let raiseThreshold = 300
    public static let raiseAfter: TimeInterval = 10
    public static let maxRaise = 500
    public static let raiseInterval: TimeInterval = 30

    public enum Reason: Sendable, Hashable {
        /// Giữ nguyên.
        case unchanged
        /// Đặt lần đầu, hay về 0 vì nối lại bằng mạng nội bộ.
        case linkChanged
        /// Theo đề nghị khi không LIVE.
        case settled
        /// Tăng vì đường yếu khi đang LIVE ("Đã tăng lên 1,6 giây vì đường yếu").
        case weakLink
    }

    public struct Advice: Sendable, Hashable {
        public var delayMs: Int
        public var reason: Reason
        /// Chỉnh tay mà thấp so với đường truyền: mức nên dùng (mili giây).
        public var recommendedMs: Int?

        public init(delayMs: Int, reason: Reason = .unchanged, recommendedMs: Int? = nil) {
            self.delayMs = delayMs
            self.reason = reason
            self.recommendedMs = recommendedMs
        }
    }

    /// Đề nghị đang lệch về phía nào so với độ trễ hiện tại, từ lúc nào, và đề nghị cao nhất trong thời gian đó.
    private struct Trend: Sendable {
        var rising: Bool
        var since: Date
        var highest: Int
    }

    private var trend: Trend?
    private var raiseSince: Date?
    private var raisedAt: Date?

    public init() {}

    /// Mức đường truyền cần, làm tròn lên bội ``step``, kẹp trong ``range`` (chưa áp sàn ``defaultDelayMs``).
    public static func required(_ stats: NodeLinkStats) -> Int {
        let seconds =
            stats.roundTrip / 2 + jitterFactor * stats.jitter + processing + retransmitRoundTrips * stats.roundTrip
        guard seconds.isFinite, seconds < Double(range.upperBound) / 1000 else {
            return range.upperBound
        }
        // Trừ phần lẻ của số thực để đúng bội thì không bị đẩy lên bội kế.
        let steps = Int((seconds * 1000 / Double(step) - 1e-6).rounded(.up))
        return min(max(steps * step, range.lowerBound), range.upperBound)
    }

    /// Đề nghị cho máy con đường xa khi tự chỉnh.
    public static func suggestion(_ stats: NodeLinkStats) -> Int {
        max(required(stats), defaultDelayMs)
    }

    /// Một lần xét. `stats` `nil` khi máy con chưa đo; `current` là độ trễ đang đặt (0 khi chưa đặt; khi chỉnh tay là số
    /// người điều khiển chọn).
    public mutating func update(
        link: NodeLink, stats: NodeLinkStats?, current: Int, mode: NodePlayoutMode, isLive: Bool, now: Date
    ) -> Advice {
        guard link == .far else {
            self = NodePlayoutAdvisor()
            return Advice(delayMs: 0, reason: current == 0 ? .unchanged : .linkChanged)
        }
        guard current >= Self.range.lowerBound else {
            trend = nil
            raiseSince = nil
            return Advice(delayMs: stats.map(Self.suggestion) ?? Self.defaultDelayMs, reason: .linkChanged)
        }
        if mode == .manual {
            trend = nil
            raiseSince = nil
            let needed = stats.map(Self.required) ?? 0
            return Advice(delayMs: current, recommendedMs: needed > current ? needed : nil)
        }
        guard let stats else {
            return Advice(delayMs: current)
        }
        let suggested = Self.suggestion(stats)
        if isLive {
            trend = nil
            return raise(stats, suggested: suggested, current: current, now: now)
        }
        raiseSince = nil
        return settle(suggested, current: current, now: now)
    }

    private mutating func settle(_ suggested: Int, current: Int, now: Date) -> Advice {
        guard abs(suggested - current) >= Self.minChange else {
            trend = nil
            return Advice(delayMs: current)
        }
        let rising = suggested > current
        var next = trend ?? Trend(rising: rising, since: now, highest: suggested)
        if next.rising != rising || now < next.since {
            next = Trend(rising: rising, since: now, highest: suggested)
        }
        next.highest = max(next.highest, suggested)
        guard now.timeIntervalSince(next.since) >= Self.settleAfter else {
            trend = next
            return Advice(delayMs: current)
        }
        trend = nil
        return Advice(delayMs: next.highest, reason: .settled)
    }

    private mutating func raise(_ stats: NodeLinkStats, suggested: Int, current: Int, now: Date) -> Advice {
        if suggested > current + Self.raiseThreshold {
            raiseSince = raiseSince.map { min($0, now) } ?? now
        } else {
            raiseSince = nil
        }
        let sinceRaise = raisedAt.map { now.timeIntervalSince($0) } ?? .infinity
        let slow = raiseSince.map { now.timeIntervalSince($0) >= Self.raiseAfter } ?? false
        // Lần đứng còn nằm trong cửa sổ đếm của máy con sau khi đã tăng vì nó: chờ hết cửa sổ mới tính lần nữa.
        let stalled = stats.stalls >= NodeLinkGrading.weakStalls && sinceRaise >= NodeLinkMeter.stallWindow
        guard slow || stalled, sinceRaise >= Self.raiseInterval || sinceRaise < 0, current < Self.range.upperBound
        else {
            return Advice(delayMs: current)
        }
        raiseSince = nil
        raisedAt = now
        // Luồng đứng dù số đo còn tốt: số đo không thấy hết đường truyền, tăng trọn một nấc.
        let step = stalled ? Self.maxRaise : min(suggested - current, Self.maxRaise)
        return Advice(delayMs: min(current + step, Self.range.upperBound), reason: .weakLink)
    }
}
