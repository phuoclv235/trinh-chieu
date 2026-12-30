import Foundation

// Tệp nguy hiểm: trạng thái trình chiếu là thứ giao diện, remote và nút trình chiếu cùng đọc.

/// Ảnh chụp trạng thái trình chiếu. Giao diện chỉ đọc giá trị này.
public struct ShowState: Sendable, Equatable {
    public var activePlanID: UUID?
    public var selected: LiveSource?
    /// `nil` là lớp chữ trống.
    public var live: LivePosition?
    /// Chỉ chứa lớp có nội dung.
    public var layers: [LayerKind: LayerState]
    public var isFrozen: Bool
    public var isRehearsal: Bool
    public var settings: ShowSettings
    /// Cảnh đầu ra đang áp cho từng đầu ra. Thiếu khoá là bố cục "Toàn màn".
    public var looks: [OutputTarget: UUID]
    /// Phụ đề trực tiếp (TP.1). Mặc định: tắt, không nơi nào hiện.
    public var captions: CaptionState
    /// Nguồn vào đang ghim (TZ.3). Khác `nil` thì `layers[.zoom]` là `.input` của chính nguồn này. Từ T1.25 nguồn vào
    /// nằm ở lớp Zoom riêng (trên chữ, dưới Clip), không còn chiếm lớp nền; ảnh chụp cũ có `.input` ở lớp nền được
    /// chuyển khi khôi phục (``ShowSnapshot/restoredState(provider:now:)``).
    public var pinnedInput: InputRef?
    /// Nền theo trang nằm dưới media đang ghim ở lớp nền (T1.17): vẫn đổi theo trang như khi không ghim, và lớp nền
    /// trở lại nó khi bỏ ghim. `nil` khi không ghim. Tên giữ từ TZ.3 (khi nguồn vào còn ghim ở lớp nền) để không đổi
    /// khoá của ảnh chụp khôi phục.
    public var backgroundUnderInput: LayerState?
    /// Tiếng media đang bị tắt bằng lệnh (T1.15): video nền và video trong trang phát im lặng, hình không đổi. Tự về
    /// `false` khi một video mới bắt đầu phát, khi xoá lớp nền và khi xoá tất cả.
    public var mediaMuted: Bool
    /// Khoá khi đang nhóm (TD.2): chặn sửa chương trình đang chạy (``ShowState/verdict(for:provider:)``) và đổi
    /// chương trình. Mặc định tắt, không nhớ qua lần khởi động.
    public var isLocked: Bool
    /// Lớp Âm thanh (T1.18): lớp không hình, độc lập với ba lớp hình. `nil` là lớp trống.
    public var audio: AudioLayerState?
    /// Bản chờ phát sau bản đang phát, theo thứ tự. Rỗng là không có bản chờ. Tối đa ``ShowState/maxAudioQueue``.
    public var audioQueue: [MediaID]
    /// Đồng hồ 1 đến 4 (TD.5), chỉ chứa khe đã đặt. Không đổi theo giây: giá trị tính từ mốc lúc dựng cảnh.
    public var timers: [Int: TimerState]
    /// Khối đếm ngược đang trên LED (TB.5). `nil`: không có. Khôi phục sau crash.
    public var ledCountdown: LedCountdown?
    /// Thông báo đang hiện trên màn hình nhắc (`setStageMessage`). Không lên LED, không nhớ qua lần khởi động.
    public var stageMessage: String?
    /// Lúc bắt đầu nhấp nháy lời nhắn (`flashStageMessage(true)`). Chớp ``StageLayout/messageFlashDuration`` giây rồi
    /// tự về `nil`; gửi lời nhắn mới hay xoá cũng về `nil`. Không nhớ qua lần khởi động.
    public var stageMessageFlashStart: Date?
    /// Hình Zoom trên màn hình nhắc (⌃⌘Z): tắt, khung nhỏ ở góc, toàn màn. Không nhớ qua lần khởi động.
    public var stageInput: StageInputMode = .off
    /// Lớp Zoom ở kiểu Dải (TB.6): người dự thành một hàng khung nhỏ ngay trên phần khuất của Màn LED, chữ co lên
    /// trên (``ZoomRibbonPlacement``). Chỉ có nghĩa khi lớp Zoom đang có nguồn; bật Zoom toàn màn (`setInputLive`) hay
    /// gỡ lớp Zoom là về `false`. Khôi phục sau crash.
    public var zoomRibbon: Bool = false
    /// Độ dài tối đa của thông báo màn hình nhắc.
    public static let maxStageMessage = 200

    /// Media vừa bị tự nhả khỏi lớp nền khi sang mục có nền riêng (T1.17): giao diện mời "Ghim lại" bằng
    /// `setLayerMedia(.background, mã)`. Về `nil` khi ghim, bỏ ghim, xoá nền hoặc sang mục khác.
    public var releasedBackgroundOverride: MediaID?
    /// Lần xoá lớp có mờ dần gần nhất (TD.3). Lớp đã trống ngay trong trạng thái; giá trị này chỉ để biết lần bấm xoá
    /// lặp lại có rơi vào lúc đang mờ không (``isFadingOut(_:at:)``).
    public var lastClear: LayerClear?
    /// Hẹn giờ tự sang trang đang chờ (TD.4). `nil`: không có hẹn giờ.
    public var autoAdvance: AutoAdvanceState?
    /// Nhịp trang đang theo (TA.6): trang tự chuyển theo vị trí bản nhạc ở lớp Âm thanh. `nil`: không theo. Khôi phục
    /// sau crash ở trạng thái tạm dừng bởi người trực.
    public var pageTiming: PageTimingRun?
    /// Hành động theo trang hoặc bước Thao tác nhanh của lần chạy gần nhất bị bỏ qua vì không dùng được (media đã xoá,
    /// Cảnh đầu ra không còn, Thao tác nhanh không còn). Rỗng là không có gì để cảnh báo. Không khôi phục.
    public var failedActions: [SlideAction] = []
    /// Những gì mục chương trình đang chiếu đã đổi khi vào mục và sẽ trả lại khi sang mục khác (TD.9). `nil`: không có
    /// gì để trả. Khôi phục sau crash.
    public var itemRestore: ItemRestore?
    /// Cảnh Màn LED trước khi bật Zoom đổi sang ``ShowSettings/zoomLookID`` (Phuoc 2026-12-16 chọn A): tắt Zoom thì
    /// trả về. `nil`: không có gì để trả. Khôi phục sau crash.
    public var zoomLookRestore: ZoomLookRestore?
    /// Cảnh đi kèm đang mượn Màn LED (T1.31), theo thứ tự lên màn. Rỗng: không có gì để trả. Khôi phục sau crash.
    public var attachedLooks: [AttachedLookRestore] = []
    /// Lần tới giờ bắt đầu của chương trình gần nhất đã xử lý khi mục đang chiếu có hành vi "khi tới giờ" (TD.6):
    /// để không làm lại, và để màn điều khiển báo "Đã tới giờ nhóm". `nil`: chưa có.
    public var plannedStartEvent: PlannedStartEvent?
    /// Trang của chương trình đang dở khi lên màn một nguồn ngoài chương trình (ô Bảng bấm nhanh, bài từ thư viện,
    /// Kinh Thánh), TD.7: hết trang của nguồn đó thì `next` trở về đúng trang này. `nil` khi đang chiếu mục chương
    /// trình, khi đổi chương trình. Không khôi phục.
    public var planResume: LivePosition?
    /// Các lần phát video đã chạy tới cuối (hoặc hỏng hẳn) mà còn trên màn, đang giữ khung cuối (T1.19). Tự dọn khi lần
    /// phát rời màn.
    public var endedPlaybacks: Set<UUID> = []
    /// Mốc thời gian của video ghim ở từng lớp (T1.22). Không có mục: video chạy liên tục từ lúc ghim. Mục của lần
    /// phát không còn ghim tự bị xoá sau mỗi lệnh.
    public var layerTransport: [LayerKind: LayerTransport] = [:]
    /// Đổi ý tại chỗ Khi phát hết theo lớp (`.background`, `.overlay`), T1.19. Mất khi nội dung lớp đổi.
    public var layerEndOverride: [LayerKind: EndAction] = [:]
    /// Lớp có "Phát tiếp…" vừa không chạy được (đích mất, đích là âm thanh, quay quá nhanh), để màn điều khiển cảnh
    /// báo. Về rỗng khi lớp đổi nội dung. Không khôi phục.
    public var failedEndCue: [LayerKind: MediaID] = [:]

    /// Media đang ghim làm nền (T1.17). Khác `nil` thì lệnh đổi trang không thay lớp nền.
    public var backgroundOverride: MediaID? {
        if case .media(let id, _)? = layers[.background] {
            return id
        }
        return nil
    }

    /// Media đang ở lớp phủ (T1.17), trên lớp chữ.
    public var overlayMedia: MediaID? {
        if case .media(let id, _)? = layers[.overlay] {
            return id
        }
        return nil
    }

    /// Media đang ở lớp Clip, trên lớp chữ, dưới lớp phủ.
    public var clipMedia: MediaID? {
        if case .media(let id, _)? = layers[.clip] {
            return id
        }
        return nil
    }

    /// Lớp nền đang ghim media hoặc nguồn vào (T1.27): nền theo trang nằm ở ``backgroundUnderInput``.
    public var isBackgroundPinned: Bool {
        switch layers[.background] {
        case .media?, .input?:
            return true
        default:
            return false
        }
    }

    /// Lớp đang chứa nguồn vào `id` (T1.27: Zoom, Nền hoặc Lớp phủ; một nguồn chỉ ở một lớp).
    public func layer(holdingInput id: InputSourceID) -> LayerKind? {
        for layer in [LayerKind.zoom, .background, .overlay] {
            if case .input(let ref)? = layers[layer], ref.id == id {
                return layer
            }
        }
        return nil
    }

    /// Số bản tối đa trong hàng chờ.
    public static let maxAudioQueue = 50

    public init(
        activePlanID: UUID? = nil, selected: LiveSource? = nil, live: LivePosition? = nil,
        layers: [LayerKind: LayerState] = [:], isFrozen: Bool = false, isRehearsal: Bool = false,
        settings: ShowSettings = ShowSettings(), looks: [OutputTarget: UUID] = [:],
        captions: CaptionState = CaptionState(), pinnedInput: InputRef? = nil,
        backgroundUnderInput: LayerState? = nil, mediaMuted: Bool = false, isLocked: Bool = false,
        audio: AudioLayerState? = nil, audioQueue: [MediaID] = [], timers: [Int: TimerState] = [:]
    ) {
        self.activePlanID = activePlanID
        self.selected = selected
        self.live = live
        self.layers = layers
        self.isFrozen = isFrozen
        self.isRehearsal = isRehearsal
        self.settings = settings
        self.looks = looks
        self.captions = captions
        self.pinnedInput = pinnedInput
        self.backgroundUnderInput = backgroundUnderInput
        self.mediaMuted = mediaMuted
        self.isLocked = isLocked
        self.audio = audio
        self.audioQueue = audioQueue
        self.timers = timers
    }

    /// Lệnh của phím F4 (T1.18): lớp Âm thanh đang phát thì mờ dần rồi dừng; lớp Âm thanh trống (hoặc đang mờ dần)
    /// thì tắt tiếng media; không còn gì thì `nil`. Bộ điều khiển bỏ qua lệnh tắt tiếng khi không có video nào.
    /// `true` khi lớp `layer` vừa bị xoá có mờ dần và lúc `now` vẫn còn trong thời lượng mờ.
    /// Lần xoá tất cả có mờ dần (``LayerClear/isAll``) tính cho mọi lớp.
    public func isFadingOut(_ layer: LayerKind, at now: Date) -> Bool {
        guard let lastClear, lastClear.isAll || lastClear.layer == layer, lastClear.duration > 0 else {
            return false
        }
        let elapsed = now.timeIntervalSince(lastClear.at)
        return elapsed >= 0 && elapsed < lastClear.duration
    }

    public func audioClearAction() -> ShowCommand? {
        if let audio, audio.fadeOutUntil == nil {
            return .stopAudio(fade: settings.audioFadeDuration)
        }
        return mediaMuted ? nil : .setMediaMuted(true)
    }
}

/// Hẹn giờ tự sang trang (TD.4). Chỉ lưu mốc: số giây còn lại tính từ ``dueAt`` lúc dựng.
public struct AutoAdvanceState: Sendable, Hashable, Codable {
    /// Trang đã đặt hẹn giờ; trang khác lên màn thì hẹn giờ mất.
    public var slideID: UUID
    /// Lúc tới hạn. `nil` khi đang tạm dừng (bởi người trực hoặc Đóng băng).
    public var dueAt: Date?
    /// Giây còn lại lúc tạm dừng.
    public var remaining: Double
    public var then: AdvanceTarget
    /// Người trực tạm dừng (hoặc vừa khôi phục sau crash): bỏ Đóng băng không tự chạy tiếp.
    public var isPausedByUser: Bool
    /// Chờ video của trang phát hết (T1.19); `remaining` là trần chờ.
    public var onMediaEnd: Bool
    /// Tín hiệu hết đã tới lúc đang tạm dừng hoặc Đóng băng: chạy tiếp là sang ngay.
    public var mediaEnded: Bool

    public init(
        slideID: UUID, dueAt: Date?, remaining: Double, then: AdvanceTarget, isPausedByUser: Bool = false,
        onMediaEnd: Bool = false, mediaEnded: Bool = false
    ) {
        self.slideID = slideID
        self.dueAt = dueAt
        self.remaining = remaining
        self.then = then
        self.isPausedByUser = isPausedByUser
        self.onMediaEnd = onMediaEnd
        self.mediaEnded = mediaEnded
    }

    private enum CodingKeys: String, CodingKey {
        case slideID
        case dueAt
        case remaining
        case then
        case isPausedByUser
        case onMediaEnd
        case mediaEnded
    }

    /// Ảnh chụp ghi trước T1.19 thiếu `onMediaEnd`, `mediaEnded`: `false`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        slideID = try container.decode(UUID.self, forKey: .slideID)
        dueAt = try container.decodeIfPresent(Date.self, forKey: .dueAt)
        remaining = try container.decode(Double.self, forKey: .remaining)
        then = try container.decode(AdvanceTarget.self, forKey: .then)
        isPausedByUser = try container.decode(Bool.self, forKey: .isPausedByUser)
        onMediaEnd = try container.decodeIfPresent(Bool.self, forKey: .onMediaEnd) ?? false
        mediaEnded = try container.decodeIfPresent(Bool.self, forKey: .mediaEnded) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(slideID, forKey: .slideID)
        try container.encodeIfPresent(dueAt, forKey: .dueAt)
        try container.encode(remaining, forKey: .remaining)
        try container.encode(then, forKey: .then)
        try container.encode(isPausedByUser, forKey: .isPausedByUser)
        if onMediaEnd {
            try container.encode(onMediaEnd, forKey: .onMediaEnd)
        }
        if mediaEnded {
            try container.encode(mediaEnded, forKey: .mediaEnded)
        }
    }

    public var isPaused: Bool { dueAt == nil }

    /// Giây còn lại lúc `now`, không âm.
    public func remaining(at now: Date) -> Double {
        guard let dueAt else {
            return remaining
        }
        return max(0, dueAt.timeIntervalSince(now))
    }

    /// Tạm dừng lúc `now`: giữ phần còn lại.
    mutating func pause(at now: Date) {
        guard dueAt != nil else {
            return
        }
        remaining = remaining(at: now)
        dueAt = nil
    }

    /// Chạy tiếp lúc `now` với phần còn lại; video của trang đã hết trong lúc dừng thì tới hạn ngay.
    mutating func resume(at now: Date) {
        guard dueAt == nil else {
            return
        }
        dueAt = mediaEnded ? now : now.addingTimeInterval(remaining)
    }
}

/// Một lần tới giờ bắt đầu của chương trình khi mục đang chiếu có ``PlanPresentationItem/atPlannedStart`` (TD.6).
public struct PlannedStartEvent: Sendable, Hashable, Codable {
    /// Kết quả.
    public enum Outcome: String, Sendable, Hashable, Codable {
        /// Chờ bấm: vòng chạy tiếp, màn điều khiển báo "Đã tới giờ nhóm".
        case waiting
        /// Đã huỷ tự sang trang, nhạc mờ dần.
        case stopped
        /// Đã sang mục kế.
        case wentNext
        /// Sang mục kế đang hoãn vì Đóng băng (tối đa ``ShowController/plannedStartFreezeLimit`` giây).
        case deferred
        /// Hoãn quá lâu hoặc Hệ thống vừa mở lại: bỏ, chỉ báo.
        case expired
        /// Đồng hồ nhảy qua giờ bắt đầu (máy ngủ rồi thức): không làm gì, chỉ báo.
        case missed
        /// Không có mục kế chiếu được.
        case noNextItem
    }

    public var planID: UUID
    public var itemID: UUID
    /// Giờ bắt đầu (mốc đầy đủ, nên mang cả ngày).
    public var startAt: Date
    /// Lúc xử lý.
    public var at: Date
    public var outcome: Outcome

    public init(planID: UUID, itemID: UUID, startAt: Date, at: Date, outcome: Outcome) {
        self.planID = planID
        self.itemID = itemID
        self.startAt = startAt
        self.at = at
        self.outcome = outcome
    }
}

/// Lần xoá lớp có mờ dần (TD.3): lớp nào, lúc nào, mờ bao lâu (giây). `isAll`: F1 xoá tất cả, mọi lớp đang mờ
/// (`layer` khi đó không có nghĩa).
public struct LayerClear: Sendable, Equatable {
    public var layer: LayerKind
    public var at: Date
    public var duration: Double
    public var isAll: Bool

    public init(layer: LayerKind, at: Date, duration: Double, isAll: Bool = false) {
        self.layer = layer
        self.at = at
        self.duration = duration
        self.isAll = isAll
    }
}

/// Bản nhạc đang ở lớp Âm thanh. Vị trí không lưu liên tục: tính từ `offset` tại mốc `startedAt`.
public struct AudioLayerState: Sendable, Equatable, Codable {
    public var mediaID: MediaID
    /// Đổi khi bắt đầu một lần phát mới (kể cả phát lại cùng tệp); bộ phát dùng để biết phải nạp lại.
    public var playbackID: UUID
    /// Mốc để tính vị trí; đổi khi tua, tạm dừng hoặc phát tiếp.
    public var startedAt: Date
    /// Vị trí (giây từ đầu bản) tại `startedAt`.
    public var offset: Double
    public var loop: Bool
    public var isPaused: Bool
    /// Đang mờ dần tới thời điểm này rồi lớp trống.
    public var fadeOutUntil: Date?
    /// Mục chương trình đã tự phát bản này (nhạc của mục, chế độ tự phát). Rời mục thì bản này mờ dần.
    public var autoPlayItemID: UUID?

    public init(
        mediaID: MediaID, playbackID: UUID = UUID(), startedAt: Date, offset: Double = 0, loop: Bool = false,
        isPaused: Bool = false, fadeOutUntil: Date? = nil, autoPlayItemID: UUID? = nil
    ) {
        self.mediaID = mediaID
        self.playbackID = playbackID
        self.startedAt = startedAt
        self.offset = offset
        self.loop = loop
        self.isPaused = isPaused
        self.fadeOutUntil = fadeOutUntil
        self.autoPlayItemID = autoPlayItemID
    }

    /// Vị trí (giây từ đầu bản) tại thời điểm `now`. Không biết độ dài bản nên không quấn vòng khi lặp.
    public func position(at now: Date) -> Double {
        isPaused ? offset : offset + max(0, now.timeIntervalSince(startedAt))
    }
}

/// Mốc thời gian của video ghim ở một lớp (T1.22), giống ``AudioLayerState``: vị trí tính từ `offset` tại mốc
/// `startedAt`. Không đổi `LayerState.media(_:startedAt:)` (gốc của `playbackID`), nên bộ phát không nạp lại.
public struct LayerTransport: Sendable, Equatable, Codable {
    /// Lần phát mà mốc này thuộc về (``SceneResolver/pinnedPlaybackID(_:since:layer:)``). Khác lần phát đang ghim thì
    /// mốc vô hiệu.
    public var playbackID: UUID
    /// Mốc để tính vị trí; đổi khi tạm dừng hoặc phát tiếp.
    public var startedAt: Date
    /// Vị trí (giây từ đầu clip) tại `startedAt`.
    public var offset: Double
    public var isPaused: Bool
    /// Mã lần tua gần nhất (T1.24); `nil`: chưa tua. Tạm dừng, phát tiếp giữ nguyên. Tệp cũ không có khoá này.
    public var seekID: UUID?

    public init(
        playbackID: UUID, startedAt: Date, offset: Double = 0, isPaused: Bool = false, seekID: UUID? = nil
    ) {
        self.playbackID = playbackID
        self.startedAt = startedAt
        self.offset = offset
        self.isPaused = isPaused
        self.seekID = seekID
    }

    /// `offset` dùng được: không hữu hạn hoặc âm (tệp trạng thái hỏng, remote gửi bậy) thì 0.
    public var safeOffset: Double {
        offset.isFinite && offset > 0 ? offset : 0
    }

    /// Vị trí (giây từ đầu clip) tại `now`. Không biết độ dài clip nên không quấn vòng khi lặp.
    public func position(at now: Date) -> Double {
        let elapsed = now.timeIntervalSince(startedAt)
        return isPaused ? safeOffset : safeOffset + (elapsed.isFinite ? max(0, elapsed) : 0)
    }
}

extension ShowState {
    /// Mốc còn hiệu lực của video ghim ở `layer`: lớp đang ghim đúng lần phát của mốc và lần phát chưa hết. `nil`:
    /// chạy liên tục (hoặc đã hết, đang giữ khung cuối).
    public func transport(of layer: LayerKind) -> LayerTransport? {
        guard let transport = layerTransport[layer], case .media(let id, let since)? = layers[layer],
            SceneResolver.pinnedPlaybackID(id, since: since, layer: layer) == transport.playbackID,
            !endedPlaybacks.contains(transport.playbackID)
        else {
            return nil
        }
        return transport
    }

    /// Video ghim ở `layer` đang tạm dừng.
    public func isLayerMediaPaused(_ layer: LayerKind) -> Bool {
        transport(of: layer)?.isPaused ?? false
    }

    /// Vị trí (giây từ đầu clip, chưa quấn vòng) của media ghim ở `layer` tại `now`; `nil` khi lớp không ghim media.
    public func pinnedPosition(_ layer: LayerKind, at now: Date) -> Double? {
        guard case .media(_, let since)? = layers[layer] else {
            return nil
        }
        if let transport = transport(of: layer) {
            return transport.position(at: now)
        }
        let elapsed = now.timeIntervalSince(since)
        return elapsed.isFinite ? max(0, elapsed) : 0
    }
}

/// Vị trí đang chiếu.
public struct LivePosition: Sendable, Equatable {
    public var source: LiveSource
    public var slideIndex: Int
    public var slideID: UUID
    public var wentLiveAt: Date

    public init(source: LiveSource, slideIndex: Int, slideID: UUID, wentLiveAt: Date) {
        self.source = source
        self.slideIndex = slideIndex
        self.slideID = slideID
        self.wentLiveAt = wentLiveAt
    }
}

/// Nội dung của một lớp.
public enum LayerState: Sendable, Equatable {
    /// `origin` là `slideID` hoặc `id` của mẫu, hoặc mã media băm thành UUID; dùng làm `contentID`.
    case background(SlideBackground, origin: UUID)
    case slide(slideID: UUID)
    /// Nguồn vào ghim ở lớp Zoom (TZ.3, T1.25), lớp Nền hoặc Lớp phủ (T1.27).
    case input(InputRef)
    /// Media ghim vào lớp nền hoặc lớp phủ bằng khung Media (T1.17), độc lập với trang. `startedAt` là lúc ghim: video
    /// chạy từ đó và không phát lại khi đổi trang.
    case media(MediaID, startedAt: Date)
}

/// Thiết lập trình chiếu.
public struct ShowSettings: Sendable, Equatable, Codable {
    /// Trang cuối + trang kế thì sang mục kế của chương trình.
    public var advanceToNextItem: Bool = true
    /// Thời lượng mờ dần (giây) khi F4 dừng lớp Âm thanh hoặc khi rời mục có nhạc tự phát (T1.18).
    public var audioFadeDuration: Double = 1.5
    /// Thời lượng mờ dần (giây) khi xoá một lớp hình hoặc F1 xoá tất cả (TD.3; Phuoc 2026-12-28 chọn 0,8 giây),
    /// 0...3; 0 là cắt ngay. Bấm xoá lặp khi đang mờ thì cắt ngay.
    public static let defaultClearFade: Double = 0.8
    public var clearFadeDuration: Double = ShowSettings.defaultClearFade
    /// Công tắc tổng "Chạy hành động theo trang" (TD.4). Tắt: trang lên màn không chạy hành động, không đặt hẹn giờ tự
    /// sang trang.
    public var runSlideActions: Bool = true
    /// Cỡ chữ trang trên màn hình nhắc so với mặc định (⌃⌘+, ⌃⌘−, thanh "Chữ trang" ở Cài đặt › Màn hình nhắc),
    /// ``stageTextScaleRange``. Trang kế và ghi chú nhân thêm cỡ riêng của chúng trong ``stage``.
    public var stageTextScale: Double = 1
    /// Bật tắt, cỡ từng khối thông tin của màn hình nhắc (Phuoc 2026-12-11, mẫu `design/stage-settings.html`).
    public var stage: StageDisplayOptions = StageDisplayOptions()
    /// Cảnh Màn LED khi bật Zoom (F4, hàng Zoom, hành động "Bật Zoom"): bật Zoom thì Màn LED đổi sang Cảnh này, tắt
    /// Zoom thì trả về Cảnh trước đó. `nil`: bật Zoom không đổi Cảnh (như trước).
    public var zoomLookID: UUID?
    /// Làm mờ và tối Nền, Trang chiếu dưới khung Zoom khi Zoom đang trên Màn LED (Phuoc 2026-12-16: "Khi chuyển Zoom
    /// thì tự động blur và tối nền đang chiếu để làm BG cho màn Zoom"). Mặc định bật; tắt Zoom là rõ lại.
    public var zoomBackdrop: Bool = true
    /// Tự bật nhịp trang (TA.6, Cài đặt › Trực tiếp): bản nhạc của một nhịp bắt đầu phát khi bộ trình chiếu của nhịp
    /// đang lên màn thì trang tự chuyển. Mặc định **tắt** (2026-12-17, an toàn cho LED): chỉ theo khi người trực gọi
    /// `setPageTiming` hoặc bật thiết lập này.
    public var followPageTiming: Bool = false
    /// Kiểu đếm ngược trên LED (TB.5), theo thứ tự trên bảng kiểu. Luôn còn ít nhất một kiểu: rỗng thì là ba kiểu dựng
    /// sẵn.
    public var countdownStyles: [CountdownStyle] = CountdownStyle.builtIns {
        didSet {
            if countdownStyles.isEmpty {
                countdownStyles = CountdownStyle.builtIns
            }
        }
    }
    /// Kiểu đã chọn cho từng khe Đồng hồ (TB.5). Thiếu: kiểu đầu tiên.
    public var countdownSlotStyles: [Int: UUID] = [:]
    /// Kiểu Dải Zoom dưới màn LED (TB.6): Trôi hay Tĩnh, tốc độ, cỡ khung, tràn xuống phần khuất.
    public var zoomRibbonStyle: ZoomRibbonStyle = ZoomRibbonStyle()
    /// Vị trí trực tiếp của khối Zoom và khối phụ đề theo từng Cảnh đầu ra (Phuoc chọn 2026-12-24), lưu theo máy.
    public var livePlacements: LivePlacements = LivePlacements()
    /// Nhịp morph khi lớp trên LED đổi chỗ, đổi cỡ (Phuoc chọn A 2026-12-28, Cài đặt › Trực tiếp): Vừa 0,6 giây mặc
    /// định, Tắt là nhảy thẳng như trước. Chỉ ghi ra JSON khi khác mặc định.
    public var layerMorph: LayerMorphPace = .medium
    /// Đang kéo một khối trong Chỉnh vị trí: lớp bám tay (``LayerMorph/followsHand``). Trạng thái tạm của giao diện,
    /// không ghi ra JSON.
    public var placementDragging: Bool = false

    /// Morph của cảnh đầu ra chính và hình gửi Zoom theo thiết lập; `nil` khi Tắt và không kéo.
    public var sceneMorph: LayerMorph? {
        if placementDragging { return LayerMorph(pace: layerMorph, followsHand: true) }
        return layerMorph == .off ? nil : LayerMorph(pace: layerMorph)
    }

    /// Khoảng nhận của ``stageTextScale``.
    public static let stageTextScaleRange: ClosedRange<Double> = 0.5...2

    /// ``stageTextScale`` kẹp trong khoảng; không phải số thì 1.
    public var effectiveStageTextScale: Double {
        guard stageTextScale.isFinite else {
            return 1
        }
        return min(max(stageTextScale, Self.stageTextScaleRange.lowerBound), Self.stageTextScaleRange.upperBound)
    }

    /// Khoảng nhận của ``clearFadeDuration`` và của `fade` trong lệnh xoá lớp.
    public static let clearFadeRange: ClosedRange<Double> = 0...3

    public init(
        advanceToNextItem: Bool = true, audioFadeDuration: Double = 1.5,
        clearFadeDuration: Double = ShowSettings.defaultClearFade, runSlideActions: Bool = true,
        stageTextScale: Double = 1, stage: StageDisplayOptions = StageDisplayOptions(),
        zoomLookID: UUID? = nil, zoomBackdrop: Bool = true, followPageTiming: Bool = false
    ) {
        self.advanceToNextItem = advanceToNextItem
        self.audioFadeDuration = audioFadeDuration
        self.clearFadeDuration = clearFadeDuration
        self.runSlideActions = runSlideActions
        self.stageTextScale = stageTextScale
        self.stage = stage
        self.zoomLookID = zoomLookID
        self.zoomBackdrop = zoomBackdrop
        self.followPageTiming = followPageTiming
    }

    private enum CodingKeys: String, CodingKey {
        case advanceToNextItem
        case audioFadeDuration
        case clearFadeDuration
        case runSlideActions
        case stageTextScale
        case stage
        case zoomLookID
        case zoomBackdrop
        case followPageTiming
        case countdownStyles
        case countdownSlotStyles
        case zoomRibbonStyle
        case livePlacements
        case layerMorph
    }

    /// Phần tử hỏng thì bỏ, phần còn lại vẫn đọc.
    private struct LossyStyle: Decodable {
        var value: CountdownStyle?

        init(from decoder: any Decoder) throws {
            value = try? CountdownStyle(from: decoder)
        }
    }

    /// Thiết lập lưu trước T1.18, TD.3, TD.4 thiếu trường mới: lấy mặc định.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        advanceToNextItem = try container.decodeIfPresent(Bool.self, forKey: .advanceToNextItem) ?? true
        audioFadeDuration = try container.decodeIfPresent(Double.self, forKey: .audioFadeDuration) ?? 1.5
        clearFadeDuration =
            try container.decodeIfPresent(Double.self, forKey: .clearFadeDuration) ?? ShowSettings.defaultClearFade
        runSlideActions = try container.decodeIfPresent(Bool.self, forKey: .runSlideActions) ?? true
        stageTextScale = (try? container.decodeIfPresent(Double.self, forKey: .stageTextScale)) ?? 1
        stage = (try? container.decodeIfPresent(StageDisplayOptions.self, forKey: .stage)) ?? StageDisplayOptions()
        zoomLookID = (try? container.decodeIfPresent(UUID.self, forKey: .zoomLookID)) ?? nil
        zoomBackdrop = (try? container.decodeIfPresent(Bool.self, forKey: .zoomBackdrop)) ?? true
        followPageTiming = (try? container.decodeIfPresent(Bool.self, forKey: .followPageTiming)) ?? false
        // TB.5: thiếu, hỏng hoặc rỗng thì ba kiểu dựng sẵn; mã trùng thì giữ kiểu đầu.
        let rawStyles = ((try? container.decodeIfPresent([LossyStyle].self, forKey: .countdownStyles)) ?? nil) ?? []
        var seen: Set<UUID> = []
        let styles = rawStyles.compactMap(\.value).filter { seen.insert($0.id).inserted }
        countdownStyles = styles.isEmpty ? CountdownStyle.builtIns : styles
        let rawSlots = (try? container.decodeIfPresent([String: UUID].self, forKey: .countdownSlotStyles)) ?? nil
        var slots: [Int: UUID] = [:]
        for (name, id) in rawSlots ?? [:] {
            if let slot = Int(name), TimerState.slots.contains(slot) {
                slots[slot] = id
            }
        }
        countdownSlotStyles = slots
        zoomRibbonStyle =
            (try? container.decodeIfPresent(ZoomRibbonStyle.self, forKey: .zoomRibbonStyle)) ?? ZoomRibbonStyle()
        livePlacements =
            ((try? container.decodeIfPresent(LivePlacements.self, forKey: .livePlacements)) ?? nil) ?? LivePlacements()
        layerMorph = ((try? container.decodeIfPresent(LayerMorphPace.self, forKey: .layerMorph)) ?? nil) ?? .medium
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(advanceToNextItem, forKey: .advanceToNextItem)
        try container.encode(audioFadeDuration, forKey: .audioFadeDuration)
        try container.encode(clearFadeDuration, forKey: .clearFadeDuration)
        try container.encode(runSlideActions, forKey: .runSlideActions)
        try container.encode(stageTextScale, forKey: .stageTextScale)
        try container.encode(stage, forKey: .stage)
        try container.encodeIfPresent(zoomLookID, forKey: .zoomLookID)
        try container.encode(zoomBackdrop, forKey: .zoomBackdrop)
        try container.encode(followPageTiming, forKey: .followPageTiming)
        try container.encode(countdownStyles, forKey: .countdownStyles)
        if !countdownSlotStyles.isEmpty {
            let raw = Dictionary(
                countdownSlotStyles.map { (String($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
            try container.encode(raw, forKey: .countdownSlotStyles)
        }
        try container.encode(zoomRibbonStyle, forKey: .zoomRibbonStyle)
        if !livePlacements.isEmpty {
            try container.encode(livePlacements, forKey: .livePlacements)
        }
        if layerMorph != .medium {
            try container.encode(layerMorph, forKey: .layerMorph)
        }
    }

    /// Thời lượng mờ hiệu lực của một lệnh xoá lớp: `fade` của lệnh, không có thì thiết lập; kẹp trong 0...3, giá trị
    /// không phải số là 0 (cắt ngay).
    public func clearFade(_ fade: Double?) -> Double {
        let value = fade ?? clearFadeDuration
        guard value.isFinite else {
            return 0
        }
        return min(max(value, Self.clearFadeRange.lowerBound), Self.clearFadeRange.upperBound)
    }
}

/// Tuỳ chỉnh nhanh màn hình nhắc (bước A của phương án C, Phuoc chọn 2026-12-11): bật tắt và cỡ từng khối thông tin,
/// hàng ô lớn ở trên hay dưới, giây cảnh báo clip. Áp cho mọi bố cục của màn nhắc; máy lưu trong cài đặt của máy, không
/// nằm trong tệp chương trình.
public struct StageDisplayOptions: Sendable, Equatable, Codable {
    /// Các khối thông tin. Cỡ của `current` (chữ trang) là ``ShowSettings/stageTextScale``, không lưu ở đây.
    public enum Block: String, Sendable, Hashable, Codable, CaseIterable {
        case title
        case clock
        case countdown
        case clip
        case current
        case next
        case notes
    }

    /// Khoảng nhận của cỡ từng khối.
    public static let scaleRange: ClosedRange<Double> = 0.5...2
    /// Khoảng nhận của giây cảnh báo clip.
    public static let clipWarningRange: ClosedRange<Double> = 0...600

    /// Khối đang ẩn.
    public var hidden: Set<Block>
    /// Cỡ từng khối so với mặc định (1). Thiếu là 1.
    public var scales: [Block: Double]
    /// Hàng ô lớn (đếm ngược, clip còn lại) ở đáy màn thay vì đỉnh.
    public var widgetsAtBottom: Bool
    /// Clip còn dưới số giây này thì chữ chuyển vàng.
    public var clipWarning: Double
    /// Báo trước việc clip sắp làm khi hết, ở ô Clip trong những giây cảnh báo cuối ("rồi giữ khung cuối", "rồi → tên";
    /// T1.19 PR 3b, Phuoc duyệt 2026-12-17: mặc định tắt). Chỉ ghi ra JSON khi bật.
    public var clipEndNotice: Bool

    public init(
        hidden: Set<Block> = [], scales: [Block: Double] = [:], widgetsAtBottom: Bool = false,
        clipWarning: Double = 10, clipEndNotice: Bool = false
    ) {
        self.hidden = hidden
        self.scales = scales
        self.widgetsAtBottom = widgetsAtBottom
        self.clipWarning = clipWarning
        self.clipEndNotice = clipEndNotice
    }

    public func isVisible(_ block: Block) -> Bool {
        !hidden.contains(block)
    }

    /// Cỡ hiệu lực của `block`, kẹp trong ``scaleRange``; không phải số thì 1. `current` luôn 1.
    public func scale(_ block: Block) -> Double {
        guard block != .current, let value = scales[block], value.isFinite else {
            return 1
        }
        return min(max(value, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
    }

    /// Giây cảnh báo clip kẹp trong ``clipWarningRange``; không phải số thì 10.
    public var effectiveClipWarning: Double {
        guard clipWarning.isFinite else {
            return 10
        }
        return min(max(clipWarning, Self.clipWarningRange.lowerBound), Self.clipWarningRange.upperBound)
    }

    private enum CodingKeys: String, CodingKey {
        case hidden
        case scales
        case widgetsAtBottom
        case clipWarning
        case clipEndNotice
    }

    /// Đọc khoan dung: khối lạ (bản sau thêm) bỏ qua, trường thiếu lấy mặc định.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let hidden = (try? container.decodeIfPresent([String].self, forKey: .hidden)) ?? []
        self.hidden = Set(hidden.compactMap(Block.init(rawValue:)))
        let scales = (try? container.decodeIfPresent([String: Double].self, forKey: .scales)) ?? [:]
        var parsed: [Block: Double] = [:]
        for (key, value) in scales {
            if let block = Block(rawValue: key) {
                parsed[block] = value
            }
        }
        self.scales = parsed
        widgetsAtBottom = (try? container.decodeIfPresent(Bool.self, forKey: .widgetsAtBottom)) ?? false
        clipWarning = (try? container.decodeIfPresent(Double.self, forKey: .clipWarning)) ?? 10
        clipEndNotice = (try? container.decodeIfPresent(Bool.self, forKey: .clipEndNotice)) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(hidden.map(\.rawValue).sorted(), forKey: .hidden)
        try container.encode(
            Dictionary(scales.map { ($0.key.rawValue, $0.value) }, uniquingKeysWith: { first, _ in first }),
            forKey: .scales)
        try container.encode(widgetsAtBottom, forKey: .widgetsAtBottom)
        try container.encode(clipWarning, forKey: .clipWarning)
        if clipEndNotice {
            try container.encode(true, forKey: .clipEndNotice)
        }
    }
}

/// Hình Zoom trên màn hình nhắc.
public enum StageInputMode: String, Sendable, Hashable, Codable, CaseIterable {
    case off
    case corner
    case full
    /// Zoom lớn ở nửa phải, chữ trang thu về nửa trái (Phuoc 2026-12-10: màn nhắc nhiều bố cục).
    case side

    /// Chế độ kế khi bấm ⌃⌘Z: Tắt, Góc, Cạnh chữ, Toàn màn, Tắt.
    public var next: StageInputMode {
        switch self {
        case .off: return .corner
        case .corner: return .side
        case .side: return .full
        case .full: return .off
        }
    }
}
