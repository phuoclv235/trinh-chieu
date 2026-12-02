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
    /// Nguồn vào đang ghim làm lớp nền (TZ.3). Khác `nil` thì `layers[.background]` là `.input` và lệnh đổi trang
    /// không thay lớp nền.
    public var pinnedInput: InputRef?
    /// Nền theo trang nằm dưới thứ đang ghim ở lớp nền (nguồn vào, TZ.3, hoặc media, T1.17): vẫn đổi theo trang như
    /// khi không ghim, bố cục có vùng nguồn vẽ nó dưới nguồn, và lớp nền trở lại nó khi bỏ ghim. `nil` khi không ghim.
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

    /// Media vừa bị tự nhả khỏi lớp nền khi sang mục có nền riêng (T1.17): giao diện mời "Ghim lại" bằng
    /// `setLayerMedia(.background, mã)`. Về `nil` khi ghim, bỏ ghim, xoá nền hoặc sang mục khác.
    public var releasedBackgroundOverride: MediaID?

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

    /// Lớp nền đang ghim (nguồn vào hoặc media): nền theo trang nằm ở ``backgroundUnderInput``.
    public var isBackgroundPinned: Bool {
        switch layers[.background] {
        case .input?, .media?:
            return true
        default:
            return false
        }
    }

    /// Số bản tối đa trong hàng chờ.
    public static let maxAudioQueue = 50

    public init(
        activePlanID: UUID? = nil, selected: LiveSource? = nil, live: LivePosition? = nil,
        layers: [LayerKind: LayerState] = [:], isFrozen: Bool = false, isRehearsal: Bool = false,
        settings: ShowSettings = ShowSettings(), looks: [OutputTarget: UUID] = [:],
        captions: CaptionState = CaptionState(), pinnedInput: InputRef? = nil,
        backgroundUnderInput: LayerState? = nil, mediaMuted: Bool = false, isLocked: Bool = false,
        audio: AudioLayerState? = nil, audioQueue: [MediaID] = []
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
    }

    /// Lệnh của phím F4 (T1.18): lớp Âm thanh đang phát thì mờ dần rồi dừng; lớp Âm thanh trống (hoặc đang mờ dần)
    /// thì tắt tiếng media; không còn gì thì `nil`. Bộ điều khiển bỏ qua lệnh tắt tiếng khi không có video nào.
    public func audioClearAction() -> ShowCommand? {
        if let audio, audio.fadeOutUntil == nil {
            return .stopAudio(fade: settings.audioFadeDuration)
        }
        return mediaMuted ? nil : .setMediaMuted(true)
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
    /// Nguồn vào ghim làm nền (TZ.3). Chỉ dùng ở khoá `.background`.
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

    public init(advanceToNextItem: Bool = true, audioFadeDuration: Double = 1.5) {
        self.advanceToNextItem = advanceToNextItem
        self.audioFadeDuration = audioFadeDuration
    }

    private enum CodingKeys: String, CodingKey {
        case advanceToNextItem
        case audioFadeDuration
    }

    /// Thiết lập lưu trước T1.18 thiếu `audioFadeDuration`: lấy mặc định.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        advanceToNextItem = try container.decodeIfPresent(Bool.self, forKey: .advanceToNextItem) ?? true
        audioFadeDuration = try container.decodeIfPresent(Double.self, forKey: .audioFadeDuration) ?? 1.5
    }
}
