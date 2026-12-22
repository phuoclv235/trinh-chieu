import CoreModel
import Foundation

// Tệp nguy hiểm: tên sự kiện `audio` và tên trường JSON ở đây là hợp đồng giữa máy chủ và máy con (TM.13,
// `plans/giai-doan-2b/TM.13-nhac-nen-tren-may-con.md`). Thêm vào kiểu tương thích ngược: máy con bản cũ bỏ sự kiện lạ
// (`NodeClient.ignoredEvents`), không tăng `NodeProtocolVersion.current`. Đổi tên hay nghĩa thì tăng và sửa
// `docs/giao-thuc-may-con.md`.

/// Bản nhạc đang ở lớp Âm thanh của máy chủ, gửi cho máy con (một phần ``AudioLayerState``). Mốc thời gian là giờ máy
/// chủ (mili giây từ 1970, như `videoClock` và `applyAt`); máy con đổi sang giờ của nó bằng ``ClockEstimator``.
///
/// Đọc khoan dung: `offset`, `loop`, `isPaused`, `fadeOutUntil` thiếu hay hỏng thì về mặc định; `mediaID` hỏng (không
/// qua ``MediaFileName/isValidID(_:)``), `playbackID` hay `startedAt` thiếu hoặc hỏng thì cả bản bị bỏ (``NodeAudio``
/// coi như `state == nil`). Lớp Âm thanh ở máy chủ không có mức âm lượng riêng nên không có trường `volume`.
public struct NodeAudioState: Sendable, Hashable, Codable {
    public var mediaID: MediaID
    /// Đổi khi máy chủ bắt đầu một lần phát mới (kể cả phát lại cùng tệp, lặp lại).
    public var playbackID: UUID
    /// Giờ máy chủ của mốc vị trí.
    public var startedAt: Date
    /// Vị trí (giây từ đầu bản) tại `startedAt`.
    public var offset: Double
    public var loop: Bool
    public var isPaused: Bool
    /// Giờ máy chủ mà bản mờ dần tới hết.
    public var fadeOutUntil: Date?

    public init(
        mediaID: MediaID, playbackID: UUID, startedAt: Date, offset: Double = 0, loop: Bool = false,
        isPaused: Bool = false, fadeOutUntil: Date? = nil
    ) {
        self.mediaID = mediaID
        self.playbackID = playbackID
        self.startedAt = startedAt
        self.offset = offset.isFinite ? max(offset, 0) : 0
        self.loop = loop
        self.isPaused = isPaused
        self.fadeOutUntil = fadeOutUntil
    }

    /// Bản của máy chủ (bỏ `autoPlayItemID`: máy con không cần biết mục nào tự phát).
    public init(_ state: AudioLayerState) {
        self.init(
            mediaID: state.mediaID, playbackID: state.playbackID, startedAt: state.startedAt, offset: state.offset,
            loop: state.loop, isPaused: state.isPaused, fadeOutUntil: state.fadeOutUntil)
    }

    /// Bản cho bộ phát của máy con: mốc dời thêm `shift` giây (giờ máy con trừ giờ máy chủ).
    public func layerState(shiftedBy shift: TimeInterval) -> AudioLayerState {
        let shift = shift.isFinite ? shift : 0
        return AudioLayerState(
            mediaID: mediaID, playbackID: playbackID, startedAt: startedAt.addingTimeInterval(shift), offset: offset,
            loop: loop, isPaused: isPaused, fadeOutUntil: fadeOutUntil?.addingTimeInterval(shift))
    }

    private enum CodingKeys: String, CodingKey {
        case mediaID
        case playbackID
        case startedAt
        case offset
        case loop
        case isPaused
        case fadeOutUntil
    }

    struct InvalidMedia: Error {}

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let mediaID = try container.decode(MediaID.self, forKey: .mediaID)
        guard MediaFileName.isValidID(mediaID) else {
            throw InvalidMedia()
        }
        let offset = ((try? container.decodeIfPresent(Double.self, forKey: .offset)) ?? nil) ?? 0
        self.init(
            mediaID: mediaID,
            playbackID: try container.decode(UUID.self, forKey: .playbackID),
            startedAt: try container.decode(Date.self, forKey: .startedAt),
            offset: offset,
            loop: ((try? container.decodeIfPresent(Bool.self, forKey: .loop)) ?? nil) ?? false,
            isPaused: ((try? container.decodeIfPresent(Bool.self, forKey: .isPaused)) ?? nil) ?? false,
            fadeOutUntil: (try? container.decodeIfPresent(Date.self, forKey: .fadeOutUntil)) ?? nil)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mediaID, forKey: .mediaID)
        try container.encode(playbackID, forKey: .playbackID)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encode(offset, forKey: .offset)
        try container.encode(loop, forKey: .loop)
        try container.encode(isPaused, forKey: .isPaused)
        try container.encodeIfPresent(fadeOutUntil, forKey: .fadeOutUntil)
    }
}

/// Sự kiện `audio` (TM.13): lớp Âm thanh của máy chủ, trạng thái đầy đủ (không phải lệnh). `state == nil` là dừng hẳn
/// (cũng gửi khi máy chủ đang Tập dượt, tiếng không ra loa). `crossfade`: giây mờ chéo từ bản cũ sang bản mới, như
/// ``AudioSink/audioDidChange(_:crossfade:)``.
public struct NodeAudio: Sendable, Hashable, Codable {
    /// Trần mờ chéo (giây), như trần mờ dần của máy chủ.
    public static let maxCrossfade: Double = 60
    public static let stopped = NodeAudio(state: nil)

    public var state: NodeAudioState?
    public var crossfade: Double

    public init(state: NodeAudioState?, crossfade: Double = 0) {
        self.state = state
        self.crossfade = crossfade.isFinite ? min(max(crossfade, 0), Self.maxCrossfade) : 0
    }

    private enum CodingKeys: String, CodingKey {
        case state
        case crossfade
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let state = (try? container.decodeIfPresent(NodeAudioState.self, forKey: .state)) ?? nil
        let crossfade = ((try? container.decodeIfPresent(Double.self, forKey: .crossfade)) ?? nil) ?? 0
        self.init(state: state, crossfade: crossfade)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(state, forKey: .state)
        try container.encode(crossfade, forKey: .crossfade)
    }
}

/// Việc sửa trôi nhạc nền của máy con.
public enum NodeAudioCorrection: Sendable, Hashable {
    /// Lệch dưới ngưỡng: để yên.
    case none
    /// Tua thẳng tới vị trí này (giây). Không chỉnh tốc độ phát: chỉnh tốc độ làm méo tiếng nhạc.
    case seek(Double)
}

/// Quy tắc thuần của nhạc nền trên máy con (TM.13).
public enum NodeAudioSync {
    /// Lệch từ ngưỡng này (giây) thì tua.
    public static let driftThreshold: TimeInterval = 0.15
    /// Máy chủ gửi lại `audio` đang phát mỗi chừng này giây để máy con sửa trôi.
    public static let resendInterval: TimeInterval = 10
    /// Máy chủ gửi `bye`: nhạc trên máy con mờ dần chừng này giây rồi dừng.
    public static let byeFade: TimeInterval = 1
    /// Sau khi mở bản mới, máy con so vị trí một lần sau chừng này giây (mở tệp làm bản trễ vài trăm mili giây).
    public static let firstCheckDelay: TimeInterval = 2

    /// Vị trí (giây từ đầu bản) phải phát lúc `nowMaster` (giờ máy chủ). Không quấn vòng khi lặp: máy chủ lặp bằng một
    /// lần phát mới. `delay`: độ trễ phát của máy con (TM.16, giây), vị trí lùi đúng chừng đó.
    public static func position(state: NodeAudioState, nowMaster: Date, delay: TimeInterval = 0) -> Double {
        guard !state.isPaused else {
            return state.offset
        }
        let elapsed = nowMaster.timeIntervalSince(state.startedAt) - delay
        return state.offset + (elapsed.isFinite ? max(0, elapsed) : 0)
    }

    /// So vị trí mong đợi với vị trí thật của bộ phát. Số hỏng thì để yên.
    public static func correction(expected: Double, actual: Double) -> NodeAudioCorrection {
        guard expected.isFinite, actual.isFinite, expected >= 0 else {
            return .none
        }
        return abs(expected - actual) < driftThreshold ? .none : .seek(expected)
    }

    /// Máy con chỉ tự phát nhạc nền khi "Tiếng trên máy con" là tự phát (``NodeAudioSource/local``) và có bản đang ở lớp
    /// Âm thanh; nhận tiếng chương trình (TM.15) thì không, nhạc đã nằm trong bản trộn.
    public static func shouldPlay(options: NodeOptions?, state: NodeAudioState?) -> Bool {
        options?.audioSource == .local && state != nil
    }

    /// Bản cho bộ phát của máy con: `masterNow` là giờ máy chủ ước lượng lúc `localNow` (giờ máy con). Chưa đo được đồng
    /// hồ (`nil`) thì coi hai đồng hồ như nhau. `delay`: độ trễ phát của máy con (TM.16, giây), mọi mốc lùi thêm chừng đó.
    public static func localState(
        _ state: NodeAudioState, masterNow: Date?, localNow: Date, delay: TimeInterval = 0
    ) -> AudioLayerState {
        let shift = masterNow.map { localNow.timeIntervalSince($0) } ?? 0
        return state.layerState(shiftedBy: shift + delay)
    }
}

/// Nơi nhận lớp Âm thanh ở máy chủ (TM.13): gọi bộ phát thật trước, rồi báo cùng trạng thái cho máy con qua `onChange`
/// (tầng ứng dụng đẩy vào hộp thư tới ``NodeHub/setAudio(_:)``, không chặn luồng chính). Đang Tập dượt (tiếng không ra
/// loa) thì máy con nhận `state == nil`; hết Tập dượt thì nhận lại trạng thái thật.
@MainActor public final class NodeAudioForwarder: AudioSink {
    public let inner: any AudioSink
    /// Bản máy con phải theo vừa đổi.
    public var onChange: (@MainActor (NodeAudio) -> Void)?
    /// Trạng thái thật lần giao cuối (kể cả khi đang Tập dượt).
    public private(set) var state: AudioLayerState?
    public private(set) var crossfade: Double = 0
    public private(set) var isRehearsal = false

    public init(inner: any AudioSink) {
        self.inner = inner
    }

    /// Bản máy con phải theo lúc này.
    public var current: NodeAudio {
        guard !isRehearsal, let state else {
            return .stopped
        }
        return NodeAudio(state: NodeAudioState(state), crossfade: crossfade)
    }

    public func audioDidChange(_ audio: AudioLayerState?, crossfade: Double) {
        inner.audioDidChange(audio, crossfade: crossfade)
        state = audio
        self.crossfade = crossfade
        guard !isRehearsal else {
            return
        }
        onChange?(current)
    }

    /// Bật, tắt Tập dượt. Không đổi thì không báo.
    public func setRehearsal(_ on: Bool) {
        guard on != isRehearsal else {
            return
        }
        isRehearsal = on
        // Hết Tập dượt: bản đang chạy lên ở đúng vị trí trên máy con, không mờ chéo.
        if !on {
            crossfade = 0
        }
        onChange?(current)
    }
}
