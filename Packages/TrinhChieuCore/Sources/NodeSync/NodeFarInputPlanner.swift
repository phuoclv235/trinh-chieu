import CoreModel
import Foundation

/// Máy chủ chọn hồ sơ đường xa cho mọi nguồn (TM.17): mỗi máy con đường xa một ``NodeFarRateController`` và một
/// ``NodeFarBudget``; mỗi nguồn một bộ nén `far` chung, bậc theo máy con yếu nhất đang cần nguồn đó. Thuần: tầng ứng dụng
/// gọi ``step(_:held:lanPixelRate:isReduced:now:)`` mỗi giây, đưa `far` vào ``NodeInputs/attaching(_:)`` và
/// ``NodeInputFanout/setFarAvailable(_:)``.
public struct NodeFarInputPlanner: Sendable {
    /// Bộ nén `far` vừa lỗi thì bỏ hồ sơ đường xa của nguồn đó chừng này giây (bên gọi giữ trong `held`).
    public static let failureCooldown: TimeInterval = 30

    /// Số liệu của một máy con **đường xa** trong giây qua.
    public struct Node: Sendable {
        public var id: NodeID
        /// Khả năng giải nén máy con báo; `nil` (máy con bản cũ, chưa báo) thì không cấp hồ sơ `far`.
        public var decode: NodeDecodeReport?
        public var demands: [NodeFarDemand]
        public var stats: NodeLinkStats?
        public var grade: NodeLinkGrade?
        public var isConnected: Bool
        /// ``NodeInputFanout/takeOverflows()`` cộng ``NodeProgramAudioFanout/takeOverflows()``.
        public var drops: Int
        /// ``NodeSendLedger/bitsPerSecond(_:)``.
        public var sentBitsPerSecond: Double
        /// ``NodeSendLedger/recentBitsPerSecond(_:)``.
        public var recentBitsPerSecond: Double?
        /// ``NodeFarRateSetting/bitsPerSecond``.
        public var ceiling: Double?

        public init(
            id: NodeID, decode: NodeDecodeReport?, demands: [NodeFarDemand], stats: NodeLinkStats? = nil,
            grade: NodeLinkGrade? = nil, isConnected: Bool = true, drops: Int = 0, sentBitsPerSecond: Double = 0,
            recentBitsPerSecond: Double? = nil, ceiling: Double? = nil
        ) {
            self.id = id
            self.decode = decode
            self.demands = demands
            self.stats = stats
            self.grade = grade
            self.isConnected = isConnected
            self.drops = drops
            self.sentBitsPerSecond = sentBitsPerSecond
            self.recentBitsPerSecond = recentBitsPerSecond
            self.ceiling = ceiling
        }
    }

    public struct Plan: Sendable, Hashable {
        /// Hồ sơ đường xa của từng nguồn, kể cả nguồn tạm dừng.
        public var far: [InputSourceID: NodeInputFar] = [:]
        /// Bậc đang chạy; nguồn tạm dừng không có mục.
        public var levels: [InputSourceID: Int] = [:]
        /// Nguồn chính của ít nhất một máy con.
        public var mains: Set<InputSourceID> = []
        /// Trần của từng máy con (bit/giây, cả tiếng).
        public var limits: [NodeID: Double] = [:]
        /// Máy con vừa bị giảm trần: dừng chép media (``NodeFarMediaThrottle/setYielding(_:)``).
        public var yielding: Set<NodeID> = []

        public init() {}

        /// Nguồn có bộ nén `far` cần chạy khi có kết nối (không tính nguồn tạm dừng).
        public var streaming: Set<InputSourceID> { Set(levels.keys) }
    }

    private struct State: Sendable {
        var controller = NodeFarRateController()
        var budget = NodeFarBudget()
        var isSaturated = false
    }

    private var states: [NodeID: State] = [:]
    public private(set) var plan = Plan()

    public init() {}

    /// Dấu hiệu nghẽn của lần giảm gần nhất, cho nhật ký.
    public func lastCongestion(_ id: NodeID) -> NodeFarRateController.Congestion? {
        states[id]?.controller.lastCongestion
    }

    /// Một nhịp 1 giây. `held`: nguồn có bộ nén `far` vừa lỗi. `lanPixelRate`: điểm ảnh/giây của các bộ nén TM.9 đang
    /// chạy. `isReduced`: ``NodeInputRateGovernor`` đang hạ nhịp.
    @discardableResult
    public mutating func step(
        _ nodes: [Node], held: Set<InputSourceID> = [], lanPixelRate: Int = 0, isReduced: Bool = false,
        now: TimeInterval
    ) -> Plan {
        states = states.filter { id, _ in nodes.contains { $0.id == id } }
        // Bộ nén dùng chung: một máy con không giải nén được HEVC thì mọi máy con dùng H.264.
        let eligible = nodes.filter { Self.maxLevel($0) != nil && $0.isConnected && !$0.demands.isEmpty }
        let codec: NodeInputCodec = eligible.allSatisfy { $0.decode?.hevc == true } ? .hevc : .h264
        var next = Plan()
        var sizes: [InputSourceID: (width: Int, height: Int)] = [:]
        var levels: [InputSourceID: Int?] = [:]
        var order: [InputSourceID] = []
        for node in nodes.prefix(NodeHub.maxNodes).sorted(by: { $0.id < $1.id }) {
            let maxLevel = Self.maxLevel(node)
            let demands = maxLevel == nil ? [] : node.demands.filter { !held.contains($0.id) }
            var state = states[node.id] ?? State()
            let planned = Set(demands.map(\.id)).reduce(0) { $0 + (plan.far[$1]?.bitrate ?? 0) }
            let limit = state.controller.step(
                NodeFarRateController.Sample(
                    stats: node.stats, grade: node.grade, isConnected: node.isConnected, drops: node.drops,
                    sentBitsPerSecond: node.sentBitsPerSecond, recentBitsPerSecond: node.recentBitsPerSecond,
                    plannedBitsPerSecond: Double(planned),
                    isSaturated: state.isSaturated, ceiling: node.ceiling, sourceCount: demands.count),
                now: now)
            next.limits[node.id] = limit
            if !state.controller.allowsMediaCopy(now: now) {
                next.yielding.insert(node.id)
            }
            // Máy con đang mất liên lạc không kéo nguồn chung theo.
            if node.isConnected, let maxLevel {
                let allocation = state.budget.allocate(
                    demands, limit: limit, codec: codec, maxLevel: maxLevel, now: now)
                state.isSaturated = allocation.isSaturated
                for demand in demands {
                    sizes[demand.id] = (demand.width, demand.height)
                }
                for grant in allocation.grants {
                    if grant.isMain {
                        next.mains.insert(grant.id)
                    }
                    guard let other = levels[grant.id] else {
                        levels[grant.id] = .some(grant.level)
                        order.append(grant.id)
                        continue
                    }
                    // Theo máy con yếu nhất; tạm dừng là thấp nhất.
                    let lowest = min(other ?? -1, grant.level ?? -1)
                    levels[grant.id] = .some(lowest < 0 ? nil : lowest)
                }
            }
            states[node.id] = state
        }
        // Nguồn chính của máy này không dừng theo máy kia.
        for id in next.mains where levels[id] == .some(nil) {
            levels[id] = .some(0)
        }
        limitPixels(&levels, order: order, mains: next.mains, sizes: sizes, lanPixelRate: lanPixelRate)
        for (id, level) in levels {
            guard let source = sizes[id] else {
                continue
            }
            var used = level ?? 0
            if isReduced {
                used = NodeFarLadder.smallerSize(used)
            }
            guard let size = NodeFarLadder.size(level: used, width: source.width, height: source.height) else {
                continue
            }
            let fps = NodeFarLadder.rung(used).fps
            next.far[id] = NodeInputFar(
                width: size.width, height: size.height,
                fps: isReduced ? min(fps, NodeInputBudget.reducedFrameRate) : fps, codec: codec,
                bitrate: level == nil ? 0 : NodeFarLadder.bitRate(level: used, codec: codec), paused: level == nil)
            if level != nil {
                next.levels[id] = used
            }
        }
        // Có máy con đang mất liên lạc: giữ hồ sơ cũ của nguồn không ai khác cần, để lúc nối lại nó mở thẳng hồ sơ `far`,
        // không mở `lan` (tốc độ cố định) trên đường vừa đứt.
        if nodes.contains(where: { !$0.isConnected }) {
            for (id, far) in plan.far where next.far[id] == nil && !held.contains(id) {
                next.far[id] = far
                next.levels[id] = plan.levels[id]
            }
        }
        plan = next
        return next
    }

    private static func maxLevel(_ node: Node) -> Int? {
        node.decode.flatMap { NodeFarLadder.highestLevel(maxHeight: $0.maxHeight) }
    }

    /// Mọi bộ nén cộng lại quá ``NodeFarAssumptions/maxPixelRate`` thì nguồn hạng thấp nhất đang ở 1080p xuống bậc 3, lần
    /// lượt tới khi vừa. Nguồn chính sau cùng.
    private func limitPixels(
        _ levels: inout [InputSourceID: Int?], order: [InputSourceID], mains: Set<InputSourceID>,
        sizes: [InputSourceID: (width: Int, height: Int)], lanPixelRate: Int
    ) {
        func pixels(_ id: InputSourceID) -> Int {
            guard let level = levels[id] ?? nil, let source = sizes[id],
                let size = NodeFarLadder.size(level: level, width: source.width, height: source.height)
            else {
                return 0
            }
            return size.width * size.height * NodeFarLadder.rung(level).fps
        }
        let allowed = NodeFarAssumptions.maxPixelRate - max(lanPixelRate, 0)
        let lowestFirst =
            order.reversed().filter { !mains.contains($0) } + order.reversed().filter { mains.contains($0) }
        for id in lowestFirst {
            guard order.reduce(0, { $0 + pixels($1) }) > allowed else {
                return
            }
            if let level = levels[id] ?? nil, level > NodeFarLadder.highestBelowFullHD {
                levels[id] = .some(NodeFarLadder.highestBelowFullHD)
            }
        }
    }
}
