import AVFoundation
import CoreModel
import Foundation
import NodeSync
import os

/// Bộ phát lớp Âm thanh (T1.18 PR 2): nhận ``AudioLayerState`` từ `ShowController` và phát bằng `AVPlayer`.
///
/// - Mỗi lần phát (`playbackID`) một "đĩa"; bản cũ mờ ra trong khi bản mới lên (mờ chéo), mờ dần theo
///   `fadeOutUntil`. Âm lượng chỉnh bằng một đồng hồ 30 lần mỗi giây trên luồng chính, chỉ chạy khi có đĩa đang mờ.
/// - Độ bền (`plans/do-ben/README.md` mục 5): `AVPlayerItem` mở và giải mã ở nền. Tệp thiếu, hỏng, định dạng lạ
///   hoặc quá 8 giây chưa sẵn sàng: báo hết bản (`onEnded`) để lớp sang bản kế hoặc trống; các lớp hình không đổi.
/// - Tập dượt: tắt tiếng ra loa, lớp vẫn chạy như thật.
@MainActor final class AudioLayerPlayer: AudioSink {
    /// Đường dẫn tệp của media; `nil` là tệp thiếu.
    var url: (MediaID) -> URL? = { _ in nil }
    /// Bản đã hết hoặc không phát được: gửi `advanceAudio(playbackID:)`.
    var onEnded: (UUID) -> Void = { _ in }
    /// Báo lỗi nhẹ ở màn điều khiển (tên media).
    var onFailed: (MediaID) -> Void = { _ in }
    /// Cùng một tệp hỏng lần thứ hai liền (đang lặp một bản): dừng lớp Âm thanh thay vì mở lại mãi (G10). `nil` thì
    /// vẫn báo hết bản như lần đầu.
    var onGiveUp: ((UUID) -> Void)?

    /// Thời hạn mở một tệp.
    static let openDeadline: Duration = .seconds(8)
    /// Đang phát mà vị trí không chạy quá chừng này giây: coi như tệp hỏng (G10: tệp rác mang đuôi .mp3 vẫn "sẵn
    /// sàng", hiện độ dài, nhưng không ra tiếng và không bao giờ báo lỗi).
    static let stallDeadline: TimeInterval = 6
    /// Tệp hỏng lại trong chừng này giây sau lần hỏng trước thì thôi thử.
    static let giveUpWindow: TimeInterval = 30
    /// Bộ phát hỏng giữa chừng thì chờ chừng này rồi mới xét là tệp hỏng: rút loa đã chọn làm `AVPlayer` hỏng trước khi
    /// `DeviceWatcher` báo vắng khoảng 0,3 giây (giả lập loa ảo 26/12). Trong lúc chờ mà thiết bị vắng thì đó là mất
    /// loa, không phải tệp hỏng: giữ lần phát, cắm lại là phát tiếp.
    static let deviceLossGrace: Duration = .milliseconds(1_500)

    private let logger = Logger(.audio, "AudioLayerPlayer")
    /// Mức tiếng của bản đang phát, cho khối sóng ở ô Lớp (``AudioLevelTap``). Luồng tiếng ghi, giao diện đọc.
    let meter = NodeAudioLevelMeter()
    private var current: Deck?
    private var fading: [Deck] = []
    private var deviceID: String?
    private var isMuted = false
    /// Thiết bị phát đã chọn đang vắng (TR.6 PR 2): tắt tiếng, không để tiếng rơi về loa máy.
    private var isSilenced = false
    private var timer: Timer?
    /// Trạng thái đã nhận lần cuối, để biết tua, tạm dừng hay mờ dần.
    private var lastState: AudioLayerState?
    /// Lần hỏng gần nhất của từng tệp (G10).
    private var recentFailures: [MediaID: Date] = [:]
    /// Lần hỏng đang chờ xem có phải do mất loa không (``deviceLossGrace``).
    private var pendingFailure: Task<Void, Never>?
    /// Lần phát bị dừng vì mất loa, chưa có đĩa thay: cắm lại thì dựng lại đúng lần phát này.
    private var parkedPlaybackID: UUID?

    /// Đang phát (không tạm dừng, chưa mờ hết).
    var isPlaying: Bool {
        guard let current else { return false }
        return current.player.rate > 0
    }

    func audioDidChange(_ audio: AudioLayerState?, crossfade: Double) {
        defer { lastState = audio }
        if audio?.playbackID != parkedPlaybackID { parkedPlaybackID = nil }
        guard let audio else {
            stopAll()
            return
        }
        let now = Date()
        if current?.playbackID != audio.playbackID, let deck = current, Self.canRestartInPlace(deck, as: audio, at: now)
        {
            // Vòng lặp mới của chính bản vừa hết: tua bộ phát về đầu thay vì dựng AVPlayer mới mỗi vòng (tệp 4 giây là
            // 15 bộ phát mỗi phút, hở tiếng mỗi vòng, dò lỗi 25/12, B2).
            restartInPlace(deck, as: audio)
        } else if current?.playbackID != audio.playbackID {
            if let old = current {
                current = nil
                if crossfade > 0 {
                    old.fade(to: 0, over: crossfade, now: now)
                    fading.append(old)
                } else {
                    old.stop()
                }
            }
            start(audio, fadeIn: crossfade > 0 && !fading.isEmpty ? crossfade : 0, now: now)
        } else if let deck = current, let last = lastState {
            update(deck, from: last, to: audio, now: now)
        }
        runTimerIfNeeded()
    }

    /// Vị trí thật (giây) của bản đang phát, kèm độ dài khi đã biết (TM.13: máy con sửa trôi so với máy chủ). `nil` khi
    /// chưa mở xong, đang tạm dừng hay không có bản. Chỉ đọc thuộc tính của `AVPlayer`, không chờ.
    var playingPosition: (playbackID: UUID, seconds: Double, duration: Double?)? {
        guard let current, current.player.rate > 0, let item = current.player.currentItem,
            item.status == .readyToPlay
        else { return nil }
        let seconds = current.player.currentTime().seconds
        guard seconds.isFinite else { return nil }
        let duration = item.duration.seconds
        return (current.playbackID, seconds, duration.isFinite ? duration : nil)
    }

    /// Tua bản đang phát tới `seconds` (TM.13: máy con sửa trôi). Khác lần phát hay số hỏng thì thôi.
    func seekCurrent(_ playbackID: UUID, to seconds: Double) {
        guard let current, current.playbackID == playbackID, seconds.isFinite, seconds >= 0 else { return }
        current.player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Đổi thiết bị phát (Cài đặt). Đổi khi đang phát: các đĩa chuyển sang thiết bị mới.
    func setDevice(_ uniqueID: String?) {
        deviceID = uniqueID
        for deck in [current].compactMap({ $0 }) + fading {
            if isSilenced, uniqueID != nil, deck.player.audioOutputDeviceUniqueID == uniqueID {
                // Thiết bị vừa cắm lại: đặt lại để AVFoundation dựng lại đường tiếng (đang tắt tiếng, không lọt ra loa máy).
                deck.player.audioOutputDeviceUniqueID = nil
            }
            deck.player.audioOutputDeviceUniqueID = uniqueID
        }
    }

    /// Tập dượt: tắt tiếng ra loa.
    func setMuted(_ muted: Bool) {
        guard muted != isMuted else { return }
        isMuted = muted
        applyMute()
    }

    /// Thiết bị phát đã chọn vắng hoặc có lại (TR.6 PR 2). Có lại mà lần phát đang giữ đã mất đĩa vì mất loa thì dựng
    /// lại đĩa ở đúng vị trí lõi tính (tạm dừng hay đang phát theo trạng thái lớp).
    func setSilenced(_ silenced: Bool) {
        guard silenced != isSilenced else { return }
        isSilenced = silenced
        applyMute()
        if !silenced, current == nil, let audio = lastState, audio.playbackID == parkedPlaybackID {
            parkedPlaybackID = nil
            logger.notice("Loa đã có lại, dựng lại lớp Âm thanh đang giữ")
            start(audio, fadeIn: 0, now: Date())
            runTimerIfNeeded()
        }
    }

    private func applyMute() {
        for deck in [current].compactMap({ $0 }) + fading {
            deck.player.isMuted = isMuted || isSilenced
        }
    }

    // MARK: - Đĩa

    private func start(_ audio: AudioLayerState, fadeIn: Double, now: Date) {
        let playbackID = audio.playbackID
        // Không hỏi đĩa trên luồng chính (ổ NAS treo làm khựng màn điều khiển): tệp thiếu thì `AVPlayerItem` báo hỏng
        // ở nền, hoặc quá `openDeadline`.
        guard let url = url(audio.mediaID) else {
            logger.error("Thiếu tệp âm thanh \(audio.mediaID.rawValue, privacy: .public)")
            fail(audio.mediaID, playbackID: playbackID)
            return
        }
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        // Bộ đo mức gắn sau, ở nền: không chờ, lỗi thì nhạc vẫn phát, khối sóng chỉ đứng.
        let meter = meter
        Task { @MainActor [weak item] in
            guard let mix = await AudioLevelTap.meteringMix(url: url, meter: meter), let item else { return }
            item.audioMix = mix
        }
        player.automaticallyWaitsToMinimizeStalling = false
        // Thiết bị đã chọn vắng: theo hệ thống (đang tắt tiếng) để item không hỏng; cắm lại thì `setDevice` gắn lại.
        player.audioOutputDeviceUniqueID = isSilenced ? nil : deviceID
        player.isMuted = isMuted || isSilenced
        let deck = Deck(playbackID: playbackID, mediaID: audio.mediaID, player: player)
        deck.volume = fadeIn > 0 ? 0 : 1
        if fadeIn > 0 {
            deck.fade(to: 1, over: fadeIn, now: now)
        }
        if let fadeUntil = audio.fadeOutUntil {
            deck.fade(to: 0, over: max(0, fadeUntil.timeIntervalSince(now)), now: now)
        }
        // Đọc mã lần phát của đĩa lúc xảy ra: đĩa có thể đã được dùng lại cho vòng lặp sau (``restartInPlace``).
        deck.observe(
            item,
            onEnd: { [weak self, weak deck] in
                guard let deck else { return }
                self?.ended(deck.playbackID)
            },
            onFail: { [weak self, weak deck] in
                guard let deck else { return }
                self?.failed(deck.playbackID)
            })
        current = deck
        let position = audio.position(at: now)
        if position > 0.25 {
            player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
        }
        if !audio.isPaused {
            player.play()
        }
        deck.deadline = Task { [weak self] in
            try? await Task.sleep(for: Self.openDeadline)
            guard !Task.isCancelled, let self, let deck = self.current, deck.playbackID == playbackID,
                deck.player.currentItem?.status != .readyToPlay
            else { return }
            self.logger.error("Mở tệp âm thanh quá hạn \(audio.mediaID.rawValue, privacy: .public)")
            self.failed(playbackID)
        }
        deck.progress = watchProgress(playbackID, mediaID: audio.mediaID)
    }

    /// Bản đang giữ vừa phát hết, cùng tệp, lần phát mới bắt đầu từ đầu và không mờ: dùng lại được.
    private static func canRestartInPlace(_ deck: Deck, as audio: AudioLayerState, at now: Date) -> Bool {
        deck.hasEnded && deck.mediaID == audio.mediaID && audio.fadeOutUntil == nil && audio.position(at: now) < 1
            && deck.player.currentItem?.status == .readyToPlay
    }

    private func restartInPlace(_ deck: Deck, as audio: AudioLayerState) {
        deck.rebind(audio.playbackID)
        deck.progress?.cancel()
        deck.player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        if audio.isPaused {
            deck.player.pause()
        } else {
            deck.player.play()
        }
        deck.progress = watchProgress(audio.playbackID, mediaID: audio.mediaID)
    }

    private func update(_ deck: Deck, from last: AudioLayerState, to audio: AudioLayerState, now: Date) {
        if audio.isPaused {
            deck.player.pause()
        } else if last.isPaused || last.startedAt != audio.startedAt || last.offset != audio.offset {
            deck.player.seek(
                to: CMTime(seconds: audio.position(at: now), preferredTimescale: 600), toleranceBefore: .zero,
                toleranceAfter: .zero)
            deck.player.play()
        }
        if let fadeUntil = audio.fadeOutUntil, last.fadeOutUntil != fadeUntil {
            deck.fade(to: 0, over: max(0, fadeUntil.timeIntervalSince(now)), now: now)
        }
    }

    private func stopAll() {
        pendingFailure?.cancel()
        pendingFailure = nil
        parkedPlaybackID = nil
        current?.stop()
        meter.reset()
        current = nil
        for deck in fading { deck.stop() }
        fading = []
        timer?.invalidate()
        timer = nil
    }

    private func ended(_ playbackID: UUID) {
        guard let deck = current, deck.playbackID == playbackID else { return }
        deck.hasEnded = true
        onEnded(playbackID)
    }

    func failed(_ playbackID: UUID) {
        guard let deck = current, deck.playbackID == playbackID else { return }
        deck.stop()
        current = nil
        let mediaID = deck.mediaID
        if isSilenced {
            // Loa đã chọn đang vắng: mất loa, không phải tệp hỏng.
            park(playbackID)
            return
        }
        // Lỗi có thể tới trước báo vắng của loa: chờ một chút rồi mới xét.
        pendingFailure?.cancel()
        pendingFailure = Task { [weak self] in
            try? await Task.sleep(for: Self.deviceLossGrace)
            guard !Task.isCancelled, let self else { return }
            self.pendingFailure = nil
            // Trong lúc chờ đã đổi lần phát hay dừng lớp: lỗi cũ không còn nghĩa.
            guard self.lastState?.playbackID == playbackID else { return }
            if self.isSilenced {
                if self.current?.playbackID != playbackID { self.park(playbackID) }
                return
            }
            // Trong lúc chờ đã có đĩa mới cho chính lần phát này (lõi gửi lại trạng thái): đĩa đó chạy được thì thôi.
            if self.current?.playbackID == playbackID { return }
            self.fail(mediaID, playbackID: playbackID)
        }
    }

    /// Giữ lần phát (không báo hết bản, không tính là tệp hỏng) tới khi loa có lại.
    private func park(_ playbackID: UUID) {
        parkedPlaybackID = playbackID
        logger.notice("Bộ phát lớp Âm thanh dừng vì loa vắng, giữ lần phát tới khi cắm lại")
    }

    /// Báo hết bản sau lượt chạy hiện tại, tránh gửi lệnh ngay trong lúc bộ điều khiển đang giao trạng thái. Tệp
    /// vừa hỏng lần nữa trong ``giveUpWindow`` (lặp một bản, hàng chờ trống): dừng lớp, không mở lại liên tục (G10).
    private func fail(_ mediaID: MediaID, playbackID: UUID) {
        let now = Date()
        recentFailures = recentFailures.filter { now.timeIntervalSince($0.value) < Self.giveUpWindow }
        let repeated = recentFailures[mediaID] != nil
        recentFailures[mediaID] = now
        if repeated {
            logger.error("Tệp âm thanh hỏng lần nữa, dừng lớp Âm thanh: \(mediaID.rawValue, privacy: .public)")
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.onFailed(mediaID)
            if repeated, let giveUp = self.onGiveUp {
                giveUp(playbackID)
            } else {
                self.onEnded(playbackID)
            }
        }
    }

    /// Theo dõi vị trí bản đang phát (G10): mỗi giây, đang phát (không tạm dừng) mà vị trí đứng yên quá
    /// ``stallDeadline`` giây thì coi là hỏng. Chỉ đọc thuộc tính của `AVPlayer`, không chờ.
    private func watchProgress(_ playbackID: UUID, mediaID: MediaID) -> Task<Void, Never> {
        Task { [weak self] in
            var lastPosition = -1.0
            var stillSince: Date?
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, let deck = self.current, deck.playbackID == playbackID else {
                    return
                }
                let paused = self.lastState?.isPaused ?? false
                guard !paused, !deck.hasEnded, deck.player.currentItem?.status == .readyToPlay else {
                    stillSince = nil
                    continue
                }
                let position = deck.player.currentTime().seconds
                let now = Date()
                if position.isFinite, abs(position - lastPosition) > 0.05 {
                    lastPosition = position
                    stillSince = nil
                    continue
                }
                let since = stillSince ?? now
                stillSince = since
                if now.timeIntervalSince(since) >= Self.stallDeadline {
                    self.logger.error(
                        "Tệp âm thanh không chạy (vị trí đứng yên): \(mediaID.rawValue, privacy: .public)")
                    self.failed(playbackID)
                    return
                }
            }
        }
    }

    // MARK: - Mờ

    private func runTimerIfNeeded() {
        let needsTimer = current?.isFading == true || !fading.isEmpty
        if needsTimer, timer == nil {
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.stepFades() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if !needsTimer {
            timer?.invalidate()
            timer = nil
        }
    }

    private func stepFades() {
        let now = Date()
        current?.step(now: now)
        for deck in fading {
            deck.step(now: now)
        }
        fading.removeAll { deck in
            guard !deck.isFading, deck.volume <= 0.001 else { return false }
            deck.stop()
            return true
        }
        runTimerIfNeeded()
    }
}

/// Một lần phát.
@MainActor private final class Deck {
    private(set) var playbackID: UUID
    /// Đã phát tới cuối (chờ lõi cho vòng kế hay bản kế).
    var hasEnded = false
    let mediaID: MediaID
    let player: AVPlayer
    var deadline: Task<Void, Never>?
    /// Theo dõi vị trí đứng yên (G10).
    var progress: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var statusObservation: NSKeyValueObservation?
    private var ramp: (from: Float, to: Float, start: Date, duration: Double)?

    init(playbackID: UUID, mediaID: MediaID, player: AVPlayer) {
        self.playbackID = playbackID
        self.mediaID = mediaID
        self.player = player
    }

    /// Dùng lại đĩa cho lần phát mới của cùng tệp (vòng lặp).
    func rebind(_ playbackID: UUID) {
        self.playbackID = playbackID
        hasEnded = false
    }

    var volume: Float {
        get { player.volume }
        set { player.volume = max(0, min(1, newValue)) }
    }

    var isFading: Bool { ramp != nil }

    func fade(to target: Float, over seconds: Double, now: Date) {
        guard seconds > 0.01 else {
            volume = target
            ramp = nil
            return
        }
        ramp = (volume, target, now, seconds)
    }

    func step(now: Date) {
        guard let ramp else { return }
        let t = min(1, max(0, now.timeIntervalSince(ramp.start) / ramp.duration))
        volume = ramp.from + (ramp.to - ramp.from) * Float(t)
        if t >= 1 {
            self.ramp = nil
        }
    }

    func observe(_ item: AVPlayerItem, onEnd: @escaping @MainActor () -> Void, onFail: @escaping @MainActor () -> Void)
    {
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { _ in
                MainActor.assumeIsolated { onEnd() }
            })
        observers.append(
            center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) {
                _ in
                MainActor.assumeIsolated { onFail() }
            })
        statusObservation = item.observe(\.status) { item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in onFail() }
        }
    }

    func stop() {
        deadline?.cancel()
        progress?.cancel()
        statusObservation?.invalidate()
        statusObservation = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}
