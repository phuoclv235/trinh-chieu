import CoreModel
import Foundation
import LibraryStore
import os

/// Thao tác của chế độ Trực tiếp. Mọi thao tác lên màn đi qua `ShowController.send` (qua ``AppEnvironment/send(_:)``).
/// Nơi giữ bước hoàn tác của chế độ Trực tiếp (G3, ``UndoOrder``).
enum UndoSlot: Hashable, Sendable {
    case presentation, template, plan, playlist, mediaRole, mediaDelete, slideEdit, attachedLook
    /// Thay media bằng tệp khác (Phuoc 2026-12-30).
    case mediaReplace
    /// Chồng hoàn tác của chương trình đang mở.
    case planEdit
    /// Thay đổi gần nhất của Claude ngoài chương trình đang mở (K7, ``AgentUndo``).
    case agent
}

extension AppEnvironment {
    /// Nguồn đang xem ở lưới giữa: nguồn vừa chọn, không thì nguồn đang chiếu.
    var browsedSource: LiveSource? {
        guard let state = show?.state else { return nil }
        return state.selected ?? state.live?.source
    }

    /// Chuỗi trang của một nguồn; `nil` khi không tìm thấy hoặc không chiếu được.
    func sequence(for source: LiveSource?) -> SlideSequence? {
        guard let source else { return nil }
        return content?.sequence(for: source)
    }

    /// Mẫu đang áp cho một chuỗi trang.
    func theme(for sequence: SlideSequence) -> Theme? {
        content?.theme(sequence.themeID)
    }

    /// Thẻ của một chuỗi trang.
    func cards(for sequence: SlideSequence) -> [SlideCard] {
        guard let content else { return [] }
        let presentationID = sequence.slides.first?.presentationID
        let colors = SlideCards.groupColors(presentationID.flatMap { library?.presentations[$0] })
        var cards = SlideCards.make(sequence, theme: content.theme(sequence.themeID), groupColors: colors)
        // Hành động theo trang (TD.4): câu đọc bằng lời cho dấu trên thẻ, mờ đi khi công tắc tổng tắt.
        let muted = show?.state.settings.runSlideActions == false
        for index in cards.indices where cards[index].actionCount > 0 {
            let actions = sequence.slides[index].slide.actions
            cards[index].actionTooltip = SlideActionText.tooltip(actions, environment: self)
            cards[index].actionsMissing = actions.contains { SlideActionText.line($0, environment: self).isMissing }
            cards[index].actionsMuted = muted
        }
        return cards
    }

    /// Xếp hàng dựng ảnh thu nhỏ cho các thẻ chưa có ảnh (gọi khi danh sách thẻ đổi).
    func prepareThumbnails(_ cards: [SlideCard], sequence: SlideSequence) {
        guard let content else { return }
        thumbnails.prepare(cards, sequence: sequence, provider: content)
    }

    /// Bộ trình chiếu của nguồn (bài, mục chương trình là bài), kể cả khi bộ chưa có trang nào (G28).
    func presentationID(for source: LiveSource) -> UUID? {
        switch source {
        case .presentation(let id, _):
            return id
        case .planItem(let planID, let itemID):
            guard case .presentation(let entry)? = library?.plans[planID]?.items.first(where: { $0.id == itemID })
            else { return nil }
            return entry.presentationID
        case .scripture, .media:
            return nil
        }
    }

    /// Thứ tự hát đang dùng cho nguồn (mục chương trình đè thứ tự hát của bộ trình chiếu).
    func arrangementID(for source: LiveSource) -> UUID? {
        switch source {
        case .presentation(_, let arrangementID):
            return arrangementID
        case .planItem(let planID, let itemID):
            guard case .presentation(let entry)? = library?.plans[planID]?.items.first(where: { $0.id == itemID })
            else { return nil }
            return entry.arrangementID
        case .scripture, .media:
            return nil
        }
    }

    /// Đổi thứ tự hát của nguồn đang xem. Bộ trình chiếu xem từ thư viện: chỉ đổi cách xem, không sửa bộ.
    func selectArrangement(_ arrangementID: UUID, for source: LiveSource) {
        switch source {
        case .presentation(let id, _):
            send(.selectItem(.presentation(id: id, arrangementID: arrangementID)))
        case .planItem(_, let itemID):
            // Thứ tự hát riêng của mục chương trình; lõi điều phối đọc lại nguồn khi nội dung đổi.
            setArrangement(arrangementID, forPlanItem: itemID)
        case .scripture, .media:
            break
        }
    }

    /// Bấm thẻ: trang đó lên màn. `runActions` `false` (giữ `⌥` khi bấm) là chiếu trần, không chạy hành động theo
    /// trang (TD.4).
    func goLive(_ source: LiveSource, slideIndex: Int, runActions: Bool = true) {
        send(.goLive(source, slideIndex: slideIndex, runActions: runActions))
    }

    /// Trang kế. Chưa có gì trên màn: nếu vừa xoá chữ (F3, F1) của chính nguồn đang xem thì trang sau trang vừa xoá
    /// lên màn; không thì trang bật đầu tiên của nguồn đang xem.
    @discardableResult func advance() -> Bool {
        guard let show else { return false }
        if show.state.live == nil {
            if let source = browsedSource, let sequence = sequence(for: source),
                let index = Self.resumeIndex(after: lastLivePosition, source: source, in: sequence)
            {
                return send(.goLive(source, slideIndex: index)) == .applied
            }
            return goToFirst()
        }
        return show.send(.next) == .applied
    }

    /// Trang bật kế sau trang vừa xoá, khi trang đó thuộc `source`; `nil` khi không có (về trang đầu).
    nonisolated static func resumeIndex(after last: LivePosition?, source: LiveSource, in sequence: SlideSequence)
        -> Int?
    {
        guard let last, last.source == source else { return nil }
        let current = sequence.index(of: last) ?? last.slideIndex
        return sequence.slides.indices.first { $0 > current && sequence.slides[$0].slide.enabled }
    }

    /// Trang đầu (trang bật đầu tiên) của nguồn đang xem.
    @discardableResult func goToFirst() -> Bool {
        guard let source = browsedSource, let sequence = sequence(for: source),
            let first = SlideCards.firstEnabled(in: sequence)
        else { return false }
        return send(.goLive(source, slideIndex: first)) == .applied
    }

    /// Nền đang chiếu là video (hoặc âm thanh) có tiếng: nút Âm thanh (F7) có tác dụng.
    var backgroundHasSound: Bool {
        guard show?.state.mediaMuted != true,
            case .background(let background, _)? = show?.state.layers[.background], background.kind == .media,
            background.muted != true, let id = background.mediaID
        else { return false }
        guard let info = library?.media[id] else { return false }
        return info.kind != .image
    }

    /// `F7`: lớp Âm thanh đang phát thì mờ dần; không thì tắt tiếng video đang lên màn (T1.18).
    @discardableResult func clearAudio() -> Bool {
        guard let action = show?.state.audioClearAction() else { return false }
        return send(action) == .applied
    }

    /// `⇧F7`: cắt nhạc ngay.
    @discardableResult func cutAudio() -> Bool {
        guard show?.state.audio != nil || show?.state.audioQueue.isEmpty == false else { return false }
        return send(.stopAudio(fade: 0)) == .applied
    }

    /// `⌥Space`: tạm dừng hoặc phát tiếp.
    @discardableResult func toggleAudioPause() -> Bool {
        guard let audio = show?.state.audio, audio.fadeOutUntil == nil else { return false }
        return send(.setAudioPaused(!audio.isPaused)) == .applied
    }

    /// Bấm một tệp âm thanh trong khung Media: phát ngay (mờ chéo bản đang phát); `⌥` thì thêm vào hàng chờ.
    @discardableResult func playAudioMedia(_ id: MediaID, enqueue: Bool) -> Bool {
        guard let state = show?.state else { return false }
        if enqueue, state.audio != nil {
            return send(.setAudioQueue(state.audioQueue + [id])) == .applied
        }
        let result = send(.playAudio(id, loop: false))
        if result != .applied {
            Logger(.audio, "Audio").notice(
                "Không phát được \(id.rawValue, privacy: .public): \(String(describing: result), privacy: .public)")
        }
        return result == .applied
    }

    /// Xử lý một phím của chế độ Trực tiếp. Trả `true` khi phím có nghĩa ở đây (kể cả khi lệnh bị bỏ qua vì đã
    /// hết trang), để phím không đi tiếp xuống giao diện.
    func perform(_ key: LiveKey) -> Bool {
        // Bảng lệnh đang mở: phím thuộc về Bảng lệnh, không điều khiển trình chiếu phía sau.
        guard show != nil, !isCommandPalettePresented else { return false }
        switch key {
        case .next: advance()
        case .previous: send(.previous)
        case .first: goToFirst()
        case .clearAll: send(.clearAll)
        case .clearText: clearLayer(.slide, cut: false)
        case .clearBackground: clearLayer(.background, cut: false)
        case .clearAudio: clearAudio()
        case .cutAudio: cutAudio()
        case .toggleAudioPause: toggleAudioPause()
        case .undo: return undoNewest()
        case .redo: return redoPlan()
        case .delete: return deleteSelectedPlanItem()
        case .toggleZoomSource: Task { await toggleZoomSource() }
        case .clearOverlay: clearOverlay()
        case .clearClip: clearClip()
        case .unpinBackground: unpinBackground()
        case .cutLayer(let layer): clearLayer(layer, cut: true)
        case .quickSlot(let index): runQuickSlot(index)
        case .toggleMediaPanel, .toggleLibrary, .focusLibrarySearch: return false
        // Phím của Bảng Sân khấu do khung Trực tiếp xử lý (chỉ khi Bảng đang mở).
        case .toggleStageBoard, .stageLayout, .stageLock, .stagePreset, .stagePage: return false
        case .look(let index): switchLook(at: index)
        // Không có gì tua được: phím đi tiếp (không nuốt chữ j, k, l của nơi khác).
        case .nudgeTransport(let delta): return nudgeTransport(by: delta)
        case .toggleTransportPause: return toggleTransportPause()
        case .action(.goToGroup(let kind)):
            // Bài không có đoạn đó: vẫn nhận phím (có câu báo), để phím chữ không kêu "bíp".
            _ = perform(.goToGroup(kind), origin: .keyboard)
        case .action(let action): return perform(action, origin: .keyboard) == .applied
        }
        return true
    }

    // MARK: - Nguồn Zoom (TZ.3)

    /// Nguồn Zoom đang ghim làm nền.
    var isZoomSourceLive: Bool {
        guard let id = show?.state.pinnedInput?.id else { return false }
        return id == .zoomWindow || id == .zoomFeed(.speaker) || id == .zoomFeed(.share) || id == .zoomFeed(.stage)
    }

    /// Zoom đang trên LED mà mất hình (giữ khung cuối): thanh cảnh báo báo, và khi hình về thì lần mất sau báo lại
    /// (G17).
    var isZoomPictureLost: Bool {
        guard isZoomSourceLive, case .lost = zoomSource.phase else { return false }
        return true
    }

    /// Nguồn Zoom đang trên LED (chụp cửa sổ hay hình nhận qua Cầu nối).
    private var liveZoomInput: InputSourceID? {
        isZoomSourceLive ? show?.state.pinnedInput?.id : nil
    }

    /// `F4`, hàng Zoom, Bảng lệnh: bật thì đưa hình Zoom lên lớp Zoom, tắt thì gỡ lớp Zoom (nền không đổi). Đã vào
    /// phòng bằng Cầu nối (TZ.8) thì dùng Sân khấu (`zoom-stage`, đợt 1b; bộ dựng hỏng thì người đang nói
    /// `zoom-speaker`); chưa thì chụp cửa sổ Zoom như cũ (TZ.3, lần đầu mở hộp chọn cửa sổ).
    func toggleZoomSource() async {
        if let live = liveZoomInput {
            if live == .zoomFeed(.stage), !zoomStageLeaving {
                await leaveZoomStage()
            } else if !zoomStageLeaving {
                send(.setInputLive(live, false))
            }
            return
        }
        if zoomMeeting.isInMeeting {
            let feed = InputSourceID.zoomFeed(zoomMeeting.stage.isAvailable ? .stage : .speaker)
            content?.inputs[feed] = InputRef(id: feed)
            if feed == .zoomFeed(.stage) {
                zoomMeeting.replayStageEntrance()
            }
            send(.setInputLive(feed, true))
            return
        }
        guard await zoomSource.prepare() else { return }
        content?.inputs[.zoomWindow] = zoomSource.inputRef
        send(.setInputLive(.zoomWindow, true))
    }

    /// Gỡ Sân khấu khỏi LED sau hiệu ứng tản ra (Phuoc 2026-12-11: "animation out"); kiểu Cắt thì gỡ ngay. Trong
    /// lúc tản ra, bấm `F4` lần nữa không làm gì. Sau khi gỡ, đợi lớp Zoom mờ hết rồi cho khung về đứng yên để ô Zoom
    /// thu nhỏ lại thấy đủ người.
    private func leaveZoomStage() async {
        zoomStageLeaving = true
        defer { zoomStageLeaving = false }
        let seconds = zoomMeeting.playStageExit()
        if seconds > 0 {
            try? await Task.sleep(for: .seconds(min(seconds, 2)))
        }
        if show?.state.pinnedInput?.id == .zoomFeed(.stage) {
            send(.setInputLive(.zoomFeed(.stage), false))
        }
        try? await Task.sleep(for: .seconds(1))
        zoomMeeting.settleStage()
    }

    /// Sau lần thiết lập đầu (chọn cửa sổ, cắt khung): lên màn luôn như lần bấm `F4` đã định.
    func toggleZoomSourceOnIfNeeded() async {
        guard !isZoomSourceLive, zoomSource.isReady else { return }
        content?.inputs[.zoomWindow] = zoomSource.inputRef
        send(.setInputLive(.zoomWindow, true))
    }

    /// Lưu vùng cắt; đang lên màn thì ghim lại để có hiệu lực ngay.
    func applyZoomCrop(_ crop: UnitRect) {
        zoomSource.saveCrop(crop)
        content?.inputs[.zoomWindow] = zoomSource.inputRef
        if isZoomSourceLive {
            send(.setInputLive(.zoomWindow, true))
        }
    }

    /// `⌘Z` ở chế độ Trực tiếp: hoàn tác thao tác vừa làm nhất (G3), thử lần lượt từ mới tới cũ. Nơi chưa có dấu
    /// (chồng hoàn tác của chương trình có từ trước) đứng sau theo thứ tự cũ.
    func undoNewest() -> Bool {
        for slot in undoOrder.newestFirst(Self.undoFallback) where undo(slot) {
            return true
        }
        return false
    }

    private static let undoFallback: [UndoSlot] = [
        .presentation, .template, .plan, .playlist, .mediaRole, .mediaDelete, .mediaReplace, .slideEdit,
        .attachedLook, .planEdit, .agent,
    ]

    /// Menu Sửa của cửa sổ chính (đề xuất 57): tên việc `⌘Z` sẽ hoàn tác và `⇧⌘Z` sẽ làm lại, cùng thứ tự với
    /// ``undoNewest()``. Đọc `undoRevision` để giao diện dựng lại khi một biến `…Undo` đổi.
    var liveUndoMenu: UndoMenuTarget {
        _ = undoRevision
        let plan = planEditing.editor
        let next = undoOrder.next(Self.undoFallback) { hasUndoStep($0) }
        return UndoMenuTarget(
            undoName: next.map(undoName), redoName: plan?.redoTarget == nil ? nil : plan?.redoActionName,
            canUndo: next != nil, canRedo: plan?.redoTarget != nil
        ) { [weak self] redo in
            guard let self else { return }
            _ = redo ? redoPlan() : undoNewest()
        }
    }

    private func hasUndoStep(_ slot: UndoSlot) -> Bool {
        switch slot {
        case .presentation: presentationUndo != nil
        case .template: templateUndo != nil
        case .plan: planUndo != nil
        case .playlist: playlistUndo != nil
        case .mediaRole: mediaRoleUndo != nil
        case .mediaDelete: mediaDeleteUndo != nil
        case .mediaReplace: mediaReplaceUndo != nil
        case .slideEdit: slideEditUndo != nil
        case .attachedLook: attachedLookUndo != nil
        case .planEdit: planEditing.editor?.undoTarget != nil
        case .agent: agentUndo != nil
        }
    }

    private func undoName(_ slot: UndoSlot) -> String {
        switch slot {
        case .presentation: String(localized: "Xoá khỏi thư viện")
        case .template: String(localized: "Xoá mẫu chương trình")
        case .plan: String(localized: "Xoá chương trình")
        case .playlist: String(localized: "Xoá danh sách phát")
        case .mediaRole: String(localized: "Chuyển ngăn media")
        case .mediaDelete: String(localized: "Xoá media")
        case .mediaReplace: String(localized: "Thay tệp media")
        case .slideEdit: String(localized: "Sửa trang")
        case .attachedLook: String(localized: "Cảnh đi kèm")
        case .planEdit: planEditing.editor?.undoActionName ?? String(localized: "Sửa chương trình")
        case .agent: String(localized: "Thay đổi của Claude")
        }
    }

    private func undo(_ slot: UndoSlot) -> Bool {
        switch slot {
        case .presentation: return undoPresentationDelete()
        case .template: return undoPlanTemplateDelete()
        case .plan: return undoPlanDelete()
        case .playlist: return undoPlaylistDelete()
        case .mediaRole: return undoMediaRole()
        case .mediaDelete: return undoMediaDelete()
        case .mediaReplace: return undoMediaReplace()
        case .slideEdit: return undoSlideAttach()
        case .attachedLook: return undoAttachedLook()
        case .planEdit: return undoPlan()
        case .agent: return undoAgentChange()
        }
    }
}
