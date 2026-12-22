import Foundation
import Testing

@testable import NodeSync

private func beat(_ term: Int = 0, uiAge: Int = 20, frameAge: Int = 16, live: Bool = true) -> StandbyBeat {
    StandbyBeat(term: term, at: NodeFixtures.t0, uiAge: uiAge, frameAge: frameAge, live: live)
}

@Suite("TM.11: nhiệm kỳ của cặp máy chính, máy dự phòng")
struct StandbyTermTests {
    @Test("Chỉ nâng, không bao giờ lùi; số lạ bị bỏ")
    func neverGoesBack() {
        var record = StandbyTermRecord(term: 5, since: NodeFixtures.t0)
        for lower in [5, 4, 0, -1, Int.min, Int.max, StandbyTerm.maxValue + 1] {
            let raised = record.raise(to: lower)
            #expect(!raised, "\(lower)")
            #expect(record.term == 5)
        }
        let raised = record.raise(to: 6, since: NodeFixtures.t0 + 1)
        #expect(raised)
        #expect(record.term == 6 && record.since == NodeFixtures.t0 + 1)
        #expect(StandbyTerm.next(after: 3, 9, -4, Int.max) == 10)
        #expect(StandbyTerm.next() == 1)
        #expect(StandbyTerm.next(after: StandbyTerm.maxValue) == StandbyTerm.maxValue)
    }

    @Test("Ghi rồi đọc lại; chưa có tệp là nhiệm kỳ 0")
    func roundTrip() {
        let record = StandbyTermRecord(term: 7, since: NodeFixtures.t0)
        #expect(StandbyTermRecord.load(record.encoded()) == StandbyTermLoad(record: record, recovered: false))
        #expect(StandbyTermRecord.load(nil).record.term == 0)
        // Dấu nhận quyền trong sổ mới hơn tệp nhiệm kỳ: lấy số lớn hơn; số của máy khác thì không lấy.
        let load = StandbyTermRecord.load(record.encoded(), own: [8], seen: [20])
        #expect(load.record.term == 8 && !load.recovered)
    }

    @Test("Tệp hỏng: số lớn nhất còn đọc được cộng một, không lùi")
    func corruptFile() {
        let good = StandbyTermRecord(term: 7).encoded()
        var broken: [Data] = (1..<good.count).map { good.prefix($0) }
        broken += ["", "[]", "{}", "null", "{\"term\":-3}", "{\"term\":\"7\"}", "{\"term\":99999999999999}"].map {
            Data($0.utf8)
        }
        for data in broken {
            let load = StandbyTermRecord.load(data, own: [6], seen: [7, -5])
            #expect(load.recovered, "\(String(decoding: data, as: UTF8.self))")
            #expect(load.record.term == 8)
        }
        #expect(StandbyTermRecord.load(Data("hỏng".utf8)).record.term == 1)
    }

    @Test("Máy chính mở lại: thấy nhiệm kỳ cao hơn thì hỏi; tệp hỏng không thành cách giành quyền")
    func startup() {
        let own = StandbyTermRecord.load(StandbyTermRecord(term: 6).encoded())
        #expect(MasterStartup.decide(own: own, found: []) == .run)
        #expect(MasterStartup.decide(own: own, found: [.init(term: 6), .init(term: 2)]) == .run)
        #expect(MasterStartup.decide(own: own, found: [.init(term: 2), .init(term: 7)]) == .ask(.init(term: 7)))
        #expect(MasterStartup.decide(own: own, found: [.init(term: Int.max)]) == .run)
        let recovered = StandbyTermRecord.load(Data("hỏng".utf8), seen: [7])
        #expect(recovered.record.term == 8)
        #expect(MasterStartup.decide(own: recovered, found: [.init(term: 7)]) == .ask(.init(term: 7)))
        #expect(MasterStartup.decide(own: recovered, found: []) == .run)
    }
}

@Suite("TM.11: nhận ra máy chính mất hay đứng")
struct MasterLossDetectorTests {
    /// Đưa nhịp tốt mỗi giây từ `start`, trả giờ của nhịp cuối.
    private func follow(_ detector: inout MasterLossDetector, from start: TimeInterval, count: Int) -> TimeInterval {
        detector.reset(now: start)
        for index in 1...count {
            detector.beat(beat(), now: start + Double(index))
        }
        return start + Double(count)
    }

    @Test("Mất một nhịp không báo gì; mất hai nhịp chỉ là nghi ngờ, có nhịp lại thì hết")
    func shortGaps() {
        var detector = MasterLossDetector()
        let last = follow(&detector, from: 100, count: 5)
        #expect(detector.evaluate(now: last + 1.9) == .normal)
        detector.beat(beat(), now: last + 1.95)
        #expect(detector.condition == .normal)
        #expect(detector.evaluate(now: last + 1.95 + 2) == .suspect)
        #expect(detector.evaluate(now: last + 1.95 + 3.9) == .suspect)
        for index in 0..<3 {
            #expect(!detector.condition.isTrouble)
            detector.beat(beat(), now: last + 6 + Double(index))
        }
        #expect(detector.condition == .normal && detector.troubleSeconds == 0)
    }

    @Test("Im lặng 4 giây là mất; đếm từ nhịp cuối; ba nhịp tốt mới về bình thường")
    func lost() {
        var detector = MasterLossDetector()
        let last = follow(&detector, from: 0, count: 3)
        #expect(detector.evaluate(now: last + 2) == .suspect)
        #expect(detector.evaluate(now: last + 3.99) == .suspect)
        #expect(detector.evaluate(now: last + 4) == .lost)
        #expect(detector.evaluate(now: last + 6) == .lost)
        #expect(abs(detector.troubleSeconds - 6) < 1e-6)
        detector.beat(beat(), now: last + 7)
        #expect(detector.condition == .suspect)
        detector.beat(beat(), now: last + 8)
        #expect(detector.condition == .suspect)
        detector.beat(beat(), now: last + 9)
        #expect(detector.condition == .normal)
    }

    @Test("Nhịp vẫn tới nhưng luồng chính hay vòng dựng hình đứng")
    func stalled() {
        var detector = MasterLossDetector()
        let last = follow(&detector, from: 0, count: 3)
        detector.beat(beat(uiAge: 1_999), now: last + 1)
        #expect(detector.condition == .normal)
        detector.beat(beat(uiAge: 2_000), now: last + 2)
        #expect(detector.condition == .suspect)
        detector.beat(beat(uiAge: 5_000), now: last + 3)
        #expect(detector.condition == .stalled)
        #expect(abs(detector.troubleSeconds - 5) < 1e-6)
        // Khung hình đứng chỉ tính khi đang LIVE.
        var frames = MasterLossDetector()
        let from = follow(&frames, from: 0, count: 3)
        frames.beat(beat(frameAge: 9_000, live: false), now: from + 1)
        #expect(frames.condition == .normal)
        frames.beat(beat(frameAge: 5_000), now: from + 2)
        #expect(frames.condition == .stalled)
    }

    @Test("Ba lần kết nối bị từ chối là mất ngay; có nhịp hay nối được thì đếm lại")
    func refused() {
        var detector = MasterLossDetector()
        let last = follow(&detector, from: 0, count: 3)
        detector.connectionRefused(now: last + 0.1)
        detector.connectionRefused(now: last + 0.2)
        detector.connected(now: last + 0.3)
        detector.connectionRefused(now: last + 0.4)
        detector.connectionRefused(now: last + 0.5)
        #expect(detector.condition == .normal)
        detector.connectionRefused(now: last + 0.6)
        #expect(detector.condition == .lost)
    }

    @Test("Đồng hồ lùi hay nhảy xa, số lạ: không báo nhầm")
    func oddClocks() {
        var detector = MasterLossDetector()
        let last = follow(&detector, from: 1_000, count: 3)
        #expect(detector.evaluate(now: last - 500) == .normal)
        #expect(detector.evaluate(now: last - 499) == .normal)
        #expect(detector.evaluate(now: .nan) == .normal)
        #expect(detector.evaluate(now: .infinity) == .normal)
        // Chính máy này vừa ngủ một giờ: chỉ nghi ngờ, có nhịp là hết.
        let awake = follow(&detector, from: 2_000, count: 3)
        #expect(detector.evaluate(now: awake + 3_600) == .suspect)
    }
}

@Suite("TM.11: nhận điều khiển và chuyển quyền")
struct TakeoverPolicyTests {
    /// Bộ nhận quyền với đồng hồ giả, nhịp mỗi giây.
    private struct Harness {
        var policy: TakeoverPolicy
        var time: TimeInterval = 50
        var term = 3

        init(term: Int = 3, ready: Bool = true) {
            policy = TakeoverPolicy(term: term)
            self.term = term
            send(.roleChanged(isStandby: true))
            send(.masterConnected(term: term))
            send(.replicaChanged(ready: ready))
            beats(3)
        }

        @discardableResult
        mutating func send(_ event: TakeoverPolicy.Event, after: TimeInterval = 0) -> [TakeoverPolicy.Effect] {
            time += after
            return policy.handle(event, now: NodeClientTime(uptime: time))
        }

        mutating func beats(_ count: Int) {
            for _ in 0..<count {
                send(.beat(beat(term)), after: 1)
            }
        }

        /// Không có nhịp, xét mỗi nửa giây.
        @discardableResult
        mutating func silence(_ seconds: TimeInterval) -> [TakeoverPolicy.Effect] {
            var all: [TakeoverPolicy.Effect] = []
            for _ in 0..<Int(seconds * 2) {
                all += send(.tick, after: 0.5)
            }
            return all
        }
    }

    private static func steps(_ effects: [TakeoverPolicy.Effect]) -> [TakeoverStep] {
        effects.compactMap {
            if case .perform(let step, _) = $0 { step } else { nil }
        }
    }

    @Test("Mặc định chỉ hỏi: không bao giờ tự nhận")
    func neverAutomaticByDefault() {
        var harness = Harness()
        #expect(harness.policy.phase == .following)
        let effects = harness.silence(120)
        #expect(harness.policy.phase == .asking(.lost))
        #expect(Self.steps(effects).isEmpty)
        #expect(harness.policy.autoSecondsLeft == nil)
        #expect(harness.policy.term == 3)
    }

    @Test("Bấm nhận: ghi nhiệm kỳ trước mọi việc, đủ bước theo thứ tự, mở lại rồi đi tiếp từ dấu")
    func fullTakeover() throws {
        var harness = Harness()
        harness.silence(5)
        var effects = harness.send(.takeoverPressed(confirmed: false))
        #expect(effects == [.phaseChanged(.takingOver(term: 4)), .perform(.saveTerm, term: 4)])
        var done: [TakeoverStep] = []
        for step in TakeoverStep.beforeRelaunch {
            #expect(Self.steps(effects) == [step])
            done.append(step)
            if step == .saveState {
                effects = harness.send(.stepFinished(step, ok: false))
            } else {
                effects = harness.send(.stepFinished(step, ok: true))
            }
        }
        #expect(effects.isEmpty && done.count == 4)
        let marker = try #require(harness.policy.marker)
        #expect(marker == TakeoverMarker(term: 4, reason: .pressed, failed: [.saveState]))
        let line = try #require(NodeCoding.encodeLine(marker))
        #expect(NodeCoding.decode(TakeoverMarker.self, from: line) == marker)

        var resumed = TakeoverPolicy(resuming: marker)
        var now = 10.0
        effects = resumed.handle(.tick, now: NodeClientTime(uptime: now))
        for step in TakeoverStep.afterRelaunch {
            #expect(effects == [.perform(step, term: 4)])
            now += 0.1
            effects = resumed.handle(.stepFinished(step, ok: true), now: NodeClientTime(uptime: now))
        }
        #expect(
            effects == [.phaseChanged(.master(term: 4)), .takeoverFinished(term: 4, failed: [.saveState])])
        // Đã là máy chính: chỉ hỏi khi thấy máy có nhiệm kỳ cao hơn, một lần cho mỗi số.
        #expect(resumed.handle(.otherMasterSeen(term: 4), now: NodeClientTime(uptime: now)).isEmpty)
        #expect(resumed.handle(.otherMasterSeen(term: 5), now: NodeClientTime(uptime: now)) == [.askYield(term: 5)])
        #expect(resumed.handle(.otherMasterSeen(term: 5), now: NodeClientTime(uptime: now)).isEmpty)
        #expect(resumed.phase == .master(term: 4))
    }

    @Test("Bước treo quá hạn thì bỏ qua đi tiếp; ghi nhiệm kỳ hỏng thì về bảng hỏi, lần sau số cao hơn")
    func stuckSteps() {
        var harness = Harness()
        harness.silence(5)
        harness.send(.takeoverPressed(confirmed: false))
        var effects = harness.silence(5)
        #expect(effects.contains(.takeoverFailed(.saveTerm)))
        #expect(harness.policy.phase == .asking(.lost))
        // Câu trả lời muộn của bước đã bỏ: không làm gì.
        #expect(harness.send(.stepFinished(.saveTerm, ok: true)).isEmpty)
        effects = harness.send(.takeoverPressed(confirmed: false))
        #expect(effects.contains(.perform(.saveTerm, term: 5)))
        harness.send(.stepFinished(.saveTerm, ok: true))
        effects = harness.silence(5)
        #expect(Self.steps(effects) == [.switchMode])
        #expect(harness.policy.marker?.failed == [.saveState])
    }

    @Test("Máy chính còn sống: phải xác nhận")
    func confirmWhileAlive() {
        var harness = Harness()
        #expect(harness.send(.takeoverPressed(confirmed: false)) == [.confirmTakeover])
        #expect(harness.policy.phase == .following)
        #expect(Self.steps(harness.send(.takeoverPressed(confirmed: true))) == [.saveTerm])
    }

    @Test("Chưa cần: bảng thu lại, hiện lại ở sự cố sau")
    func decline() {
        var harness = Harness()
        harness.send(.autoTakeoverChanged(5))
        harness.silence(5)
        harness.send(.declinePressed)
        #expect(harness.policy.phase == .declined(.lost))
        #expect(Self.steps(harness.silence(60)).isEmpty)
        harness.beats(3)
        #expect(harness.policy.phase == .following)
        harness.silence(5)
        #expect(harness.policy.phase == .asking(.lost))
    }

    @Test("Tự nhận sau 5 giây; máy chính sống lại giữa chừng thì thôi đếm; bản sao chưa đủ thì không tự nhận")
    func automatic() {
        var harness = Harness()
        harness.send(.autoTakeoverChanged(7))
        #expect(harness.policy.autoTakeover == nil)
        harness.send(.autoTakeoverChanged(5))
        harness.silence(4)
        #expect(harness.policy.autoSecondsLeft == 5)
        harness.silence(4)
        harness.beats(3)
        #expect(harness.policy.phase == .following)
        #expect(Self.steps(harness.silence(8.5)).isEmpty)
        #expect(Self.steps(harness.silence(0.5)) == [.saveTerm])
        #expect(harness.policy.marker?.reason == .automatic)

        var unready = Harness(ready: false)
        unready.send(.autoTakeoverChanged(5))
        #expect(Self.steps(unready.silence(60)).isEmpty)
        #expect(unready.policy.phase == .asking(.lost))
        // Người trực vẫn bấm được.
        #expect(Self.steps(unready.send(.takeoverPressed(confirmed: false))) == [.saveTerm])
    }

    @Test("Chuyển quyền: trả lời, máy chính biết rồi mới nhận; lỗi mạng thì gửi lại tới hạn chót")
    func handover() {
        let t0 = NodeFixtures.t0
        var harness = Harness()
        let offer = StandbyHandover(term: 4, deadline: t0 + 10)
        #expect(
            harness.send(.handover(offer, masterNow: t0))
                == [.phaseChanged(.handingOver(term: 4)), .answerHandover(term: 4)])
        // Gửi lại cùng một tin: đang trả lời rồi.
        #expect(harness.send(.handover(offer, masterNow: t0)).isEmpty)
        harness.send(.handoverAnswered(.failed))
        #expect(harness.silence(1).contains(.answerHandover(term: 4)))
        #expect(Self.steps(harness.send(.handoverAnswered(.accepted))) == [.saveTerm])
        #expect(harness.policy.marker == TakeoverMarker(term: 4, reason: .handover))
    }

    @Test("Chuyển quyền không nhận: quá hạn, bị huỷ, nhiệm kỳ cũ, bản sao chưa đủ")
    func handoverRefused() {
        let t0 = NodeFixtures.t0
        let offer = StandbyHandover(term: 4, deadline: t0 + 10)
        var late = Harness()
        #expect(late.send(.handover(offer, masterNow: t0 + 10)) == [.handoverCancelled])
        #expect(
            late.send(.handover(StandbyHandover(term: 3, deadline: t0 + 10), masterNow: t0)) == [.handoverCancelled])
        var cancelled = Harness()
        cancelled.send(.handover(offer, masterNow: t0))
        #expect(cancelled.send(.handoverAnswered(.refused)).contains(.handoverCancelled))
        #expect(cancelled.policy.phase == .following || cancelled.policy.phase == .suspect)
        var silent = Harness()
        silent.send(.handover(offer, masterNow: nil))
        #expect(silent.silence(10).contains(.handoverCancelled))
        #expect(silent.policy.phase == .asking(.lost))
        var unready = Harness(ready: false)
        #expect(unready.send(.handover(offer, masterNow: t0)) == [.handoverCancelled])
    }

    @Test("Mất vai giữa chừng thì thôi; đang nhận quyền thì không bị kéo về")
    func roleLost() {
        var harness = Harness()
        harness.silence(5)
        harness.send(.roleChanged(isStandby: false))
        #expect(harness.policy.phase == .inactive)
        #expect(harness.silence(20).isEmpty)
        #expect(harness.send(.takeoverPressed(confirmed: true)).isEmpty)
        var taking = Harness()
        taking.send(.takeoverPressed(confirmed: true))
        taking.send(.roleChanged(isStandby: false))
        #expect(taking.policy.phase == .takingOver(term: 4))
    }

    @Test("Nhịp của máy có nhiệm kỳ thấp hơn không tính là máy chính còn sống")
    func staleBeats() {
        var harness = Harness()
        for _ in 0..<5 {
            harness.send(.beat(beat(2)), after: 1)
        }
        #expect(harness.policy.phase == .asking(.lost))
    }
}
