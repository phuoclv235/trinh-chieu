import Foundation
import Observation

/// Kết quả xử lý một lệnh.
public enum CommandResult: Sendable, Equatable {
    case applied
    case ignored(IgnoreReason)
}

/// Lý do lệnh bị bỏ qua.
public enum IgnoreReason: Sendable, Equatable {
    case notFound
    case notLiveable
    case atEnd
    case atStart
    case frozen
    case nothingLive
    /// Đang Khoá khi đang nhóm (TD.2).
    case locked
    /// Đang Tập dượt: lệnh làm phát ra tiếng bị giữ lại, không ra loa hội trường (T1.18).
    case rehearsal
}

/// Lõi điều phối: nhận `ShowCommand`, đổi `ShowState`, dựng cảnh và giao cho đầu ra.
@MainActor @Observable public final class ShowController {
    public private(set) var state: ShowState

    @ObservationIgnored private let provider: any ShowContentProvider
    @ObservationIgnored private let sink: any SceneSink
    @ObservationIgnored private let resolver: any SceneResolving
    @ObservationIgnored private let log: any ServiceLogSink
    @ObservationIgnored private let clock: any ShowClock
    @ObservationIgnored private let audioSink: (any AudioSink)?
    /// Sổ trạng thái (TR.2): nhận trạng thái sau mỗi lệnh có tác dụng, ghi ra đĩa ở nền. `nil` là không ghi.
    @ObservationIgnored private let journal: (any ShowJournaling)?
    /// Nhận mọi lệnh trước khi xử lý (TR.4: 20 lệnh gần nhất cho nhật ký sự cố). `nil` là không ai nhận.
    @ObservationIgnored private let commandObserver: (any CommandObserving)?
    /// Nơi giao lệnh ra thiết bị (N11). `nil` là máy không gửi được: hành động gửi lệnh vào `failedActions`.
    @ObservationIgnored private let deviceSink: (any DeviceCommandSink)?
    /// Nơi giao lệnh ra mảng Đèn (TL.8). `nil` là máy không có mảng Đèn: hành động đèn bỏ im lặng.
    @ObservationIgnored private let lightingSink: (any LightingSink)?
    /// Nơi nhận hành động ghi hình (TG.2). App đặt sau khi dựng bộ ghi; `nil` thì hai hành động bị bỏ im lặng.
    @ObservationIgnored public weak var recordingSink: (any RecordingActionSink)?
    /// Bộ giữ lệnh đèn (TL.8 mục 5.2): xả ở cuối lệnh ngoài cùng, giữ khi Đóng băng.
    @ObservationIgnored private var pendingLight = LightOrderQueue()
    /// Độ lồng của ``send(_:)``: bộ giữ đèn chỉ xả khi lệnh ngoài cùng xong.
    @ObservationIgnored private var sendDepth = 0
    /// Lệnh đèn hành động khi vào mục đã xếp (TL.8 mục 5.4); `nil` khi không ghi.
    @ObservationIgnored private var itemLightCapture: [LightOrder]?

    /// Giây mờ chéo khi một bản mới thay bản đang phát bằng lệnh (T1.18).
    public static let audioCrossfade: Double = 1

    /// Lớp Âm thanh của lần giao cuối cho `audioSink`.
    @ObservationIgnored private var deliveredAudio: AudioLayerState?
    /// Mờ chéo cho lần giao kế tiếp; đặt khi một bản mới thay bản đang phát.
    @ObservationIgnored private var pendingCrossfade: Double = 0

    /// Cảnh đầu ra chính của lần xuất cuối ra đầu ra (giữ khi đóng băng hoặc tập dượt).
    @ObservationIgnored public private(set) var lastProgramPublished: RenderScene?
    /// Cảnh cửa sổ phát của lần xuất cuối ra đầu ra (giữ khi đóng băng hoặc tập dượt).
    @ObservationIgnored public private(set) var lastBroadcastPublished: RenderScene?
    /// Cảnh màn hình nhắc của lần dựng cuối, chưa đóng số `revision`; dùng để biết nhịp đồng hồ có đổi gì không.
    @ObservationIgnored private var lastResolvedStage: RenderScene?
    /// Cảnh đầu ra chính và cửa sổ phát của lần dựng cuối, bỏ chuyển cảnh: nhịp đồng hồ so để biết chữ động (TD.5)
    /// có thật sự đổi chữ không.
    @ObservationIgnored private var lastResolvedProgram: RenderScene?
    @ObservationIgnored private var lastResolvedBroadcast: RenderScene?
    @ObservationIgnored private var revision: UInt64 = 0
    /// Chuyển cảnh riêng cho lần xuất ngay sau lệnh xoá (TD.3): mờ chéo theo thời lượng xoá, hoặc cắt. Dùng một lần.
    @ObservationIgnored private var pendingTransition: TransitionSpec?
    /// Số lần "cắt nốt ngay" (``RenderScene/cutSerial``), gắn vào mọi cảnh xuất ra từ lần đầu.
    @ObservationIgnored private var cutSerial: UInt64?
    /// Giây khối đếm ngược hiện ở nhịp trước (TB.5), để biết lúc đi qua 0. `nil`: chưa có hoặc Đồng hồ đang dừng.
    @ObservationIgnored private var ledCountdownLastShown: Int?
    /// Mở lại sau crash với khối đếm ngược đang hiện (L8): lần xem đầu tiên mà đồng hồ đã qua 0 thì vẫn làm việc "Khi
    /// hết giờ" một lần, vì không có lần trước để thấy đồng hồ đi qua 0.
    @ObservationIgnored private var ledCountdownCatchUp = false
    /// Lệnh đang xử lý đã tự đặt Cảnh Màn LED (nút Cảnh, mục chương trình, hành động): Cảnh đi kèm của media lên cùng
    /// lệnh nhường (T1.31).
    @ObservationIgnored private var programLookChosen = false
    /// Cảnh Màn LED cuối cùng lệnh đang xử lý đã ghi nhật ký, để Cảnh đi kèm không ghi trùng.
    @ObservationIgnored private var programLookLogged: UUID?
    /// "Chiếu lần này, giữ Cảnh đang có" (``sendKeepingLook(_:)``).
    @ObservationIgnored private var ignoresAttachedLook = false
    /// Mục media có lớp chiếu vừa ghim gần nhất, kèm mục chương trình đang chiếu lúc đó. Trang đang chiếu không đổi khi
    /// ghim media nên Next cần mốc này để đi tiếp qua nhiều mục media liền nhau. Lên trang khác thì bỏ.
    @ObservationIgnored private var lastLayeredCue: (planID: UUID, anchorItemID: UUID, itemID: UUID)?
    /// Số lệnh nội bộ còn được chạy trong lần chạy hành động hiện tại (TD.4).
    @ObservationIgnored private var actionBudget = 0
    /// Đang chạy hành động theo trang hoặc tự sang trang: nhật ký ghi sự kiện với `fromSlide`.
    @ObservationIgnored private var runningSlideActions = false
    /// Đang đưa trang lên từ bước Thao tác nhanh (TD.10): hành động của trang đó dùng chung trần lệnh của Thao tác
    /// nhanh, bỏ "Chạy Thao tác nhanh" (không lồng, không vòng lặp).
    @ObservationIgnored private var showingSlideFromMacro = false
    /// Đang chạy các bước của một Thao tác nhanh: chỉ lúc này bước "Đưa trang lên" mới có hiệu lực.
    @ObservationIgnored private var runningMacroSteps = false
    /// Nhịp trang (TA.6) đang đưa trang lên: lần lên màn này không phải bấm tay.
    @ObservationIgnored private var drivingPageTiming = false
    /// Lần phát của lớp Âm thanh mà người trực đã thôi theo nhịp (hoặc đã rời bộ của nhịp): không tự bật lại.
    @ObservationIgnored private var declinedPageTimingPlayback: UUID?
    /// Cặp lần phát và bộ trình chiếu đã tra mà không có nhịp: khỏi tra lại mỗi nhịp. Bỏ khi thư viện đổi.
    @ObservationIgnored private var checkedPageTiming: (playbackID: UUID, presentationID: UUID)?
    /// Video của trang vừa phát hết mà hẹn giờ tự sang trang đang chạy (T1.19): sau lệnh, sang trang ngay qua đúng
    /// đường của hẹn giờ tới hạn.
    @ObservationIgnored private var advanceAfterMediaEnd = false
    /// Mục chương trình mà lần chạy hành động khi vào mục đang thuộc về (TD.9): đếm ngược theo thời lượng mục tra ở đây
    /// trước, rồi mới tới mục đang chiếu.
    @ObservationIgnored private var actionItem: (planID: UUID, itemID: UUID)?
    /// Mốc trên video (N3b): bộ theo dõi từng lần phát ghim, không vào ``ShowState``.
    @ObservationIgnored private var mediaCues = MediaCueRunner()

    /// "Phát tiếp…" chỉ chạy khi clip đã ở trên lớp ít nhất chừng này giây (T1.19): chống quay quá nhanh.
    public static let minimumCueAge: TimeInterval = 1
    /// Video của trang hỏng hẳn mà trang chờ video hết: trang sang sau tối đa chừng này giây (Vòng trước giờ nhóm vẫn
    /// quay khi gặp tệp hỏng).
    public static let failedMediaAdvance: TimeInterval = 8

    /// Trần số lệnh nội bộ cho một lần chạy hành động theo trang hoặc Thao tác nhanh (TD.4): 16 hành động, mỗi cái
    /// có thể là Thao tác nhanh 32 bước, nên cần trần chung để một lần bấm luôn kết thúc nhanh. Phần vượt trần bị bỏ,
    /// có cảnh báo.
    public static let maxActionCommands = 100

    /// Lịch dùng để tính giờ bắt đầu của chương trình (TD.6). Test đặt múi giờ cố định.
    @ObservationIgnored public var calendar = Calendar.current
    /// Mốc của nhịp đồng hồ trước: tới giờ bắt đầu là "vượt qua" giữa hai nhịp, không phải "đã qua".
    @ObservationIgnored private var lastTickAt: Date?
    /// Hai nhịp cách nhau quá chừng này giây là đồng hồ nhảy (máy ngủ rồi thức): tới giờ thì không làm gì.
    public static let plannedStartJumpLimit: TimeInterval = 10
    /// Sang mục kế khi tới giờ mà đang Đóng băng: hoãn tối đa chừng này giây rồi bỏ.
    public static let plannedStartFreezeLimit: TimeInterval = 60
    /// Nhạc mờ dần khi tới giờ với hành vi "Dừng ở trang đang chiếu".
    public static let plannedStartFade: Double = 3

    public init(
        provider: any ShowContentProvider, sink: any SceneSink, resolver: any SceneResolving,
        log: any ServiceLogSink, clock: any ShowClock, state: ShowState = ShowState(),
        audioSink: (any AudioSink)? = nil, journal: (any ShowJournaling)? = nil,
        commandObserver: (any CommandObserving)? = nil, deviceSink: (any DeviceCommandSink)? = nil,
        lightingSink: (any LightingSink)? = nil
    ) {
        self.provider = provider
        self.sink = sink
        self.resolver = resolver
        self.log = log
        self.clock = clock
        self.state = state
        self.audioSink = audioSink
        self.journal = journal
        self.commandObserver = commandObserver
        self.deviceSink = deviceSink
        self.lightingSink = lightingSink
        deliveredAudio = state.audio
        ledCountdownCatchUp = state.ledCountdown != nil
        clock.startTicking { [weak self] in
            self?.tick()
        }
    }

    /// Xử lý một lệnh. Lệnh `applied` dựng cảnh và giao cho `sink`; lệnh `ignored` không gọi `sink`.
    @discardableResult public func send(_ command: ShowCommand) -> CommandResult {
        if !command.isCaptionText {
            // Ghi trước khi xử lý: lệnh làm treo cũng có mặt trong nhật ký sự cố. Chữ phụ đề đến nhiều lần mỗi giây,
            // không ghi để khỏi đẩy các lệnh điều khiển ra khỏi bộ đệm.
            commandObserver?.willApply(command)
        }
        sendDepth += 1
        defer {
            sendDepth -= 1
            if sendDepth == 0 {
                flushLight()
            }
        }
        let videosBefore = state.mediaMuted ? liveVideos() : []
        let layersBefore = state.layers
        let lookBefore = state.looks[.program]
        programLookChosen = false
        programLookLogged = nil
        let result = apply(command)
        guard result == .applied else {
            return result
        }
        if state.mediaMuted, !command.isMediaMute, !liveVideos().isSubset(of: videosBefore) {
            // Video mới bắt đầu phát: không để nó im lặng mà người điều khiển không biết.
            state.mediaMuted = false
        }
        forgetEndSettings(layersBefore: layersBefore)
        followLayerLooks(layersBefore: layersBefore)
        logAttachedLook(lookBefore: lookBefore)
        if !command.isCaptionText {
            if case .contentDidChange = command {
                checkedPageTiming = nil
            }
            reconcilePageTiming()
        }
        if advanceAfterMediaEnd {
            advanceAfterMediaEnd = false
            journal?.record(state)
            if fireAutoAdvanceIfDue() {
                // Lệnh sang trang đã dựng, xuất cảnh và ghi sổ.
                return result
            }
        }
        switch command {
        case .loadPlan, .selectItem:
            // Không đụng đầu ra: chỉ ô xem trước cập nhật.
            publishPreviewOnly()
        case .setLocked, .playAudio, .setAudioPaused, .stopAudio, .seekAudio, .setAudioQueue, .advanceAudio,
            .setAutoAdvancePaused, .cancelAutoAdvance, .setPageTiming(trackID: nil):
            // Khoá, lớp Âm thanh, hẹn giờ tự sang trang và thôi theo nhịp trang không đổi hình nào.
            break
        default:
            publish()
        }
        deliverAudio()
        pruneEndedPlaybacks()
        pruneLayerTransport()
        if !command.isCaptionText {
            // Chữ phụ đề không vào ảnh chụp: khỏi đưa sổ trạng thái nhiều lần mỗi giây.
            journal?.record(state)
        }
        return result
    }

    /// "Chiếu lần này, giữ Cảnh đang có" (T1.31): như ``send(_:)`` nhưng bỏ qua Cảnh đi kèm của thứ lên màn. Cảnh riêng
    /// của mục và hành động vẫn chạy.
    @discardableResult public func sendKeepingLook(_ command: ShowCommand) -> CommandResult {
        ignoresAttachedLook = true
        defer { ignoresAttachedLook = false }
        return send(command)
    }

    /// Đổi thiết lập trình chiếu (Cài đặt > Trực tiếp). Không đụng đầu ra; thiết lập có tác dụng từ lệnh kế tiếp.
    public func updateSettings(_ settings: ShowSettings) {
        guard state.settings != settings else {
            return
        }
        state.settings = settings
        journal?.record(state)
    }

    /// Phụ đề nên nghỉ: mục đang chiếu là bài hát. Dịch vụ phiên dịch (TP.2) đọc cờ này để tự nghỉ; lõi không tắt gì.
    public var captionsShouldRest: Bool {
        guard let live = state.live, let sequence = provider.sequence(for: live.source),
            let index = sequence.index(of: live), let id = sequence.slides[index].presentationID
        else {
            return false
        }
        return provider.presentation(id)?.kind == .song
    }

    /// Nhịp mỗi giây: dựng lại cảnh và chỉ xuất khi màn hình nhắc đổi (ví dụ đồng hồ).
    public func tick() {
        let audioBefore = state.audio
        expireAudioFade()
        if let journal, state.audio != audioBefore || state.audio.map({ !$0.isPaused }) == true {
            // Nhạc đang phát: sổ ghi lại định kỳ để vị trí khi mở lại sát lúc crash.
            journal.record(state)
        }
        if handlePlannedStart() || tickPageTiming() || fireAutoAdvanceIfDue() {
            // Lệnh sang trang đã dựng và xuất cảnh.
            return
        }
        runMediaCues()
        _ = handleLedCountdownEnd()
        publishIfChanged()
    }

    /// Dựng lại cảnh, chỉ xuất khi có đầu ra đổi (đồng hồ nhảy số, lời nhắn đổi pha chớp).
    private func publishIfChanged() {
        var publication = resolver.resolve(state: state, provider: provider, now: clock.now)
        // Chữ động (TD.5): chỉ xuất lại khi chuỗi kết quả thật sự đổi; cảnh không có thẻ thì giống hệt lần trước.
        let outputsChanged =
            Self.withoutTransition(publication.program) != lastResolvedProgram
            || Self.withoutTransition(publication.broadcast) != lastResolvedBroadcast
        guard outputsChanged || publication.stage != lastResolvedStage else {
            return
        }
        if outputsChanged {
            // Đồng hồ nhảy số luôn cắt, không mờ chéo.
            publication.program.transition = .cut
            publication.broadcast.transition = .cut
        }
        deliver(publication)
        pruneEndedPlaybacks()
    }

    /// Nhịp nhanh của lời nhắn nhấp nháy: mỗi nửa chu kỳ dựng lại màn hình nhắc; hết giờ chớp (hay lời nhắn đã mất)
    /// thì về đứng yên và tắt nhịp nhanh.
    private func tickStageFlash() {
        if let start = state.stageMessageFlashStart, state.stageMessage != nil,
            !StageLayout.messageFlashEnded(start: start, now: clock.now)
        {
            publishIfChanged()
            return
        }
        stopStageFlash()
        publishIfChanged()
    }

    private func stopStageFlash() {
        if state.stageMessageFlashStart != nil {
            state.stageMessageFlashStart = nil
        }
        clock.stopFastTicking()
    }

    // MARK: - Xử lý lệnh

    private func apply(_ command: ShowCommand) -> CommandResult {
        switch command {
        case .loadPlan(let planID):
            guard !state.isLocked || planID == state.activePlanID else {
                return .ignored(.locked)
            }
            if planID != state.activePlanID {
                state.planResume = nil
            }
            state.activePlanID = planID
            state.selected = nil
            return .applied
        case .selectItem(let source):
            state.selected = source
            return .applied
        case .goLive(let source, let slideIndex, let runActions):
            if let cue = layeredMedia(source) {
                return cueLayeredMedia(cue, restart: true, runActions: runActions)
            }
            guard let sequence = provider.sequence(for: source) else {
                return .ignored(.notFound)
            }
            guard sequence.slides.indices.contains(slideIndex) else {
                return .ignored(.notFound)
            }
            goLive(sequence, at: slideIndex, runActions: runActions)
            return .applied
        case .next:
            return next()
        case .previous:
            return previous()
        case .clearLayer(let layer, let fade):
            return clearLayer(layer, fade: fade)
        case .clearAll:
            return clearAll()
        case .setFreeze(let enabled):
            state.isFrozen = enabled
            if var auto = state.autoAdvance {
                // Đóng băng: hẹn giờ dừng; bỏ Đóng băng: chạy tiếp phần còn lại, trừ khi người trực đã tạm dừng.
                if enabled {
                    auto.pause(at: clock.now)
                } else if !auto.isPausedByUser {
                    auto.resume(at: clock.now)
                }
                state.autoAdvance = auto
            }
            record(ServiceLogEvent(at: clock.now, type: .freeze, enabled: enabled))
            return .applied
        case .setRehearsal(let enabled):
            state.isRehearsal = enabled
            if enabled {
                // Tập dượt không đụng đèn: lệnh đèn đang giữ (kể cả khi Đóng băng) bỏ luôn.
                pendingLight.removeAll()
            }
            record(ServiceLogEvent(at: clock.now, type: .rehearsal, enabled: enabled))
            return .applied
        case .contentDidChange(let ids):
            return contentDidChange(ids)
        case .setLook(let target, let lookID):
            let result = setLook(target, lookID: lookID)
            if target == .program, result == .applied {
                programLookChosen = true
            }
            return result
        case .setCaptionsRunning, .setCaptionsPaused, .setCaptionsVisible, .setCaptionLanguage, .setCaptionStyle,
            .updateCaptions, .clearCaptions:
            return applyCaptions(command)
        case .setInputLive(let id, let enabled):
            return setInputLive(id, enabled: enabled)
        case .setMediaMuted(let enabled):
            return setMediaMuted(enabled)
        case .setLocked(let enabled):
            if state.isLocked != enabled {
                record(ServiceLogEvent(at: clock.now, type: .lock, enabled: enabled))
            }
            state.isLocked = enabled
            return .applied
        case .playAudio, .setAudioPaused, .stopAudio, .seekAudio, .setAudioQueue, .advanceAudio:
            return applyAudio(command)
        case .setLayerMedia(let layer, let media):
            return setLayerMedia(layer, media: media)
        case .setTimer, .startTimer, .pauseTimer, .resetTimer:
            return applyTimer(command)
        case .setLedCountdown(let slot, let style):
            return setLedCountdown(slot: slot, style: style)
        case .setZoomRibbon(let enabled):
            return setZoomRibbon(enabled)
        case .setLayerInput(let layer, let id):
            return setLayerInput(layer, id: id)
        case .setStageInput(let mode):
            state.stageInput = mode
            pendingTransition = .cut
            return .applied
        case .setStageMessage(let text):
            let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
            let message = trimmed.isEmpty ? nil : String(trimmed.prefix(ShowState.maxStageMessage))
            state.stageMessage = message
            stopStageFlash()
            pendingTransition = .cut
            return .applied
        case .flashStageMessage(let enabled):
            guard enabled else {
                guard state.stageMessageFlashStart != nil else { return .ignored(.nothingLive) }
                stopStageFlash()
                pendingTransition = .cut
                return .applied
            }
            guard state.stageMessage != nil else { return .ignored(.nothingLive) }
            state.stageMessageFlashStart = clock.now
            clock.startFastTicking(interval: StageLayout.messageFlashHalfPeriod) { [weak self] in
                self?.tickStageFlash()
            }
            pendingTransition = .cut
            return .applied
        case .runMacro(let id):
            return runMacro(id)
        case .setAutoAdvancePaused(let paused):
            return setAutoAdvancePaused(paused)
        case .cancelAutoAdvance:
            guard state.autoAdvance != nil else {
                return .ignored(.nothingLive)
            }
            state.autoAdvance = nil
            return .applied
        case .mediaDidEnd(let playbackID, let failed):
            return mediaDidEnd(playbackID, failed: failed)
        case .setLayerEndAction(let layer, let action):
            return setLayerEndAction(layer, action)
        case .restartLayerMedia(let layer):
            return restartLayerMedia(layer)
        case .setLayerMediaPaused(let layer, let paused):
            return setLayerMediaPaused(layer, paused: paused)
        case .seekLayerMedia(let layer, let position):
            return seekLayerMedia(layer, to: position)
        case .setPageTiming(let trackID):
            return setPageTiming(trackID)
        case .resumePageTiming:
            guard var run = state.pageTiming, run.player.status == .pausedByUser else {
                return .ignored(.nothingLive)
            }
            run.player.resume()
            state.pageTiming = run
            followPageTimingNow()
            return .applied
        }
    }

    // MARK: - Hành động theo trang (TD.4)

    /// Chạy hành động của trang vừa lên màn, theo thứ tự, qua đúng đường xử lý lệnh nội bộ (cùng quy tắc Đóng băng,
    /// Tập dượt như lệnh bấm tay). Lệnh gọi `send` xuất cảnh một lần cho cả chuỗi. Chuyển cảnh của trang được giữ:
    /// lệnh trong chuỗi không ghi đè.
    private func runSlideActions(_ actions: [SlideAction], slideID: UUID?) {
        let transition = pendingTransition
        let wasRunning = runningSlideActions
        runningSlideActions = true
        if !showingSlideFromMacro {
            actionBudget = Self.maxActionCommands
        }
        for action in actions {
            perform(action, slideID: slideID)
        }
        runningSlideActions = wasRunning
        pendingTransition = transition
    }

    /// Thao tác nhanh do người trực gọi (Bảng lệnh, Bảng bấm nhanh, remote).
    private func runMacro(_ id: UUID) -> CommandResult {
        guard provider.macro(id) != nil else {
            return .ignored(.notFound)
        }
        state.failedActions = []
        actionBudget = Self.maxActionCommands
        perform(.runMacro(id), slideID: nil)
        return .applied
    }

    /// Một hành động. Lỗi (không tìm thấy, không chiếu được, vượt trần) chỉ bỏ hành động đó và ghi vào
    /// ``ShowState/failedActions``; lệnh bị giữ vì Tập dượt hay không có gì để dừng không phải lỗi. `slideID` là `nil`
    /// khi chạy trong Thao tác nhanh: không có tự sang trang.
    private func perform(_ action: SlideAction, slideID: UUID?) {
        guard actionBudget > 0 else {
            state.failedActions.append(action)
            return
        }
        actionBudget -= 1
        switch action {
        case .autoAdvance(let after, let then, let onMediaEnd):
            guard let slideID, after.isFinite else {
                return
            }
            let range = SlideAction.autoAdvanceRange
            let seconds = min(max(after, range.lowerBound), range.upperBound)
            let now = clock.now
            let dueAt: Date? = state.isFrozen ? nil : now.addingTimeInterval(seconds)
            state.autoAdvance = AutoAdvanceState(
                slideID: slideID, dueAt: dueAt, remaining: seconds, then: then, onMediaEnd: onMediaEnd)
        case .startItemCountdown(let slot):
            // Mục không có thời lượng dự kiến: bỏ qua, không phải lỗi.
            guard let seconds = currentItemDuration(), seconds.isFinite, seconds > 0 else {
                return
            }
            guard applyTimer(.setTimer(slot, .countdown(duration: seconds))) == .applied else {
                state.failedActions.append(action)
                return
            }
            _ = applyTimer(.startTimer(slot))
        case .runMacro(let id):
            // Trang do Thao tác nhanh đưa lên không chạy Thao tác nhanh khác (TD.10): bỏ im lặng.
            guard !showingSlideFromMacro else { return }
            guard let macro = provider.macro(id) else {
                state.failedActions.append(action)
                return
            }
            // Bước của Thao tác nhanh không lồng Thao tác nhanh khác, không tự sang trang (đã lọc khi đọc; lọc lại
            // phòng nguồn không qua `Macro.normalized`).
            let wasRunning = runningMacroSteps
            runningMacroSteps = true
            for step in macro.steps where !step.isMacro && !step.isAutoAdvance {
                perform(step, slideID: nil)
            }
            runningMacroSteps = wasRunning
        case .sendDeviceCommand(let device, let command):
            // Tập dượt giữ đầu ra: không bật máy chiếu, không gửi lệnh ra ngoài (không phải lỗi). Lệnh chỉ xếp hàng ở
            // nơi nhận, không chờ mạng trên đường đổi trang.
            guard !state.isRehearsal else { return }
            // P26 (TV.4 mục 6): hành động lưu trong bài, mục, Thao tác nhanh chỉ được gọi vị trí nhớ và về giữa; lưu vị
            // trí nhớ, quay tay chỉ làm ở bảng Điều khiển camera.
            if case .visca(let camera) = command, !camera.isRemoteSafe {
                state.failedActions.append(action)
                return
            }
            guard let valid = command.validated, deviceSink?.send(valid, to: device) == true else {
                state.failedActions.append(action)
                return
            }
        case .runLightScene(let id, let fade), .releaseLightScene(let id, let fade):
            performLight(action, sceneID: id, fade: fade)
        case .startRecording(let minutes):
            // Tập dượt giữ đầu ra: không ghi (không phải lỗi). Đang ghi, ổ đầy… do bộ canh và bộ ghi lo, báo nhẹ ở đó.
            guard !state.isRehearsal else { return }
            recordingSink?.startRecordingByAction(
                maxMinutes: SlideAction.validatedRecordingMinutes(minutes), itemID: currentItemRef()?.itemID)
        case .stopRecording:
            guard !state.isRehearsal else { return }
            recordingSink?.stopRecordingByAction()
        case .showSlide(let document, let slideID, let runActions):
            performShowSlide(action, document: document, slideID: slideID, runActions: runActions)
        default:
            guard var command = action.command() else {
                return
            }
            if case .setInputLive(.zoomWindow, let enabled) = action {
                command = zoomActionCommand(enabled: enabled)
            }
            if case .ignored(let reason) = apply(command), reason == .notFound || reason == .notLiveable {
                state.failedActions.append(action)
            }
        }
    }

    /// Bước "Đưa trang lên" của Thao tác nhanh (TD.10): như bấm trang trong bài. Chỉ chạy trong Thao tác nhanh
    /// (hành động theo trang, theo mục đã lọc bỏ khi đọc; lọc lại phòng nguồn khác). Cảnh báo của các bước trước giữ
    /// nguyên (lên trang mới vốn xoá `failedActions`).
    private func performShowSlide(_ action: SlideAction, document: UUID, slideID: UUID, runActions: Bool) {
        // Chỉ khi Thao tác nhanh được bấm trực tiếp (Bảng bấm nhanh, phím, remote, mốc video): không trong hành động của
        // trang hay của mục (đang đổi trang dở), không lồng trong trang mà chính bước này đưa lên. Bỏ im lặng.
        guard runningMacroSteps, !runningSlideActions, !showingSlideFromMacro else { return }
        let source = LiveSource.presentation(id: document, arrangementID: nil)
        guard let sequence = provider.sequence(for: source),
            let index = sequence.slides.firstIndex(where: { $0.slide.id == slideID })
        else {
            state.failedActions.append(action)
            return
        }
        let failed = state.failedActions
        let wasShowing = showingSlideFromMacro
        showingSlideFromMacro = true
        goLive(sequence, at: index, runActions: runActions)
        showingSlideFromMacro = wasShowing
        state.failedActions = failed + state.failedActions
    }

    // MARK: - Đèn (TL.8)

    /// Một hành động đèn (TL.8 mục 5.1): Tập dượt, không có mảng Đèn hay điều khiển đèn đang tắt thì bỏ im lặng; cảnh
    /// không còn hoặc nhả Cảnh đèn nền thì ghi lỗi; còn lại xếp vào bộ giữ, xả ở cuối lệnh.
    private func performLight(_ action: SlideAction, sceneID: UUID, fade: Double?) {
        guard !state.isRehearsal, lightingSink != nil else { return }
        let directory = provider.lightSceneDirectory()
        guard directory.isAvailable else { return }
        guard let scene = directory.scene(sceneID) else {
            state.failedActions.append(action)
            return
        }
        let kind: LightOrder.Kind
        if case .releaseLightScene = action {
            guard scene.isOverlay else {
                // Lệnh nhả không được làm tối hội trường.
                state.failedActions.append(action)
                return
            }
            kind = .release
        } else {
            kind = .run
        }
        let order = LightOrder(
            kind: kind, sceneID: sceneID, isOverlay: scene.isOverlay, fade: SlideAction.validatedLightFade(fade),
            action: action)
        pendingLight.add(order)
        itemLightCapture?.append(order)
    }

    /// Giao bộ giữ cho mảng Đèn (TL.8 mục 5.2). Đóng băng thì giữ; Tập dượt, không có nơi nhận hay điều khiển đèn tắt
    /// thì bỏ. Lỗi chỉ ghi cho hành động của người soạn, không cho lệnh trả lại khi rời mục.
    private func flushLight() {
        guard !pendingLight.isEmpty else { return }
        guard !state.isRehearsal, let lightingSink, provider.lightSceneDirectory().isAvailable else {
            pendingLight.removeAll()
            return
        }
        guard !state.isFrozen else { return }
        for order in pendingLight.drain() {
            let result =
                order.kind == .run
                ? lightingSink.runScene(order.sceneID, fade: order.fade)
                : lightingSink.releaseScene(order.sceneID, fade: order.fade)
            if result == .sceneMissing || result == .rejected, let action = order.action {
                state.failedActions.append(action)
            }
        }
    }

    /// Những gì hành động khi vào mục sẽ làm với đèn.
    private func lightIntent(of actions: [SlideAction]) -> LightIntent {
        guard lightingSink != nil, !actions.isEmpty else { return LightIntent() }
        return LightIntent(actions: actions, directory: provider.lightSceneDirectory()) { [provider] in
            provider.macro($0)
        }
    }

    /// Rời mục có bản ghi đèn (TL.8 mục 5.4): trả cảnh nền nếu người trực chưa tự đổi và mục sắp vào không tự đặt; nhả
    /// cảnh chồng mục đã bật mà mục sắp vào không chạy. Trả `baseBefore` gốc khi mục sắp vào tự đặt cảnh nền (mang
    /// sang), `nil` khi không mang gì.
    private func leaveLight(_ record: LightRestore?, entering intent: LightIntent) -> UUID?? {
        guard let record, let lightingSink, provider.lightSceneDirectory().isAvailable else {
            return nil
        }
        var carried: UUID??
        if let baseSet = record.baseSet, pendingLight.base(after: lightingSink.baseSceneID) == baseSet {
            if intent.setsBase {
                carried = .some(record.baseBefore)
            } else if let before = record.baseBefore {
                pendingLight.add(LightOrder(kind: .run, sceneID: before, isOverlay: false, fade: nil, action: nil))
            }
        }
        for id in record.overlaysStarted
        where !intent.overlaysRun.contains(id)
            && pendingLight.overlayRuns(id, running: lightingSink.isOverlayRunning(id))
        {
            pendingLight.add(LightOrder(kind: .release, sceneID: id, isOverlay: true, fade: nil, action: nil))
        }
        return carried
    }

    /// Bản ghi đèn cho mục vừa vào (TL.8 mục 5.4): `captured` là lệnh hành động của mục đã xếp, `queueBefore` là bộ
    /// giữ trước khi xếp (để biết đèn "trước" kể cả lệnh chưa xả).
    private func lightRestore(
        captured: [LightOrder], queueBefore: LightOrderQueue, carriedBase: UUID??
    ) -> LightRestore? {
        guard let lightingSink, !captured.isEmpty else { return nil }
        let baseSet = captured.last { !$0.isOverlay && $0.kind == .run }?.sceneID
        var overlays: [UUID] = []
        for order in captured where order.isOverlay && order.kind == .run && !overlays.contains(order.sceneID) {
            let finalRun = captured.last { $0.isOverlay && $0.sceneID == order.sceneID }?.kind == .run
            let wasRunning = queueBefore.overlayRuns(
                order.sceneID, running: lightingSink.isOverlayRunning(order.sceneID))
            if finalRun, !wasRunning {
                overlays.append(order.sceneID)
            }
        }
        guard baseSet != nil || !overlays.isEmpty else { return nil }
        let baseBefore = carriedBase ?? queueBefore.base(after: lightingSink.baseSceneID)
        return LightRestore(baseBefore: baseBefore, baseSet: baseSet, overlaysStarted: overlays)
    }

    // MARK: - Mốc trên video (N3b, ĐC10)

    /// Chạy mốc tới hạn của các video ghim, mỗi nhịp. Mỗi việc đi qua ``send(_:)`` như lệnh bấm tay (cùng luật Tập dượt,
    /// Khoá). Đóng băng hay tắt "Chạy hành động" (``ShowSettings/runSlideActions``) thì bộ theo dõi vẫn đi tiếp nhưng
    /// không chạy gì, như hẹn giờ tự sang trang khi Đóng băng.
    private func runMediaCues() {
        let now = clock.now
        if mediaCues.messageExpired(state: state, now: now) {
            send(.setStageMessage(nil))
        }
        let provider = self.provider
        let firings = mediaCues.step(state: state, now: now) { id in
            guard let info = provider.mediaInfo(id), let cues = info.cues, !cues.isEmpty else { return nil }
            return MediaCueRunner.MediaCues(
                cues: cues, duration: info.duration, loops: info.effectiveEndAction == .loop)
        }
        guard !firings.isEmpty, state.settings.runSlideActions, !state.isFrozen else { return }
        for firing in firings {
            performCue(firing.cue.effect, now: now)
        }
    }

    private func performCue(_ effect: MediaCue.Effect, now: Date) {
        switch effect {
        case .stageMessage(let text, let hold):
            if send(.setStageMessage(text)) == .applied {
                mediaCues.noteMessage(text, hold: hold, now: now)
            }
        case .runMacro(let id):
            guard provider.macro(id) != nil else {
                // Thao tác nhanh đã xoá: bỏ qua, màn điều khiển cảnh báo nhẹ như hành động hỏng.
                state.failedActions = [.runMacro(id)]
                return
            }
            send(.runMacro(id))
        case .nextSlide:
            send(.next)
        case .nextItem:
            goToNextPlanItem()
        }
    }

    /// Sang mục chiếu được kế tiếp của chương trình đang chiếu. Không có chương trình hay đã ở mục cuối: bỏ qua.
    private func goToNextPlanItem() {
        guard case .planItem(let planID, let itemID)? = state.live?.source, let plan = provider.plan(planID),
            let position = plan.items.firstIndex(where: { $0.id == itemID })
        else {
            return
        }
        let start = layeredCuePosition(in: plan, after: position) ?? position
        for item in plan.items[(start + 1)...] where item.isLiveable {
            let source = LiveSource.planItem(planID: planID, itemID: item.id)
            let slides = provider.sequence(for: source)?.slides ?? []
            // L10: mục kế tắt hết trang thì bỏ qua, không đưa trang đã tắt lên LED (mục media không có trang vẫn vào).
            guard let first = slides.isEmpty ? 0 : slides.indices.first(where: { slides[$0].slide.enabled }) else {
                continue
            }
            if send(.goLive(source, slideIndex: first)) == .applied {
                return
            }
        }
    }

    // MARK: - Hành động theo mục (TD.9)

    /// Chạy hành động khi vào mục, như hành động theo trang (cùng trần, cùng cô lập lỗi, một lần xuất cảnh).
    private func runItemActions(_ actions: [SlideAction], planID: UUID, itemID: UUID) {
        let saved = actionItem
        actionItem = (planID, itemID)
        runSlideActions(actions, slideID: nil)
        actionItem = saved
    }

    /// Thời lượng dự kiến (giây) của mục đang chạy hành động, không thì của mục đang chiếu.
    private func currentItemDuration() -> Double? {
        guard let ref = currentItemRef() else {
            return nil
        }
        return provider.plan(ref.planID)?.items.first { $0.id == ref.itemID }?.plannedDuration
    }

    /// Mục đang chạy hành động (khi vào mục), không thì mục đang chiếu.
    private func currentItemRef() -> (planID: UUID, itemID: UUID)? {
        if let actionItem {
            return actionItem
        }
        if case .planItem(let planID, let itemID)? = state.live?.source {
            return (planID, itemID)
        }
        return nil
    }

    /// Khoá trả lại mà mục sắp vào sẽ tự đặt: Cảnh đầu ra chính của mục và những gì hành động của mục đổi.
    private func restoreKeys(of item: ServicePlanItem?, actions: [SlideAction]) -> Set<ItemRestoreKey> {
        var keys: Set<ItemRestoreKey> = item?.lookID == nil ? [] : [.look(.program)]
        for action in actions {
            keys.formUnion(action.restoreKeys(macro: { [provider] in provider.macro($0) }))
        }
        return keys
    }

    /// Rời mục có bản ghi trả lại: trả từng thứ về giá trị trước khi vào mục, trừ thứ người trực đã tự tay đổi (giá trị
    /// không còn là giá trị mục đặt) và thứ mục sắp vào tự đặt (`touched`, để không đổi hai lần trong một lần bấm). Trả
    /// về các thay đổi của thứ mục sắp vào tự đặt: mục đó ghi tiếp giá trị gốc để khi rời nó vẫn về đúng ban đầu.
    private func leaveItem(touching touched: Set<ItemRestoreKey>) -> [ItemRestore.Change] {
        guard let record = state.itemRestore else {
            return []
        }
        // Gỡ khỏi chuỗi mượn Cảnh khi bản ghi còn trong trạng thái (T1.31): media lên sau đang giữ Màn LED thì nhận
        // Cảnh trước của mục, để khi rời lớp không trả về Cảnh của mục đã rời.
        let look = state.unlinkProgramLook(.item)
        state.itemRestore = nil
        let transition = pendingTransition
        var carried: [ItemRestore.Change] = []
        for change in record.changes where state.restoreValue(change.key) == change.after {
            if change.key == .look(.program), look == .covered {
                continue
            }
            if touched.contains(change.key) {
                carried.append(change)
            } else {
                restore(change)
            }
        }
        pendingTransition = transition
        return carried
    }

    /// Trả một thứ về giá trị cũ qua đúng đường xử lý lệnh. Thứ không còn (Cảnh, media đã xoá) thì giữ nguyên.
    private func restore(_ change: ItemRestore.Change) {
        switch (change.key, change.before) {
        case (.look(let target), .look(let lookID)):
            if let lookID {
                _ = setLook(target, lookID: lookID)
            } else {
                state.looks[target] = nil
            }
        case (.layerMedia(let layer), .media(let media)):
            _ = setLayerMedia(layer, media: media)
        case (.input, .input(let id)):
            if let id {
                _ = setInputLive(id, enabled: true)
            } else if let current = state.pinnedInput?.id {
                _ = setInputLive(current, enabled: false)
            }
        case (.captions(let target), .flag(let visible)):
            _ = applyCaptions(.setCaptionsVisible(target, visible))
        case (.stageMessage, .text(let text)):
            state.stageMessage = text
            stopStageFlash()
        case (.mediaMuted, .flag(let muted)):
            _ = setMediaMuted(muted)
        case (.zoomRibbon, .flag(let ribbon)):
            // Dải đang bật trước khi vào mục: bật lại trên luồng Zoom vừa trả về lớp Zoom (L2).
            if ribbon, !state.zoomRibbon { _ = setZoomRibbon(true) }
        case (.layerInput(let layer), .input(let id)):
            if let id {
                _ = setLayerInput(layer, id: id)
            } else if case .input? = state.layers[layer] {
                _ = setLayerInput(layer, id: nil)
            }
        case (.ledCountdown, .countdown(let slot, let style)):
            // Khe không còn đồng hồ hay kiểu đã xoá: lõi bỏ, giữ nguyên.
            if slot != nil || state.ledCountdown != nil {
                _ = setLedCountdown(slot: slot, style: style)
            }
        default:
            // Bản ghi lệch kiểu (sổ trạng thái bị sửa tay): bỏ.
            break
        }
    }

    /// Ghi bản trả lại cho mục vừa vào: mọi thứ khác giữa `before` (lúc vào mục) và bây giờ; thứ mang sang từ mục
    /// trước (`carried`) giữ giá trị gốc của mục trước. Nhạc mà hành động của mục vừa phát được gắn với mục, để mờ dần
    /// khi rời mục như nhạc của mục (T1.18).
    private func recordItemRestore(
        planID: UUID, itemID: UUID, before: [ItemRestoreKey: ItemRestoreValue], carried: [ItemRestore.Change],
        audioBefore: UUID?, light: LightRestore?
    ) {
        if let audio = state.audio, audio.playbackID != audioBefore, audio.autoPlayItemID == nil,
            audio.fadeOutUntil == nil
        {
            state.audio?.autoPlayItemID = itemID
        }
        var changes: [ItemRestore.Change] = []
        for key in ItemRestoreKey.all {
            let after = state.restoreValue(key)
            guard let original = carried.first(where: { $0.key == key })?.before ?? before[key], original != after
            else {
                continue
            }
            changes.append(ItemRestore.Change(key: key, before: original, after: after))
        }
        state.itemRestore =
            changes.isEmpty && light == nil
            ? nil : ItemRestore(planID: planID, itemID: itemID, changes: changes, light: light)
    }

    /// Tạm dừng hoặc chạy tiếp hẹn giờ tự sang trang. Đang Đóng băng thì chạy tiếp khi bỏ Đóng băng.
    private func setAutoAdvancePaused(_ paused: Bool) -> CommandResult {
        guard var auto = state.autoAdvance else {
            return .ignored(.nothingLive)
        }
        auto.isPausedByUser = paused
        if paused {
            auto.pause(at: clock.now)
        } else if !state.isFrozen {
            auto.resume(at: clock.now)
        }
        state.autoAdvance = auto
        return .applied
    }

    /// Hẹn giờ tới hạn: sang trang kế hoặc về trang bật đầu tiên của mục, qua `send` như bấm tay; hành động của trang
    /// đích chạy (vòng lặp thông báo). Không dồn: mỗi nhịp sang tối đa một trang, hẹn giờ mới tính từ lúc này. Trang
    /// đã đổi thì hẹn giờ mất. `true` khi đã sang trang (cảnh đã xuất).
    private func fireAutoAdvanceIfDue() -> Bool {
        guard let auto = state.autoAdvance else {
            return false
        }
        if state.pageTiming?.player.isFollowing == true {
            // Nhịp trang đang theo (TA.6): nhịp thắng, hẹn giờ của trang bị bỏ.
            state.autoAdvance = nil
            return false
        }
        guard let live = state.live, live.slideID == auto.slideID else {
            state.autoAdvance = nil
            journal?.record(state)
            return false
        }
        guard let dueAt = auto.dueAt, dueAt <= clock.now else {
            return false
        }
        state.autoAdvance = nil
        let wasRunning = runningSlideActions
        runningSlideActions = true
        defer { runningSlideActions = wasRunning }
        let command: ShowCommand?
        switch auto.then {
        case .next:
            command = .next
        case .firstSlideOfItem:
            let sequence = provider.sequence(for: live.source)
            let first = sequence?.slides.indices.first { sequence?.slides[$0].slide.enabled == true }
            command = first.map { .goLive(live.source, slideIndex: $0) }
        case .nextItem:
            // Mục media "Sang mục kế" (T1.19 PR 3b): sang mục kế dù "Hết trang thì sang mục kế" đang tắt.
            command = nextItemCommand(after: live.source)
        }
        guard let command, send(command) == .applied else {
            // Cuối chương trình hay nguồn không còn: hẹn giờ mất, không làm gì.
            journal?.record(state)
            return false
        }
        return true
    }

    // MARK: - Tới giờ bắt đầu (TD.6)

    /// Mục đang chiếu có hành vi "khi tới giờ" và giờ bắt đầu của chương trình nằm giữa nhịp trước và nhịp này: làm
    /// đúng một lần. Lần mở đầu (chưa có nhịp trước, ví dụ vừa mở lại sau crash) và lần vào mục khi giờ đã qua không
    /// làm gì. `true` khi đã sang trang (cảnh đã xuất).
    private func handlePlannedStart() -> Bool {
        let now = clock.now
        let previous = lastTickAt
        lastTickAt = now
        if var event = state.plannedStartEvent, event.outcome == .deferred {
            // Quá hạn, hoặc người trực đã bấm sang nguồn khác trong lúc Đóng băng: bỏ, không giành lại màn.
            let stillLive = state.live?.source == .planItem(planID: event.planID, itemID: event.itemID)
            if !stillLive || now.timeIntervalSince(event.at) > Self.plannedStartFreezeLimit {
                event.outcome = .expired
                state.plannedStartEvent = event
                journal?.record(state)
                return false
            }
            guard !state.isFrozen else {
                return false
            }
            return goToNextItem(event)
        }
        guard let previous, let live = state.live, case .planItem(let planID, let itemID) = live.source,
            let plan = provider.plan(planID),
            case .presentation(let item)? = plan.items.first(where: { $0.id == itemID }),
            let behavior = item.atPlannedStart, let start = SceneResolver.plannedStart(of: plan, calendar: calendar),
            previous < start, start <= now
        else {
            return false
        }
        if let done = state.plannedStartEvent, done.planID == planID, done.itemID == itemID, done.startAt == start {
            return false
        }
        var event = PlannedStartEvent(planID: planID, itemID: itemID, startAt: start, at: now, outcome: .waiting)
        if now.timeIntervalSince(previous) > Self.plannedStartJumpLimit {
            event.outcome = .missed
        } else {
            switch behavior {
            case .wait:
                break
            case .stop:
                event.outcome = .stopped
                state.autoAdvance = nil
                if let audio = state.audio, audio.fadeOutUntil == nil {
                    record(ServiceLogEvent(at: now, type: .audioStop, mediaID: audio.mediaID))
                }
                fadeOutAudio(Self.plannedStartFade)
                deliverAudio()
            case .goNext:
                event.outcome = .deferred
                guard !state.isFrozen else {
                    break
                }
                return goToNextItem(event)
            }
        }
        state.plannedStartEvent = event
        journal?.record(state)
        return false
    }

    /// Sang mục kế tiếp của chương trình sau mục của `event`, qua `send` như bấm tay. `true` khi đã sang.
    private func goToNextItem(_ event: PlannedStartEvent) -> Bool {
        var event = event
        event.at = clock.now
        guard let plan = provider.plan(event.planID),
            let position = plan.items.firstIndex(where: { $0.id == event.itemID })
        else {
            event.outcome = .noNextItem
            state.plannedStartEvent = event
            journal?.record(state)
            return false
        }
        if let command = firstLiveable(in: plan, after: position) {
            event.outcome = .wentNext
            state.plannedStartEvent = event
            return send(command) == .applied
        }
        event.outcome = .noNextItem
        state.plannedStartEvent = event
        journal?.record(state)
        return false
    }

    /// Lệnh lên trang bật đầu tiên của mục lên màn được đầu tiên sau vị trí `position` của `plan`; `nil` khi hết.
    private func firstLiveable(in plan: ServicePlan, after position: Int) -> ShowCommand? {
        for item in plan.items[(position + 1)...] where item.isLiveable {
            let source = LiveSource.planItem(planID: plan.id, itemID: item.id)
            guard let sequence = provider.sequence(for: source),
                let first = sequence.slides.indices.first(where: { sequence.slides[$0].slide.enabled })
            else {
                continue
            }
            return .goLive(source, slideIndex: first)
        }
        return nil
    }

    /// Lên mục kế của mục chương trình `source`; nguồn ngoài chương trình hay mục cuối: `nil`.
    private func nextItemCommand(after source: LiveSource) -> ShowCommand? {
        guard case .planItem(let planID, let itemID) = source, let plan = provider.plan(planID),
            let position = plan.items.firstIndex(where: { $0.id == itemID })
        else {
            return nil
        }
        return firstLiveable(in: plan, after: position)
    }

    /// Ghi nhật ký; trong lúc chạy hành động theo trang hay tự sang trang thì đánh dấu `fromSlide`.
    private func record(_ event: ServiceLogEvent) {
        var event = event
        if runningSlideActions {
            event.fromSlide = true
        }
        log.record(event, planID: state.activePlanID)
    }

    // MARK: - Nhịp trang (TA.6)

    /// Nhịp nhanh của nhịp trang (TA.6 PR 2): giao diện gọi khoảng 10 lần mỗi giây khi ``ShowState/pageTiming`` khác
    /// `nil` (nhịp mỗi giây của đồng hồ quá thưa cho chữ lên trước tiếng hát 0,25 giây); nhịp mỗi giây cũng gọi. Tới mốc
    /// thì trang lên màn qua `send(.goLive)` như bấm tay, hành động theo trang vẫn chạy, Nhật ký buổi nhóm ghi
    /// `fromSlide`. `true` khi đã sang trang (cảnh đã xuất). Không có nhịp: trả ngay, gần như không tốn gì.
    @discardableResult public func tickPageTiming() -> Bool {
        let before = state.pageTiming
        reconcilePageTiming()
        guard let (sequence, index) = duePageTimingStep() else {
            if state.pageTiming != before {
                journal?.record(state)
            }
            return false
        }
        let wasRunning = runningSlideActions
        runningSlideActions = true
        drivingPageTiming = true
        defer {
            runningSlideActions = wasRunning
            drivingPageTiming = false
        }
        return send(.goLive(sequence.source, slideIndex: index)) == .applied
    }

    /// Bộ trình chiếu đang lên màn và chuỗi trang của nó. `nil`: không có trang, nguồn không còn, hay trang không thuộc
    /// bộ nào (Kinh Thánh, media).
    private func livePresentation() -> (id: UUID, sequence: SlideSequence)? {
        guard let live = state.live, let sequence = provider.sequence(for: live.source),
            sequence.slides.indices.contains(live.slideIndex), let id = sequence.slides[live.slideIndex].presentationID
        else {
            return nil
        }
        return (id, sequence)
    }

    /// Bật, tắt nhịp trang theo lớp Âm thanh và trang đang lên màn. Tắt khi bản nhạc dừng, mờ dần hay đổi lần phát,
    /// khi bộ khác lên màn (không tự bật lại cho lần phát đó). Tự bật khi thiết lập ``ShowSettings/followPageTiming``
    /// bật (mặc định tắt), không Tập dượt, bản nhạc của một nhịp đang phát và bộ của nhịp đang lên màn. Bài chưa lên màn thì không tự
    /// đưa lên.
    private func reconcilePageTiming() {
        if let run = state.pageTiming {
            guard let audio = state.audio, audio.playbackID == run.playbackID, audio.fadeOutUntil == nil else {
                state.pageTiming = nil
                return
            }
            if livePresentation()?.id != run.presentationID {
                declinedPageTimingPlayback = run.playbackID
                state.pageTiming = nil
            }
            return
        }
        guard state.settings.followPageTiming, !state.isRehearsal, let audio = state.audio, !audio.isPaused,
            audio.fadeOutUntil == nil, audio.playbackID != declinedPageTimingPlayback,
            let (presentationID, sequence) = livePresentation()
        else {
            return
        }
        if let checked = checkedPageTiming, checked.playbackID == audio.playbackID,
            checked.presentationID == presentationID
        {
            return
        }
        guard let track = provider.pageTimings(for: presentationID).first(where: { $0.mediaID == audio.mediaID })
        else {
            checkedPageTiming = (audio.playbackID, presentationID)
            return
        }
        state.pageTiming = PageTimingRun(
            trackID: track.id, presentationID: presentationID, playbackID: audio.playbackID,
            player: PageTimingPlayer(track: track, validSlides: PageTimingPlayer.steps(in: sequence)))
    }

    /// Mốc tới hạn theo vị trí bản nhạc: chuỗi trang và chỉ số trang cần lên màn. Cập nhật bộ phát trong trạng thái.
    /// Đóng băng: không cập nhật, bỏ Đóng băng thì theo lại đúng vị trí hiện tại.
    private func duePageTimingStep() -> (SlideSequence, Int)? {
        guard var run = state.pageTiming, !state.isFrozen, let audio = state.audio, audio.playbackID == run.playbackID
        else {
            return nil
        }
        let playing = !audio.isPaused && audio.fadeOutUntil == nil
        let step = run.player.update(position: audio.position(at: clock.now), isPlaying: playing)
        if run != state.pageTiming {
            state.pageTiming = run
        }
        guard let step, let live = state.live, let sequence = provider.sequence(for: live.source),
            let index = PageTimingPlayer.steps(in: sequence).firstIndex(of: step), index != live.slideIndex,
            sequence.slides[index].slide.enabled
        else {
            return nil
        }
        return (sequence, index)
    }

    /// Đưa trang theo nhịp lên ngay, trong lúc đang xử lý một lệnh (bật nhịp, theo lại): lệnh đó xuất cảnh.
    private func followPageTimingNow() {
        guard let (sequence, index) = duePageTimingStep() else {
            return
        }
        let wasRunning = runningSlideActions
        runningSlideActions = true
        drivingPageTiming = true
        defer {
            runningSlideActions = wasRunning
            drivingPageTiming = false
        }
        goLive(sequence, at: index)
    }

    /// Người trực tự đưa trang lên khi nhịp đang theo: mọi lần bấm tay đều tạm dừng tự chuyển (kể cả bấm lại đúng trang
    /// nhịp vừa đưa lên); bộ khác thì thôi theo.
    private func notePageTimingManual(_ sequence: SlideSequence, index: Int) {
        guard !drivingPageTiming, var run = state.pageTiming else {
            return
        }
        guard sequence.slides[index].presentationID == run.presentationID else {
            declinedPageTimingPlayback = run.playbackID
            state.pageTiming = nil
            return
        }
        run.player.pauseByUser()
        if run != state.pageTiming {
            state.pageTiming = run
        }
    }

    /// Bật nhịp `trackID` cho bộ đang lên màn, hoặc thôi theo (`nil`).
    private func setPageTiming(_ trackID: UUID?) -> CommandResult {
        guard let trackID else {
            guard let run = state.pageTiming else {
                return .ignored(.nothingLive)
            }
            declinedPageTimingPlayback = run.playbackID
            state.pageTiming = nil
            return .applied
        }
        guard let (presentationID, sequence) = livePresentation(), let audio = state.audio,
            audio.fadeOutUntil == nil,
            let track = provider.pageTimings(for: presentationID).first(where: { $0.id == trackID }),
            track.mediaID == audio.mediaID
        else {
            return .ignored(.notFound)
        }
        declinedPageTimingPlayback = nil
        state.pageTiming = PageTimingRun(
            trackID: track.id, presentationID: presentationID, playbackID: audio.playbackID,
            player: PageTimingPlayer(track: track, validSlides: PageTimingPlayer.steps(in: sequence)))
        followPageTimingNow()
        return .applied
    }

    // MARK: - Đồng hồ

    /// Lệnh Đồng hồ (TD.5). Đóng băng và Tập dượt không chặn: đồng hồ là công cụ của người trực, hình trên đầu ra vẫn
    /// đứng khi đóng băng. Lần xuất sau lệnh là cắt, không mờ chéo.
    private func applyTimer(_ command: ShowCommand) -> CommandResult {
        let now = clock.now
        switch command {
        case .setTimer(let slot, let setup):
            guard TimerState.slots.contains(slot), let valid = setup.validated else {
                return .ignored(.notFound)
            }
            state.timers[slot] = TimerState(setup: valid)
        case .startTimer(let slot):
            guard TimerState.slots.contains(slot), var timer = state.timers[slot] else {
                return .ignored(.notFound)
            }
            guard !timer.isRunning else {
                return .ignored(.nothingLive)
            }
            timer.startedAt = now
            state.timers[slot] = timer
        case .pauseTimer(let slot):
            guard TimerState.slots.contains(slot), var timer = state.timers[slot] else {
                return .ignored(.notFound)
            }
            guard timer.isRunning else {
                return .ignored(.nothingLive)
            }
            timer.accumulated = timer.elapsed(at: now)
            timer.startedAt = nil
            state.timers[slot] = timer
        case .resetTimer(let slot):
            guard TimerState.slots.contains(slot), var timer = state.timers[slot] else {
                return .ignored(.notFound)
            }
            timer.startedAt = nil
            timer.accumulated = 0
            state.timers[slot] = timer
        default:
            return .ignored(.notLiveable)
        }
        if let slot = command.timerSlot, state.ledCountdown?.slot == slot {
            // Đặt, chạy lại, về đầu: khối trở lại hiện số (TB.5).
            state.ledCountdown?.finishedText = false
            ledCountdownLastShown = nil
        }
        pendingTransition = .cut
        return .applied
    }

    // MARK: - Đếm ngược trên LED (TB.5)

    private func setLedCountdown(slot: Int?, style: UUID?) -> CommandResult {
        guard let slot else {
            guard state.ledCountdown != nil else {
                return .ignored(.nothingLive)
            }
            state.ledCountdown = nil
            ledCountdownLastShown = nil
            pendingTransition = .cut
            return .applied
        }
        guard TimerState.slots.contains(slot), let timer = state.timers[slot] else {
            return .ignored(.notFound)
        }
        let settings = state.settings
        let styleID: UUID
        if let style {
            guard settings.countdownStyle(style) != nil else {
                return .ignored(.notFound)
            }
            styleID = style
        } else {
            styleID = settings.resolvedCountdownStyle(settings.countdownSlotStyles[slot]).id
        }
        state.ledCountdown = LedCountdown(slot: slot, styleID: styleID)
        ledCountdownLastShown =
            timer.isTicking ? LedCountdownLayout.shownSeconds(timer, now: clock.now) : nil
        pendingTransition = .cut
        return .applied
    }

    /// Khi Đồng hồ của khối đếm ngược đi qua 0 (TB.5 mục 4): làm việc "Khi hết giờ" của kiểu một lần. Trả `true` khi
    /// trạng thái đổi.
    private func handleLedCountdownEnd() -> Bool {
        guard let led = state.ledCountdown, var timer = state.timers[led.slot], timer.countsDown, timer.isTicking
        else {
            ledCountdownLastShown = nil
            ledCountdownCatchUp = false
            return false
        }
        let shown = LedCountdownLayout.shownSeconds(timer, now: clock.now)
        var previous = ledCountdownLastShown
        if previous == nil, ledCountdownCatchUp { previous = 1 }
        ledCountdownCatchUp = false
        ledCountdownLastShown = shown
        guard let previous, previous > 0, shown <= 0 else {
            return false
        }
        let style = state.settings.resolvedCountdownStyle(led.styleID)
        func stopAtZero() {
            if case .countdown(let duration) = timer.setup {
                timer.accumulated = duration
                timer.startedAt = nil
                state.timers[led.slot] = timer
            }
        }
        switch style.end {
        case .overrun:
            return false
        case .hide:
            state.ledCountdown = nil
        case .hold:
            stopAtZero()
        case .text:
            stopAtZero()
            state.ledCountdown?.finishedText = true
        }
        ledCountdownLastShown = nil
        journal?.record(state)
        return true
    }

    // MARK: - Ghim media (khung Media)

    /// Ghim media vào lớp nền hoặc lớp phủ, hoặc bỏ ghim (`media` là `nil`). Ghim lại đúng media đang ghim thì giữ lần
    /// phát. Ghim media thay nguồn vào đang ghim và ngược lại; nền theo trang vẫn tính bên dưới để trả lại khi bỏ ghim.
    private func setLayerMedia(_ layer: LayerKind, media: MediaID?) -> CommandResult {
        guard LayerKind.pinnable.contains(layer) else {
            return .ignored(.notLiveable)
        }
        if let media {
            guard let url = provider.mediaURL(media) else {
                return .ignored(.notFound)
            }
            guard let kind = MediaKind(fileExtension: url.pathExtension), kind != .audio else {
                return .ignored(.notLiveable)
            }
        }
        let now = clock.now
        let current = state.layers[layer]
        if let media {
            if case .media(media, let since)? = current {
                let playbackID = SceneResolver.pinnedPlaybackID(media, since: since, layer: layer)
                guard state.endedPlaybacks.contains(playbackID) else {
                    // Clip còn đang chạy: giữ lần phát. Đang tạm dừng (T1.22) thì phát tiếp, không khởi động lại.
                    state.releasedBackgroundOverride = nil
                    if state.isLayerMediaPaused(layer), !state.isRehearsal {
                        return setLayerMediaPaused(layer, paused: false)
                    }
                    return .applied
                }
                // Bấm lại clip đã hết: phát lại từ đầu (lần phát mới).
                state.endedPlaybacks.remove(playbackID)
                state.layers[layer] = .media(media, startedAt: now)
                state.releasedBackgroundOverride = nil
                record(ServiceLogEvent(at: now, type: .layerMedia, layer: layer, mediaID: media))
                return .applied
            }
            if layer == .background, !state.isBackgroundPinned {
                // Nguồn vào nằm ở lớp Zoom riêng (T1.25): ghim media vào nền không gỡ Zoom.
                state.backgroundUnderInput = current
            }
            state.layers[layer] = .media(media, startedAt: now)
        } else {
            guard case .media? = current else {
                return .ignored(.nothingLive)
            }
            if layer == .background {
                state.layers[.background] = state.backgroundUnderInput
                state.backgroundUnderInput = nil
            } else {
                state.layers[layer] = nil
            }
        }
        state.releasedBackgroundOverride = nil
        record(ServiceLogEvent(at: now, type: .layerMedia, layer: layer, mediaID: media))
        return .applied
    }

    /// Sang mục khác mà trang lên màn có nền riêng: nhả nền ghim để trang hiện đúng nền của nó; giao diện mời "Ghim
    /// lại" (``ShowState/releasedBackgroundOverride``).
    private func releasePinnedBackground(for slide: Slide, sourceChanged: Bool) {
        guard sourceChanged else {
            return
        }
        state.releasedBackgroundOverride = nil
        guard slide.background.kind != .none else {
            return
        }
        switch state.layers[.background] {
        case .media(let media, _)?:
            state.layers[.background] = state.backgroundUnderInput
            state.backgroundUnderInput = nil
            state.releasedBackgroundOverride = media
            record(ServiceLogEvent(at: clock.now, type: .layerMedia, layer: .background))
        case .input(let ref)?:
            // Nguồn vào ở nền (T1.27): nhả để trang hiện nền riêng; không mời "Ghim lại" (chỉ dành cho media).
            state.layers[.background] = state.backgroundUnderInput
            state.backgroundUnderInput = nil
            record(
                ServiceLogEvent(at: clock.now, type: .inputLive, layer: .background, enabled: false, inputID: ref.id))
        default:
            break
        }
    }

    // MARK: - Khi phát hết (T1.19)

    /// Các video đang trên màn, theo trạng thái và cảnh vừa dựng.
    private func livePlaybacks() -> [LivePlayback] {
        let scenes = [lastResolvedProgram, lastResolvedBroadcast].compactMap { $0 }
        return SceneResolver.livePlaybacks(state: state, provider: provider, scenes: scenes)
    }

    /// Bộ phát báo một lần phát đã hết hoặc hỏng hẳn. Mỗi lần gửi làm tối đa một bước, không đệ quy: bước kế chỉ tới
    /// khi bộ phát báo lần nữa. Hỏng thì tầng lớp không làm gì (tệp hỏng không kéo theo chuỗi tự chạy); trang đang chờ
    /// video hết thì sang sau tối đa ``failedMediaAdvance`` giây.
    private func mediaDidEnd(_ playbackID: UUID, failed: Bool) -> CommandResult {
        guard !state.endedPlaybacks.contains(playbackID),
            let playback = livePlaybacks().first(where: { $0.playbackID == playbackID })
        else {
            // Tín hiệu cũ, bản xem trước, clip đã bị thay, hoặc báo lần hai.
            return .ignored(.nothingLive)
        }
        let now = clock.now
        var done = playback.endAction
        if failed {
            state.endedPlaybacks.insert(playbackID)
            if isPageVideo(playback), var auto = state.autoAdvance, auto.onMediaEnd {
                if let dueAt = auto.dueAt {
                    auto.dueAt = min(dueAt, now.addingTimeInterval(Self.failedMediaAdvance))
                } else {
                    auto.remaining = min(auto.remaining, Self.failedMediaAdvance)
                }
                state.autoAdvance = auto
            }
            recordMediaEnd(playback, action: nil, failed: true)
            return .applied
        }
        switch playback.place {
        case .pinned(let layer):
            switch playback.endAction {
            case .loop:
                // Bộ phát không báo hết cho video lặp; nếu tới thì bỏ qua.
                return .ignored(.nothingLive)
            case .hold:
                state.endedPlaybacks.insert(playbackID)
            case .clear:
                releasePinned(layer)
                let duration = state.settings.clearFade(nil)
                if duration > 0 {
                    state.lastClear = LayerClear(layer: layer, at: now, duration: duration)
                    pendingTransition = TransitionSpec(kind: .dissolve, duration: duration)
                } else {
                    pendingTransition = .cut
                }
            case .cue(let target):
                if canCue(target, since: playback.startedAt, now: now) {
                    // Nền ghim vẫn là nền ghim: nền theo trang nằm dưới giữ nguyên.
                    state.layers[layer] = .media(target, startedAt: now)
                } else {
                    // Không phát tiếp được: giữ khung cuối, cảnh báo ở màn điều khiển.
                    state.endedPlaybacks.insert(playbackID)
                    state.failedEndCue[layer] = target
                    done = .hold
                }
            }
        case .pageBackground, .slideElement:
            state.endedPlaybacks.insert(playbackID)
            if isPageVideo(playback), var auto = state.autoAdvance, auto.onMediaEnd {
                if auto.isPaused {
                    auto.mediaEnded = true
                } else {
                    auto.dueAt = now
                    advanceAfterMediaEnd = true
                }
                state.autoAdvance = auto
            }
        }
        recordMediaEnd(playback, action: done, failed: false)
        return .applied
    }

    /// "Phát tiếp…" chạy được: đích còn, là ảnh hoặc video, và clip nguồn đã ở trên lớp ít nhất ``minimumCueAge``.
    private func canCue(_ target: MediaID, since: Date, now: Date) -> Bool {
        guard let url = provider.mediaURL(target), let kind = MediaKind(fileExtension: url.pathExtension),
            kind != .audio
        else {
            return false
        }
        return now.timeIntervalSince(since) >= Self.minimumCueAge
    }

    /// Bỏ media ghim ở `layer`: nền trở về theo trang, lớp phủ trống.
    private func releasePinned(_ layer: LayerKind) {
        if layer == .background {
            state.layers[.background] = state.backgroundUnderInput
            state.backgroundUnderInput = nil
        } else {
            state.layers[layer] = nil
        }
    }

    /// Lần phát là "video của trang" đang chiếu (trang có hẹn giờ chờ video hết).
    private func isPageVideo(_ playback: LivePlayback) -> Bool {
        guard let live = state.live, state.autoAdvance?.slideID == live.slideID else {
            return false
        }
        let page = SceneResolver.pageVideo(in: livePlaybacks(), slideID: live.slideID)
        return page?.playbackID == playback.playbackID
    }

    private func recordMediaEnd(_ playback: LivePlayback, action: EndAction?, failed: Bool) {
        var layer: LayerKind?
        switch playback.place {
        case .pinned(let kind):
            layer = kind
        case .pageBackground:
            layer = .background
        case .slideElement:
            layer = .slide
        }
        var event = ServiceLogEvent(at: clock.now, type: .mediaEnd, layer: layer, mediaID: playback.mediaID)
        event.endAction = action
        event.failed = failed ? true : nil
        record(event)
    }

    /// Phát lại từ đầu media đang ghim ở `layer`: lần phát mới (mốc bắt đầu là bây giờ), cắt ngay không hoà tan.
    private func restartLayerMedia(_ layer: LayerKind) -> CommandResult {
        guard LayerKind.pinnable.contains(layer) else {
            return .ignored(.notLiveable)
        }
        guard case .media(let media, let since)? = state.layers[layer] else {
            return .ignored(.nothingLive)
        }
        let now = clock.now
        state.endedPlaybacks.remove(SceneResolver.pinnedPlaybackID(media, since: since, layer: layer))
        // Cùng mốc thời gian (bấm hai lần trong một nhịp đồng hồ): lùi nhẹ để vẫn là lần phát mới.
        let start = now > since ? now : since.addingTimeInterval(0.001)
        state.layers[layer] = .media(media, startedAt: start)
        pendingTransition = .cut
        record(ServiceLogEvent(at: now, type: .layerMedia, layer: layer, mediaID: media))
        return .applied
    }

    /// Tạm dừng hoặc phát tiếp video ghim ở `layer` (T1.22). Chỉ đổi mốc thời gian của lớp; lần phát giữ nguyên nên
    /// bộ phát không nạp lại. Phát tiếp khi Tập dượt bị giữ lại như lớp Âm thanh (video có thể phát tiếng).
    private func setLayerMediaPaused(_ layer: LayerKind, paused: Bool) -> CommandResult {
        guard LayerKind.pinnable.contains(layer) else {
            return .ignored(.notLiveable)
        }
        guard case .media(let id, let since)? = state.layers[layer], let url = provider.mediaURL(id),
            SceneResolver.isVideo(url)
        else {
            return .ignored(.nothingLive)
        }
        let playbackID = SceneResolver.pinnedPlaybackID(id, since: since, layer: layer)
        guard !state.endedPlaybacks.contains(playbackID) else {
            // Clip đã hết, đang giữ khung cuối: muốn xem lại thì Phát lại.
            return .ignored(.nothingLive)
        }
        let now = clock.now
        let current =
            state.transport(of: layer)
            ?? LayerTransport(playbackID: playbackID, startedAt: since, offset: 0, isPaused: false)
        guard current.isPaused != paused else {
            return .applied
        }
        guard paused || !state.isRehearsal else {
            return .ignored(.rehearsal)
        }
        let position = current.position(at: now)
        state.layerTransport[layer] = LayerTransport(
            playbackID: playbackID, startedAt: now, offset: position, isPaused: paused, seekID: current.seekID)
        pendingTransition = .cut
        var event = ServiceLogEvent(at: now, type: .layerPause, layer: layer, enabled: paused, mediaID: id)
        event.position = position
        record(event)
        return .applied
    }

    /// Tua video ghim ở `layer` (T1.24). Chỉ đổi mốc thời gian và mã lần tua; lần phát giữ nguyên nên bộ phát không
    /// nạp lại, chỉ tua. Clip đã hết (đứng ở khung cuối) thì sống lại ở trạng thái tạm dừng tại điểm tua, để không tự
    /// bật tiếng; bấm Phát tiếp mới chạy.
    private func seekLayerMedia(_ layer: LayerKind, to target: Double) -> CommandResult {
        guard LayerKind.pinnable.contains(layer), target.isFinite else {
            return .ignored(.notLiveable)
        }
        guard case .media(let id, let since)? = state.layers[layer], let url = provider.mediaURL(id),
            SceneResolver.isVideo(url)
        else {
            return .ignored(.nothingLive)
        }
        let playbackID = SceneResolver.pinnedPlaybackID(id, since: since, layer: layer)
        let now = clock.now
        let ended = state.endedPlaybacks.contains(playbackID)
        let from = state.pinnedPosition(layer, at: now)
        let current = state.transport(of: layer)
        let paused = ended || (current?.isPaused ?? false)
        let position = max(0, target)
        if ended {
            state.endedPlaybacks.remove(playbackID)
        }
        // Mã tua tất định (cùng lệnh, cùng giờ thì cùng mã: máy con và bản chạy lại nhật ký khớp nhau), luôn khác mã
        // trước nhờ gộp mã cũ vào.
        let seekID = UUID(
            hashing: "seek:\(playbackID.uuidString):\(current?.seekID?.uuidString ?? "-"):"
                + "\(now.timeIntervalSinceReferenceDate.bitPattern):\(position.bitPattern)")
        state.layerTransport[layer] = LayerTransport(
            playbackID: playbackID, startedAt: now, offset: position, isPaused: paused, seekID: seekID)
        pendingTransition = .cut
        var event = ServiceLogEvent(at: now, type: .layerSeek, layer: layer, mediaID: id)
        event.position = position
        event.fromPosition = from
        record(event)
        return .applied
    }

    /// Đổi ý tại chỗ cho clip đang ghim (dải lớp). Không khởi động lại clip: chỉ cờ lặp của lần phát đổi.
    private func setLayerEndAction(_ layer: LayerKind, _ action: EndAction?) -> CommandResult {
        guard LayerKind.pinnable.contains(layer) else {
            return .ignored(.notLiveable)
        }
        guard case .media(let id, _)? = state.layers[layer], let url = provider.mediaURL(id), SceneResolver.isVideo(url)
        else {
            return .ignored(.nothingLive)
        }
        let normalized = action?.normalized(for: id)
        guard state.layerEndOverride[layer] != normalized else {
            return .ignored(.nothingLive)
        }
        state.layerEndOverride[layer] = normalized
        return .applied
    }

    /// Nội dung lớp Nền hoặc Lớp phủ đổi: cảnh báo "Phát tiếp…" của lớp đó mất; đổi ý tại chỗ mất khi media ghim đổi
    /// (bấm lại clip đã hết để phát lại thì giữ).
    private func forgetEndSettings(layersBefore: [LayerKind: LayerState]) {
        for layer in LayerKind.pinnable where state.layers[layer] != layersBefore[layer] {
            state.failedEndCue[layer] = nil
            if Self.pinnedMedia(state.layers[layer]) != Self.pinnedMedia(layersBefore[layer])
                || Self.pinnedMedia(state.layers[layer]) == nil
            {
                state.layerEndOverride[layer] = nil
            }
        }
    }

    private static func pinnedMedia(_ layer: LayerState?) -> MediaID? {
        if case .media(let id, _)? = layer {
            return id
        }
        return nil
    }

    /// Mốc tạm dừng của lần phát không còn ghim (đổi media, bỏ ghim, F1, Phát lại) hoặc đã hết thì bỏ (T1.22).
    private func pruneLayerTransport() {
        guard !state.layerTransport.isEmpty else {
            return
        }
        let kept = state.layerTransport.filter { layer, transport in state.transport(of: layer) == transport }
        if kept != state.layerTransport {
            state.layerTransport = kept
        }
    }

    /// Lần phát đã hết mà rời màn thì quên.
    private func pruneEndedPlaybacks() {
        guard !state.endedPlaybacks.isEmpty else {
            return
        }
        let live = Set(livePlaybacks().map(\.playbackID))
        let kept = state.endedPlaybacks.intersection(live)
        if kept != state.endedPlaybacks {
            state.endedPlaybacks = kept
        }
    }

    // MARK: - Lớp Âm thanh

    /// Lệnh lớp Âm thanh. Đóng băng không ảnh hưởng; Tập dượt giữ lại lệnh làm phát ra tiếng (phát, phát tiếp).
    private func applyAudio(_ command: ShowCommand) -> CommandResult {
        let now = clock.now
        switch command {
        case .playAudio(let mediaID, let loop):
            guard provider.mediaURL(mediaID) != nil else {
                return .ignored(.notFound)
            }
            guard isAudio(mediaID) else {
                return .ignored(.notLiveable)
            }
            guard !state.isRehearsal else {
                return .ignored(.rehearsal)
            }
            startAudio(mediaID, loop: loop, autoPlayItemID: nil, crossfade: true)
        case .setAudioPaused(let paused):
            guard var audio = state.audio else {
                return .ignored(.nothingLive)
            }
            guard paused || !state.isRehearsal else {
                return .ignored(.rehearsal)
            }
            if audio.isPaused != paused {
                audio.offset = audio.position(at: now)
                audio.startedAt = now
                audio.isPaused = paused
                state.audio = audio
            }
        case .stopAudio(let fade):
            guard state.audio != nil || !state.audioQueue.isEmpty else {
                return .ignored(.nothingLive)
            }
            state.audioQueue = []
            if let audio = state.audio {
                record(ServiceLogEvent(at: now, type: .audioStop, mediaID: audio.mediaID))
            }
            fadeOutAudio(fade)
        case .seekAudio(let position):
            guard var audio = state.audio else {
                return .ignored(.nothingLive)
            }
            // TR.1: vị trí không phải số hữu hạn (từ remote hay tệp hỏng) thì bỏ qua, không để mốc phát vô cực.
            guard position.isFinite else {
                return .ignored(.notLiveable)
            }
            audio.offset = max(0, position)
            audio.startedAt = now
            state.audio = audio
        case .setAudioQueue(let queue):
            let playable = queue.filter { isAudio($0) }
            state.audioQueue = Array(playable.prefix(ShowState.maxAudioQueue))
        case .advanceAudio(let playbackID):
            guard let audio = state.audio, audio.playbackID == playbackID else {
                return .ignored(.nothingLive)
            }
            advanceAudio(after: audio)
        default:
            return .ignored(.notLiveable)
        }
        return .applied
    }

    /// Bản đang phát đã hết: lấy bản đầu hàng chờ (không mờ chéo); bật lặp thì bản vừa hết xuống cuối hàng, hàng
    /// trống thì phát lại chính nó. Đang mờ dần, hoặc hết hàng mà không lặp: lớp trống.
    private func advanceAudio(after audio: AudioLayerState) {
        guard audio.fadeOutUntil == nil else {
            state.audio = nil
            return
        }
        if !state.audioQueue.isEmpty {
            let next = state.audioQueue.removeFirst()
            if audio.loop {
                state.audioQueue.append(audio.mediaID)
            }
            startAudio(next, loop: audio.loop, autoPlayItemID: nil, crossfade: false)
        } else if audio.loop {
            // Lặp lại chính bản đó: không ghi thêm dòng "phát" vào Nhật ký buổi nhóm mỗi vòng (tệp 4 giây là 15 dòng
            // mỗi phút, nhật ký ghi trọn lại mỗi 5 giây, dò lỗi 25/12, B3).
            startAudio(
                audio.mediaID, loop: true, autoPlayItemID: audio.autoPlayItemID, crossfade: false, logged: false)
        } else {
            state.audio = nil
        }
    }

    /// Bắt đầu một lần phát mới. `crossfade`: thay bản đang phát bằng mờ chéo.
    private func startAudio(
        _ mediaID: MediaID, loop: Bool, autoPlayItemID: UUID?, crossfade: Bool, logged: Bool = true
    ) {
        let now = clock.now
        if crossfade, state.audio != nil {
            pendingCrossfade = Self.audioCrossfade
        }
        state.audio = AudioLayerState(mediaID: mediaID, startedAt: now, loop: loop, autoPlayItemID: autoPlayItemID)
        if logged {
            record(ServiceLogEvent(at: now, type: .audioPlay, itemID: autoPlayItemID, mediaID: mediaID))
        }
    }

    /// Thời lượng mờ dần âm thanh tối đa.
    static let maxAudioFade: TimeInterval = 60

    /// Mờ dần rồi để lớp trống; `fade` không dương, không hữu hạn hoặc đang tạm dừng thì cắt ngay. Không đụng hàng
    /// chờ.
    private func fadeOutAudio(_ fade: Double) {
        guard var audio = state.audio else {
            return
        }
        guard fade.isFinite, fade > 0, !audio.isPaused else {
            state.audio = nil
            return
        }
        // TR.1: thời lượng mờ quá lớn (remote gửi sai) cũng phải kết thúc trong một phút.
        let until = clock.now.addingTimeInterval(min(fade, Self.maxAudioFade))
        audio.fadeOutUntil = min(audio.fadeOutUntil ?? until, until)
        state.audio = audio
    }

    /// Media có trong thư viện và là tệp âm thanh (theo phần mở rộng).
    private func isAudio(_ mediaID: MediaID) -> Bool {
        guard let url = provider.mediaURL(mediaID) else {
            return false
        }
        return MediaKind(fileExtension: url.pathExtension) == .audio
    }

    /// Mờ dần đã xong: lớp trống.
    private func expireAudioFade() {
        guard let until = state.audio?.fadeOutUntil, until <= clock.now else {
            return
        }
        state.audio = nil
        deliverAudio()
    }

    /// Nhạc của mục khi lên màn (gọi trong `goLive`): rời mục đã tự phát nhạc thì nhạc đó mờ dần; vào mục khác có
    /// nhạc tự phát thì phát nó (thay bản đang phát bằng mờ chéo). Vẫn trong cùng mục thì không làm gì. Tập dượt: không
    /// mờ, không phát.
    private func followItemAudio(entering itemID: UUID?, planID: UUID?, previousItemID: UUID?) {
        // L14 (Phuoc chốt 26/12): Tập dượt không đụng nhạc hội trường, kể cả mờ nhạc tự phát của mục vừa rời.
        if let owner = state.audio?.autoPlayItemID, owner != itemID, state.audio?.fadeOutUntil == nil,
            !state.isRehearsal
        {
            fadeOutAudio(state.settings.audioFadeDuration)
        }
        guard let itemID, let planID, itemID != previousItemID, !state.isRehearsal else {
            return
        }
        guard let audio = provider.plan(planID)?.items.first(where: { $0.id == itemID })?.audio, audio.autoPlay,
            isAudio(audio.mediaID)
        else {
            return
        }
        startAudio(audio.mediaID, loop: audio.loop, autoPlayItemID: itemID, crossfade: true)
    }

    /// Vào mục chương trình có Cảnh riêng: đổi Cảnh đầu ra chính cùng lúc với trang đầu tiên của mục. Chạy trước hành
    /// động của trang, nên trang có `setLook` riêng vẫn thắng. Cảnh không còn thì bỏ qua, giữ cảnh đang chiếu.
    private func followItemLook(entering itemID: UUID?, planID: UUID?, previousItemID: UUID?) {
        guard let itemID, let planID, itemID != previousItemID,
            let lookID = provider.plan(planID)?.items.first(where: { $0.id == itemID })?.lookID
        else {
            return
        }
        programLookChosen = true
        if state.looks[.program] != lookID {
            _ = setLook(.program, lookID: lookID)
        }
    }

    // MARK: - Cảnh đi kèm (T1.31)

    /// Bài `source` sắp lên màn: bài trước trả Cảnh. Trả về Cảnh đi kèm bài này sẽ đặt; `nil` khi vẫn trong bài, chiếu
    /// trần (⌥), mục có Cảnh riêng, hay Cảnh đã xoá.
    private func attachedLookOnEntering(
        _ source: LiveSource, previous: LiveSource?, runActions: Bool
    ) -> UUID? {
        for record in state.attachedLooks where record.owner != .source(source) {
            if case .source = record.owner {
                state.releaseAttachedLook(record.owner, isKnown: provider.hasLook)
            }
        }
        guard source != previous, runActions, !ignoresAttachedLook,
            !state.attachedLooks.contains(where: { $0.owner == .source(source) }),
            let lookID = provider.attachedLook(of: source), provider.hasLook(lookID)
        else {
            return nil
        }
        if case .planItem(let planID, let itemID) = source {
            let item = provider.plan(planID)?.items.first { $0.id == itemID }
            if item?.setsProgramLook(macro: { [provider] in provider.macro($0) }) == true {
                return nil
            }
        }
        return lookID
    }

    /// Media ở lớp ghim đổi (mọi đường: bấm, xoá, phát hết, phát tiếp, trả lại khi rời mục): media rời lớp trả Cảnh,
    /// media lên đặt Cảnh đi kèm của nó, trừ khi chính lệnh này đã tự chọn Cảnh.
    private func followLayerLooks(layersBefore: [LayerKind: LayerState]) {
        let changed = LayerKind.pinnable.filter {
            Self.pinnedMedia(state.layers[$0]) != Self.pinnedMedia(layersBefore[$0])
        }
        for layer in changed {
            state.releaseAttachedLook(.layer(layer), isKnown: provider.hasLook)
        }
        guard !programLookChosen, !ignoresAttachedLook else {
            return
        }
        for layer in changed {
            if let media = Self.pinnedMedia(state.layers[layer]), let lookID = provider.attachedLook(of: media),
                provider.hasLook(lookID)
            {
                state.applyAttachedLook(lookID, owner: .layer(layer))
            }
        }
    }

    /// Ghi nhật ký một lần khi Cảnh đi kèm làm Màn LED đổi Cảnh.
    private func logAttachedLook(lookBefore: UUID?) {
        guard let lookID = state.looks[.program], lookID != lookBefore, lookID != programLookLogged,
            let look = OutputLook.builtIn(id: lookID, canvas: .fullHD) ?? provider.look(lookID)
        else {
            return
        }
        record(ServiceLogEvent(at: clock.now, type: .setLook, target: .program, lookID: lookID, lookName: look.name))
    }

    /// Giao lớp Âm thanh cho bộ phát khi nó đổi.
    private func deliverAudio() {
        let crossfade = pendingCrossfade
        pendingCrossfade = 0
        guard state.audio != deliveredAudio else {
            return
        }
        deliveredAudio = state.audio
        audioSink?.audioDidChange(state.audio, crossfade: crossfade)
    }

    // MARK: - Tiếng media

    /// Tắt hoặc bật lại tiếng media. Không có video nào đang lên màn thì bỏ qua; đang đóng băng thì bỏ qua.
    private func setMediaMuted(_ enabled: Bool) -> CommandResult {
        guard !state.isFrozen else {
            return .ignored(.frozen)
        }
        guard !liveVideos().isEmpty else {
            return .ignored(.nothingLive)
        }
        state.mediaMuted = enabled
        record(ServiceLogEvent(at: clock.now, type: .mediaMuted, enabled: enabled))
        return .applied
    }

    /// Các lần phát video đang lên màn, mỗi lần một khoá: video nền theo nguồn và media (như cách `SceneResolver` giữ
    /// `playbackID`), video trong trang theo phần tử và lúc trang lên màn. Khoá mới xuất hiện là video mới bắt đầu.
    private func liveVideos() -> Set<String> {
        var keys: Set<String> = []
        if case .background(let value, let origin)? = state.layers[.background], value.kind == .media,
            let mediaID = value.mediaID,
            let url = provider.mediaURL(mediaID), SceneResolver.isVideo(url)
        {
            keys.insert("background:\(origin.uuidString):\(mediaID.rawValue)")
        }
        for kind in LayerKind.pinnable {
            guard case .media(let mediaID, let since)? = state.layers[kind], let url = provider.mediaURL(mediaID),
                SceneResolver.isVideo(url)
            else {
                continue
            }
            keys.insert("\(kind.rawValue):\(mediaID.rawValue):\(SceneResolver.stamp(since))")
        }
        guard case .slide(let slideID)? = state.layers[.slide], let live = state.live,
            let sequence = provider.sequence(for: live.source), let index = sequence.index(of: live),
            sequence.slides[index].slide.id == slideID
        else {
            return keys
        }
        for case .video(let video) in sequence.slides[index].slide.elements {
            guard provider.mediaURL(video.mediaID) != nil else {
                continue
            }
            keys.insert("video:\(video.id.uuidString):\(SceneResolver.stamp(live.wentLiveAt))")
        }
        return keys
    }

    // MARK: - Nguồn vào

    /// Bật: ghim nguồn vào lớp Zoom (T1.25; vùng cắt lấy từ `provider`), thay nguồn đang ghim nếu có. Tắt: bỏ ghim,
    /// lớp Zoom trống. Lớp nền không bị đụng tới: nền theo trang, media ghim vẫn chạy bên dưới.
    private func setInputLive(_ id: InputSourceID, enabled: Bool) -> CommandResult {
        if enabled {
            guard let ref = provider.inputRef(for: id) else {
                return .ignored(.notFound)
            }
            // Một nguồn một lớp (T1.27): nguồn đang ở Nền hay Lớp phủ thì rời lớp đó.
            removeInput(id, from: [.background, .overlay])
            // Bật nguồn toàn màn thay dải (TB.6: dải và Zoom toàn màn dùng chung lớp Zoom).
            state.zoomRibbon = false
            state.pinnedInput = ref
            state.layers[.zoom] = .input(ref)
            if id.isZoom {
                applyZoomLook()
            } else {
                // Nguồn khác thay chỗ Zoom: Zoom đã rời Màn LED.
                restoreZoomLook()
            }
        } else {
            guard state.pinnedInput?.id == id else {
                return .ignored(.nothingLive)
            }
            state.pinnedInput = nil
            state.layers[.zoom] = nil
            state.zoomRibbon = false
            restoreZoomLook()
        }
        record(ServiceLogEvent(at: clock.now, type: .inputLive, enabled: enabled, inputID: id))
        return .applied
    }

    /// Nguồn vào lên lớp `layer` hoặc rời lớp đó (T1.27). Lớp Zoom đi đường ``setInputLive(_:enabled:)``. Nền: nền
    /// theo trang (hay media ghim đang thay) không giữ, nền theo trang nằm ở ``ShowState/backgroundUnderInput`` để trả
    /// lại khi gỡ. Một nguồn chỉ ở một lớp.
    private func setLayerInput(_ layer: LayerKind, id: InputSourceID?) -> CommandResult {
        switch layer {
        case .zoom:
            if let id {
                return setInputLive(id, enabled: true)
            }
            guard let pinned = state.pinnedInput else {
                return .ignored(.nothingLive)
            }
            return setInputLive(pinned.id, enabled: false)
        case .background, .overlay:
            break
        default:
            return .ignored(.notLiveable)
        }
        guard let id else {
            guard case .input(let ref)? = state.layers[layer] else {
                return .ignored(.nothingLive)
            }
            releasePinned(layer)
            record(ServiceLogEvent(at: clock.now, type: .inputLive, layer: layer, enabled: false, inputID: ref.id))
            return .applied
        }
        guard let ref = provider.inputRef(for: id) else {
            return .ignored(.notFound)
        }
        if case .input(let current)? = state.layers[layer], current.id == id {
            return .applied
        }
        // Một nguồn một lớp: rời lớp Zoom và lớp hình còn lại.
        if state.pinnedInput?.id == id {
            state.pinnedInput = nil
            state.layers[.zoom] = nil
            state.zoomRibbon = false
            restoreZoomLook()
        }
        removeInput(id, from: [layer == .background ? .overlay : .background])
        if layer == .background, !state.isBackgroundPinned {
            state.backgroundUnderInput = state.layers[.background]
        }
        state.layers[layer] = .input(ref)
        state.releasedBackgroundOverride = nil
        record(ServiceLogEvent(at: clock.now, type: .inputLive, layer: layer, enabled: true, inputID: id))
        return .applied
    }

    /// Gỡ nguồn `id` khỏi các lớp hình `layers` (Nền, Lớp phủ) nếu nguồn đang ở đó; nền trở về nền theo trang.
    private func removeInput(_ id: InputSourceID, from layers: [LayerKind]) {
        for layer in layers {
            if case .input(let ref)? = state.layers[layer], ref.id == id {
                releasePinned(layer)
            }
        }
    }

    /// Dải Zoom dưới màn LED (TB.6). Bật: lớp Zoom đang có luồng Zoom qua Cầu nối thì giữ luồng đó (dải dựng từ cùng
    /// phòng), không thì ghim Sân khấu Zoom; Cảnh Màn LED không đổi (Cảnh khi bật Zoom đã đổi thì trả lại). Tắt: gỡ
    /// lớp Zoom.
    private func setZoomRibbon(_ enabled: Bool) -> CommandResult {
        guard enabled else {
            guard state.zoomRibbon, let pinned = state.pinnedInput else {
                return .ignored(.nothingLive)
            }
            return setInputLive(pinned.id, enabled: false)
        }
        let current = state.pinnedInput.flatMap { $0.id.zoomFeed != nil ? $0 : nil }
        guard let ref = current ?? provider.inputRef(for: .zoomFeed(.stage)) else {
            return .ignored(.notFound)
        }
        // L13: một nguồn một lớp (T1.27). Sân khấu đang ở Nền hay Lớp phủ thì rời lớp đó, như khi ghim ở lớp Zoom.
        removeInput(ref.id, from: [.background, .overlay])
        state.pinnedInput = ref
        state.layers[.zoom] = .input(ref)
        state.zoomRibbon = true
        restoreZoomLook()
        record(ServiceLogEvent(at: clock.now, type: .inputLive, enabled: true, inputID: .zoomFeed(.ribbon)))
        return .applied
    }

    /// Bật Zoom: Màn LED đổi sang Cảnh khi bật Zoom (nếu đã chọn) và ghi Cảnh cũ để trả lại. Đã có bản ghi (đổi từ
    /// cửa sổ Zoom sang Sân khấu) thì giữ bản ghi cũ. Cảnh đã xoá thì bỏ qua, Zoom vẫn lên.
    private func applyZoomLook() {
        guard let lookID = state.settings.zoomLookID, state.zoomLookRestore == nil else {
            return
        }
        let previous = state.looks[.program]
        guard previous != lookID, setLook(.program, lookID: lookID) == .applied else {
            return
        }
        state.zoomLookRestore = ZoomLookRestore(previousLookID: previous, lookID: lookID)
    }

    /// Tắt Zoom: trả Màn LED về Cảnh trước khi bật Zoom, chỉ khi Màn LED vẫn ở Cảnh Zoom.
    private func restoreZoomLook() {
        guard state.zoomLookRestore != nil else {
            return
        }
        let look = state.unlinkProgramLook(.zoom)
        state.zoomLookRestore = nil
        guard case .top(let before) = look else {
            return
        }
        if let previous = before, setLook(.program, lookID: previous) == .applied {
            return
        }
        state.looks[.program] = nil
    }

    /// Bước "Bật Zoom" của hành động và Thao tác nhanh (`setInputLive(.zoomWindow, …)`) nghĩa là "nguồn Zoom": đã vào
    /// phòng bằng Cầu nối thì dùng Sân khấu, rồi người đang nói, rồi hình chụp cửa sổ Zoom. Tắt thì gỡ nguồn Zoom nào
    /// đang lên.
    private func zoomActionCommand(enabled: Bool) -> ShowCommand {
        if enabled {
            let order: [InputSourceID] = [.zoomFeed(.stage), .zoomFeed(.speaker), .zoomWindow]
            let id = order.first { provider.inputRef(for: $0) != nil } ?? .zoomWindow
            return .setInputLive(id, true)
        }
        if let live = state.pinnedInput?.id, live.isZoom {
            return .setInputLive(live, false)
        }
        return .setInputLive(.zoomWindow, false)
    }

    /// Sửa nền theo trang: đang ghim media ở lớp nền thì sửa nền nằm dưới, không thì sửa lớp nền.
    private func updatePageBackground(_ body: (inout LayerState?) -> Void) {
        if state.isBackgroundPinned {
            body(&state.backgroundUnderInput)
        } else {
            body(&state.layers[.background])
        }
    }

    // MARK: - Phụ đề

    /// Lệnh phụ đề. Bật, tắt, tạm dừng ghi nhật ký khi trạng thái thật sự đổi (không ghi nội dung phụ đề).
    private func applyCaptions(_ command: ShowCommand) -> CommandResult {
        switch command {
        case .setCaptionsRunning(let enabled):
            if state.captions.isRunning != enabled {
                record(ServiceLogEvent(at: clock.now, type: enabled ? .captionsStart : .captionsStop))
            }
            state.captions.isRunning = enabled
            if !enabled {
                // Tắt phiên dịch thì cũng bỏ tạm dừng, để lần bật sau nhận khung ngay.
                state.captions.isPaused = false
                state.captions.frame = CaptionFrameSnapshot()
            }
        case .setCaptionsPaused(let enabled):
            if state.captions.isPaused != enabled {
                record(ServiceLogEvent(at: clock.now, type: .captionsPause, enabled: enabled))
            }
            state.captions.isPaused = enabled
            if enabled {
                state.captions.frame = CaptionFrameSnapshot()
            }
        case .setCaptionsVisible(let target, let visible):
            if visible {
                state.captions.visible.insert(target)
            } else {
                state.captions.visible.remove(target)
            }
        case .setCaptionLanguage(let target, let language):
            state.captions.language[target] = language
        case .setCaptionStyle(let target, let style):
            state.captions.style[target] = style
        case .updateCaptions(let frame):
            guard state.captions.isRunning, !state.captions.isPaused else {
                return .ignored(.notLiveable)
            }
            state.captions.frame = frame
        case .clearCaptions:
            state.captions.frame = CaptionFrameSnapshot()
        default:
            return .ignored(.notLiveable)
        }
        return .applied
    }

    /// Đổi Cảnh đầu ra. Đang Đóng băng thì trạng thái đổi, đầu ra giữ hình tới khi bỏ Đóng băng; xem trước đổi ngay.
    private func setLook(_ target: OutputTarget, lookID: UUID) -> CommandResult {
        if target == .stage && lookID == StageLayout.promptLookID {
            state.looks[.stage] = nil
            return .applied
        }
        guard let look = OutputLook.builtIn(id: lookID, canvas: .fullHD) ?? provider.look(lookID) else {
            return .ignored(.notFound)
        }
        state.looks[target] = lookID
        if target == .program {
            programLookLogged = lookID
        }
        let event = ServiceLogEvent(at: clock.now, type: .setLook, target: target, lookID: lookID, lookName: look.name)
        record(event)
        return .applied
    }

    /// `resuming`: trở về trang đang dở của chương trình; không chạy lại hành động nhưng vẫn đặt Cảnh đi kèm.
    private func goLive(
        _ sequence: SlideSequence, at index: Int, runActions: Bool = true, resuming: Bool = false
    ) {
        let entry = sequence.slides[index]
        lastLayeredCue = nil
        notePageTimingManual(sequence, index: index)
        let now = clock.now
        var previousItemID: UUID?
        if case .planItem(_, let id)? = state.live?.source {
            previousItemID = id
        }
        let sourceChanged = state.live?.source != sequence.source
        let attachedLook = attachedLookOnEntering(
            sequence.source, previous: state.live?.source, runActions: runActions || resuming)
        updatePlanResume(leaving: state.live, entering: sequence.source)
        state.live = LivePosition(source: sequence.source, slideIndex: index, slideID: entry.slide.id, wentLiveAt: now)
        state.layers[.slide] = .slide(slideID: entry.slide.id)
        updateBackground(for: entry.slide, themeID: sequence.themeID)
        releasePinnedBackground(for: entry.slide, sourceChanged: sourceChanged)
        var itemID: UUID?
        var planID: UUID?
        if case .planItem(let plan, let id) = sequence.source {
            planID = plan
            itemID = id
        }
        var event = ServiceLogEvent(
            at: now, type: .goLive, itemID: itemID, presentationID: entry.presentationID, slideID: entry.slide.id
        )
        // Kinh Thánh chiếu nhanh và media chiếu thẳng (ngoài chương trình): ghi nguồn để báo cáo tách đoạn, có tên (L6).
        switch sequence.source {
        case .scripture(_, let reference): event.reference = reference
        case .media(let id): event.mediaID = id
        case .planItem, .presentation: break
        }
        record(event)
        // Vào mục chương trình khác (TD.9): mục trước trả lại những gì nó đã đổi, rồi mục này đặt Cảnh, nhạc, hành
        // động. Trở về đúng mục đang có bản ghi (sau khi chiếu nguồn ngoài chương trình) không phải vào mục mới.
        var entering: (planID: UUID, itemID: UUID, item: ServicePlanItem?, actions: [SlideAction])?
        var carried: [ItemRestore.Change] = []
        var before: [ItemRestoreKey: ItemRestoreValue] = [:]
        let audioBefore = state.audio?.playbackID
        var carriedLightBase: UUID??
        if let planID, let itemID, itemID != previousItemID, state.itemRestore?.itemID != itemID {
            let item = provider.plan(planID)?.items.first { $0.id == itemID }
            let actions = runActions && state.settings.runSlideActions ? item?.entryActions ?? [] : []
            let lightRecord = state.itemRestore?.light
            var touched = restoreKeys(of: item, actions: actions)
            if attachedLook != nil {
                touched.insert(.look(.program))
            }
            carried = leaveItem(touching: touched)
            if attachedLook != nil, let index = carried.firstIndex(where: { $0.key == .look(.program) }) {
                // Cảnh đi kèm sắp đặt có bản ghi riêng: về Cảnh gốc trước, để bản ghi đó giữ đúng Cảnh gốc.
                if case .look(let original) = carried.remove(at: index).before {
                    state.looks[.program] = original
                }
            }
            carriedLightBase = leaveLight(lightRecord, entering: lightIntent(of: actions))
            before = state.restoreValues()
            entering = (planID, itemID, item, actions)
        }
        followItemAudio(entering: itemID, planID: planID, previousItemID: previousItemID)
        followItemLook(entering: itemID, planID: planID, previousItemID: previousItemID)
        // Trang mới lên màn: hẹn giờ của trang trước mất (bấm tay huỷ tự sang trang), cảnh báo cũ bỏ.
        state.autoAdvance = nil
        state.failedActions = []
        if let entering {
            // Thứ tự: Cảnh của mục, nhạc của mục, hành động của mục, rồi hành động của trang (cái sau thắng).
            let lightBefore = pendingLight
            if !entering.actions.isEmpty {
                itemLightCapture = []
                runItemActions(entering.actions, planID: entering.planID, itemID: entering.itemID)
            }
            let captured = itemLightCapture ?? []
            itemLightCapture = nil
            if entering.item?.restoresOnLeave == true {
                recordItemRestore(
                    planID: entering.planID, itemID: entering.itemID, before: before, carried: carried,
                    audioBefore: audioBefore,
                    light: lightRestore(captured: captured, queueBefore: lightBefore, carriedBase: carriedLightBase))
            }
        }
        if let attachedLook {
            // Sau bản ghi của mục (Cảnh này có bản ghi riêng), trước hành động của trang (trang thắng).
            state.applyAttachedLook(attachedLook, owner: .source(sequence.source))
        }
        if runActions, state.settings.runSlideActions, !entry.slide.actions.isEmpty {
            runSlideActions(entry.slide.actions, slideID: entry.slide.id)
        }
    }

    /// Trang có nền riêng thì thay lớp nền; không thì giữ nền đang có, lớp nền trống thì dùng nền của mẫu.
    /// Đang ghim nguồn vào thì không thay lớp nền.
    private func updateBackground(for slide: Slide, themeID: UUID?) {
        let theme = provider.theme(themeID)
        updatePageBackground { background in
            if slide.background.kind != .none {
                background = .background(slide.background, origin: slide.id)
            } else if background == nil {
                background = .background(theme.background, origin: theme.id)
            }
        }
    }

    private func next() -> CommandResult {
        guard let live = state.live else {
            return .ignored(.nothingLive)
        }
        guard let sequence = provider.sequence(for: live.source) else {
            return .ignored(.notFound)
        }
        let current = sequence.index(of: live) ?? live.slideIndex
        if let index = sequence.slides.indices.first(where: { $0 > current && sequence.slides[$0].slide.enabled }) {
            goLive(sequence, at: index)
            return .applied
        }
        if let resume = state.planResume, !isPlanItem(live.source) {
            return returnToPlan(resume)
        }
        guard state.settings.advanceToNextItem, case .planItem(let planID, let itemID) = live.source else {
            return .ignored(.atEnd)
        }
        guard let plan = provider.plan(planID), let position = plan.items.firstIndex(where: { $0.id == itemID }) else {
            return .ignored(.atEnd)
        }
        let start = layeredCuePosition(in: plan, after: position) ?? position
        for item in plan.items[(start + 1)...] where item.isLiveable {
            let source = LiveSource.planItem(planID: planID, itemID: item.id)
            if let cue = layeredMedia(source) {
                // Mục media chiếu ở lớp riêng: lần sang đầu ghim media, lần sau (media còn trên lớp) bỏ qua mục.
                if case .media(cue.mediaID, _)? = state.layers[cue.layer] {
                    continue
                }
                // Tới mục bằng Next cũng chạy hành động khi vào mục như bấm thẳng (L4).
                return cueLayeredMedia(cue, restart: false, runActions: true)
            }
            guard let nextSequence = provider.sequence(for: source) else {
                continue
            }
            guard let first = nextSequence.slides.indices.first(where: { nextSequence.slides[$0].slide.enabled }) else {
                continue
            }
            goLive(nextSequence, at: first)
            return .applied
        }
        return .ignored(.atEnd)
    }

    /// Vị trí của mục media vừa ghim (``lastLayeredCue``) khi nó thuộc dãy mục media có lớp chiếu nằm liền sau mục đang
    /// chiếu ở `position`; `nil` thì Next tính từ mục đang chiếu. Mục không chiếu được (tiêu đề phần) không cắt dãy.
    private func layeredCuePosition(in plan: ServicePlan, after position: Int) -> Int? {
        guard let cue = lastLayeredCue, cue.planID == plan.id, cue.anchorItemID == plan.items[position].id,
            let index = plan.items.firstIndex(where: { $0.id == cue.itemID }), index > position
        else {
            return nil
        }
        let contiguous = plan.items[(position + 1)...index].allSatisfy { item in
            !item.isLiveable || layeredMedia(.planItem(planID: plan.id, itemID: item.id)) != nil
        }
        return contiguous ? index : nil
    }

    /// Mục media của chương trình có lớp chiếu riêng (Nền, Clip, Lớp phủ).
    private struct LayeredMediaCue {
        let mediaID: MediaID
        let layer: LayerKind
        let lookID: UUID?
        let audio: PlanItemAudio?
        let planID: UUID
        let itemID: UUID
        let entryActions: [SlideAction]
    }

    private func layeredMedia(_ source: LiveSource) -> LayeredMediaCue? {
        guard case .planItem(let planID, let itemID) = source,
            case .media(let item)? = provider.plan(planID)?.items.first(where: { $0.id == itemID }),
            let layer = item.layer, LayerKind.pinnable.contains(layer),
            // Tệp âm thanh không có lớp hình: đi đường cũ (trang).
            let url = provider.mediaURL(item.mediaID), MediaKind(fileExtension: url.pathExtension) != .audio
        else {
            return nil
        }
        return LayeredMediaCue(
            mediaID: item.mediaID, layer: layer, lookID: item.lookID, audio: item.audio, planID: planID,
            itemID: itemID, entryActions: item.entryActions)
    }

    /// Bấm mục media có lớp chiếu: ghim media vào lớp đó (đang ghim mà `restart` thì phát lại từ đầu), đổi cảnh của
    /// mục cùng lúc. Trang chữ đang chiếu giữ nguyên.
    private func cueLayeredMedia(_ cue: LayeredMediaCue, restart: Bool, runActions: Bool) -> CommandResult {
        let result: CommandResult
        if restart, case .media(cue.mediaID, _)? = state.layers[cue.layer] {
            result = apply(.restartLayerMedia(cue.layer))
        } else {
            result = apply(.setLayerMedia(cue.layer, cue.mediaID))
        }
        guard result == .applied else {
            return result
        }
        if case .planItem(cue.planID, let anchor)? = state.live?.source {
            lastLayeredCue = (planID: cue.planID, anchorItemID: anchor, itemID: cue.itemID)
        } else {
            lastLayeredCue = nil
        }
        if let lookID = cue.lookID {
            programLookChosen = true
            if state.looks[.program] != lookID {
                _ = setLook(.program, lookID: lookID)
            }
        }
        // Nhạc tự phát của mục: phát như bấm tay (không gắn mục), vì trang đang chiếu không đổi nên không có lúc
        // "rời mục" để tự mờ.
        if let audio = cue.audio, audio.autoPlay, isAudio(audio.mediaID), !state.isRehearsal {
            startAudio(audio.mediaID, loop: audio.loop, autoPlayItemID: nil, crossfade: true)
        }
        if runActions, state.settings.runSlideActions, !cue.entryActions.isEmpty {
            // Trang đang chiếu không đổi nên không có lúc rời mục: chạy, không ghi bản trả lại.
            state.failedActions = []
            runItemActions(cue.entryActions, planID: cue.planID, itemID: cue.itemID)
        }
        return .applied
    }

    /// Rời mục chương trình sang nguồn ngoài chương trình: nhớ trang đang dở. Lên lại mục chương trình: quên.
    private func updatePlanResume(leaving old: LivePosition?, entering source: LiveSource) {
        if isPlanItem(source) {
            state.planResume = nil
        } else if let old, case .planItem(let planID, _) = old.source, planID == state.activePlanID {
            // Chỉ nhớ trang của chương trình đang chọn: mục của chương trình cũ còn trên màn thì không trở về.
            state.planResume = old
        }
    }

    /// Trở về trang chương trình đang dở (TD.7), không chạy lại hành động của trang. Trang không còn thì về trang
    /// cùng chỉ số, kẹp trong mục; mục không còn thì `.atEnd` và không đổi gì.
    private func returnToPlan(_ resume: LivePosition) -> CommandResult {
        guard let sequence = provider.sequence(for: resume.source), !sequence.slides.isEmpty else {
            return .ignored(.atEnd)
        }
        let index =
            sequence.slides.firstIndex { $0.slide.id == resume.slideID }
            ?? min(max(resume.slideIndex, 0), sequence.slides.count - 1)
        goLive(sequence, at: index, runActions: false, resuming: true)
        return .applied
    }

    private func isPlanItem(_ source: LiveSource) -> Bool {
        if case .planItem = source {
            return true
        }
        return false
    }

    private func previous() -> CommandResult {
        guard let live = state.live else {
            return .ignored(.nothingLive)
        }
        guard let sequence = provider.sequence(for: live.source) else {
            return .ignored(.notFound)
        }
        let current = sequence.index(of: live) ?? live.slideIndex
        let candidates = sequence.slides.indices.filter { $0 < current && sequence.slides[$0].slide.enabled }
        guard let index = candidates.last else {
            return .ignored(.atStart)
        }
        goLive(sequence, at: index)
        return .applied
    }

    /// Xoá một lớp (TD.3): lớp trống ngay trong trạng thái; lần xuất kế tiếp mờ chéo theo thời lượng hiệu lực
    /// (``ShowSettings/clearFade(_:)``), 0 là cắt. Bấm xoá lần hai khi lớp đã trống mà còn đang mờ: xuất lại cảnh với
    /// chuyển cảnh cắt (hình về ngay trạng thái đã xoá) và vẫn trả `.ignored(.nothingLive)`.
    private func clearLayer(_ layer: LayerKind, fade: Double?) -> CommandResult {
        let hadCaptions = layer == .message && !state.captions.frame.isEmpty
        let hadContent = state.layers[layer] != nil || (layer == .slide && state.live != nil) || hadCaptions
        guard hadContent else {
            if state.isFadingOut(layer, at: clock.now) {
                state.lastClear = nil
                finishFadesNow()
                publish()
            }
            return .ignored(.nothingLive)
        }
        let duration = state.settings.clearFade(fade)
        if duration > 0 {
            state.lastClear = LayerClear(layer: layer, at: clock.now, duration: duration)
            pendingTransition = TransitionSpec(kind: .dissolve, duration: duration)
        } else {
            state.lastClear = nil
            pendingTransition = .cut
        }
        state.layers[layer] = nil
        if layer == .slide {
            state.live = nil
            state.autoAdvance = nil
        }
        if layer == .zoom {
            // Xoá lớp Zoom (T1.25): bỏ ghim nguồn vào, không rời phòng Zoom; nền ở yên. Cảnh khi bật Zoom trả lại.
            state.pinnedInput = nil
            state.zoomRibbon = false
            restoreZoomLook()
        }
        if layer == .background {
            // Xoá nền: lớp nền để trống. Tiếng media trở lại mặc định. Lớp Zoom là lớp riêng, ở yên (T1.25).
            state.backgroundUnderInput = nil
            state.releasedBackgroundOverride = nil
            state.mediaMuted = false
        }
        if layer == .message {
            // Lớp thông báo mang phụ đề: xoá chữ, phiên dịch vẫn chạy.
            state.captions.frame = CaptionFrameSnapshot()
        }
        record(ServiceLogEvent(at: clock.now, type: .clearLayer, layer: layer))
        return .applied
    }

    /// F1 xoá tất cả: hình mờ dần cùng một thời lượng với xoá từng lớp (``ShowSettings/clearFade(_:)``, Phuoc
    /// 2026-12-28 "Khi clear các lớp thì sẽ fade out 0.8s"), tiếng lớp Âm thanh mờ cùng lúc, hàng chờ bỏ ngay. Phím
    /// cứu nguy giữ nguyên: bấm F1 lần nữa khi đang mờ (hoặc thiết lập 0) thì cắt ngay hình và tiếng.
    private func clearAll() -> CommandResult {
        let now = clock.now
        let cutNow = state.lastClear.map { state.isFadingOut($0.layer, at: now) } ?? false
        let hasAudio = state.audio != nil || !state.audioQueue.isEmpty
        guard
            !state.layers.isEmpty || state.live != nil || !state.captions.frame.isEmpty || hasAudio
                || state.ledCountdown != nil
        else {
            // Lớp cuối vừa xoá có mờ dần mà còn đang mờ: F1 cắt nốt ngay, dù không còn gì để xoá.
            if cutNow {
                state.lastClear = nil
                finishFadesNow()
                publish()
            }
            return .ignored(.nothingLive)
        }
        let duration = cutNow ? 0 : state.settings.clearFade(nil)
        if duration > 0 {
            state.lastClear = LayerClear(layer: .slide, at: now, duration: duration, isAll: true)
            pendingTransition = TransitionSpec(kind: .dissolve, duration: duration)
            fadeOutAudio(duration)
        } else {
            state.lastClear = nil
            finishFadesNow()
            state.audio = nil
        }
        state.audioQueue = []
        state.layers = [:]
        state.live = nil
        state.autoAdvance = nil
        state.pageTiming = nil
        state.pinnedInput = nil
        state.zoomRibbon = false
        restoreZoomLook()
        for case .source(let source) in state.attachedLooks.map(\.owner) {
            state.releaseAttachedLook(.source(source), isKnown: provider.hasLook)
        }
        state.backgroundUnderInput = nil
        state.releasedBackgroundOverride = nil
        state.mediaMuted = false
        // Khối đếm ngược xuống, Đồng hồ vẫn chạy (TB.5).
        state.ledCountdown = nil
        ledCountdownLastShown = nil
        // Xoá cả chữ phụ đề, không tắt phiên dịch.
        state.captions.frame = CaptionFrameSnapshot()
        record(ServiceLogEvent(at: clock.now, type: .clearAll))
        return .applied
    }

    private func contentDidChange(_ ids: Set<UUID>) -> CommandResult {
        // L12: báo không kèm mã (danh sách Nguồn vào đổi) thì dựng lại cảnh: nguồn đang ghim ở Nền, Lớp phủ đọc tên,
        // khung, kiểu mới. Trang đang chiếu không đổi.
        if ids.isEmpty {
            var changed = false
            for (layer, content) in state.layers {
                guard case .input(let ref) = content, let fresh = provider.inputRef(for: ref.id), fresh != ref else {
                    continue
                }
                state.layers[layer] = .input(fresh)
                changed = true
            }
            if let pinned = state.pinnedInput, let fresh = provider.inputRef(for: pinned.id), fresh != pinned {
                state.pinnedInput = fresh
                changed = true
            }
            return changed ? .applied : .ignored(.nothingLive)
        }
        guard let live = state.live else {
            return .ignored(.nothingLive)
        }
        let sequence = provider.sequence(for: live.source)
        guard !ids.isDisjoint(with: affectedIDs(of: live, sequence: sequence)) else {
            return .ignored(.nothingLive)
        }
        guard let sequence else {
            removeLiveSlide()
            return .applied
        }
        let index: Int
        if let found = sequence.index(of: live) {
            index = found
        } else if sequence.slides.indices.contains(live.slideIndex) {
            index = live.slideIndex
        } else {
            removeLiveSlide()
            return .applied
        }
        let slide = sequence.slides[index].slide
        state.live?.slideIndex = index
        state.live?.slideID = slide.id
        state.layers[.slide] = .slide(slideID: slide.id)
        // Đang ghim nguồn vào: lớp nền giữ nguồn, nền nằm dưới vẫn đổi theo nội dung.
        let theme = provider.theme(sequence.themeID)
        updatePageBackground { background in
            if slide.background.kind != .none {
                background = .background(slide.background, origin: slide.id)
            } else if case .background(_, let origin) = background, origin == theme.id {
                // Nền đang lấy từ mẫu thì lấy lại, phòng khi chính mẫu vừa đổi.
                background = .background(theme.background, origin: theme.id)
            }
        }
        return .applied
    }

    /// Các id mà một thay đổi nội dung cần chạm vào để ảnh hưởng tới nội dung đang chiếu.
    private func affectedIDs(of live: LivePosition, sequence: SlideSequence?) -> Set<UUID> {
        LiveReferences(live: live, sequence: sequence, provider: provider).all
    }

    private func removeLiveSlide() {
        state.live = nil
        state.autoAdvance = nil
        state.layers[.slide] = nil
    }

    // MARK: - Xuất cảnh

    private func publish() {
        var publication = resolver.resolve(state: state, provider: provider, now: clock.now)
        if let transition = pendingTransition {
            pendingTransition = nil
            publication.program.transition = transition
            publication.broadcast.transition = transition
        }
        deliver(publication)
    }

    /// Đóng băng hoặc tập dượt: đầu ra chính và cửa sổ phát giữ cảnh của lần xuất cuối (cả phụ đề), màn hình nhắc
    /// và xem trước vẫn cập nhật.
    private func deliver(_ resolved: ScenePublication) {
        lastResolvedStage = resolved.stage
        lastResolvedProgram = Self.withoutTransition(resolved.program)
        lastResolvedBroadcast = Self.withoutTransition(resolved.broadcast)
        let publication = stamped(resolved)
        if state.isFrozen || state.isRehearsal {
            let program = lastProgramPublished ?? heldEmptyProgram(canvas: publication.program.canvasSize)
            let broadcast = lastBroadcastPublished ?? heldEmptyProgram(canvas: publication.broadcast.canvasSize)
            lastProgramPublished = program
            lastBroadcastPublished = broadcast
            sink.publishToOutputs(ScenePublication(program: program, broadcast: broadcast, stage: publication.stage))
        } else {
            lastProgramPublished = publication.program
            lastBroadcastPublished = publication.broadcast
            sink.publishToOutputs(publication)
        }
        sink.publishToPreview(publication)
    }

    private func publishPreviewOnly() {
        let resolved = resolver.resolve(state: state, provider: provider, now: clock.now)
        sink.publishToPreview(stamped(resolved))
    }

    /// Lần xuất kế tiếp cắt, và bộ trộn bỏ dở mọi lượt mờ đang chạy.
    private func finishFadesNow() {
        pendingTransition = .cut
        cutSerial = (cutSerial ?? 0) &+ 1
    }

    private func stamped(_ publication: ScenePublication) -> ScenePublication {
        revision += 1
        var result = publication
        result.program.cutSerial = cutSerial
        result.broadcast.cutSerial = cutSerial
        result.stage.cutSerial = cutSerial
        result.program.revision = revision
        result.broadcast.revision = revision
        result.stage.revision = revision
        return result
    }

    /// Cảnh để so nội dung: bỏ chuyển cảnh và số `revision`.
    private static func withoutTransition(_ scene: RenderScene) -> RenderScene {
        var copy = scene
        copy.transition = .cut
        copy.revision = 0
        return copy
    }

    private func heldEmptyProgram(canvas: PixelSize) -> RenderScene {
        var scene = RenderScene.empty(canvas: canvas)
        scene.revision = revision
        return scene
    }
}

extension ShowCommand {
    /// Lệnh chỉ đổi chữ phụ đề, thứ không khôi phục (TR.2).
    fileprivate var isCaptionText: Bool {
        switch self {
        case .updateCaptions, .clearCaptions:
            return true
        default:
            return false
        }
    }

    fileprivate var isMediaMute: Bool {
        if case .setMediaMuted = self {
            return true
        }
        return false
    }
}

extension ShowCommand {
    /// Khe Đồng hồ của lệnh Đồng hồ (TD.5), hoặc `nil`. Dừng không tính: khối vẫn giữ dòng chữ khi hết giờ.
    fileprivate var timerSlot: Int? {
        switch self {
        case .setTimer(let slot, _), .startTimer(let slot), .resetTimer(let slot):
            return slot
        default:
            return nil
        }
    }
}
