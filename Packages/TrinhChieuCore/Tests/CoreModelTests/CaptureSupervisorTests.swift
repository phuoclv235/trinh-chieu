import CorruptCorpus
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
        let result1 = supervisor.update(demanded: [safari], now: 0)
        #expect(result1 == [.start(safari)])
        let result2 = supervisor.update(demanded: [safari], now: 0.5)
        #expect(result2.isEmpty)
        let result3 = supervisor.didStart(safari)
        #expect(result3)
        #expect(supervisor.phases[safari] == .running)
        let result4 = supervisor.update(demanded: [safari], now: 10)
        #expect(result4.isEmpty)
        #expect(supervisor.nextDeadline == nil)
    }

    @Test("Thôi cần: dừng sau 2 giây; cần lại trong lúc đó thì chạy tiếp, không mở luồng mới")
    func lingers() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari], now: 0)
        _ = supervisor.didStart(safari)
        let result5 = supervisor.update(demanded: [], now: 1)
        #expect(result5.isEmpty)
        #expect(supervisor.phases[safari] == .lingering(stopAt: 3))
        #expect(supervisor.nextDeadline == 3)
        let result6 = supervisor.update(demanded: [safari], now: 2)
        #expect(result6.isEmpty)
        #expect(supervisor.phases[safari] == .running)
        _ = supervisor.update(demanded: [], now: 4)
        let result7 = supervisor.update(demanded: [], now: 5.9)
        #expect(result7.isEmpty)
        let result8 = supervisor.update(demanded: [], now: 6)
        #expect(result8 == [.stop(safari)])
        #expect(supervisor.phases.isEmpty)
    }

    @Test("Hỏng liền nhau: thử lại sau 1, 2, 5, 5 giây; chạy được thì đếm lại từ đầu")
    func backoff() {
        var supervisor = CaptureSupervisor()
        var now = 0.0
        var waits: [Double] = []
        for _ in 0..<4 {
            let result9 = supervisor.update(demanded: [safari], now: now)
            #expect(result9 == [.start(safari)])
            supervisor.didFail(safari, reason: .noTarget, now: now)
            guard case .waiting(let retryAt, .noTarget) = supervisor.phases[safari] else {
                Issue.record("Phải đang chờ")
                return
            }
            waits.append(retryAt - now)
            let result10 = supervisor.update(demanded: [safari], now: retryAt - 0.01)
            #expect(result10.isEmpty)
            now = retryAt
        }
        #expect(waits == [1, 2, 5, 5])
        _ = supervisor.update(demanded: [safari], now: now)
        let result11 = supervisor.didStart(safari)
        #expect(result11)
        supervisor.didLose(safari, now: 100)
        #expect(supervisor.phases[safari] == .waiting(retryAt: 101, reason: .lost))
    }

    @Test("Lời gọi bắt đầu quá 5 giây: huỷ và chờ thử lại; kết quả tới muộn thì phải dừng luồng vừa mở")
    func timeout() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari], now: 0)
        #expect(supervisor.nextDeadline == CaptureSupervisor.callTimeoutSeconds)
        let result12 = supervisor.update(demanded: [safari], now: 4.9)
        #expect(result12.isEmpty)
        let result13 = supervisor.update(demanded: [safari], now: 5)
        #expect(result13 == [.stop(safari)])
        #expect(supervisor.phases[safari] == .waiting(retryAt: 6, reason: .timedOut))
        let result14 = supervisor.didStart(safari)
        #expect(!result14)
        let result15 = supervisor.update(demanded: [safari], now: 6)
        #expect(result15 == [.start(safari)])
    }

    @Test("Thôi cần khi đang bắt đầu hoặc đang chờ: huỷ, quên số lần hỏng; mất hình lúc đang chờ dừng thì thôi luôn")
    func dropWhileBusy() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari, keynote], now: 0)
        supervisor.didFail(keynote, reason: .notPermitted, now: 0)
        let result16 = supervisor.update(demanded: [], now: 0.5)
        #expect(result16 == [.stop(safari)])
        #expect(supervisor.phases.isEmpty)
        let result17 = supervisor.didStart(safari)
        #expect(!result17)
        // Cần lại: bắt đầu ngay, không chờ nhịp cũ.
        let result18 = supervisor.update(demanded: [keynote], now: 0.6)
        #expect(result18 == [.start(keynote)])
        _ = supervisor.didStart(keynote)
        _ = supervisor.update(demanded: [], now: 1)
        supervisor.didLose(keynote, now: 1.5)
        #expect(supervisor.phases.isEmpty)
        let result19 = supervisor.update(demanded: [], now: 10)
        #expect(result19.isEmpty)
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
        for _ in 0..<CorpusBudget.rounds(5_000, tsan: 500) {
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
                    let result20 = supervisor.didStart(id)
                    #expect(result20)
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

    @Test("Thiết bị vừa cắm: nguồn đang chờ thử lại ngay, nhịp hỏng không bị xoá; nguồn đang chạy không đổi")
    func retryWaitingNow() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari, keynote], now: 0)
        supervisor.didFail(safari, reason: .inUse, now: 0)
        let started = supervisor.didStart(keynote)
        #expect(started)
        // Hỏng lần hai để nhịp chờ thành 2 giây.
        _ = supervisor.update(demanded: [safari, keynote], now: 1)
        supervisor.didFail(safari, reason: .noTarget, now: 1)
        #expect(supervisor.phases[safari] == .waiting(retryAt: 3, reason: .noTarget))
        supervisor.retryWaitingNow(now: 1.5)
        #expect(supervisor.phases[safari] == .waiting(retryAt: 1.5, reason: .noTarget))
        #expect(supervisor.phases[keynote] == .running)
        let actions = supervisor.update(demanded: [safari, keynote], now: 1.5)
        #expect(actions == [.start(safari)])
        supervisor.didFail(safari, reason: .noTarget, now: 1.5)
        // Lần hỏng thứ ba: nhịp 5 giây, không quay về 1 giây.
        #expect(supervisor.phases[safari] == .waiting(retryAt: 6.5, reason: .noTarget))
    }

    @Test("Camera cắm lại: chờ đứng yên 1 giây rồi mới thử, không thử ngay (TR.9 PR 6)")
    func plugSettles() {
        var supervisor = CaptureSupervisor(plugSettleSeconds: 1)
        _ = supervisor.update(demanded: [safari], now: 0)
        _ = supervisor.didStart(safari)
        supervisor.didLose(safari, now: 10)
        #expect(supervisor.phases[safari] == .waiting(retryAt: 11, reason: .lost))
        // Hỏng thêm để nhịp giãn tới 5 giây, rồi cắm lại.
        _ = supervisor.update(demanded: [safari], now: 11)
        supervisor.didFail(safari, reason: .failed, now: 11)
        _ = supervisor.update(demanded: [safari], now: 13)
        supervisor.didFail(safari, reason: .failed, now: 13)
        #expect(supervisor.phases[safari] == .waiting(retryAt: 18, reason: .failed))
        supervisor.retryWaitingNow(now: 14)
        #expect(supervisor.phases[safari] == .waiting(retryAt: 15, reason: .failed))
        #expect(supervisor.update(demanded: [safari], now: 14.5).isEmpty)
        #expect(supervisor.update(demanded: [safari], now: 15) == [.start(safari)])
        // Mốc đã sớm hơn thời gian chờ thì giữ, không lùi.
        supervisor.didFail(safari, reason: .failed, now: 15)
        supervisor.retryWaitingNow(now: 19.8)
        #expect(supervisor.phases[safari] == .waiting(retryAt: 20, reason: .failed))
    }

    @Test("Camera mất hình 3 lần trong 1 phút: chập chờn, chờ 5 giây trước lần thử kế")
    func flappingCameraWaitsLonger() {
        var supervisor = CaptureSupervisor(plugSettleSeconds: 1)
        _ = supervisor.update(demanded: [safari], now: 0)
        _ = supervisor.didStart(safari)
        for (index, at) in [10.0, 20, 30].enumerated() {
            _ = supervisor.update(demanded: [safari], now: at - 2)
            _ = supervisor.didStart(safari)
            supervisor.didLose(safari, now: at)
            #expect(supervisor.isFlapping(safari, now: at) == (index == 2))
        }
        #expect(supervisor.phases[safari] == .waiting(retryAt: 35, reason: .lost))
        supervisor.retryWaitingNow(now: 31)
        #expect(supervisor.phases[safari] == .waiting(retryAt: 35, reason: .lost))
        // Đứng yên quá một phút thì hết chập chờn.
        #expect(!supervisor.isFlapping(safari, now: 100))
    }

    @Test("Hai lần bắt đầu chồng nhau: kết quả muộn của lần cũ bị bỏ qua, không ghi đè lần mới (R3)")
    func staleAttemptIgnored() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari], now: 0)
        let first = supervisor.attempt(of: safari)
        // Lần đầu quá hạn, nguồn chờ rồi được thử lại.
        _ = supervisor.update(demanded: [safari], now: CaptureSupervisor.callTimeoutSeconds)
        guard case .waiting(let retryAt, _) = supervisor.phases[safari] else {
            Issue.record("Phải đang chờ")
            return
        }
        let retried = supervisor.update(demanded: [safari], now: retryAt)
        #expect(retried == [.start(safari)])
        let second = supervisor.attempt(of: safari)
        #expect(first != second)
        // Lần cũ hỏng muộn: không đổi lần mới sang chờ.
        supervisor.didFail(safari, attempt: first, reason: .failed, now: retryAt + 0.1)
        #expect(supervisor.phases[safari] == .starting(since: retryAt))
        // Lần cũ xong muộn: bỏ qua, không dừng luồng của lần mới.
        #expect(supervisor.didStart(safari, attempt: first) == .stale)
        #expect(supervisor.phases[safari] == .starting(since: retryAt))
        #expect(supervisor.didStart(safari, attempt: second) == .accepted)
        #expect(supervisor.phases[safari] == .running)
    }

    @Test("Thôi cần trước khi lần bắt đầu xong: kết quả của đúng lần đó báo dừng luồng")
    func unwantedAfterForget() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari], now: 0)
        let attempt = supervisor.attempt(of: safari)
        _ = supervisor.update(demanded: [], now: 0.5)
        #expect(supervisor.didStart(safari, attempt: attempt) == .unwanted)
    }

    @Test("Sửa cài đặt nguồn đang chạy: mở lại ngay với lần bắt đầu mới, không chờ nguồn nghỉ (M6)")
    func restartRunningReopens() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari], now: 0)
        let first = supervisor.attempt(of: safari)
        #expect(supervisor.didStart(safari, attempt: first) == .accepted)
        #expect(supervisor.restart(safari, now: 3) == .reopen)
        let second = supervisor.attempt(of: safari)
        #expect(first != second)
        #expect(supervisor.phases[safari] == .starting(since: 3))
        // Kết quả của lần cũ (nếu đến muộn) không được ghi cho lần mới.
        #expect(supervisor.didStart(safari, attempt: first) == .stale)
        #expect(supervisor.didStart(safari, attempt: second) == .accepted)
        // Vẫn được cần: nhịp sau không bắt đầu thêm lần nào.
        #expect(supervisor.update(demanded: [safari], now: 3.5).isEmpty)
    }

    @Test("Sửa cài đặt nguồn đang chờ dừng: dừng hẳn, lần cần sau mở theo cài đặt mới (M6)")
    func restartLingeringStops() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari], now: 0)
        _ = supervisor.didStart(safari, attempt: supervisor.attempt(of: safari))
        _ = supervisor.update(demanded: [], now: 1)
        #expect(supervisor.restart(safari, now: 1.5) == .stop)
        #expect(supervisor.phases[safari] == nil)
        #expect(supervisor.update(demanded: [safari], now: 2) == [.start(safari)])
    }

    @Test("Sửa cài đặt nguồn đang chờ thử lại: thử ngay; nguồn không có trạng thái thì thôi (M6)")
    func restartWaitingRetriesNow() {
        var supervisor = CaptureSupervisor()
        _ = supervisor.update(demanded: [safari], now: 0)
        supervisor.didFail(safari, attempt: supervisor.attempt(of: safari), reason: .noTarget, now: 0.5)
        #expect(supervisor.restart(safari, now: 0.6) == .nothing)
        #expect(supervisor.phases[safari] == .waiting(retryAt: 0.6, reason: .noTarget))
        #expect(supervisor.update(demanded: [safari], now: 0.6) == [.start(safari)])
        #expect(supervisor.restart(keynote, now: 1) == .nothing)
        #expect(supervisor.phases[keynote] == nil)
    }
}
