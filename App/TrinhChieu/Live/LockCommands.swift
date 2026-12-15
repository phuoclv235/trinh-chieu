import CoreModel
import Foundation
import Observation

/// Phản hồi của Khoá khi đang nhóm trên màn điều khiển (TD.2 PR 2, mẫu `design/service-flow.html` phần "Khoá"):
/// lần gần nhất một thao tác bị chặn (nút khoá rung, một dòng giải thích) và các chương trình đã "Bỏ qua" lời nhắc.
@MainActor @Observable final class LockFeedback {
    /// Lúc thao tác gần nhất bị chặn; dòng giải thích hiện trong ``hintDuration`` giây từ lúc này.
    private(set) var blockedAt: Date?
    /// Tăng mỗi lần bị chặn: nút khoá rung lại mỗi lần, kể cả bị chặn hai lần liền.
    private(set) var blockCount = 0
    /// Chương trình bạn đã bấm "Bỏ qua" lời nhắc (chỉ nhớ trong lần mở này).
    private(set) var dismissedReminders: Set<UUID> = []

    /// Dòng giải thích hiện bao lâu.
    nonisolated static let hintDuration: TimeInterval = 4

    func noteBlocked(at date: Date = Date()) {
        blockedAt = date
        blockCount &+= 1
    }

    func dismissReminder(for planID: UUID) {
        dismissedReminders.insert(planID)
    }

    /// Dòng giải thích còn hiện lúc `now` không.
    func showsHint(now: Date) -> Bool {
        guard let blockedAt else { return false }
        let elapsed = now.timeIntervalSince(blockedAt)
        return elapsed >= 0 && elapsed < Self.hintDuration
    }
}

/// Khoá khi đang nhóm (TD.2): bật tắt, hỏi lõi trước mỗi thao tác sửa chương trình, lời nhắc lúc tới giờ nhóm.
extension AppEnvironment {
    /// Đang khoá khi đang nhóm.
    var isShowLocked: Bool { show?.state.isLocked ?? false }

    /// Chương trình đang mở chính là chương trình đang chạy và đang khoá: tắt kéo sắp xếp, làm mờ menu sửa mục.
    var isActivePlanLocked: Bool {
        guard let state = show?.state, state.isLocked, let active = state.activePlanID else { return false }
        return active == activePlan?.id
    }

    /// `⌘L`: bật hoặc tắt khoá. Đọc trạng thái lúc bấm (phím tắt có thể giữ hành động của lần dựng trước).
    func toggleShowLock() {
        send(.setLocked(!isShowLocked))
    }

    /// Thao tác có được làm không (hỏi ``ShowState/verdict(for:provider:)``). Bị chặn thì báo ``LockFeedback`` để
    /// nút khoá rung và hiện dòng "Đang khoá khi đang nhóm", không hộp thoại.
    func allowsEdit(_ edit: GuardedEdit) -> Bool {
        guard let state = show?.state, state.isLocked, let content else { return true }
        guard state.verdict(for: edit, provider: content) == .blockedByLock else { return true }
        lockFeedback.noteBlocked()
        return false
    }

    /// Thao tác sửa một mục của chương trình đang mở có được làm không.
    func allowsPlanEdit(_ make: (UUID) -> GuardedEdit) -> Bool {
        guard let planID = activePlan?.id else { return true }
        return allowsEdit(make(planID))
    }

    /// Nên hiện dải nhắc khoá lúc `now` không (``LockReminder``), chỉ với chương trình đang chạy.
    func showsLockReminder(now: Date, calendar: Calendar = .current) -> Bool {
        guard let state = show?.state, let active = state.activePlanID, active == activePlan?.id else { return false }
        return LockReminder.shouldPrompt(
            now: now, calendar: calendar, plan: activePlan, isLocked: state.isLocked,
            dismissedPlanIDs: lockFeedback.dismissedReminders)
    }
}
