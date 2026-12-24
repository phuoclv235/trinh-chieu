import CoreModel
import Foundation
import LibraryStore
import os

private let trashLog = Logger(.lib, "PresentationTrash")

/// Xoá bài hát, bộ trình chiếu khỏi thư viện (T1.15 PR 2 mục 2): menu chuột phải ở thư viện, `⌘Z` ngay sau đó lấy lại.
/// Bài đang lên màn thì không xoá được. Bài đang mở trong trình soạn: lưu hết phần đang gõ, bản đang giữ trước khi xoá,
/// nên Hoàn tác trả lại đúng bản mới nhất, không mất gì.
extension AppEnvironment {
    /// Bài có xoá được lúc này không (không lên màn ở lớp nào).
    func canTrashPresentation(_ id: UUID) -> Bool {
        guard let library, library.presentations[id] != nil else { return false }
        guard let show, let content else { return true }
        return !show.state.presentationsOnAir(provider: content).contains(id)
    }

    func trashPresentation(_ id: UUID) {
        guard let library, canTrashPresentation(id) else { return }
        if presentationEditing.editor?.document.id == id {
            flushLyrics()
            releaseHeldChanges()
            presentationEditing.reset()
        }
        if editingPresentationID == id {
            editingPresentationID = nil
        }
        do {
            presentationUndo = try library.moveToTrash([id])
            templateUndo = nil
            planUndo = nil
            playlistUndo = nil
            mediaRoleUndo = nil
        } catch {
            trashLog.error(UIText.s("Không xoá được bài: %@", "\(String(describing: error), privacy: .public)"))
        }
    }

    /// `⌘Z` ngay sau khi xoá bài. Không có gì để hoàn tác thì `false`.
    func undoPresentationDelete() -> Bool {
        guard let library, let ticket = presentationUndo else { return false }
        presentationUndo = nil
        do {
            try library.restore(ticket)
            return true
        } catch {
            trashLog.error(UIText.s("Không khôi phục được bài: %@", "\(String(describing: error), privacy: .public)"))
            return false
        }
    }
}
