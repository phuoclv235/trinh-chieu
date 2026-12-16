import CorruptCorpus
import Foundation
import Testing

@testable import CurtainKit

typealias Policy = CurtainRelaunchPolicy

/// Bọc kiểu giá trị trong lớp để gọi được bên trong `#expect` (macro không nhận lời gọi `mutating`).
final class PolicyDriver {
    private var policy: Policy
    init(now: TimeInterval) { policy = Policy(now: now) }
    func handle(_ event: Policy.Event, now: TimeInterval) -> [Policy.Action] { policy.handle(event, now: now) }
    var phase: Policy.Phase { policy.phase }
    var relaunchCount: Int { policy.relaunchCount }
    var crashLoopWindow: TimeInterval { policy.crashLoopWindow }
}

/// Màn chắn vừa chạy lúc 0, Hệ thống nối vào lúc 1.
private func connectedPolicy() -> PolicyDriver {
    let policy = PolicyDriver(now: 0)
    _ = policy.handle(.appConnected(crashLoopWindow: 60), now: 1)
    return policy
}

@Suite("Chính sách mở lại của Màn chắn")
struct CurtainRelaunchPolicyTests {
    @Test("Hệ thống gửi bye: đóng cửa sổ, thoát, không mở lại")
    func byeExits() {
        let policy = connectedPolicy()
        #expect(policy.handle(.appSaidBye, now: 5) == [.closeWindowsAndExit])
        #expect(policy.handle(.connectionLost, now: 5) == [])
        #expect(policy.handle(.tick, now: 500) == [])
        #expect(policy.phase == .finished)
    }

    @Test("Ổ cắm đóng mà không có bye: giữ hình, mở lại ngay")
    func connectionLostRelaunchesImmediately() {
        let policy = connectedPolicy()
        #expect(policy.handle(.connectionLost, now: 3_600) == [.hold, .relaunch(after: 0)])
        #expect(policy.phase == .awaitingApp(deadline: 3_620.0))
    }

    @Test("Sống đủ 60 giây sau khi nối: bộ đếm về 0")
    func healthyRunResetsCounter() {
        let policy = connectedPolicy()
        _ = policy.handle(.connectionLost, now: 10)
        _ = policy.handle(.appConnected(crashLoopWindow: 60), now: 11)
        #expect(policy.relaunchCount == 1)
        #expect(policy.handle(.tick, now: 71) == [])
        #expect(policy.relaunchCount == 0)
        #expect(policy.handle(.connectionLost, now: 72) == [.hold, .relaunch(after: 0)])
    }

    @Test("Chết lại sau 59 giây là một lần hỏng; sau 60 giây thì không", arguments: [(59.0, 1.0), (60.0, 0.0)])
    func crashLoopBoundary(alive: Double, expectedDelay: Double) {
        let policy = connectedPolicy()
        _ = policy.handle(.connectionLost, now: 10)
        _ = policy.handle(.appConnected(crashLoopWindow: 60), now: 20)
        #expect(policy.handle(.connectionLost, now: 20 + alive) == [.hold, .relaunch(after: expectedDelay)])
    }

    @Test("Mở lại lần 2 sau 1 giây, lần 3 sau 3 giây, hỏng tiếp thì thôi và hiện hộp thoại")
    func threeStrikes() {
        let policy = connectedPolicy()
        #expect(policy.handle(.connectionLost, now: 10) == [.hold, .relaunch(after: 0)])
        _ = policy.handle(.appConnected(crashLoopWindow: 60), now: 12)
        #expect(policy.handle(.connectionLost, now: 15) == [.hold, .relaunch(after: 1)])
        _ = policy.handle(.appConnected(crashLoopWindow: 60), now: 18)
        #expect(policy.handle(.connectionLost, now: 20) == [.hold, .relaunch(after: 3)])
        _ = policy.handle(.appConnected(crashLoopWindow: 60), now: 25)
        #expect(policy.handle(.connectionLost, now: 30) == [.hold, .showGiveUpAlert])
        #expect(policy.phase == .gaveUp)
        #expect(policy.handle(.tick, now: 10_000) == [])
    }

    @Test("Không thấy hello sau 19 giây thì còn chờ, 20 giây thì là một lần hỏng", arguments: [19.0, 20.0])
    func helloTimeoutBoundary(waited: Double) {
        let policy = connectedPolicy()
        _ = policy.handle(.connectionLost, now: 10)
        let actions = policy.handle(.tick, now: 10 + waited)
        if waited < 20 {
            #expect(actions == [])
            #expect(policy.phase == .awaitingApp(deadline: 30.0))
        } else {
            #expect(actions == [.hold, .relaunch(after: 1)])
            // Hạn chờ hello tính từ lúc thật sự mở (sau khoảng chờ 1 giây).
            #expect(policy.phase == .awaitingApp(deadline: 51.0))
        }
    }

    @Test("Ba lần không thấy hello: thôi, giữ hình")
    func helloTimeoutsGiveUp() {
        let policy = connectedPolicy()
        _ = policy.handle(.connectionLost, now: 10)
        #expect(policy.handle(.tick, now: 30) == [.hold, .relaunch(after: 1)])
        #expect(policy.handle(.tick, now: 51) == [.hold, .relaunch(after: 3)])
        #expect(policy.handle(.tick, now: 74) == [.hold, .showGiveUpAlert])
    }

    @Test("Hộp thoại: Mở lại Hệ thống thử đúng một lần")
    func userReopenTriesOnce() {
        let policy = givenUp()
        #expect(policy.handle(.userChoseReopen, now: 100) == [.relaunch(after: 0)])
        _ = policy.handle(.appConnected(crashLoopWindow: 60), now: 102)
        #expect(policy.handle(.connectionLost, now: 105) == [.hold, .showGiveUpAlert])
        // Lần này sống đủ thì về như thường.
        _ = policy.handle(.userChoseReopen, now: 200)
        _ = policy.handle(.appConnected(crashLoopWindow: 60), now: 201)
        #expect(policy.handle(.connectionLost, now: 300) == [.hold, .relaunch(after: 0)])
    }

    @Test("Hộp thoại: Bỏ hình đang giữ thì đóng và thoát")
    func userDismiss() {
        let policy = givenUp()
        #expect(policy.handle(.userChoseDismiss, now: 100) == [.closeWindowsAndExit])
        #expect(policy.phase == .finished)
    }

    @Test("Nút hộp thoại không có tác dụng khi chưa thôi")
    func dialogEventsIgnoredOtherwise() {
        let policy = connectedPolicy()
        #expect(policy.handle(.userChoseReopen, now: 5) == [])
        #expect(policy.handle(.userChoseDismiss, now: 5) == [])
        #expect(policy.phase == .connected(since: 1.0))
    }

    @Test("Tắt máy hoặc gói ứng dụng vắng: thoát, không mở lại", arguments: [Policy.Event.powerOff, .bundleMissing])
    func exitWithoutRelaunch(event: Policy.Event) {
        let policy = connectedPolicy()
        _ = policy.handle(.connectionLost, now: 10)
        #expect(policy.handle(event, now: 10) == [.closeWindowsAndExit])
        #expect(policy.handle(.tick, now: 100) == [])
        #expect(policy.handle(.appConnected(crashLoopWindow: 60), now: 100) == [])
    }

    @Test("Chưa từng có Hệ thống nào nối vào trong 30 giây: thoát", arguments: [29.0, 30.0])
    func orphanBoundary(waited: Double) {
        let policy = PolicyDriver(now: 100)
        let actions = policy.handle(.tick, now: 100 + waited)
        #expect(actions == (waited < 30 ? [] : [.closeWindowsAndExit]))
        #expect(policy.handle(.connectionLost, now: 100 + waited) == [])
    }

    @Test("crashLoopWindow lấy từ hello, có chặn biên")
    func windowFromHello() {
        let policy = PolicyDriver(now: 0)
        _ = policy.handle(.appConnected(crashLoopWindow: 10), now: 0)
        #expect(policy.crashLoopWindow == 10.0)
        _ = policy.handle(.connectionLost, now: 1)
        _ = policy.handle(.appConnected(crashLoopWindow: 10), now: 2)
        #expect(policy.handle(.connectionLost, now: 12) == [.hold, .relaunch(after: 0)])
        _ = policy.handle(.appConnected(crashLoopWindow: .infinity), now: 13)
        #expect(policy.crashLoopWindow == Policy.defaultCrashLoopWindow)
        _ = policy.handle(.appConnected(crashLoopWindow: -5), now: 14)
        #expect(policy.crashLoopWindow == 1.0)
    }

    @Test("Thử ngẫu nhiên 20 hạt giống × 10.000 sự kiện: không quá 3 lần mở lại liền, không gì sau khi thoát")
    func fuzzInvariants() {
        let events: [Policy.Event] = [
            .appConnected(crashLoopWindow: 60), .appConnected(crashLoopWindow: 60), .appSaidBye, .connectionLost,
            .connectionLost, .tick, .tick, .tick, .tick, .powerOff, .bundleMissing, .userChoseReopen, .userChoseDismiss,
        ]
        for seed in UInt64(1)...20 {
            var random = SeededRandom(seed: seed)
            var now = 0.0
            let policy = PolicyDriver(now: now)
            var streak = 0
            var connectedAt: Double?
            var exits = 0
            for _ in 0..<10_000 {
                now += Double(random.next(below: 40_000)) / 1_000
                var event = events[Int(random.next(below: UInt64(events.count)))]
                // Ít sự kiện kết thúc để chuỗi dài hơn.
                if [.appSaidBye, .powerOff, .bundleMissing, .userChoseDismiss].contains(event),
                    random.next(below: 50) != 0
                {
                    event = .tick
                }
                let before = policy.phase
                if event == .userChoseReopen, before == .gaveUp { streak = 0 }
                if case .appConnected = event, before == .gaveUp { streak = 0 }
                if let since = connectedAt, now - since >= 60 { streak = 0 }
                let actions = policy.handle(event, now: now)
                if before == .finished {
                    #expect(actions.isEmpty)
                    continue
                }
                if case .connected = policy.phase {
                    if case .connected = before {} else { connectedAt = now }
                } else {
                    connectedAt = nil
                }
                for action in actions {
                    switch action {
                    case .relaunch:
                        streak += 1
                        #expect(streak <= Policy.maxRelaunches, "hạt giống \(seed)")
                        #expect(policy.phase != .finished)
                    case .closeWindowsAndExit:
                        exits += 1
                        #expect(policy.phase == .finished)
                    case .showGiveUpAlert:
                        #expect(policy.phase == .gaveUp)
                    case .hold:
                        break
                    }
                }
                if [.appSaidBye, .powerOff, .bundleMissing].contains(event) {
                    #expect(policy.phase == .finished)
                }
                // Sau một lần chết, hình luôn được giữ (chờ Hệ thống mới hoặc đã thôi) cho tới khi thoát.
                if event == .connectionLost, case .connected = before {
                    #expect(actions.first == .hold)
                }
            }
            #expect(exits <= 1)
        }
    }

    private func givenUp() -> PolicyDriver {
        let policy = connectedPolicy()
        _ = policy.handle(.connectionLost, now: 10)
        _ = policy.handle(.connectionLost, now: 10)
        _ = policy.handle(.tick, now: 30)
        _ = policy.handle(.tick, now: 51)
        _ = policy.handle(.tick, now: 74)
        return policy
    }
}
