import CoreModel
import Foundation

/// Một nguồn máy con đường xa đang cần (TM.17): diện tích thấy được trên màn của nó (``NodeInputPlanner/areas(in:)``) và cỡ
/// hình gốc ở máy chủ.
public struct NodeFarDemand: Sendable, Hashable {
    public var id: InputSourceID
    public var area: Double
    public var width: Int
    public var height: Int

    public init(id: InputSourceID, area: Double, width: Int, height: Int) {
        self.id = id
        self.area = area.isFinite ? max(area, 0) : 0
        self.width = width
        self.height = height
    }
}

/// Phần của một nguồn sau khi chia.
public struct NodeFarGrant: Sendable, Hashable {
    public var id: InputSourceID
    /// `nil` là tạm dừng (chỉ nguồn phụ).
    public var level: Int?
    public var isMain: Bool

    public init(id: InputSourceID, level: Int?, isMain: Bool) {
        self.id = id
        self.level = level
        self.isMain = isMain
    }
}

/// Chia trần tốc độ của một máy con đường xa cho các nguồn (TM.17, mục 3.3): tiếng luôn trừ trước, nguồn chính trước, nguồn
/// phụ nhường. Thuần, đồng hồ truyền vào; giữ trạng thái để không đổi hạng, đổi bậc liên tục. Mỗi máy con một bộ.
public struct NodeFarBudget: Sendable {
    /// Một nguồn không đổi bậc quá một lần trong chừng này giây.
    public static let minLevelInterval: TimeInterval = 2
    /// Nguồn phụ ra "tạm dừng" chỉ khi trần đủ chỗ cho nó liền chừng này giây (luật 5, chống nháy).
    public static let resumeAfter: TimeInterval = 20
    /// Từ nguồn thứ ba trở đi không lên 1080p.
    public static let maxFullHDSources = 2
    static let maxDemands = NodeInputs.maxItems

    /// Phần của tiếng và dư, trừ khỏi trần trước khi chia hình.
    public static let reserved = NodeFarAssumptions.audioBitRate * (1 + NodeFarAssumptions.overheadShare)

    public struct Allocation: Sendable, Hashable {
        /// Theo hạng, nguồn chính đầu tiên.
        public var grants: [NodeFarGrant] = []
        /// Mọi nguồn đã ở bậc cao nhất của nó: tăng trần thêm cũng không dùng tới.
        public var isSaturated = true
    }

    private struct Held: Sendable {
        var level: Int?
        var since: TimeInterval
        /// Đang tạm dừng: trần đã đủ chỗ liền từ lúc này; `nil` là chưa đủ.
        var roomSince: TimeInterval?

        /// Còn trong ``NodeFarBudget/resumeAfter`` giây chờ.
        func isWaiting(_ now: TimeInterval) -> Bool {
            roomSince.map { now - $0 < NodeFarBudget.resumeAfter } ?? false
        }

        func mayResume(_ now: TimeInterval) -> Bool {
            roomSince.map { now - $0 >= NodeFarBudget.resumeAfter } ?? false
        }
    }

    private var order: [InputSourceID] = []
    private var levels: [InputSourceID: Held] = [:]

    public init() {}

    /// Chia `limit` (bit/giây, cả tiếng). `maxLevel`: bậc cao nhất máy con giải nén kịp.
    public mutating func allocate(
        _ demands: [NodeFarDemand], limit: Double, codec: NodeInputCodec = .hevc,
        maxLevel: Int = NodeFarLadder.topLevel, now: TimeInterval
    ) -> Allocation {
        let ranked = rank(demands)
        guard !ranked.isEmpty else {
            order = []
            levels = [:]
            return Allocation()
        }
        let limit = limit.isFinite ? max(limit, 0) : 0
        let caps = ranked.enumerated().map { index, demand in
            let own = NodeFarLadder.highestLevel(width: demand.width, height: demand.height)
            let shared = index < Self.maxFullHDSources ? NodeFarLadder.topLevel : NodeFarLadder.highestBelowFullHD
            return max(min(own, shared, maxLevel), 0)
        }
        noteRoom(ranked, limit: limit, codec: codec, now: now)
        var usable = caps
        if ranked.dropFirst().contains(where: { levels[$0.id]?.isWaiting(now) == true }) {
            // Luật 5: đang để dành chỗ cho nguồn phụ thì không nâng nguồn chính quá bậc 3 (đang cao hơn thì giữ).
            let current = levels[ranked[0].id]?.level ?? 0
            usable[0] = min(caps[0], max(current, NodeFarLadder.highestBelowFullHD))
        }
        var targets = Self.split(limit: limit, caps: usable, codec: codec)
        // Luật 6: không nâng nguồn chính bằng cách cho nguồn phụ đang chạy tạm dừng; lấy bậc cao nhất còn chừa chỗ cho mọi
        // nguồn phụ đang chạy, thấp nhất là bậc đang giữ. Trần giảm thì nguồn chính không lên, nên luật 3 không đổi.
        if let current = levels[ranked[0].id].map({ $0.level ?? 0 }) {
            let running = ranked.indices.dropFirst().filter { levels[ranked[$0].id]?.level != nil }
            while let main = targets[0], main > current, running.contains(where: { targets[$0] == nil }) {
                usable[0] = main - 1
                targets = Self.split(limit: limit, caps: usable, codec: codec)
            }
        }
        var result = Allocation()
        result.isSaturated = zip(targets, caps).allSatisfy { $0 == $1 }
        var next: [InputSourceID: Held] = [:]
        for (index, demand) in ranked.enumerated() {
            let held = settle(levels[demand.id], target: targets[index], cap: caps[index], isMain: index == 0, now: now)
            next[demand.id] = held
            result.grants.append(NodeFarGrant(id: demand.id, level: held.level, isMain: index == 0))
        }
        order = ranked.map(\.id)
        levels = next
        return result
    }

    /// Luật 5: với mỗi nguồn phụ đang tạm dừng, ghi lúc trần bắt đầu đủ cho nguồn chính ở bậc đang chạy cộng
    /// ``NodeFarAssumptions/resumeMargin`` lần bậc 0 của nguồn đó. Hụt một nhịp là đếm lại.
    private mutating func noteRoom(
        _ ranked: [NodeFarDemand], limit: Double, codec: NodeInputCodec, now: TimeInterval
    ) {
        func rate(_ level: Int) -> Double { Double(NodeFarLadder.bitRate(level: level, codec: codec)) }
        let main = levels[ranked[0].id]?.level ?? 0
        let needed = Self.reserved + rate(main) + rate(0) * NodeFarAssumptions.resumeMargin
        for demand in ranked.dropFirst() {
            guard let held = levels[demand.id], held.level == nil else {
                continue
            }
            let isEnough = limit >= max(needed, NodeFarAssumptions.minimumLimit)
            let since = held.roomSince.map { min($0, now) } ?? now
            levels[demand.id]?.roomSince = isEnough ? since : nil
        }
    }

    /// Bậc theo hạng (`nil` là tạm dừng), chưa tính giữ ổn định.
    static func split(limit: Double, caps: [Int], codec: NodeInputCodec) -> [Int?] {
        guard let mainCap = caps.first else {
            return []
        }
        func rate(_ level: Int) -> Double { Double(NodeFarLadder.bitRate(level: level, codec: codec)) }
        func highest(upTo level: Int, within room: Double) -> Int? {
            (0...max(level, 0)).last { rate($0) <= room }
        }
        var room = limit - reserved
        // Nguồn chính tới bậc khởi đầu; thiếu mấy cũng giữ bậc 0.
        let main = highest(upTo: min(NodeFarLadder.mainStart, mainCap), within: room) ?? 0
        room -= rate(main)
        var levels: [Int?] = [main]
        for cap in caps.dropFirst() {
            guard limit >= NodeFarAssumptions.minimumLimit,
                let level = highest(upTo: min(NodeFarLadder.secondaryStart, cap), within: room)
            else {
                levels.append(nil)
                continue
            }
            room -= rate(level)
            levels.append(level)
        }
        // Phần dư nâng nguồn chính, rồi nguồn phụ theo hạng.
        for (index, cap) in caps.enumerated() {
            while let level = levels[index], level < cap, rate(level + 1) - rate(level) <= room {
                room -= rate(level + 1) - rate(level)
                levels[index] = level + 1
            }
        }
        return levels
    }

    /// Lớn nhất trước. Nguồn chính đang có được cộng ``NodeInputPlanner/stickiness`` khi so; hoà thì theo thứ tự cũ, rồi mã.
    private func rank(_ demands: [NodeFarDemand]) -> [NodeFarDemand] {
        var seen = Set<InputSourceID>()
        let unique = demands.filter { seen.insert($0.id).inserted }
        let previous = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let main = order.first
        let ranked = unique.sorted { lhs, rhs in
            let left = lhs.area * (lhs.id == main ? 1 + NodeInputPlanner.stickiness : 1)
            let right = rhs.area * (rhs.id == main ? 1 + NodeInputPlanner.stickiness : 1)
            if left != right {
                return left > right
            }
            let leftOrder = previous[lhs.id] ?? Int.max
            let rightOrder = previous[rhs.id] ?? Int.max
            return leftOrder != rightOrder ? leftOrder < rightOrder : lhs.id < rhs.id
        }
        return Array(ranked.prefix(Self.maxDemands))
    }

    /// Giữ bậc cũ tới khi đủ ``minLevelInterval``. Ba ngoại lệ đổi ngay: vào tạm dừng, nguồn vừa thành nguồn chính khi đang
    /// tạm dừng, và bậc cũ vượt trần mới của nguồn (đổi cỡ gốc, tụt xuống hạng ba). Nguồn phụ ra tạm dừng theo luật 5.
    private func settle(_ held: Held?, target: Int?, cap: Int, isMain: Bool, now: TimeInterval) -> Held {
        guard let held else {
            return Held(level: target, since: now)
        }
        guard held.level != target else {
            return held
        }
        if !isMain, held.level == nil, !held.mayResume(now) {
            return held
        }
        let isForced = target == nil || (isMain && held.level == nil) || (held.level ?? 0) > cap
        guard isForced || now - held.since >= Self.minLevelInterval || now < held.since else {
            return held
        }
        return Held(level: target, since: now)
    }
}
