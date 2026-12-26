import ComposeAssistant
import CoreModel
import Foundation
import LibraryStore
import LiveCaption
import Observation
import Scripture

/// Tab "Chương trình" của Trợ lý soạn (TA.2 mục 6 điểm 5): dán tin nhắn chương trình, Hệ thống dựng các mục và nối
/// với thư viện, địa chỉ câu. Danh mục bài hát và giới hạn câu dựng ở nền khi mở; luật chạy ở nền sau khi dừng gõ
/// 300 ms, thời hạn 2 giây. Chương trình chỉ đổi khi bạn bấm Tạo hoặc Chèn.
@MainActor @Observable final class PlanAssistantModel {
    private(set) var text = ""
    private(set) var draft = PlanDraft()
    /// Dòng "Chưa chắc" đang mở danh sách ứng viên.
    var openRowID: UUID?
    private(set) var isComposing = false
    private(set) var timedOut = false
    /// Danh mục bài hát chưa dựng xong.
    private(set) var isPreparing = false

    @ObservationIgnored private var catalog = SongCatalog(entries: [])
    @ObservationIgnored private var bounds: ScriptureBounds?
    @ObservationIgnored private var options = PlanComposeOptions(today: "")
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var composeTask: Task<Void, Never>?
    @ObservationIgnored private var prepareTask: Task<Void, Never>?

    /// Dựng lại danh mục bài hát và giới hạn câu ở nền (mỗi lần mở cửa sổ, để theo kịp thư viện), rồi tính lại bản nháp.
    func prepare(presentations: [Presentation], translation: BibleTranslation?, translationCode: String?) {
        let today = Self.dayString(Date())
        options = PlanComposeOptions(today: today, translation: translationCode ?? "vi1925")
        isPreparing = true
        prepareTask?.cancel()
        prepareTask = Task { [weak self] in
            let built = await Task.detached(priority: .userInitiated) { () -> (SongCatalog, ScriptureBounds?) in
                (SongCatalog(presentations: presentations), translation.map { ScriptureBounds(translation: $0) })
            }.value
            guard !Task.isCancelled, let self else { return }
            self.catalog = built.0
            self.bounds = built.1
            self.isPreparing = false
            self.schedule(delay: false)
        }
    }

    func setText(_ text: String) {
        guard text != self.text else { return }
        self.text = text
        openRowID = nil
        schedule(delay: true)
    }

    /// Chọn một ứng viên cho dòng "Chưa chắc".
    func choose(_ songID: UUID, forRow rowID: UUID) {
        draft.choose(songID, forRow: rowID)
        openRowID = nil
    }

    private func schedule(delay: Bool) {
        generation &+= 1
        let current = generation
        let text = text
        let catalog = catalog
        let bounds = bounds
        let options = options
        composeTask?.cancel()
        isComposing = true
        composeTask = Task { [weak self] in
            if delay {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
            }
            let result = await ComposeDeadline.run(seconds: ComposeAssistantModel.composeDeadline) {
                PlanComposer.compose(text, catalog: catalog, bounds: bounds, options: options)
            }
            guard !Task.isCancelled, let self, self.generation == current else { return }
            self.isComposing = false
            guard let result else {
                self.timedOut = true
                return
            }
            self.timedOut = false
            var next = result
            next.keepChoices(from: self.draft)
            self.draft = next
        }
    }

    /// Bỏ chữ đã dán (sau khi áp dụng xong).
    func clear() {
        composeTask?.cancel()
        generation &+= 1
        text = ""
        draft = PlanDraft()
        openRowID = nil
        isComposing = false
        timedOut = false
    }

    func windowDidClose() {
        composeTask?.cancel()
        prepareTask?.cancel()
        isComposing = false
        isPreparing = false
    }

    nonisolated static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 2026
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        return String(year) + "-" + (month < 10 ? "0" : "") + String(month) + "-" + (day < 10 ? "0" : "") + String(day)
    }
}

extension AppEnvironment {
    /// Mở tab Chương trình: dựng danh mục từ thư viện hiện tại, giới hạn câu từ bản dịch mặc định.
    func preparePlanAssistant() {
        let code = settings.value.defaultTranslation
        let translation = code.flatMap { bibleTranslation($0) }
        composeAssistant.plan.prepare(
            presentations: library.map { Array($0.presentations.values) } ?? [], translation: translation,
            translationCode: translation?.info.code ?? code)
    }

    /// Bản nháp sẽ áp: bài đã mất khỏi thư viện thành "Chưa khớp".
    private var verifiedPlanDraft: PlanDraft? {
        guard let library else { return nil }
        let draft = composeAssistant.plan.draft
        guard !draft.rows.isEmpty else { return nil }
        return draft.droppingMissingSongs(existing: Set(library.presentations.keys))
    }

    /// "Tạo chương trình mới": lưu rồi mở chương trình ở màn Trực tiếp. `true` khi đã tạo.
    @discardableResult func createPlanFromComposeAssistant() -> Bool {
        guard let library, let draft = verifiedPlanDraft else { return false }
        let title = draft.title.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        let date = draft.date ?? PlanTemplate.defaultDate(from: Date(), calendar: .current)
        let plan = draft.makePlan(
            title: title.isEmpty ? String(localized: "Chương trình từ văn bản") : title, date: date)
        library.save(plan)
        openPlan(plan.id)
        composeAssistant.plan.clear()
        return true
    }

    /// Có chương trình đang mở để chèn.
    var canInsertIntoOpenPlan: Bool {
        planEditing.plan != nil
    }

    /// "Chèn vào chương trình đang mở": thêm các mục vào cuối, một bước hoàn tác.
    @discardableResult func insertComposeAssistantIntoPlan() -> Bool {
        guard let plan = planEditing.plan, let draft = verifiedPlanDraft else { return false }
        insertIntoPlan(draft.makeItems(), at: plan.items.count)
        composeAssistant.plan.clear()
        return true
    }
}
