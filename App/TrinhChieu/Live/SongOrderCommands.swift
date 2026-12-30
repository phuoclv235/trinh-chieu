import CoreModel
import Foundation
import LibraryStore

/// Thứ tự hát sửa ngay ở dải chip đầu lưới Trực tiếp và công tắc "Chiếu theo thứ tự" (Phuoc 2026-12-30, mẫu
/// `design/song-order-chips.html`). Lưới mặc định là trang gốc, mỗi đoạn một lần; bật công tắc thì nhân bản đoạn theo
/// thứ tự hát. Thứ tự lưu trong bài hát (dùng lại ở mọi chương trình); mục chương trình nhớ thứ tự đã chọn và công
/// tắc. Xem bài từ Thư viện: công tắc chỉ đổi cách xem (mã thứ tự trong nguồn), không lưu.
extension AppEnvironment {
    /// Bài và thứ tự hát mà dải chip của `source` hiện và sửa.
    struct SongOrderTarget: Equatable {
        var presentationID: UUID
        /// Thứ tự hát đang dùng (đã tra về thứ tự còn trong bài); `nil` khi bài chưa có thứ tự nào.
        var arrangementID: UUID?
        /// Đang chiếu theo thứ tự (lưới nhân bản đoạn).
        var follows: Bool
    }

    func songOrderTarget(for source: LiveSource) -> SongOrderTarget? {
        guard let presentationID = presentationID(for: source),
            let presentation = library?.presentations[presentationID]
        else { return nil }
        switch source {
        case .presentation(_, let arrangementID):
            let follows = arrangementID != nil && arrangementID != Arrangement.originalOrderID
            return SongOrderTarget(
                presentationID: presentationID, arrangementID: presentation.resolvedArrangementID(arrangementID),
                follows: follows)
        case .planItem(let planID, let itemID):
            guard case .presentation(let entry)? = library?.plans[planID]?.items.first(where: { $0.id == itemID })
            else { return nil }
            return SongOrderTarget(
                presentationID: presentationID, arrangementID: presentation.resolvedArrangementID(entry.arrangementID),
                follows: entry.followsArrangement(in: presentation))
        case .scripture, .media:
            return nil
        }
    }

    /// Sửa thứ tự hát của nguồn qua đường sửa bài từ Trực tiếp (luật bản nháp, `⌘Z`, Khoá). `edit` nhận bài và mã
    /// thứ tự đang dùng.
    @discardableResult
    func editSongOrder(
        _ source: LiveSource, actionName: String, notice: String, _ edit: @escaping (inout Presentation, UUID?) -> Void
    ) -> Bool {
        guard let target = songOrderTarget(for: source),
            let presentation = library?.presentations[target.presentationID],
            let firstSlide = presentation.groups.first(where: { !$0.slides.isEmpty })?.slides.first?.id
        else { return false }
        let attach = SlideAttachTarget(presentationID: target.presentationID, slideID: firstSlide, label: "")
        let arrangementID = target.arrangementID
        // Bản nháp: để câu báo chung của đường sửa từ Trực tiếp nói (mở Soạn thảo để Áp dụng).
        let message: (SlideEditOutcome) -> String? = { $0.destination == .library ? notice : nil }
        return editPresentationFromLive(
            attach, actionName: actionName, verb: String(localized: "sửa thứ tự hát"), changesScreen: false,
            notice: message
        ) { draft in
            let before = draft
            edit(&draft, arrangementID)
            return draft != before
        }
    }

    // MARK: - Thao tác trên chip

    func moveSongOrderChip(_ source: LiveSource, from: Int, to: Int) {
        editSongOrder(
            source, actionName: String(localized: "Reorder arrangement"),
            notice: String(localized: "Đã đổi chỗ đoạn trong thứ tự hát")
        ) {
            $0.moveInActiveArrangement(from: from, to: to, in: $1)
        }
    }

    func duplicateSongOrderChip(_ source: LiveSource, at position: Int) {
        editSongOrder(
            source, actionName: String(localized: "Nhân đôi đoạn"), notice: String(localized: "Đã nhân đôi đoạn")
        ) {
            $0.duplicateInArrangement(at: position, in: $1)
        }
    }

    func removeSongOrderChip(_ source: LiveSource, at position: Int) {
        editSongOrder(
            source, actionName: String(localized: "Remove from arrangement"),
            notice: String(localized: "Đã bỏ đoạn khỏi thứ tự hát")
        ) {
            $0.removeFromActiveArrangement(at: position, in: $1)
        }
    }

    /// Thêm đoạn `groupID` vào vị trí `position` (`nil`: cuối).
    func addSongOrderChip(_ source: LiveSource, groupID: UUID, at position: Int? = nil) {
        editSongOrder(
            source, actionName: String(localized: "Add to arrangement"),
            notice: String(localized: "Đã thêm đoạn vào thứ tự hát")
        ) {
            $0.appendToActiveArrangement(groupID, in: $1, at: position)
        }
    }

    func resetSongOrder(_ source: LiveSource) {
        editSongOrder(
            source, actionName: String(localized: "Về thứ tự gốc"),
            notice: String(localized: "Đã đưa thứ tự hát về thứ tự gốc")
        ) {
            $0.resetArrangementToOriginal($1)
        }
    }

    // MARK: - Lưu nhiều thứ tự

    /// "Lưu thành thứ tự mới…": chép thứ tự đang dùng thành thứ tự mới tên `name` rồi cho nguồn dùng nó.
    func saveSongOrderAsNew(_ source: LiveSource, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let target = songOrderTarget(for: source) else { return }
        let newID = UUID()
        let saved = editSongOrder(
            source, actionName: String(localized: "New arrangement"), notice: UIText.s("Đã lưu thứ tự “%@”", trimmed)
        ) { presentation, current in
            presentation.addArrangement(name: trimmed, copying: current)
            if let index = presentation.arrangements.indices.last {
                presentation.arrangements[index].id = newID
                presentation.activeArrangementID = newID
            }
        }
        guard saved,
            library?.presentations[target.presentationID]?.arrangements.contains(where: { $0.id == newID })
                == true
        else { return }
        chooseSongOrder(newID, for: source, keepingSwitch: target.follows)
    }

    func renameSongOrder(_ source: LiveSource, to name: String) {
        editSongOrder(
            source, actionName: String(localized: "Rename arrangement"),
            notice: String(localized: "Đã đổi tên thứ tự hát")
        ) {
            guard let id = $1 else { return }
            $0.renameArrangement(id, to: name)
        }
    }

    /// Xoá thứ tự đang dùng (còn ít nhất một thứ tự khác). Nguồn chuyển sang thứ tự đầu còn lại.
    func deleteSongOrder(_ source: LiveSource) {
        guard let target = songOrderTarget(for: source), let id = target.arrangementID,
            (library?.presentations[target.presentationID]?.arrangements.count ?? 0) > 1
        else { return }
        let deleted = editSongOrder(
            source, actionName: String(localized: "Delete arrangement"), notice: String(localized: "Đã xoá thứ tự hát")
        ) { presentation, _ in
            presentation.deleteArrangement(id)
        }
        if deleted, let next = library?.presentations[target.presentationID]?.resolvedArrangementID(nil) {
            chooseSongOrder(next, for: source, keepingSwitch: target.follows)
        }
    }

    /// Chọn thứ tự đã lưu cho nguồn. Mục chương trình: giữ công tắc như cũ. Thư viện: chọn thứ tự là xem theo thứ tự
    /// đó (bật), trừ khi `keepingSwitch` là `false`.
    func chooseSongOrder(_ arrangementID: UUID, for source: LiveSource, keepingSwitch: Bool = true) {
        switch source {
        case .presentation(let id, _):
            send(.selectItem(.presentation(id: id, arrangementID: keepingSwitch ? arrangementID : nil)))
        case .planItem(_, let itemID):
            setArrangement(arrangementID, forPlanItem: itemID)
        case .scripture, .media:
            break
        }
    }

    // MARK: - Chiếu theo thứ tự

    /// Bật tắt "Chiếu theo thứ tự" cho nguồn. Đang chiếu: lõi dời trang đang chiếu về lần hát gần chỗ cũ, LED giữ
    /// nguyên trang (``SlideSequence/index(of:)``).
    func setFollowsSongOrder(_ follows: Bool, for source: LiveSource) {
        guard let target = songOrderTarget(for: source), target.follows != follows else { return }
        switch source {
        case .presentation(let id, _):
            send(.selectItem(.presentation(id: id, arrangementID: follows ? target.arrangementID : nil)))
        case .planItem(_, let itemID):
            guard allowsPlanEdit(GuardedEdit.editPlanItem) else { return }
            editPlan(follows ? String(localized: "Bật chiếu theo thứ tự") : String(localized: "Tắt chiếu theo thứ tự"))
            {
                plan in
                guard let index = plan.items.firstIndex(where: { $0.id == itemID }),
                    case .presentation(var entry) = plan.items[index]
                else { return }
                entry.followsArrangement = follows
                if follows, entry.arrangementID == nil {
                    entry.arrangementID = target.arrangementID
                }
                plan.items[index] = .presentation(entry)
            }
        case .scripture, .media:
            break
        }
    }
}
