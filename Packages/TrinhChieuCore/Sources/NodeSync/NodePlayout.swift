import Foundation

// Tệp nguy hiểm: sự kiện `playout` và tên trường của `NodePlayout` là hợp đồng giữa máy chủ và máy con (TM.16,
// `plans/giai-doan-2b/TM.16-moc-phat-chung.md`). Thêm vào kiểu tương thích ngược: máy con bản cũ bỏ sự kiện lạ và phát
// ngay như trước, không tăng `NodeProtocolVersion.current`. Đổi tên hay nghĩa thì tăng và sửa
// `docs/giao-thuc-may-con.md`.

/// "Độ trễ phát" của một máy con (sự kiện `playout`, TM.16): việc xảy ra ở máy chủ lúc T thì lên màn và ra loa của máy
/// con lúc T + `delayMs`. Máy con trong mạng nội bộ không nhận sự kiện này (trễ 0, hành vi như trước TM.16).
public struct NodePlayout: Sendable, Hashable, Codable {
    /// Khoảng hợp lệ (mili giây).
    public static let range = 0...3000
    public static let immediate = NodePlayout(delayMs: 0, serial: 0)

    /// Luôn nằm trong ``range``.
    public var delayMs: Int {
        didSet { delayMs = Self.clamped(delayMs) }
    }
    /// Tăng mỗi lần đổi (``NodeHub`` cấp); máy con bỏ bản có số nhỏ hơn bản đang dùng.
    public var serial: UInt32

    public init(delayMs: Int, serial: UInt32 = 0) {
        self.delayMs = Self.clamped(delayMs)
        self.serial = serial
    }

    /// Giây.
    public var delay: TimeInterval { TimeInterval(delayMs) / 1000 }

    static func clamped(_ value: Int) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private enum CodingKeys: String, CodingKey {
        case delayMs
        case serial
    }

    /// Đọc khoan dung: trường thiếu hay hỏng là 0.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            delayMs: ((try? container.decodeIfPresent(Int.self, forKey: .delayMs)) ?? nil) ?? 0,
            serial: ((try? container.decodeIfPresent(UInt32.self, forKey: .serial)) ?? nil) ?? 0)
    }
}

/// Đổi giờ máy chủ của một việc sang lúc phải trình nó trên máy con (TM.16). Giá trị thuần: lấy một bản mới từ
/// ``NodeClient/playoutClock(now:)`` mỗi lần xét, đưa sang luồng khác được.
public struct NodePlayoutClock: Sendable {
    /// Độ trễ phát (giây).
    public let delay: TimeInterval
    private let clock: ClockEstimator

    public init(playout: NodePlayout, clock: ClockEstimator) {
        self.init(delay: playout.delay, clock: clock)
    }

    /// `delay` đang trượt giữa hai giá trị (``NodePlayoutSlew``).
    public init(delay: TimeInterval, clock: ClockEstimator) {
        self.delay = delay.isFinite ? max(delay, 0) : 0
        self.clock = clock
    }

    /// Mốc trên đồng hồ đơn điệu của máy con để trình ra thứ xảy ra ở máy chủ lúc `serverTime`. `nil` khi đồng hồ chưa
    /// tin được (dưới ``NodeFrameSync/minClockSamples`` mẫu): bên gọi trình ngay.
    public func due(serverTime: Date) -> TimeInterval? {
        guard let estimate = clock.estimate, estimate.sampleCount >= NodeFrameSync.minClockSamples,
            let local = clock.nodeUptime(forMasterDate: serverTime)
        else {
            return nil
        }
        return local + delay
    }
}

/// Độ trễ phát đang áp trên máy con (TM.16, mục 4), thuần, đồng hồ truyền vào. Chênh tới ``jumpThreshold`` thì trượt
/// ``rate`` giây mỗi giây (tiếng theo kịp bằng ±0,5% tốc độ, không nghe ra); chênh lớn hơn thì nhảy: tiếng tự neo lại
/// (``NodeProgramAudioPlanner``), hình giữ khung cuối tới mốc mới. Nhận tối đa một lần đổi mỗi ``minInterval`` giây, lấy
/// bản có `serial` lớn nhất.
public struct NodePlayoutSlew: Sendable {
    public static let jumpThreshold: TimeInterval = 0.3
    public static let rate = 0.005
    public static let minInterval: TimeInterval = 2

    /// Bản đang áp (đích của lần trượt).
    public private(set) var playout = NodePlayout.immediate
    private var from: TimeInterval = 0
    private var since: TimeInterval = 0
    private var pending: NodePlayout?
    private var changedAt: TimeInterval?

    public init() {}

    /// Bản mới từ máy chủ. `true` khi ``playout`` đổi ngay; tới dồn dập thì giữ lại tới ``nextDeadline``.
    public mutating func receive(_ next: NodePlayout, now: TimeInterval) -> Bool {
        let latest = pending ?? playout
        guard next.serial >= latest.serial, next != latest else {
            return false
        }
        if let changedAt, now >= changedAt, now - changedAt < Self.minInterval {
            pending = next
            return false
        }
        return apply(next, now: now)
    }

    /// Áp bản đang giữ khi đã tới ``nextDeadline``. `true` khi ``playout`` đổi.
    public mutating func advance(now: TimeInterval) -> Bool {
        guard let pending, let deadline = nextDeadline, now >= deadline - NodeFrameSync.fireTolerance else {
            return false
        }
        return apply(pending, now: now)
    }

    /// Lúc phải gọi ``advance(now:)``.
    public var nextDeadline: TimeInterval? {
        pending == nil ? nil : (changedAt ?? 0) + Self.minInterval
    }

    /// Độ trễ đang áp (giây) lúc `now`.
    public func delay(at now: TimeInterval) -> TimeInterval {
        let gap = playout.delay - from
        let moved = max(now - since, 0) * Self.rate
        guard moved < abs(gap) else {
            return playout.delay
        }
        return gap > 0 ? from + moved : from - moved
    }

    /// Có độ trễ hay đang trượt về 0. `false`: máy con chạy như trước TM.16.
    public func isActive(at now: TimeInterval) -> Bool {
        delay(at: now) > 0 || playout.delayMs > 0 || pending != nil
    }

    /// Máy chủ mở lại (số `serial` đếm lại từ đầu), bị gỡ: về phát ngay.
    public mutating func reset() {
        self = NodePlayoutSlew()
    }

    private mutating func apply(_ next: NodePlayout, now: TimeInterval) -> Bool {
        let current = delay(at: now)
        pending = nil
        if next.delayMs != playout.delayMs {
            changedAt = now
            from = abs(next.delay - current) > Self.jumpThreshold + 1e-9 ? next.delay : current
            since = now
        }
        defer { playout = next }
        return next != playout
    }
}

/// Hàng chờ có thứ tự của một kênh (TM.16): mỗi mục là một trạng thái đầy đủ kèm mốc chưa cộng độ trễ phát (đồng hồ đơn
/// điệu của máy con). Mốc luôn tăng: mục tới sau mà mốc không lớn hơn thì thay các mục trước nó. Đầy thì bỏ mục ở giữa,
/// không bỏ mục sắp tới mốc, để nguồn đổi dồn dập vẫn lên màn đều.
struct NodePlayoutQueue<Value: Sendable>: Sendable {
    struct Entry: Sendable {
        var base: TimeInterval
        var value: Value
    }

    private(set) var entries: [Entry] = []
    private let limit: Int
    /// Đầy thì gộp: chỉ còn mục sắp tới mốc và mục mới nhất.
    private let merges: Bool

    init(limit: Int, merges: Bool = false) {
        self.limit = max(limit, 2)
        self.merges = merges
    }

    var isEmpty: Bool { entries.isEmpty }
    var nextBase: TimeInterval? { entries.first?.base }

    mutating func add(_ value: Value, base: TimeInterval) {
        while let last = entries.last, last.base >= base {
            entries.removeLast()
        }
        entries.append(Entry(base: base, value: value))
        guard entries.count > limit else {
            return
        }
        if merges {
            entries.removeSubrange(1..<(entries.count - 1))
        } else {
            entries.remove(at: 1)
        }
    }

    /// Thay cả hàng bằng một mục.
    mutating func replace(with value: Value, base: TimeInterval) {
        entries = [Entry(base: base, value: value)]
    }

    /// Mục mới nhất đã tới mốc; các mục trước nó bị bỏ (trạng thái đầy đủ, vẽ dồn không có nghĩa).
    mutating func takeDue(now: TimeInterval, delay: TimeInterval) -> Value? {
        let limit = now + NodeFrameSync.fireTolerance
        guard let index = entries.lastIndex(where: { $0.base + delay <= limit }) else {
            return nil
        }
        let value = entries[index].value
        entries.removeFirst(index + 1)
        return value
    }

    /// Bỏ hàng, trả mục mới nhất.
    mutating func flush() -> Value? {
        let value = entries.last?.value
        entries = []
        return value
    }

    /// Sửa tại chỗ mục mới nhất thoả điều kiện; `false` khi không có.
    mutating func update(where match: (Value) -> Bool, to value: Value) -> Bool {
        guard let index = entries.lastIndex(where: { match($0.value) }) else {
            return false
        }
        entries[index].value = value
        return true
    }
}
