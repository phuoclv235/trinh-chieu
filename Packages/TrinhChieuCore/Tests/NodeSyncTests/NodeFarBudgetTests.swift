import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.17: chia tốc độ cho hình đường xa (NodeFarBudget, NodeFarInputPlanner)")
struct NodeFarBudgetTests {
    private typealias F = NodeFixtures

    static let s0 = InputSourceID("s0")
    static let s1 = InputSourceID("s1")

    static func demands(_ count: Int, height: Int = 1080) -> [NodeFarDemand] {
        (0..<count).map {
            NodeFarDemand(
                id: InputSourceID("s\($0)"), area: Double(1000 - $0 * 200), width: height * 16 / 9, height: height)
        }
    }

    static func bits(_ grants: [NodeFarGrant], codec: NodeInputCodec = .hevc) -> Double {
        grants.reduce(0) { sum, grant in
            sum + Double(grant.level.map { NodeFarLadder.bitRate(level: $0, codec: codec) } ?? 0)
        }
    }

    @Test(
        "Bảng trần Mb/s với 1, 2, 4 nguồn 1080p (nil là tạm dừng)",
        arguments: [
            (12.0, 1, [6]), (12.0, 2, [6, 3]), (12.0, 4, [5, 3, 3, 0]),
            (8.0, 1, [5]), (8.0, 2, [5, 2]), (8.0, 4, [5, 2, nil, nil]),
            (6.0, 1, [4]), (6.0, 2, [4, 2]), (6.0, 4, [4, 2, nil, nil]),
            (4.0, 1, [3]), (4.0, 2, [3, 1]), (4.0, 4, [3, 1, nil, nil]),
            (2.5, 1, [2]), (2.5, 2, [2, 0]), (2.5, 4, [2, 0, nil, nil]),
            (1.0, 1, [0]), (1.0, 2, [0, nil]), (1.0, 4, [0, nil, nil, nil]),
        ] as [(Double, Int, [Int?])])
    func table(megabits: Double, count: Int, expected: [Int?]) {
        var budget = NodeFarBudget()
        let result = budget.allocate(Self.demands(count), limit: megabits * 1_000_000, now: 0)
        #expect(result.grants.map(\.level) == expected)
        #expect(result.grants.map(\.isMain) == [true] + Array(repeating: false, count: count - 1))
        // Tiếng và dư luôn còn chỗ.
        #expect(Self.bits(result.grants) + NodeFarBudget.reserved <= megabits * 1_000_000)
    }

    @Test(
        "Mọi trần 0 tới 40 Mb/s, 1 tới 6 nguồn, hai bộ nén: chính không dừng, tối đa hai nguồn 1080p, không vượt trần")
    func everyLimit() {
        for codec in NodeInputCodec.allCases {
            for count in 1...6 {
                for step in 0...400 {
                    let limit = Double(step) * 100_000
                    var budget = NodeFarBudget()
                    let grants = budget.allocate(Self.demands(count), limit: limit, codec: codec, now: 0).grants
                    #expect(grants.first?.level != nil)
                    #expect(grants.filter { ($0.level ?? 0) > NodeFarLadder.highestBelowFullHD }.count <= 2)
                    let floor = Double(NodeFarLadder.bitRate(level: 0, codec: codec))
                    #expect(Self.bits(grants, codec: codec) <= max(limit - NodeFarBudget.reserved, floor))
                    if limit < NodeFarAssumptions.minimumLimit {
                        #expect(grants.dropFirst().allSatisfy { $0.level == nil })
                        #expect(grants.first?.level == 0)
                    }
                }
            }
        }
    }

    @Test("Số lạ: trần NaN, âm, vô cực; diện tích NaN; không nguồn; mã trùng; quá nhiều nguồn")
    func hostile() {
        var budget = NodeFarBudget()
        for limit in [Double.nan, -1, -Double.infinity] {
            #expect(budget.allocate(Self.demands(2), limit: limit, now: 0).grants.map(\.level) == [0, nil])
            budget = NodeFarBudget()
        }
        #expect(budget.allocate([], limit: 5_000_000, now: 0).grants.isEmpty)
        let odd = NodeFarDemand(id: InputSourceID("x"), area: .nan, width: 0, height: -4)
        let result = budget.allocate([odd, odd] + Self.demands(40), limit: 8_000_000, now: 1)
        #expect(result.grants.count == NodeInputs.maxItems)
        #expect(Set(result.grants.map(\.id)).count == result.grants.count)
    }

    @Test("Nguồn chính chỉ đổi khi chênh từ 10%; diện tích dao động không đổi bậc")
    func stableRank() {
        var budget = NodeFarBudget()
        func step(_ a: Double, _ b: Double, _ now: TimeInterval) -> NodeFarBudget.Allocation {
            budget.allocate(
                [
                    NodeFarDemand(id: InputSourceID("a"), area: a, width: 1920, height: 1080),
                    NodeFarDemand(id: InputSourceID("b"), area: b, width: 1920, height: 1080),
                ], limit: 8_000_000, now: now)
        }
        let first = step(100, 99, 0)
        #expect(first.grants.map(\.id) == [InputSourceID("a"), InputSourceID("b")])
        for second in 1...60 {
            #expect(step(100, second.isMultiple(of: 2) ? 109 : 92, TimeInterval(second)) == first)
        }
        #expect(step(100, 111, 61).grants.map(\.id) == [InputSourceID("b"), InputSourceID("a")])
    }

    @Test("Luật 5: ra tạm dừng sau 20 giây liền đủ chỗ, trong lúc chờ nguồn chính không quá bậc 3; hụt là đếm lại")
    func resumeHold() {
        var budget = NodeFarBudget()
        func levels(_ megabits: Double, _ now: TimeInterval) -> [Int?] {
            budget.allocate(Self.demands(2), limit: megabits * 1_000_000, now: now).grants.map(\.level)
        }
        #expect(levels(3, 0) == [3, nil])
        // Bậc 3 cộng 1,3 × 0,6 Mb/s cộng tiếng là 3,57 Mb/s: 3,5 chưa đủ, chờ mãi.
        for second in 1...60 {
            #expect(levels(3.5, TimeInterval(second)) == [3, nil])
        }
        for second in 61...80 {
            #expect(levels(6, TimeInterval(second)) == [3, nil])
        }
        // Hụt một nhịp ở giây 81: đếm lại từ 82.
        #expect(levels(3.5, 81) == [3, nil])
        for second in 82...101 {
            #expect(levels(6, TimeInterval(second)) == [3, nil])
        }
        #expect(levels(6, 102) == [4, 2])
        // Vào tạm dừng ngay, dù vừa đổi bậc.
        #expect(levels(3, 103) == [4, nil])
        // Nguồn chính đang ở bậc 4 thì giữ, không kéo xuống 3; cần 5,07 Mb/s.
        #expect(levels(5, 104) == [4, nil])
        for second in 105...124 {
            #expect(levels(8, TimeInterval(second)) == [4, nil])
        }
        #expect(levels(8, 125) == [5, 2])
    }

    @Test("Luật 5: đủ 20 giây mà luật 2 vẫn không chừa chỗ thì không chạy rồi dừng; nguồn mới tới thì không phải chờ")
    func resumeWithoutBlink() {
        var budget = NodeFarBudget()
        let two = Self.demands(2)
        var toggles = 0
        var last: Int?
        var wasPaused = true
        budget.allocate(two, limit: 3_000_000, now: 0)
        for second in 1...120 {
            let grants = budget.allocate(two, limit: 4_500_000, now: TimeInterval(second)).grants
            last = grants.first?.level
            if (grants.last?.level == nil) != wasPaused {
                wasPaused.toggle()
                toggles += 1
            }
        }
        #expect(toggles == 0 && last == 4)
        budget = NodeFarBudget()
        budget.allocate(Self.demands(1), limit: 8_000_000, now: 0)
        #expect(budget.allocate(two, limit: 8_000_000, now: 1).grants.map(\.level) == [5, 2])
    }

    @Test(
        "Luật 6: trần leo mà bậc mới của nguồn chính làm nguồn phụ đang chạy phải dừng thì giữ; đủ chỗ cả hai mới nâng")
    func raiseKeepsRunningSecondary() {
        var budget = NodeFarBudget()
        func levels(_ megabits: Double, _ now: TimeInterval) -> [Int?] {
            budget.allocate(Self.demands(2), limit: megabits * 1_000_000, now: now).grants.map(\.level)
        }
        #expect(levels(5, 0) == [4, 0])
        // Bậc 5 (6,0 Mb/s) cộng bậc 0 (0,6) cộng tiếng là 6,89 Mb/s: 6,5 chưa đủ, phần dư về nguồn phụ.
        for second in 2...60 {
            #expect(levels(6.5, TimeInterval(second)) == [4, 2])
        }
        #expect(levels(6.9, 62) == [5, 0])
    }

    @Test("Luật 6: trần nhảy nhiều bậc thì lấy bậc cao nhất còn chừa chỗ, không đứng ở bậc cũ")
    func raiseToHighestThatFits() {
        var budget = NodeFarBudget()
        #expect(budget.allocate(Self.demands(2), limit: 3_600_000, now: 0).grants.map(\.level) == [3, 0])
        #expect(budget.allocate(Self.demands(2), limit: 6_500_000, now: 2).grants.map(\.level) == [4, 2])
    }

    @Test("Luật 6 không đụng luật 3: trần giảm thì nguồn phụ xuống tới tạm dừng trước, rồi mới tới nguồn chính")
    func decreaseStillPausesSecondaryFirst() {
        var budget = NodeFarBudget()
        func levels(_ megabits: Double, _ now: TimeInterval) -> [Int?] {
            budget.allocate(Self.demands(2), limit: megabits * 1_000_000, now: now).grants.map(\.level)
        }
        #expect(levels(8, 0) == [5, 2])
        #expect(levels(6.9, 2) == [5, 0])
        #expect(levels(6.5, 4) == [5, nil])
        #expect(levels(4.5, 6) == [4, nil])
        #expect(levels(1, 8) == [0, nil])
    }

    @Test("Luật 6, 20 hạt giống: nguồn chính lên bậc thì không nguồn phụ đang chạy nào vào tạm dừng cùng lúc")
    func raiseNeverPauses() {
        for seed in UInt64(1)...UInt64(CorpusBudget.rounds(20, tsan: 2)) {
            var random = SeededGenerator(seed: seed)
            var budget = NodeFarBudget()
            var limit = 6_000_000.0
            var levels = budget.allocate(Self.demands(3), limit: limit, now: 0).grants.map(\.level)
            var raises = 0
            for second in 1...600 {
                limit = min(max(limit + Double.random(in: -600_000...600_000, using: &random), 500_000), 14_000_000)
                let next = budget.allocate(Self.demands(3), limit: limit, now: TimeInterval(second)).grants.map(\.level)
                if (next[0] ?? 0) > (levels[0] ?? 0) {
                    raises += 1
                    #expect(
                        !zip(levels, next).dropFirst().contains { $0 != nil && $1 == nil },
                        "hạt giống \(seed), giây \(second)")
                }
                levels = next
            }
            #expect(raises > 0, "hạt giống \(seed)")
        }
    }

    @Test("Không đổi bậc quá một lần mỗi 2 giây; nguồn vừa thành chính khi đang dừng thì chạy ngay")
    func levelHold() {
        var budget = NodeFarBudget()
        let demands = Self.demands(2)
        #expect(budget.allocate(demands, limit: 8_000_000, now: 0).grants.map(\.level) == [5, 2])
        #expect(budget.allocate(demands, limit: 1_000_000, now: 1).grants.map(\.level) == [5, nil])
        #expect(budget.allocate(demands, limit: 1_000_000, now: 2).grants.map(\.level) == [0, nil])
        #expect(budget.allocate(demands, limit: 8_000_000, now: 3.9).grants.map(\.level) == [0, nil])
        var swapped = demands
        swapped[1].area = 5000
        let grants = budget.allocate(swapped, limit: 1_000_000, now: 3.95).grants
        #expect(grants.first == NodeFarGrant(id: Self.s1, level: 0, isMain: true))
    }

    @Test("20 hạt giống: trần và diện tích ngẫu nhiên, hai lần chạy như nhau, các luật luôn đúng")
    func seeds() {
        func run(_ seed: UInt64) -> [NodeFarBudget.Allocation] {
            var random = SeededGenerator(seed: seed)
            var budget = NodeFarBudget()
            var changed: [InputSourceID: TimeInterval] = [:]
            var levels: [InputSourceID: Int?] = [:]
            var main: InputSourceID?
            return (0..<300).map { second in
                let now = TimeInterval(second) / 2
                var demands = Self.demands(4)
                for index in demands.indices {
                    demands[index].area = Double.random(in: 1...1000, using: &random)
                }
                let limit = Double.random(in: 500_000...12_000_000, using: &random)
                let result = budget.allocate(demands.shuffled(using: &random), limit: limit, now: now)
                #expect(result.grants.first?.level != nil)
                #expect(result.grants.filter { ($0.level ?? 0) > 3 }.count <= 2)
                for grant in result.grants {
                    if let old = levels[grant.id], old != grant.level {
                        let promoted = grant.isMain && main != grant.id && old == nil
                        let capped = (old ?? 0) > 3 && (grant.level ?? 0) <= 3
                        #expect(
                            promoted || capped || grant.level == nil || now - (changed[grant.id] ?? -10) >= 2,
                            "hạt giống \(seed)")
                        changed[grant.id] = now
                    }
                    if levels[grant.id] == nil {
                        changed[grant.id] = now
                    }
                    levels[grant.id] = .some(grant.level)
                }
                main = result.grants.first?.id
                return result
            }
        }
        for seed in UInt64(1)...UInt64(CorpusBudget.rounds(20, tsan: 2)) {
            #expect(run(seed) == run(seed))
        }
    }

    // MARK: - Nhiều máy con

    private func node(
        _ id: NodeID, _ demands: [NodeFarDemand], hevc: Bool = true, ceiling: Double? = nil, connected: Bool = true,
        drops: Int = 0, maxHeight: Int = 1080
    ) -> NodeFarInputPlanner.Node {
        NodeFarInputPlanner.Node(
            id: id, decode: NodeDecodeReport(hevc: hevc, maxHeight: maxHeight), demands: demands,
            isConnected: connected, drops: drops, ceiling: ceiling)
    }

    @Test("Bậc khởi đầu 5; máy chưa báo giải nén thì không có hồ sơ; máy không HEVC thì cả nguồn dùng H.264")
    func plannerStart() {
        var planner = NodeFarInputPlanner()
        let plan = planner.step([node(F.nodeA, Self.demands(1))], now: 0)
        #expect(plan.far[Self.s0] == NodeInputFar(width: 1920, height: 1080, fps: 30, bitrate: 6_000_000))
        #expect(plan.levels == [Self.s0: 5] && plan.mains == [Self.s0] && plan.streaming == [Self.s0])
        #expect(plan.limits == [F.nodeA: 6_500_000] && plan.yielding.isEmpty)

        planner = NodeFarInputPlanner()
        let old = NodeFarInputPlanner.Node(id: F.nodeA, decode: nil, demands: Self.demands(2))
        #expect(planner.step([old], now: 0).far.isEmpty)

        planner = NodeFarInputPlanner()
        let mixed = planner.step(
            [node(F.nodeA, Self.demands(1)), node(F.nodeB, Self.demands(1), hevc: false)], now: 0)
        #expect(mixed.far[Self.s0]?.codec == .h264)
        #expect(mixed.far[Self.s0]?.bitrate == 6_000_000 && mixed.levels[Self.s0] == 4)

        planner = NodeFarInputPlanner()
        #expect(planner.step([node(F.nodeA, Self.demands(1), maxHeight: 720)], now: 0).far[Self.s0]?.height == 720)
    }

    @Test("Hai máy con: bậc theo máy yếu nhất; nguồn chính của máy này không dừng theo máy kia")
    func plannerWeakest() {
        var planner = NodeFarInputPlanner()
        let plan = planner.step(
            [node(F.nodeA, Self.demands(1)), node(F.nodeB, Self.demands(1), ceiling: 1_500_000)], now: 0)
        #expect(plan.levels == [Self.s0: 1])
        planner = NodeFarInputPlanner()
        let other = [
            NodeFarDemand(id: Self.s1, area: 10, width: 1920, height: 1080),
            NodeFarDemand(id: Self.s0, area: 1, width: 1920, height: 1080),
        ]
        let crossed = planner.step(
            [node(F.nodeA, Self.demands(1)), node(F.nodeB, other, ceiling: 1_000_000)], now: 0)
        #expect(crossed.far[Self.s0]?.paused == false && crossed.levels[Self.s0] == 0)
    }

    @Test("Nguồn có bộ nén vừa lỗi thì không có hồ sơ; vòng dựng hình rớt khung thì hạ cỡ và nhịp")
    func plannerHeldAndReduced() {
        var planner = NodeFarInputPlanner()
        let nodes = [node(F.nodeA, Self.demands(1))]
        #expect(planner.step(nodes, held: [Self.s0], now: 0).far.isEmpty)
        let reduced = planner.step(nodes, isReduced: true, now: 1)
        #expect(reduced.far[Self.s0]?.height == 720 && reduced.far[Self.s0]?.fps == NodeInputBudget.reducedFrameRate)
        #expect(reduced.levels[Self.s0] == 3)
    }

    @Test("Trần điểm ảnh: bộ nén TM.9 đang chiếm chỗ thì nguồn phụ xuống dưới 1080p trước, rồi nguồn chính")
    func plannerPixels() {
        let demands = Self.demands(2)
        func levels(_ lan: Int) -> [InputSourceID: Int] {
            var planner = NodeFarInputPlanner()
            // Trần 20 Mb/s để cả hai nguồn lên 1080p.
            var plan = NodeFarInputPlanner.Plan()
            for second in 0..<600 {
                plan = planner.step(
                    [
                        NodeFarInputPlanner.Node(
                            id: F.nodeA, decode: NodeDecodeReport(hevc: true), demands: demands,
                            sentBitsPerSecond: 20_000_000, ceiling: 20_000_000)
                    ], lanPixelRate: lan, now: TimeInterval(second))
            }
            return plan.levels
        }
        let unit = 1920 * 1080 * 30
        #expect(levels(0) == [Self.s0: 6, Self.s1: 6])
        #expect(levels(unit * 3 / 2) == [Self.s0: 6, Self.s1: 3])
        #expect(levels(unit * 5 / 2) == [Self.s0: 3, Self.s1: 3])
        #expect(levels(.max / 2) == [Self.s0: 3, Self.s1: 3])
    }

    @Test("Vừa giảm trần thì máy đó nhường chép media 30 giây; mất liên lạc giữ hồ sơ cũ; gỡ máy thì quên")
    func plannerYieldAndLost() {
        var planner = NodeFarInputPlanner()
        planner.step([node(F.nodeA, Self.demands(1))], now: 0)
        let cut = planner.step([node(F.nodeA, Self.demands(1), drops: 1)], now: 1)
        #expect(cut.yielding == [F.nodeA] && planner.lastCongestion(F.nodeA) == .dropped)
        #expect(planner.step([node(F.nodeA, Self.demands(1))], now: 30).yielding == [F.nodeA])
        let clean = planner.step([node(F.nodeA, Self.demands(1))], now: 31)
        #expect(clean.yielding.isEmpty)
        let lost = planner.step([node(F.nodeA, [], connected: false)], now: 32)
        #expect(lost.far == clean.far && lost.streaming == [Self.s0])
        #expect(planner.step([], now: 33) == NodeFarInputPlanner.Plan())
        #expect(planner.lastCongestion(F.nodeA) == nil)
    }
}
