import Foundation
import Testing

@testable import NodeSync

@Suite("TM.1: ước lượng đồng hồ máy con")
struct ClockEstimatorTests {
    /// Đồng hồ máy chủ = đồng hồ máy con + `offset`. Đường đi `forward`, đường về `back`, máy chủ xử lý `processing`.
    private func sample(
        at uptime: TimeInterval,
        offset: TimeInterval,
        forward: TimeInterval,
        back: TimeInterval,
        processing: TimeInterval = 0.0002
    ) -> ClockSample {
        let t2 = uptime + forward + offset
        let t3 = t2 + processing
        return ClockSample(
            t1: uptime, t2: Date(timeIntervalSince1970: t2), t3: Date(timeIntervalSince1970: t3),
            t4: t3 - offset + back)
    }

    private let trueOffset: TimeInterval = 1_800_000_000 + 3

    @Test("Công thức khứ hồi và độ lệch")
    func formula() {
        let s = sample(at: 100, offset: trueOffset, forward: 0.004, back: 0.002)
        #expect(abs(s.roundTrip - 0.006) < 1e-6)
        #expect(abs(s.offset - (trueOffset + 0.001)) < 1e-6)
    }

    @Test("Lệch 3 giây, nhiễu 1 đến 20 ms bất đối xứng: sai dưới 2 ms sau 8 mẫu", arguments: 0..<20)
    func noisyEstimate(seed: Int) throws {
        var rng = SeededGenerator(seed: UInt64(seed) &+ 77)
        var estimator = ClockEstimator()
        var uptime: TimeInterval = 500
        for index in 0..<8 {
            // Cứ ba mẫu có một mẫu nhanh (1 đến 2 ms), còn lại 1 đến 20 ms.
            let rtt =
                index % 3 == 0
                ? Double.random(in: 0.001...0.002, using: &rng)
                : Double.random(in: 0.001...0.020, using: &rng)
            let share = Double.random(in: 0...1, using: &rng)
            let accepted = estimator.add(
                sample(at: uptime, offset: trueOffset, forward: rtt * share, back: rtt * (1 - share)))
            #expect(accepted)
            uptime += 0.05
        }
        let estimate = try #require(estimator.estimate)
        #expect(abs(estimate.offset - trueOffset) < 0.002)
        #expect(estimate.sampleCount == 8)
        #expect(estimate.uncertainty <= 0.001)
    }

    @Test("Mẫu hỏng bị từ chối")
    func rejects() {
        var estimator = ClockEstimator()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let broken: [ClockSample] = [
            ClockSample(t1: .nan, t2: date, t3: date, t4: 1),
            ClockSample(t1: 1, t2: date, t3: date, t4: .infinity),
            // Thời gian lùi ở máy con, ở máy chủ.
            ClockSample(t1: 2, t2: date, t3: date, t4: 1),
            ClockSample(t1: 1, t2: date, t3: date - 1, t4: 2),
            // Khứ hồi âm: máy chủ xử lý lâu hơn cả khứ hồi.
            ClockSample(t1: 1, t2: date, t3: date + 2, t4: 1.5),
            // Quá 2 giây.
            ClockSample(t1: 1, t2: date, t3: date, t4: 3.5),
            ClockSample(t1: 1, t2: Date(timeIntervalSince1970: .nan), t3: date, t4: 2),
        ]
        for sample in broken {
            let accepted = estimator.add(sample)
            #expect(!accepted)
        }
        #expect(estimator.estimate == nil)
        #expect(estimator.report == nil)
        #expect(estimator.nextSampleDelay() == ClockEstimator.burstDelay)
    }

    @Test("Một mẫu lệch đơn lẻ không đổi ước lượng; ba mẫu liên tiếp lệch 1 giây thì theo")
    func jumps() throws {
        var estimator = ClockEstimator()
        var uptime: TimeInterval = 10
        for _ in 0..<8 {
            estimator.add(sample(at: uptime, offset: trueOffset, forward: 0.001, back: 0.001))
            uptime += 0.05
        }
        let before = try #require(estimator.estimate)
        estimator.add(sample(at: uptime, offset: trueOffset + 1, forward: 0.001, back: 0.001))
        uptime += 0.05
        let afterOne = try #require(estimator.estimate)
        #expect(afterOne.offset == before.offset)
        // Mẫu bình thường xen giữa: đếm lại từ đầu.
        estimator.add(sample(at: uptime, offset: trueOffset, forward: 0.001, back: 0.001))
        uptime += 0.05
        for _ in 0..<2 {
            estimator.add(sample(at: uptime, offset: trueOffset + 1, forward: 0.001, back: 0.001))
            uptime += 0.05
        }
        let afterTwo = try #require(estimator.estimate)
        #expect(abs(afterTwo.offset - trueOffset) < 0.001)
        estimator.add(sample(at: uptime, offset: trueOffset + 1, forward: 0.001, back: 0.001))
        let jumped = try #require(estimator.estimate)
        #expect(abs(jumped.offset - (trueOffset + 1)) < 0.001)
        #expect(jumped.sampleCount == 3)
    }

    @Test("Mẫu chậm lệch trong nửa khứ hồi của nó không bị coi là đồng hồ nhảy")
    func slowSampleIsNotJump() throws {
        var estimator = ClockEstimator()
        for index in 0..<8 {
            estimator.add(sample(at: Double(index), offset: trueOffset, forward: 0.001, back: 0.001))
        }
        for index in 8..<11 {
            estimator.add(sample(at: Double(index), offset: trueOffset, forward: 0.4, back: 0.001))
        }
        let estimate = try #require(estimator.estimate)
        #expect(abs(estimate.offset - trueOffset) < 0.001)
    }

    @Test("Nhịp đo: 50 ms tới khi đủ 8 mẫu, rồi 2 giây; reset đo dồn lại")
    func cadence() {
        var estimator = ClockEstimator()
        for index in 0..<8 {
            #expect(estimator.nextSampleDelay() == 0.05)
            estimator.add(sample(at: Double(index), offset: trueOffset, forward: 0.001, back: 0.001))
        }
        #expect(estimator.nextSampleDelay() == 2)
        estimator.reset()
        #expect(estimator.nextSampleDelay() == 0.05)
        #expect(estimator.estimate == nil)
    }

    @Test("Đổi qua lại giờ máy chủ và đồng hồ máy con")
    func conversions() throws {
        var estimator = ClockEstimator()
        #expect(estimator.masterDate(atNodeUptime: 1) == nil)
        #expect(estimator.nodeUptime(forMasterDate: Date()) == nil)
        estimator.add(sample(at: 42, offset: trueOffset, forward: 0.001, back: 0.001))
        let master = try #require(estimator.masterDate(atNodeUptime: 123.5))
        #expect(abs(master.timeIntervalSince1970 - (123.5 + trueOffset)) < 1e-5)
        let back = try #require(estimator.nodeUptime(forMasterDate: master))
        #expect(abs(back - 123.5) < 1e-5)
        #expect(estimator.masterDate(atNodeUptime: .nan) == nil)
        let report = try #require(estimator.report)
        #expect(report.samples == 1)
        #expect(abs(report.offset - trueOffset) < 1e-5)
    }

    @Test("Cửa sổ giữ tối đa 16 mẫu")
    func windowCap() throws {
        var estimator = ClockEstimator()
        for index in 0..<40 {
            estimator.add(sample(at: Double(index), offset: trueOffset, forward: 0.001, back: 0.001))
        }
        let estimate = try #require(estimator.estimate)
        #expect(estimate.sampleCount == ClockEstimator.windowSize)
    }
}
