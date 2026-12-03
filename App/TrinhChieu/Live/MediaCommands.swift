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

    /// `F6`: xoá lớp phủ.
    @discardableResult func clearOverlay() -> Bool {
        guard show?.state.layers[.overlay] != nil else { return false }
        return send(.clearLayer(.overlay)) == .applied
    }

    /// `F7`: xoá lớp Clip.
    @discardableResult func clearClip() -> Bool {
        guard show?.state.layers[.clip] != nil else { return false }
        return send(.clearLayer(.clip)) == .applied
    }

    /// `⇧F3`, nút ghim của ô Nền: nền trở về theo trang (bỏ ghim media hoặc nguồn vào).
    @discardableResult func unpinBackground() -> Bool {
        guard let state = show?.state, state.isBackgroundPinned else { return false }
        if state.pinnedInput != nil, let id = state.pinnedInput?.id {
            return send(.setInputLive(id, false)) == .applied
        }
        return send(.setLayerMedia(.background, nil)) == .applied
    }

    /// Ô của Bảng bấm nhanh trên đầu khung Media (TD.7 gộp vào hàng "Hay dùng" của T1.17).
    var quickSlots: [QuickBoardResolver.Slot] {
        guard let library, let content, let state = show?.state else { return [] }
        let plan = state.activePlanID.flatMap { library.plans[$0] }
        return QuickBoardResolver.slots(board: library.quickBoard, plan: plan, provider: content, state: state)
    }

    /// `⌃1` đến `⌃9`: bấm ô thứ `index` (0 là `⌃1`) của Bảng bấm nhanh. Ô không có hoặc mất đích: không làm gì.
    @discardableResult func runQuickSlot(_ index: Int) -> Bool {
        guard let content, let state = show?.state, let slot = quickSlots.first(where: { $0.index == index })
        else { return false }
        let commands = QuickBoardResolver.commands(for: slot, state: state, provider: content)
        for command in commands {
            send(command)
        }
        return !commands.isEmpty
    }

    /// Media đã ghim vào Bảng bấm nhanh (ô ghim lên lớp `layer`).
    func isQuickPinned(_ id: MediaID) -> Bool {
        library?.quickBoard.pinned.contains {
            if case .media(let media, _) = $0.target { return media == id }
            return false
        } ?? false
    }

    /// Ghim hoặc bỏ ghim một media vào Bảng bấm nhanh. Chặn khi đang Khoá (TD.2, giao diện chặn).
    func toggleQuickPin(_ id: MediaID, layer: QuickMediaLayer) {
        guard let library, show?.state.isLocked != true else { return }
        var board = library.quickBoard
        var pinned = board.pinned
        if let index = pinned.firstIndex(where: {
            if case .media(let media, _) = $0.target { return media == id }
            return false
        }) {
            pinned.remove(at: index)
        } else {
            pinned.append(QuickItem(target: .media(id, layer: layer)))
        }
        board.setPinned(pinned)
        library.save(board)
    }
}

// MARK: - Khi phát hết (T1.19)

extension AppEnvironment {
    /// Video đang đặt Lặp khi phát hết (thiết lập của media hoặc mặc định).
    func isLooping(_ info: MediaAssetInfo) -> Bool {
        info.effectiveEndAction == .loop
    }

    /// Nút lặp trên thẻ video: bật là Lặp, tắt là Dừng ở khung cuối. Lưu vào media; clip đang lên màn theo ngay.
    func toggleLoop(_ info: MediaAssetInfo) {
        guard info.kind == .video, let library, show?.state.isLocked != true else { return }
        let action: EndAction = isLooping(info) ? .hold : .loop
        var updated = info
        updated.endAction = action
        if let state = show?.state {
            if state.backgroundOverride == info.id { send(.setLayerEndAction(.background, action)) }
            if state.clipMedia == info.id { send(.setLayerEndAction(.clip, action)) }
            if state.overlayMedia == info.id { send(.setLayerEndAction(.overlay, action)) }
        }
        Task {
            do {
                try await library.updateMediaInfo(updated)
            } catch {
                Logger(subsystem: "app.trinhchieu", category: "Media").error(
                    "Không lưu được Khi phát hết: \(String(describing: error), privacy: .public)")
            }
        }
    }
}
