import Foundation

/// Bộ điều khiển trần tốc độ gửi một máy con đường xa (TM.17, mục 4). Dấu hiệu cứng (hàng chờ bỏ dữ liệu, luồng đứng) đưa
/// trần về sức đường thật đo được; dấu hiệu mềm (mất gói, khứ hồi tăng) nhân 0,7; đường sạch thì tăng dần, nhanh khi còn xa
/// mức tốt gần nhất. Thuần, gọi mỗi giây; mỗi máy con một bộ. Mọi con số tốc độ nằm ở ``NodeFarAssumptions``.
public struct NodeFarRateController: Sendable {
    /// Sau mỗi lần giảm giữ nguyên ít nhất chừng này giây.
    public static let decreaseHold: TimeInterval = NodeFarAssumptions.decreaseHold
    /// Trong lúc giữ, hàng chờ còn bỏ dữ liệu thì được giảm tiếp sau chừng này giây.
    public static let hardDecreaseInterval: TimeInterval = NodeFarAssumptions.hardDecreaseInterval
    /// Tăng sau chừng này giây liền không có dấu hiệu nghẽn, rồi cách nhau ``fastIncreaseInterval`` khi trần còn dưới
    /// ``NodeFarAssumptions/fastIncreaseShare`` của ``goodLimit``, ``increaseInterval`` khi đã trên mức đó.
    public static let cleanBeforeIncrease: TimeInterval = 30
    public static let increaseInterval: TimeInterval = 10
    public static let fastIncreaseInterval: TimeInterval = 5
    /// Trần giữ được chừng này giây không giảm là mức tốt.
    public static let goodAfter: TimeInterval = 60
    /// Chỉ tăng khi đang gửi ít nhất chừng này phần của mức được dùng.
    public static let minUtilization = 0.8
    /// Khứ hồi vượt mức nền chừng này lần, và hơn ít nhất ``minRoundTripRise`` giây, là đường đang xếp hàng.
    public static let roundTripFactor = 1.5
    public static let minRoundTripRise = 0.02
    public static let baselineWindow: TimeInterval = 60
    /// Chép media nhường đường chừng này giây sau mỗi lần giảm.
    public static let mediaPause: TimeInterval = 30
    static let maxHistory = 120

    /// Dấu hiệu nghẽn, theo thứ tự xét.
    public enum Congestion: String, Sendable, Hashable, CaseIterable {
        /// Hàng chờ gửi của máy con vừa bỏ dữ liệu.
        case dropped
        /// Máy con vừa báo thêm lần luồng đứng.
        case stalled
        /// Vừa mất thêm lượt đo, và đang mất từ 3 trong 60 lượt hay 2 lượt liền nhau (cùng ngưỡng với
        /// ``NodeLinkGrading``). Là biến cố, không phải mức: lượt mất cũ còn trong cửa sổ thì không tính lại.
        case lost
        /// Khứ hồi vượt mức nền của chính đường này. Khứ hồi cao mà đều thì không phải nghẽn.
        case roundTrip

        /// Dấu hiệu cứng: đường đang đầy, nên tốc độ vừa gửi được chính là sức đường.
        public var isHard: Bool { self == .dropped || self == .stalled }
    }

    /// Số liệu của một giây.
    public struct Sample: Sendable, Hashable {
        /// Số đo máy con báo; `nil` khi chưa có.
        public var stats: NodeLinkStats?
        /// Chỉ dùng để biết mất liên lạc (`down`). `weak` là nhãn cho người trực, không phải dấu hiệu nghẽn.
        public var grade: NodeLinkGrade?
        public var isConnected: Bool
        /// Số lần hàng chờ (hình và tiếng) của máy con bỏ dữ liệu trong giây qua.
        public var drops: Int
        public var sentBitsPerSecond: Double
        /// Giây gửi được ít hơn trong hai giây gần nhất (``NodeSendMeter/recentBitsPerSecond(now:)``); `nil` khi không đo
        /// được (chỉ nhân 0,7).
        public var recentBitsPerSecond: Double?
        /// Tốc độ hình các bộ nén đang được đặt cho máy con này; `nil` thì so với cả trần.
        public var plannedBitsPerSecond: Double?
        /// Mọi nguồn đã ở bậc cao nhất: không cần tăng.
        public var isSaturated: Bool
        /// Trần của người dùng (``NodeFarRateSetting``); `nil` là Tự động.
        public var ceiling: Double?
        public var sourceCount: Int

        public init(
            stats: NodeLinkStats? = nil, grade: NodeLinkGrade? = nil, isConnected: Bool = true, drops: Int = 0,
            sentBitsPerSecond: Double = 0, recentBitsPerSecond: Double? = nil, plannedBitsPerSecond: Double? = nil,
            isSaturated: Bool = false, ceiling: Double? = nil, sourceCount: Int = 1
        ) {
            self.stats = stats
            self.grade = grade
            self.isConnected = isConnected
            self.drops = drops
            self.sentBitsPerSecond = sentBitsPerSecond
            self.recentBitsPerSecond = recentBitsPerSecond
            self.plannedBitsPerSecond = plannedBitsPerSecond
            self.isSaturated = isSaturated
            self.ceiling = ceiling
            self.sourceCount = sourceCount
        }
    }

    /// Trần đang áp (bit/giây, cả tiếng).
    public private(set) var limit = NodeFarAssumptions.startLimit
    /// Dấu hiệu của lần giảm gần nhất, cho nhật ký.
    public private(set) var lastCongestion: Congestion?
    /// Mức tốt gần nhất: trần cao nhất từng giữ được ``goodAfter`` giây không giảm. Một lần giảm không kéo nó xuống; chỉ hạ
    /// khi trần leo lại tới gần nó mà bị giảm sớm (``noteGoodLost(now:)``). `nil` khi chưa có, hay vừa nối lại.
    public private(set) var goodLimit: Double?
    /// Lúc trần leo lại tới ``NodeFarAssumptions/fastIncreaseShare`` của ``goodLimit``; `nil` khi chưa, hay đã giảm từ đó.
    private var regainedAt: TimeInterval?
    /// Các lần trần đổi từ lần giảm (hay nối lại) gần nhất, cũ trước.
    private var held: [(at: TimeInterval, limit: Double)] = []
    private var hasConnected = false
    private var isLost = false
    private var lastDecrease: TimeInterval?
    private var lastIncrease: TimeInterval?
    /// Lần giảm hay nối lại gần nhất.
    private var holdSince: TimeInterval?
    private var cleanSince: TimeInterval?
    private var lastStalls: Int?
    private var lastLoss: (recent: Int, inRow: Int)?
    private var roundTrips: [(at: TimeInterval, value: Double)] = []

    public init() {}

    @discardableResult
    public mutating func step(_ sample: Sample, now: TimeInterval) -> Double {
        let ceiling = Self.ceiling(sample)
        guard now.isFinite else {
            limit = min(limit, ceiling)
            return limit
        }
        guard sample.isConnected, sample.grade != .down else {
            isLost = hasConnected
            limit = min(limit, ceiling)
            return limit
        }
        if isLost {
            // Nối lại: đường vừa đứt, dò từ nửa mức khởi đầu.
            isLost = false
            limit = min(NodeFarAssumptions.startLimit, ceiling) / 2
            holdSince = now
            cleanSince = now
            lastIncrease = nil
            lastStalls = nil
            lastLoss = nil
            roundTrips = []
            held = []
            goodLimit = nil
            regainedAt = nil
        }
        hasConnected = true
        if cleanSince == nil {
            cleanSince = now
        }
        let floor = min(NodeFarAssumptions.minimumLimit, ceiling)
        if let congestion = congestion(sample, now: now) {
            cleanSince = now
            if mayDecrease(congestion, now: now) {
                noteGoodLost(now: now)
                limit = Self.decreased(limit, congestion: congestion, recent: sample.recentBitsPerSecond)
                held = []
                lastDecrease = now
                holdSince = now
                lastCongestion = congestion
            }
        } else if canIncrease(sample, now: now) {
            increase(ceiling: ceiling, now: now)
        }
        limit = min(max(limit, floor), ceiling)
        noteHeld(now: now)
        return limit
    }

    /// Còn trong thời gian giữ thì chỉ hàng chờ đang bỏ dữ liệu mới giảm tiếp được: số đo của máy con (đứng, mất gói, khứ
    /// hồi) tới trễ, có thể là chuyện của trước lần giảm.
    private func mayDecrease(_ congestion: Congestion, now: TimeInterval) -> Bool {
        let hold = congestion == .dropped ? Self.hardDecreaseInterval : Self.decreaseHold
        return holdSince.map { now - $0 >= hold } ?? true
    }

    private mutating func increase(ceiling: Double, now: TimeInterval) {
        let old = limit
        limit = min(limit + NodeFarAssumptions.increaseStep, ceiling)
        lastIncrease = now
        if let goodLimit {
            let near = goodLimit * NodeFarAssumptions.fastIncreaseShare
            if old < near, limit >= near {
                regainedAt = now
            }
        }
    }

    /// Sắp giảm: trần vừa leo lại gần ``goodLimit`` chưa được ``goodAfter`` giây thì đường không còn chịu được mức đó.
    private mutating func noteGoodLost(now: TimeInterval) {
        if let good = goodLimit, let regainedAt, now - regainedAt < Self.goodAfter {
            goodLimit = good * NodeFarAssumptions.goodLimitDecay
        }
        regainedAt = nil
    }

    private static func decreased(_ limit: Double, congestion: Congestion, recent: Double?) -> Double {
        let scaled = limit * NodeFarAssumptions.decreaseFactor
        guard congestion.isHard, let recent, recent.isFinite, recent >= 0 else {
            return scaled
        }
        return min(scaled, recent * NodeFarAssumptions.hardDecreaseShare)
    }

    /// Ghi trần đang áp và cập nhật ``goodLimit``. Chỉ giữ một mục cũ hơn ``goodAfter`` giây.
    private mutating func noteHeld(now: TimeInterval) {
        held.removeAll { $0.at > now }
        if held.last?.limit != limit {
            held.append((now, limit))
        }
        if let index = held.lastIndex(where: { now - $0.at >= Self.goodAfter }) {
            goodLimit = max(goodLimit ?? 0, held[index].limit)
            held.removeFirst(index)
        }
        held.removeFirst(max(held.count - Self.maxHistory, 0))
    }

    /// Được chép media sang máy con này lúc `now` không (TM.14, mục 6).
    public func allowsMediaCopy(now: TimeInterval) -> Bool {
        lastDecrease.map { now - $0 >= Self.mediaPause } ?? true
    }

    static func ceiling(_ sample: Sample) -> Double {
        if let ceiling = sample.ceiling, ceiling.isFinite, ceiling > 0 {
            return ceiling
        }
        return sample.sourceCount > 1 ? NodeFarAssumptions.automaticTotalLimit : NodeFarAssumptions.automaticLimit
    }

    private mutating func congestion(_ sample: Sample, now: TimeInterval) -> Congestion? {
        // Luôn cập nhật mức nền, số lần đứng và số lượt mất, kể cả khi dấu hiệu khác thắng.
        let stalled = sample.stats.map { stats in lastStalls.map { stats.stalls > $0 } ?? false } ?? false
        lastStalls = sample.stats?.stalls ?? lastStalls
        let lost = noteLoss(sample.stats)
        let queued = noteRoundTrip(sample.stats?.roundTrip ?? 0, now: now)
        if sample.drops > 0 {
            return .dropped
        }
        if stalled {
            return .stalled
        }
        if lost {
            return .lost
        }
        return queued ? .roundTrip : nil
    }

    /// Vừa mất thêm lượt đo từ lần gọi trước, và số lượt mất đang tới ngưỡng. Lần đầu có số chỉ ghi mốc.
    private mutating func noteLoss(_ stats: NodeLinkStats?) -> Bool {
        guard let stats else {
            return false
        }
        defer { lastLoss = (stats.lostRecent, stats.lostInRow) }
        guard let lastLoss else {
            return false
        }
        // Lượt mất mới vào đúng lúc lượt mất cũ ra khỏi cửa sổ thì `lostRecent` đứng yên, nhưng chuỗi mất liền nhau đổi.
        let isNew =
            stats.lostRecent > lastLoss.recent || (stats.lostInRow > 0 && stats.lostInRow != lastLoss.inRow)
        return isNew
            && (stats.lostRecent >= NodeLinkGrading.weakLostRecent || stats.lostInRow >= NodeLinkGrading.weakLostInRow)
    }

    /// Mức nền là khứ hồi nhỏ nhất trong ``baselineWindow`` giây qua. 0 là chưa có số.
    private mutating func noteRoundTrip(_ value: Double, now: TimeInterval) -> Bool {
        roundTrips.removeAll { now - $0.at > Self.baselineWindow || $0.at > now }
        guard value > 0 else {
            return false
        }
        let base = roundTrips.map(\.value).min() ?? value
        roundTrips.append((now, value))
        roundTrips.removeFirst(max(roundTrips.count - Self.maxHistory, 0))
        return value > base * Self.roundTripFactor && value - base > Self.minRoundTripRise
    }

    private func canIncrease(_ sample: Sample, now: TimeInterval) -> Bool {
        let isFar = goodLimit.map { limit < $0 * NodeFarAssumptions.fastIncreaseShare } ?? false
        let interval = isFar ? Self.fastIncreaseInterval : Self.increaseInterval
        guard !sample.isSaturated, let cleanSince, now - cleanSince >= Self.cleanBeforeIncrease,
            lastIncrease.map({ now - $0 >= interval }) ?? true
        else {
            return false
        }
        // Bậc rời rạc: trần nằm giữa hai bậc thì không bao giờ gửi đủ 80% trần, nên so với phần đang được dùng.
        let usable = min(limit, sample.plannedBitsPerSecond ?? limit)
        return usable > 0 && sample.sentBitsPerSecond >= usable * Self.minUtilization
    }
}
