import CoreModel
import Foundation

/// Ngưỡng khớp video trên máy con (TM.7, kế hoạch giai đoạn 2b mục 4.3, 7).
public struct VideoSyncSettings: Sendable, Hashable {
    /// Lệch quá chừng này (giây) thì bắt đầu chỉnh tốc độ.
    public var correctAbove: TimeInterval = 0.040
    /// Đang chỉnh mà lệch dưới chừng này thì trả tốc độ về 1.
    public var settleBelow: TimeInterval = 0.010
    /// Lệch quá chừng này thì tua.
    public var seekAbove: TimeInterval = 0.5
    /// Số lần đo liên tiếp lệch quá `seekAbove` trước khi tua (một lần đọc hỏng không gây tua).
    public var seekConfirmations = 2
    /// Tốc độ chỉ được lệch 1 trong khoảng ± chừng này.
    public var maxRateDelta: Double = 0.05
    /// Độ lệch tốc độ tối thiểu khi đang chỉnh (để còn hội tụ khi đã gần).
    public var minRateDelta: Double = 0.004
    /// Tốc độ = 1 + lệch × `gain` (lệch 0,1 giây thì nhanh 5%).
    public var gain: Double = 0.5
    /// Tốc độ mới khác tốc độ đang đặt ít hơn chừng này thì giữ (chống rung).
    public var rateStep: Double = 0.002
    /// Hai lần tua cách nhau ít nhất chừng này giây; tua mà vẫn lệch lớn thì khoảng chờ nhân đôi tới `maxSeekCooldown`.
    public var seekCooldown: TimeInterval = 2
    public var maxSeekCooldown: TimeInterval = 30
    /// Bù trễ tua học được tối đa (giây).
    public var maxSeekLead: TimeInterval = 1
    /// Mốc vị trí máy chủ gửi cũ hơn chừng này giây thì bỏ, tính theo `startedAt`.
    public var anchorLifetime: TimeInterval = 10
    /// Gần cuối clip không lặp (giây): không chỉnh, không tua.
    public var endMargin: TimeInterval = 0.25

    public init() {}
}

/// Vị trí đích của một video trên máy con.
public enum VideoSyncTarget: Sendable, Hashable {
    /// Đang chạy, nên ở vị trí này (giây từ đầu clip, đã quấn vòng khi lặp).
    case playing(Double)
    /// Đang tạm dừng: bộ phát tự đứng đúng `pausedAt`, không chỉnh.
    case paused
    /// Không khớp được lúc này: chưa có đồng hồ, chưa tới lúc chạy, clip không lặp đã hết.
    case unknown

    /// Vị trí đích của `video` lúc `masterNow` (giờ máy chủ ước lượng bằng `ClockEstimator`; `nil` khi chưa đo).
    ///
    /// Có mốc vị trí của máy chủ (`anchor`, sự kiện `videoClock`) cùng lần tua và đủ mới thì tính từ mốc: máy chủ mở
    /// tệp mất vài trăm mili giây nên vị trí thật của nó trễ hơn `startedAt`. Không có thì theo `seek` rồi `startedAt`.
    ///
    /// `delay`: độ trễ phát của máy con (TM.16, giây). Vị trí đích là vị trí của máy chủ lúc `masterNow − delay`.
    public static func target(
        for video: VideoRef,
        masterNow: Date?,
        anchor: NodeVideoAnchor? = nil,
        duration: Double?,
        settings: VideoSyncSettings = VideoSyncSettings(),
        delay: TimeInterval = 0
    ) -> VideoSyncTarget {
        if video.pausedAt != nil {
            return .paused
        }
        guard let masterNow = masterNow?.addingTimeInterval(-delay) else {
            return .unknown
        }
        var position: Double
        if let anchor, anchor.playbackID == video.playbackID, anchor.seekID == video.seek?.id, !anchor.paused,
            anchor.position.isFinite, anchor.position >= 0,
            abs(masterNow.timeIntervalSince(anchor.at)) <= settings.anchorLifetime,
            video.seek.map({ anchor.at >= $0.at }) ?? true
        {
            position = anchor.position + masterNow.timeIntervalSince(anchor.at)
        } else if let seek = video.seek {
            position = seek.position(at: masterNow, paused: false)
        } else {
            position = masterNow.timeIntervalSince(video.startedAt)
        }
        guard position.isFinite, position >= 0 else {
            return .unknown
        }
        if let duration, duration.isFinite, duration > 0 {
            if video.loop {
                position = position.truncatingRemainder(dividingBy: duration)
            } else if position >= duration - settings.endMargin {
                return .unknown
            }
        }
        return .playing(position)
    }
}

/// Bộ phát đang ở đâu (đọc ở tầng ứng dụng, cùng lúc tính vị trí đích).
public struct VideoSyncSample: Sendable, Hashable {
    /// Vị trí hiện tại (giây từ đầu clip).
    public var position: Double
    /// Độ dài clip; `nil` khi chưa biết.
    public var duration: Double?
    /// Tốc độ bộ phát đang chạy (0 khi đứng).
    public var rate: Double
    /// Đang tua (lần tua trước chưa xong).
    public var seeking: Bool
    public var loop: Bool

    public init(position: Double, duration: Double?, rate: Double, seeking: Bool = false, loop: Bool = false) {
        self.position = position
        self.duration = duration
        self.rate = rate
        self.seeking = seeking
        self.loop = loop
    }
}

/// Việc tầng ứng dụng làm với một bộ phát.
public enum VideoSyncAction: Sendable, Hashable {
    case hold
    case setRate(Double)
    case seek(to: Double)
}

/// Bộ quyết định khớp vị trí một video trên máy con (TM.7), thuần: vào là vị trí đích và vị trí đang phát, ra là giữ,
/// đổi tốc độ hay tua. Tầng ứng dụng gọi mỗi ~250 ms ngoài vòng dựng hình, mỗi `playbackID` một bộ.
///
/// - Lệch quá `correctAbove` (40 ms): chỉnh tốc độ theo tỉ lệ với độ lệch, trong ±5%, tới khi lệch dưới `settleBelow`
///   (10 ms) thì về 1. Có vùng trễ giữa hai ngưỡng nên không bật tắt liên tục.
/// - Lệch quá `seekAbove` (500 ms) ở `seekConfirmations` lần đo liên tiếp: tua tới đích cộng bù trễ tua học được. Tua
///   rồi vẫn lệch lớn thì lần sau chờ lâu gấp đôi (tối đa 30 giây), trong lúc chờ chỉ chỉnh tốc độ: không tua liên tục.
/// - Video lặp: độ lệch lấy theo vòng (lệch 9,9 giây của clip 10 giây là sớm 0,1 giây).
/// - Tạm dừng, chưa có đồng hồ, đang tua, bộ phát đứng: không chỉnh; nếu đang chỉnh thì trả tốc độ về 1.
public struct VideoSyncController: Sendable {
    public let settings: VideoSyncSettings
    /// Tốc độ đã yêu cầu lần cuối.
    public private(set) var rate: Double = 1
    public private(set) var correcting = false
    /// Bù trễ tua (giây) học từ các lần tua trước.
    public private(set) var seekLead: TimeInterval = 0
    /// Độ lệch đo lần cuối (đích trừ thật; dương là máy con chậm).
    public private(set) var lastError: Double?
    public private(set) var seekCount = 0
    private var bigErrors = 0
    private var lastSeekAt: TimeInterval?
    private var cooldown: TimeInterval
    private var awaitingSeekResult = false

    public init(settings: VideoSyncSettings = VideoSyncSettings()) {
        self.settings = settings
        cooldown = settings.seekCooldown
    }

    /// Độ lệch theo vòng khi lặp: kết quả nằm trong (−d/2, d/2].
    public static func error(target: Double, actual: Double, duration: Double?, loop: Bool) -> Double {
        var value = target - actual
        guard loop, let duration, duration.isFinite, duration > 0 else {
            return value
        }
        value = value.truncatingRemainder(dividingBy: duration)
        if value > duration / 2 {
            value -= duration
        } else if value <= -duration / 2 {
            value += duration
        }
        return value
    }

    /// Quyết định lúc `now` (đồng hồ đơn điệu của máy con, giây).
    public mutating func decide(target: VideoSyncTarget, sample: VideoSyncSample?, now: TimeInterval)
        -> VideoSyncAction
    {
        guard case .playing(let wanted) = target, let sample, sample.position.isFinite, !sample.seeking,
            sample.rate > 0
        else {
            if sample?.seeking == true {
                return .hold
            }
            lastError = nil
            bigErrors = 0
            return release()
        }
        if let duration = sample.duration, duration.isFinite, duration > 0, !sample.loop,
            sample.position >= duration - settings.endMargin
        {
            lastError = nil
            return release()
        }
        let error = Self.error(target: wanted, actual: sample.position, duration: sample.duration, loop: sample.loop)
        lastError = error
        if awaitingSeekResult {
            awaitingSeekResult = false
            // Tua tới đích + bù mà vẫn chậm `error`: lần sau bù thêm chừng đó (trung bình trượt).
            let learned = min(max(seekLead + error, 0), settings.maxSeekLead)
            seekLead = seekLead * 0.5 + learned * 0.5
        }
        let size = abs(error)
        if size > settings.seekAbove {
            bigErrors += 1
            let cooled = lastSeekAt.map { now - $0 >= cooldown } ?? true
            if bigErrors >= settings.seekConfirmations, cooled {
                if let last = lastSeekAt, now - last < cooldown * 2 {
                    // Vừa tua mà vẫn lệch lớn: chờ lâu hơn trước lần tua sau.
                    cooldown = min(cooldown * 2, settings.maxSeekCooldown)
                }
                bigErrors = 0
                lastSeekAt = now
                awaitingSeekResult = true
                seekCount += 1
                correcting = false
                rate = 1
                return .seek(to: seekPosition(wanted, sample: sample))
            }
        } else {
            bigErrors = 0
        }
        if size < settings.correctAbove {
            cooldown = settings.seekCooldown
        }
        if !correcting, size > settings.correctAbove {
            correcting = true
        } else if correcting, size < settings.settleBelow {
            correcting = false
        }
        guard correcting else {
            return release(actual: sample.rate)
        }
        var delta = min(max(error * settings.gain, -settings.maxRateDelta), settings.maxRateDelta)
        if abs(delta) < settings.minRateDelta {
            delta = error >= 0 ? settings.minRateDelta : -settings.minRateDelta
        }
        let desired = 1 + delta
        // Bộ phát tự về tốc độ 1 (chạy tiếp sau dừng, sang vòng lặp mới): đặt lại dù tốc độ ta nhớ không đổi.
        let drifted = abs(sample.rate - rate) > settings.rateStep
        guard abs(desired - rate) >= settings.rateStep || drifted else {
            return .hold
        }
        rate = desired
        return .setRate(desired)
    }

    /// Đích cộng bù trễ tua, quấn vòng khi lặp, chừa cuối clip khi không lặp.
    private func seekPosition(_ wanted: Double, sample: VideoSyncSample) -> Double {
        var position = wanted + seekLead
        if let duration = sample.duration, duration.isFinite, duration > 0 {
            if sample.loop {
                position = position.truncatingRemainder(dividingBy: duration)
            } else {
                position = min(position, max(duration - settings.endMargin, 0))
            }
        }
        return max(position, 0)
    }

    /// Thôi chỉnh: trả tốc độ về 1 nếu đang khác.
    private mutating func release(actual: Double? = nil) -> VideoSyncAction {
        correcting = false
        let needs = rate != 1 || (actual.map { $0 > 0 && abs($0 - 1) > settings.rateStep } ?? false)
        rate = 1
        return needs ? .setRate(1) : .hold
    }
}

/// Bộ khớp cho mọi video đang lên màn của máy con: một ``VideoSyncController`` cho mỗi `playbackID`, bỏ bộ của video
/// đã rời màn. Thuần; tầng ứng dụng đưa video của các cảnh đang vẽ, mẫu đọc từ bộ phát và giờ máy chủ.
public struct VideoSyncBook: Sendable {
    public let settings: VideoSyncSettings
    public private(set) var controllers: [UUID: VideoSyncController] = [:]
    /// Mốc vị trí mới nhất máy chủ gửi, theo `playbackID`.
    public private(set) var anchors: [UUID: NodeVideoAnchor] = [:]
    /// Các mốc gần đây, cũ trước (TM.16): máy con có độ trễ phát còn chiếu cảnh trước lần tua mà mốc mới nhất đã là của
    /// lần tua sau.
    private var history: [UUID: [NodeVideoAnchor]] = [:]
    /// Mốc giữ lại mỗi video: đủ cho độ trễ lớn nhất với nhịp 1 giây.
    static let maxHistory = 6
    /// Số video theo dõi tối đa (cảnh lạ có rất nhiều lớp video).
    public static let maxVideos = 16

    public init(settings: VideoSyncSettings = VideoSyncSettings()) {
        self.settings = settings
    }

    /// Mốc vị trí từ sự kiện `videoClock`. Chỉ giữ mốc của video đang theo dõi hay vừa lên (tối đa `maxVideos`).
    public mutating func receive(_ clock: NodeVideoClock) {
        for item in clock.items.prefix(Self.maxVideos) {
            anchors[item.playbackID] = NodeVideoAnchor(
                playbackID: item.playbackID, position: item.position, at: clock.at, seekID: item.seekID,
                paused: item.paused)
        }
        if anchors.count > Self.maxVideos * 2 {
            anchors = anchors.filter { controllers[$0.key] != nil }
        }
        remember(clock)
    }

    private mutating func remember(_ clock: NodeVideoClock) {
        for item in clock.items.prefix(Self.maxVideos) {
            var recent = history[item.playbackID] ?? []
            recent.append(
                NodeVideoAnchor(
                    playbackID: item.playbackID, position: item.position, at: clock.at, seekID: item.seekID,
                    paused: item.paused))
            history[item.playbackID] = Array(recent.suffix(Self.maxHistory))
        }
        // Giờ máy chủ lùi thì mốc cũ cũng rời ra ngoài khoảng này.
        history = history.filter { _, recent in
            recent.last.map { abs(clock.at.timeIntervalSince($0.at)) <= settings.anchorLifetime } ?? false
        }
    }

    /// Mốc dùng cho `video` lúc `masterNow − delay`: không có độ trễ thì mốc mới nhất; có thì mốc mới nhất không sau lúc
    /// đó của đúng lần tua đang chiếu (chưa có thì mốc sớm nhất sau nó).
    private func anchor(for video: VideoRef, masterNow: Date?, delay: TimeInterval) -> NodeVideoAnchor? {
        guard delay > 0, let shown = masterNow?.addingTimeInterval(-delay) else {
            return anchors[video.playbackID]
        }
        let matching = (history[video.playbackID] ?? []).filter { $0.seekID == video.seek?.id }
        return matching.last { $0.at <= shown } ?? matching.first
    }

    /// Cảnh đưa cho lõi dựng hình của máy con có độ trễ phát (TM.16): mốc bắt đầu và mốc tua của mọi video lùi `delay`
    /// giây, để bộ phát mở lên hay tua là đúng chỗ, không phải tua lại. Bản đưa vào ``step(videos:samples:masterNow:now:delay:)``
    /// giữ nguyên mốc của máy chủ. Trễ 0 thì trả đúng cảnh đã nhận.
    public static func delayed(_ scene: RenderScene, by delay: TimeInterval) -> RenderScene {
        guard delay.isFinite, delay > 0 else {
            return scene
        }
        var result = scene
        for layer in result.layers.indices {
            for item in result.layers[layer].items.indices {
                guard case .video(var video, let frame, let fit) = result.layers[layer].items[item] else {
                    continue
                }
                video.startedAt = video.startedAt.addingTimeInterval(delay)
                if let seek = video.seek {
                    video.seek = VideoSeek(id: seek.id, offset: seek.offset, at: seek.at.addingTimeInterval(delay))
                }
                result.layers[layer].items[item] = .video(video, frame: frame, fit: fit)
            }
        }
        return result
    }

    /// Các video (không trùng `playbackID`) trong các cảnh đang vẽ.
    public static func videos(in scenes: [RenderScene]) -> [VideoRef] {
        var seen = Set<UUID>()
        var result: [VideoRef] = []
        for scene in scenes {
            for layer in scene.layers {
                for item in layer.items {
                    if case .video(let video, _, _) = item, seen.insert(video.playbackID).inserted {
                        result.append(video)
                    }
                }
            }
        }
        return Array(result.prefix(maxVideos))
    }

    /// Một nhịp: việc cho từng video có mẫu. Video không còn trên màn bị quên. `delay`: độ trễ phát của máy con
    /// (``NodeClient/playoutDelay(now:)``, TM.16).
    public mutating func step(
        videos: [VideoRef], samples: [UUID: VideoSyncSample], masterNow: Date?, now: TimeInterval,
        delay: TimeInterval = 0
    ) -> [UUID: VideoSyncAction] {
        let present = Set(videos.map(\.playbackID))
        controllers = controllers.filter { present.contains($0.key) }
        anchors = anchors.filter { present.contains($0.key) }
        var actions: [UUID: VideoSyncAction] = [:]
        for video in videos {
            guard let sample = samples[video.playbackID] else {
                continue
            }
            let target = VideoSyncTarget.target(
                for: video, masterNow: masterNow, anchor: anchor(for: video, masterNow: masterNow, delay: delay),
                duration: sample.duration, settings: settings, delay: delay)
            var controller = controllers[video.playbackID] ?? VideoSyncController(settings: settings)
            let action = controller.decide(target: target, sample: sample, now: now)
            controllers[video.playbackID] = controller
            if action != .hold {
                actions[video.playbackID] = action
            }
        }
        return actions
    }
}
