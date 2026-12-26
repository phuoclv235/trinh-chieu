import CoreModel
import Foundation

/// Phiếu xoá một mẫu trình bày (`trashTheme(_:replacement:)`): đủ để Hoàn tác lấy lại cả mẫu lẫn mẫu cũ của các bài
/// và mục chương trình đã được chuyển sang mẫu thay thế.
public struct ThemeRemoval: Sendable, Equatable {
    public var ticket: TrashTicket
    public var themeID: UUID
    /// Bộ trình chiếu đã đổi `themeID` từ mẫu bị xoá sang mẫu thay thế.
    public var presentationIDs: [UUID]
    /// Mục chương trình đã đổi mẫu đè: (mã chương trình, mã mục).
    public var planItems: [PlanItemRef]
    /// Mẫu các bài và mục đã được chuyển sang khi xoá (`nil` là mặc định thư viện).
    public var replacement: UUID?

    public struct PlanItemRef: Sendable, Hashable {
        public var planID: UUID
        public var itemID: UUID
    }
}

/// Số chỗ đang dùng một mẫu trình bày.
public struct ThemeUsage: Sendable, Equatable {
    /// Bộ trình chiếu chọn thẳng mẫu này.
    public var presentations: Int
    /// Bộ trình chiếu không chọn mẫu, dùng mẫu này vì nó là mặc định của thư viện.
    public var byDefault: Int
    /// Mục chương trình đè mẫu bằng mẫu này.
    public var planItems: Int

    /// Số bài sẽ đổi theo khi sửa mẫu.
    public var presentationTotal: Int { presentations + byDefault }
}

extension LibraryStore {
    /// Mẫu trình bày theo tên (so như Finder), trùng tên thì theo mã.
    public var sortedThemes: [Theme] {
        themes.values.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id.uuidString < rhs.id.uuidString : order == .orderedAscending
        }
    }

    /// Mẫu là một trong ba mẫu tạo sẵn (giữ mã cố định) nên trả về được bản gốc.
    public func isBuiltInTheme(_ id: UUID) -> Bool {
        DefaultThemes.builtInIDs.contains(id)
    }

    /// Mẫu là mặc định cho bài hát hoặc cho Kinh Thánh của thư viện.
    public func isDefaultTheme(_ id: UUID) -> Bool {
        info.defaultThemeID == id || info.defaultScriptureThemeID == id
    }

    /// Đếm chỗ đang dùng mẫu `id`. Bài không chọn mẫu tính vào ``ThemeUsage/byDefault`` khi `id` là mặc định.
    public func themeUsage(_ id: UUID) -> ThemeUsage {
        var usage = ThemeUsage(presentations: 0, byDefault: 0, planItems: 0)
        let isDefault = info.defaultThemeID == id
        for presentation in presentations.values {
            if presentation.themeID == id {
                usage.presentations += 1
            } else if isDefault && (presentation.themeID.map { themes[$0] == nil } ?? true) {
                usage.byDefault += 1
            }
        }
        for plan in plans.values {
            usage.planItems += plan.items.filter { Self.themeID(of: $0) == id }.count
        }
        return usage
    }

    /// Nhân bản mẫu `id` với mã mới và tên chưa trùng ("Lời bài hát (bản sao)", "… (bản sao 2)"). `name` rỗng thì
    /// đặt tên theo mẫu gốc. `nil` khi không còn mẫu gốc.
    @discardableResult
    public func duplicateTheme(_ id: UUID, name: String? = nil) -> Theme? {
        guard var theme = themes[id] else { return nil }
        let base = Self.normalizedThemeName(name) ?? UIText.s("%@ (bản sao)", "\(theme.name)")
        theme.id = UUID()
        theme.name = uniqueThemeName(base)
        save(theme)
        return theme
    }

    /// Đổi tên mẫu. Tên rỗng hay mẫu không còn thì không làm gì và trả `false`. Trùng tên mẫu khác thì thêm số.
    @discardableResult
    public func renameTheme(_ id: UUID, to name: String) -> Bool {
        guard var theme = themes[id], let base = Self.normalizedThemeName(name) else { return false }
        theme.name = uniqueThemeName(base, excluding: id)
        guard theme != themes[id] else { return true }
        save(theme)
        return true
    }

    /// Trả mẫu tạo sẵn về bản gốc, giữ tên đang đặt. `false` khi không phải mẫu tạo sẵn hoặc mẫu không còn.
    @discardableResult
    public func resetBuiltInTheme(_ id: UUID) -> Bool {
        guard let current = themes[id], var original = DefaultThemes.make().first(where: { $0.id == id }) else {
            return false
        }
        original.name = current.name
        guard original != current else { return true }
        save(original)
        return true
    }

    /// Xoá mẫu `id` vào thùng rác. Mọi bộ trình chiếu và mục chương trình đang chọn mẫu này chuyển sang `replacement`
    /// trước (`nil` là bỏ chọn, dùng mặc định thư viện). Không xoá được mẫu đang là mặc định
    /// (``LibraryStoreError/themeIsDefault(_:)``) hay mẫu cuối cùng (``LibraryStoreError/lastTheme``). Hoàn tác bằng
    /// ``restoreTheme(_:)``.
    public func trashTheme(_ id: UUID, replacement: UUID?) throws -> ThemeRemoval {
        guard themes[id] != nil else { throw LibraryStoreError.documentNotFound(id) }
        guard !isDefaultTheme(id) else { throw LibraryStoreError.themeIsDefault(id) }
        guard themes.count > 1 else { throw LibraryStoreError.lastTheme }
        let replacement = replacement == id ? nil : replacement.flatMap { themes[$0] == nil ? nil : $0 }
        var movedPresentations: [UUID] = []
        for var presentation in presentations.values where presentation.themeID == id {
            presentation.themeID = replacement
            save(presentation)
            movedPresentations.append(presentation.id)
        }
        let movedItems = reassignPlanItems(from: id, to: replacement)
        do {
            let ticket = try moveToTrash([id])
            return ThemeRemoval(
                ticket: ticket, themeID: id,
                presentationIDs: movedPresentations.sorted { $0.uuidString < $1.uuidString },
                planItems: movedItems, replacement: replacement)
        } catch {
            // Không chuyển được vào thùng rác: trả các bài và mục về mẫu cũ rồi báo lỗi.
            for presentationID in movedPresentations {
                guard var presentation = presentations[presentationID] else { continue }
                presentation.themeID = id
                save(presentation)
            }
            setPlanItemsTheme(movedItems, to: id)
            throw error
        }
    }

    /// Hoàn tác ``trashTheme(_:replacement:)``: lấy mẫu khỏi thùng rác rồi trả bài và mục chương trình về mẫu đó
    /// (bài đã đổi mẫu lần nữa sau khi xoá thì giữ lựa chọn mới).
    public func restoreTheme(_ removal: ThemeRemoval) throws {
        try restore(removal.ticket)
        // Chỉ trả về những bài, mục vẫn đang dùng mẫu thay thế: bạn đã đổi sang mẫu khác sau khi xoá thì giữ lựa chọn
        // mới (dò lỗi 25/12, T23: trước đây bài đã đổi mẫu khác vẫn bị trả về).
        for presentationID in removal.presentationIDs {
            guard var presentation = presentations[presentationID], presentation.themeID == removal.replacement
            else { continue }
            presentation.themeID = removal.themeID
            save(presentation)
        }
        let unchangedItems = removal.planItems.filter { ref in
            plans[ref.planID]?.items.first(where: { $0.id == ref.itemID }).map {
                Self.themeID(of: $0) == removal.replacement
            } ?? false
        }
        setPlanItemsTheme(unchangedItems, to: removal.themeID)
    }

    // MARK: - Phụ

    static func normalizedThemeName(_ name: String?) -> String? {
        guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(80))
    }

    func uniqueThemeName(_ base: String, excluding id: UUID? = nil) -> String {
        let taken = Set(
            themes.values.filter { $0.id != id }.map { $0.name.lowercased() })
        guard taken.contains(base.lowercased()) else { return base }
        var number = 2
        while taken.contains("\(base) \(number)".lowercased()) {
            number += 1
        }
        return "\(base) \(number)"
    }

    static func themeID(of item: ServicePlanItem) -> UUID? {
        switch item {
        case .presentation(let value):
            return value.themeID
        case .scripture(let value):
            return value.themeID
        default:
            return nil
        }
    }

    private func reassignPlanItems(from id: UUID, to replacement: UUID?) -> [ThemeRemoval.PlanItemRef] {
        var moved: [ThemeRemoval.PlanItemRef] = []
        for var plan in plans.values {
            var changed = false
            for index in plan.items.indices where Self.themeID(of: plan.items[index]) == id {
                plan.items[index] = Self.withTheme(plan.items[index], replacement)
                moved.append(ThemeRemoval.PlanItemRef(planID: plan.id, itemID: plan.items[index].id))
                changed = true
            }
            if changed {
                save(plan)
            }
        }
        return moved.sorted {
            ($0.planID.uuidString, $0.itemID.uuidString) < ($1.planID.uuidString, $1.itemID.uuidString)
        }
    }

    private func setPlanItemsTheme(_ refs: [ThemeRemoval.PlanItemRef], to themeID: UUID) {
        for (planID, items) in Dictionary(grouping: refs, by: \.planID) {
            guard var plan = plans[planID] else { continue }
            let itemIDs = Set(items.map(\.itemID))
            var changed = false
            for index in plan.items.indices where itemIDs.contains(plan.items[index].id) {
                plan.items[index] = Self.withTheme(plan.items[index], themeID)
                changed = true
            }
            if changed {
                save(plan)
            }
        }
    }

    static func withTheme(_ item: ServicePlanItem, _ themeID: UUID?) -> ServicePlanItem {
        switch item {
        case .presentation(var value):
            value.themeID = themeID
            return .presentation(value)
        case .scripture(var value):
            value.themeID = themeID
            return .scripture(value)
        default:
            return item
        }
    }
}
