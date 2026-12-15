import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Khoá khi đang nhóm: phản hồi trên màn điều khiển (TD.2)")
@MainActor
struct LockFeedbackTests {
    @Test("Dòng giải thích hiện 4 giây sau lần bị chặn rồi tự ẩn; mỗi lần chặn tăng số đếm để nút rung lại")
    func hintWindow() {
        let feedback = LockFeedback()
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        #expect(!feedback.showsHint(now: start))
        feedback.noteBlocked(at: start)
        feedback.noteBlocked(at: start)
        #expect(feedback.blockCount == 2)
        #expect(feedback.showsHint(now: start))
        #expect(feedback.showsHint(now: start.addingTimeInterval(3.9)))
        #expect(!feedback.showsHint(now: start.addingTimeInterval(LockFeedback.hintDuration)))
        #expect(!feedback.showsHint(now: start.addingTimeInterval(-1)))
    }

    @Test("Bỏ qua lời nhắc chỉ cho chương trình đó")
    func dismissReminder() {
        let feedback = LockFeedback()
        let plan = UUID()
        feedback.dismissReminder(for: plan)
        #expect(feedback.dismissedReminders == [plan])
    }

    @Test("Chưa mở buổi trình chiếu: không khoá, mọi thao tác được, không nhắc")
    func noShowAllowsEverything() throws {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let environment = AppEnvironment(settings: SettingsStore(defaults: defaults))
        #expect(!environment.isShowLocked)
        #expect(!environment.isActivePlanLocked)
        #expect(environment.allowsEdit(.removePlanItem(planID: UUID())))
        #expect(!environment.showsLockReminder(now: Date()))
        #expect(environment.lockFeedback.blockCount == 0)
    }
}
