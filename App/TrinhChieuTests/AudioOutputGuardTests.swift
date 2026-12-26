import Foundation
import Testing

@testable import TrinhChieu

/// TR.6 PR 2: thiết bị âm thanh đã chọn vắng thì giữ im lặng, không rơi về loa máy; có lại thì gắn lại đúng vai.
@Suite("Giữ vai thiết bị âm thanh (TR.6)")
@MainActor struct AudioOutputGuardTests {
    @Test("Đường tiếng: không chọn thì theo hệ thống; chọn mà vắng thì im lặng, không bao giờ theo hệ thống")
    func route() {
        #expect(AudioOutputGuard.route(wanted: nil, present: false) == .system)
        #expect(AudioOutputGuard.route(wanted: nil, present: true) == .system)
        #expect(AudioOutputGuard.route(wanted: "wing", present: true) == .device("wing"))
        #expect(AudioOutputGuard.route(wanted: "wing", present: false) == .silenced("wing"))
    }

    /// Bộ giữ có đồng hồ giả, hẹn giờ không tự chạy (test gọi `tick()`).
    private func makeGuard(clock: Clock) -> AudioOutputGuard {
        let guardian = AudioOutputGuard()
        guardian.now = { clock.time }
        guardian.scheduleTick = { _, _ in }
        return guardian
    }

    final class Clock {
        var time: Double = 100
    }

    @Test("Rút rồi cắm lại: báo mất một lần, có lại sau 1 giây đứng yên, đúng thiết bị; sự kiện lặp không báo thêm")
    func unplugReplug() {
        let clock = Clock()
        let guardian = makeGuard(clock: clock)
        var lost: [String] = []
        var regained: [String?] = []
        guardian.onLost = { lost.append($0) }
        guardian.onRegained = { regained.append($0) }

        guardian.apply(.device("wing"))
        #expect(lost.isEmpty)
        #expect(regained.isEmpty)

        guardian.apply(.silenced("wing"))
        guardian.apply(.silenced("wing"))
        #expect(lost == ["wing"])
        #expect(regained.isEmpty)

        clock.time += 5
        guardian.apply(.device("wing"))
        guardian.apply(.device("wing"))
        #expect(regained.isEmpty)  // chờ đứng yên
        clock.time += 0.5
        guardian.tick()
        #expect(regained.isEmpty)
        clock.time += 0.6
        guardian.tick()
        #expect(regained == ["wing"])
        #expect(lost == ["wing"])
        #expect(guardian.route == .device("wing"))
    }

    @Test("Cắm lại rồi rớt ngay trong lúc chờ đứng yên: không mở tiếng, vẫn im lặng")
    func dropWhileSettling() {
        let clock = Clock()
        let guardian = makeGuard(clock: clock)
        var regained: [String?] = []
        guardian.onRegained = { regained.append($0) }
        guardian.apply(.device("wing"))
        guardian.apply(.silenced("wing"))
        clock.time += 3
        guardian.apply(.device("wing"))
        clock.time += 0.4
        guardian.apply(.silenced("wing"))
        clock.time += 2
        guardian.tick()
        #expect(regained.isEmpty)
        #expect(guardian.route == .silenced("wing"))
    }

    @Test("Chập chờn (3 lần rớt trong 60 giây): chờ đứng yên 5 giây mới mở tiếng lại")
    func flappingWaitsLonger() {
        let clock = Clock()
        let guardian = makeGuard(clock: clock)
        var regained: [String?] = []
        guardian.onRegained = { regained.append($0) }
        guardian.apply(.device("wing"))
        for _ in 0..<2 {
            guardian.apply(.silenced("wing"))
            clock.time += 2
            guardian.apply(.device("wing"))
            clock.time += 1.1
            guardian.tick()
        }
        #expect(regained.count == 2)
        guardian.apply(.silenced("wing"))
        clock.time += 2
        guardian.apply(.device("wing"))
        clock.time += 1.1
        guardian.tick()
        #expect(regained.count == 2)  // đang chập chờn: chưa đủ 5 giây
        clock.time += 4
        guardian.tick()
        #expect(regained.count == 3)
    }

    @Test("Đang im lặng mà bạn chọn theo hệ thống hoặc thiết bị khác đang cắm: mở tiếng")
    func chooseAnother() {
        let guardian = makeGuard(clock: Clock())
        var regained: [String?] = []
        guardian.onRegained = { regained.append($0) }
        guardian.apply(.silenced("wing"))
        guardian.apply(.system)
        #expect(regained == [nil])
        guardian.apply(.silenced("wing"))
        guardian.apply(.device("loa-hoi-truong"))
        #expect(regained == [nil, "loa-hoi-truong"])
    }

    @Test("Chưa từng thấy thiết bị: cảnh báo ghi mã thiết bị")
    func displayName() {
        let guardian = AudioOutputGuard()
        #expect(guardian.displayName(of: "wing-uid") == "wing-uid")
    }
}
