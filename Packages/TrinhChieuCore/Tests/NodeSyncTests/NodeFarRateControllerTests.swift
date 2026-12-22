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
        var weak = Self.clean()
        weak.grade = .weak
        var dropped = Self.clean()
        dropped.drops = 1
        var stalled = Self.clean()
        stalled.stats?.stalls = 1
        var slow = Self.clean()
        slow.stats?.roundTrip = 0.09
        let cases: [(Controller.Sample, Controller.Congestion)] = [
            (weak, .weakLink), (dropped, .dropped), (stalled, .stalled), (slow, .roundTrip),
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
            let times: [Double] = [.nan, -5, Double.random(in: 0...500, using: &random)]
            let now = times.randomElement(using: &random) ?? 0
            let limit = controller.step(sample, now: now)
            #expect(limit >= 1_000_000 && limit <= 9_000_000)
        }
    }
}
