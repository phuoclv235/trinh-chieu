import Foundation
import Testing

@testable import NodeSync

@Suite("TM.17: trần tốc độ tự thích ứng (NodeFarRateController)")
struct NodeFarRateControllerTests {
    private typealias Controller = NodeFarRateController

    /// Đường sạch, đang gửi đủ.
    static func clean(_ ceiling: Double? = nil, sources: Int = 1) -> NodeFarRateController.Sample {
        NodeFarRateController.Sample(
            stats: NodeLinkStats(roundTrip: 0.04), grade: .good, sentBitsPerSecond: 20_000_000, ceiling: ceiling,
            sourceCount: sources)
    }

    @Test("Khởi đầu 6,5 Mb/s, hay trần cài đặt nếu thấp hơn")
    func start() {
        var controller = Controller()
        #expect(controller.step(Self.clean(), now: 0) == 6_500_000)
        controller = Controller()
        #expect(controller.step(Self.clean(2_500_000), now: 0) == 2_500_000)
    }

    @Test("Mỗi dấu hiệu nghẽn giảm ngay còn 0,7, rồi giữ 5 giây")
    func decrease() {
        var lost = Self.clean()
        lost.stats?.lostRecent = 3
        var row = Self.clean()
        row.stats?.lostInRow = 2
        var dropped = Self.clean()
        dropped.drops = 1
        var stalled = Self.clean()
        stalled.stats?.stalls = 1
        var slow = Self.clean()
        slow.stats?.roundTrip = 0.09
        let cases: [(Controller.Sample, Controller.Congestion)] = [
            (lost, .lost), (row, .lost), (dropped, .dropped), (stalled, .stalled), (slow, .roundTrip),
        ]
        for (sample, reason) in cases {
            var controller = Controller()
            controller.step(Self.clean(), now: 0)
            #expect(abs(controller.step(sample, now: 1) - 4_550_000) < 1, "\(reason)")
            #expect(controller.lastCongestion == reason)
            #expect(!controller.allowsMediaCopy(now: 30) && controller.allowsMediaCopy(now: 31))
            var worse = sample
            worse.drops = 3
            for second in 2...5 {
                #expect(abs(controller.step(worse, now: TimeInterval(second)) - 4_550_000) < 1)
            }
            #expect(abs(controller.step(worse, now: 6) - 3_185_000) < 1)
        }
    }

    @Test("Dấu hiệu cứng về 0,85 tốc độ vừa gửi trong một bước; dấu hiệu mềm luôn nhân 0,7")
    func hardAndSoft() {
        var dropped = Self.clean()
        dropped.drops = 1
        var stalled = Self.clean()
        stalled.stats?.stalls = 1
        var lost = Self.clean()
        lost.stats?.lostInRow = 2
        var slow = Self.clean()
        slow.stats?.roundTrip = 0.09
        // (tốc độ vừa gửi, trần sau dấu hiệu cứng): đường 3 Mb/s, đường còn rộng, đứng hẳn, không đo được, số hỏng.
        let cases: [(Double?, Double)] = [
            (3_000_000, 2_550_000), (6_000_000, 4_550_000), (0, 1_000_000), (nil, 4_550_000), (.nan, 4_550_000),
            (-1, 4_550_000),
        ]
        for (recent, expected) in cases {
            for (sample, isHard) in [(dropped, true), (stalled, true), (lost, false), (slow, false)] {
                var sample = sample
                sample.recentBitsPerSecond = recent
                var controller = Controller()
                controller.step(Self.clean(), now: 0)
                let limit = controller.step(sample, now: 1)
                #expect(abs(limit - (isHard ? expected : 4_550_000)) < 1)
                #expect(controller.lastCongestion?.isHard == isHard)
            }
        }
    }

    @Test("Đường yếu vì khứ hồi tuyệt đối cao, đều: không giảm, vẫn tăng tới trần")
    func steadyHighRoundTrip() {
        var sample = Self.clean()
        sample.grade = .weak
        sample.stats?.roundTrip = 0.3
        var controller = Controller()
        for second in 0...120 {
            #expect(controller.step(sample, now: TimeInterval(second)) >= 6_500_000)
        }
        #expect(controller.limit == NodeFarAssumptions.automaticLimit)
        #expect(controller.lastCongestion == nil)
        // So với mức nền của chính đường đó: 1,5 lần 300 ms.
        sample.stats?.roundTrip = 0.44
        #expect(controller.step(sample, now: 121) == NodeFarAssumptions.automaticLimit)
        sample.stats?.roundTrip = 0.46
        #expect(controller.step(sample, now: 122) < NodeFarAssumptions.automaticLimit)
        #expect(controller.lastCongestion == .roundTrip)
    }

    @Test("Mức tốt là trần giữ được 60 giây; dưới 85% mức đó thì tăng mỗi 5 giây, trên thì mỗi 10 giây")
    func goodLimit() {
        var controller = Controller()
        for second in 0...59 {
            controller.step(Self.clean(6_500_000), now: TimeInterval(second))
            #expect(controller.goodLimit == nil)
        }
        controller.step(Self.clean(6_500_000), now: 60)
        #expect(controller.goodLimit == 6_500_000)
        var dropped = Self.clean(6_500_000)
        dropped.drops = 1
        dropped.recentBitsPerSecond = 3_000_000
        #expect(controller.step(dropped, now: 61) == 2_550_000)
        var raises: [Int] = []
        var last = controller.limit
        for second in 62...140 {
            let limit = controller.step(Self.clean(6_500_000), now: TimeInterval(second))
            if limit > last {
                raises.append(second)
            }
            last = limit
        }
        // 30 giây sạch, mỗi 5 giây tới khi qua 5,525 Mb/s (0,85 × 6,5), rồi 10 giây.
        #expect(raises == [91, 96, 101, 106, 111, 116, 126, 136])
        // 60 giây sau lần giảm, mức tốt mới (trần của 60 giây trước) thay mức cũ, kể cả khi thấp hơn.
        #expect(controller.goodLimit == 2_550_000)
    }

    @Test("Chưa có mức tốt thì tăng mỗi 10 giây; giảm trước 60 giây thì không ghi mức tốt")
    func noGoodLimit() {
        var controller = Controller()
        controller.step(Self.clean(), now: 0)
        var dropped = Self.clean()
        dropped.drops = 1
        dropped.recentBitsPerSecond = 3_000_000
        controller.step(dropped, now: 59)
        for second in 60...98 {
            controller.step(Self.clean(), now: TimeInterval(second))
        }
        #expect(controller.goodLimit == nil && controller.limit == 3_050_000)
        #expect(controller.step(Self.clean(), now: 99) == 3_550_000)
    }

    @Test("Tốc độ 2 giây gần nhất tách khỏi cửa sổ 5 giây; sổ gửi trả nil khi chưa gửi gì")
    func recentRate() {
        var meter = NodeSendMeter()
        for second in 0..<10 {
            meter.record(bytes: second < 8 ? 1_000_000 : 250_000, now: TimeInterval(second))
        }
        #expect(meter.bitsPerSecond(now: 9) == 5_600_000)
        #expect(meter.recentBitsPerSecond(now: 9) == 2_000_000)
        #expect(meter.recentBitsPerSecond(now: 20) == 0 && meter.recentBitsPerSecond(now: .nan) == 0)
        let ledger = NodeSendLedger(clock: { 1 })
        #expect(ledger.recentBitsPerSecond(NodeFixtures.nodeA) == nil)
        ledger.record(bytes: 500_000, nodeID: NodeFixtures.nodeA)
        #expect(ledger.recentBitsPerSecond(NodeFixtures.nodeA) == 2_000_000)
    }

    @Test("Không giảm dưới 1 Mb/s; trần cài đặt dưới 1 Mb/s thì theo trần")
    func floor() {
        var sample = Self.clean()
        sample.drops = 1
        var controller = Controller()
        var low = Controller()
        for second in 0..<200 {
            controller.step(sample, now: TimeInterval(second))
            sample.ceiling = 500_000
            low.step(sample, now: TimeInterval(second))
            sample.ceiling = nil
        }
        #expect(controller.limit == 1_000_000)
        #expect(low.limit == 500_000)
    }

    @Test("Tăng 0,5 Mb/s sau 30 giây sạch, rồi mỗi 10 giây; dấu hiệu nghẽn đếm lại từ đầu; dừng ở 9 và 12 Mb/s")
    func increase() {
        var controller = Controller()
        var limits: [Double] = []
        for second in 0...60 {
            limits.append(controller.step(Self.clean(), now: TimeInterval(second)))
        }
        #expect(limits[29] == 6_500_000)
        #expect(limits[30] == 7_000_000)
        #expect(limits[39] == 7_000_000)
        #expect(limits[40] == 7_500_000)
        var dropped = Self.clean()
        dropped.drops = 1
        let cut = controller.step(dropped, now: 61)
        #expect(controller.step(Self.clean(), now: 90) == cut)
        #expect(controller.step(Self.clean(), now: 91) == cut + 500_000)
        for second in 92...600 {
            controller.step(Self.clean(), now: TimeInterval(second))
        }
        #expect(controller.limit == NodeFarAssumptions.automaticLimit)
        for second in 601...900 {
            controller.step(Self.clean(sources: 2), now: TimeInterval(second))
        }
        #expect(controller.limit == NodeFarAssumptions.automaticTotalLimit)
        // Hạ trần cài đặt có hiệu lực ngay.
        #expect(controller.step(Self.clean(4_000_000), now: 901) == 4_000_000)
    }

    @Test("Không tăng khi gửi dưới 80%, hay khi mọi nguồn đã ở bậc cao nhất")
    func noVirtualCeiling() {
        var idle = Self.clean()
        idle.sentBitsPerSecond = 5_100_000
        var busy = idle
        busy.sentBitsPerSecond = 5_200_000
        var planned = idle
        planned.plannedBitsPerSecond = 6_000_000
        var saturated = Self.clean()
        saturated.isSaturated = true
        for (sample, grows) in [(idle, false), (busy, true), (planned, true), (saturated, false)] {
            var controller = Controller()
            for second in 0...35 {
                controller.step(sample, now: TimeInterval(second))
            }
            #expect((controller.limit > 6_500_000) == grows)
        }
    }

    @Test("Mất liên lạc rồi nối lại: nửa mức khởi đầu, giữ, rồi tăng dần; chưa từng nối thì không tính")
    func reconnect() {
        var gone = Self.clean()
        gone.isConnected = false
        var controller = Controller()
        controller.step(gone, now: 0)
        #expect(controller.step(Self.clean(), now: 1) == 6_500_000)
        for second in 2...20 {
            #expect(controller.step(gone, now: TimeInterval(second)) == 6_500_000)
        }
        #expect(controller.step(Self.clean(), now: 21) == 3_250_000)
        #expect(controller.step(Self.clean(), now: 50) == 3_250_000)
        #expect(controller.step(Self.clean(), now: 51) == 3_750_000)
        controller.step(gone, now: 52)
        #expect(controller.step(Self.clean(3_000_000), now: 53) == 1_500_000)
    }

    @Test("Khứ hồi: nhích ít mili giây không phải nghẽn; mức nền quên sau 60 giây")
    func roundTrip() {
        var controller = Controller()
        var sample = Self.clean()
        sample.stats?.roundTrip = 0.01
        controller.step(sample, now: 0)
        sample.stats?.roundTrip = 0.025
        #expect(controller.step(sample, now: 1) == 6_500_000)
        sample.stats?.roundTrip = 0.05
        #expect(controller.step(sample, now: 2) < 6_500_000)
        for second in 3...62 {
            controller.step(sample, now: TimeInterval(second))
        }
        let settled = controller.limit
        #expect(controller.step(sample, now: 63) == settled)
        #expect(controller.step(sample, now: 93) > settled)
    }

    @Test("Số lạ: giờ NaN, trần NaN, giờ lùi không sập và luôn trong khoảng")
    func hostile() {
        var controller = Controller()
        var random = SeededGenerator(seed: 5)
        let ceilings: [Double?] = [nil, .nan, -1, 0, 3_000_000, .infinity]
        let rates: [Double] = [.nan, 0, 1e12]
        for _ in 0..<2000 {
            var sample = Self.clean(ceilings.randomElement(using: &random) ?? nil)
            sample.drops = Int.random(in: -1...1, using: &random)
            sample.isConnected = Bool.random(using: &random)
            sample.sentBitsPerSecond = rates.randomElement(using: &random) ?? 0
            sample.recentBitsPerSecond = rates.randomElement(using: &random)
            let times: [Double] = [.nan, -5, Double.random(in: 0...500, using: &random)]
            let now = times.randomElement(using: &random) ?? 0
            let limit = controller.step(sample, now: now)
            #expect(limit >= 1_000_000 && limit <= 9_000_000)
        }
    }
}
