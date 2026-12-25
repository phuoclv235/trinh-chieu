import Foundation

/// Một thao tác sửa mà Khoá khi đang nhóm có thể chặn (TD.2). Tầng ứng dụng hỏi
/// ``ShowState/verdict(for:provider:)`` trước khi làm.
public enum GuardedEdit: Sendable, Equatable {
    case removePlanItem(planID: UUID)
    case movePlanItem(planID: UUID)
    /// Đổi thời lượng, đổi bài, đổi mẫu trình bày của mục.
    case editPlanItem(planID: UUID)
    case addPlanItem(planID: UUID)
    case renamePlan(planID: UUID)
    /// Bộ trình chiếu, mẫu trình bày, chương trình, Cảnh đầu ra, chương trình mẫu.
    case trashDocument(id: UUID)
}

/// Kết quả hỏi ``ShowState/verdict(for:provider:)``.
public enum EditVerdict: Sendable, Equatable {
    case allowed
    case blockedByLock
}

extension ShowState {
    /// Thao tác có được làm không. Chỉ chặn khi đang khoá và thao tác đụng chương trình đang chạy (`activePlanID`):
    /// xoá, đổi thứ tự, sửa mục hay đổi tên chương trình đó; chuyển vào thùng rác chính chương trình đó hoặc tài liệu
    /// mà một mục của nó trỏ tới (bộ trình chiếu, mẫu trình bày của mục). Thêm mục luôn được: khoá để chống lỡ tay,
    /// không để cản việc thêm bài hát bất chợt. Không có chương trình đang chạy thì mọi thứ được.
    @MainActor public func verdict(for edit: GuardedEdit, provider: any ShowContentProvider) -> EditVerdict {
        guard isLocked, let active = activePlanID else {
            return .allowed
        }
        switch edit {
        case .addPlanItem:
            return .allowed
        case .removePlanItem(let planID), .movePlanItem(let planID), .editPlanItem(let planID),
            .renamePlan(let planID):
            return planID == active ? .blockedByLock : .allowed
        case .trashDocument(let id):
            if id == active {
                return .blockedByLock
            }
            let plan = provider.plan(active)
            return plan.map(Self.referencedDocuments)?.contains(id) == true ? .blockedByLock : .allowed
        }
    }

    /// Hoàn tác hay làm lại đưa chương trình `current` về `target` có được làm không (G2). Khoá chặn mọi bước
    /// làm mất, đổi thứ tự hay sửa mục của chương trình đang chạy (vd ⌘Z bỏ bài vừa kéo vào lúc bài đó đang chiếu),
    /// cũng như đổi tên chương trình. Bước chỉ thêm mục (làm lại một lần thêm) vẫn được, như ``GuardedEdit/addPlanItem``.
    public func verdict(forReplacingPlan current: ServicePlan, with target: ServicePlan) -> EditVerdict {
        guard isLocked, let active = activePlanID, current.id == active else {
            return .allowed
        }
        var unchanged = current
        unchanged.items = target.items
        guard unchanged == target else {
            // Đổi tên, ngày, giờ bắt đầu… của chương trình.
            return .blockedByLock
        }
        let kept = target.items.filter { item in current.items.contains { $0.id == item.id } }
        return kept == current.items ? .allowed : .blockedByLock
    }

    /// Bộ trình chiếu và mẫu trình bày mà các mục của chương trình trỏ tới.
    static func referencedDocuments(of plan: ServicePlan) -> Set<UUID> {
        var ids: Set<UUID> = []
        for item in plan.items {
            switch item {
            case .presentation(let value):
                ids.insert(value.presentationID)
                if let theme = value.themeID {
                    ids.insert(theme)
                }
            case .scripture(let value):
                if let theme = value.themeID {
                    ids.insert(theme)
                }
            case .header, .note, .media:
                break
            }
        }
        return ids
    }
}

/// Lời nhắc bật Khoá khi đang nhóm lúc tới giờ bắt đầu (TD.2). Chỉ nhắc, không tự khoá.
public enum LockReminder {
    /// Khoảng sau giờ bắt đầu còn nhắc, tính bằng giây.
    public static let window: TimeInterval = 10 * 60

    /// `true` khi nên hiện lời nhắc: có chương trình đang chạy, ngày của nó là hôm nay, đã tới hoặc qua
    /// `plannedStart` chưa quá 10 phút, chưa khoá, và lời nhắc cho chương trình này chưa bị bỏ qua.
    public static func shouldPrompt(
        now: Date, calendar: Calendar, plan: ServicePlan?, isLocked: Bool, dismissedPlanIDs: Set<UUID>
    ) -> Bool {
        guard let plan, !isLocked, !dismissedPlanIDs.contains(plan.id),
            let start = startDate(of: plan, calendar: calendar)
        else {
            return false
        }
        let elapsed = now.timeIntervalSince(start)
        return elapsed >= 0 && elapsed <= window
    }

    /// Giờ bắt đầu dự kiến của chương trình theo `calendar`; `nil` khi thiếu hoặc sai dạng `yyyy-MM-dd`, `HH:mm`.
    static func startDate(of plan: ServicePlan, calendar: Calendar) -> Date? {
        let day = plan.date.split(separator: "-").compactMap { Int($0) }
        guard day.count == 3, let time = plan.plannedStart?.split(separator: ":").compactMap({ Int($0) }),
            time.count == 2, (0..<24).contains(time[0]), (0..<60).contains(time[1])
        else {
            return nil
        }
        let components = DateComponents(year: day[0], month: day[1], day: day[2], hour: time[0], minute: time[1])
        return calendar.date(from: components)
    }
}
