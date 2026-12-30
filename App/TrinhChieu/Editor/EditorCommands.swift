import ComposeAssistant
import CoreModel
import Foundation
import Importers
import LibraryStore
import MediaImport
import Observation
import UniformTypeIdentifiers

/// Bộ trình chiếu đang mở ở chế độ Soạn thảo: bản soạn có hoàn tác, trang đang chọn, giờ lưu gần nhất.
@MainActor @Observable final class PresentationEditing {
    /// Bản soạn; `nil` khi chưa mở bộ nào.
    fileprivate(set) var editor: DocumentEditor<Presentation>?
    /// Trang đang chọn ở danh sách trái (và trên khung vẽ). Đổi trang thì bỏ chọn phần tử.
    var selectedSlideID: UUID? {
        didSet {
            if selectedSlideID != oldValue { selectedElementID = nil }
        }
    }
    /// Phần tử đang chọn trên khung vẽ.
    var selectedElementID: UUID?
    /// Thẻ đang mở ở bảng thuộc tính bên phải.
    var inspectorTab: InspectorTab = .presentation
    /// Giờ lưu gần nhất, hiện "Đã lưu 9:41" trên thanh công cụ.
    fileprivate(set) var savedAt: Date?
    /// Tăng khi cần đưa con trỏ vào ô soạn lời (bài hát mới).
    fileprivate(set) var lyricsFocusRequest = 0
    /// Lần đưa con trỏ gần nhất đã làm: cột lời vừa dựng (đổi sang chế độ Lời) biết còn lần nào chưa làm.
    @ObservationIgnored var lyricsFocusHandled = 0
    /// Chế độ Lời / Thiết kế và các khung đang mở (T1.32).
    let layout = EditorLayoutState()
    /// Tăng khi bộ trình chiếu đổi không do gõ trong ô soạn lời (hoàn tác, thao tác ở danh sách): ô lời nạp lại văn
    /// bản kể cả khi đang có con trỏ.
    fileprivate(set) var lyricsRevision = 0
    /// Báo cáo của lần nhập gần nhất, hiện trong bảng kết quả.
    var importReport: EditorImportReport?
    /// Đang nhập tệp.
    fileprivate(set) var isImporting = false

    /// "Tắt Live" (Phuoc 2026-12-03): bài đang chiếu sửa mà màn không đổi theo; bản sửa giữ lại tới khi bật Live
    /// lại hoặc bấm "Lên màn". Bài không đang chiếu vẫn lưu ngay. Mặc định tắt Live, tức sửa vào bản nháp (Phuoc chọn
    /// 2026-12-15 "Nháp mặc định, giữ nút Live").
    var holdsLive = true
    /// Bản sửa của bài đang chiếu đang được giữ, chưa lưu vào thư viện (chưa lên màn). Ghi ra
    /// `.cache/drafts/` sau 1 giây để sập hay thoát không mất (T1.14a).
    fileprivate(set) var heldChanges: Presentation?
    /// Lúc bản giữ được khôi phục từ tệp nháp (dải nháp ghi "khôi phục từ bản nháp lúc…").
    fileprivate(set) var restoredAt: Date?
    /// Lúc ghi bản giữ gần nhất (thanh công cụ ghi "Bản nháp lúc…").
    fileprivate(set) var heldAt: Date?
    /// Thư viện đổi từ ngoài trong lúc đang giữ bản sửa (dải nháp hỏi "Lấy bản mới" hay "Giữ bản nháp của tôi").
    fileprivate(set) var externalChange = false
    /// Độ sâu chồng hoàn tác lúc bắt đầu giữ, để đếm số thay đổi chưa lên màn.
    @ObservationIgnored fileprivate var heldBaseDepth = 0
    /// E13: dấu bản gốc của tệp nháp xung đột vừa nạp, giữ nguyên khi ghi lại nháp để bạn chưa chọn thì lần mở sau
    /// vẫn hỏi; `nil` khi bản giữ không đến từ nháp xung đột hoặc bạn đã chọn.
    @ObservationIgnored fileprivate var conflictBaseFingerprint: String?
    /// Lần ghi nháp đang hoãn.
    @ObservationIgnored fileprivate var draftSaveTask: Task<Void, Never>?
    /// Bài vừa mở đang chờ đọc tệp nháp ở nền: lần đọc trả về muộn cho bài khác thì bỏ.
    @ObservationIgnored fileprivate var draftCheckID: UUID?
    /// Lần lưu đang chạy là sửa thông tin bộ (``AppEnvironment/editPresentationNow(_:_:)``): lưu thư viện ngay, không
    /// giữ thành bản nháp dù bài đang lên màn.
    @ObservationIgnored fileprivate var savesNow = false

    /// Bản thư viện ngay sau lần lưu gần nhất của trình soạn: thư viện khác bản này là đã đổi từ ngoài.
    @ObservationIgnored fileprivate var lastSaved: Presentation?
    /// Văn bản lời đang gõ, chưa hợp nhất (chờ dừng gõ 400 ms).
    @ObservationIgnored fileprivate var pendingLyrics: String?
    @ObservationIgnored fileprivate var lyricsTask: Task<Void, Never>?

    var presentation: Presentation? { editor?.document }

    /// Đang gõ dở, chữ chưa hợp nhất vào bộ trình chiếu.
    var hasPendingLyrics: Bool { pendingLyrics != nil }

    /// Bộ vừa tạo: vào chế độ Lời và đưa con trỏ vào cột lời.
    fileprivate func beginWriting(_ id: UUID) {
        layout.startWriting(id)
        lyricsFocusRequest &+= 1
    }

    /// Đóng thư viện: bỏ bản soạn cùng lịch sử hoàn tác.
    func reset() {
        lyricsTask?.cancel()
        draftSaveTask?.cancel()
        draftSaveTask = nil
        draftCheckID = nil
        heldChanges = nil
        restoredAt = nil
        heldAt = nil
        externalChange = false
        conflictBaseFingerprint = nil
        lyricsTask = nil
        pendingLyrics = nil
        editor = nil
        selectedSlideID = nil
        selectedElementID = nil
        savedAt = nil
        lastSaved = nil
        importReport = nil
    }
}

/// Các thẻ của bảng thuộc tính theo phạm vi (T1.32): phần tử đang chọn, trang đang chọn, cả bài.
enum InspectorTab: Hashable, CaseIterable {
    case element
    case slide
    case presentation
}

/// Kết quả nhập theo tệp, cho bảng báo cáo.
struct EditorImportReport: Identifiable, Equatable {
    enum Status: Equatable {
        case success
        case warning
        case failure
    }

    struct Row: Identifiable, Equatable {
        let id = UUID()
        let filename: String
        let status: Status
        let message: String
    }

    let id = UUID()
    let rows: [Row]

    var successCount: Int { rows.filter { $0.status != .failure }.count }
}

/// Thao tác của chế độ Soạn thảo. Mọi sửa đổi đi qua `DocumentEditor<Presentation>` (một bước hoàn tác mỗi thao tác)
/// và lưu bằng `LibraryStore.save` (thư viện ghi đĩa sau 1 giây). Bộ đang lên màn đổi theo qua `contentDidChange`.
extension AppEnvironment {
    var editingPresentation: Presentation? { presentationEditing.presentation }

    /// Mẫu đang áp cho bộ đang soạn.
    var editingTheme: Theme? {
        guard let presentation = editingPresentation else { return nil }
        return content?.theme(presentation.themeID)
    }

    // MARK: - Mở, tạo

    /// Mở bộ trình chiếu trong trình soạn (hoặc đóng khi `nil`). Mở lại đúng bộ đang soạn thì giữ lịch sử hoàn tác.
    func openEditor(_ id: UUID?) {
        flushLyrics()
        if presentationEditing.editor?.document.id != id {
            // Đổi bài: bản sửa đang giữ không được mất. Bài còn đang lên màn thì cất bản giữ ra tệp nháp (màn không
            // đổi, mở lại bài là khôi phục, T1.26 mục 5); bài đã rời màn thì lưu vào thư viện.
            // E13: nháp xung đột chưa được chọn ("Lấy bản mới" / "Giữ bản nháp của tôi") cũng cất lại ra tệp, không
            // lặng lẽ lưu đè bản thư viện vừa đổi từ ngoài.
            let undecidedConflict =
                presentationEditing.conflictBaseFingerprint != nil && presentationEditing.externalChange
            if let held = presentationEditing.heldChanges, presentationEditing.holdsLive,
                isOnAir(held.id) || undecidedConflict
            {
                writeHeldDraft()
                presentationEditing.heldChanges = nil
                presentationEditing.restoredAt = nil
                presentationEditing.heldAt = nil
                presentationEditing.externalChange = false
                presentationEditing.conflictBaseFingerprint = nil
            } else {
                releaseHeldChanges()
            }
        }
        guard let id, let presentation = library?.presentations[id] else {
            presentationEditing.editor = nil
            presentationEditing.selectedSlideID = nil
            presentationEditing.lastSaved = nil
            editingPresentationID = nil
            return
        }
        editingPresentationID = id
        if presentationEditing.editor?.document.id == id {
            return
        }
        attachEditor(presentation)
        presentationEditing.selectedSlideID = presentation.groups.first?.slides.first?.id
    }

    private func attachEditor(_ presentation: Presentation) {
        let editor = DocumentEditor(document: presentation)
        editor.onChange = { [weak self] updated in self?.saveEditing(updated) }
        presentationEditing.editor = editor
        presentationEditing.lastSaved = presentation
        presentationEditing.lyricsRevision &+= 1
        checkForDraft(of: presentation)
    }

    private func saveEditing(_ presentation: Presentation) {
        guard let library else { return }
        // Đã có bản giữ thì giữ tiếp, kể cả khi bài vừa thôi lên màn: không lặng lẽ lưu nửa chừng (T1.14).
        let mode: LiveEditMode = presentationEditing.holdsLive ? .manualApply : .immediate
        let hasHeld = presentationEditing.heldChanges != nil && presentationEditing.holdsLive
        let route = DraftPolicy.route(
            mode: mode, isOnAir: isOnAir(presentation.id), hasDraft: hasHeld,
            appliesNow: presentationEditing.savesNow && !hasHeld)
        if route == .holdAsDraft {
            if presentationEditing.heldChanges == nil {
                presentationEditing.heldBaseDepth = max(0, (presentationEditing.editor?.undoDepth ?? 1) - 1)
            }
            presentationEditing.heldChanges = presentation
            presentationEditing.heldAt = Date()
            scheduleDraftSave()
            return
        }
        presentationEditing.heldChanges = nil
        presentationEditing.restoredAt = nil
        presentationEditing.externalChange = false
        presentationEditing.conflictBaseFingerprint = nil
        removeDraftFile(presentation.id)
        library.save(presentation)
        presentationEditing.lastSaved = library.presentations[presentation.id]
        presentationEditing.savedAt = Date()
    }

    /// Bài đang lên màn ở bất kỳ lớp nào: trang chính, nền lấy từ trang của bài, lớp phủ (T1.14a).
    private func isOnAir(_ presentationID: UUID) -> Bool {
        guard let show, let content else { return false }
        return show.state.presentationsOnAir(provider: content).contains(presentationID)
    }

    // MARK: - Bản nháp trên đĩa (T1.14a)

    private var draftStore: DraftStore? {
        library.map { DraftStore(libraryURL: $0.root, log: OSLogSink()) }
    }

    /// Ghi bản giữ ra đĩa sau 1 giây ngừng sửa, ở hàng ghi nền.
    private func scheduleDraftSave() {
        presentationEditing.draftSaveTask?.cancel()
        presentationEditing.draftSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.writeHeldDraft()
        }
    }

    /// Ghi ngay bản giữ (nếu có) ra đĩa. Gọi khi đóng thư viện hoặc thoát: bản giữ không được mất.
    func writeHeldDraft(waitUntilWritten: Bool = false) {
        presentationEditing.draftSaveTask?.cancel()
        presentationEditing.draftSaveTask = nil
        guard let held = presentationEditing.heldChanges, let store = draftStore else { return }
        let base = presentationEditing.lastSaved ?? held
        let steps = presentationEditing.editor?.changeCount(sinceDepth: presentationEditing.heldBaseDepth) ?? 1
        let count = DraftPolicy.displayedChangeCount(steps: steps, differsFromSaved: held != base)
        let baseFingerprint = presentationEditing.conflictBaseFingerprint ?? DraftStore.fingerprint(of: base)
        let write: @Sendable () -> Void = {
            let draft = EditingDraft(
                presentationID: held.id, baseFingerprint: baseFingerprint, savedAt: Date(),
                changeCount: count, presentation: held)
            do {
                try store.save(draft)
            } catch {
                OSLogSink().log(
                    .warning, UIText.s("Chưa ghi được bản nháp: %@", "\(error)"), category: "drafts", module: .lib)
            }
        }
        if waitUntilWritten {
            DraftDiskQueue.queue.sync(execute: write)
        } else {
            DraftDiskQueue.queue.async(execute: write)
        }
    }

    /// Mã các bộ có tệp nháp, đọc tên tệp ở hàng ghi nháp (sau mọi lần ghi, xoá đang chờ) để không chặn luồng chính.
    func presentationsWithDrafts() async -> Set<UUID> {
        guard let store = draftStore else { return [] }
        return await withCheckedContinuation { continuation in
            DraftDiskQueue.queue.async {
                continuation.resume(returning: store.draftIDs())
            }
        }
    }

    private func removeDraftFile(_ presentationID: UUID) {
        presentationEditing.draftSaveTask?.cancel()
        presentationEditing.draftSaveTask = nil
        guard let store = draftStore else { return }
        DraftDiskQueue.queue.async { store.remove(presentationID) }
    }

    /// Mở bài: đọc tệp nháp ở nền. Nháp khớp bản thư viện thì nạp lại thành bản giữ ("Chưa lên màn"); thư viện đã
    /// đổi từ ngoài thì để nguyên tệp và ghi nhật ký (giao diện xung đột ở PR dải nháp).
    private func checkForDraft(of presentation: Presentation) {
        guard let store = draftStore else { return }
        presentationEditing.draftCheckID = presentation.id
        DraftDiskQueue.queue.async { [weak self] in
            let status = store.status(for: presentation)
            Task { @MainActor [weak self] in
                self?.restoreDraft(status, for: presentation.id)
            }
        }
    }

    private func restoreDraft(_ status: DraftStatus, for presentationID: UUID) {
        guard presentationEditing.draftCheckID == presentationID else { return }
        presentationEditing.draftCheckID = nil
        guard let editor = presentationEditing.editor, editor.document.id == presentationID else { return }
        switch status {
        case .none:
            return
        case .conflicting(let draft):
            OSLogSink().log(
                .warning,
                UIText.s(
                    "Bài %@ có bản nháp lúc %@ nhưng thư viện đã đổi từ ngoài: giữ tệp nháp.", "\(presentationID)",
                    "\(draft.savedAt)"),
                category: "drafts", module: .lib)
            // E13: nạp nháp thành bản giữ có dải xung đột ("Lấy bản mới" / "Giữ bản nháp của tôi"), không để tệp nháp
            // nằm im không cách nào lấy lại (vd. áp Mẫu chữ từ màn Trực tiếp cho bài đang có nháp). Tệp nháp chỉ mất
            // khi bạn chọn; đổi bài, đóng thư viện hay thoát thì nháp được ghi lại, vẫn xung đột.
            guard !editor.canUndo, presentationEditing.heldChanges == nil else { return }
            presentationEditing.holdsLive = true
            presentationEditing.conflictBaseFingerprint = draft.baseFingerprint
            presentationEditing.heldBaseDepth = editor.undoDepth
            presentationEditing.heldChanges = draft.presentation
            presentationEditing.restoredAt = draft.savedAt
            presentationEditing.externalChange = true
            editor.apply({ $0 = draft.presentation }, actionName: String(localized: "Khôi phục bản nháp"))
            presentationEditing.lyricsRevision &+= 1
            keepSelectionValid()
        case .restorable(let draft):
            // Bạn đã sửa trước khi đọc xong thì không đè.
            guard !editor.canUndo, presentationEditing.heldChanges == nil else { return }
            // Bài đang lên màn: nạp lại thành bản giữ ("Chưa lên màn"), màn không đổi. Bài không lên màn: lưu luôn.
            if isOnAir(presentationID) {
                presentationEditing.holdsLive = true
                presentationEditing.restoredAt = draft.savedAt
            }
            editor.apply({ $0 = draft.presentation }, actionName: String(localized: "Khôi phục bản nháp"))
            presentationEditing.lyricsRevision &+= 1
            keepSelectionValid()
        }
    }

    /// Bật, tắt Live của trình soạn. Bật lại: lưu bản sửa đang giữ, màn đổi theo.
    func setEditorHoldsLive(_ holds: Bool) {
        flushLyrics()
        presentationEditing.holdsLive = holds
        if !holds { releaseHeldChanges() }
    }

    // MARK: - Dải nháp (T1.14 PR 3, mẫu `editor.html` Phuoc duyệt 2026-12-16)

    /// Bài đang soạn đang lên màn ở bất kỳ lớp nào.
    var editingIsOnAir: Bool {
        guard let id = editingPresentation?.id else { return false }
        return isOnAir(id)
    }

    /// Số thay đổi chưa lên màn, cho dải nháp.
    var heldChangeCount: Int {
        guard let held = presentationEditing.heldChanges else { return 0 }
        let steps = presentationEditing.editor?.changeCount(sinceDepth: presentationEditing.heldBaseDepth) ?? 1
        return DraftPolicy.displayedChangeCount(
            steps: steps, differsFromSaved: held != (presentationEditing.lastSaved ?? held))
    }

    /// "Áp dụng" (`⌘↩`): đưa bản giữ lên màn, Live vẫn tắt.
    func applyHeldChanges() {
        flushLyrics()
        releaseHeldChanges()
    }

    /// "Bỏ nháp": về đúng bản đang trên màn (bản thư viện), xoá tệp nháp.
    func discardHeldChanges() {
        flushLyrics()
        guard let held = presentationEditing.heldChanges, let stored = library?.presentations[held.id] else { return }
        presentationEditing.heldChanges = nil
        // E6: xoá luôn trạng thái xung đột: lần sửa kế không hiện lại dải "sửa ở nơi khác" giả.
        presentationEditing.externalChange = false
        presentationEditing.restoredAt = nil
        presentationEditing.conflictBaseFingerprint = nil
        removeDraftFile(held.id)
        attachEditor(stored)
        keepSelectionValid()
    }

    /// "Lấy bản mới" khi bài vừa được sửa ở nơi khác: bỏ bản giữ, mở bản thư viện.
    func takeExternalVersion() {
        discardHeldChanges()
    }

    /// "Giữ bản nháp của tôi": bản giữ sẽ thắng khi Áp dụng.
    func keepHeldDraft() {
        presentationEditing.externalChange = false
        // Bạn đã chọn bản nháp: từ giờ nháp tính trên bản thư viện hiện tại, lần mở sau không hỏi lại.
        presentationEditing.conflictBaseFingerprint = nil
        writeHeldDraft()
    }

    /// Lưu bản sửa đang giữ (nếu có) vào thư viện.
    func releaseHeldChanges() {
        guard let held = presentationEditing.heldChanges, let library else { return }
        presentationEditing.heldChanges = nil
        presentationEditing.restoredAt = nil
        presentationEditing.externalChange = false
        presentationEditing.conflictBaseFingerprint = nil
        removeDraftFile(held.id)
        library.save(held)
        presentationEditing.lastSaved = library.presentations[held.id]
        presentationEditing.savedAt = Date()
    }

    /// "Bài hát mới" (`⌘N`): lưu bài trống rồi mở, đưa con trỏ vào ô soạn lời.
    func createSong() {
        guard let library else { return }
        let song = Presentation.newSong(title: String(localized: "New song"))
        library.save(song)
        openEditor(song.id)
        presentationEditing.beginWriting(song.id)
    }

    /// "Bộ trình chiếu trống": một trang có ô tiêu đề.
    func createBlankPresentation() {
        guard let library else { return }
        let presentation = Presentation.newGeneric(title: String(localized: "Untitled presentation"))
        library.save(presentation)
        openEditor(presentation.id)
    }

    /// "Mới › Thông báo, Bài giảng, Trình bày" (T1.26): bộ Nội dung mang ngày Chúa Nhật sắp tới, mở và đưa con trỏ
    /// vào ô Soạn nhanh.
    func createContent(category: PresentationCategory) {
        guard let library else { return }
        let presentation = Presentation.newContent(category: category)
        library.save(presentation)
        openEditor(presentation.id)
        presentationEditing.beginWriting(presentation.id)
    }

    /// Thư viện đổi: bộ đang soạn bị sửa từ ngoài (đồng bộ, sửa tay) thì lấy bản mới, bị xoá thì đóng trình soạn.
    func syncEditingPresentation() {
        guard let editor = presentationEditing.editor else { return }
        guard let stored = library?.presentations[editor.document.id] else {
            openEditor(nil)
            return
        }
        if stored != presentationEditing.lastSaved {
            // Đang giữ bản sửa chưa lên màn: không thay bản đang soạn, kẻo bản giữ cũ ghi đè bản mới ở lần lưu sau
            // hoặc bản sửa của bạn mất. Bản giữ thắng khi lên màn; giao diện chọn bản ở PR dải nháp (T1.14 PR 3).
            if presentationEditing.heldChanges != nil {
                presentationEditing.lastSaved = stored
                presentationEditing.externalChange = true
                OSLogSink().log(
                    .warning,
                    UIText.s("Bài %@ đổi từ ngoài trong lúc giữ bản sửa chưa lên màn: giữ bản sửa.", "\(stored.id)"),
                    category: "drafts", module: .lib)
                return
            }
            attachEditor(stored)
            if let selected = presentationEditing.selectedSlideID, stored.location(ofSlide: selected) == nil {
                presentationEditing.selectedSlideID = stored.groups.first?.slides.first?.id
            }
        }
    }

    // MARK: - Sửa

    /// Áp một thay đổi thành một bước hoàn tác. Lời đang gõ dở được hợp nhất trước.
    func editPresentation(
        _ actionName: String, coalescingKey: String? = nil, _ change: (inout Presentation) -> Void
    ) {
        flushLyrics()
        presentationEditing.editor?.apply(change, actionName: actionName, coalescingKey: coalescingKey)
        presentationEditing.lyricsRevision &+= 1
        keepSelectionValid()
    }

    /// Sửa thông tin của bộ đang soạn không thuộc bản nháp (Chuyển thành Bài hát, Loại nội dung, Giữ lâu dài, Đổi tên
    /// ở kệ): lưu thư viện ngay, kể cả khi bài đang lên màn ở chế độ nháp hay đang có bản giữ; bản giữ nhận cùng thay
    /// đổi để lần Áp dụng sau không trả lại bản cũ. Trước đây thay đổi đi vào bản giữ nên kệ Thư viện không đổi, trông
    /// như bấm không ăn (Phuoc 2026-12-30: "Chuyển một cái slide nội dung qua bài hát chưa được").
    func editPresentationNow(_ actionName: String, _ change: (inout Presentation) -> Void) {
        flushLyrics()
        guard let editor = presentationEditing.editor else { return }
        if presentationEditing.heldChanges == nil {
            presentationEditing.savesNow = true
            defer { presentationEditing.savesNow = false }
            editor.apply(change, actionName: actionName)
        } else {
            if let library, var stored = library.presentations[editor.document.id] {
                let before = stored
                change(&stored)
                if stored != before {
                    library.save(stored)
                    presentationEditing.lastSaved = library.presentations[stored.id]
                }
            }
            editor.apply(change, actionName: actionName)
        }
        presentationEditing.lyricsRevision &+= 1
        keepSelectionValid()
    }

    func undoEditing() {
        // Đang sửa chữ tại chỗ trên khung vẽ: ⌘Z (phím tắt của nút Hoàn tác) hoàn tác chữ vừa gõ trong ô gõ.
        if let undo = EditorCanvasView.activeTextUndoManager {
            undo.undo()
            return
        }
        flushLyrics()
        presentationEditing.editor?.undo()
        presentationEditing.lyricsRevision &+= 1
        keepSelectionValid()
    }

    func redoEditing() {
        if let undo = EditorCanvasView.activeTextUndoManager {
            undo.redo()
            return
        }
        flushLyrics()
        presentationEditing.editor?.redo()
        presentationEditing.lyricsRevision &+= 1
        keepSelectionValid()
    }

    private func keepSelectionValid() {
        guard let presentation = editingPresentation else { return }
        if let selected = presentationEditing.selectedSlideID, presentation.location(ofSlide: selected) != nil {
            return
        }
        presentationEditing.selectedSlideID = presentation.groups.first?.slides.first?.id
    }

    // MARK: - Ô soạn lời

    /// Văn bản của ô soạn: lời bài hát (`LyricsText.render`) hoặc chữ ô Soạn nhanh của bộ Nội dung
    /// (`ContentText.render`, T1.26 mục 4.2b).
    var editingLyricsText: String {
        guard let presentation = editingPresentation else { return "" }
        return presentation.kind == .song ? LyricsText.render(presentation) : ContentText.render(presentation)
    }

    /// Bạn gõ trong ô soạn lời: dừng gõ 400 ms thì hợp nhất vào bộ trình chiếu.
    func lyricsDidChange(_ text: String) {
        presentationEditing.pendingLyrics = text
        presentationEditing.lyricsTask?.cancel()
        presentationEditing.lyricsTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.flushLyrics()
        }
    }

    /// Hợp nhất ngay văn bản lời đang chờ (một bước hoàn tác "Sửa lời").
    func flushLyrics() {
        presentationEditing.lyricsTask?.cancel()
        presentationEditing.lyricsTask = nil
        guard let text = presentationEditing.pendingLyrics, let editor = presentationEditing.editor else { return }
        presentationEditing.pendingLyrics = nil
        let current = editor.document
        if current.kind != .song {
            // Ô Soạn nhanh của bộ Nội dung: chữ không đổi thì không sinh bước hoàn tác.
            let merged = ContentText.merge(text, into: current)
            guard merged != current else { return }
            editor.apply({ $0 = merged }, actionName: String(localized: "Soạn nhanh"))
            keepSelectionValid()
            return
        }
        let maxLines = editingTheme?.lyrics.maxLinesPerSlide ?? LyricsText.defaultMaxLinesPerSlide
        let merged = LyricsMerge.merge(text: text, into: current, maxLinesPerSlide: maxLines)
        editor.apply({ $0 = merged }, actionName: String(localized: "Edit lyrics"))
        keepSelectionValid()
    }

    /// "Chia trang gọn" (Phuoc 20/12: đổi theo Trợ lý soạn): chia lại mỗi trang tối đa 2 dòng, song ngữ 2 dòng mỗi thứ
    /// tiếng, không quá số dòng của mẫu, bằng luật của Trợ lý soạn (TA.2): lời song ngữ đi cùng trang, ngắt dòng quá
    /// dài ở dấu câu. Bài không cần chia thì không sinh bước hoàn tác.
    func splitSlidesByTheme() {
        flushLyrics()
        guard let current = editingPresentation else { return }
        let maxLines = editingTheme?.lyrics.maxLinesPerSlide ?? LyricsText.defaultMaxLinesPerSlide
        let split = LyricsComposer.repaginateCompact(current, themeMaxLines: maxLines)
        guard split != current else { return }
        editPresentation(String(localized: "Split slides")) { presentation in
            presentation = split
        }
    }

    // MARK: - Lên màn

    /// "Lên màn" (`⌘↵`): đưa trang đang chọn của bộ đang soạn lên màn theo thứ tự hát đang dùng.
    func goLiveFromEditor() {
        flushLyrics()
        releaseHeldChanges()
        guard let presentation = editingPresentation else { return }
        let source = LiveSource.presentation(id: presentation.id, arrangementID: presentation.activeArrangementID)
        guard let sequence = sequence(for: source), !sequence.slides.isEmpty else { return }
        let index = presentationEditing.selectedSlideID.flatMap { sequence.index(ofSlide: $0) } ?? 0
        send(.selectItem(source))
        send(.goLive(source, slideIndex: index))
    }

    // MARK: - Nhập

    /// Loại tệp nhận khi nhập (`⌘I`, kéo thả): văn bản lời, OpenLyrics, PDF, ảnh, PowerPoint (TN.1), ChordPro (TN.2),
    /// ProPresenter 6 (TN.3).
    static let importableTypes: [UTType] =
        [.plainText, .text, .xml, .pdf, .image]
        + ["pptx", "ppsx", "potx"].compactMap { UTType(filenameExtension: $0) } + songFileTypes

    /// Đuôi bài hát của phần mềm khác mà `ImportRegistry` đọc được: ChordPro (TN.2), ProPresenter 6 (TN.3). Tệp
    /// SongSelect là `.txt` nên đã nằm trong `.plainText`.
    static let songFileTypes: [UTType] =
        (ChordProImporter.fileExtensions + ProPresenter6Importer.fileExtensions)
        .compactMap { UTType(filenameExtension: $0) }

    /// Nhập nhiều tệp: loạt ảnh thành một bộ mỗi ảnh một trang, PPTX lấy lời thành bài hát (TN.1), PDF qua
    /// `PDFImporter`, còn lại qua `ImportRegistry`. Bộ đầu tiên nhập được mở trong trình soạn; kết quả từng tệp hiện
    /// trong bảng báo cáo.
    func importIntoEditor(_ urls: [URL]) async {
        guard let library, !urls.isEmpty, !presentationEditing.isImporting else { return }
        presentationEditing.isImporting = true
        defer { presentationEditing.isImporting = false }
        var rows: [EditorImportReport.Row] = []
        var firstID: UUID?
        let batch = ImageBatch.collect(urls)
        let images = await createImagePresentation(batch, canvas: importCanvasSize)
        firstID = images.presentation?.id
        rows += images.rows
        let pptx = await importPPTX(batch.others.filter(PPTXReader.isPPTX), canvas: importCanvasSize)
        firstID = firstID ?? pptx.ids.first
        rows += pptx.rows
        let remaining = batch.others.filter { url in
            if PPTXReader.isPPTX(url) { return false }
            guard let kind = MediaKind(fileExtension: url.pathExtension), kind != .image else { return true }
            let message = String(localized: "Videos and audio go in the Media panel, not in a slide set.")
            rows.append(.init(filename: url.lastPathComponent, status: .failure, message: message))
            return false
        }
        let pdfs = remaining.filter { $0.pathExtension.lowercased() == "pdf" }
        let others = remaining.filter { $0.pathExtension.lowercased() != "pdf" }
        if !others.isEmpty {
            let report = await ImportRegistry.standard.importFiles(at: others)
            for file in report.files {
                switch file.result {
                case .success(let outcome):
                    for presentation in outcome.presentations {
                        library.save(presentation)
                        firstID = firstID ?? presentation.id
                    }
                    let warnings = outcome.warnings.map(\.description)
                    let titles = outcome.presentations.map(\.title).joined(separator: ", ")
                    rows.append(
                        EditorImportReport.Row(
                            filename: file.filename, status: warnings.isEmpty ? .success : .warning,
                            message: ([titles] + warnings).filter { !$0.isEmpty }.joined(separator: "\n")))
                case .failure(let error):
                    let row = EditorImportReport.Row(filename: file.filename, status: .failure, message: error.message)
                    rows.append(row)
                }
            }
        }
        let canvas = editingTheme?.canvasSize ?? content?.theme(nil).canvasSize ?? .fullHD
        let work = FileManager.default.temporaryDirectory
        for url in pdfs {
            do {
                let existing = Set(library.media.keys)
                let result = try await PDFImporter(canvasSize: canvas).importPDF(
                    at: url, workDirectory: work,
                    discardMedia: { await library.discardImportedPages($0, existing: existing) },
                    importMedia: { page in try await library.importMedia(from: page) })
                library.save(result.presentation)
                firstID = firstID ?? result.presentation.id
                let message = String(format: String(localized: "%lld pages"), result.presentation.slideCount)
                rows.append(EditorImportReport.Row(filename: url.lastPathComponent, status: .success, message: message))
            } catch {
                let message = (error as? PDFImportError)?.message ?? error.localizedDescription
                rows.append(EditorImportReport.Row(filename: url.lastPathComponent, status: .failure, message: message))
            }
        }
        if let firstID {
            openEditor(firstID)
        }
        guard !rows.isEmpty else { return }
        presentationEditing.importReport = EditorImportReport(rows: rows)
    }
}

/// Hàng ghi tệp nháp ở nền: ghi, xoá theo đúng thứ tự gọi, không chặn luồng chính.
enum DraftDiskQueue {
    static let queue = DispatchQueue(label: "app.trinhchieu.drafts", qos: .utility)
}
