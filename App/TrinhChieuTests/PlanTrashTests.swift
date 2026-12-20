import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

/// Xoá chương trình buổi nhóm (2026-12-20): chữ trên menu, hộp xác nhận, và khi chưa có thư viện.
@Suite("Xoá chương trình buổi nhóm")
@MainActor
struct PlanTrashTests {
    @Test("Mục menu ghi lý do khi không xoá được")
    func menuTitle() {
        #expect(PlanTrashText.menuTitle(block: nil) == "Xoá chương trình này…")
        #expect(PlanTrashText.menuTitle(block: .locked).contains("đang khoá"))
        #expect(PlanTrashText.menuTitle(block: .onAir).contains("đang lên màn"))
    }

    @Test("Dòng chương trình khác có thứ và ngày; chương trình đang dùng có nhãn")
    func otherTitle() {
        let plan = ServicePlan(title: "Buổi nhóm thanh niên", date: "2026-12-20")
        let title = PlanTrashText.otherTitle(plan, block: nil)
        #expect(title.hasPrefix("Buổi nhóm thanh niên"))
        #expect(title.contains("20/12/2026"))
        #expect(PlanTrashText.otherTitle(plan, block: .onAir).hasSuffix("(đang dùng)"))
        let undated = ServicePlan(title: "Chưa có ngày", date: "")
        #expect(PlanTrashText.otherTitle(undated, block: nil) == "Chưa có ngày")
    }

    @Test("Hộp xác nhận nói số mục, thư viện giữ nguyên và ⌘Z")
    func confirmMessage() {
        var plan = ServicePlan(title: "Chúa Nhật", date: "2026-12-20")
        #expect(PlanTrashText.confirmMessage(plan).hasPrefix("Chương trình trống"))
        plan.items = [.note(PlanNoteItem(text: "Chào mừng")), .header(PlanHeaderItem(title: "Ca ngợi"))]
        let message = PlanTrashText.confirmMessage(plan)
        #expect(message.hasPrefix("2 mục"))
        #expect(message.contains("vẫn còn trong thư viện"))
        #expect(message.contains("⌘Z"))
    }

    @Test("Chưa mở thư viện, chưa trình chiếu: không chặn, xoá không làm gì, ⌘Z không có gì để lấy lại")
    func noLibrary() throws {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let environment = AppEnvironment(settings: SettingsStore(defaults: defaults))
        let id = UUID()
        #expect(environment.planDeletionBlock(id) == nil)
        environment.trashPlan(id)
        #expect(environment.planUndo == nil)
        #expect(!environment.undoPlanDelete())
    }
}
