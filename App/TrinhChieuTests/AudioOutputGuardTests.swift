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

    @Test("Rút rồi cắm lại: báo mất một lần, báo có lại một lần, đúng thiết bị; sự kiện lặp không báo thêm")
    func unplugReplug() {
        let guardian = AudioOutputGuard()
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

        guardian.apply(.device("wing"))
        guardian.apply(.device("wing"))
        #expect(regained == ["wing"])
        #expect(lost == ["wing"])
    }

    @Test("Đang im lặng mà bạn chọn theo hệ thống hoặc thiết bị khác đang cắm: mở tiếng")
    func chooseAnother() {
        let guardian = AudioOutputGuard()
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
