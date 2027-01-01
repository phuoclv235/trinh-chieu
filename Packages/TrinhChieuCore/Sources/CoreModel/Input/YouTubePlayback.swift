import Foundation

/// Lỗi trình phát YouTube (`onError`) đổi thành lời báo và hướng xử lý (TH.2 mục 4, mục 6).
public enum YouTubePlayerError: Sendable, Hashable {
    /// 2: mã video sai.
    case invalidID
    /// 5: trình phát không phát được video này.
    case cannotPlay
    /// 100: video bị xoá hay để riêng tư.
    case unavailable
    /// 101, 150: chủ video không cho nhúng.
    case embedBlocked
    /// 153: YouTube không nhận gốc trang (thiếu Referer).
    case missingOrigin
    /// Không tải được mã trình phát (mất mạng, bị chặn).
    case apiUnavailable
    case other(Int)

    public init(code: Int) {
        switch code {
        case 2: self = .invalidID
        case 5: self = .cannotPlay
        case 100: self = .unavailable
        case 101, 150: self = .embedBlocked
        case 153: self = .missingOrigin
        default: self = .other(code)
        }
    }

    /// Lùi về trang xem YouTube thường được (TH.2 mục 6).
    public var offersWatchPage: Bool {
        switch self {
        case .embedBlocked, .missingOrigin: true
        default: false
        }
    }

    /// Dòng ngắn ở thẻ nguồn.
    public var shortText: String {
        switch self {
        case .invalidID: UIText.t("Link video không đúng")
        case .cannotPlay: UIText.t("Không phát được video")
        case .unavailable: UIText.t("Video bị xoá hoặc riêng tư")
        case .embedBlocked: UIText.t("Chủ video cấm nhúng")
        case .missingOrigin: UIText.t("YouTube từ chối trình phát")
        case .apiUnavailable: UIText.t("Chưa tải được YouTube")
        case .other(let code): UIText.s("Lỗi YouTube %@", "\(code)")
        }
    }

    /// Lời giải thích và cách sửa (dòng phụ của cảnh báo).
    public var advice: String {
        switch self {
        case .invalidID: UIText.t("Xem lại link, chép lại từ nút Chia sẻ của YouTube.")
        case .cannotPlay: UIText.t("Tải lại trang; vẫn lỗi thì chiếu tệp gốc như clip.")
        case .unavailable: UIText.t("Xem lại link, hoặc đăng nhập tài khoản kênh trong cửa sổ điều khiển.")
        case .embedBlocked, .missingOrigin: UIText.t("Trang xem sẽ có thanh và thẻ của YouTube.")
        case .apiUnavailable: UIText.t("Kiểm mạng rồi bấm Tải lại.")
        case .other: UIText.t("Tải lại trang; vẫn lỗi thì chiếu tệp gốc như clip.")
        }
    }
}

/// Máy trạng thái phát của nguồn Chỉ video (TH.2 mục 5), thuần, chạy được trên Linux. Nhận tin từ trang trình phát và ý
/// người điều khiển, trả lệnh cho tầng Mac: lệnh cho trình phát (`play`, `pause`, `seek`) và lệnh cho đường chụp
/// (`hold`: LED đứng ở khung hiện tại, `release`: thả, tầng Mac chờ 2 khung mới rồi mới thả).
///
/// Luật: dừng thì giữ hình trước để lớp phủ của YouTube không lên LED; tới chỗ dừng sớm thì giữ khung cuối hoặc lặp;
/// video trực tiếp (thời lượng 0) không dừng sớm.
public struct YouTubePlayback: Sendable, Equatable {
    public enum Command: Sendable, Equatable {
        case play
        case pause
        case seek(Double)
        /// Tắt (`true`), mở tiếng trình phát; chỉ dùng khi mồi khung đầu.
        case mute(Bool)
        case hold
        case release
    }

    public enum Phase: Sendable, Equatable {
        case loading
        case ready
        case playing
        case paused
        case buffering
        /// Đã tới chỗ dừng (hay hết video), LED giữ khung cuối.
        case ended
        case failed(YouTubePlayerError)
    }

    /// Chờ mạng quá bấy nhiêu giây thì báo nhẹ.
    public static let bufferingWarnAfter = 3.0
    /// Dừng sớm tối thiểu để không bao giờ chạm màn kết của trình phát (lưới video gợi ý).
    public static let minimumStopMargin = 0.5

    public private(set) var options: VideoOnlyOptions
    public private(set) var phase: Phase = .loading
    public private(set) var time: Double = 0
    public private(set) var duration: Double = 0
    public private(set) var isHolding = false
    private var bufferingSince: Double?
    /// Người điều khiển (hay luật lên màn) muốn đang phát; dùng để biết khi nào thả Giữ hình.
    private var wantsPlaying = false
    /// Đang mồi khung đầu: phát tắt tiếng một thoáng rồi dừng, để trình phát không còn ảnh bìa có tiêu đề và nút phát
    /// lớn của YouTube (thử tay PR 676: ảnh bìa đó lên cả màn chiếu trước lần phát đầu).
    private var priming = false
    /// Mồi tới giây này thì dừng (đặt ở lần báo đang phát đầu tiên).
    private var primeUntil: Double?
    /// Đang giữ hình và đã phát lại: thả khi trình phát chạy tới giây này, để dấu phát/dừng, tiêu đề, vòng chờ của
    /// YouTube tắt hẳn trước khi LED đổi theo trang (thử tay PR 676: dấu dừng nhỏ thoáng hiện trên LED).
    private var releaseAt: Double?

    /// Giây phát trước khi thả Giữ hình sau khi phát lại hay tua.
    public static let settleSeconds = 0.8
    /// Giây phát khi mồi khung đầu.
    public static let primeSeconds = 1.5

    public init(options: VideoOnlyOptions) {
        self.options = options
    }

    public mutating func update(options next: VideoOnlyOptions) {
        options = next
    }

    /// Thời lượng 0 sau khi sẵn sàng: video trực tiếp.
    public var isLive: Bool { phase != .loading && duration <= 0 }

    /// Giây sẽ dừng (giữ khung cuối hay lặp); `nil` với video trực tiếp hay chưa biết thời lượng.
    public var stopPoint: Double? {
        guard duration > 0 else { return nil }
        let margin = max(Double(options.stopEarly), Self.minimumStopMargin)
        let start = Double(options.start)
        return max(duration - margin, min(start + 1, duration))
    }

    /// Đang chờ mạng quá ``bufferingWarnAfter`` giây.
    public func isWaitingForNetwork(now: Double) -> Bool {
        guard phase == .buffering, let since = bufferingSince else { return false }
        return now - since >= Self.bufferingWarnAfter
    }

    // MARK: - Tin từ trang

    public mutating func handle(_ message: YouTubePlayerMessage, now: Double) -> [Command] {
        switch message {
        case .ready(let total):
            duration = total
            if phase == .loading {
                phase = .ready
                time = Double(options.start)
            }
            if wantsPlaying { return [.play] }
            guard !priming, !isLive else { return [] }
            priming = true
            return [.mute(true), .play]
        case .error(let code):
            return fail(YouTubePlayerError(code: code))
        case .apiFailed:
            return fail(.apiUnavailable)
        case .time(let current, let total):
            time = current
            if total > 0 { duration = total }
            return checkPrime() + checkRelease() + checkStop()
        case .state(let state, let current, let total):
            time = current
            if total > 0 { duration = total }
            return apply(state, now: now)
        }
    }

    private mutating func apply(_ state: YouTubePlayerState, now: Double) -> [Command] {
        if case .failed = phase { return [] }
        if state != .buffering { bufferingSince = nil }
        switch state {
        case .playing:
            if priming {
                if primeUntil == nil { primeUntil = time + Self.primeSeconds }
                return checkPrime()
            }
            if phase == .ended && !wantsPlaying {
                // Trình phát còn chạy sau khi đã tới chỗ dừng (lệnh dừng chưa kịp): dừng lại.
                return [.pause]
            }
            phase = .playing
            if isHolding && wantsPlaying && releaseAt == nil { releaseAt = time + Self.settleSeconds }
            return checkRelease() + checkStop()
        case .paused:
            if phase == .ended { return [] }
            phase = .paused
            // Trình phát tự dừng (bấm vào video, quảng cáo, hết dữ liệu): giữ hình để lớp phủ không lên LED; phát lại
            // thì thả.
            releaseAt = nil
            if !isHolding {
                isHolding = true
                return [.hold]
            }
            return []
        case .buffering:
            if phase != .ended {
                if phase != .buffering { bufferingSince = now }
                phase = .buffering
            }
            return []
        case .ended:
            // Chỉ tới đây khi dừng sớm không kịp (tua quá chỗ dừng). Giữ hình ngay; lặp thì phát lại.
            return reachEnd()
        case .unstarted, .cued:
            if phase == .loading { phase = .ready }
            return []
        }
    }

    /// Mồi khung đầu: đủ giây thì dừng ở khung video và giữ hình; người điều khiển đã bấm phát thì phát tiếp có tiếng.
    private mutating func checkPrime() -> [Command] {
        guard priming else { return [] }
        if wantsPlaying {
            priming = false
            primeUntil = nil
            phase = .playing
            return [.mute(false)] + checkStop()
        }
        guard let until = primeUntil, time >= until else { return [] }
        priming = false
        primeUntil = nil
        phase = .paused
        isHolding = true
        // Tua về chỗ bắt đầu để lần phát thật không mất 1,5 giây đầu; LED vẫn giữ khung vừa mồi.
        time = Double(options.start)
        return [.hold, .pause, .seek(Double(options.start)), .mute(false)]
    }

    private mutating func checkRelease() -> [Command] {
        guard isHolding, wantsPlaying, phase == .playing, let at = releaseAt, time >= at else { return [] }
        isHolding = false
        releaseAt = nil
        return [.release]
    }

    private mutating func checkStop() -> [Command] {
        guard phase == .playing, let stop = stopPoint, time >= stop else { return [] }
        return reachEnd()
    }

    private mutating func reachEnd() -> [Command] {
        releaseAt = nil
        var commands: [Command] = []
        if !isHolding {
            isHolding = true
            commands.append(.hold)
        }
        if options.atEnd == .loop && !isLive {
            wantsPlaying = true
            phase = .buffering
            time = Double(options.start)
            return commands + [.seek(Double(options.start)), .play]
        }
        wantsPlaying = false
        phase = .ended
        return commands + [.pause]
    }

    private mutating func fail(_ error: YouTubePlayerError) -> [Command] {
        phase = .failed(error)
        wantsPlaying = false
        bufferingSince = nil
        return []
    }

    // MARK: - Ý người điều khiển

    /// Phát (nút Phát, phím cách, lên màn). Đã hết thì phát lại từ chỗ bắt đầu.
    public mutating func requestPlay() -> [Command] {
        if case .failed = phase { return [] }
        wantsPlaying = true
        switch phase {
        case .loading: return []
        case .ended:
            time = Double(options.start)
            phase = .buffering
            return [.seek(Double(options.start)), .play]
        case .playing: return []
        default: return [.play]
        }
    }

    /// Dừng: giữ hình trước rồi mới dừng, để lớp phủ "Video khác" không lên LED.
    public mutating func requestPause() -> [Command] {
        wantsPlaying = false
        releaseAt = nil
        switch phase {
        case .playing, .buffering:
            var commands: [Command] = []
            if !isHolding {
                isHolding = true
                commands.append(.hold)
            }
            phase = .paused
            return commands + [.pause]
        default: return []
        }
    }

    /// Phát nếu đang dừng, dừng nếu đang phát (phím cách).
    public mutating func toggle() -> [Command] {
        switch phase {
        case .playing, .buffering: requestPause()
        default: requestPlay()
        }
    }

    /// Tua tới `seconds` (kẹp trong video); đang dừng thì vẫn dừng.
    public mutating func requestSeek(to seconds: Double) -> [Command] {
        if case .failed = phase { return [] }
        guard seconds.isFinite else { return [] }
        let upper = duration > 0 ? (stopPoint ?? duration) : Double.greatestFiniteMagnitude
        let target = min(max(seconds, 0), upper)
        time = target
        if phase == .ended { phase = .paused }
        // Tua lúc đang phát: giữ hình tới khi chạy ổn ở chỗ mới (vòng chờ, dấu tua của YouTube không lên LED).
        var commands: [Command] = []
        if wantsPlaying, phase == .playing || phase == .buffering {
            if !isHolding {
                isHolding = true
                commands.append(.hold)
            }
            releaseAt = target + Self.settleSeconds
        }
        return commands + [.seek(target)]
    }

    /// Về chỗ bắt đầu.
    public mutating func requestRestart() -> [Command] {
        requestSeek(to: Double(options.start))
    }

    /// Nguồn vào hay rời màn (theo ``VideoOnlyOptions/autoplayOnAir``, ``VideoOnlyOptions/pauseOffAir``).
    public mutating func airChanged(onAir: Bool) -> [Command] {
        if onAir {
            guard options.autoplayOnAir else { return [] }
            return requestPlay()
        }
        guard options.pauseOffAir else { return [] }
        return requestPause()
    }

    // MARK: - Chữ hiện

    /// Dòng trạng thái ở thẻ nguồn (mẫu `design/youtube-video-only.html` mục 2).
    public func statusText(now: Double) -> String {
        let clock = isLive ? UIText.t("Trực tiếp") : "\(Self.clock(time)) / \(Self.clock(duration))"
        switch phase {
        case .loading: return UIText.t("Đang tải trình phát")
        case .ready, .paused: return UIText.s("Sẵn sàng · %@", clock)
        case .playing: return UIText.s("Đang phát · %@", clock)
        case .buffering:
            return isWaitingForNetwork(now: now)
                ? UIText.t("Chờ mạng · LED giữ hình") : UIText.s("Đang phát · %@", clock)
        case .ended: return UIText.t("Đã hết · giữ khung cuối")
        case .failed(let error): return error.shortText
        }
    }

    /// `m:ss` hay `h:mm:ss`.
    public static func clock(_ seconds: Double) -> String {
        let total = seconds.isFinite ? max(Int(saturating: seconds.rounded(.down)), 0) : 0
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let secs = total % 60
        let two = { (value: Int) in value < 10 ? "0\(value)" : "\(value)" }
        return hours > 0 ? "\(hours):\(two(minutes)):\(two(secs))" : "\(minutes):\(two(secs))"
    }
}
