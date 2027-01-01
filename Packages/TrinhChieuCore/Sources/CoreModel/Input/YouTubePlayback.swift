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
        /// Tắt (`true`), mở tiếng trình phát: khi mồi khung đầu và khi chạy trước lúc phát (``warmupSeconds``).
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
    /// Tua lúc đang phát: thả Giữ hình khi trình phát chạy tới giây này (vòng chờ, dấu tua của YouTube không lên LED).
    private var releaseAt: Double?
    /// Đang chạy trước khi phát (xem ``warmupSeconds``).
    private var warmup: Warmup?
    /// Đã gửi lệnh tắt tiếng trình phát và chưa mở lại.
    private var muted = false

    /// Chạy trước khi phát: LED giữ khung, trình phát tắt tiếng chạy từ `target - warmupSeconds` (hay từ `target` rồi tua
    /// về `target` khi không đủ chỗ lùi), thả hình và mở tiếng khi chạy tới đúng khung đang giữ.
    private struct Warmup: Sendable, Equatable {
        /// Khung đang giữ trên LED; phát thật bắt đầu từ đây.
        var target: Double
        /// Chưa tua về `target` (cách lùi không được vì `target` gần đầu video).
        var seekBackPending: Bool
        /// Thời gian video phải xuống dưới mức này (đã thấy cú tua có hiệu lực) mới được thả, để tin `time` cũ gửi trước
        /// lệnh tua không thả hình sớm.
        var armBelow: Double
        var armed = false
        /// Đã nghe trình phát báo đang phát; tin "dừng" trước đó là tiếng vọng của lệnh tua lúc đang dừng, bỏ qua.
        var sawPlaying = false
        /// Thả hình khi thời gian video tới đây.
        var releasePoint: Double
        /// Giờ máy của tin đầu tiên sau khi bắt đầu; dùng cho ``warmupTimeout``.
        var startedAt: Double?
    }

    /// Giây trình phát chạy ngầm (LED giữ khung, tắt tiếng) mỗi lần bắt đầu phát, để dấu phát/dừng tròn giữa hình của
    /// YouTube tắt hẳn trước khi LED đổi theo trang. YouTube tự vẽ dấu này vài giây sau mỗi lần chuyển sang phát,
    /// `controls=0` không tắt được, và điều khoản không cho che (thử tay PR 676 @722a2da: dấu hiện khoảng 2,5–3,5 giây).
    /// Đổi độ dài chờ thì sửa một chỗ này.
    public static let warmupSeconds = 3.5
    /// Cách lùi không được: sau khi tua về, chạy thêm bấy nhiêu giây rồi mới thả (qua vòng chờ ngắn sau cú tua).
    public static let seekBackSettle = 0.5
    /// Chạy trước quá bấy nhiêu giây (giờ máy) mà chưa xong (mất tin, mạng chậm) thì thả hình và mở tiếng.
    public static let warmupTimeout = 15.0
    /// Giây phát trước khi thả Giữ hình sau khi tua lúc đang phát.
    public static let settleSeconds = 0.8
    /// Giây phát khi mồi khung đầu.
    public static let primeSeconds = 1.5

    public init(options: VideoOnlyOptions) {
        self.options = options
    }

    public mutating func update(options next: VideoOnlyOptions) {
        options = next
    }

    /// Đang chạy trước khi phát: LED còn giữ khung, video chưa hiện (thẻ nguồn ghi "Đang chuẩn bị").
    public var isPreparing: Bool { warmup != nil }

    /// Giây hiện ở thẻ và thanh tua: lúc chạy trước là khung LED đang giữ (trình phát đang chạy ngầm ở chỗ lùi).
    public var shownTime: Double { warmup?.target ?? time }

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
        if warmup != nil, warmup?.startedAt == nil { warmup?.startedAt = now }
        if let since = warmup?.startedAt, now - since >= Self.warmupTimeout {
            return finishWarmup() + handle(message, now: now)
        }
        switch message {
        case .ready(let total):
            duration = total
            if phase == .loading {
                phase = .ready
                time = Double(options.start)
            }
            if wantsPlaying {
                return warmup == nil ? beginWarmup(from: Double(options.start)) : []
            }
            guard !priming, !isLive else { return [] }
            priming = true
            muted = true
            return [.mute(true), .play]
        case .error(let code):
            return fail(YouTubePlayerError(code: code))
        case .apiFailed:
            return fail(.apiUnavailable)
        case .time(let current, let total):
            time = current
            if total > 0 { duration = total }
            return checkPrime() + checkWarmup() + checkRelease() + checkStop()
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
            if warmup != nil {
                warmup?.sawPlaying = true
                return checkWarmup() + checkStop()
            }
            if isHolding && wantsPlaying && releaseAt == nil { releaseAt = time + Self.settleSeconds }
            return checkRelease() + checkStop()
        case .paused:
            if phase == .ended { return [] }
            if let pending = warmup, !pending.sawPlaying { return [] }
            phase = .paused
            // Trình phát tự dừng (bấm vào video, quảng cáo, hết dữ liệu): giữ hình để lớp phủ không lên LED; phát lại
            // thì chạy trước rồi mới thả.
            releaseAt = nil
            var commands: [Command] = []
            if let pending = warmup {
                // Dừng giữa lúc chạy trước: LED vẫn ở khung `target`, lần phát sau bắt đầu lại từ đó.
                warmup = nil
                time = pending.target
                commands += unmute()
            }
            if !isHolding {
                isHolding = true
                commands.append(.hold)
            }
            return commands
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

    /// Mồi khung đầu: đủ giây thì dừng ở khung video và giữ hình; người điều khiển đã bấm phát giữa chừng thì chuyển
    /// sang chạy trước (vẫn tắt tiếng, tua về chỗ bắt đầu rồi mới thả).
    private mutating func checkPrime() -> [Command] {
        guard priming else { return [] }
        if wantsPlaying {
            priming = false
            primeUntil = nil
            phase = .playing
            let start = Double(options.start)
            var commands: [Command] = []
            if !isHolding {
                isHolding = true
                commands.append(.hold)
            }
            warmup = Warmup(
                target: start, seekBackPending: true, armBelow: start + Self.warmupSeconds / 2,
                releasePoint: start + Self.seekBackSettle)
            return commands
        }
        guard let until = primeUntil, time >= until else { return [] }
        priming = false
        primeUntil = nil
        phase = .paused
        isHolding = true
        // Tua về chỗ bắt đầu để lần phát thật không mất 1,5 giây đầu; LED vẫn giữ khung vừa mồi.
        time = Double(options.start)
        return [.hold, .pause, .seek(Double(options.start))] + unmute()
    }

    /// Bắt đầu phát từ khung `target` (khung LED đang giữ): giữ hình, tắt tiếng, lùi ``warmupSeconds`` rồi phát; không
    /// đủ chỗ lùi thì phát luôn, đủ giây thì tua về `target`. Thả hình ở ``checkWarmup()``.
    private mutating func beginWarmup(from target: Double) -> [Command] {
        releaseAt = nil
        var commands: [Command] = []
        if !isHolding {
            isHolding = true
            commands.append(.hold)
        }
        if !muted {
            muted = true
            commands.append(.mute(true))
        }
        let lead = Self.warmupSeconds
        if target >= lead {
            warmup = Warmup(target: target, seekBackPending: false, armBelow: target - lead / 2, releasePoint: target)
            commands.append(.seek(target - lead))
        } else {
            warmup = Warmup(
                target: target, seekBackPending: true, armBelow: target + lead / 2,
                releasePoint: target + Self.seekBackSettle)
            commands.append(.seek(target))
        }
        time = target
        phase = .buffering
        return commands + [.play]
    }

    /// Chạy trước: tua về khi cần, thả hình và mở tiếng khi video chạy tới khung đang giữ.
    private mutating func checkWarmup() -> [Command] {
        guard var pending = warmup else { return [] }
        defer { if warmup != nil { warmup = pending } }
        guard phase == .playing else { return [] }
        if pending.seekBackPending {
            guard time >= pending.target + Self.warmupSeconds else { return [] }
            pending.seekBackPending = false
            return [.seek(pending.target)]
        }
        if !pending.armed {
            guard time < pending.armBelow else { return [] }
            pending.armed = true
        }
        guard time >= pending.releasePoint else { return [] }
        return finishWarmup()
    }

    private mutating func finishWarmup() -> [Command] {
        warmup = nil
        var commands = unmute()
        if isHolding {
            isHolding = false
            commands.append(.release)
        }
        return commands
    }

    private mutating func unmute() -> [Command] {
        guard muted else { return [] }
        muted = false
        return [.mute(false)]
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
        if warmup != nil {
            warmup = nil
            commands += unmute()
        }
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
        warmup = nil
        priming = false
        primeUntil = nil
        return unmute()
    }

    // MARK: - Ý người điều khiển

    /// Phát (nút Phát, phím cách, lên màn). Đã hết thì phát lại từ chỗ bắt đầu. Từ lúc dừng hay sẵn sàng thì chạy trước
    /// ``warmupSeconds`` (LED giữ khung) rồi mới hiện; video trực tiếp không lùi được nên phát luôn.
    public mutating func requestPlay() -> [Command] {
        if case .failed = phase { return [] }
        wantsPlaying = true
        if warmup != nil || priming { return checkPrime() }
        switch phase {
        case .loading, .playing: return []
        case .ended: return beginWarmup(from: Double(options.start))
        case .ready, .paused:
            if isLive {
                var commands = unmute()
                commands.append(.play)
                if isHolding { releaseAt = nil }
                return commands
            }
            return beginWarmup(from: time)
        case .buffering, .failed: return [.play]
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
            commands.append(.pause)
            if let pending = warmup {
                // Dừng giữa lúc chạy trước: về lại khung LED đang giữ.
                warmup = nil
                time = pending.target
                commands.append(.seek(pending.target))
                commands += unmute()
            }
            return commands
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
        if warmup != nil, wantsPlaying {
            // Tua giữa lúc chạy trước: chạy trước lại từ chỗ mới.
            warmup = nil
            return beginWarmup(from: target)
        }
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
        if isPreparing { return UIText.t("Đang chuẩn bị · LED giữ hình") }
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
