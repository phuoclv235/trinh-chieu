import Foundation

/// Ảnh chụp trạng thái buổi nhóm để mở lại sau crash (TR.2). Kiểu riêng, ánh xạ tường minh từ ``ShowState``: thêm
/// trường vào `ShowState` thì phải quyết có khôi phục hay không (test `ShowSnapshotCoverageTests` đỏ nếu quên).
///
/// Khôi phục: chương trình, mục đang chọn, vị trí đang chiếu, các lớp, nguồn vào ghim, Cảnh đầu ra, cài đặt phụ đề
/// (nơi hiện, ngôn ngữ, kiểu), Khoá khi đang nhóm, tắt tiếng media, lớp Âm thanh và hàng chờ, thiết lập trình chiếu,
/// hẹn giờ tự sang trang (ở trạng thái tạm dừng), trang chương trình đang dở (TD.7), nhịp trang
/// đang theo (TA.6, tạm dừng).
/// Không khôi phục (``ShowSnapshot/notRestoredFields``): Đóng băng, Tập dượt, chữ phụ đề, phiên dịch đang chạy, mốc
/// xoá có mờ, media vừa tự nhả, cảnh báo hành động lỗi, cảnh báo "Phát tiếp…" không chạy được.
///
/// Khi phát hết (T1.19): đổi ý tại chỗ theo lớp được khôi phục; clip ghim đã phát hết (đang giữ khung cuối) thì
/// **không** phát lại: nền về theo trang, lớp phủ trống (``ShowSnapshot/endedLayers`` cho giao diện ghi một dòng).
public struct ShowSnapshot: Sendable, Equatable {
    public static let currentVersion = 1

    public var version: Int
    /// Lúc ghi ảnh chụp. Vị trí nhạc khi mở lại tính tới mốc này.
    public var savedAt: Date
    public var appBuild: String

    public var activePlanID: UUID?
    public var selected: LiveSource?
    public var live: Live?
    public var layers: [LayerKind: Layer]
    public var backgroundUnderInput: Layer?
    public var pinnedInput: InputRef?
    public var settings: ShowSettings
    public var looks: [OutputTarget: UUID]
    public var captionsVisible: Set<OutputTarget>
    public var captionLanguages: [OutputTarget: String]
    public var captionStyles: [OutputTarget: CaptionStyle]
    public var mediaMuted: Bool
    public var isLocked: Bool
    public var audio: AudioLayerState?
    public var audioQueue: [MediaID]
    /// Đồng hồ (TD.5): chỉ lưu mốc, nên khôi phục là chạy tiếp đúng giờ.
    public var timers: [Int: TimerState]
    /// Khối đếm ngược trên LED (TB.5): mở lại khối trở về đúng khe, đúng kiểu.
    public var ledCountdown: LedCountdown?
    /// Hẹn giờ tự sang trang (TD.4). Khôi phục ở trạng thái tạm dừng: không tự chạy khi chưa ai nhìn.
    public var autoAdvance: AutoAdvanceState?
    /// Lần tới giờ bắt đầu đã xử lý (TD.6): mở lại không làm lại. Đang hoãn vì Đóng băng thì mở lại thành đã bỏ.
    public var plannedStartEvent: PlannedStartEvent?
    /// Trang chương trình đang dở khi chiếu nguồn ngoài chương trình (TD.7): mở lại vẫn trở về được. Giữ nguyên, việc
    /// tìm lại trang khi trang bị sửa nằm ở lúc trở về.
    public var planResume: Live?
    /// Thông báo màn hình nhắc đang hiện.
    public var stageMessage: String?
    /// Đổi ý tại chỗ Khi phát hết theo lớp (T1.19).
    public var layerEndOverride: [LayerKind: EndAction]
    /// Lớp Nền, Lớp phủ có clip ghim đã phát hết lúc ghi (T1.19): mở lại không phát lại clip đó.
    public var endedLayers: Set<LayerKind>
    /// Video ghim đang tạm dừng lúc ghi (T1.22): mở lại vẫn dừng đúng vị trí. Chỉ giữ mục đang dừng; mục đang chạy thì
    /// video chạy lại như trước.
    public var layerTransport: [LayerKind: LayerTransport]
    /// Bản ghi trả lại khi rời mục (TD.9): mở lại vẫn trả lại đúng khi sang mục khác; không chạy lại hành động.
    public var itemRestore: ItemRestore?
    /// Bản ghi trả Cảnh Màn LED khi tắt Zoom: mở lại vẫn trả đúng Cảnh cũ.
    public var zoomLookRestore: ZoomLookRestore?
    /// Cảnh đi kèm đang mượn Màn LED (T1.31): mở lại vẫn trả đúng Cảnh trước.
    public var attachedLooks: [AttachedLookRestore]
    /// Lớp Zoom ở kiểu Dải (TB.6): mở lại vẫn là dải, không bung Zoom toàn màn che chữ.
    public var zoomRibbon: Bool
    /// Nhịp trang đang theo (TA.6). Khôi phục ở trạng thái tạm dừng bởi người trực, chỉ khi bản nhạc của nó còn ở lớp
    /// Âm thanh: người trực bấm "Theo lại nhịp" sau khi phát tiếp.
    public var pageTiming: PageTimingRun?

    /// Trường của ``ShowState`` được khôi phục.
    public static let restoredFields: Set<String> = [
        "activePlanID", "selected", "live", "layers", "settings", "looks", "captions", "pinnedInput",
        "backgroundUnderInput", "mediaMuted", "isLocked", "audio", "audioQueue", "timers", "ledCountdown",
        "autoAdvance",
        "plannedStartEvent", "planResume", "layerEndOverride", "endedPlaybacks",
        "stageMessage", "layerTransport", "itemRestore", "zoomLookRestore", "attachedLooks", "pageTiming",
        "zoomRibbon",
    ]
    /// Trường của ``ShowState`` cố ý không khôi phục: mở lại luôn về mặc định.
    public static let notRestoredFields: Set<String> = [
        "isFrozen", "isRehearsal", "releasedBackgroundOverride", "lastClear", "failedActions", "failedEndCue",
        "stageInput", "stageMessageFlashStart",
    ]
    /// Trường của ``CaptionState`` được khôi phục; `isRunning`, `isPaused`, `frame` về mặc định (phiên dịch tốn tiền
    /// và cần micro, người trực bật lại).
    public static let restoredCaptionFields: Set<String> = ["visible", "language", "style"]
    public static let notRestoredCaptionFields: Set<String> = ["isRunning", "isPaused", "frame"]

    public init(state: ShowState, savedAt: Date, appBuild: String) {
        version = Self.currentVersion
        self.savedAt = savedAt
        self.appBuild = appBuild
        activePlanID = state.activePlanID
        selected = state.selected
        live = state.live.map { Live($0) }
        layers = state.layers.mapValues { Layer($0) }
        backgroundUnderInput = state.backgroundUnderInput.map { Layer($0) }
        pinnedInput = state.pinnedInput
        settings = state.settings
        looks = state.looks
        captionsVisible = state.captions.visible
        captionLanguages = state.captions.language
        captionStyles = state.captions.style
        mediaMuted = state.mediaMuted
        isLocked = state.isLocked
        audio = state.audio
        audioQueue = state.audioQueue
        timers = state.timers
        ledCountdown = state.ledCountdown
        autoAdvance = state.autoAdvance
        plannedStartEvent = state.plannedStartEvent
        planResume = state.planResume.map { Live($0) }
        stageMessage = state.stageMessage
        layerEndOverride = state.layerEndOverride
        endedLayers = Self.endedLayers(of: state)
        var paused: [LayerKind: LayerTransport] = [:]
        for layer in LayerKind.pinnable {
            if let transport = state.transport(of: layer), transport.isPaused {
                paused[layer] = transport
            }
        }
        layerTransport = paused
        itemRestore = state.itemRestore
        zoomLookRestore = state.zoomLookRestore
        attachedLooks = state.attachedLooks
        zoomRibbon = state.zoomRibbon
        pageTiming = state.pageTiming
    }

    /// Lớp có clip ghim mà lần phát đã nằm trong ``ShowState/endedPlaybacks``.
    static func endedLayers(of state: ShowState) -> Set<LayerKind> {
        var result: Set<LayerKind> = []
        for layer in LayerKind.pinnable {
            guard case .media(let id, let since)? = state.layers[layer] else {
                continue
            }
            if state.endedPlaybacks.contains(SceneResolver.pinnedPlaybackID(id, since: since, layer: layer)) {
                result.insert(layer)
            }
        }
        return result
    }

    /// Hai ảnh chụp cùng nội dung, bỏ qua lúc ghi: sổ trạng thái dùng để không ghi lại khi không có gì đổi.
    public func sameContent(as other: ShowSnapshot) -> Bool {
        var copy = other
        copy.savedAt = savedAt
        copy.appBuild = appBuild
        return copy == self
    }

    /// Nhạc đang phát thật (không tạm dừng, không mờ dần): vị trí khi mở lại tính tới ``savedAt``, nên sổ trạng thái
    /// ghi lại định kỳ dù nội dung không đổi.
    public var hasRunningAudio: Bool {
        guard let audio else {
            return false
        }
        return !audio.isPaused && audio.fadeOutUntil == nil
    }
}

// MARK: - Kiểu con

extension ShowSnapshot {
    /// Vị trí đang chiếu.
    public struct Live: Sendable, Equatable, Codable {
        public var source: LiveSource
        public var slideIndex: Int
        public var slideID: UUID
        public var wentLiveAt: Date

        public init(_ position: LivePosition) {
            source = position.source
            slideIndex = position.slideIndex
            slideID = position.slideID
            wentLiveAt = position.wentLiveAt
        }
    }

    /// Nội dung một lớp, theo ``LayerState``.
    public enum Layer: Sendable, Equatable, Codable {
        case background(SlideBackground, origin: UUID)
        case slide(slideID: UUID)
        case input(InputRef)
        case media(MediaID, startedAt: Date)

        public init(_ state: LayerState) {
            switch state {
            case .background(let background, let origin):
                self = .background(background, origin: origin)
            case .slide(let slideID):
                self = .slide(slideID: slideID)
            case .input(let ref):
                self = .input(ref)
            case .media(let id, let startedAt):
                self = .media(id, startedAt: startedAt)
            }
        }

        public var state: LayerState {
            switch self {
            case .background(let background, let origin):
                return .background(background, origin: origin)
            case .slide(let slideID):
                return .slide(slideID: slideID)
            case .input(let ref):
                return .input(ref)
            case .media(let id, let startedAt):
                return .media(id, startedAt: startedAt)
            }
        }

        private enum CodingKeys: String, CodingKey {
            case type
            case background
            case origin
            case slideID
            case input
            case mediaID
            case startedAt
        }

        private enum Kind: String, Codable {
            case background
            case slide
            case input
            case media
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            switch try container.decode(Kind.self, forKey: .type) {
            case .background:
                let background = try container.decode(SlideBackground.self, forKey: .background)
                self = .background(background, origin: try container.decode(UUID.self, forKey: .origin))
            case .slide:
                self = .slide(slideID: try container.decode(UUID.self, forKey: .slideID))
            case .input:
                self = .input(try container.decode(InputRef.self, forKey: .input))
            case .media:
                let id = try container.decode(MediaID.self, forKey: .mediaID)
                self = .media(id, startedAt: try container.decode(Date.self, forKey: .startedAt))
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .background(let background, let origin):
                try container.encode(Kind.background, forKey: .type)
                try container.encode(background, forKey: .background)
                try container.encode(origin, forKey: .origin)
            case .slide(let slideID):
                try container.encode(Kind.slide, forKey: .type)
                try container.encode(slideID, forKey: .slideID)
            case .input(let ref):
                try container.encode(Kind.input, forKey: .type)
                try container.encode(ref, forKey: .input)
            case .media(let id, let startedAt):
                try container.encode(Kind.media, forKey: .type)
                try container.encode(id, forKey: .mediaID)
                try container.encode(startedAt, forKey: .startedAt)
            }
        }
    }

    /// Thứ không khôi phục được vì đã bị xoá khỏi thư viện hoặc không còn chiếu được. Giao diện ghi một cảnh báo.
    public enum DroppedItem: Sendable, Hashable {
        /// Vị trí đang chiếu: nguồn không còn hoặc trang không còn.
        case live(LiveSource)
        /// Lớp trỏ tới media không còn.
        case layer(LayerKind)
        /// Cảnh đầu ra tự tạo không còn.
        case look(OutputTarget)
        /// Bản nhạc ở lớp Âm thanh không còn.
        case audio(MediaID)
        /// Bản trong hàng chờ không còn.
        case queued(MediaID)
    }
}

// MARK: - Mã hoá

extension ShowSnapshot: Codable {
    private enum CodingKeys: String, CodingKey {
        case version
        case savedAt
        case appBuild
        case activePlanID
        case selected
        case live
        case layers
        case backgroundUnderInput
        case pinnedInput
        case settings
        case looks
        case captionsVisible
        case captionLanguages
        case captionStyles
        case mediaMuted
        case isLocked
        case audio
        case audioQueue
        case timers
        case ledCountdown
        case autoAdvance
        case plannedStartEvent
        case planResume
        case layerEndOverride
        case endedLayers
        case stageMessage
        case layerTransport
        case itemRestore
        case zoomLookRestore
        case attachedLooks
        case zoomRibbon
        case pageTiming
    }

    /// Phần tử hỏng hoặc loại lạ (bản sau thêm) thì bỏ, phần còn lại vẫn đọc.
    private struct Lossy<Value: Decodable>: Decodable {
        var value: Value?

        init(from decoder: any Decoder) throws {
            value = try? Value(from: decoder)
        }
    }

    /// Giải mã khoan dung: trường lạ bỏ qua, trường thiếu lấy mặc định, khoá lớp hoặc đầu ra lạ bỏ qua. Chỉ `version`
    /// và `savedAt` bắt buộc.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        savedAt = try container.decode(Date.self, forKey: .savedAt)
        appBuild = try container.decodeIfPresent(String.self, forKey: .appBuild) ?? ""
        activePlanID = try container.decodeIfPresent(UUID.self, forKey: .activePlanID)
        selected = try container.decodeIfPresent(Lossy<LiveSource>.self, forKey: .selected)?.value
        live = try container.decodeIfPresent(Lossy<Live>.self, forKey: .live)?.value
        let rawLayers = try container.decodeIfPresent([String: Lossy<Layer>].self, forKey: .layers) ?? [:]
        layers = Self.keyed(rawLayers.compactMapValues(\.value), LayerKind.init(rawValue:))
        backgroundUnderInput = try container.decodeIfPresent(Lossy<Layer>.self, forKey: .backgroundUnderInput)?.value
        pinnedInput = try container.decodeIfPresent(Lossy<InputRef>.self, forKey: .pinnedInput)?.value
        settings = try container.decodeIfPresent(ShowSettings.self, forKey: .settings) ?? ShowSettings()
        let rawLooks = try container.decodeIfPresent([String: UUID].self, forKey: .looks) ?? [:]
        looks = Self.keyed(rawLooks, OutputTarget.init(rawValue:))
        let visible = try container.decodeIfPresent([String].self, forKey: .captionsVisible) ?? []
        captionsVisible = Set(visible.compactMap(OutputTarget.init(rawValue:)))
        let languages = try container.decodeIfPresent([String: String].self, forKey: .captionLanguages)
        let defaults = CaptionState.defaultLanguages
        captionLanguages = languages.map { Self.keyed($0, OutputTarget.init(rawValue:)) } ?? defaults
        let styles = try container.decodeIfPresent([String: String].self, forKey: .captionStyles) ?? [:]
        captionStyles = Self.keyed(styles.compactMapValues(CaptionStyle.init(rawValue:)), OutputTarget.init(rawValue:))
        mediaMuted = try container.decodeIfPresent(Bool.self, forKey: .mediaMuted) ?? false
        isLocked = try container.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        audio = try container.decodeIfPresent(Lossy<AudioLayerState>.self, forKey: .audio)?.value
        let queue = try container.decodeIfPresent([Lossy<MediaID>].self, forKey: .audioQueue) ?? []
        audioQueue = Array(queue.compactMap(\.value).prefix(ShowState.maxAudioQueue))
        let rawTimers = try container.decodeIfPresent([String: Lossy<TimerState>].self, forKey: .timers) ?? [:]
        // Thiết lập ngoài khoảng nhận hoặc thời gian đã chạy âm (tệp bị sửa tay): bỏ đồng hồ đó.
        let validTimers = rawTimers.compactMapValues(\.value).filter { _, timer in
            timer.setup.validated == timer.setup && timer.accumulated >= 0
        }
        timers = Self.keyed(validTimers) { name in
            Int(name).flatMap { TimerState.slots.contains($0) ? $0 : nil }
        }
        ledCountdown = (try? container.decodeIfPresent(Lossy<LedCountdown>.self, forKey: .ledCountdown))??.value
        // Số giây còn lại ngoài khoảng nhận (tệp bị sửa tay): bỏ hẹn giờ.
        let auto = try container.decodeIfPresent(Lossy<AutoAdvanceState>.self, forKey: .autoAdvance)?.value
        autoAdvance = auto.flatMap { value in
            value.remaining.isFinite && value.remaining >= 0
                && value.remaining <= SlideAction.autoAdvanceRange.upperBound ? value : nil
        }
        let started = try container.decodeIfPresent(Lossy<PlannedStartEvent>.self, forKey: .plannedStartEvent)
        plannedStartEvent = started?.value
        planResume = try container.decodeIfPresent(Lossy<Live>.self, forKey: .planResume)?.value
        stageMessage = try? container.decodeIfPresent(String.self, forKey: .stageMessage)
        let rawOverrides = try container.decodeIfPresent([String: Lossy<EndAction>].self, forKey: .layerEndOverride)
        layerEndOverride = Self.keyed((rawOverrides ?? [:]).compactMapValues(\.value), LayerKind.init(rawValue:))
        let ended = try container.decodeIfPresent([String].self, forKey: .endedLayers) ?? []
        endedLayers = Set(ended.compactMap(LayerKind.init(rawValue:)))
        let rawTransport = try? container.decodeIfPresent([String: Lossy<LayerTransport>].self, forKey: .layerTransport)
        layerTransport = Self.keyed(((rawTransport ?? nil) ?? [:]).compactMapValues(\.value), LayerKind.init(rawValue:))
        itemRestore = (try? container.decodeIfPresent(Lossy<ItemRestore>.self, forKey: .itemRestore))??.value
        zoomLookRestore =
            (try? container.decodeIfPresent(Lossy<ZoomLookRestore>.self, forKey: .zoomLookRestore))??.value
        let rawAttached = try? container.decodeIfPresent([Lossy<AttachedLookRestore>].self, forKey: .attachedLooks)
        attachedLooks = ((rawAttached ?? nil) ?? []).compactMap(\.value)
        zoomRibbon = (try? container.decodeIfPresent(Bool.self, forKey: .zoomRibbon)) ?? false
        pageTiming = (try? container.decodeIfPresent(Lossy<PageTimingRun>.self, forKey: .pageTiming))??.value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(savedAt, forKey: .savedAt)
        try container.encode(appBuild, forKey: .appBuild)
        try container.encodeIfPresent(activePlanID, forKey: .activePlanID)
        try container.encodeIfPresent(selected, forKey: .selected)
        try container.encodeIfPresent(live, forKey: .live)
        try container.encode(Self.raw(layers), forKey: .layers)
        try container.encodeIfPresent(backgroundUnderInput, forKey: .backgroundUnderInput)
        try container.encodeIfPresent(pinnedInput, forKey: .pinnedInput)
        try container.encode(settings, forKey: .settings)
        try container.encode(Self.raw(looks), forKey: .looks)
        try container.encode(captionsVisible.map(\.rawValue).sorted(), forKey: .captionsVisible)
        try container.encode(Self.raw(captionLanguages), forKey: .captionLanguages)
        try container.encode(Self.raw(captionStyles.mapValues(\.rawValue)), forKey: .captionStyles)
        try container.encode(mediaMuted, forKey: .mediaMuted)
        try container.encode(isLocked, forKey: .isLocked)
        try container.encodeIfPresent(audio, forKey: .audio)
        try container.encode(audioQueue, forKey: .audioQueue)
        let rawTimers = Dictionary(timers.map { (String($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
        try container.encode(rawTimers, forKey: .timers)
        try container.encodeIfPresent(ledCountdown, forKey: .ledCountdown)
        try container.encodeIfPresent(autoAdvance, forKey: .autoAdvance)
        try container.encodeIfPresent(plannedStartEvent, forKey: .plannedStartEvent)
        try container.encodeIfPresent(planResume, forKey: .planResume)
        try container.encodeIfPresent(stageMessage, forKey: .stageMessage)
        if !layerEndOverride.isEmpty {
            try container.encode(Self.raw(layerEndOverride), forKey: .layerEndOverride)
        }
        if !endedLayers.isEmpty {
            try container.encode(endedLayers.map(\.rawValue).sorted(), forKey: .endedLayers)
        }
        if !layerTransport.isEmpty {
            try container.encode(Self.raw(layerTransport), forKey: .layerTransport)
        }
        try container.encodeIfPresent(itemRestore, forKey: .itemRestore)
        try container.encodeIfPresent(zoomLookRestore, forKey: .zoomLookRestore)
        if !attachedLooks.isEmpty {
            try container.encode(attachedLooks, forKey: .attachedLooks)
        }
        if zoomRibbon {
            try container.encode(zoomRibbon, forKey: .zoomRibbon)
        }
        try container.encodeIfPresent(pageTiming, forKey: .pageTiming)
    }

    private static func keyed<Key: Hashable, Value>(_ raw: [String: Value], _ key: (String) -> Key?) -> [Key: Value] {
        var result: [Key: Value] = [:]
        for (name, value) in raw {
            if let typed = key(name) {
                result[typed] = value
            }
        }
        return result
    }

    private static func raw<Key: RawRepresentable, Value>(
        _ values: [Key: Value]
    ) -> [String: Value] where Key.RawValue == String {
        Dictionary(values.map { ($0.key.rawValue, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    /// Bộ mã hoá cố định: khoá xếp thứ tự, để hai lần ghi cùng nội dung ra cùng byte.
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    /// Đọc một ảnh chụp từ byte. Byte hỏng, tệp cụt, 0 byte, sai kiểu, hay số phiên bản lớn hơn bản này hiểu (không
    /// đoán): `nil`. Không ném, không sập.
    public static func decode(_ data: Data) -> ShowSnapshot? {
        guard !data.isEmpty, let snapshot = try? JSONDecoder().decode(ShowSnapshot.self, from: data) else {
            return nil
        }
        guard snapshot.version >= 1, snapshot.version <= currentVersion else {
            return nil
        }
        return snapshot
    }

    public func encoded() throws -> Data {
        try Self.makeEncoder().encode(self)
    }
}

// MARK: - Khôi phục

extension ShowSnapshot {
    /// Trạng thái để mở lại lúc `now`: áp các quy tắc "không khôi phục" (Đóng băng, Tập dượt, phụ đề về tắt), đối
    /// chiếu thư viện và bỏ thứ không còn (ghi vào `dropped`).
    ///
    /// - Vị trí đang chiếu tra lại trong chuỗi trang hiện có bằng đúng cách của lệnh trang kế và của
    ///   `contentDidChange` (``SlideSequence/index(of:)``, rồi chỉ số cũ nếu trang đã bị sửa): nguồn hoặc trang không
    ///   còn thì lớp chữ trống.
    /// - Video nền và media ghim chạy lại từ đầu (`startedAt = now`); trang lên màn lúc `now`.
    /// - Nhạc: đúng bản, vị trí tính tới ``savedAt``, ở trạng thái tạm dừng. Nhạc đang mờ dần thì không khôi phục.
    /// - Nguồn vào ghim giữ nguyên dù thiết bị chưa có: cắm lại là nhận, đúng quy tắc thiết bị ngoại vi.
    @MainActor public func restoredState(
        provider: any ShowContentProvider, now: Date
    ) -> (state: ShowState, dropped: [DroppedItem]) {
        var dropped: [DroppedItem] = []
        var state = ShowState(
            activePlanID: activePlanID, selected: selected, settings: settings, mediaMuted: mediaMuted,
            isLocked: isLocked)
        state.captions = CaptionState(visible: captionsVisible, language: captionLanguages, style: captionStyles)

        var slideChanged = false
        if let live {
            if let position = Self.relocate(live, provider: provider, now: now) {
                slideChanged = position.slideID != live.slideID
                state.live = position
                state.layers[.slide] = .slide(slideID: position.slideID)
            } else {
                dropped.append(.live(live.source))
            }
        } else if let slide = layers[.slide] {
            state.layers[.slide] = slide.state
        }

        for kind in LayerKind.allCases where kind != .slide {
            guard let layer = layers[kind] else {
                continue
            }
            if let restored = Self.validated(layer, provider: provider, now: now) {
                state.layers[kind] = restored
            } else {
                dropped.append(.layer(kind))
            }
        }
        restorePinnedBackground(into: &state, provider: provider, now: now, dropped: &dropped)
        restoreEndSettings(into: &state)
        if slideChanged, let position = state.live {
            refreshPageBackground(of: &state, position: position, provider: provider)
        }

        for (target, lookID) in looks {
            if OutputLook.builtIn(id: lookID, canvas: .fullHD) != nil || provider.look(lookID) != nil {
                state.looks[target] = lookID
            } else {
                dropped.append(.look(target))
            }
        }

        if let audio, audio.fadeOutUntil == nil {
            if provider.mediaURL(audio.mediaID) != nil {
                var paused = audio
                let position = audio.position(at: savedAt)
                paused.offset = position.isFinite ? max(0, position) : 0
                paused.startedAt = now
                paused.isPaused = true
                state.audio = paused
            } else {
                dropped.append(.audio(audio.mediaID))
            }
        }
        for mediaID in audioQueue {
            if provider.mediaURL(mediaID) != nil {
                state.audioQueue.append(mediaID)
            } else {
                dropped.append(.queued(mediaID))
            }
        }
        state.timers = timers
        // Chỉ khi khe còn Đồng hồ (tệp bị sửa tay thì bỏ).
        state.ledCountdown = ledCountdown.flatMap { timers[$0.slot] != nil ? $0 : nil }
        state.stageMessage = stageMessage.map { String($0.prefix(ShowState.maxStageMessage)) }
        // Giữ cả khi đã chọn chương trình khác: mục của chương trình cũ có thể vẫn đang chiếu, và sang mục khác vẫn
        // phải trả lại. Không chạy lại hành động.
        state.itemRestore = itemRestore
        // Chỉ giữ khi Zoom vẫn đang ghim: không có Zoom thì không còn gì để trả.
        state.zoomLookRestore = state.pinnedInput?.id.isZoom == true ? zoomLookRestore : nil
        restoreAttachedLooks(into: &state, provider: provider)
        state.zoomRibbon = zoomRibbon && state.pinnedInput?.id.zoomFeed != nil
        state.autoAdvance = restoredAutoAdvance(live: state.live)
        if var run = pageTiming, state.audio?.playbackID == run.playbackID {
            // Không tự chuyển khi chưa ai nhìn, như hẹn giờ tự sang trang.
            run.player.pauseByUser()
            state.pageTiming = run
        }
        if var event = plannedStartEvent {
            // Hoãn vì Đóng băng mà Hệ thống đã thoát: không tự sang mục khi vừa mở lại.
            if event.outcome == .deferred {
                event.outcome = .expired
            }
            state.plannedStartEvent = event
        }
        // Chỉ khi còn thuộc chương trình đang chọn (tệp bị sửa tay thì bỏ).
        if let planResume, case .planItem(let planID, _) = planResume.source, planID == activePlanID {
            state.planResume = LivePosition(
                source: planResume.source, slideIndex: planResume.slideIndex, slideID: planResume.slideID,
                wentLiveAt: planResume.wentLiveAt)
        }
        return (state, dropped)
    }

    /// Cảnh đi kèm (T1.31): media không trở lại lớp (đã hết, đã xoá) thì trả Cảnh trước như lúc media rời lớp.
    @MainActor private func restoreAttachedLooks(into state: inout ShowState, provider: any ShowContentProvider) {
        state.attachedLooks = attachedLooks
        for record in attachedLooks {
            if case .layer(let layer) = record.owner, state.pinnedMedia(layer) == nil {
                state.releaseAttachedLook(record.owner, isKnown: provider.hasLook)
            }
        }
    }

    /// Khi phát hết (T1.19): clip ghim đã hết không phát lại (nền về theo trang, lớp phủ trống); đổi ý tại chỗ chỉ giữ
    /// cho lớp còn media ghim.
    private func restoreEndSettings(into state: inout ShowState) {
        for layer in endedLayers {
            guard case .media? = state.layers[layer] else {
                continue
            }
            if layer == .background {
                state.layers[.background] = state.backgroundUnderInput
                state.backgroundUnderInput = nil
            } else {
                state.layers[layer] = nil
            }
        }
        for (layer, action) in layerEndOverride {
            if case .media? = state.layers[layer] {
                state.layerEndOverride[layer] = action
            }
        }
        // Video đang tạm dừng (T1.22): lần phát dựng lại có mốc mới, nên gắn mốc dừng vào lần phát mới, cùng vị trí.
        for (layer, transport) in layerTransport where transport.isPaused && LayerKind.pinnable.contains(layer) {
            guard case .media(let id, let since)? = state.layers[layer] else {
                continue
            }
            state.layerTransport[layer] = LayerTransport(
                playbackID: SceneResolver.pinnedPlaybackID(id, since: since, layer: layer), startedAt: since,
                offset: transport.safeOffset, isPaused: true)
        }
    }

    /// Hẹn giờ tự sang trang khi mở lại: chỉ khi đúng trang đó vẫn đang chiếu; tạm dừng với phần còn lại tính tới
    /// ``savedAt``, người trực bấm chạy tiếp.
    private func restoredAutoAdvance(live: LivePosition?) -> AutoAdvanceState? {
        guard var auto = autoAdvance, let live, live.slideID == auto.slideID else {
            return nil
        }
        let left = auto.remaining(at: savedAt)
        let range = SlideAction.autoAdvanceRange
        auto.remaining = left.isFinite ? min(max(left, 0), range.upperBound) : 0
        auto.dueAt = nil
        auto.isPausedByUser = true
        // Video của trang phát lại từ đầu khi mở lại: chờ nó hết lần nữa.
        auto.mediaEnded = false
        return auto
    }

    /// Nguồn vào và lớp nền đang ghim.
    ///
    /// - Nguồn vào nằm ở lớp Zoom (T1.25). Ảnh chụp ghi trước T1.25 để nguồn vào ở lớp nền và nền nằm dưới nó ở
    ///   ``backgroundUnderInput``: chuyển nguồn sang lớp Zoom, nền nằm dưới trở lại lớp nền (media ghim dưới Zoom
    ///   thành media ghim ở lớp nền). Ảnh chụp cũ không ghi lại; lần ghi kế tiếp đã theo dạng mới.
    /// - Media ghim ở lớp nền: giữ nền theo trang nằm dưới; media ghim không còn thì lớp nền trở lại nền nằm dưới như
    ///   khi bỏ ghim.
    @MainActor private func restorePinnedBackground(
        into state: inout ShowState, provider: any ShowContentProvider, now: Date, dropped: inout [DroppedItem]
    ) {
        func under() -> LayerState? {
            guard let saved = backgroundUnderInput else {
                return nil
            }
            let value = Self.validated(saved, provider: provider, now: now)
            if value == nil, !dropped.contains(.layer(.background)) {
                dropped.append(.layer(.background))
            }
            return value
        }
        switch layers[.background] {
        case .input(let ref)? where layers[.zoom] == nil && Self.isLegacyInputBackground(ref, pinnedInput: pinnedInput):
            // Dạng trước T1.25.
            state.layers[.zoom] = .input(pinnedInput ?? ref)
            state.layers[.background] = under()
            state.backgroundUnderInput = nil
        case .media?, .input?:
            if state.layers[.background] != nil {
                state.backgroundUnderInput = under()
            } else {
                // Media ghim không còn: lớp nền trở lại nền nằm dưới, như khi bỏ ghim.
                state.layers[.background] = under()
            }
        default:
            break
        }
        if case .input(let ref)? = state.layers[.zoom] {
            let pinned = pinnedInput.map { $0.id == ref.id ? $0 : ref } ?? ref
            state.pinnedInput = pinned
            state.layers[.zoom] = .input(pinned)
        } else {
            state.pinnedInput = nil
        }
    }

    /// Ảnh chụp trước T1.25 ghim nguồn vào ở lớp nền và ghi chính nguồn đó ở `pinnedInput`. Từ T1.27 nguồn ở nền
    /// không bao giờ là `pinnedInput` (một nguồn một lớp; `pinnedInput` chỉ nói lớp Zoom), nên hai mã trùng nhau là
    /// dạng cũ.
    static func isLegacyInputBackground(_ ref: InputRef, pinnedInput: InputRef?) -> Bool {
        pinnedInput?.id == ref.id
    }

    /// Trang đang chiếu đã bị sửa (mã trang đổi) mà trang mới có nền riêng: nền theo trang lấy nền đó, như
    /// `contentDidChange`.
    @MainActor private func refreshPageBackground(
        of state: inout ShowState, position: LivePosition, provider: any ShowContentProvider
    ) {
        guard let sequence = provider.sequence(for: position.source),
            sequence.slides.indices.contains(position.slideIndex)
        else {
            return
        }
        let slide = sequence.slides[position.slideIndex].slide
        guard slide.background.kind != .none else {
            return
        }
        let background = LayerState.background(slide.background, origin: slide.id)
        if state.isBackgroundPinned {
            state.backgroundUnderInput = background
        } else {
            state.layers[.background] = background
        }
    }

    @MainActor private static func relocate(
        _ live: Live, provider: any ShowContentProvider, now: Date
    ) -> LivePosition? {
        guard let sequence = provider.sequence(for: live.source) else {
            return nil
        }
        let saved = LivePosition(
            source: live.source, slideIndex: live.slideIndex, slideID: live.slideID, wentLiveAt: live.wentLiveAt)
        let index: Int
        if let found = sequence.index(of: saved) {
            index = found
        } else if sequence.slides.indices.contains(live.slideIndex) {
            index = live.slideIndex
        } else {
            return nil
        }
        return LivePosition(
            source: live.source, slideIndex: index, slideID: sequence.slides[index].slide.id, wentLiveAt: now)
    }

    /// Lớp còn chiếu được: media không còn thì `nil`; media ghim chạy lại từ `now`.
    @MainActor private static func validated(
        _ layer: Layer, provider: any ShowContentProvider, now: Date
    ) -> LayerState? {
        switch layer {
        case .background(let background, _):
            if background.kind == .media, let id = background.mediaID, provider.mediaURL(id) == nil {
                return nil
            }
            return layer.state
        case .slide, .input:
            return layer.state
        case .media(let id, _):
            return provider.mediaURL(id) == nil ? nil : .media(id, startedAt: now)
        }
    }
}

/// Nơi `ShowController` giao trạng thái sau mỗi lệnh có tác dụng (TR.2). `record` gọi trên luồng chính, phải trả về
/// ngay: không chạm đĩa, không chờ.
public protocol ShowJournaling: Sendable {
    func record(_ state: ShowState)
}
