import CoreModel
import Foundation
import LibraryStore
import os

private let planTrashLog = Logger(.live, "PlanTrash")

/// Chương trình vừa xoá vào thùng rác: vé khôi phục, và có mở lại sau khi khôi phục không (xoá chương trình đang mở).
struct PlanUndo {
    var ticket: TrashTicket
    var reopenID: UUID?
}

/// Xoá chương trình buổi nhóm (Phuoc 2026-12-20 "Bổ sung chức năng xoá Chương trình"): menu tên chương trình ở cột
/// trái, hộp xác nhận, vào thùng rác 30 ngày, `⌘Z` ngay sau đó lấy lại. Chỉ xoá chương trình, không xoá bài hát, media
/// mà chương trình trỏ tới. Chặn khi việc xoá làm hỏng phần đang chạy (``ShowState/planDeletionBlock(_:)``).
extension AppEnvironment {
    /// Lý do không xoá được chương trình lúc này; `nil` là xoá được.
    func planDeletionBlock(_ id: UUID) -> PlanDeletionBlock? {
        show?.state.planDeletionBlock(id)
    }

    /// Xoá chương trình vào thùng rác. Xoá chương trình đang mở thì mở chương trình có ngày gần hôm nay nhất.
    func trashPlan(_ id: UUID, today: Date = Date()) {
        guard let library, library.plans[id] != nil else { return }
        if let block = planDeletionBlock(id) {
            planTrashLog.notice(
                UIText.s("Không xoá chương trình: %@", "\(String(describing: block), privacy: .public)"))
            return
        }
        let wasActive = activePlan?.id == id
        do {
            planUndo = PlanUndo(ticket: try library.moveToTrash([id]), reopenID: wasActive ? id : nil)
            presentationUndo = nil
            templateUndo = nil
            playlistUndo = nil
            mediaRoleUndo = nil
        } catch {
            planTrashLog.error(
                UIText.s("Không xoá được chương trình: %@", "\(String(describing: error), privacy: .public)"))
            return
        }
        if wasActive {
            openPlan(nil)
            openDefaultPlanIfNeeded(today: today)
        }
    }

    /// `⌘Z` ngay sau khi xoá chương trình. Không có gì để hoàn tác thì `false`.
    func undoPlanDelete() -> Bool {
        guard let library, let undo = planUndo else { return false }
        planUndo = nil
        do {
            try library.restore(undo.ticket)
        } catch {
            planTrashLog.error(
                UIText.s("Không khôi phục được chương trình: %@", "\(String(describing: error), privacy: .public)"))
            return false
        }
        if let id = undo.reopenID {
            openPlan(id)
        }
        return true
    }
}

/// Chữ của menu và hộp xác nhận xoá chương trình, tách riêng để test.
@MainActor enum PlanTrashText {
    /// Mục menu cho chương trình đang mở: kèm lý do khi không xoá được.
    static func menuTitle(block: PlanDeletionBlock?) -> String {
        switch block {
        case nil: String(localized: "Xoá chương trình này…")
        case .locked?: String(localized: "Xoá chương trình này (đang khoá)")
        case .onAir?: String(localized: "Xoá chương trình này (đang lên màn)")
        }
    }

    /// Một dòng trong menu con "Xoá chương trình khác": tên, thứ và ngày (hai chương trình trùng tên vẫn phân biệt
    /// được).
    static func otherTitle(_ plan: ServicePlan, block: PlanDeletionBlock?) -> String {
        var title = plan.title
        if let day = PlanSchedule.day(plan.date) {
            title += "  ·  \(LiveClock.dayText(day))"
        }
        if block != nil {
            title += String(localized: " (đang dùng)")
        }
        return title
    }

    /// "9 mục vào thùng rác 30 ngày. Bài hát, Kinh Thánh, media vẫn còn trong thư viện. Bấm ⌘Z ngay sau đó để lấy lại."
    static func confirmMessage(_ plan: ServicePlan) -> String {
        let count = plan.items.count
        let head = count == 0 ? "Chương trình trống" : UIText.s("%@ mục", "\(count)")
        return UIText.s("%@ vào thùng rác 30 ngày. Bài hát, Kinh Thánh, media vẫn còn trong thư viện. ", "\(head)")
            + String(localized: "Bấm ⌘Z ngay sau đó để lấy lại.")
    }
}
