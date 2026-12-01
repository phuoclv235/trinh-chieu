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
}

/// Lõi điều phối: nhận `ShowCommand`, đổi `ShowState`, dựng cảnh và giao cho đầu ra.
@MainActor @Observable public final class ShowController {
    public private(set) var state: ShowState

    @ObservationIgnored private let provider: any ShowContentProvider
    @ObservationIgnored private let sink: any SceneSink
    @ObservationIgnored private let resolver: any SceneResolving
    @ObservationIgnored private let log: any ServiceLogSink
    @ObservationIgnored private let clock: any ShowClock

    /// Cảnh đầu ra chính của lần xuất cuối ra đầu ra (giữ khi đóng băng hoặc tập dượt).
    @ObservationIgnored public private(set) var lastProgramPublished: RenderScene?
    /// Cảnh cửa sổ phát của lần xuất cuối ra đầu ra (giữ khi đóng băng hoặc tập dượt).
    @ObservationIgnored public private(set) var lastBroadcastPublished: RenderScene?
    /// Cảnh màn hình nhắc của lần dựng cuối, chưa đóng số `revision`; dùng để biết nhịp đồng hồ có đổi gì không.
    @ObservationIgnored private var lastResolvedStage: RenderScene?
    @ObservationIgnored private var revision: UInt64 = 0

    public init(
        provider: any ShowContentProvider, sink: any SceneSink, resolver: any SceneResolving,
        log: any ServiceLogSink, clock: any ShowClock, state: ShowState = ShowState()
    ) {
        self.provider = provider
        self.sink = sink
        self.resolver = resolver
        self.log = log
        self.clock = clock
        self.state = state
        clock.startTicking { [weak self] in
            self?.tick()
        }
    }

    /// Xử lý một lệnh. Lệnh `applied` dựng cảnh và giao cho `sink`; lệnh `ignored` không gọi `sink`.
    @discardableResult public func send(_ command: ShowCommand) -> CommandResult {
        let videosBefore = state.mediaMuted ? liveVideos() : []
        let result = apply(command)
        guard result == .applied else {
            return result
        }
        if state.mediaMuted, !command.isMediaMute, !liveVideos().isSubset(of: videosBefore) {
            // Video mới bắt đầu phát: không để nó im lặng mà người điều khiển không biết.
            state.mediaMuted = false
        }
        switch command {
        case .loadPlan, .selectItem:
            // Không đụng đầu ra: chỉ ô xem trước cập nhật.
            publishPreviewOnly()
        case .setLocked:
            // Khoá không đổi hình nào.
            break
        default:
            publish()
        }
        return result
    }

    /// Đổi thiết lập trình chiếu (Cài đặt > Trực tiếp). Không đụng đầu ra; thiết lập có tác dụng từ lệnh kế tiếp.
    public func updateSettings(_ settings: ShowSettings) {
        guard state.settings != settings else {
            return
        }
        state.settings = settings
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
        let publication = resolver.resolve(state: state, provider: provider, now: clock.now)
        guard publication.stage != lastResolvedStage else {
            return
        }
        deliver(publication)
    }

    // MARK: - Xử lý lệnh

    private func apply(_ command: ShowCommand) -> CommandResult {
        switch command {
        case .loadPlan(let planID):
            guard !state.isLocked || planID == state.activePlanID else {
                return .ignored(.locked)
            }
            state.activePlanID = planID
            state.selected = nil
            return .applied
        case .selectItem(let source):
            state.selected = source
            return .applied
        case .goLive(let source, let slideIndex):
            guard let sequence = provider.sequence(for: source) else {
                return .ignored(.notFound)
            }
            guard sequence.slides.indices.contains(slideIndex) else {
                return .ignored(.notFound)
            }
            goLive(sequence, at: slideIndex)
            return .applied
        case .next:
            return next()
        case .previous:
            return previous()
        case .clearLayer(let layer):
            return clearLayer(layer)
        case .clearAll:
            return clearAll()
        case .setFreeze(let enabled):
            state.isFrozen = enabled
            log.record(ServiceLogEvent(at: clock.now, type: .freeze, enabled: enabled))
            return .applied
        case .setRehearsal(let enabled):
            state.isRehearsal = enabled
            log.record(ServiceLogEvent(at: clock.now, type: .rehearsal, enabled: enabled))
            return .applied
        case .contentDidChange(let ids):
            return contentDidChange(ids)
        case .setLook(let target, let lookID):
            return setLook(target, lookID: lookID)
        case .setCaptionsRunning, .setCaptionsPaused, .setCaptionsVisible, .setCaptionLanguage, .setCaptionStyle,
            .updateCaptions, .clearCaptions:
            return applyCaptions(command)
        case .setInputLive(let id, let enabled):
            return setInputLive(id, enabled: enabled)
        case .setMediaMuted(let enabled):
            return setMediaMuted(enabled)
        case .setLocked(let enabled):
            if state.isLocked != enabled {
                log.record(ServiceLogEvent(at: clock.now, type: .lock, enabled: enabled))
            }
            state.isLocked = enabled
            return .applied
        }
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
        log.record(ServiceLogEvent(at: clock.now, type: .mediaMuted, enabled: enabled))
        return .applied
    }

    /// Các lần phát video đang lên màn, mỗi lần một khoá: video nền theo nguồn và media (như cách `SceneResolver` giữ
    /// `playbackID`), video trong trang theo phần tử và lúc trang lên màn. Khoá mới xuất hiện là video mới bắt đầu.
    private func liveVideos() -> Set<String> {
        var keys: Set<String> = []
        var background = state.layers[.background]
        if case .input? = background {
            background = state.backgroundUnderInput
        }
        if case .background(let value, let origin)? = background, value.kind == .media, let mediaID = value.mediaID,
            let url = provider.mediaURL(mediaID), SceneResolver.isVideo(url)
        {
            keys.insert("background:\(origin.uuidString):\(mediaID.rawValue)")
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

    /// Bật: ghim nguồn làm lớp nền (vùng cắt lấy từ `provider`). Tắt: bỏ ghim, lớp nền trở lại đúng nền sẽ có nếu
    /// chưa từng ghim (kể cả nền riêng còn giữ từ trang trước); không có nền nào thì để trống.
    private func setInputLive(_ id: InputSourceID, enabled: Bool) -> CommandResult {
        if enabled {
            guard let ref = provider.inputRef(for: id) else {
                return .ignored(.notFound)
            }
            if state.pinnedInput == nil {
                state.backgroundUnderInput = state.layers[.background]
            }
            state.pinnedInput = ref
            state.layers[.background] = .input(ref)
        } else {
            guard state.pinnedInput?.id == id else {
                return .ignored(.nothingLive)
            }
            state.pinnedInput = nil
            state.layers[.background] = state.backgroundUnderInput
            state.backgroundUnderInput = nil
        }
        log.record(ServiceLogEvent(at: clock.now, type: .inputLive, enabled: enabled, inputID: id))
        return .applied
    }

    /// Sửa nền theo trang: đang ghim nguồn vào thì sửa nền nằm dưới nguồn, không thì sửa lớp nền.
    private func updatePageBackground(_ body: (inout LayerState?) -> Void) {
        if state.pinnedInput == nil {
            body(&state.layers[.background])
        } else {
            body(&state.backgroundUnderInput)
        }
    }

    // MARK: - Phụ đề

    /// Lệnh phụ đề. Bật, tắt, tạm dừng ghi nhật ký khi trạng thái thật sự đổi (không ghi nội dung phụ đề).
    private func applyCaptions(_ command: ShowCommand) -> CommandResult {
        switch command {
        case .setCaptionsRunning(let enabled):
            if state.captions.isRunning != enabled {
                log.record(ServiceLogEvent(at: clock.now, type: enabled ? .captionsStart : .captionsStop))
            }
            state.captions.isRunning = enabled
            if !enabled {
                // Tắt phiên dịch thì cũng bỏ tạm dừng, để lần bật sau nhận khung ngay.
                state.captions.isPaused = false
                state.captions.frame = CaptionFrameSnapshot()
            }
        case .setCaptionsPaused(let enabled):
            if state.captions.isPaused != enabled {
                log.record(ServiceLogEvent(at: clock.now, type: .captionsPause, enabled: enabled))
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
        guard target != .stage else {
            return .ignored(.notLiveable)
        }
        guard let look = OutputLook.builtIn(id: lookID, canvas: .fullHD) ?? provider.look(lookID) else {
            return .ignored(.notFound)
        }
        state.looks[target] = lookID
        let event = ServiceLogEvent(at: clock.now, type: .setLook, target: target, lookID: lookID, lookName: look.name)
        log.record(event)
        return .applied
    }

    private func goLive(_ sequence: SlideSequence, at index: Int) {
        let entry = sequence.slides[index]
        let now = clock.now
        state.live = LivePosition(source: sequence.source, slideIndex: index, slideID: entry.slide.id, wentLiveAt: now)
        state.layers[.slide] = .slide(slideID: entry.slide.id)
        updateBackground(for: entry.slide, themeID: sequence.themeID)
        var itemID: UUID?
        if case .planItem(_, let id) = sequence.source {
            itemID = id
        }
        let event = ServiceLogEvent(
            at: now, type: .goLive, itemID: itemID, presentationID: entry.presentationID, slideID: entry.slide.id
        )
        log.record(event)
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
        guard state.settings.advanceToNextItem, case .planItem(let planID, let itemID) = live.source else {
            return .ignored(.atEnd)
        }
        guard let plan = provider.plan(planID), let position = plan.items.firstIndex(where: { $0.id == itemID }) else {
            return .ignored(.atEnd)
        }
        for item in plan.items[(position + 1)...] where item.isLiveable {
            let source = LiveSource.planItem(planID: planID, itemID: item.id)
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

    private func clearLayer(_ layer: LayerKind) -> CommandResult {
        let hadCaptions = layer == .message && !state.captions.frame.isEmpty
        let hadContent = state.layers[layer] != nil || (layer == .slide && state.live != nil) || hadCaptions
        guard hadContent else {
            return .ignored(.nothingLive)
        }
        state.layers[layer] = nil
        if layer == .slide {
            state.live = nil
        }
        if layer == .background {
            // Xoá nền cũng bỏ ghim nguồn vào; lớp nền để trống như trước. Tiếng media trở lại mặc định.
            state.pinnedInput = nil
            state.backgroundUnderInput = nil
            state.mediaMuted = false
        }
        if layer == .message {
            // Lớp thông báo mang phụ đề: xoá chữ, phiên dịch vẫn chạy.
            state.captions.frame = CaptionFrameSnapshot()
        }
        log.record(ServiceLogEvent(at: clock.now, type: .clearLayer, layer: layer))
        return .applied
    }

    private func clearAll() -> CommandResult {
        guard !state.layers.isEmpty || state.live != nil || !state.captions.frame.isEmpty else {
            return .ignored(.nothingLive)
        }
        state.layers = [:]
        state.live = nil
        state.pinnedInput = nil
        state.backgroundUnderInput = nil
        state.mediaMuted = false
        // Xoá cả chữ phụ đề, không tắt phiên dịch.
        state.captions.frame = CaptionFrameSnapshot()
        log.record(ServiceLogEvent(at: clock.now, type: .clearAll))
        return .applied
    }

    private func contentDidChange(_ ids: Set<UUID>) -> CommandResult {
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
        state.layers[.slide] = nil
    }

    // MARK: - Xuất cảnh

    private func publish() {
        let publication = resolver.resolve(state: state, provider: provider, now: clock.now)
        deliver(publication)
    }

    /// Đóng băng hoặc tập dượt: đầu ra chính và cửa sổ phát giữ cảnh của lần xuất cuối (cả phụ đề), màn hình nhắc
    /// và xem trước vẫn cập nhật.
    private func deliver(_ resolved: ScenePublication) {
        lastResolvedStage = resolved.stage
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

    private func stamped(_ publication: ScenePublication) -> ScenePublication {
        revision += 1
        var result = publication
        result.program.revision = revision
        result.broadcast.revision = revision
        result.stage.revision = revision
        return result
    }

    private func heldEmptyProgram(canvas: PixelSize) -> RenderScene {
        var scene = RenderScene.empty(canvas: canvas)
        scene.revision = revision
        return scene
    }
}

extension ShowCommand {
    fileprivate var isMediaMute: Bool {
        if case .setMediaMuted = self {
            return true
        }
        return false
    }
}
