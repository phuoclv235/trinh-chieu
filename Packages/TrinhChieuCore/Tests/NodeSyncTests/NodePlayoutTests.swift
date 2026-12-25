import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.16: mốc phát chung")
struct NodePlayoutTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    /// Giờ máy chủ ứng với uptime `u` của máy con.
    static func master(_ uptime: TimeInterval) -> Date {
        NodeFrameSyncTests.master(uptime)
    }

    /// Đồng hồ máy con đã đo `count` mẫu, đường 1 ms, không sai.
    static func estimator(samples count: Int = 8, at uptime: TimeInterval = 100) -> ClockEstimator {
        var clock = ClockEstimator()
        for index in 0..<count {
            let t1 = uptime - Double(count - index) * 0.05
            clock.add(ClockSample(t1: t1, t2: master(t1 + 0.001), t3: master(t1 + 0.001), t4: t1 + 0.002))
        }
        return clock
    }

    static func presented(_ revision: UInt64, _ target: OutputTarget = .program) -> NodePresentedScene {
        NodePresentedScene(
            target: target, epoch: F.epochA, revision: revision,
            scene: F.scene(revision, [F.textLayer("T\(revision)")]), pendingMedia: [], unsupportedInputs: [],
            isComplete: true)
    }

    // MARK: - NodePlayout, NodePlayoutClock, NodePlayoutSlew

    @Test("NodePlayout: mã hoá đúng từng byte, kẹp khoảng, đọc khoan dung")
    func playoutCoding() {
        #expect(NodeCoding.encodeLine(NodePlayout(delayMs: 1000, serial: 3)) == #"{"delayMs":1000,"serial":3}"#)
        #expect(NodePlayout(delayMs: 9000).delayMs == 3000)
        #expect(NodePlayout(delayMs: -5).delayMs == 0)
        let cases: [(String, NodePlayout)] = [
            (#"{"delayMs":1500,"serial":7,"moi":true}"#, NodePlayout(delayMs: 1500, serial: 7)),
            (#"{"delayMs":99999}"#, NodePlayout(delayMs: 3000)),
            (#"{"delayMs":"x","serial":-1}"#, .immediate),
            ("{}", .immediate),
        ]
        for (text, expected) in cases {
            #expect(NodeCoding.decode(NodePlayout.self, from: text) == expected, "\(text)")
        }
        #expect(NodeCoding.decode(NodePlayout.self, from: "[") == nil)
        #expect(NodeEventName.all.contains(NodeEventName.playout))
    }

    @Test("NodePlayoutClock: giờ máy chủ cộng độ trễ trên đồng hồ máy con; đồng hồ chưa tin thì nil")
    func playoutClock() throws {
        let playout = NodePlayout(delayMs: 1000)
        let due = NodePlayoutClock(playout: playout, clock: Self.estimator()).due(serverTime: Self.master(100))
        #expect(abs(try #require(due) - 101) < 1e-3)
        let untrusted = Self.estimator(samples: NodeFrameSync.minClockSamples - 1)
        #expect(NodePlayoutClock(playout: playout, clock: untrusted).due(serverTime: Self.master(100)) == nil)
        #expect(NodePlayoutClock(delay: .nan, clock: Self.estimator()).delay == 0)
    }

    @Test("Đổi độ trễ: chênh nhỏ trượt 5 ms mỗi giây, chênh trên 300 ms nhảy")
    func slew() {
        var slew = NodePlayoutSlew()
        let kq1 = slew.receive(NodePlayout(delayMs: 1000, serial: 1), now: 0)
        #expect(kq1)
        #expect(slew.delay(at: 0) == 1)
        let kq2 = slew.receive(NodePlayout(delayMs: 1200, serial: 2), now: 10)
        #expect(kq2)
        #expect(abs(slew.delay(at: 20) - 1.05) < 1e-9)
        #expect(slew.delay(at: 60) == 1.2)
        // Đổi giữa lúc trượt: tính từ chỗ đang đứng.
        let kq3 = slew.receive(NodePlayout(delayMs: 1000, serial: 3), now: 20)
        #expect(kq3)
        #expect(abs(slew.delay(at: 22) - 1.04) < 1e-9)
        let kq4 = slew.receive(NodePlayout(delayMs: 2000, serial: 4), now: 30)
        #expect(kq4)
        #expect(slew.delay(at: 30) == 2)
        slew.reset()
        #expect(!slew.isActive(at: 31))
    }

    @Test("Đổi dồn dập: tối đa một lần mỗi 2 giây, lấy bản cuối; số cũ và bản trùng bị bỏ")
    func slewThrottle() {
        var slew = NodePlayoutSlew()
        let kq5 = slew.receive(NodePlayout(delayMs: 1000, serial: 5), now: 0)
        #expect(kq5)
        let kq6 = slew.receive(NodePlayout(delayMs: 1000, serial: 5), now: 0.1)
        #expect(!kq6)
        let kq7 = slew.receive(NodePlayout(delayMs: 2000, serial: 4), now: 0.2)
        #expect(!kq7)
        let kq8 = slew.receive(NodePlayout(delayMs: 1600, serial: 6), now: 0.3)
        #expect(!kq8)
        let kq9 = slew.receive(NodePlayout(delayMs: 1800, serial: 7), now: 0.4)
        #expect(!kq9)
        #expect(slew.nextDeadline == 2)
        let kq10 = slew.advance(now: 1.5)
        #expect(!kq10)
        let kq11 = slew.advance(now: 2)
        #expect(kq11)
        #expect(slew.delay(at: 2) == 1.8)
        #expect(slew.nextDeadline == nil)
    }

    // MARK: - NodeApplySchedule

    @Test("Trễ 0: y như TM.7b, kể cả khi có sentAt")
    func scheduleImmediate() {
        let clock = Self.estimator()
        var schedule = NodeApplySchedule()
        let kq12 = schedule.admit(Self.presented(1), applyAt: nil, sentAt: Self.master(100), clock: clock, now: 100)
        #expect(
            kq12
                == .presentNow)
        _ = schedule.admit(Self.presented(2), applyAt: Self.master(100.1), sentAt: nil, clock: clock, now: 100)
        _ = schedule.admit(Self.presented(3), applyAt: Self.master(100.2), sentAt: nil, clock: clock, now: 100.05)
        #expect(schedule.heldCount(.shared(.program)) == 1)
        let kq13 = schedule.takeDue(now: 100.1)
        #expect(kq13.map(\.revision) == [3])
        #expect(schedule.isEmpty)
    }

    @Test("Trễ 1000: 200 cảnh tới so le vẫn đúng thứ tự, không sớm hơn mốc quá 1 ms, đúng nhịp")
    func scheduleKeepsOrder() throws {
        let clock = Self.estimator()
        var random = SeededGenerator(seed: 16)
        var schedule = NodeApplySchedule()
        schedule.delay = 1
        // Cảnh phát mỗi 50 ms, đường 0 đến 150 ms, luồng giữ thứ tự (TCP).
        var arrivals: [(at: TimeInterval, revision: UInt64, sent: TimeInterval)] = []
        var last: TimeInterval = 0
        for index in 0..<200 {
            let sent = 100 + Double(index) * 0.05
            last = max(sent + Double.random(in: 0...0.15, using: &random), last)
            arrivals.append((last, UInt64(index + 1), sent))
        }
        var shown: [UInt64] = []
        func fire(until end: TimeInterval) {
            while let due = schedule.nextDue, due <= end {
                for scene in schedule.takeDue(now: due) {
                    let target = 100 + Double(scene.revision - 1) * 0.05 + 1
                    #expect(due - target > -0.001 && due - target < 0.002, "r\(scene.revision)")
                    shown.append(scene.revision)
                }
            }
        }
        for arrival in arrivals {
            fire(until: arrival.at)
            let decision = schedule.admit(
                Self.presented(arrival.revision), applyAt: nil, sentAt: Self.master(arrival.sent), clock: clock,
                now: arrival.at)
            #expect(decision != .presentNow)
        }
        fire(until: .infinity)
        #expect(shown == (1...200).map { UInt64($0) })
    }

    @Test("Trễ: đầy 64 thì bỏ cảnh ở giữa, cảnh sắp lên và cảnh cuối còn; flush trả cảnh cuối mỗi kênh")
    func scheduleLimits() {
        let clock = Self.estimator()
        var schedule = NodeApplySchedule()
        schedule.delay = 1
        for index in 0..<100 {
            _ = schedule.admit(
                Self.presented(UInt64(index + 1)), applyAt: nil, sentAt: Self.master(100 + Double(index) * 0.005),
                clock: clock, now: 100 + Double(index) * 0.005)
        }
        #expect(schedule.heldCount(.shared(.program)) == NodeApplySchedule.maxHeld)
        let kq14 = schedule.takeDue(now: 101.001)
        #expect(kq14.map(\.revision) == [1])
        _ = schedule.admit(
            Self.presented(7, .stage), applyAt: nil, sentAt: Self.master(100.5), clock: clock, now: 100.5)
        let kq15 = schedule.flush()
        #expect(kq15.map(\.revision).sorted() == [7, 100])
        #expect(schedule.isEmpty)
    }

    @Test("Trễ: applyAt thắng sentAt; quá muộn, đồng hồ chưa tin, mốc xa quá thì vẽ ngay; đổi trễ thì mốc dời theo")
    func scheduleEdges() throws {
        let clock = Self.estimator()
        var schedule = NodeApplySchedule()
        schedule.delay = 1
        let decision = schedule.admit(
            Self.presented(1), applyAt: Self.master(100.1), sentAt: Self.master(100), clock: clock, now: 100)
        guard case .hold(let due) = decision else {
            Issue.record("phải giữ")
            return
        }
        #expect(abs(due - 101.1) < 1e-3)
        schedule.delay = 1.5
        #expect(abs(try #require(schedule.nextDue) - 101.6) < 1e-3)
        // Muộn hơn mốc: vẽ ngay và bỏ cảnh cũ đang chờ.
        let kq16 = schedule.admit(Self.presented(2), applyAt: nil, sentAt: Self.master(98), clock: clock, now: 100)
        #expect(
            kq16
                == .presentNow)
        #expect(schedule.isEmpty)
        let kq17 = schedule.admit(Self.presented(3), applyAt: nil, sentAt: Self.master(100), clock: .init(), now: 100)
        #expect(
            kq17
                == .presentNow)
        let kq18 = schedule.admit(Self.presented(4), applyAt: nil, sentAt: Self.master(200), clock: clock, now: 100)
        #expect(
            kq18
                == .presentNow)
    }

    // MARK: - NodeInputPlayoutQueue

    private static func frame(_ at: TimeInterval, key: Bool = false) -> NodeInputRecord {
        let pts = UInt64((master(at).timeIntervalSince1970 * 1000).rounded())
        return NodeInputRecord(type: .frame, isKeyFrame: key, pts: pts, payload: Data([1]))
    }

    private static func isTimed(_ item: NodeInputPlayoutQueue.Item) -> TimeInterval? {
        if case .at(let time) = item.presentation {
            return time
        }
        return nil
    }

    @Test("Khung nguồn vào: giữ còn nén, đưa giải nén sớm 80 ms, trình ở mốc; bù riêng dời mốc")
    func inputDue() throws {
        let clock = NodePlayoutClock(delay: 1, clock: Self.estimator())
        var queue = NodeInputPlayoutQueue()
        let kq19 = queue.add(Self.frame(100, key: true), clock: clock, now: 100.1)
        #expect(kq19.isEmpty)
        let deadline = try #require(queue.nextDeadline(clock: clock))
        #expect(abs(deadline - 100.92) < 2e-3)
        let kq20 = queue.take(clock: clock, now: deadline - 0.01)
        #expect(kq20.isEmpty)
        let items = queue.take(clock: clock, now: deadline)
        #expect(items.count == 1)
        #expect(abs(try #require(items.first.flatMap(Self.isTimed)) - 101) < 2e-3)
        queue.offsetMs = 200
        _ = queue.add(Self.frame(101), clock: clock, now: 101)
        #expect(abs(try #require(queue.nextDeadline(clock: clock)) - 102.12) < 2e-3)
    }

    @Test("Khung nguồn vào muộn: dưới 100 ms trình ngay, quá thì chỉ giải nén và đếm một lần đứng")
    func inputLate() {
        let clock = NodePlayoutClock(delay: 1, clock: Self.estimator())
        var queue = NodeInputPlayoutQueue()
        let kq21 = queue.add(Self.frame(100, key: true), clock: clock, now: 101.05)
        #expect(kq21.map(\.presentation) == [.now])
        #expect(queue.stalls == 0)
        let kq22 = queue.add(Self.frame(100.1), clock: clock, now: 101.3)
        #expect(kq22.map(\.presentation) == [.never])
        let kq23 = queue.add(Self.frame(100.15), clock: clock, now: 101.35)
        #expect(kq23.map(\.presentation) == [.never])
        #expect(queue.stalls == 1)
        let kq24 = queue.add(Self.frame(100.33), clock: clock, now: 101.36)
        #expect(kq24.map(\.presentation) == [.now])
        #expect(queue.droppedFrames == 0)
    }

    @Test("Khung nguồn vào vượt 3,5 giây: bỏ trọn tới khung khoá kế; không có khung khoá thì xin")
    func inputOverflow() {
        let clock = NodePlayoutClock(delay: 3, clock: Self.estimator())
        var queue = NodeInputPlayoutQueue(offsetMs: 800)
        // Độ trễ 3 giây cộng bù riêng 0,8 giây: hàng dài hơn trần. Khung khoá mỗi 2 giây, 25 khung mỗi giây.
        for index in 0..<100 {
            _ = queue.add(
                Self.frame(101 + Double(index) * 0.04, key: index % 50 == 0), clock: clock,
                now: 101 + Double(index) * 0.04)
        }
        #expect(queue.droppedFrames == 50)
        #expect(queue.frameCount == 50)
        let kq25 = queue.takeKeyFrameRequest()
        #expect(!kq25)
        var lone = NodeInputPlayoutQueue(offsetMs: 800)
        for index in 0..<100 {
            _ = lone.add(
                Self.frame(101 + Double(index) * 0.04, key: index == 0), clock: clock, now: 101 + Double(index) * 0.04)
        }
        #expect(lone.isEmpty)
        let kq26 = lone.takeKeyFrameRequest()
        #expect(kq26)
        let kq27 = lone.takeKeyFrameRequest()
        #expect(!kq27)
        _ = lone.add(Self.frame(105.5, key: true), clock: clock, now: 105.5)
        #expect(lone.frameCount == 1)
    }

    @Test("Khung nguồn vào: trễ 0 hay đồng hồ chưa tin thì đi thẳng")
    func inputPassThrough() {
        var queue = NodeInputPlayoutQueue()
        for clock in [
            NodePlayoutClock(delay: 0, clock: Self.estimator()), NodePlayoutClock(delay: 1, clock: ClockEstimator()),
        ] {
            let kq28 = queue.add(Self.frame(50), clock: clock, now: 100)
            #expect(kq28.map(\.presentation) == [.now])
            #expect(queue.isEmpty)
        }
        let kq29 = queue.add(.heartbeat(pts: 1), clock: .init(delay: 0, clock: .init()), now: 1)
        #expect(kq29.isEmpty)
    }

    @Test("NodeInputItem.offsetMs: 0 thì không ghi khoá; hỏng là 0; kẹp khoảng")
    func inputOffset() throws {
        let id = InputSourceID("may-anh")
        let plain = NodeInputItem(id: id, width: 1280, height: 720, fps: 30)
        let text = try #require(NodeCoding.encodeLine(plain))
        #expect(!text.contains("offsetMs"))
        #expect(NodeCoding.decode(NodeInputItem.self, from: text) == plain)
        let shifted = NodeInputItem(id: id, width: 1280, height: 720, fps: 30, offsetMs: 120)
        let shiftedText = try #require(NodeCoding.encodeLine(shifted))
        #expect(NodeCoding.decode(NodeInputItem.self, from: shiftedText) == shifted)
        let broken = shiftedText.replacingOccurrences(of: "120", with: "\"x\"")
        #expect(NodeCoding.decode(NodeInputItem.self, from: broken)?.offsetMs == 0)
        #expect(NodeInputItem(id: id, width: 1, height: 1, fps: 1, offsetMs: 5000).offsetMs == 1000)
    }

    // MARK: - Video, nhạc nền, tiếng chương trình

    @Test("Video: đích lùi đúng độ trễ; mốc lần tua mới chưa tới lượt thì theo mốc lần tua cũ")
    func video() {
        let start = VideoSyncTests.start
        let video = VideoSyncTests.video()
        #expect(
            VideoSyncTarget.target(for: video, masterNow: start + 12.5, duration: 600, delay: 1) == .playing(11.5))
        let seek = VideoSeek(id: UUID(hashing: "tua"), offset: 100, at: start + 20)
        var book = VideoSyncBook()
        for second in 15...20 {
            let after = second >= 20
            book.receive(
                NodeVideoClock(
                    at: start + Double(second),
                    items: [
                        NodeVideoClockItem(
                            playbackID: video.playbackID, position: after ? 99.7 : Double(second) - 0.3,
                            seekID: after ? seek.id : nil)
                    ]))
        }
        // Máy con còn chiếu cảnh trước lần tua: đúng chỗ là 20,4 − 1 − 0,3.
        let before = book.step(
            videos: [video], samples: [video.playbackID: VideoSyncTests.sample(19.1)], masterNow: start + 20.4, now: 0,
            delay: 1)
        #expect(before.isEmpty)
        // Cảnh có lần tua đã lên: theo mốc của lần tua đó.
        let sought = VideoSyncTests.video(seek: seek)
        var other = book
        let later = other.step(
            videos: [sought], samples: [video.playbackID: VideoSyncTests.sample(100.2)], masterNow: start + 21.5,
            now: 1, delay: 1)
        #expect(later.isEmpty)
        #expect(
            VideoSyncTarget.target(for: sought, masterNow: start + 21.5, duration: 600, delay: 1) == .playing(100.5))
    }

    @Test("Nhạc nền: vị trí lùi đúng độ trễ; tạm dừng thì giữ nguyên")
    func audio() {
        let start = VideoSyncTests.start
        var state = NodeAudioState(
            mediaID: MediaID("nhac"), playbackID: UUID(hashing: "lan-1"), startedAt: start, offset: 5)
        #expect(NodeAudioSync.position(state: state, nowMaster: start + 10) == 15)
        #expect(NodeAudioSync.position(state: state, nowMaster: start + 10, delay: 1) == 14)
        let local = Date(timeIntervalSince1970: 500)
        let plain = NodeAudioSync.localState(state, masterNow: start + 10, localNow: local)
        let shifted = NodeAudioSync.localState(state, masterNow: start + 10, localNow: local, delay: 1)
        #expect(shifted.startedAt == plain.startedAt + 1)
        state.isPaused = true
        #expect(NodeAudioSync.position(state: state, nowMaster: start + 10, delay: 1) == 5)
    }

    @Test("Tiếng chương trình theo độ trễ đang áp; trễ 0 thì theo delayMs")
    func programAudioDelay() {
        let value = NodeProgramAudio(on: true, delayMs: 200)
        #expect(value.playbackDelay(playout: 0) == value.playbackDelay)
        #expect(value.playbackDelay(playout: 1.04) == 1.04)
        #expect(value.playbackDelay(playout: .nan) == value.playbackDelay)
    }

    // MARK: - NodePlayoutAdvisor

    private static func stats(_ roundTripMs: Double, _ jitterMs: Double, stalls: Int = 0) -> NodeLinkStats {
        NodeLinkStats(roundTrip: roundTripMs / 1000, jitter: jitterMs / 1000, stalls: stalls)
    }

    @Test("Đề nghị theo đường truyền: bảng của đặc tả")
    func suggestion() {
        #expect(NodePlayoutAdvisor.suggestion(Self.stats(20, 2)) == 1000)
        #expect(NodePlayoutAdvisor.suggestion(Self.stats(80, 30)) == 1000)
        #expect(NodePlayoutAdvisor.suggestion(Self.stats(200, 80)) == 1100)
        #expect(NodePlayoutAdvisor.suggestion(Self.stats(900, 400)) == 3000)
    }

    @Test("Tự chỉnh: mạng nội bộ 0, lần đầu 1000, không LIVE thì theo sau 30 giây")
    func advisorAuto() {
        var advisor = NodePlayoutAdvisor()
        let kq30 = advisor.update(link: .lan, stats: nil, current: 0, mode: .auto, isLive: false, now: F.t0)
        #expect(
            kq30.delayMs == 0)
        let kq31 = advisor.update(link: .far, stats: nil, current: 0, mode: .auto, isLive: false, now: F.t0)
        #expect(
            kq31.delayMs == 1000)
        let weak = Self.stats(300, 100)
        let target = NodePlayoutAdvisor.suggestion(weak)
        for second in stride(from: 0.0, to: 30, by: 5) {
            let advice = advisor.update(
                link: .far, stats: weak, current: 1000, mode: .auto, isLive: false, now: F.t0 + second)
            #expect(advice.delayMs == 1000)
        }
        let settled = advisor.update(
            link: .far, stats: weak, current: 1000, mode: .auto, isLive: false, now: F.t0 + 30)
        #expect(settled.delayMs == target)
        #expect(settled.reason == .settled)
    }

    @Test("Tự chỉnh lúc LIVE: chỉ tăng, mỗi lần tới 500 ms, trần 3000; đường tốt lên thì giữ")
    func advisorLive() {
        var advisor = NodePlayoutAdvisor()
        var current = 1000
        var changes: [Int] = []
        for second in stride(from: 0.0, through: 300, by: 5) {
            let advice = advisor.update(
                link: .far, stats: Self.stats(900, 400), current: current, mode: .auto, isLive: true, now: F.t0 + second
            )
            #expect(advice.delayMs >= current && advice.delayMs - current <= 500)
            if advice.delayMs != current {
                #expect(advice.reason == .weakLink)
                changes.append(advice.delayMs)
                current = advice.delayMs
            }
        }
        #expect(changes == [1500, 2000, 2500, 3000])
        for second in stride(from: 305.0, through: 600, by: 5) {
            let advice = advisor.update(
                link: .far, stats: Self.stats(20, 2), current: current, mode: .auto, isLive: true, now: F.t0 + second)
            #expect(advice.delayMs == 3000)
        }
    }

    @Test("Chỉnh tay: không tự đổi, chỉ báo mức nên dùng")
    func advisorManual() {
        var advisor = NodePlayoutAdvisor()
        for second in stride(from: 0.0, through: 60, by: 5) {
            let advice = advisor.update(
                link: .far, stats: Self.stats(200, 80), current: 500, mode: .manual, isLive: false, now: F.t0 + second)
            #expect(advice.delayMs == 500)
            #expect(advice.recommendedMs == 1100)
        }
        let kq32 = advisor.update(
            link: .far, stats: Self.stats(20, 2), current: 2000, mode: .manual, isLive: true, now: F.t0)
        #expect(
            kq32
                .recommendedMs == nil)
    }

    // MARK: - NodeClient

    static func scene(_ revision: UInt64, sent: TimeInterval) -> String {
        H.json(
            NodeSceneEnvelope(
                epoch: F.epochA, target: .program, scene: F.scene(revision, [F.textLayer("T\(revision)")]),
                sentAt: master(sent)))
    }

    /// Máy con có đồng hồ tin được và độ trễ 1000 ms.
    static func delayedClient() throws -> (ClientHarness, NodeRequestID) {
        var harness = ClientHarness()
        let stream = try NodeFrameSyncTests.onlineWithClock(&harness)
        let effects = harness.send(
            .streamBytes(stream, H.sse([(3, "playout", H.json(NodePlayout(delayMs: 1000, serial: 1)))])))
        #expect(
            effects.contains {
                if case .playout(let value) = $0 {
                    return value.delayMs == 1000
                }
                return false
            })
        return (harness, stream)
    }

    @Test("NodeClient: các cảnh trong một khối đều lên, mỗi cảnh ở mốc của nó")
    func clientQueues() throws {
        var (harness, stream) = try Self.delayedClient()
        let start = harness.time
        let held = harness.send(
            .streamBytes(
                stream,
                H.sse([
                    (4, "scene", Self.scene(1, sent: start - 0.3)), (5, "scene", Self.scene(2, sent: start - 0.2)),
                ])))
        #expect(held.presented.isEmpty)
        let wait = try #require(held.timer(.apply))
        #expect(abs(wait - 0.7) < 0.003)
        let first = harness.send(.timerFired(.apply), after: wait)
        #expect(first.presented.map(\.revision) == [1])
        let second = harness.send(.timerFired(.apply), after: try #require(first.timer(.apply)))
        #expect(second.presented.map(\.revision) == [2])
    }

    @Test("NodeClient: phụ đề và nhạc nền chờ cùng độ trễ")
    func clientHoldsCaptions() throws {
        var (harness, stream) = try Self.delayedClient()
        func released(_ effects: [NodeClientEffect]) -> [String] {
            effects.compactMap {
                switch $0 {
                case .audio: "nhạc"
                case .captions(let value): value.isVisible ? "hiện" : "bỏ"
                default: nil
                }
            }
        }
        let events = [(4, "captions", H.json(NodeCaptions.off)), (5, "audio", H.json(NodeAudio.stopped))]
        let held = harness.send(.streamBytes(stream, H.sse(events)))
        #expect(released(held).isEmpty)
        let wait = try #require(held.timer(.apply))
        #expect(abs(wait - 1) < 0.01)
        let fired = harness.send(.timerFired(.apply), after: wait)
        #expect(released(fired) == ["bỏ", "nhạc"])
    }

    @Test("NodeClient: mất máy chủ thì hàng chạy nốt; resync thì lên cảnh cuối ngay")
    func clientDisconnect() throws {
        var (harness, stream) = try Self.delayedClient()
        let start = harness.time
        let body = H.sse([
            (4, "scene", Self.scene(1, sent: start - 0.3)), (5, "scene", Self.scene(2, sent: start - 0.2)),
        ])
        harness.send(.streamBytes(stream, body))
        var lost = harness
        let kq34 = lost.send(.streamClosed(stream))
        #expect(kq34.presented.isEmpty)
        let kq35 = lost.send(.timerFired(.apply), after: 0.71)
        #expect(kq35.presented.map(\.revision) == [1])
        let kq36 = lost.send(.timerFired(.apply), after: 0.1)
        #expect(kq36.presented.map(\.revision) == [2])
        let kq37 = harness.send(.streamBytes(stream, H.sse([(6, "resync", #"{"state":1}"#)])))
        #expect(
            kq37.presented.map(\.revision) == [2])
        // Khung nguồn vào đang chờ bị bỏ khi `resync`, không bị bỏ khi mất máy chủ; không có độ trễ thì không ra việc này.
        #expect(kq37.playoutFlushes == 1)
        #expect(kq34.playoutFlushes == 0)
        var plain = ClientHarness()
        let plainStream = try NodeFrameSyncTests.onlineWithClock(&plain)
        let kq38 = plain.send(.streamBytes(plainStream, H.sse([(3, "resync", #"{"state":1}"#)])))
        #expect(kq38.playoutFlushes == 0)
    }

    @Test("NodeClient: máy ngủ dậy thì lên cảnh cuối ngay và hỏi lại cảnh; máy chủ mở lại thì bỏ độ trễ")
    func clientSleepAndRestart() throws {
        var (harness, stream) = try Self.delayedClient()
        harness.send(.streamBytes(stream, H.sse([(4, "scene", Self.scene(1, sent: harness.time))])))
        var slept = harness
        let woke = slept.send(.timerFired(.clock), after: 60)
        #expect(woke.presented.map(\.revision) == [1])
        #expect(woke.requests.contains { $0.path == "/node/scene" })
        let restarted = harness.send(.streamBytes(stream, H.sse([(5, "hello", H.helloJSON(epoch: F.epochB))])))
        #expect(restarted.presented.map(\.revision) == [1])
        #expect(harness.client.playout == .immediate)
        #expect(harness.client.playoutDelay(now: NodeClientTime(uptime: harness.time)) == 0)
    }

    // MARK: - NodeHub, NodeRouter

    @Test("Hub: đường xa nhận playout rồi programAudio riêng, trong lời chào ngay sau config; nội bộ không nhận gì")
    func hub() async throws {
        let clock = FakeNodeClock()
        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
        let far = F.nodeA
        let lan = F.nodeB
        await hub.setLink(.far, for: far)
        await hub.setProgramAudio(NodeProgramAudio(on: true))
        await hub.setPlayout(NodePlayout(delayMs: 1000), for: far)
        await hub.setPlayout(NodePlayout(delayMs: 1000), for: lan)
        var subs: [NodeID: NodeHub.Subscription] = [:]
        var greetings: [NodeID: [SSEMessage]] = [:]
        for node in [far, lan] {
            let sub = try #require(
                await hub.subscribe(
                    nodeID: node, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: nil,
                    resumeEpoch: nil, now: F.t0))
            subs[node] = sub
            greetings[node] = await hub.takePending(sub)
        }
        let events = try #require(greetings[far]).map(\.event)
        let index = try #require(events.firstIndex(of: NodeEventName.playout))
        #expect(events[index - 1] == NodeEventName.config)
        #expect(greetings[lan]?.contains { $0.event == NodeEventName.playout } == false)
        #expect(await hub.currentProgramAudio(for: far)?.delayMs == 1000)
        #expect(await hub.currentProgramAudio(for: lan)?.delayMs == 200)
        #expect(await hub.currentPlayout(for: lan) == nil)
        // Đổi độ trễ: số tăng; trùng thì không gửi; máy chủ đổi công tắc thì mỗi máy một bản.
        let farSub = try #require(subs[far])
        let lanSub = try #require(subs[lan])
        await hub.setPlayout(NodePlayout(delayMs: 1500), for: far)
        await hub.setPlayout(NodePlayout(delayMs: 1500), for: far)
        let changed = await hub.takePending(farSub)
        #expect(changed.map(\.event) == [NodeEventName.playout, NodeEventName.programAudio])
        #expect(changed.first?.data == #"{"delayMs":1500,"serial":2}"#)
        await hub.setProgramAudio(NodeProgramAudio(on: false))
        let farLine = try #require(await hub.takePending(farSub).last)
        let lanLine = try #require(await hub.takePending(lanSub).last)
        #expect(NodeCoding.decode(NodeProgramAudio.self, from: farLine.data)?.delayMs == 1500)
        #expect(NodeCoding.decode(NodeProgramAudio.self, from: lanLine.data)?.delayMs == 200)
        // Chỉ còn máy đường xa đang nối thì máy chủ không hoãn hình của nó.
        #expect(await hub.hasConnectedNodes)
        await hub.unsubscribe(lanSub)
        #expect(await !hub.hasConnectedNodes)
        // Mang máy về mạng nội bộ: về 0.
        await hub.setLink(.lan, for: far)
        #expect(await hub.currentPlayout(for: far)?.delayMs == 0)
        #expect(await hub.currentProgramAudio(for: far)?.delayMs == 200)
    }

    @Test("Hub: máy con có độ trễ chưa vẽ cảnh vừa phát thì không báo chậm; quá mốc mà chưa vẽ thì báo")
    func hubBehind() async throws {
        let clock = FakeNodeClock()
        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
        await hub.setLink(.far, for: F.nodeA)
        await hub.setPlayout(NodePlayout(delayMs: 1000), for: F.nodeA)
        _ = await hub.subscribe(
            nodeID: F.nodeA, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: nil,
            resumeEpoch: nil, now: F.t0)
        for revision in UInt64(1)...5 {
            await hub.publish(F.publication(revision, stage: 1), now: F.t0 + Double(revision) * 0.5)
        }
        // t0 + 2,5: cảnh 5 vừa phát, mốc của cảnh 3 vừa tới.
        await hub.record(
            report: NodeReport(nodeID: F.nodeA, app: F.app, epoch: F.epochA, applied: [.program: 3]), now: F.t0 + 2.5)
        let status = await hub.statuses(now: F.t0 + 2.5).first
        #expect(status?.behind[.program] ?? 0 == 0)
        let late = await hub.statuses(now: F.t0 + 3.6).first
        #expect(late?.behind[.program] == 2)
    }

    // MARK: - Mô phỏng

    private static func steps(jitter: Int? = nil) throws -> [NodeScriptStep] {
        var text = try String(
            contentsOf: NodeSimulationTests.fixtures.appendingPathComponent("kich-ban-moc-phat-chung.jsonl"),
            encoding: .utf8)
        if let jitter {
            #expect(text.contains("\"jitter\":75"))
            text = text.replacingOccurrences(of: "\"jitter\":75", with: "\"jitter\":\(jitter)")
        }
        return try NodeScript.parse(text).get()
    }

    @Test("Kịch bản mốc phát chung cho đúng tệp mẫu")
    func golden() async throws {
        let result = await NodeSimulation(steps: try Self.steps()).run()
        let expected = try String(
            contentsOf: NodeSimulationTests.fixtures.appendingPathComponent("kich-ban-moc-phat-chung.txt"),
            encoding: .utf8)
        #expect(result.lines.joined(separator: "\n") + "\n" == expected)
        #expect(result.violations.isEmpty)
        #expect(result.checkedSettled)
        #expect(result.nodes.first?.playoutLags.isEmpty == true)
    }

    /// Lệch mốc gồm sai số ước lượng đồng hồ, không vượt nửa độ dao động một chiều. Dao động 80 ms khứ hồi thì chắc chắn
    /// dưới 20 ms; dao động 150 ms thì gần như luôn dưới 20 ms.
    @Test("20 hạt giống: máy đường xa vẽ đủ mọi cảnh, lệch mốc dưới 20 ms khi dao động nhỏ hơn độ trễ")
    func seeds() async throws {
        for (jitter, strict) in [(40, true), (75, false)] {
            let steps = try Self.steps(jitter: jitter)
            var all: [Double] = []
            for seed in UInt64(1)...20 {
                let result = await NodeSimulation(steps: steps, seed: seed).run()
                #expect(result.violations.isEmpty, "hạt giống \(seed): \(result.violations)")
                let lags = try #require(result.nodes.last?.playoutLags)
                #expect(lags.count == 44, "hạt giống \(seed)")
                all += lags.map(abs)
            }
            let worst = all.max() ?? .infinity
            if strict {
                #expect(worst < 20)
            } else {
                #expect(worst < 38.5)
                #expect(Double(all.count { $0 < 20 }) / Double(all.count) > 0.95)
            }
        }
    }

    @Test("Bước playout: thiếu máy con hay ngoài khoảng là lỗi cú pháp")
    func scriptErrors() {
        for line in [
            #"{"at":0,"op":"playout","node":"A","delay":1000}"#,
            #"{"at":0,"op":"node","name":"A"}"# + "\n" + #"{"at":0,"op":"playout","node":"A","delay":5000}"#,
        ] {
            #expect(throws: NodeScriptError.self) { try NodeScript.parse(line).get() }
        }
    }
}

extension [NodeClientEffect] {
    fileprivate var playoutFlushes: Int {
        count {
            if case .playoutFlushed = $0 { true } else { false }
        }
    }
}
