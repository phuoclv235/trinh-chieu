import CoreModel
import Foundation
import LibraryStore

/// Bảng bấm nhanh (TD.7 PR 2): ghim, gỡ, đổi tên, đổi lớp đích, sắp lại, bấm từ `⌘K`. Mọi thay đổi bảng bị chặn khi
/// đang Khoá (TD.2); bấm ô thì vẫn chạy.
extension AppEnvironment {
    /// Mọi ô của cả 4 trang (tối đa ``QuickBoard/slotCount``), xếp theo vị trí.
    var quickBoardAllSlots: [QuickBoardResolver.Slot] {
        quickBoardSlots(limit: QuickBoard.maxPinned)
    }

    func quickBoardSlots(limit: Int) -> [QuickBoardResolver.Slot] {
        guard let library, let content, let state = show?.state else { return [] }
        let plan = state.activePlanID.flatMap { library.plans[$0] }
        return QuickBoardResolver.slots(
            board: library.quickBoard, plan: plan, provider: content, state: state, limit: limit, run: quickRun)
    }

    /// Bảng sửa được (thư viện đã mở, không Khoá).
    var canEditQuickBoard: Bool {
        library != nil && show?.state.isLocked != true
    }

    /// Đích đã có ô ghim. Ô media so theo media, không theo lớp.
    func isQuickPinned(_ target: QuickTarget) -> Bool {
        library?.quickBoard.pinned.contains { QuickBoardEdit.sameTarget($0.target, target) } ?? false
    }

    /// Ghim nếu chưa có, gỡ nếu đã có.
    func toggleQuickPin(_ target: QuickTarget, kind: QuickKind? = nil) {
        guard let board = library?.quickBoard else { return }
        if let item = board.pinned.first(where: { QuickBoardEdit.sameTarget($0.target, target) }) {
            unpinQuickItem(item.id)
        } else if let position = board.firstFreePosition(preferringPage: quickBoardPage) {
            // Ô mới vào cuối trang đang mở; trang đầy thì sang trang còn chỗ kế tiếp.
            editQuickBoard { _ = $0.place(QuickItem(target: target, kind: kind), at: position) }
        } else {
            noteQuickBoardFull()
        }
    }

    /// Ghim hoặc gỡ một trang của lưới (TD.7: ô trang chiếu). Trang không thuộc bộ trình chiếu nào: không làm gì.
    func toggleSlidePin(_ entry: SequencedSlide) {
        guard let document = entry.presentationID else { return }
        toggleQuickPin(.slide(document: document, slideID: entry.slide.id))
    }

    /// G26: bảng đã đủ ô thì nói rõ ở màn Trực tiếp, không lặng lẽ bỏ qua lần ghim.
    private func noteQuickBoardFull() {
        slideAttachNotice = SlideAttachNotice(
            text: UIText.s("Bảng bấm nhanh đã đủ %@ ô. Gỡ bớt một ô rồi ghim lại.", "\(QuickBoard.maxPinned)"),
            canUndo: false)
    }

    /// Gỡ ô: các ô sau của trang dồn lên (không có ô trống ở giữa).
    func unpinQuickItem(_ id: UUID) {
        editQuickBoard { board in _ = board.setPinned(board.pinned.filter { $0.id != id }) }
    }

    /// Ô tự lấp từ chương trình (Phuoc 2026-12-20 "cho phép bỏ ghim"): ẩn media này khỏi phần tự lấp. Media vẫn ở
    /// chương trình và khung Media; "Hiện lại ô đã ẩn" trả lại.
    func hideQuickAutoMedia(_ id: MediaID) {
        editWholeQuickBoard { board in board.setHiddenMedia(board.hiddenMedia + [id]) }
    }

    /// Số media đang ẩn khỏi phần tự lấp.
    var quickHiddenCount: Int {
        library?.quickBoard.hiddenMedia.count ?? 0
    }

    /// Bỏ hết các media đã ẩn: chúng lại tự lấp ô trống như cũ.
    func showHiddenQuickMedia() {
        editWholeQuickBoard { $0.setHiddenMedia([]) }
    }

    /// Đổi tên ô; chuỗi rỗng trở về tên của đích.
    func renameQuickItem(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        editQuickBoard { board in
            _ = board.update(id) { $0.title = trimmed.isEmpty ? nil : String(trimmed.prefix(80)) }
        }
    }

    /// Đổi lớp đích của ô media (Nền, Lớp phủ; ô âm thanh giữ lớp Âm thanh).
    func setQuickLayer(_ id: UUID, layer: QuickMediaLayer) {
        editQuickBoard { board in
            _ = board.update(id) { item in
                guard case .media(let media, let old) = item.target, old != .audio, layer != .audio else { return }
                item.target = .media(media, layer: layer)
            }
        }
    }

    /// Đổi hình ô (màu, biểu tượng, ảnh riêng; mẫu `design/quick-board-pages.html`). Hình rỗng: về hình của đích.
    func setQuickAppearance(_ id: UUID, _ appearance: QuickAppearance?) {
        editQuickBoard { board in
            _ = board.update(id) { $0.appearance = appearance?.isEmpty == false ? appearance : nil }
        }
    }

    /// Khi phát hết riêng của ô video (`nil`: theo media). Chỉ cho lần phát do ô mở, cài đặt của media không đổi.
    func setQuickEndAction(_ id: UUID, _ action: EndAction?) {
        editQuickBoard { board in
            _ = board.update(id) { $0.endAction = action }
        }
    }

    /// Bấm lần nữa khi đích của ô đang lên. Trùng mặc định của loại ô thì không lưu (ô cũ và ô mới chạy như nhau).
    func setQuickRepress(_ id: UUID, _ repress: QuickRepress) {
        editQuickBoard { board in
            _ = board.update(id) { item in
                item.repress = repress == QuickRepress.default(for: item.target, kind: item.kind) ? nil : repress
            }
        }
    }

    /// Loại ô: Lối tắt hay Gói (Phuoc 2027-01-02). Đổi loại thì Bấm lần nữa về mặc định của loại mới.
    func setQuickKind(_ id: UUID, _ kind: QuickKind) {
        editQuickBoard { board in
            _ = board.update(id) { item in
                guard (item.kind ?? .shortcut) != kind else { return }
                item.kind = kind == .shortcut ? nil : kind
                item.repress = nil
            }
        }
    }

    /// Bật, tắt tự lấp ô trống của trang 1 bằng media của chương trình.
    func setQuickAutoFill(_ on: Bool) {
        editWholeQuickBoard { $0.autoFill = on }
    }

    /// Dời ô ghim tới vị trí tuyệt đối `position` (kéo thả, menu): các ô dồn lại, không chừa ô trống.
    func moveQuickItem(_ id: UUID, to position: Int) {
        guard library?.quickBoard.pinned.contains(where: { $0.id == id }) == true else { return }
        var refused = false
        editQuickBoard { board in refused = !board.move(id, to: position) }
        if refused { noteQuickPageFull() }
    }

    /// Thả lên vị trí tuyệt đối `index` của bảng: chuỗi `quick:<mã>` là một ô đang có (sắp lại); chuỗi khác là mã media kéo từ
    /// lưới media (ô ghim sẵn thì dời, chưa có thì ghim vào chỗ đó, lớp Nền hoặc Âm thanh theo loại tệp).
    @discardableResult func dropOnQuickBoard(_ value: String, at index: Int) -> Bool {
        guard canEditQuickBoard, let library else { return false }
        if let id = QuickBoardEdit.itemID(fromDragValue: value) {
            guard library.quickBoard.pinned.contains(where: { $0.id == id }) else { return false }
            moveQuickItem(id, to: index)
            return true
        }
        // Thẻ Nguồn vào kéo xuống (T1.27): ô lên lớp Zoom; đổi lớp ở menu chuột phải thẻ.
        if value.hasPrefix(CaptureSourceCard.dragPrefix) {
            let id = InputSourceID(String(value.dropFirst(CaptureSourceCard.dragPrefix.count)))
            guard captureSources.list[id] != nil else { return false }
            return pinQuickTarget(.input(id, layer: .zoom), at: index)
        }
        // Dòng thư viện kéo xuống (bài hát, bộ trình chiếu, media).
        if let row = LibraryDrag.row(from: value, environment: self) {
            switch row.source {
            case .presentation(let id, _)?:
                return pinQuickTarget(.document(id), at: index)
            case .media(let id)?:
                return dropOnQuickBoard(id.rawValue, at: index)
            default:
                return false
            }
        }
        let media = MediaID(value)
        guard let info = library.media[media] else { return false }
        return pinQuickTarget(quickMediaTarget(info), at: index)
    }

    /// Ghim một đích vào vị trí tuyệt đối `index` (đã có thì dời tới đó). Trang đó đầy thì vào trang còn chỗ kế tiếp;
    /// bảng đầy: `false`.
    @discardableResult func pinQuickTarget(_ target: QuickTarget, at index: Int, kind: QuickKind? = nil) -> Bool {
        guard canEditQuickBoard, let board = library?.quickBoard else { return false }
        if let existing = board.pinned.first(where: { QuickBoardEdit.sameTarget($0.target, target) }) {
            moveQuickItem(existing.id, to: index)
            return true
        }
        let page = QuickBoard.page(of: index) ?? quickBoardPage
        let position =
            board.items(onPage: page).count < QuickBoard.pageSize
            ? index : board.firstFreePosition(preferringPage: page)
        guard let position else {
            noteQuickBoardFull()
            return false
        }
        editQuickBoard { _ = $0.place(QuickItem(target: target, kind: kind), at: position) }
        return true
    }

    /// Trang đích đã đủ 9 ô khi kéo ô sang.
    private func noteQuickPageFull() {
        slideAttachNotice = SlideAttachNotice(
            text: String(localized: "Trang này đã đủ 9 ô. Gỡ bớt một ô rồi kéo lại."), canUndo: false)
    }

    /// Đổi nội dung của ô, giữ tên đặt riêng, hình, vị trí và phím tắt. Nội dung đã có ô khác: không đổi.
    @discardableResult func replaceQuickTarget(_ id: UUID, with target: QuickTarget) -> Bool {
        guard canEditQuickBoard, let board = library?.quickBoard else { return false }
        if board.pinned.contains(where: { $0.id != id && QuickBoardEdit.sameTarget($0.target, target) }) {
            return false
        }
        editQuickBoard { _ = $0.update(id) { $0.target = target } }
        return true
    }

    /// Thao tác nhanh của thư viện theo tên, để ghim.
    var quickMacroChoices: [Macro] {
        (library?.macros.values).map { $0.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
            ?? []
    }

    // MARK: - Bảng lệnh

    /// "Bảng bấm nhanh: <tên ô>" cho `⌘K`, mỗi ô của cả 4 trang một dòng; ô của trang đang mở kèm phím.
    func paletteQuickBoardCommands() -> [PaletteCommand] {
        quickBoardAllSlots.filter(\.isAvailable).map { slot in
            let title = QuickBoardEdit.title(for: slot, environment: self)
            return PaletteCommand(
                id: .runQuickItem, title: UIText.s("Bảng bấm nhanh: %@", "\(title)"),
                keywords: ["bang bam nhanh", "quick board \(title)"],
                shortcut: QuickBoard.page(of: slot.index) == quickBoardPage
                    ? keyLabel(.quickSlot(slot.index % QuickBoard.pageSize)) : nil,
                quickItemID: slot.item.id)
        }
    }

    /// "Sửa ô ⌃n: <tên>" cho `⌘K`, mỗi ô ghim của trang đang mở một dòng.
    func paletteQuickEditCommands() -> [PaletteCommand] {
        guard canEditQuickBoard else { return [] }
        return quickBoardAllSlots.filter { $0.isPinned && QuickBoard.page(of: $0.index) == quickBoardPage }.map {
            slot in
            let title = QuickBoardEdit.title(for: slot, environment: self)
            let key = "\(slot.index % QuickBoard.pageSize + 1)"
            return PaletteCommand(
                id: .editQuickItem, title: UIText.s("Sửa ô ⌃%@: %@", key, "\(title)"),
                keywords: ["sua o", "edit cell", "bang bam nhanh", "quick board \(title)"], quickItemID: slot.item.id)
        }
    }

    /// Mở bảng Sửa ô của ô `id` (từ `⌘K`): đưa bảng về trang của ô rồi mở sau khi Bảng lệnh đóng.
    @discardableResult func openQuickCellEditor(_ id: UUID) -> Bool {
        guard let slot = quickBoardAllSlots.first(where: { $0.item.id == id && $0.isPinned }),
            let page = QuickBoard.page(of: slot.index)
        else { return false }
        quickBoardPage = page
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.editingQuickItemID = id
        }
        return true
    }

    /// Bấm ô theo mã ô (từ `⌘K`). Ô không còn hoặc mất đích: `false`.
    @discardableResult func runQuickItem(_ id: UUID) -> Bool {
        guard let slot = quickBoardAllSlots.first(where: { $0.item.id == id }) else { return false }
        return runQuickPosition(slot.index)
    }

    /// Sửa các ô ghim (qua ``QuickBoard/place(_:at:)``, ``QuickBoard/move(_:to:)``, ``QuickBoard/update(_:_:)``:
    /// trang luôn dồn về đầu). Media vừa được ghim thì bỏ khỏi danh sách ẩn (ghim tay thắng ẩn).
    private func editQuickBoard(_ change: (inout QuickBoard) -> Void) {
        editWholeQuickBoard { board in
            change(&board)
            let pinnedMedia = Set(
                board.pinned.compactMap { item -> MediaID? in
                    if case .media(let media, _) = item.target { return media }
                    return nil
                })
            if board.hiddenMedia.contains(where: pinnedMedia.contains) {
                board.setHiddenMedia(board.hiddenMedia.filter { !pinnedMedia.contains($0) })
            }
        }
    }

    private func editWholeQuickBoard(_ change: (inout QuickBoard) -> Void) {
        guard canEditQuickBoard, let library else { return }
        var board = library.quickBoard
        change(&board)
        library.save(board)
    }
}

/// Phần thuần của việc sửa Bảng bấm nhanh (test được không cần thư viện).
enum QuickBoardEdit {
    static let dragPrefix = "quick:"

    /// Chuỗi kéo của một ô không phải media.
    static func dragValue(for id: UUID) -> String {
        dragPrefix + id.uuidString
    }

    static func itemID(fromDragValue value: String) -> UUID? {
        guard value.hasPrefix(dragPrefix) else { return nil }
        return UUID(uuidString: String(value.dropFirst(dragPrefix.count)))
    }

    /// Cùng đích: media so theo media (mọi lớp), đích khác so đúng.
    static func sameTarget(_ lhs: QuickTarget, _ rhs: QuickTarget) -> Bool {
        if case .media(let left, _) = lhs, case .media(let right, _) = rhs {
            return left == right
        }
        return lhs == rhs
    }

    /// Vị trí tuyệt đối của phím `⌃(keyIndex + 1)` khi đang mở trang `page`. Số từ 9 trở lên đã là vị trí tuyệt đối
    /// (gán phím cũ, `⌘K`) nên giữ nguyên.
    static func position(forKeyIndex keyIndex: Int, page: Int) -> Int {
        guard (0..<QuickBoard.pageSize).contains(keyIndex) else { return keyIndex }
        let clamped = min(max(page, 0), QuickBoard.pageCount - 1)
        return clamped * QuickBoard.pageSize + keyIndex
    }

    /// Tên của ô: tên đặt riêng, không có thì tên của đích.
    @MainActor static func title(for slot: QuickBoardResolver.Slot, environment: AppEnvironment) -> String {
        if let title = slot.item.title, !title.isEmpty {
            return title
        }
        switch slot.item.target {
        case .media(let id, _):
            return environment.library?.media[id]?.originalName ?? String(localized: "Tệp đã mất")
        case .slide(let document, let slideID):
            guard let presentation = environment.library?.presentations[document] else {
                return String(localized: "Đích đã xoá")
            }
            let slides = environment.sequence(for: .presentation(id: document, arrangementID: nil))?.slides ?? []
            guard let index = slides.firstIndex(where: { $0.slide.id == slideID }) else { return presentation.title }
            return "\(presentation.title) · trang \(index + 1)"
        case .document(let document):
            return environment.library?.presentations[document]?.title ?? String(localized: "Đích đã xoá")
        case .macro(let id):
            return environment.content?.macro(id)?.name ?? String(localized: "Đích đã xoá")
        case .ledCountdown(let timerSlot):
            return UIText.s("Đếm ngược LED · Đồng hồ %@", "\(timerSlot)")
        case .zoomRibbon:
            return String(localized: "Dải Zoom dưới LED")
        case .input(let id, let layer):
            let name = environment.captureSources.list[id]?.name ?? String(localized: "Nguồn đã gỡ")
            switch layer {
            case .zoom: return UIText.s("%@ · lớp Zoom", "\(name)")
            case .background: return UIText.s("%@ · Nền", "\(name)")
            case .overlay: return UIText.s("%@ · Lớp phủ", "\(name)")
            }
        }
    }

    /// Loại ô hiện ở góc ("Trang", "Bài", "Thao tác"); ô media: `nil`.
    static func kindLabel(_ target: QuickTarget) -> String? {
        switch target {
        case .media: return nil
        case .slide: return "Trang"
        case .document: return String(localized: "Bài")
        case .macro: return String(localized: "Thao tác")
        case .ledCountdown: return String(localized: "Đồng hồ")
        case .zoomRibbon: return "Zoom"
        case .input: return String(localized: "Nguồn vào")
        }
    }
}
