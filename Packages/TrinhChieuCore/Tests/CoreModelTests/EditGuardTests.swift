import Foundation
import Testing

@testable import CoreModel

/// Khoá khi đang nhóm (TD.2): lệnh `setLocked`, chặn đổi chương trình và bảng chặn thao tác sửa.
@MainActor @Suite("Khoá khi đang nhóm")
struct EditGuardTests {
    /// Một chương trình khác chương trình mẫu, để thử thao tác ngoài chương trình đang chạy.
    nonisolated static let otherPlanID = fixedID(300)

    func lockedHarness() -> ControllerHarness {
        let harness = ControllerHarness()
        harness.controller.send(.loadPlan(planID: harness.library.plan.id))
        harness.controller.send(.setLocked(true))
        return harness
    }

    // MARK: - Lệnh

    @Test("setLocked: đổi trạng thái, ghi nhật ký khi đổi, không xuất cảnh")
    func setLockedLogsWithoutPublishing() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let calls = harness.sink.callCount
        let events = harness.log.events.count
        #expect(harness.controller.send(.setLocked(true)) == .applied)
        #expect(harness.state.isLocked)
        #expect(harness.log.events.count == events + 1)
        let event = harness.log.events.last
        #expect(event?.type == .lock && event?.enabled == true)
        // Bật lại khi đã bật: không ghi thêm.
        #expect(harness.controller.send(.setLocked(true)) == .applied)
        #expect(harness.log.events.count == events + 1)
        #expect(harness.controller.send(.setLocked(false)) == .applied)
        #expect(!harness.state.isLocked)
        #expect(harness.log.events.last?.enabled == false)
        #expect(harness.sink.callCount == calls)
    }

    @Test("setLocked chạy được khi đang đóng băng hoặc tập dượt")
    func setLockedWhileFrozen() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setFreeze(true))
        harness.controller.send(.setRehearsal(true))
        #expect(harness.controller.send(.setLocked(true)) == .applied)
        #expect(harness.state.isLocked)
    }

    @Test("Đang khoá: không đổi sang chương trình khác, vẫn nạp lại chính nó")
    func lockedBlocksPlanSwitch() {
        let harness = lockedHarness()
        let active = harness.library.plan.id
        #expect(harness.controller.send(.loadPlan(planID: Self.otherPlanID)) == .ignored(.locked))
        #expect(harness.controller.send(.loadPlan(planID: nil)) == .ignored(.locked))
        #expect(harness.state.activePlanID == active)
        #expect(harness.controller.send(.loadPlan(planID: active)) == .applied)
        harness.controller.send(.setLocked(false))
        #expect(harness.controller.send(.loadPlan(planID: Self.otherPlanID)) == .applied)
    }

    @Test("Đang khoá: điều khiển trực tiếp vẫn chạy")
    func lockedKeepsLiveControl() {
        let harness = lockedHarness()
        #expect(harness.controller.send(.goLive(harness.library.planItem(202), slideIndex: 0)) == .applied)
        #expect(harness.controller.send(.next) == .applied)
        #expect(harness.controller.send(.clearAll) == .applied)
    }

    // MARK: - Bảng chặn

    nonisolated static let planEdits: [String] = ["remove", "move", "edit", "rename"]

    static func planEdit(_ name: String, _ planID: UUID) -> GuardedEdit {
        switch name {
        case "remove": .removePlanItem(planID: planID)
        case "move": .movePlanItem(planID: planID)
        case "edit": .editPlanItem(planID: planID)
        default: .renamePlan(planID: planID)
        }
    }

    @Test("Sửa chương trình đang chạy: chặn khi khoá, được khi mở khoá hoặc chương trình khác", arguments: planEdits)
    func planEditsFollowLock(name: String) {
        let harness = lockedHarness()
        let active = harness.library.plan.id
        let provider = harness.library.provider
        #expect(harness.state.verdict(for: Self.planEdit(name, active), provider: provider) == .blockedByLock)
        #expect(harness.state.verdict(for: Self.planEdit(name, Self.otherPlanID), provider: provider) == .allowed)
        harness.controller.send(.setLocked(false))
        #expect(harness.state.verdict(for: Self.planEdit(name, active), provider: provider) == .allowed)
    }

    @Test("Thêm mục luôn được, kể cả vào chương trình đang chạy khi khoá")
    func addAlwaysAllowed() {
        let harness = lockedHarness()
        let edit = GuardedEdit.addPlanItem(planID: harness.library.plan.id)
        #expect(harness.state.verdict(for: edit, provider: harness.library.provider) == .allowed)
    }

    @Test("Khoá mà chưa có chương trình đang chạy: mọi thứ được")
    func lockWithoutActivePlan() {
        let harness = ControllerHarness()
        harness.controller.send(.setLocked(true))
        let provider = harness.library.provider
        let plan = harness.library.plan.id
        #expect(harness.state.verdict(for: .removePlanItem(planID: plan), provider: provider) == .allowed)
        #expect(harness.state.verdict(for: .trashDocument(id: plan), provider: provider) == .allowed)
    }

    @Test("Thùng rác: chặn chương trình đang chạy và tài liệu nó trỏ tới, được với tài liệu khác")
    func trashFollowsReferences() {
        let harness = lockedHarness()
        let library = harness.library
        func verdict(_ id: UUID) -> EditVerdict {
            harness.state.verdict(for: .trashDocument(id: id), provider: library.provider)
        }
        #expect(verdict(library.plan.id) == .blockedByLock)
        #expect(verdict(library.song.id) == .blockedByLock)
        #expect(verdict(library.short.id) == .blockedByLock)
        // Mẫu của mục Kinh Thánh.
        #expect(verdict(library.theme.id) == .blockedByLock)
        #expect(verdict(library.defaultTheme.id) == .allowed)
        #expect(verdict(Self.otherPlanID) == .allowed)
        harness.controller.send(.setLocked(false))
        #expect(verdict(library.song.id) == .allowed)
    }

    @Test("Tài liệu trỏ tới gồm bộ trình chiếu và mẫu đè của mục, bỏ qua tiêu đề, ghi chú, media")
    func referencedDocuments() {
        let override = fixedID(950)
        let plan = ServicePlan(
            id: fixedID(400), title: "Tiệc Thánh", date: "2026-12-06",
            items: [
                .header(PlanHeaderItem(id: fixedID(401), title: "Thờ phượng")),
                .presentation(PlanPresentationItem(id: fixedID(402), presentationID: fixedID(410), themeID: override)),
                .scripture(PlanScriptureItem(id: fixedID(403), reference: "1 Cô-rinh-tô 11:23", translation: "vi1925")),
                .note(PlanNoteItem(id: fixedID(404), text: "Dâng bánh và chén")),
                .media(PlanMediaItem(id: fixedID(405), mediaID: "abcdef012345")),
            ]
        )
        #expect(ShowState.referencedDocuments(of: plan) == [fixedID(410), override])
    }
}

/// Lời nhắc bật Khoá khi đang nhóm lúc tới giờ bắt đầu.
@Suite("Lời nhắc khoá")
struct LockReminderTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return calendar
    }()

    static let plan = ServicePlan(id: fixedID(500), title: "Chúa Nhật", date: "2026-12-06", plannedStart: "08:30")

    /// Giờ trên ngày nhóm theo lịch test.
    static func time(day: Int = 6, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        let components = DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second)
        return calendar.date(from: components)!
    }

    static func prompt(
        at now: Date, plan: ServicePlan? = plan, isLocked: Bool = false, dismissed: Set<UUID> = []
    ) -> Bool {
        LockReminder.shouldPrompt(
            now: now, calendar: calendar, plan: plan, isLocked: isLocked, dismissedPlanIDs: dismissed
        )
    }

    @Test("Nhắc từ đúng giờ bắt đầu tới hết 10 phút")
    func window() {
        #expect(!Self.prompt(at: Self.time(8, 29, 59)))
        #expect(Self.prompt(at: Self.time(8, 30)))
        #expect(Self.prompt(at: Self.time(8, 35)))
        #expect(Self.prompt(at: Self.time(8, 40)))
        #expect(!Self.prompt(at: Self.time(8, 40, 1)))
    }

    @Test("Khác ngày nhóm: không nhắc")
    func otherDay() {
        #expect(!Self.prompt(at: Self.time(day: 5, 8, 31)))
        #expect(!Self.prompt(at: Self.time(day: 7, 8, 31)))
    }

    @Test("Đã khoá, đã bỏ qua, không có chương trình: không nhắc")
    func suppressed() {
        let now = Self.time(8, 31)
        #expect(!Self.prompt(at: now, isLocked: true))
        #expect(!Self.prompt(at: now, dismissed: [Self.plan.id]))
        #expect(Self.prompt(at: now, dismissed: [fixedID(501)]))
        #expect(!Self.prompt(at: now, plan: nil))
    }

    static let badStarts: [String?] = [nil, "", "8h30", "24:00", "08:60", "08:30:00"]

    @Test("Thiếu hoặc sai giờ bắt đầu: không nhắc", arguments: badStarts)
    func badStart(start: String?) {
        var plan = Self.plan
        plan.plannedStart = start
        #expect(!Self.prompt(at: Self.time(8, 31), plan: plan))
    }

    @Test("Ngày sai dạng: không nhắc")
    func badDate() {
        var plan = Self.plan
        plan.date = "06/12/2026"
        #expect(!Self.prompt(at: Self.time(8, 31), plan: plan))
    }
}

/// G2: hoàn tác, làm lại khi đang khoá.
@MainActor @Suite("Khoá khi đang nhóm: hoàn tác chương trình (G2)")
struct PlanUndoGuardTests {
    @Test("Đang khoá: ⌘Z bỏ bài vừa kéo vào bị chặn; làm lại phần thêm vẫn được; mở khoá thì được")
    func undoRemovingItemBlocked() {
        let harness = ControllerHarness()
        let plan = harness.library.plan
        harness.controller.send(.loadPlan(planID: plan.id))
        harness.controller.send(.setLocked(true))
        let editor = DocumentEditor(document: plan)
        let added = ServicePlanItem.note(PlanNoteItem(id: fixedID(1901), text: "Bài thêm"))
        editor.apply({ $0.items.append(added) }, actionName: "Add item")
        #expect(editor.undoTarget == plan)
        #expect(harness.state.verdict(forReplacingPlan: editor.document, with: plan) == .blockedByLock)
        editor.undo()
        // Làm lại (thêm lại mục) chỉ thêm, không mất gì.
        let redo = editor.redoTarget
        #expect(redo != nil)
        if let redo {
            #expect(harness.state.verdict(forReplacingPlan: editor.document, with: redo) == .allowed)
        }
        harness.controller.send(.setLocked(false))
        #expect(harness.state.verdict(forReplacingPlan: redo ?? plan, with: plan) == .allowed)
    }

    @Test("Đang khoá: hoàn tác đổi thứ tự, sửa mục, đổi tên chương trình bị chặn; chương trình khác thì được")
    func undoReorderAndEditBlocked() {
        let harness = ControllerHarness()
        let plan = harness.library.plan
        harness.controller.send(.loadPlan(planID: plan.id))
        harness.controller.send(.setLocked(true))
        #expect(plan.items.count >= 2)
        var reordered = plan
        reordered.items.swapAt(0, 1)
        #expect(harness.state.verdict(forReplacingPlan: plan, with: reordered) == .blockedByLock)
        var renamed = plan
        renamed.title += " (sửa)"
        #expect(harness.state.verdict(forReplacingPlan: plan, with: renamed) == .blockedByLock)
        var other = plan
        other.id = fixedID(1902)
        var otherTarget = other
        otherTarget.items.removeAll()
        #expect(harness.state.verdict(forReplacingPlan: other, with: otherTarget) == .allowed)
    }
}
