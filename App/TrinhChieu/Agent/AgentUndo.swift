import AgentLibrary
import CoreModel
import Foundation
import LibraryStore
import os

private let agentUndoLog = Logger(.agent, "AgentUndo")

/// Thay đổi gần nhất Claude làm trong thư viện mà chồng hoàn tác của chương trình đang mở không giữ (K7): chương trình
/// mới, bài mới, sửa một chương trình không mở. `⌘Z` ở chế độ Trực tiếp gỡ nó như mọi bước khác (``UndoSlot/agent``).
/// Sửa chương trình đang mở đã đi qua `editPlan("Claude …")` nên có sẵn trong chồng của chương trình.
enum AgentUndo: Equatable {
    case planCreated(UUID)
    case songCreated(UUID)
    /// Chương trình không mở: bản trước và bản Claude để lại. Bạn sửa tiếp sau đó thì không hoàn tác đè lên.
    case planChanged(before: ServicePlan, after: ServicePlan)
}

extension AppEnvironment {
    /// Ghi một thay đổi của Claude để `⌘Z` gỡ được.
    func noteAgentChange(_ change: AgentLibraryTools.Change) {
        switch change {
        case .planCreated(let id):
            agentUndo = .planCreated(id)
        case .songCreated(let id):
            agentUndo = .songCreated(id)
        case .planChanged(let before):
            // Chương trình đang mở: bước đã nằm trong chồng hoàn tác của nó.
            guard activePlan?.id != before.id, let after = library?.plans[before.id] else { return }
            agentUndo = .planChanged(before: before, after: after)
        }
    }

    /// `⌘Z` cho thay đổi gần nhất của Claude. Không gỡ gì đang lên Màn LED, không làm gì khi đang Khoá. Không hoàn tác
    /// được thì `false` (⌘Z thử bước cũ hơn).
    func undoAgentChange() -> Bool {
        guard let undo = agentUndo, let library else { return false }
        guard show?.state.isLocked != true else { return false }
        switch undo {
        case .planCreated(let id):
            guard library.plans[id] != nil else {
                agentUndo = nil
                return false
            }
            // Đang lên màn hay đang khoá: không xoá (cùng luật với xoá chương trình bằng tay).
            guard planDeletionBlock(id) == nil else { return false }
            agentUndo = nil
            trashPlan(id)
            // Không để ⌘Z kế tiếp lấy lại chương trình vừa gỡ: đó là thao tác của Claude, đã hoàn tác xong.
            planUndo = nil
            return true
        case .songCreated(let id):
            guard library.presentations[id] != nil else {
                agentUndo = nil
                return false
            }
            guard !isOnAir(presentation: id) else { return false }
            do {
                _ = try library.moveToTrash([id])
            } catch {
                agentUndoLog.error("Không gỡ được bài Claude tạo: \(String(describing: error), privacy: .public)")
                return false
            }
            agentUndo = nil
            return true
        case .planChanged(let before, let after):
            // Bạn đã sửa chương trình sau đó: không hoàn tác đè lên bước của bạn.
            guard library.plans[before.id] == after else {
                agentUndo = nil
                return false
            }
            // Hoàn tác không được bỏ mục đang lên Màn LED.
            if case .planItem(let planID, let itemID)? = show?.state.live?.source, planID == before.id,
                !before.items.contains(where: { $0.id == itemID })
            {
                return false
            }
            agentUndo = nil
            if activePlan?.id == before.id {
                editPlan(String(localized: "Hoàn tác thay đổi của Claude")) { $0 = before }
            } else {
                library.save(before)
            }
            return true
        }
    }

    /// Bài đang lên Màn LED, trực tiếp hay qua một mục chương trình.
    private func isOnAir(presentation id: UUID) -> Bool {
        switch show?.state.live?.source {
        case .presentation(let live, _)?:
            return live == id
        case .planItem(let planID, let itemID)?:
            guard case .presentation(let entry)? = library?.plans[planID]?.items.first(where: { $0.id == itemID })
            else { return false }
            return entry.presentationID == id
        default:
            return false
        }
    }
}
