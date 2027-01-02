import CoreModel
import Foundation
import LibraryStore
import os

/// Thao tác của khung Media và dải lớp (T1.17). Mọi thao tác lên màn đi qua ``AppEnvironment/send(_:)``.
extension AppEnvironment {
    /// Đưa một media lên lớp Nền, Clip hoặc Lớp phủ. Media đang ở đúng lớp đó: phát lại từ đầu.
    @discardableResult func putMedia(_ id: MediaID, on target: MediaTarget) -> Bool {
        guard let state = show?.state else { return false }
        let live: Bool
        switch target {
        case .background: live = state.backgroundOverride == id
        case .clip: live = state.clipMedia == id
        case .overlay: live = state.overlayMedia == id
        }
        // Bấm lại media đang chiếu: phát lại từ đầu (Phuoc 2026-12-03); đang tạm dừng thì phát tiếp (T1.22).
        if live { return resumeOrRestartMedia(on: target) }
        return send(.setLayerMedia(target.layer, id)) == .applied
    }

    /// Phát lại từ đầu media đang ghim ở lớp của `target`.
    @discardableResult func restartMedia(on target: MediaTarget) -> Bool {
        guard case .media? = show?.state.layers[target.layer] else { return false }
        return send(.restartLayerMedia(target.layer)) == .applied
    }

    /// Bấm lại media đang chiếu: đang tạm dừng thì phát tiếp (T1.22), không thì phát lại từ đầu.
    @discardableResult func resumeOrRestartMedia(on target: MediaTarget) -> Bool {
        if show?.state.isLayerMediaPaused(target.layer) == true {
            return send(.setLayerMediaPaused(target.layer, false)) == .applied
        }
        return restartMedia(on: target)
    }

    /// Lớp của `target` đang ghim video còn chạy được (chưa hết): có nút Tạm dừng / Phát tiếp (T1.22).
    func canPauseMedia(on target: MediaTarget) -> Bool {
        guard let state = show?.state, case .media(let id, let since)? = state.layers[target.layer],
            let info = library?.media[id], info.kind == .video
        else { return false }
        let playbackID = SceneResolver.pinnedPlaybackID(id, since: since, layer: target.layer)
        return !state.endedPlaybacks.contains(playbackID)
    }

    /// Tạm dừng hoặc phát tiếp video ghim ở lớp của `target` (T1.22).
    @discardableResult func toggleMediaPause(on target: MediaTarget) -> Bool {
        guard let state = show?.state, case .media? = state.layers[target.layer] else { return false }
        return send(.setLayerMediaPaused(target.layer, !state.isLayerMediaPaused(target.layer))) == .applied
    }

    /// `F6`: xoá lớp phủ (mờ dần; bấm lặp khi đang mờ thì cắt).
    @discardableResult func clearOverlay() -> Bool {
        clearLayer(.overlay, cut: false)
    }

    /// `F5`: xoá lớp Clip.
    @discardableResult func clearClip() -> Bool {
        clearLayer(.clip, cut: false)
    }

    /// `⇧F2`, nút ghim của ô Nền: nền trở về theo trang (bỏ ghim media). Nguồn vào ở lớp Zoom riêng (T1.25).
    @discardableResult func unpinBackground() -> Bool {
        guard let state = show?.state, state.isBackgroundPinned else { return false }
        if case .input? = state.layers[.background] {
            // T1.27: nguồn vào đang ở Nền: gỡ nguồn, nền theo trang trở lại.
            return send(.setLayerInput(.background, nil)) == .applied
        }
        return send(.setLayerMedia(.background, nil)) == .applied
    }

    /// Ô của trang Bảng bấm nhanh đang mở (4 trang, 2027-01-01). `Slot.index` là vị trí tuyệt đối (trang 2 bắt đầu
    /// từ 9); phím `⌃(index % 9 + 1)`.
    var quickSlots: [QuickBoardResolver.Slot] {
        guard let library, let content, let state = show?.state else { return [] }
        let plan = state.activePlanID.flatMap { library.plans[$0] }
        return QuickBoardResolver.slots(
            board: library.quickBoard, plan: plan, provider: content, state: state, page: quickBoardPage,
            run: quickRun)
    }

    /// `⌃1` đến `⌃9`: bấm ô thứ `index` (0 là `⌃1`) của trang đang mở. Số từ 9 trở lên là vị trí tuyệt đối (gán phím
    /// cũ, `⌘K`). Ô không có hoặc mất đích: không làm gì.
    @discardableResult func runQuickSlot(_ index: Int) -> Bool {
        let position = QuickBoardEdit.position(forKeyIndex: index, page: quickBoardPage)
        return runQuickPosition(position)
    }

    /// Bấm ô ở vị trí tuyệt đối `position` (0 đến 35).
    @discardableResult func runQuickPosition(_ position: Int) -> Bool {
        guard let content, let show,
            let slot = quickBoardAllSlots.first(where: { $0.index == position })
        else { return false }
        // Mỗi lúc chỉ một ô (Phuoc 2027-01-02): ô mới lên trước, rồi gỡ những gì ô đang chạy trước đã đưa lên.
        let result = QuickBoardResolver.press(
            slot, run: quickRun, provider: content, state: { show.state }, send: { _ = self.send($0) })
        quickRun = result.run
        return result.didRun
    }

    /// `⌃⇧1` đến `⌃⇧4`: mở trang Bảng bấm nhanh. Trang ngoài 0...3: không làm gì.
    @discardableResult func showQuickBoardPage(_ page: Int) -> Bool {
        guard (0..<QuickBoard.pageCount).contains(page) else { return false }
        quickBoardPage = page
        return true
    }

    /// Media đã ghim vào Bảng bấm nhanh (ô ghim lên lớp `layer`).
    func isQuickPinned(_ id: MediaID) -> Bool {
        library?.quickBoard.pinned.contains {
            if case .media(let media, _) = $0.target { return media == id }
            return false
        } ?? false
    }

    /// Ghim hoặc bỏ ghim một media vào Bảng bấm nhanh. Chặn khi đang Khoá (TD.2, giao diện chặn). Ghim thì media
    /// cũng thôi bị ẩn khỏi phần tự lấp.
    func toggleQuickPin(_ id: MediaID, layer: QuickMediaLayer) {
        toggleQuickPin(.media(id, layer: layer))
    }
}

// MARK: - Khi phát hết (T1.19)

extension AppEnvironment {
    /// Video đang đặt Lặp khi phát hết (thiết lập của media hoặc mặc định).
    func isLooping(_ info: MediaAssetInfo) -> Bool {
        info.effectiveEndAction == .loop
    }

    /// `⌥L` trên thẻ video: bật là Lặp, tắt là Dừng ở khung cuối.
    func toggleLoop(_ info: MediaAssetInfo) {
        setEndAction(info, isLooping(info) ? .hold : .loop)
    }

    /// Đặt Khi phát hết của media (`nil`: về tự chọn). Lưu vào thư viện; clip của media này đang lên màn theo ngay ở
    /// lần phát hiện tại. Đang Khoá thì không đổi (T1.19 thử tay bước 12).
    func setEndAction(_ info: MediaAssetInfo, _ action: EndAction?) {
        guard info.kind == .video, let library, show?.state.isLocked != true else { return }
        var updated = info
        updated.endAction = action
        let effective = updated.effectiveEndAction
        if let state = show?.state {
            for layer in [LayerKind.background, .clip, .overlay] where Self.pinnedMedia(state, layer) == info.id {
                send(.setLayerEndAction(layer, effective))
            }
        }
        Task {
            do {
                try await library.updateMediaInfo(updated)
            } catch {
                Logger(.media, "Media").error(
                    "Không lưu được Khi phát hết: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Đổi ý tại chỗ cho lần phát đang ở `layer` (`nil`: theo thiết lập của media). Không sửa thư viện; vẫn được khi
    /// đang Khoá.
    func setLayerEndAction(_ layer: LayerKind, _ action: EndAction?) {
        send(.setLayerEndAction(layer, action))
    }

    /// Đích "Phát tiếp" của chế độ không còn trong thư viện.
    func isCueMissing(_ action: EndAction) -> Bool {
        guard case .cue(let id) = action, let library else { return false }
        return library.media[id] == nil
    }

    nonisolated static func pinnedMedia(_ state: ShowState, _ layer: LayerKind) -> MediaID? {
        switch layer {
        case .background: return state.backgroundOverride
        case .clip: return state.clipMedia
        case .overlay: return state.overlayMedia
        default: return nil
        }
    }
}
