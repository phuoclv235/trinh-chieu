import CoreModel
import Foundation

/// Ai gửi một hành động (giai đoạn 5, X3): phím trên máy hay remote web (mã thiết bị công khai, không phải mã bí mật),
/// nút MIDI (N11.3, tên thiết bị) hay OSC trong mạng nội bộ (N11.3, địa chỉ máy gửi).
enum ControlOrigin: Equatable, Sendable {
    case keyboard
    case remote(deviceID: String)
    case midi(device: String)
    case osc(host: String)
    /// Kết nối Claude (TY.1): chỉ việc an toàn như remote.
    case agent

    /// Nút cứng cắm vào máy: được mọi việc của phím (kể cả việc chỉ phím làm được).
    var isLocalHardware: Bool {
        switch self {
        case .keyboard, .midi: return true
        case .remote, .osc, .agent: return false
        }
    }
}

/// Kết quả của một hành động. `ignored` mang lý do theo giao thức remote (`locked`, `unavailable`, `forbidden`).
enum ControlOutcome: Equatable, Sendable {
    case applied
    case ignored(String)
}

/// Chạy một ``ControlAction`` (giai đoạn 5, mục 3.1): cùng đường với phím bấm nên Khoá, Đóng băng, Tập dượt áp y như
/// bấm tay (lõi điều phối từ chối lệnh). Remote chỉ được hành động trong danh sách cho phép
/// (`ControlAction.isRemoteSafe`), kiểm lại ở đây dù máy chủ đã lọc.
extension AppEnvironment {
    func perform(_ action: ControlAction, origin: ControlOrigin) -> ControlOutcome {
        guard show != nil else { return .ignored("unavailable") }
        // Remote web và OSC (không xác thực) chỉ được hành động an toàn cho remote.
        if !origin.isLocalHardware, !action.isRemoteSafe {
            return .ignored("forbidden")
        }
        let done: Bool
        switch action {
        case .next: done = advance()
        case .previous: done = send(.previous) == .applied
        case .firstSlide: done = goToFirst()
        case .goToSlide(let index): done = goToLiveSlide(index)
        case .goToPlanItem(let id): done = goToPlanItem(id)
        case .goToGroup(let kind): done = goToGroup(kind)
        case .clearAll: done = send(.clearAll) == .applied
        case .clearLayer(let layer): done = clearLayerByAction(layer)
        case .quickSlot(let index): done = runQuickSlot(index)
        case .quickPage(let page): done = showQuickBoardPage(page)
        case .look(let index): done = switchLook(at: index)
        case .runMacro(let id): done = runMacroByAction(id)
        case .toggleAudioPause: done = toggleAudioPause()
        case .toggleLayerMediaPause(let layer): done = toggleLayerMediaPauseByAction(layer)
        case .toggleTimer(let slot): done = toggleTimerByAction(slot)
        case .toggleAutoAdvancePause: done = toggleAutoAdvanceByAction()
        case .toggleFreeze: done = send(.setFreeze(!(show?.state.isFrozen ?? false))) == .applied
        case .setStageMessage(let text): done = send(.setStageMessage(text)) == .applied
        case .toggleLock:
            toggleShowLock()
            done = true
        case .toggleRehearsal: done = send(.setRehearsal(!(show?.state.isRehearsal ?? false))) == .applied
        case .runQuickItem(let id): done = runQuickItem(id)
        case .resumePageTiming: done = send(.resumePageTiming) == .applied
        case .revealLive: done = revealLive()
        case .toggleLedCountdown: done = toggleLedCountdown()
        case .toggleZoomRibbon: done = toggleZoomRibbon()
        case .toggleProgramAudio: done = nodes.toggleProgramAudio(self)
        case .addMediaCue: done = addMediaCueByKey()
        case .toggleZoomBackdrop:
            setZoomBackdrop(!settings.value.zoomBackdrop)
            done = true
        case .lightScene(let index):
            // Đang Khoá vẫn chạy như các phím chiếu; Tập dượt không đụng đèn (TL.8 mục 6.2).
            done = show?.state.isRehearsal == true ? false : lighting.pressScene(at: index)
        case .toggleRecording:
            // Dừng ghi luôn hỏi lại (bảng phím TK.3): bấm nhầm giữa buổi nhóm không làm mất bản ghi.
            if recording.isRecording { confirmStopRecording() } else { recording.startRecording() }
            done = true
        default:
            // Hành động chỉ của phím (Bảng Sân khấu, tua, Zoom…): đi đường phím như cũ. `.action` ở đây sẽ gọi vòng
            // lại chính hàm này nên chặn.
            guard origin.isLocalHardware, let key = LiveKey(action), key != .action(action) else {
                return .ignored("unavailable")
            }
            done = perform(key)
        }
        if done {
            return .applied
        }
        return show?.state.isLocked == true ? .ignored("locked") : .ignored("unavailable")
    }

    /// Tới trang `index` của nguồn đang lên (không có gì trên màn thì nguồn đang xem). Trang tắt hay ngoài chuỗi: không.
    private func goToLiveSlide(_ index: Int) -> Bool {
        guard let source = show?.state.live?.source ?? browsedSource, let sequence = sequence(for: source),
            sequence.slides.indices.contains(index), sequence.slides[index].slide.enabled
        else { return false }
        return send(.goLive(source, slideIndex: index)) == .applied
    }

    /// Đưa trang bật đầu tiên của một mục trong chương trình đang mở lên màn (như `⌥↩` ở Bảng lệnh).
    private func goToPlanItem(_ id: UUID) -> Bool {
        guard let plan = activePlan, let item = plan.items.first(where: { $0.id == id }) else { return false }
        let source = LiveSource.planItem(planID: plan.id, itemID: id)
        guard let sequence = sequence(for: source), let first = SlideCards.firstEnabled(in: sequence) else {
            return false
        }
        selectPlanItem(item)
        return send(.goLive(source, slideIndex: first)) == .applied
    }

    /// Xoá một lớp có mờ dần, như phím F của lớp đó.
    private func clearLayerByAction(_ layer: LayerKind) -> Bool {
        switch layer {
        case .clip: return clearClip()
        case .overlay: return clearOverlay()
        default:
            guard ControlAction.clearableLayers.contains(layer) else { return false }
            return clearLayer(layer, cut: false)
        }
    }

    private func runMacroByAction(_ id: UUID) -> Bool {
        guard library?.macros[id] != nil else { return false }
        return send(.runMacro(id)) == .applied
    }

    private func toggleLayerMediaPauseByAction(_ layer: LayerKind) -> Bool {
        let target: MediaTarget
        switch layer {
        case .background: target = .background
        case .clip: target = .clip
        case .overlay: target = .overlay
        default: return false
        }
        return toggleMediaPause(on: target)
    }

    private func toggleTimerByAction(_ slot: Int) -> Bool {
        guard let timer = show?.state.timers[slot] else { return false }
        return send(timer.isRunning ? .pauseTimer(slot) : .startTimer(slot)) == .applied
    }

    private func toggleAutoAdvanceByAction() -> Bool {
        guard let auto = show?.state.autoAdvance else { return false }
        return send(.setAutoAdvancePaused(auto.dueAt != nil)) == .applied
    }
}
