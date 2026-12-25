import AppKit
import CoreModel
import Foundation
import LibraryStore
import Observation
import Scripture

/// Chương trình buổi nhóm đang mở ở cột trái: bản soạn có hoàn tác, mục đang chọn, giờ bắt đầu thật của từng mục.
@MainActor @Observable final class PlanEditing {
    /// Bản soạn của chương trình đang mở; `nil` khi chưa mở chương trình nào.
    fileprivate(set) var editor: DocumentEditor<ServicePlan>?
    /// Mục đang chọn trong danh sách (kể cả tiêu đề phần, ghi chú): `⌫` xoá mục này.
    var selectedItemID: UUID?
    /// Giờ mục lên màn lần đầu trong phiên này.
    fileprivate(set) var itemStartedAt: [UUID: Date] = [:]
    @ObservationIgnored fileprivate var lastLiveItemID: UUID?
    /// Mục media vừa lên lớp từ Chương trình (bấm mục có lớp chiếu riêng): khi chương trình có hai mục cùng tệp thì
    /// dòng này sáng, không phải mục đầu tiên.
    fileprivate(set) var cuedMediaItemID: UUID?
    /// Mục đang chiếu vừa bị bỏ khỏi chương trình (G1): ⌘Z lấy mục lại thì đưa đúng trang đó lên màn lại.
    @ObservationIgnored fileprivate var removedLive: RemovedLiveItem?

    struct RemovedLiveItem: Equatable {
        var planID: UUID
        var itemID: UUID
        var slideIndex: Int
    }

    var plan: ServicePlan? { editor?.document }

    /// Chuyển các phần tử ở `offsets` tới trước vị trí `destination` (tính theo mảng trước khi chuyển), như
    /// `List.onMove`.
    nonisolated static func move<Element>(_ items: inout [Element], from offsets: IndexSet, to destination: Int) {
        let valid = offsets.filter { items.indices.contains($0) }
        let moving = valid.sorted().map { items[$0] }
        for offset in valid.sorted(by: >) {
            items.remove(at: offset)
        }
        let shift = valid.filter { $0 < destination }.count
        items.insert(contentsOf: moving, at: min(items.count, max(0, destination - shift)))
    }

    /// Đóng thư viện: bỏ chương trình đang mở cùng lịch sử hoàn tác.
    func reset() {
        editor = nil
        selectedItemID = nil
        itemStartedAt = [:]
        lastLiveItemID = nil
        cuedMediaItemID = nil
        removedLive = nil
    }
}

/// Thao tác trên chương trình buổi nhóm. Mọi sửa đổi đi qua `DocumentEditor<ServicePlan>` (có `⌘Z`) và lưu bằng
/// `LibraryStore.save`; xoá mục chỉ bỏ mục khỏi chương trình, không xoá bộ trình chiếu.
extension AppEnvironment {
    var activePlan: ServicePlan? { planEditing.plan }

    /// Mở chương trình (hoặc đóng khi `nil`) và báo lõi điều phối. Đang Khoá khi đang nhóm thì không đổi sang
    /// chương trình khác (lõi cũng bỏ qua `loadPlan` đó), để trình sửa không lệch với chương trình đang chạy.
    func openPlan(_ id: UUID?) {
        guard let library else { return }
        if let state = show?.state, state.isLocked, id != state.activePlanID {
            return
        }
        planEditing.selectedItemID = nil
        planEditing.itemStartedAt = [:]
        planEditing.lastLiveItemID = nil
        planEditing.cuedMediaItemID = nil
        planEditing.removedLive = nil
        undoOrder.clear(.planEdit)
        guard let id, let plan = library.plans[id] else {
            planEditing.editor = nil
            send(.loadPlan(planID: nil))
            return
        }
        let editor = DocumentEditor(document: plan)
        editor.onChange = { [weak library] updated in library?.save(updated) }
        planEditing.editor = editor
        send(.loadPlan(planID: id))
    }

    /// Lần đầu vào chế độ Trực tiếp: mở chương trình có ngày gần hôm nay nhất.
    func openDefaultPlanIfNeeded(today: Date = Date()) {
        guard planEditing.editor == nil, let library else { return }
        if let plan = PlanDefaults.nearest(Array(library.plans.values), to: today) {
            openPlan(plan.id)
        }
    }

    /// "Chương trình mới": Chúa Nhật kế tiếp, bắt đầu 9:00.
    func createPlan(today: Date = Date()) {
        guard let library else { return }
        let plan = PlanDefaults.newPlan(today: today)
        library.save(plan)
        openPlan(plan.id)
    }

    /// Thư viện đổi từ ngoài (đồng bộ, sửa tay): lấy lại chương trình đang mở. Chương trình bị xoá thì đóng.
    func syncActivePlan() {
        guard let editor = planEditing.editor else { return }
        guard let stored = library?.plans[editor.document.id] else {
            openPlan(nil)
            return
        }
        if stored != editor.document {
            let fresh = DocumentEditor(document: stored)
            fresh.onChange = { [weak library] updated in library?.save(updated) }
            planEditing.editor = fresh
            undoOrder.clear(.planEdit)
        }
    }

    // MARK: - Sửa

    func editPlan(_ actionName: String, _ change: (inout ServicePlan) -> Void) {
        // Bước hoàn tác gần nhất là sửa chương trình: ⌘Z không còn khôi phục danh sách phát đã xoá trước đó.
        playlistUndo = nil
        presentationUndo = nil
        planUndo = nil
        slideEditUndo = nil
        planEditing.removedLive = nil
        if planEditing.editor == nil {
            createPlan()
        }
        let depth = planEditing.editor?.undoDepth
        planEditing.editor?.apply(change, actionName: actionName)
        // Bước mới thật (không phải gộp, không phải không đổi gì) mới ghi dấu thứ tự hoàn tác (G3).
        if let depth, let after = planEditing.editor?.undoDepth,
            after != depth || after == DocumentEditor<ServicePlan>.maxUndoSteps
        {
            undoOrder.note(.planEdit)
        }
    }

    /// Thêm mục vào cuối chương trình (chưa có chương trình thì tạo mới).
    func appendToPlan(_ item: ServicePlanItem) {
        editPlan(String(localized: "Add item")) { $0.items.append(item) }
        planEditing.selectedItemID = item.id
    }

    /// Chèn các mục ở vị trí `index` (kéo từ thư viện vào).
    func insertIntoPlan(_ items: [ServicePlanItem], at index: Int) {
        guard !items.isEmpty else { return }
        editPlan(String(localized: "Add item")) { plan in
            plan.items.insert(contentsOf: items, at: min(max(0, index), plan.items.count))
        }
    }

    /// Mục chương trình ứng với một dòng thư viện; `nil` với mẫu trình bày.
    func planItem(for row: LibraryRow) -> ServicePlanItem? {
        switch row.source {
        case .presentation(let id, let arrangementID):
            return .presentation(PlanPresentationItem(presentationID: id, arrangementID: arrangementID))
        case .media(let id):
            let info = library?.media[id]
            let duration = info?.duration
            // Ảnh, video chiếu ở lớp theo ngăn của media (T1.23; trước đó luôn là Clip, Phuoc 2026-12-03). Âm thanh
            // không có lớp hình: giữ cách cũ.
            let layer: LayerKind? = info.flatMap { mediaRole(of: $0) }?.layer
            return .media(
                PlanMediaItem(
                    mediaID: id, plannedDuration: duration.map { ($0 / 60).rounded(.up) * 60 }, layer: layer))
        case .scripture(let translation, let reference):
            return .scripture(PlanScriptureItem(reference: reference, translation: translation))
        case .planItem, nil:
            return nil
        }
    }

    /// Bỏ mục khỏi chương trình. Mục đang lên màn LED thì hỏi trước (G1: ⌫ lỡ tay làm chữ rời màn LED giữa buổi
    /// nhóm); bỏ rồi thì ⌘Z lấy lại mục và đưa trang đó lên màn lại.
    func removePlanItem(_ id: UUID) {
        guard allowsPlanEdit(GuardedEdit.removePlanItem) else { return }
        guard let planID = activePlan?.id, activePlan?.items.contains(where: { $0.id == id }) == true else { return }
        guard let live = show?.state.live, live.source == .planItem(planID: planID, itemID: id) else {
            commitRemovePlanItem(id)
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Bỏ mục đang chiếu?")
        alert.informativeText = String(
            localized: "Mục này đang lên màn LED. Bỏ khỏi chương trình thì chữ rời màn LED. Bấm ⌘Z để lấy lại.")
        alert.addButton(withTitle: String(localized: "Bỏ mục"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        alert.alertStyle = .warning
        present(alert) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            // Trạng thái có thể đã đổi trong lúc hộp thoại mở: chỉ nhớ trang khi mục vẫn đang chiếu.
            let stillLive = self.show?.state.live
            let remembered =
                stillLive?.source == .planItem(planID: planID, itemID: id)
                ? PlanEditing.RemovedLiveItem(planID: planID, itemID: id, slideIndex: stillLive?.slideIndex ?? 0)
                : nil
            self.commitRemovePlanItem(id)
            self.planEditing.removedLive = remembered
        }
    }

    private func commitRemovePlanItem(_ id: UUID) {
        guard allowsPlanEdit(GuardedEdit.removePlanItem) else { return }
        guard let position = activePlan?.items.firstIndex(where: { $0.id == id }) else { return }
        let planID = activePlan?.id
        editPlan(String(localized: "Remove item")) { $0.items.remove(at: position) }
        if planEditing.selectedItemID == id {
            let items = activePlan?.items ?? []
            let next = items.isEmpty ? nil : items[min(position, items.count - 1)]
            planEditing.selectedItemID = next?.id
            // Lưới giữa đang xem mục vừa bỏ: chuyển sang mục kế, không để báo "Không tìm thấy nội dung".
            // Mục kế là tiêu đề phần hay ghi chú thì tìm mục chiếu được gần nhất, xuống trước rồi lên.
            if let planID, show?.state.selected == .planItem(planID: planID, itemID: id) {
                let after = items[min(position, items.count)...].first(where: \.isLiveable)
                let before = items[..<min(position, items.count)].last(where: \.isLiveable)
                if let target = after ?? before {
                    selectPlanItem(target)
                }
            }
        }
    }

    func movePlanItems(from offsets: IndexSet, to destination: Int) {
        guard allowsPlanEdit(GuardedEdit.movePlanItem) else { return }
        editPlan(String(localized: "Move item")) { plan in
            PlanEditing.move(&plan.items, from: offsets, to: destination)
        }
    }

    /// Kéo một dòng Chương trình tới trước vị trí `destination` (theo mảng trước khi chuyển). Chỉ đổi thứ tự mục:
    /// mục đang chiếu và màn LED giữ nguyên vì trình chiếu trỏ tới mục theo mã (``PlanReorder``). Thả về chỗ cũ thì
    /// không thêm bước hoàn tác.
    @discardableResult
    func movePlanItem(_ id: UUID, to destination: Int) -> Bool {
        guard let items = activePlan?.items, let source = items.firstIndex(where: { $0.id == id }),
            PlanReorder.changesOrder(from: source, to: min(max(0, destination), items.count))
        else { return false }
        guard allowsPlanEdit(GuardedEdit.movePlanItem) else { return false }
        editPlan(String(localized: "Move item")) { plan in
            PlanReorder.move(&plan.items, itemID: id, to: destination)
        }
        return true
    }

    /// Thả dòng `id` lên dòng `targetID`: mục chiếm đúng chỗ của dòng đó.
    @discardableResult
    func movePlanItem(_ id: UUID, onto targetID: UUID) -> Bool {
        guard let items = activePlan?.items, let source = items.firstIndex(where: { $0.id == id }),
            let row = items.firstIndex(where: { $0.id == targetID })
        else { return false }
        return movePlanItem(id, to: PlanReorder.destination(from: source, onto: row))
    }

    /// Thời lượng dự kiến (phút); `nil` là bỏ.
    func setPlannedDuration(minutes: Int?, for id: UUID) {
        guard allowsPlanEdit(GuardedEdit.editPlanItem) else { return }
        let seconds = minutes.map { Double($0 * 60) }
        editPlan(String(localized: "Change duration")) { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }) else { return }
            plan.items[index] = plan.items[index].withPlannedDuration(seconds)
        }
    }

    /// Cảnh đầu ra chính khi vào mục; `nil` là giữ cảnh đang chiếu.
    /// Lớp chiếu của mục media: `nil` là chiếu thay trang (toàn màn).
    func setPlanItemLayer(_ layer: LayerKind?, for id: UUID) {
        guard allowsPlanEdit(GuardedEdit.editPlanItem) else { return }
        editPlan(String(localized: "Đổi lớp chiếu của mục")) { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }),
                case .media(var item) = plan.items[index]
            else { return }
            item.layer = layer
            plan.items[index] = .media(item)
        }
    }

    /// Khi phát hết của mục media chiếu thay trang (T1.19 PR 3b): `true` là sang mục kế khi video chạy tới cuối.
    func setPlanItemAdvanceOnEnd(_ advance: Bool, for id: UUID) {
        guard allowsPlanEdit(GuardedEdit.editPlanItem) else { return }
        editPlan(String(localized: "Đổi việc khi phát hết của mục")) { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }),
                case .media(var item) = plan.items[index]
            else { return }
            item.advanceOnEnd = advance ? true : nil
            plan.items[index] = .media(item)
        }
    }

    func setPlanItemLook(_ lookID: UUID?, for id: UUID) {
        guard allowsPlanEdit(GuardedEdit.editPlanItem) else { return }
        editPlan(String(localized: "Đổi cảnh của mục")) { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }) else { return }
            plan.items[index].lookID = lookID
        }
    }

    /// "Khi tới giờ" của một mục bộ trình chiếu; `nil` là không làm gì.
    func setAtPlannedStart(_ behavior: PlannedStartBehavior?, for id: UUID) {
        guard allowsPlanEdit(GuardedEdit.editPlanItem) else { return }
        editPlan(String(localized: "Đổi việc khi tới giờ")) { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }),
                case .presentation(var entry) = plan.items[index]
            else { return }
            entry.atPlannedStart = behavior
            plan.items[index] = .presentation(entry)
        }
    }

    /// Giờ bắt đầu "HH:mm"; trả `false` khi sai dạng.
    @discardableResult func setPlannedStart(_ text: String) -> Bool {
        guard let stored = PlanSchedule.storedClock(text) else { return false }
        guard allowsPlanEdit(GuardedEdit.renamePlan) else { return true }
        editPlan(String(localized: "Change start time")) { $0.plannedStart = stored }
        return true
    }

    func renamePlan(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, allowsPlanEdit(GuardedEdit.renamePlan) else { return }
        editPlan(String(localized: "Rename service plan")) { $0.title = trimmed }
    }

    /// Thêm tiêu đề phần hoặc ghi chú ngay sau mục đang chọn (không chọn gì thì ở cuối).
    func addTextItem(header: Bool, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let item: ServicePlanItem =
            header ? .header(PlanHeaderItem(title: trimmed)) : .note(PlanNoteItem(text: trimmed))
        let selected = planEditing.selectedItemID
        editPlan(String(localized: "Add item")) { plan in
            let after = selected.flatMap { id in plan.items.firstIndex { $0.id == id } }
            plan.items.insert(item, at: after.map { $0 + 1 } ?? plan.items.count)
        }
        planEditing.selectedItemID = item.id
    }

    /// Đổi chữ của tiêu đề phần hoặc ghi chú.
    func setText(_ text: String, for id: UUID) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Mục media: để trống là trở về tên tệp.
        let isMedia = activePlan?.items.contains { if case .media = $0 { $0.id == id } else { false } } ?? false
        guard !trimmed.isEmpty || isMedia, allowsPlanEdit(GuardedEdit.editPlanItem) else { return }
        editPlan(String(localized: "Rename item")) { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }) else { return }
            switch plan.items[index] {
            case .media(var media):
                media.title = trimmed.isEmpty ? nil : trimmed
                plan.items[index] = .media(media)
            case .header(var header):
                header.title = trimmed
                plan.items[index] = .header(header)
            case .note(var note):
                note.text = trimmed
                plan.items[index] = .note(note)
            case .presentation, .scripture:
                break
            }
        }
    }

    /// Thứ tự hát riêng cho một mục chương trình (không sửa bộ trình chiếu).
    func setArrangement(_ arrangementID: UUID, forPlanItem id: UUID) {
        guard allowsPlanEdit(GuardedEdit.editPlanItem) else { return }
        editPlan(String(localized: "Change song order")) { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }),
                case .presentation(var entry) = plan.items[index]
            else { return }
            entry.arrangementID = arrangementID
            plan.items[index] = .presentation(entry)
        }
    }

    /// `⌘Z` trên chương trình. Đang khoá thì không cho bước làm mất, đổi thứ tự hay sửa mục của chương trình đang
    /// chạy (G2): nút khoá rung, phím vẫn coi là đã xử lý để không rơi sang hoàn tác khác.
    func undoPlan() -> Bool {
        guard let editor = planEditing.editor, let target = editor.undoTarget else { return false }
        guard allowsPlanReplace(editor.document, with: target) else { return true }
        editor.undo()
        undoOrder.undone(.planEdit)
        restoreRemovedLiveItem()
        return true
    }

    func redoPlan() -> Bool {
        guard let editor = planEditing.editor, let target = editor.redoTarget else { return false }
        guard allowsPlanReplace(editor.document, with: target) else { return true }
        editor.redo()
        undoOrder.note(.planEdit)
        planEditing.removedLive = nil
        return true
    }

    private func allowsPlanReplace(_ current: ServicePlan, with target: ServicePlan) -> Bool {
        guard let state = show?.state, state.verdict(forReplacingPlan: current, with: target) == .blockedByLock else {
            return true
        }
        lockFeedback.noteBlocked()
        return false
    }

    /// Hoàn tác lấy lại mục vừa bỏ lúc đang chiếu (G1): màn LED chưa chiếu gì khác thì đưa đúng trang đó lên lại.
    private func restoreRemovedLiveItem() {
        guard let removed = planEditing.removedLive else { return }
        guard activePlan?.id == removed.planID, activePlan?.items.contains(where: { $0.id == removed.itemID }) == true
        else { return }
        planEditing.removedLive = nil
        guard show?.state.live == nil else { return }
        send(
            .goLive(
                .planItem(planID: removed.planID, itemID: removed.itemID), slideIndex: removed.slideIndex,
                runActions: false))
    }

    /// `⌫`: bỏ mục đang chọn khỏi chương trình.
    func deleteSelectedPlanItem() -> Bool {
        guard let id = planEditing.selectedItemID, activePlan?.items.contains(where: { $0.id == id }) == true else {
            return false
        }
        removePlanItem(id)
        return true
    }

    // MARK: - Chọn và giờ thật

    /// Bấm một mục: chọn; mục chiếu được thì hiện lưới trang của mục ở giữa.
    func selectPlanItem(_ item: ServicePlanItem) {
        planEditing.selectedItemID = item.id
        guard item.isLiveable, let plan = activePlan else { return }
        send(.selectItem(.planItem(planID: plan.id, itemID: item.id)))
    }

    /// Ghi giờ mục lên màn lần đầu (gọi mỗi khi trang đang chiếu đổi).
    func noteLiveChange() {
        guard let live = show?.state.live, case .planItem(let planID, let itemID) = live.source,
            planID == activePlan?.id
        else {
            planEditing.lastLiveItemID = nil
            return
        }
        guard itemID != planEditing.lastLiveItemID else { return }
        let previousLive = planEditing.lastLiveItemID
        planEditing.lastLiveItemID = itemID
        // Hết trang tự sang mục kế: nếu lưới đang xem đúng mục vừa chiếu xong thì lưới theo sang mục mới. Đang xem
        // mục khác (người điều khiển chuẩn bị trước) thì giữ nguyên.
        if Self.gridFollowsLive(selected: show?.state.selected, planID: planID, previousLiveItemID: previousLive) {
            // Dòng chọn trong chương trình theo cùng, để ⌫ bỏ đúng mục đang xem.
            if planEditing.selectedItemID == previousLive {
                planEditing.selectedItemID = itemID
            }
            send(.selectItem(.planItem(planID: planID, itemID: itemID)))
        }
        if planEditing.itemStartedAt[itemID] == nil {
            planEditing.itemStartedAt[itemID] = live.wentLiveAt
        }
    }

    /// Lưới có theo mục mới lên màn không: chỉ khi lưới đang xem đúng mục vừa chiếu trước đó.
    nonisolated static func gridFollowsLive(selected: LiveSource?, planID: UUID, previousLiveItemID: UUID?) -> Bool {
        guard let previousLiveItemID else { return false }
        return selected == .planItem(planID: planID, itemID: previousLiveItemID)
    }

    /// Mục chương trình đang chiếu: mục có trang đang chiếu, hoặc mục media mà media đang trên lớp Clip/Ảnh (hay Nền,
    /// Lớp phủ khi mục chọn lớp đó), cái nào lên sau thì thắng (Phuoc 2026-12-20: dòng đang chạy chưa có gradient khi
    /// phát clip).
    var livePlanItemID: UUID? {
        let state = show?.state
        var pageItem: (id: UUID, since: Date)?
        if case .planItem(let planID, let itemID)? = state?.live?.source, planID == activePlan?.id,
            let live = state?.live
        {
            pageItem = (itemID, live.wentLiveAt)
        }
        guard let media = liveLayerMedia else { return pageItem?.id }
        if let pageItem, pageItem.since > media.startedAt { return pageItem.id }
        return media.itemID
    }

    /// Mục media của chương trình ứng với media đang trên lớp.
    var liveLayerMedia: PlanLiveMedia.Hit? {
        guard let plan = activePlan, let layers = show?.state.layers else { return nil }
        let preferred = [planEditing.cuedMediaItemID, planEditing.selectedItemID].compactMap { $0 }
        return PlanLiveMedia.hit(plan: plan, layers: layers, preferred: preferred)
    }

    /// Lớp đổi media: nếu lưới đang xem một mục media của chương trình có đúng media đó thì ghi mục ấy là mục vừa bấm
    /// (hai mục cùng tệp vẫn sáng đúng dòng).
    func noteLayerMediaChange() {
        guard let plan = activePlan, let state = show?.state,
            case .planItem(let planID, let itemID)? = state.selected, planID == plan.id,
            case .media(let media)? = plan.items.first(where: { $0.id == itemID })
        else { return }
        let onLayer = state.layers.values.contains { if case .media(media.mediaID, _) = $0 { true } else { false } }
        if onLayer, planEditing.cuedMediaItemID != itemID {
            planEditing.cuedMediaItemID = itemID
        }
    }

    /// Giờ mục đang chiếu bắt đầu thật; mục media đang trên lớp mà chưa ghi giờ thì lấy lúc media lên lớp.
    func actualStart(of itemID: UUID) -> Date? {
        if let start = planEditing.itemStartedAt[itemID] { return start }
        if let media = liveLayerMedia, media.itemID == itemID { return media.startedAt }
        return nil
    }

    // MARK: - Kinh Thánh

    /// Bản dịch đã mở theo mã.
    func bibleTranslation(_ code: String?) -> BibleTranslation? {
        guard let code else { return nil }
        return openedTranslations[code.lowercased()]
    }
}

extension ServicePlanItem {
    /// Bản sao với thời lượng dự kiến mới.
    func withPlannedDuration(_ seconds: Double?) -> ServicePlanItem {
        switch self {
        case .header(var item):
            item.plannedDuration = seconds
            return .header(item)
        case .presentation(var item):
            item.plannedDuration = seconds
            return .presentation(item)
        case .scripture(var item):
            item.plannedDuration = seconds
            return .scripture(item)
        case .media(var item):
            item.plannedDuration = seconds
            return .media(item)
        case .note(var item):
            item.plannedDuration = seconds
            return .note(item)
        }
    }
}
