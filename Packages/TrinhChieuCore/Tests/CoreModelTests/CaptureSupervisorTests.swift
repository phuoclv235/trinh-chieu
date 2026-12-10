import Testing

@testable import CoreModel

/// Vòng đời luồng bắt hình (TZ.4 PR 2): bắt đầu, thôi cần thì dừng sau 2 giây, thử lại 1, 2, 5 giây, thời hạn 5 giây.
@Suite("Nguồn bắt hình: vòng đời luồng")
struct CaptureSupervisorTests {
    let safari = InputSourceID("capture-safari")
    let keynote = InputSourceID("capture-keynote")

    @Test("Cần thì bắt đầu một lần; chạy rồi thì không gọi lại")
    func startsOnce() {
        var supervisor = CaptureSupervisor()
        #expect(supervisor.update(demanded: [safari], now: 0) == [.start(safari)])
        #expect(supervisor.update(demanded: [safari], now: 0.5).isEmpty)
        #expect(supervisor.didStart(safari))
        #expect(supervisor.phases[safari] == .running)
        #expect(supervisor.update(demanded: [safari], now: 10).isEmpty)
        #expect(supervisor.nextDeadline == nil)
    }

    @Test("Thôi cần: dừng sau 2 giây; cần lại trong lúc đó thì chạy tiếp, không mở luồng mới")
    func lingers() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari], now: 0)
        _ = supervisor.didStart(safari)
        #expect(supervisor.update(demanded: [], now: 1).isEmpty)
        #expect(supervisor.phases[safari] == .lingering(stopAt: 3))
        #expect(supervisor.nextDeadline == 3)
        #expect(supervisor.update(demanded: [safari], now: 2).isEmpty)
        #expect(supervisor.phases[safari] == .running)
        _ = supervisor.update(demanded: [], now: 4)
        #expect(supervisor.update(demanded: [], now: 5.9).isEmpty)
        #expect(supervisor.update(demanded: [], now: 6) == [.stop(safari)])
        #expect(supervisor.phases.isEmpty)
    }

    @Test("Hỏng liền nhau: thử lại sau 1, 2, 5, 5 giây; chạy được thì đếm lại từ đầu")
    func backoff() {
        var supervisor = CaptureSupervisor()
        var now = 0.0
        var waits: [Double] = []
        for _ in 0..<4 {
            #expect(supervisor.update(demanded: [safari], now: now) == [.start(safari)])
            supervisor.didFail(safari, reason: .noTarget, now: now)
            guard case .waiting(let retryAt, .noTarget) = supervisor.phases[safari] else {
                Issue.record("Phải đang chờ")
                return
            }
            waits.append(retryAt - now)
            #expect(supervisor.update(demanded: [safari], now: retryAt - 0.01).isEmpty)
            now = retryAt
        }
        #expect(waits == [1, 2, 5, 5])
        _ = supervisor.update(demanded: [safari], now: now)
        #expect(supervisor.didStart(safari))
        supervisor.didLose(safari, now: 100)
        #expect(supervisor.phases[safari] == .waiting(retryAt: 101, reason: .lost))
    }

    @Test("Lời gọi bắt đầu quá 5 giây: huỷ và chờ thử lại; kết quả tới muộn thì phải dừng luồng vừa mở")
    func timeout() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari], now: 0)
        #expect(supervisor.nextDeadline == CaptureSupervisor.callTimeoutSeconds)
        #expect(supervisor.update(demanded: [safari], now: 4.9).isEmpty)
        #expect(supervisor.update(demanded: [safari], now: 5) == [.stop(safari)])
        #expect(supervisor.phases[safari] == .waiting(retryAt: 6, reason: .timedOut))
        #expect(!supervisor.didStart(safari))
        #expect(supervisor.update(demanded: [safari], now: 6) == [.start(safari)])
    }

    @Test("Thôi cần khi đang bắt đầu hoặc đang chờ: huỷ, quên số lần hỏng; mất hình lúc đang chờ dừng thì thôi luôn")
    func dropWhileBusy() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari, keynote], now: 0)
        supervisor.didFail(keynote, reason: .notPermitted, now: 0)
        #expect(supervisor.update(demanded: [], now: 0.5) == [.stop(safari)])
        #expect(supervisor.phases.isEmpty)
        #expect(!supervisor.didStart(safari))
        // Cần lại: bắt đầu ngay, không chờ nhịp cũ.
        #expect(supervisor.update(demanded: [keynote], now: 0.6) == [.start(keynote)])
        _ = supervisor.didStart(keynote)
        _ = supervisor.update(demanded: [], now: 1)
        supervisor.didLose(keynote, now: 1.5)
        #expect(supervisor.phases.isEmpty)
        #expect(supervisor.update(demanded: [], now: 10).isEmpty)
    }

    @Test("Khung cuối của nguồn mất hình giữ 5 giây rồi trống")
    func frameHold() {
        #expect(CaptureSupervisor.holdsFrame(lostAt: nil, now: 1_000))
        #expect(CaptureSupervisor.holdsFrame(lostAt: 10, now: 14.9))
        #expect(!CaptureSupervisor.holdsFrame(lostAt: 10, now: 15))
    }

    @Test("Ngẫu nhiên: mỗi nguồn chỉ một luồng mở, luồng mở khớp trạng thái, hẹn giờ luôn ở tương lai")
    func fuzz() {
        var random = FuzzRandom(seed: 0x5CA9)
        let ids = (0..<4).map { InputSourceID("capture-\($0)") }
        var supervisor = CaptureSupervisor()
        var now = 0.0
        var open: Set<InputSourceID> = []
        for _ in 0..<5_000 {
            now += Double(Int.random(in: 0..<30, using: &random)) / 10
            let demanded = ids.filter { _ in Int.random(in: 0..<3, using: &random) > 0 }
            for action in supervisor.update(demanded: demanded, now: now) {
                switch action {
                case .start(let id):
                    #expect(!open.contains(id))
                    open.insert(id)
                case .stop(let id):
                    open.remove(id)
                }
            }
            for id in open.sorted() {
                let roll = Int.random(in: 0..<4, using: &random)
                switch supervisor.phases[id] {
                case .starting where roll == 0:
                    #expect(supervisor.didStart(id))
                case .starting where roll == 1:
                    supervisor.didFail(id, reason: .failed, now: now)
                    open.remove(id)
                case .running where roll == 2, .lingering where roll == 2:
                    supervisor.didLose(id, now: now)
                    open.remove(id)
                default:
                    break
                }
            }
            for id in ids {
                switch supervisor.phases[id] {
                case .starting, .running, .lingering:
                    #expect(open.contains(id))
                case .waiting, nil:
                    #expect(!open.contains(id))
                }
            }
            if let deadline = supervisor.nextDeadline {
                #expect(deadline > now)
            }
        }
    }
}
