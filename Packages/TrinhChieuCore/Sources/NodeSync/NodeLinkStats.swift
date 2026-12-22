import Foundation

// Tệp nguy hiểm: `NodeLink` và tên trường của `NodeLinkStats` là hợp đồng giữa máy chủ và máy con (TM.14, khoá `link` của
// `config` và của báo cáo). Thêm vào kiểu tương thích ngược, không tăng `NodeProtocolVersion.current`.

/// Máy con nối bằng đường nào (TM.14). Máy chủ quyết định theo dải VPN đã khai rồi báo máy con qua `config`.
public enum NodeLink: String, Sendable, Hashable, Codable, CaseIterable {
    /// Mạng nội bộ.
    case lan
    /// "Đường xa" qua VPN.
    case far
}

/// Số đo đường nối từ phía máy con (TM.14, mục 5.1; khoá `link` của ``NodeReport``). Đọc khoan dung: trường thiếu, hỏng
/// hay ngoài khoảng về giá trị gần nhất hợp lệ.
public struct NodeLinkStats: Sendable, Hashable, Codable {
    /// Trung vị khứ hồi của 16 mẫu gần nhất, giây.
    public var roundTrip: Double
    /// Trung bình chênh lệch giữa hai mẫu khứ hồi liền nhau trong cửa sổ, giây.
    public var jitter: Double
    /// Lượt đo không có trả lời trong 2 giây, trên 60 lượt gần nhất (0 đến 100). Chỉ để hiện; xếp hạng theo số lượt.
    public var lossPercent: Double
    /// Số lượt mất trong 60 lượt gần nhất.
    public var lostRecent: Int
    /// Số lượt mất liền nhau tính tới lượt mới nhất.
    public var lostInRow: Int
    /// Số lần luồng nguồn vào hoặc tiếng đứng quá 500 ms trong 60 giây qua.
    public var stalls: Int

    /// Số không hữu hạn hay âm thành 0.
    public init(
        roundTrip: Double = 0, jitter: Double = 0, lossPercent: Double = 0, lostRecent: Int = 0, lostInRow: Int = 0,
        stalls: Int = 0
    ) {
        self.roundTrip = Self.clean(roundTrip)
        self.jitter = Self.clean(jitter)
        self.lossPercent = min(Self.clean(lossPercent), 100)
        self.lostRecent = max(lostRecent, 0)
        self.lostInRow = max(lostInRow, 0)
        self.stalls = max(stalls, 0)
    }

    private static func clean(_ value: Double) -> Double {
        value.isFinite ? max(value, 0) : 0
    }

    private enum CodingKeys: String, CodingKey {
        case roundTrip
        case jitter
        case lossPercent
        case lostRecent
        case lostInRow
        case stalls
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) -> Double {
            ((try? container.decodeIfPresent(Double.self, forKey: key)) ?? nil) ?? 0
        }
        func count(_ key: CodingKeys) -> Int {
            ((try? container.decodeIfPresent(Int.self, forKey: key)) ?? nil) ?? 0
        }
        self.init(
            roundTrip: number(.roundTrip), jitter: number(.jitter), lossPercent: number(.lossPercent),
            lostRecent: count(.lostRecent), lostInRow: count(.lostInRow), stalls: count(.stalls))
    }
}

/// Gom các lượt đo đồng hồ của máy con thành ``NodeLinkStats``. Thuần: giờ truyền vào, mọi cửa sổ có trần.
public struct NodeLinkMeter: Sendable {
    public static let window = 16
    public static let lossWindow = 60
    /// Lượt đo quá chừng này giây tính là mất.
    public static let timeout: TimeInterval = 2
    /// Luồng đứng quá chừng này giây thì tầng ứng dụng báo ``stalled(now:)`` một lần.
    public static let stallAfter: TimeInterval = 0.5
    public static let stallWindow: TimeInterval = 60
    static let maxStalls = 120

    private var roundTrips: [TimeInterval] = []
    /// `true` là lượt đo mất.
    private var losses: [Bool] = []
    private var stalls: [TimeInterval] = []

    public init() {}

    /// Một lượt đo có trả lời. Quá ``timeout`` hay số hỏng thì tính là mất.
    public mutating func answered(roundTrip: TimeInterval) {
        guard roundTrip.isFinite, roundTrip >= 0, roundTrip <= Self.timeout else {
            lost()
            return
        }
        roundTrips.append(roundTrip)
        roundTrips.removeFirst(max(roundTrips.count - Self.window, 0))
        note(lost: false)
    }

    /// Một lượt đo hỏng hay quá hạn.
    public mutating func lost() {
        note(lost: true)
    }

    /// Luồng nguồn vào hay tiếng vừa đứng quá ``stallAfter`` giây.
    public mutating func stalled(now: TimeInterval) {
        guard now.isFinite else {
            return
        }
        stalls.append(now)
        stalls.removeFirst(max(stalls.count - Self.maxStalls, 0))
    }

    /// Đường nối đổi (nội bộ, đường xa): số cũ không còn nghĩa.
    public mutating func reset() {
        self = NodeLinkMeter()
    }

    /// Số đo hiện tại; `nil` khi chưa có lượt đo nào ("Chưa đo").
    public func stats(now: TimeInterval) -> NodeLinkStats? {
        guard !losses.isEmpty else {
            return nil
        }
        let sorted = roundTrips.sorted()
        let middle = sorted.count / 2
        let median: Double
        if sorted.isEmpty {
            median = 0
        } else {
            median = sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
        }
        let steps = zip(roundTrips.dropFirst(), roundTrips).map { abs($0 - $1) }
        let lost = losses.filter { $0 }.count
        return NodeLinkStats(
            roundTrip: median, jitter: steps.isEmpty ? 0 : steps.reduce(0, +) / Double(steps.count),
            lossPercent: Double(lost) / Double(losses.count) * 100, lostRecent: lost,
            lostInRow: losses.reversed().prefix { $0 }.count,
            stalls: stalls.filter { now - $0 < Self.stallWindow }.count)
    }

    private mutating func note(lost: Bool) {
        losses.append(lost)
        losses.removeFirst(max(losses.count - Self.lossWindow, 0))
    }
}

/// Nhận ra lúc một luồng bản ghi (nguồn vào, tiếng chương trình) đứng (TM.14): bản ghi tới trễ hơn bản trước quá
/// ``NodeLinkMeter/stallAfter`` giây so với khoảng cách lúc máy chủ gửi (`pts`). So hai khoảng cách nên nguồn đứng yên
/// (máy chủ chỉ gửi nhịp 2 giây một lần) không bị tính là đứng, và không cần đồng hồ hai máy khớp nhau.
public struct NodeStreamStallDetector: Sendable {
    private var last: (pts: UInt64, now: TimeInterval)?

    public init() {}

    /// Vừa nhận một bản ghi; `true` khi luồng vừa đứng (mỗi lần đứng trả `true` một lần).
    public mutating func received(pts: UInt64, now: TimeInterval) -> Bool {
        guard now.isFinite else {
            return false
        }
        defer { last = (pts, now) }
        guard let last else {
            return false
        }
        // Giờ máy chủ lùi: coi như gửi liền nhau.
        let sent = pts > last.pts ? Double(pts - last.pts) / 1000 : 0
        return now - last.now - sent > NodeLinkMeter.stallAfter
    }
}

/// Hạng của đường nối một máy con ở xa (đèn ở dòng "Mạng").
public enum NodeLinkGrade: String, Sendable, Hashable, CaseIterable {
    case good
    /// "Đường yếu".
    case weak
    /// "Mất liên lạc".
    case down
}

/// Xếp hạng đường nối (TM.14, mục 5.3).
public enum NodeLinkGrading {
    public static let weakRoundTrip = 0.25
    public static let weakJitter = 0.06
    /// Mất từ chừng này lượt trong ``NodeLinkMeter/lossWindow`` lượt gần nhất, hay ``weakLostInRow`` lượt liền nhau. Tính
    /// theo số lượt, không theo phần trăm: một lượt mất đơn lẻ không bao giờ làm đường thành yếu.
    public static let weakLostRecent = 3
    public static let weakLostInRow = 2
    public static let weakStalls = 3
    /// Về `good` chỉ sau chừng này giây liền không còn dấu hiệu yếu nào.
    public static let recoverAfter: TimeInterval = 20

    /// Số đo có dấu hiệu yếu không.
    public static func isWeak(_ stats: NodeLinkStats) -> Bool {
        stats.roundTrip > weakRoundTrip || stats.jitter > weakJitter || stats.lostRecent >= weakLostRecent
            || stats.lostInRow >= weakLostInRow || stats.stalls >= weakStalls
    }

    /// `sinceChange`: số giây liền không có dấu hiệu yếu (tính từ lúc dấu hiệu cuối cùng hết, hay từ lúc có liên lạc
    /// lại).
    public static func grade(
        _ stats: NodeLinkStats, health: NodeLinkHealth, previous: NodeLinkGrade, sinceChange: TimeInterval
    ) -> NodeLinkGrade {
        if health == .offline {
            return .down
        }
        if isWeak(stats) {
            return .weak
        }
        return previous == .good || sinceChange >= recoverAfter ? .good : .weak
    }
}

/// Giữ hạng trước và mốc hết dấu hiệu yếu của một máy con cho ``NodeLinkGrading``.
public struct NodeLinkGradeTracker: Sendable, Hashable {
    public private(set) var grade: NodeLinkGrade = .good
    private var clearSince: Date?

    public init() {}

    @discardableResult
    public mutating func update(_ stats: NodeLinkStats, health: NodeLinkHealth, now: Date) -> NodeLinkGrade {
        if health == .offline || NodeLinkGrading.isWeak(stats) {
            clearSince = nil
        } else if clearSince == nil {
            clearSince = now
        }
        grade = NodeLinkGrading.grade(
            stats, health: health, previous: grade, sinceChange: clearSince.map { now.timeIntervalSince($0) } ?? 0)
        return grade
    }
}

/// Tốc độ máy chủ đang gửi cho một máy con (TM.14, mục 5.2): cộng byte đã ghi trong cửa sổ trượt 5 giây. Thuần, đồng hồ
/// đơn điệu truyền vào; giữ tối đa 20 ô 0,25 giây.
public struct NodeSendMeter: Sendable, Hashable {
    public static let window: TimeInterval = 5
    public static let recentWindow: TimeInterval = 2
    private static let slots = 20
    private static let slotLength = window / Double(slots)

    private struct Slot: Sendable, Hashable {
        var index: Int
        var bytes: Int
    }

    private var recent: [Slot] = []

    public init() {}

    public mutating func record(bytes: Int, now: TimeInterval) {
        guard bytes > 0, let index = Self.index(now) else {
            return
        }
        recent.removeAll { $0.index <= index - Self.slots || $0.index > index }
        if let last = recent.indices.last, recent[last].index == index {
            recent[last].bytes = min(recent[last].bytes, .max - bytes) + bytes
        } else {
            recent.append(Slot(index: index, bytes: bytes))
        }
    }

    public func bitsPerSecond(now: TimeInterval) -> Double {
        rate(now: now, slots: Self.slots)
    }

    /// Giây gửi được ít hơn trong ``recentWindow`` giây gần nhất: khi đường vừa nghẽn, đây là sức đường thật; lấy trung bình
    /// thì còn lẫn dữ liệu của trước lúc nghẽn (TM.17). Ô 0,25 giây đang ghi dở nên số này có thể hụt tới một phần tư.
    public func recentBitsPerSecond(now: TimeInterval) -> Double {
        let second = Int(1 / Self.slotLength)
        let starts = stride(from: 0, to: Int(Self.recentWindow / Self.slotLength), by: second)
        return starts.map { rate(now: now, slots: second, skipping: $0) }.min() ?? 0
    }

    /// Tốc độ của `slots` ô gần nhất, bỏ qua `skipping` ô mới nhất.
    private func rate(now: TimeInterval, slots: Int, skipping: Int = 0) -> Double {
        guard let index = Self.index(now).map({ $0 - skipping }) else {
            return 0
        }
        let bytes = recent.reduce(0.0) { sum, slot in
            slot.index > index - slots && slot.index <= index ? sum + Double(slot.bytes) : sum
        }
        return bytes * 8 / (Double(slots) * Self.slotLength)
    }

    private static func index(_ now: TimeInterval) -> Int? {
        let value = (now / slotLength).rounded(.down)
        return value.isFinite && abs(value) < 1e15 ? Int(value) : nil
    }
}

/// Tốc độ gửi theo từng máy con đường xa (TM.14, mục 5.2): các kết nối ghi vào từ luồng nền, nhịp 1 giây của máy chủ đọc.
/// Chỉ đếm byte đã giao xong cho mạng, không gửi thêm gì để đo.
public final class NodeSendLedger: @unchecked Sendable {
    private let lock = NSLock()
    private let clock: @Sendable () -> TimeInterval
    private var meters: [NodeID: NodeSendMeter] = [:]

    /// `clock` là đồng hồ đơn điệu, giây.
    public init(clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.clock = clock
    }

    public func record(bytes: Int, nodeID: NodeID) {
        let now = clock()
        lock.withLock { meters[nodeID, default: NodeSendMeter()].record(bytes: bytes, now: now) }
    }

    /// `nil` khi chưa gửi gì cho máy con này.
    public func bitsPerSecond(_ nodeID: NodeID) -> Double? {
        let now = clock()
        return lock.withLock { meters[nodeID]?.bitsPerSecond(now: now) }
    }

    /// Giây gửi được ít hơn trong hai giây gần nhất (``NodeSendMeter/recentBitsPerSecond(now:)``), cho ``NodeFarRateController``.
    public func recentBitsPerSecond(_ nodeID: NodeID) -> Double? {
        let now = clock()
        return lock.withLock { meters[nodeID]?.recentBitsPerSecond(now: now) }
    }

    public func forget(_ nodeID: NodeID) {
        lock.withLock { meters[nodeID] = nil }
    }
}
