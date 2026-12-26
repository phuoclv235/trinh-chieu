import CoreModel
import Foundation
import LibraryStore

/// Bảng bấm nhanh (TD.7 PR 2): ghim, gỡ, đổi tên, đổi lớp đích, sắp lại, bấm từ `⌘K`. Mọi thay đổi bảng bị chặn khi
/// đang Khoá (TD.2); bấm ô thì vẫn chạy.
extension AppEnvironment {
    /// Mọi ô của bảng khi mở rộng (tối đa ``QuickBoard/maxPinned``): ô ghim rồi ô tự lấp.
    var quickBoardAllSlots: [QuickBoardResolver.Slot] {
        quickBoardSlots(limit: QuickBoard.maxPinned)
    }

    func quickBoardSlots(limit: Int) -> [QuickBoardResolver.Slot] {
        guard let library, let content, let state = show?.state else { return [] }
        let plan = state.activePlanID.flatMap { library.plans[$0] }
        return QuickBoardResolver.slots(
            board: library.quickBoard, plan: plan, provider: content, state: state, limit: limit)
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
    func toggleQuickPin(_ target: QuickTarget) {
        guard let board = library?.quickBoard else { return }
        if let item = board.pinned.first(where: { QuickBoardEdit.sameTarget($0.target, target) }) {
            unpinQuickItem(item.id)
        } else if board.pinned.count >= QuickBoard.maxPinned {
            noteQuickBoardFull()
        } else {
            editQuickBoard { $0.append(QuickItem(target: target)) }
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

    func unpinQuickItem(_ id: UUID) {
        editQuickBoard { $0.removeAll { $0.id == id } }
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
        editQuickBoard { items in
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            items[index].title = trimmed.isEmpty ? nil : String(trimmed.prefix(80))
        }
    }

    /// Đổi lớp đích của ô media (Nền, Lớp phủ; ô âm thanh giữ lớp Âm thanh).
    func setQuickLayer(_ id: UUID, layer: QuickMediaLayer) {
        editQuickBoard { items in
            guard let index = items.firstIndex(where: { $0.id == id }),
                case .media(let media, let old) = items[index].target, old != .audio, layer != .audio
            else { return }
            items[index].target = .media(media, layer: layer)
        }
    }

    /// Dời ô ghim sang vị trí `index` (tính trên các ô ghim; quá cuối thì về cuối).
    func moveQuickItem(_ id: UUID, to index: Int) {
        editQuickBoard { items in items = QuickBoardEdit.moving(items, id: id, to: index) }
    }

    /// Thả lên ô thứ `index` của bảng: chuỗi `quick:<mã>` là một ô đang có (sắp lại); chuỗi khác là mã media kéo từ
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
        let layer: QuickMediaLayer = info.kind == .audio ? .audio : (info.role == .overlay ? .overlay : .background)
        return pinQuickTarget(.media(media, layer: layer), at: index)
    }

    /// Ghim một đích vào vị trí `index` (đã có thì dời tới đó). Bảng đầy: `false`.
    @discardableResult func pinQuickTarget(_ target: QuickTarget, at index: Int) -> Bool {
        guard canEditQuickBoard, let board = library?.quickBoard else { return false }
        if let existing = board.pinned.first(where: { QuickBoardEdit.sameTarget($0.target, target) }) {
            moveQuickItem(existing.id, to: index)
            return true
        }
        guard board.pinned.count < QuickBoard.maxPinned else {
            noteQuickBoardFull()
            return false
        }
        let item = QuickItem(target: target)
        editQuickBoard { items in
            items.insert(item, at: min(max(index, 0), items.count))
        }
        return true
    }

    /// Thao tác nhanh của thư viện theo tên, để ghim.
    var quickMacroChoices: [Macro] {
        (library?.macros.values).map { $0.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
            ?? []
    }

    // MARK: - Bảng lệnh

    /// "Bảng bấm nhanh: <tên ô>" cho `⌘K`, mỗi ô đang hiện một dòng; 9 ô đầu kèm phím.
    func paletteQuickBoardCommands() -> [PaletteCommand] {
        quickBoardAllSlots.filter(\.isAvailable).map { slot in
            let title = QuickBoardEdit.title(for: slot, environment: self)
            return PaletteCommand(
                id: .runQuickItem, title: UIText.s("Bảng bấm nhanh: %@", "\(title)"),
                keywords: ["bang bam nhanh", "quick board \(title)"],
                shortcut: keyLabel(.quickSlot(slot.index)),
                quickItemID: slot.item.id)
        }
    }

    /// Bấm ô theo mã ô (từ `⌘K`). Ô không còn hoặc mất đích: `false`.
    @discardableResult func runQuickItem(_ id: UUID) -> Bool {
        guard let slot = quickBoardAllSlots.first(where: { $0.item.id == id }) else { return false }
        return runQuickSlot(slot.index)
    }

    /// Sửa các ô ghim. Media vừa được ghim thì bỏ khỏi danh sách ẩn (ghim tay thắng ẩn).
    private func editQuickBoard(_ change: (inout [QuickItem]) -> Void) {
        editWholeQuickBoard { board in
            var pinned = board.pinned
            change(&pinned)
            board.setPinned(pinned)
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

    /// Dời ô `id` tới vị trí `index` (kẹp vào danh sách). Không có ô đó: giữ nguyên.
    static func moving(_ items: [QuickItem], id: UUID, to index: Int) -> [QuickItem] {
        guard let from = items.firstIndex(where: { $0.id == id }) else { return items }
        var result = items
        let item = result.remove(at: from)
        result.insert(item, at: min(max(index, 0), result.count))
        return result
    }

    /// "Mở rộng · 18 ô" / "Thu gọn về một hàng".
    static func expandTitle(expanded: Bool, count: Int) -> String {
        expanded ? String(localized: "Thu gọn về một hàng") : UIText.s("Mở rộng · %@ ô", "\(count)")
    }

    /// Chia các ô thành hàng chín ô.
    static func rows<T>(_ items: [T], size: Int = QuickBoardResolver.rowSize) -> [[T]] {
        guard size > 0 else { return [items] }
        return stride(from: 0, to: items.count, by: size).map { Array(items[$0..<min($0 + size, items.count)]) }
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
