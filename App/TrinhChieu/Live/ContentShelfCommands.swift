import CoreModel
import Foundation
import LibraryStore
import os

private let shelfLog = Logger(.lib, "ContentShelf")

/// Thao tác trên dòng của kệ Nội dung (T1.26 mục 4.3): đổi loại, Giữ lâu dài, Chuyển thành Bài hát, Nhân bản cho tuần
/// này, Đổi tên, Dọn nội dung cũ. Bộ đang mở trong trình soạn thì sửa qua trình soạn (một bước hoàn tác, theo luật bản
/// nháp); bộ khác thì lưu thẳng vào thư viện.
extension AppEnvironment {
    /// Sửa thông tin bộ `id` trong thư viện (loại, Giữ lâu dài, Chuyển thành Bài hát, tên): lưu thư viện ngay, kể cả
    /// khi bộ đang lên màn ở chế độ nháp. Bộ đang mở trong trình soạn thì thêm một bước hoàn tác ở đó và bản giữ (nếu
    /// có) nhận cùng thay đổi; bộ khác có tệp nháp thì tệp nháp cũng nhận, để mở lại không trả về bản cũ.
    func editLibraryPresentation(_ id: UUID, actionName: String, _ change: @escaping (inout Presentation) -> Void) {
        if presentationEditing.editor?.document.id == id {
            editPresentationNow(actionName, change)
            return
        }
        guard let library, library.presentations[id] != nil else { return }
        let drafts = DraftStore(libraryURL: library.root, log: OSLogSink())
        do {
            try library.applySlideEdit(presentationID: id, route: .saveToLibrary, drafts: drafts) { presentation in
                let before = presentation
                change(&presentation)
                return presentation != before
            }
        } catch {
            if error != .unchanged {
                shelfLog.error("Không sửa được bộ trong thư viện: \(String(describing: error), privacy: .public)")
            }
        }
    }

    func setContentCategory(_ id: UUID, _ category: PresentationCategory?) {
        editLibraryPresentation(id, actionName: String(localized: "Đổi loại nội dung")) { $0.setCategory(category) }
    }

    func setContentPinned(_ id: UUID, _ pinned: Bool) {
        editLibraryPresentation(
            id, actionName: pinned ? String(localized: "Giữ lâu dài") : String(localized: "Thôi giữ lâu dài")
        ) { presentation in
            guard presentation.kind == .generic else { return }
            presentation.pinned = pinned
        }
    }

    func convertContentToSong(_ id: UUID) {
        editLibraryPresentation(id, actionName: String(localized: "Chuyển thành Bài hát")) { $0.convertToSong() }
    }

    func renameLibraryPresentation(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        editLibraryPresentation(id, actionName: String(localized: "Đổi tên")) { $0.title = trimmed }
    }

    /// "Nhân bản cho tuần này": bản sao tên mang ngày Chúa Nhật sắp tới. Trả mã bộ mới.
    @discardableResult func duplicateContentForThisWeek(_ id: UUID) -> UUID? {
        guard let library, let source = library.presentations[id] else { return nil }
        let copy = source.duplicatedForThisWeek()
        library.save(copy)
        return copy.id
    }

    /// "Dọn…": đưa các bộ cũ vào thùng rác một lần (một `⌘Z` lấy lại tất cả). Bộ đang lên màn được bỏ qua.
    /// Trả số bộ đã dọn.
    @discardableResult func trashPresentations(_ ids: [UUID]) -> Int {
        guard let library else { return 0 }
        let removable = ids.filter { canTrashPresentation($0) }
        guard !removable.isEmpty else { return 0 }
        if let open = presentationEditing.editor?.document.id, removable.contains(open) {
            flushLyrics()
            releaseHeldChanges()
            presentationEditing.reset()
        }
        if let editing = editingPresentationID, removable.contains(editing) {
            editingPresentationID = nil
        }
        do {
            presentationUndo = try library.moveToTrash(removable)
            templateUndo = nil
            planUndo = nil
            playlistUndo = nil
            mediaRoleUndo = nil
            return removable.count
        } catch {
            shelfLog.error("Không dọn được nội dung cũ: \(String(describing: error), privacy: .public)")
            return 0
        }
    }
}
