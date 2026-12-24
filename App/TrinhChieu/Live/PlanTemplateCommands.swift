import CoreModel
import Foundation
import LibraryStore
import OSLog

private let templateLog = Logger(.live, "PlanTemplate")

/// Chương trình mẫu (TD.1 PR 2, mẫu `design/service-flow.html` phần "Chương trình mẫu"): tạo chương trình từ mẫu,
/// "Lưu thành mẫu…", đổi tên, xoá vào thùng rác (hoàn tác bằng `⌘Z`). Mẫu dựng sẵn không sửa, không xoá được.
extension AppEnvironment {
    /// Mẫu dựng sẵn (trong mã) và mẫu của bạn (trong thư viện), mỗi nhóm sắp theo tên.
    var planTemplateChoices: (builtIn: [PlanTemplate], mine: [PlanTemplate]) {
        let mine = (library?.planTemplates.values).map(Array.init) ?? []
        return (
            PlanTemplate.builtIns,
            mine.filter { !PlanTemplate.isBuiltIn($0.id) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        )
    }

    /// Tìm mẫu theo mã, dựng sẵn hay của bạn.
    func planTemplate(_ id: UUID) -> PlanTemplate? {
        PlanTemplate.builtIns.first { $0.id == id } ?? library?.planTemplates[id]
    }

    /// Tạo chương trình từ mẫu: ngày Chúa Nhật gần nhất, tên "<tên mẫu> <ngày>", rồi mở. Trả chương trình mới để bạn
    /// đổi tên ngay.
    @discardableResult func createPlan(fromTemplate id: UUID, now: Date = Date()) -> ServicePlan? {
        guard let library, let template = planTemplate(id) else { return nil }
        let date = PlanTemplate.defaultDate(from: now, calendar: .current)
        let plan = template.makePlan(title: template.defaultTitle(date: date), date: date)
        library.save(plan)
        openPlan(plan.id)
        return plan
    }

    /// Lưu chương trình đang mở thành mẫu. `keepContent == false`: bài hát, Kinh Thánh, media thành chỗ trống cùng
    /// thời lượng.
    @discardableResult func saveActivePlanAsTemplate(name: String, keepContent: Bool) -> PlanTemplate? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let library, let plan = activePlan, !trimmed.isEmpty else { return nil }
        let template = PlanTemplate(from: plan, name: trimmed, keepContent: keepContent)
        library.save(template)
        return template
    }

    func renamePlanTemplate(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !PlanTemplate.isBuiltIn(id), var template = library?.planTemplates[id],
            template.name != trimmed
        else { return }
        template.name = trimmed
        library?.save(template)
    }

    /// Xoá mẫu của bạn vào thùng rác; `⌘Z` ngay sau đó lấy lại.
    func trashPlanTemplate(_ id: UUID) {
        guard let library, !PlanTemplate.isBuiltIn(id), library.planTemplates[id] != nil else { return }
        do {
            templateUndo = try library.moveToTrash([id])
            presentationUndo = nil
            planUndo = nil
            playlistUndo = nil
            mediaRoleUndo = nil
        } catch {
            templateLog.error(UIText.s("Không xoá được mẫu: %@", "\(String(describing: error), privacy: .public)"))
        }
    }

    /// `⌘Z` ngay sau khi xoá mẫu. Không có gì để hoàn tác thì `false`.
    func undoPlanTemplateDelete() -> Bool {
        guard let library, let ticket = templateUndo else { return false }
        templateUndo = nil
        do {
            try library.restore(ticket)
            return true
        } catch {
            templateLog.error(
                UIText.s("Không khôi phục được mẫu: %@", "\(String(describing: error), privacy: .public)"))
            return false
        }
    }

    /// "Chương trình mới từ mẫu <tên>" cho Bảng lệnh, mỗi mẫu một dòng.
    func paletteTemplateCommands() -> [PaletteCommand] {
        let choices = planTemplateChoices
        return (choices.builtIn + choices.mine).map { template in
            PaletteCommand(
                id: .newPlanFromTemplate, title: UIText.s("Chương trình mới từ mẫu %@", "\(template.name)"),
                keywords: ["new plan template \(template.name)", "chuong trinh mau"], templateID: template.id)
        }
    }
}

extension PlanTemplate {
    /// "9 phần · 1:23": số mục và tổng thời lượng dự kiến.
    var summary: String {
        let seconds = items.compactMap(\.plannedDuration).filter { $0.isFinite && $0 > 0 }.reduce(0, +)
        let minutes = Int((seconds / 60).rounded())
        let duration = String(format: "%ld:%02ld", minutes / 60, minutes % 60)
        return seconds > 0
            ? UIText.s("%@ phần · %@", "\(items.count)", "\(duration)") : UIText.s("%@ phần", "\(items.count)")
    }
}
