import AVFoundation
import CoreModel
import CoreVideo
import Foundation
import Metal
import QuartzCore
import os

/// Một `AVPlayer` cho mỗi `playbackID` đang dùng, chung cho mọi đầu ra.
///
/// - `playbackID` mới thì phát từ đầu; cùng `playbackID` thì giữ nguyên (đổi chữ trên nền video không khởi động lại).
/// - Lặp bằng `AVPlayerLooper`, không `seek` khi hết bài (bản thử T0.4: rớt khung dồn quanh điểm tua).
/// - Mỗi đầu ra có `AVPlayerItemVideoOutput` riêng trên từng item trong hàng đợi của player (looper nhân bản item), nên
///   không giành khung của nhau và có khung sẵn ngay lúc chuyển vòng lặp. Các bản xem trước trên màn điều khiển dùng
///   chung một nguồn khung (`PoolTap`) ở cỡ giải mã cố định ``previewDecodeFrame``: mở thêm bản xem trước giữa lúc
///   clip đang phát (bấm "Gửi đi" ở ô Zoom) không gắn thêm, không thay output trên item đang phát, vì việc đó làm
///   clip trên LED khựng (Phuoc báo 2026-12-11).
/// - Tiếng: theo `VideoRef.muted`; chỉ phát khi đầu ra thật của vai chính đang chiếu video.
/// - Tạm dừng (T1.22): `VideoRef.pausedAt` khác `nil` thì player dừng, các bên dùng giữ khung đang hiện; về `nil` thì
///   chạy tiếp. Cùng `playbackID` nên không nạp lại. Nạp nguội một video đang dừng (mở lại app): tua tới `pausedAt` ở
///   nền rồi đứng yên.
/// - Giải mã ở cỡ vẽ trên đầu ra, không lớn hơn cỡ gốc (T0.6, B4); đầu ra đổi độ phân giải thì tính lại.
/// - Bỏ player `idleTimeout` giây sau lần cuối có bên lấy khung (đủ cho hoà tan).
/// - Khi phát hết (T1.19 PR 3): player không lặp chạy tới cuối thì giữ khung cuối và báo `onPlaybackEnded` **đúng một
///   lần** cho mỗi `playbackID` (theo thông báo hết của AVFoundation, không thăm dò vị trí trong vòng vẽ). Hỏng hẳn
///   cũng báo một lần với `failed == true`; "mở muộn" thì không báo, vì video còn có thể tự lên. Bên dùng gắn vào sau
///   lúc hết (Cửa sổ phát mở muộn, màn vừa cắm lại) vẫn nhận khung cuối. Đổi lặp sang không lặp không khởi động lại
///   clip: chạy hết vòng này rồi mới hết; không lặp sang lặp thì tới cuối mới quay về đầu.
/// - Mở có thời hạn (TR.6), hai mức. AVFoundation để nhiều tệp hỏng (cụt, rác, đổi đuôi) chờ mãi mà không báo lỗi,
///   còn máy đang tải nặng có thể mở tệp tốt chậm hơn `openTimeout`:
///   - Hết `openTimeout` giây mà chưa bên nào có khung đầu tiên: item đã `readyToPlay` (tệp đọc được, chỉ giải mã
///     chậm) thì chờ tiếp không báo; chưa thì báo `SourceHealth`, phần tử coi là hỏng (không vẽ) nhưng **giữ player**:
///     khung đầu tiên tới muộn thì phần tử tự lên lại, không cần ai làm gì.
///   - Hết `hardOpenTimeout` giây vẫn chưa có khung: bỏ player, hỏng hẳn.
/// - Kiểm tệp có mặt ở nền, có thời hạn (`BoundedFileReader.existenceProbe`), không hỏi đĩa trên luồng chính: ổ NAS
///   bị tháo không làm khựng màn điều khiển (TR.6 PR 2).
/// - Hỏng giữa chừng (TR.6 PR 2): video đã cho khung rồi mới lỗi (tệp cụt, ổ mất) thì các bên dùng **giữ khung cuối**,
///   không bỏ phần tử; thử lại theo `RetrySchedule` (1, 2, 5 giây, tiếp từ chỗ hỏng), hết lượt thì đứng ở khung cuối và
///   báo hỏng một lần. Các video khác trong bể không bị ảnh hưởng.
/// - Thiết bị phát tiếng vắng (TR.6 PR 2): `setAudioSilenced(true)` tắt tiếng mọi player, không để tiếng rơi về loa máy.
/// - Tiếng mờ dần khi rời màn (Phuoc báo 2026-12-11): cảnh mới của vai chính không còn video đang có tiếng
///   (`programSceneDidChange`) thì tiếng mờ về 0 trong ``VideoAudioFade/duration(for:)`` giây rồi mới tắt, thay vì
///   tắt ngang khi vai chính thôi lấy khung. Âm lượng chỉnh bằng một đồng hồ 30 lần mỗi giây trên luồng chính, chỉ chạy
///   khi có video đang mờ; player đang mờ không bị bỏ dù đã quá `idleTimeout`. Video quay lại cảnh thì tiếng về như cũ.
///
/// Luồng vẽ chỉ đọc trạng thái dưới khoá và không bao giờ chờ; tạo, gắn và bỏ player làm trên luồng chính.
final class VideoPlayerPool: VideoFrameProvider, @unchecked Sendable {
    static let idleTimeout: TimeInterval = 2
    /// Vai chính không lấy khung quá chừng này giây (đã thôi chiếu video) thì tắt tiếng dù vai nhắc còn chiếu.
    static let programGrace: TimeInterval = 0.5
    /// Thời hạn mở tệp mặc định (TR.6: 5 giây, bằng thời hạn của bộ tệp hỏng).
    static let defaultOpenTimeout: TimeInterval = 5
    /// Thời hạn bỏ hẳn player chưa cho khung nào. Một video 30 giây chưa lên màn thì không còn dùng được trong buổi
    /// nhóm; trước đó player còn giữ thì video chậm vẫn tự lên được.
    static let defaultHardOpenTimeout: TimeInterval = 30
    /// Khung vẽ cố định mà các bản xem trước xin (bằng `RenderEngine.previewSize`, phủ kín): cỡ giải mã của nguồn khung
    /// chung không đổi theo bố cục từng vai, nên không bao giờ phải thay output khi một bản xem trước mới gắn vào.
    static let previewDecodeFrame = CGSize(width: 640, height: 360)

    /// Khung vẽ và cách đặt mà bên dùng xin để tính cỡ giải mã: bản xem trước luôn xin ``previewDecodeFrame``.
    static func decodeRequest(
        for consumer: VideoConsumer, frame: CGSize, fit: ContentFit
    ) -> (frame: CGSize, fit: ContentFit) {
        consumer.isPreview ? (previewDecodeFrame, .fill) : (frame, fit)
    }

    /// Bên dùng đã có nguồn khung mà bản xem trước `consumer` dùng chung được: một bản xem trước khác của cùng video.
    /// Đầu ra thật luôn có nguồn riêng (`nil`).
    static func sharedTapOwner<Tap>(
        for consumer: VideoConsumer, in taps: [VideoConsumer: Tap]
    ) -> VideoConsumer? {
        guard consumer.isPreview else { return nil }
        return taps.keys.filter { $0.isPreview && $0 != consumer }.min { $0.id.uuidString < $1.id.uuidString }
    }

    /// Tiếng chỉ phát khi `VideoRef` không tắt tiếng và vai chính đang chiếu video này.
    static func shouldMute(_ video: VideoRef, programLastUse: CFTimeInterval?, now: CFTimeInterval) -> Bool {
        guard !video.muted, let programLastUse else { return true }
        return now - programLastUse > programGrace
    }

    /// Tắt tiếng hay không, tính cả lần mờ khi rời màn: đang mờ thì còn tiếng (đồng hồ mờ tự hạ âm lượng), mờ xong thì
    /// tắt; còn lại theo ``shouldMute(_:programLastUse:now:)``.
    static func shouldMute(
        _ video: VideoRef, programLastUse: CFTimeInterval?, fading: Bool, released: Bool, silenced: Bool,
        now: CFTimeInterval
    ) -> Bool {
        if silenced || video.muted || released { return true }
        if fading { return false }
        return shouldMute(video, programLastUse: programLastUse, now: now)
    }

    /// Ghi lần lấy khung của một bên dùng vào `roleLastUse` (chỉ bên phát tiếng được, bản xem trước thì bỏ qua).
    /// Trả `true` khi vai này lần đầu xuất hiện, để đặt lại tiếng.
    @discardableResult
    static func noteUse(
        _ roleLastUse: inout [OutputRole: CFTimeInterval],
        by consumer: VideoConsumer,
        now: CFTimeInterval
    ) -> Bool {
        guard consumer.audible else { return false }
        return roleLastUse.updateValue(now, forKey: consumer.role) == nil
    }

    /// Cảnh mới giữ `playbackID` nhưng đổi cài đặt video: tắt tiếng thì đặt lại tiếng, đổi tệp thì dựng lại player.
    enum SettingsChange: Equatable {
        case none
        case muted
        /// Đổi tệp: dựng lại player, phát từ đầu.
        case loop
        /// Lặp sang không lặp (T1.19 "Dừng sau vòng này"): tắt lặp, chạy hết vòng hiện tại rồi báo hết.
        case stopLooping
        /// Không lặp sang lặp: tới cuối thì dựng looper (phát lại từ đầu); đã hết rồi thì dựng ngay.
        case startLooping
        /// Tạm dừng hoặc chạy tiếp (T1.22): chỉ đổi tốc độ player, không nạp lại.
        case pause
        /// Lần tua mới (T1.24): tua player tại chỗ, không nạp lại. Vị trí dừng đổi mà không có lần tua mới thì không tua
        /// (vị trí dừng của lõi lệch vài phần giây so với player; tua theo nó làm hình giật lùi).
        case seek
    }

    static func settingsChange(from old: VideoRef, to new: VideoRef) -> SettingsChange {
        if old.media != new.media { return .loop }
        if old.loop != new.loop { return new.loop ? .startLooping : .stopLooping }
        if old.muted != new.muted { return .muted }
        if (old.pausedAt == nil) != (new.pausedAt == nil) { return .pause }
        if old.seek?.id != new.seek?.id { return .seek }
        return .none
    }

    /// Đích tua (T1.24) từ vị trí lõi tính: clip lặp thì quấn theo độ dài; không lặp thì kẹp trước điểm kết thúc 0,1 s
    /// để tua không sinh tín hiệu "phát hết" giả. Độ dài chưa biết thì giữ nguyên (AVFoundation tự kẹp). Số hỏng: 0.
    static func seekTarget(_ position: Double, duration: Double?, loop: Bool) -> Double {
        guard position.isFinite, position > 0 else { return 0 }
        guard let duration, duration.isFinite, duration > 0 else { return position }
        if loop { return position.truncatingRemainder(dividingBy: duration) }
        return min(position, max(0, duration - 0.1))
    }

    /// Thời hạn một lần tua (T1.24): quá hạn thì bỏ, clip chạy tiếp chỗ cũ, cảnh báo nhẹ.
    static let seekTimeout: TimeInterval = 2

    /// Vị trí tua khi nạp nguội một video đang dừng: clip lặp thì quấn theo độ dài (lõi không quấn), không lặp thì kẹp
    /// trong clip. Độ dài chưa biết hoặc vị trí hỏng: đầu clip.
    static func seekPosition(pausedAt: Double, duration: Double?, loop: Bool) -> Double {
        guard pausedAt.isFinite, pausedAt > 0 else { return 0 }
        guard let duration, duration.isFinite, duration > 0 else { return pausedAt }
        if loop { return pausedAt.truncatingRemainder(dividingBy: duration) }
        // Đứng ở khung cuối thay vì vượt quá điểm kết thúc.
        return min(pausedAt, max(0, duration - 0.05))
    }

    /// Thiết lập đầu ra khung video: BGRA dùng được với Metal, chuyển màu về Rec.709 SDR. Video HDR (Dolby Vision, HLG,
    /// PQ của iPhone) được AVFoundation chuyển tông về SDR và gam màu về Rec.709 khi giải mã; trước đây không đặt màu
    /// nên đọc thẳng giá trị HDR thành BGRA và lên LED bạc màu (dò lỗi 25/12, M10). AVFoundation đặt trắng tham chiếu
    /// HLG ở khoảng 60% nên khung video HLG còn được shader nâng tông (``HLGLift``, cờ `VideoFrame.lift`). Video SDR
    /// Rec.709 không đổi điểm ảnh nào.
    /// `size`: cỡ giải mã (``decodeSize(video:frame:fit:)``), `nil` là cỡ gốc.
    static func outputSettings(size: CGSize?) -> [String: any Sendable] {
        var settings: [String: any Sendable] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            AVVideoAllowWideColorKey: false,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]
        if let size {
            settings[kCVPixelBufferWidthKey as String] = Int(size.width)
            settings[kCVPixelBufferHeightKey as String] = Int(size.height)
        }
        return settings
    }

    /// Cỡ giải mã cho khung vẽ `frame` (điểm ảnh) theo cách đặt `fit`: giữ tỉ lệ video, không phóng to quá cỡ gốc,
    /// làm tròn lên số chẵn. `stretch` thì đúng cỡ khung (vẫn không lớn hơn cỡ gốc).
    static func decodeSize(video: CGSize, frame: CGSize, fit: ContentFit) -> CGSize {
        guard video.width > 0, video.height > 0, frame.width > 0, frame.height > 0 else { return video }
        func even(_ value: CGFloat) -> CGFloat {
            // Bỏ sai số dấu phẩy động (1000.0000001 không thành 1002).
            max(2, (value / 2 - 1e-6).rounded(.up) * 2)
        }
        let scaleX = frame.width / video.width
        let scaleY = frame.height / video.height
        switch fit {
        case .stretch:
            return CGSize(width: even(video.width * min(1, scaleX)), height: even(video.height * min(1, scaleY)))
        case .fill, .fit:
            let scale = min(1, fit == .fill ? max(scaleX, scaleY) : min(scaleX, scaleY))
            return CGSize(width: even(video.width * scale), height: even(video.height * scale))
        }
    }

    private final class Entry: @unchecked Sendable {
        var video: VideoRef
        /// Cỡ gốc của video (đã xoay theo `preferredTransform`), `nil` khi chưa đọc xong.
        var naturalSize: CGSize?
        /// Video HLG (cả Dolby Vision 8.4 của iPhone): khung vẽ qua `hlg_lift`. Đọc ở nền cùng cỡ gốc.
        var hlg = false
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
        var observations: [NSKeyValueObservation] = []
        var taps: [VideoConsumer: PoolTap] = [:]
        /// Lần cuối mỗi vai lấy khung; vai chính thôi lấy quá `programGrace` giây thì tắt tiếng.
        var roleLastUse: [OutputRole: CFTimeInterval] = [:]
        /// Tiếng đang mờ dần vì video đã rời cảnh của vai chính: lúc bắt đầu, số giây, âm lượng lúc bắt đầu.
        var audioFade: (start: CFTimeInterval, duration: Double, from: Float)?
        /// Video đã rời cảnh của vai chính và tiếng đã mờ hết (hoặc đang tắt sẵn): giữ tắt tiếng dù vai chính còn lấy
        /// khung (đang hoà tan ra), tới khi video quay lại cảnh.
        var audioReleased = false
        /// Hỏng hẳn: không giải mã được, không có tệp, hoặc quá `hardOpenTimeout`.
        var failed = false
        /// Player đang bị dừng theo `video.pausedAt` (T1.22).
        var appliedPause = false
        /// Mã lần tua đã áp (T1.24).
        var appliedSeekID: UUID?
        /// Lần tua đang chờ AVFoundation xong; lần tua mới thay mã thì lần cũ về muộn bị bỏ.
        var seekToken: UUID?
        /// Độ dài clip (giây), đọc ở nền lúc mở; `nil` khi chưa đọc xong hoặc không đọc được.
        var duration: Double?
        /// Quá `openTimeout` mà item chưa `readyToPlay`: đã báo hỏng, player còn giữ để tự lên lại khi có khung.
        var lateOpen = false
        /// Số khung mỗi bên dùng đã nhận trước player hiện tại: khung cuối của player cũ (dựng lại khi đổi lặp) không
        /// được tính là player mới đã mở được.
        var openBaseline: [VideoConsumer: Int] = [:]
        /// Các item đã từng ở trong hàng đợi của player hiện tại: để nhận ra thông báo hết là của player nào.
        var knownItems: Set<ObjectIdentifier> = []
        /// Đã phát tới cuối (không lặp): player đứng ở khung cuối.
        var ended = false
        /// Đã báo `onPlaybackEnded` (hết hoặc hỏng) cho `playbackID` này; mỗi `playbackID` báo một lần.
        var reportedEnd = false
        /// Số lần hỏng giữa chừng (sau khi đã có khung) của `playbackID` này; đếm cả lần thử lại hỏng.
        var midwayFailures = 0
        /// Đang chờ tới lượt thử lại: lỗi báo thêm của cùng lần hỏng không tính thêm lượt.
        var retryPending = false
        /// Vị trí (giây) lúc hỏng giữa chừng: player thử lại phát tiếp từ đây.
        var resumeAt: Double?
        /// Mã của lần mở đang kiểm tệp ở nền; lần kiểm cũ về muộn thì bỏ qua.
        var openToken: UUID?
        /// Lệch tiếng (mili giây) đã xin cho player hiện tại (dựng hỏng thì phát tệp gốc nhưng vẫn ghi số này, để không
        /// dựng lại mãi khi thư viện báo đổi).
        var audioOffset = 0
        /// Player sắp dựng thay player cũ vì đổi Lệch tiếng: tiếng bắt đầu từ 0 rồi lên dần, không giật.
        var rampAudioIn = false
        var lastUse: CFTimeInterval

        init(video: VideoRef, now: CFTimeInterval) {
            self.video = video
            lastUse = now
        }
    }

    private let gpu: GPUContext
    private let mediaLocator: any MediaLocator
    private let health: SourceHealth?
    /// Mọi trường của `Entry` chỉ đọc ghi dưới khoá này.
    private let entries = OSAllocatedUnfairLock<[UUID: Entry]>(initialState: [:])
    private let audioDevice = OSAllocatedUnfairLock<String?>(initialState: nil)
    /// Thiết bị phát tiếng đã chọn đang vắng: tắt tiếng mọi player (TR.6 PR 2).
    private let audioSilenced = OSAllocatedUnfairLock<Bool>(initialState: false)
    /// Kiểm tệp có mặt ở nền, có thời hạn.
    private let existence = BoundedFileReader.existenceProbe()
    private let logger = Logger(.media, "VideoPlayerPool")
    /// Chỉ dùng trên luồng chính.
    private var sweepTimer: Timer?
    /// Đồng hồ mờ tiếng, 30 lần mỗi giây, chỉ chạy khi có video đang mờ. Chỉ dùng trên luồng chính.
    private var fadeTimer: Timer?
    /// Thông báo hết, hỏng giữa chừng của `AVPlayerItem` (đăng ký một lần cho cả bể). Chỉ dùng trên luồng chính.
    private var itemObservers: [any NSObjectProtocol] = []
    /// Lúc (đồng hồ máy) clip gần nhất phát hết mà chưa có player mới nào cho khung đầu: để ghi số đo nối clip
    /// (T1.19 mục 7 điểm 5, "Phát tiếp…" không nháy đen). Lớp vẫn giữ khung cuối trong khoảng này.
    private let pendingJoin = OSAllocatedUnfairLock<CFTimeInterval?>(initialState: nil)
    /// Quá khoảng này sau khi hết mà mới có khung đầu của player khác thì không coi là nối clip.
    static let joinWindow: CFTimeInterval = 3
    /// Nhận báo phát hết (`failed == false`) hoặc hỏng hẳn (`failed == true`), gọi trên luồng chính.
    private let endHandler = OSAllocatedUnfairLock<(@Sendable @MainActor (UUID, Bool) -> Void)?>(initialState: nil)

    private let openTimeout: TimeInterval
    private let hardOpenTimeout: TimeInterval
    private let retrySchedule: RetrySchedule
    /// Nền chuyển động (`.tcbg`, N7.2): vẽ bằng shader, không mở `AVPlayer`.
    let generated: GeneratedBackgroundPool

    init(
        gpu: GPUContext, mediaLocator: any MediaLocator, health: SourceHealth? = nil,
        openTimeout: TimeInterval = VideoPlayerPool.defaultOpenTimeout,
        hardOpenTimeout: TimeInterval = VideoPlayerPool.defaultHardOpenTimeout,
        retrySchedule: RetrySchedule = RetrySchedule()
    ) {
        self.gpu = gpu
        self.mediaLocator = mediaLocator
        self.health = health
        self.openTimeout = openTimeout
        self.hardOpenTimeout = max(openTimeout, hardOpenTimeout)
        self.retrySchedule = retrySchedule
        self.generated = GeneratedBackgroundPool(gpu: gpu, mediaLocator: mediaLocator, health: health)
    }

    /// Số player đang giữ.
    var playerCount: Int { entries.withLockUnchecked { $0.count } }

    /// Đặt nơi nhận báo phát hết, hỏng hẳn (T1.19). Mỗi `playbackID` được báo tối đa một lần.
    func setEndHandler(_ handler: (@Sendable @MainActor (UUID, Bool) -> Void)?) {
        endHandler.withLockUnchecked { $0 = handler }
    }

    // MARK: - Luồng vẽ

    func availability(
        of video: VideoRef,
        for consumer: VideoConsumer,
        frame: CGSize,
        fit: ContentFit
    ) -> VideoAvailability {
        if generated.handles(video.media.id) { return generated.availability(of: video.media.id, video: video) }
        let now = CACurrentMediaTime()
        enum Action {
            case none
            case createPlayer
            case refresh
            case rebuild
            case stopLooping
            case stopLoopingAndRefresh

            /// Thêm việc đồng bộ lại bên dùng mà không bỏ việc đã định: trước đây gán thẳng `.refresh` đè mất dựng lại
            /// player (đổi lặp, đổi tệp) khi một vai có tiếng dùng mục lần đầu (dò lỗi 25/12, M16). Dựng lại, dựng mới
            /// đã gắn đủ bên dùng.
            var refreshing: Action {
                switch self {
                case .none, .refresh: .refresh
                case .stopLooping, .stopLoopingAndRefresh: .stopLoopingAndRefresh
                case .createPlayer, .rebuild: self
                }
            }
        }
        // Mục đang mở muộn (đã báo hỏng, player còn giữ): số khung của bên dùng này trước player hiện tại.
        var lateBaseline: Int?
        let request = Self.decodeRequest(for: consumer, frame: frame, fit: fit)
        let (result, action): (VideoAvailability, Action) = entries.withLockUnchecked { entries in
            guard let entry = entries[video.playbackID] else {
                let entry = Entry(video: video, now: now)
                Self.noteUse(&entry.roleLastUse, by: consumer, now: now)
                let tap = PoolTap(textureCache: gpu.textureCache)
                tap.want(frame: request.frame, fit: request.fit, now: now)
                entry.taps[consumer] = tap
                entries[video.playbackID] = entry
                return (.pending, .createPlayer)
            }
            entry.lastUse = now
            var action = Action.none
            switch Self.settingsChange(from: entry.video, to: video) {
            case .none:
                break
            case .muted, .pause, .seek:
                entry.video = video
                action = .refresh
            case .loop:
                entry.video = video
                entry.failed = false
                entry.lateOpen = false
                entry.midwayFailures = 0
                entry.retryPending = false
                entry.resumeAt = nil
                action = .rebuild
            case .stopLooping:
                entry.video = video
                action = .stopLooping
            case .startLooping:
                entry.video = video
                // Đang chạy: tới cuối mới dựng looper (`playbackDidEnd`). Đã hết: phát lại từ đầu có lặp ngay.
                if entry.ended, !entry.failed {
                    entry.ended = false
                    action = .rebuild
                }
            }
            if entry.failed { return (.failed, .none) }
            if Self.noteUse(&entry.roleLastUse, by: consumer, now: now) { action = action.refreshing }
            guard let tap = entry.taps[consumer] else {
                if let owner = Self.sharedTapOwner(for: consumer, in: entry.taps), let shared = entry.taps[owner] {
                    // Bản xem trước mới (bấm "Gửi đi"): dùng chung nguồn khung của bản xem trước đã có. Output đã gắn
                    // sẵn trên mọi item, cỡ giải mã như nhau: không đụng tới player đang phát.
                    entry.taps[consumer] = shared
                    entry.openBaseline[consumer] = entry.openBaseline[owner]
                    shared.want(frame: request.frame, fit: request.fit, now: now)
                    if entry.lateOpen {
                        lateBaseline = entry.openBaseline[consumer, default: 0]
                        return (.failed, action)
                    }
                    return (shared.hasFrame ? .ready : .pending, action)
                }
                let tap = PoolTap(textureCache: gpu.textureCache)
                tap.want(frame: request.frame, fit: request.fit, now: now)
                entry.taps[consumer] = tap
                return (.pending, action.refreshing)
            }
            if tap.want(frame: request.frame, fit: request.fit, now: now) { action = action.refreshing }
            if entry.lateOpen {
                lateBaseline = entry.openBaseline[consumer, default: 0]
                return (.failed, action)
            }
            return (tap.hasFrame ? .ready : .pending, action)
        }
        switch action {
        case .none:
            break
        case .createPlayer:
            DispatchQueue.main.async { [self] in
                MainActor.assumeIsolated { createPlayer(video.playbackID) }
            }
        case .refresh:
            DispatchQueue.main.async { [self] in
                MainActor.assumeIsolated { refresh(video.playbackID) }
            }
        case .rebuild:
            DispatchQueue.main.async { [self] in
                MainActor.assumeIsolated { rebuildPlayer(video.playbackID) }
            }
        case .stopLooping:
            DispatchQueue.main.async { [self] in
                MainActor.assumeIsolated { stopLooping(video.playbackID) }
            }
        case .stopLoopingAndRefresh:
            DispatchQueue.main.async { [self] in
                MainActor.assumeIsolated {
                    stopLooping(video.playbackID)
                    refresh(video.playbackID)
                }
            }
        }
        let fresh = action == .createPlayer || action == .rebuild
        if let lateBaseline, !fresh, let tap = tap(video.playbackID, consumer) {
            // Mở muộn: khung đầu tiên của player hiện tại tới thì phần tử lên lại.
            guard tap.frame(forHostTime: now) != nil, tap.frameCount > lateBaseline else { return .failed }
            entries.withLockUnchecked { $0[video.playbackID]?.lateOpen = false }
            logger.info("Video mở muộn đã có khung: \(video.media.id.rawValue, privacy: .private)")
            return .ready
        }
        if result == .pending, !fresh, let tap = tap(video.playbackID, consumer), tap.frame(forHostTime: now) != nil {
            // Khung đầu tiên vừa tới: nhận ngay ở khung này.
            noteJoin(now: now)
            return .ready
        }
        return result
    }

    /// Ghi số đo nối clip một lần: từ lúc clip trước hết tới khung đầu của player mới (thường là đích "Phát tiếp…"
    /// hay mục kế của danh sách phát). Đọc bằng `log show --predicate 'category == "VideoPlayerPool"'`.
    private func noteJoin(now: CFTimeInterval) {
        guard
            let endedAt = pendingJoin.withLock({ value -> CFTimeInterval? in
                defer { value = nil }
                return value
            })
        else { return }
        let gap = now - endedAt
        guard gap >= 0, gap <= Self.joinWindow else { return }
        let milliseconds = Int((gap * 1_000).rounded())
        let frames = Int((gap * 60).rounded(.up))
        logger.notice("Nối clip: \(milliseconds, privacy: .public) ms (khoảng \(frames, privacy: .public) khung 60 Hz)")
    }

    /// Số nguồn khung (`PoolTap`) khác nhau đang gắn vào video `playbackID`; mỗi nguồn là một bộ output trên item.
    func tapCount(for playbackID: UUID) -> Int {
        entries.withLockUnchecked { entries in
            guard let entry = entries[playbackID] else { return 0 }
            return Set(entry.taps.values.map(ObjectIdentifier.init)).count
        }
    }

    /// Khung gần nhất của nguồn khung chung các bản xem trước (640 điểm ảnh, 15 khung/giây) của video `playbackID`, cho
    /// hình nhỏ dòng lớp. `nil` khi không bản xem trước nào đang vẽ video này. Không gắn output, không giải mã thêm.
    func previewBuffer(for playbackID: UUID) -> (buffer: CVPixelBuffer, count: Int)? {
        let tap: PoolTap? = entries.withLockUnchecked { entries in
            guard let entry = entries[playbackID], !entry.failed else { return nil }
            return entry.taps.first { $0.key.isPreview }?.value
        }
        return tap?.latestBuffer()
    }

    private func tap(_ playbackID: UUID, _ consumer: VideoConsumer) -> PoolTap? {
        entries.withLockUnchecked { $0[playbackID]?.taps[consumer] }
    }

    func frame(of video: VideoRef, for consumer: VideoConsumer, at time: Double) -> VideoFrame? {
        if generated.handles(video.media.id) { return generated.frame(of: video, at: time, consumer: consumer) }
        let now = CACurrentMediaTime()
        let found: (tap: PoolTap, hlg: Bool)? = entries.withLockUnchecked { entries in
            guard let entry = entries[video.playbackID] else { return nil }
            entry.lastUse = now
            Self.noteUse(&entry.roleLastUse, by: consumer, now: now)
            return entry.taps[consumer].map { ($0, entry.hlg) }
        }
        guard let found, var frame = found.tap.frame(forHostTime: time) else { return nil }
        frame.lift = found.hlg
        return frame
    }

    // MARK: - Luồng chính

    /// Thiết bị ra âm thanh (`AVPlayer.audioOutputDeviceUniqueID`); `nil` theo hệ thống.
    @MainActor
    func setAudioOutputDevice(_ uniqueID: String?) {
        audioDevice.withLockUnchecked { $0 = uniqueID }
        let silenced = audioSilenced.withLockUnchecked { $0 }
        let players = entries.withLockUnchecked { entries in entries.values.compactMap { $0.player } }
        for player in players {
            if silenced, uniqueID != nil, player.audioOutputDeviceUniqueID == uniqueID {
                // Thiết bị vừa cắm lại: đặt lại cho AVFoundation dựng lại đường tiếng (player đang tắt tiếng, đặt qua
                // `nil` không lọt tiếng ra loa máy).
                player.audioOutputDeviceUniqueID = nil
            }
            player.audioOutputDeviceUniqueID = uniqueID
        }
    }

    /// Thiết bị ra tiếng cho player mới: đang im lặng vì thiết bị đã chọn vắng thì theo hệ thống (`nil`).
    static func outputDevice(_ uniqueID: String?, silenced: Bool) -> String? {
        silenced ? nil : uniqueID
    }

    /// Lời báo khi item hỏng. `-12746` (gốc của `-11800`) là thiết bị ra tiếng không có mặt, không phải tệp hỏng.
    static func failureReason(for error: (any Error)?) -> String {
        if isOutputDeviceMissing(error) {
            return UIText.t("Loa đã chọn không có mặt nên chưa mở được video")
        }
        return UIText.t("Không giải mã được video")
    }

    /// Item hỏng vì thiết bị ra tiếng vắng (`-12746`), không phải vì tệp: thử lại như hỏng giữa chừng, kể cả khi chưa
    /// lên khung nào (rút loa đúng lúc mở clip; lỗi tới trước báo vắng của loa, lần thử lại đã theo hệ thống).
    static func isOutputDeviceMissing(_ error: (any Error)?) -> Bool {
        let underlying = (error as NSError?)?.userInfo[NSUnderlyingErrorKey] as? NSError
        return underlying?.domain == NSOSStatusErrorDomain && underlying?.code == -12746
    }

    private static let errorLogger = Logger(.media, "VideoPlayerPool")

    /// Ghi lỗi thật của AVFoundation khi item hỏng, để lần sau đọc được nguyên nhân trong nhật ký.
    private static func logItemError(_ error: (any Error)?, playbackID: UUID) {
        guard let error else {
            errorLogger.error("Video \(playbackID, privacy: .public) hỏng, không có mã lỗi")
            return
        }
        let ns = error as NSError
        let underlying = (ns.userInfo[NSUnderlyingErrorKey] as? NSError).map { "\($0.domain) \($0.code)" } ?? "-"
        let detail = UIText.s(
            "%@ %@, gốc %@: %@", "\(ns.domain)", "\(ns.code)", "\(underlying)", "\(ns.localizedDescription)")
        errorLogger.error("Video \(playbackID, privacy: .public) hỏng: \(detail, privacy: .public)")
    }

    /// Tắt tiếng mọi player khi thiết bị phát đã chọn vắng (TR.6 PR 2); `false` thì tiếng theo `shouldMute` như cũ.
    @MainActor
    func setAudioSilenced(_ silenced: Bool) {
        audioSilenced.withLockUnchecked { $0 = silenced }
        let now = CACurrentMediaTime()
        let live: [(AVQueuePlayer, Bool)] = entries.withLockUnchecked { entries in
            entries.values.compactMap { entry -> (AVQueuePlayer, Bool)? in
                guard let player = entry.player else { return nil }
                return (player, Self.mute(entry, silenced: silenced, now: now))
            }
        }
        for (player, mute) in live where player.isMuted != mute {
            player.isMuted = mute
        }
    }

    /// Kiểm tệp có mặt ở nền (có thời hạn) rồi mới dựng player; không hỏi đĩa trên luồng chính.
    @MainActor
    private func createPlayer(_ playbackID: UUID) {
        startSweeping()
        observeItemsIfNeeded()
        let token = UUID()
        let media: MediaID? = entries.withLockUnchecked { entries in
            guard let entry = entries[playbackID] else { return nil }
            entry.openToken = token
            return entry.video.media.id
        }
        guard let media else { return }
        guard let url = mediaLocator.url(for: media) else {
            markFailed(playbackID, reason: UIText.t("Không tìm thấy tệp video"))
            return
        }
        let probe = existence
        Task { @MainActor [weak self] in
            let result = await probe.read(url)
            guard let self else { return }
            let current = entries.withLockUnchecked { entries -> Bool in
                guard let entry = entries[playbackID], entry.openToken == token, entry.player == nil, !entry.failed
                else { return false }
                entry.openToken = nil
                return true
            }
            guard current else { return }
            switch result {
            case .success:
                openPlayer(playbackID, media: media, url: url)
            case .failure(let error):
                markFailed(playbackID, reason: Self.reason(for: error))
            }
        }
    }

    /// Lời báo cho lỗi kiểm tệp.
    static func reason(for error: BoundedReadError) -> String {
        switch error {
        case .timedOut, .volumeUnresponsive:
            return UIText.t("Không đọc được ổ chứa tệp video")
        case .tooLarge, .unreadable:
            return UIText.t("Không tìm thấy tệp video")
        }
    }

    /// Thời hạn dựng bản phát dời rãnh tiếng; quá hạn thì phát tệp gốc (không lệch) cho clip vẫn lên đúng lúc.
    static let audioOffsetBuildTimeout: TimeInterval = 3

    /// Lệch tiếng hiện tại của `media` theo thư viện (0 khi bên tìm tệp không biết Lệch tiếng).
    private func desiredAudioOffset(_ media: MediaID) -> Int {
        (mediaLocator as? any MediaAudioOffsetLocator)?.audioOffsetMilliseconds(for: media) ?? 0
    }

    /// Mở player cho tệp đã kiểm có mặt. Clip có Lệch tiếng thì dựng bản phát dời rãnh tiếng ở nền, có thời hạn; dựng
    /// không được (tệp không có tiếng, quá hạn, lỗi) thì phát tệp gốc, ghi nhật ký, không làm hỏng clip.
    @MainActor
    private func openPlayer(_ playbackID: UUID, media: MediaID, url: URL) {
        let offset = desiredAudioOffset(media)
        guard offset != 0 else {
            startPlayer(playbackID, url: url, template: nil, audioOffset: 0)
            return
        }
        let token = UUID()
        entries.withLockUnchecked { $0[playbackID]?.openToken = token }
        let logger = logger
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.audioOffsetBuildTimeout) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.claimOpen(playbackID, token: token) else { return }
                logger.notice("Dựng bản lệch tiếng quá hạn, phát tệp gốc")
                self.startPlayer(playbackID, url: url, template: nil, audioOffset: offset)
            }
        }
        Task { @MainActor [weak self] in
            let item = await Self.audioOffsetItem(url: url, milliseconds: offset)
            guard let self, self.claimOpen(playbackID, token: token) else { return }
            if item == nil {
                logger.notice("Không dựng được bản lệch tiếng \(offset, privacy: .public) ms, phát tệp gốc")
            }
            self.startPlayer(playbackID, url: url, template: item, audioOffset: offset)
        }
    }

    /// Lần mở `token` còn hiệu lực (bản lệch tiếng xong hay hết hạn, cái tới trước): giữ lượt mở, lần sau bỏ.
    private func claimOpen(_ playbackID: UUID, token: UUID) -> Bool {
        entries.withLockUnchecked { entries -> Bool in
            guard let entry = entries[playbackID], entry.openToken == token, entry.player == nil, !entry.failed
            else { return false }
            entry.openToken = nil
            return true
        }
    }

    /// Bản phát của `url` với rãnh tiếng dời `milliseconds` (``AudioOffsetPlan``); giờ của bản phát là giờ của hình.
    /// `nil` khi không cần hay không dựng được (không có hình, không có tiếng, đọc lỗi). Nạp rãnh và dựng composition
    /// ngoài luồng chính (``audioOffsetComposition(url:milliseconds:)``), còn `AVPlayerItem(asset:)` tạo trên main vì
    /// SDK mới đánh dấu hàm đó `@MainActor` (CI-72).
    @MainActor
    static func audioOffsetItem(url: URL, milliseconds: Int) async -> AVPlayerItem? {
        guard let composition = await audioOffsetComposition(url: url, milliseconds: milliseconds) else { return nil }
        return AVPlayerItem(asset: composition)
    }

    /// Composition dời rãnh tiếng của `url`. `nonisolated`: rãnh `AVAssetTrack` không Sendable nên nạp và dùng cùng
    /// một nơi, rồi trao composition cho bên gọi bằng `sending` (CI-72: phải biên dịch được trên Xcode 16.4 lẫn mới).
    nonisolated static func audioOffsetComposition(url: URL, milliseconds: Int) async -> sending AVMutableComposition? {
        let asset = AVURLAsset(url: url)
        guard let videoTrack = try? await asset.loadTracks(withMediaType: .video).first,
            let audioTracks = try? await asset.loadTracks(withMediaType: .audio), !audioTracks.isEmpty,
            let loaded = try? await videoTrack.load(.timeRange, .preferredTransform)
        else { return nil }
        let (videoRange, transform) = loaded
        var audioRanges: [(AVAssetTrack, CMTimeRange)] = []
        for track in audioTracks {
            if let range = try? await track.load(.timeRange) { audioRanges.append((track, range)) }
        }
        let videoSeconds = CMTimeGetSeconds(videoRange.duration)
        let audioSeconds = audioRanges.first.map { CMTimeGetSeconds($0.1.duration) }
        guard !audioRanges.isEmpty,
            let plan = AudioOffsetPlan.make(
                milliseconds: milliseconds, duration: videoSeconds, audioDuration: audioSeconds)
        else { return nil }
        let composition = AVMutableComposition()
        guard
            let video = composition.addMutableTrack(
                withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { return nil }
        let scale: CMTimeScale = 48_000
        do {
            try video.insertTimeRange(videoRange, of: videoTrack, at: .zero)
            video.preferredTransform = transform
            for (track, range) in audioRanges {
                guard
                    let audio = composition.addMutableTrack(
                        withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                else { continue }
                let start = CMTimeAdd(range.start, CMTime(seconds: plan.sourceStart, preferredTimescale: scale))
                let available = CMTimeGetSeconds(range.duration) - plan.sourceStart
                let length = min(plan.length, available)
                guard length > 0.01 else { continue }
                try audio.insertTimeRange(
                    CMTimeRange(start: start, duration: CMTime(seconds: length, preferredTimescale: scale)),
                    of: track, at: CMTime(seconds: plan.insertAt, preferredTimescale: scale))
            }
        } catch {
            let reason = String(describing: error)
            errorLogger.notice("Dời rãnh tiếng hỏng: \(reason, privacy: .public)")
            return nil
        }
        return composition
    }

    /// Lệch tiếng của media trong thư viện vừa đổi (`LibraryMediaLocator` cập nhật). Clip đang mở mà lệch khác bản
    /// đang phát thì dựng lại player ở đúng chỗ đang chạy (hoặc đang dừng): các bên dùng giữ khung cũ tới khi có khung
    /// mới, tiếng lên lại dần. Clip đã hết, hỏng, đang chờ thử lại thì để lần mở sau tự lấy lệch mới.
    @MainActor
    func audioOffsetsDidChange() {
        let changed: [UUID] = entries.withLockUnchecked { entries in
            entries.compactMap { id, entry -> UUID? in
                guard let player = entry.player, !entry.failed, !entry.ended, !entry.retryPending,
                    desiredAudioOffset(entry.video.media.id) != entry.audioOffset
                else { return nil }
                if entry.video.pausedAt == nil, let item = player.currentItem {
                    let position = CMTimeGetSeconds(item.currentTime())
                    if position.isFinite, position > 0 { entry.resumeAt = position }
                }
                entry.rampAudioIn = true
                return id
            }
        }
        for id in changed {
            logger.info("Đổi Lệch tiếng của clip đang mở: dựng lại tại chỗ đang chạy")
            rebuildPlayer(id)
        }
    }

    @MainActor
    private func startPlayer(_ playbackID: UUID, url: URL, template prepared: AVPlayerItem?, audioOffset: Int) {
        guard let entry = entries.withLockUnchecked({ $0[playbackID] }) else { return }
        let (video, resumeAt, rampIn) = entries.withLockUnchecked { _ in
            let values = (entry.video, entry.resumeAt, entry.rampAudioIn)
            entry.rampAudioIn = false
            entry.audioOffset = audioOffset
            return values
        }
        let template = prepared ?? AVPlayerItem(url: url)
        let player = AVQueuePlayer()
        player.automaticallyWaitsToMinimizeStalling = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        // Thiết bị đã chọn đang vắng (Wing rút dây): không gắn player mới vào thiết bị không có, vì AVFoundation báo
        // hỏng item và clip không lên hình (Phuoc báo 2026-12-15). Player tắt tiếng nên theo hệ thống không lọt tiếng;
        // cắm lại thì `setAudioOutputDevice` gắn đúng thiết bị.
        player.audioOutputDeviceUniqueID = Self.outputDevice(
            audioDevice.withLockUnchecked { $0 }, silenced: audioSilenced.withLockUnchecked { $0 })
        player.isMuted = true
        if rampIn { player.volume = 0 }
        var looper: AVPlayerLooper?
        if video.loop {
            looper = AVPlayerLooper(player: player, templateItem: template)
        } else {
            player.actionAtItemEnd = .pause
            player.insert(template, after: nil)
        }
        let current = player.observe(\.currentItem, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.refresh(playbackID) }
            }
        }
        let status = player.observe(\.currentItem?.status, options: [.new]) { [weak self] player, _ in
            guard let item = player.currentItem, item.status == .failed else { return }
            Self.logItemError(item.error, playbackID: playbackID)
            let reason = Self.failureReason(for: item.error)
            let deviceMissing = Self.isOutputDeviceMissing(item.error)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.markFailed(playbackID, reason: reason, deviceMissing: deviceMissing)
                }
            }
        }
        entries.withLockUnchecked { _ in
            entry.player = player
            entry.looper = looper
            entry.observations = [current, status]
            entry.lateOpen = false
            entry.openBaseline = entry.taps.mapValues(\.frameCount)
            entry.appliedPause = video.pausedAt != nil
            entry.appliedSeekID = video.seek?.id
            entry.seekToken = nil
            entry.knownItems = [ObjectIdentifier(template)]
            entry.ended = false
        }
        refresh(playbackID)
        let playerID = ObjectIdentifier(player)
        if let pausedAt = video.pausedAt {
            seekPaused(playbackID, playerID: playerID, url: url, pausedAt: pausedAt, loop: video.loop)
        } else {
            if let resumeAt, resumeAt.isFinite, resumeAt > 0 {
                // Thử lại sau hỏng giữa chừng: phát tiếp từ chỗ hỏng.
                player.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600))
            } else if let seek = video.seek {
                // Nạp lại lần phát đã tua (player bị dọn rồi dùng lại, máy con): bắt đầu ở vị trí lõi tính (T1.24).
                let target = Self.seekTarget(seek.position(at: Date(), paused: false), duration: nil, loop: false)
                if target > 0 { player.seek(to: CMTime(seconds: target, preferredTimescale: 600)) }
            }
            player.play()
        }
        if rampIn { Self.rampVolumeUp(player) }
        scheduleOpenCheck(playbackID, playerID: playerID, elapsed: 0)
        Task { @MainActor [weak self] in
            // HLG đọc trước (chỉ đọc thẻ màu của track) để thường xong trước khung đầu, LED không loé tối một nhịp.
            let hlg = await Self.isHLG(url)
            let size = await Self.naturalSize(of: url)
            let seconds = await Self.duration(of: url)
            guard let self else { return }
            entries.withLockUnchecked { entries in
                guard let entry = entries[playbackID], let live = entry.player, ObjectIdentifier(live) == playerID
                else { return }
                entry.duration = seconds
                entry.hlg = hlg
            }
            guard let size else { return }
            let current = entries.withLockUnchecked { entries -> Bool in
                guard let entry = entries[playbackID], let live = entry.player, ObjectIdentifier(live) == playerID
                else { return false }
                entry.naturalSize = size
                return true
            }
            if current { refresh(playbackID) }
        }
    }

    /// Nạp nguội video đang dừng: đọc độ dài ở nền, tua tới vị trí dừng, đứng yên. Tua hỏng thì giữ khung đầu, không
    /// chặn luồng chính.
    @MainActor
    private func seekPaused(
        _ playbackID: UUID, playerID: ObjectIdentifier, url: URL, pausedAt: Double, loop: Bool
    ) {
        Task { @MainActor [weak self] in
            let seconds = await Self.duration(of: url)
            guard let self else { return }
            let player = entries.withLockUnchecked { entries -> AVQueuePlayer? in
                guard let entry = entries[playbackID], let live = entry.player, ObjectIdentifier(live) == playerID,
                    entry.appliedPause
                else { return nil }
                return live
            }
            guard let player else { return }
            let target = Self.seekPosition(pausedAt: pausedAt, duration: seconds, loop: loop)
            let time = CMTime(seconds: target, preferredTimescale: 600)
            let logger = logger
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { finished in
                if !finished {
                    logger.notice("Không tua được video đang dừng tới \(target, privacy: .public) giây")
                }
            }
        }
    }

    /// Độ dài clip (giây); đọc không được thì `nil`.
    private static func duration(of url: URL) async -> Double? {
        guard let time = try? await AVURLAsset(url: url).load(.duration) else { return nil }
        let seconds = CMTimeGetSeconds(time)
        return seconds.isFinite ? seconds : nil
    }

    /// Cỡ hiển thị của track hình đầu tiên (đã xoay theo `preferredTransform`).
    private static func naturalSize(of url: URL) async -> CGSize? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
            let loaded = try? await track.load(.naturalSize, .preferredTransform)
        else { return nil }
        let rect = CGRect(origin: .zero, size: loaded.0).applying(loaded.1)
        return CGSize(width: abs(rect.width), height: abs(rect.height))
    }

    /// Track hình đầu tiên có hàm truyền HLG (BT.2100). Đọc hỏng hay không có track hình: coi là không HLG, vẽ y nguyên.
    static func isHLG(_ url: URL) async -> Bool {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
            let descriptions = try? await track.load(.formatDescriptions)
        else { return false }
        return descriptions.contains { isHLG($0) }
    }

    static func isHLG(_ description: CMFormatDescription) -> Bool {
        let transfer = CMFormatDescriptionGetExtension(
            description, extensionKey: kCMFormatDescriptionExtension_TransferFunction)
        return (transfer as? String) == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String)
    }

    /// Bỏ player cũ (giữ khung cuối ở các bên dùng) rồi tạo player mới theo cài đặt hiện tại của video.
    @MainActor
    private func rebuildPlayer(_ playbackID: UUID) {
        guard let entry = entries.withLockUnchecked({ $0[playbackID] }) else { return }
        let (observations, looper, player) = entries.withLockUnchecked { _ in
            let old = (entry.observations, entry.looper, entry.player)
            entry.observations = []
            entry.looper = nil
            entry.player = nil
            return old
        }
        Self.tearDown(observations: observations, looper: looper, player: player)
        createPlayer(playbackID)
    }

    @MainActor
    private static func tearDown(
        observations: [NSKeyValueObservation],
        looper: AVPlayerLooper?,
        player: AVQueuePlayer?
    ) {
        for observation in observations {
            observation.invalidate()
        }
        looper?.disableLooping()
        player?.pause()
        player?.removeAllItems()
    }

    /// Gắn output cho mọi item đang trong hàng đợi của player, báo item đang phát cho từng bên dùng, đặt tiếng.
    @MainActor
    private func refresh(_ playbackID: UUID) {
        typealias Snapshot = (Entry, AVQueuePlayer, [PoolTap], CFTimeInterval?, CGSize?)
        let snapshot: Snapshot? = entries.withLockUnchecked { entries in
            guard let entry = entries[playbackID], let player = entry.player else { return nil }
            // Bản xem trước dùng chung một nguồn khung: mỗi nguồn chỉ đồng bộ một lần.
            var seen: Set<ObjectIdentifier> = []
            let taps = entry.taps.values.filter { seen.insert(ObjectIdentifier($0)).inserted }
            return (entry, player, taps, entry.roleLastUse[.program], entry.naturalSize)
        }
        guard let snapshot else { return }
        let (entry, player, taps, _, naturalSize) = snapshot
        let silenced = audioSilenced.withLockUnchecked { $0 }
        let mute = entries.withLockUnchecked { _ in Self.mute(entry, silenced: silenced, now: CACurrentMediaTime()) }
        if player.isMuted != mute { player.isMuted = mute }
        // Tạm dừng, chạy tiếp (T1.22): chỉ khi đổi, để không gọi `play()` lên clip đã hết.
        let pauseChange = entries.withLockUnchecked { _ -> Bool? in
            let wanted = entry.video.pausedAt != nil
            guard wanted != entry.appliedPause else { return nil }
            entry.appliedPause = wanted
            return wanted
        }
        if let pauseChange {
            if pauseChange {
                player.pause()
            } else {
                player.play()
            }
        }
        // Tua (T1.24): chỉ khi có lần tua mới, như tạm dừng chỉ khi đổi. Đang dừng thì đứng đúng ở `pausedAt`.
        let seekWanted = entries.withLockUnchecked { _ -> (VideoSeek, Bool)? in
            let video = entry.video
            guard let seek = video.seek, seek.id != entry.appliedSeekID else { return nil }
            entry.appliedSeekID = seek.id
            guard let pausedAt = video.pausedAt else { return (seek, false) }
            return (VideoSeek(id: seek.id, offset: pausedAt, at: seek.at), true)
        }
        if let (seek, paused) = seekWanted {
            performSeek(playbackID, player: player, seek: seek, paused: paused)
        }
        let items = player.items()
        let stopped = entries.withLockUnchecked { _ -> Bool in
            if entry.knownItems.count > 16 { entry.knownItems.removeAll() }
            entry.knownItems.formUnion(items.map(ObjectIdentifier.init))
            return entry.ended || entry.appliedPause
        }
        var reattached = false
        for tap in taps {
            if tap.sync(items: items, current: player.currentItem, naturalSize: naturalSize) { reattached = true }
        }
        // Player đứng yên (đã hết hoặc tạm dừng) không giải mã khung mới cho output vừa gắn: bên dùng gắn vào sau
        // (Cửa sổ phát mở muộn, màn cắm lại, đổi cỡ giải mã) sẽ chờ mãi. Tua tại chỗ để giải mã lại khung đang đứng.
        // Đổi cỡ giải mã khi đang tạm dừng (phóng video lên toàn màn) cũng vậy: bên dùng còn khung cũ cỡ nhỏ nên vẫn
        // "có khung", nhưng phải giải mã lại ở cỡ mới, không thì nhoè tới khi phát tiếp (dò lỗi 25/12, M17).
        if stopped, reattached || taps.contains(where: { !$0.hasFrame }), let item = player.currentItem {
            Self.redisplay(player, item: item)
        }
    }

    /// Tua tại chỗ (không sai số) để player đang đứng giải mã lại khung hiện tại cho các output mới gắn. Đứng ở đúng
    /// điểm kết thúc thì lùi nửa khung, vì tua tới đúng cuối có thể không cho khung nào.
    @MainActor
    private static func redisplay(_ player: AVQueuePlayer, item: AVPlayerItem) {
        var time = item.currentTime()
        let duration = item.duration
        if duration.isNumeric, CMTimeCompare(time, duration) >= 0 {
            time = CMTimeSubtract(duration, CMTime(value: 1, timescale: 60))
        }
        guard time.isNumeric else { return }
        player.seek(to: CMTimeMaximum(time, .zero), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    // MARK: - Tua (T1.24)

    /// Tua player tại chỗ, không nạp lại tệp, không chờ trên luồng chính. Lần tua mới huỷ lần đang chờ (chỉ lần cuối được
    /// áp). Tiếng hạ về 0 trong lúc tua rồi lên lại; hình giữ khung cũ tới khi có khung mới (output không bị xoá). Quá
    /// `seekTimeout` thì bỏ: clip chạy tiếp chỗ cũ, cảnh báo nhẹ ở màn điều khiển. Clip đã hết thì sống lại (đứng ở điểm
    /// tua theo trạng thái dừng của lõi) và được báo hết lần nữa khi chạy tới cuối.
    @MainActor
    private func performSeek(_ playbackID: UUID, player: AVQueuePlayer, seek: VideoSeek, paused: Bool) {
        guard let item = player.currentItem else {
            logger.notice("Tua video: player không còn item, bỏ qua")
            return
        }
        let token = UUID()
        let info = entries.withLockUnchecked { entries -> (Double?, Bool, MediaID, Bool)? in
            guard let entry = entries[playbackID], !entry.failed else { return nil }
            entry.seekToken = token
            entry.ended = false
            entry.reportedEnd = false
            return (entry.duration, entry.video.loop, entry.video.media.id, entry.audioFade == nil)
        }
        guard let (duration, loop, media, mayDuck) = info else { return }
        let itemSeconds = CMTimeGetSeconds(item.duration)
        let known = duration ?? (itemSeconds.isFinite && itemSeconds > 0 ? itemSeconds : nil)
        let target = Self.seekTarget(seek.position(at: Date(), paused: paused), duration: known, loop: loop)
        let time = CMTime(seconds: target, preferredTimescale: 600)
        // Đang dừng: đúng khung (chuẩn bị điểm bắt đầu). Đang chạy: cho lệch 0,1 s để tua nhanh, ít giật.
        let tolerance = paused ? CMTime.zero : CMTime(value: 1, timescale: 10)
        let ducked = mayDuck && !player.isMuted
        if ducked { player.volume = 0 }
        item.cancelPendingSeeks()
        let logger = logger
        player.seek(to: time, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] finished in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.seekDidFinish(playbackID, token: token, finished: finished, ducked: ducked, player: player)
                }
            }
        }
        logger.info("Tua video tới \(target, privacy: .public) giây")
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.seekTimeout) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let late = self.entries.withLockUnchecked { entries -> Bool in
                    guard let entry = entries[playbackID], entry.seekToken == token else { return false }
                    entry.seekToken = nil
                    return true
                }
                guard late else { return }
                player.currentItem?.cancelPendingSeeks()
                if ducked { Self.rampVolumeUp(player) }
                self.health?.report(.videoFailed(media), message: UIText.t("Chưa tua được clip, clip vẫn chạy tiếp"))
            }
        }
    }

    @MainActor
    private func seekDidFinish(_ playbackID: UUID, token: UUID, finished: Bool, ducked: Bool, player: AVQueuePlayer) {
        let current = entries.withLockUnchecked { entries -> MediaID? in
            guard let entry = entries[playbackID], entry.seekToken == token else { return nil }
            entry.seekToken = nil
            return entry.video.media.id
        }
        // Lần tua khác đã thay (hoặc đã quá hạn): lần đó tự lo tiếng và cảnh báo.
        guard let media = current else { return }
        if ducked { Self.rampVolumeUp(player) }
        if !finished {
            health?.report(.videoFailed(media), message: UIText.t("Chưa tua được clip, clip vẫn chạy tiếp"))
        }
    }

    /// Tiếng lên lại trong 150 ms sau khi tua (5 bước, trên luồng chính, không chặn).
    @MainActor
    private static func rampVolumeUp(_ player: AVQueuePlayer) {
        Task { @MainActor in
            for step in 1...5 {
                player.volume = Float(step) / 5
                try? await Task.sleep(for: .milliseconds(30))
            }
            player.volume = 1
        }
    }

    // MARK: - Khớp vị trí trên máy con (TM.7)

    /// Player đang chạy được khớp (không hỏng, chưa hết, không dừng, không mở muộn); `nil` khi không có.
    private func syncablePlayer(_ playbackID: UUID) -> (Entry, AVQueuePlayer)? {
        entries.withLockUnchecked { entries in
            guard let entry = entries[playbackID], let player = entry.player, !entry.failed, !entry.ended,
                !entry.appliedPause, !entry.lateOpen
            else { return nil }
            return (entry, player)
        }
    }

    /// Vị trí, tốc độ của mọi player đang chạy. Chỉ đọc, gọi trên luồng chính ngoài vòng vẽ (máy con mỗi 250 ms, máy
    /// chủ mỗi giây cho sự kiện `videoClock`); không đổi gì của player.
    @MainActor
    func playbackStates() -> [VideoPlaybackState] {
        let live: [(UUID, AVQueuePlayer, Double?, Bool, Bool)] = entries.withLockUnchecked { entries in
            entries.compactMap { id, entry in
                guard let player = entry.player, !entry.failed, !entry.ended, !entry.appliedPause, !entry.lateOpen
                else { return nil }
                return (id, player, entry.duration, entry.seekToken != nil, entry.video.loop)
            }
        }
        return live.compactMap { id, player, duration, seeking, loop in
            guard let item = player.currentItem else { return nil }
            let position = CMTimeGetSeconds(item.currentTime())
            guard position.isFinite else { return nil }
            let itemSeconds = CMTimeGetSeconds(item.duration)
            let known = duration ?? (itemSeconds.isFinite && itemSeconds > 0 ? itemSeconds : nil)
            return VideoPlaybackState(
                playbackID: id, position: max(position, 0), duration: known, rate: Double(player.rate),
                seeking: seeking, loop: loop)
        }
    }

    /// Đặt tốc độ phát của một video đang chạy (máy con chỉnh nhẹ trong ±5%). Không đụng player đang đứng, đang tua,
    /// đã hết hay hỏng. Trả `false` khi không áp.
    @MainActor
    @discardableResult
    func setSyncRate(_ rate: Double, for playbackID: UUID) -> Bool {
        guard rate.isFinite, rate >= 0.5, rate <= 2, let (entry, player) = syncablePlayer(playbackID) else {
            return false
        }
        let seeking = entries.withLockUnchecked { _ in entry.seekToken != nil }
        guard !seeking, player.rate > 0 else { return false }
        let value = Float(rate)
        if abs(player.rate - value) > 0.0005 {
            player.rate = value
        }
        return true
    }

    /// Tua một video đang chạy tới `position` (máy con lệch quá xa). Không chờ trên luồng chính; tốc độ về 1. Lần tua
    /// chưa xong sau ``seekTimeout`` giây thì thôi chờ (clip chạy tiếp chỗ cũ). Trả `false` khi không áp.
    @MainActor
    @discardableResult
    func syncSeek(_ playbackID: UUID, to position: Double) -> Bool {
        guard position.isFinite, position >= 0, let (entry, player) = syncablePlayer(playbackID),
            let item = player.currentItem, player.rate > 0
        else {
            return false
        }
        let token = UUID()
        let started = entries.withLockUnchecked { _ -> Bool in
            guard entry.seekToken == nil else { return false }
            entry.seekToken = token
            return true
        }
        guard started else { return false }
        let target = Self.seekTarget(position, duration: entry.duration, loop: entry.video.loop)
        player.rate = 1
        item.cancelPendingSeeks()
        let clear: @Sendable () -> Void = { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.entries.withLockUnchecked { entries in
                        if let current = entries[playbackID], current.seekToken == token {
                            current.seekToken = nil
                        }
                    }
                }
            }
        }
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero
        ) { _ in clear() }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.seekTimeout) { clear() }
        logger.info("Khớp máy con: tua video tới \(target, privacy: .public) giây")
        return true
    }

    // MARK: - Phát hết (T1.19)

    /// Đăng ký thông báo hết, hỏng giữa chừng của mọi `AVPlayerItem` (một lần cho cả bể); lọc theo `knownItems`.
    @MainActor
    private func observeItemsIfNeeded() {
        guard itemObservers.isEmpty else { return }
        let center = NotificationCenter.default
        let ended = center.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let item = note.object as? AVPlayerItem else { return }
            let id = ObjectIdentifier(item)
            MainActor.assumeIsolated { self?.itemDidEnd(id) }
        }
        let failed = center.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let item = note.object as? AVPlayerItem else { return }
            let id = ObjectIdentifier(item)
            MainActor.assumeIsolated { self?.itemDidFail(id) }
        }
        itemObservers = [ended, failed]
    }

    /// `playbackID` có player hiện tại từng giữ item này.
    private func owner(of item: ObjectIdentifier) -> UUID? {
        entries.withLockUnchecked { entries in
            entries.first { $0.value.player != nil && $0.value.knownItems.contains(item) }?.key
        }
    }

    @MainActor
    private func itemDidFail(_ item: ObjectIdentifier) {
        guard let playbackID = owner(of: item) else { return }
        markFailed(playbackID, reason: UIText.t("Video dừng giữa chừng vì lỗi đọc tệp"))
    }

    /// Một item của player chạy tới cuối.
    ///
    /// - Video đang lặp có looper: một vòng xong, không làm gì.
    /// - Video vừa đổi sang lặp khi player chưa có looper: dựng looper, phát lại từ đầu (không báo hết).
    /// - Còn lại: player đứng ở khung cuối, báo hết một lần.
    @MainActor
    private func itemDidEnd(_ item: ObjectIdentifier) {
        guard let playbackID = owner(of: item) else { return }
        enum Next {
            case nothing
            case rebuild
            case hold(report: Bool)
        }
        let next: Next = entries.withLockUnchecked { entries in
            guard let entry = entries[playbackID], !entry.failed else { return .nothing }
            if entry.video.loop { return entry.looper == nil ? .rebuild : .nothing }
            entry.ended = true
            let report = !entry.reportedEnd
            entry.reportedEnd = true
            return .hold(report: report)
        }
        switch next {
        case .nothing:
            return
        case .rebuild:
            rebuildPlayer(playbackID)
        case .hold(let report):
            holdLastFrame(playbackID)
            if report {
                pendingJoin.withLock { $0 = CACurrentMediaTime() }
                reportEnd(playbackID, failed: false)
            }
        }
    }

    /// Giữ khung cuối sau khi hết: player của looper đã tắt lặp có thể không còn item nào (hàng đợi trống), thì nạp lại
    /// tệp, đứng ở cuối, để bên dùng gắn vào sau vẫn có khung. Các bên dùng sẵn có giữ khung cuối của mình.
    @MainActor
    private func holdLastFrame(_ playbackID: UUID) {
        let snapshot = entries.withLockUnchecked { entries -> (AVQueuePlayer, MediaID)? in
            guard let entry = entries[playbackID], let player = entry.player else { return nil }
            return (player, entry.video.media.id)
        }
        guard let (player, media) = snapshot else { return }
        player.pause()
        if player.currentItem == nil, let url = mediaLocator.url(for: media) {
            let item = AVPlayerItem(url: url)
            player.actionAtItemEnd = .pause
            player.insert(item, after: nil)
            let id = ObjectIdentifier(item)
            entries.withLockUnchecked { $0[playbackID]?.knownItems.insert(id) }
            let playerID = ObjectIdentifier(player)
            Task { @MainActor [weak self] in
                // Đọc độ dài ở nền rồi đứng ở khung cuối; đọc không được thì đứng ở khung đầu, không chặn luồng chính.
                guard let seconds = await Self.duration(of: url), let self else { return }
                let current = entries.withLockUnchecked { entries -> Bool in
                    guard let live = entries[playbackID]?.player else { return false }
                    return ObjectIdentifier(live) == playerID
                }
                guard current else { return }
                let end = CMTime(seconds: max(0, seconds - 1.0 / 60), preferredTimescale: 600)
                player.seek(to: end, toleranceBefore: .zero, toleranceAfter: .zero) { _ in }
            }
        }
        refresh(playbackID)
    }

    /// Tắt lặp mà không khởi động lại: vòng đang chạy chạy hết rồi `itemDidEnd` báo hết.
    @MainActor
    private func stopLooping(_ playbackID: UUID) {
        let looper = entries.withLockUnchecked { entries -> AVPlayerLooper? in
            guard let entry = entries[playbackID], entry.player != nil else { return nil }
            return entry.looper
        }
        guard let looper else {
            // Chưa có player (đang mở) hoặc chưa từng lặp: lần dựng sau theo `video.loop` mới.
            return
        }
        looper.disableLooping()
    }

    @MainActor
    private func reportEnd(_ playbackID: UUID, failed: Bool) {
        guard let handler = endHandler.withLockUnchecked({ $0 }) else { return }
        handler(playbackID, failed)
    }

    /// Hẹn lần kiểm mở kế tiếp: sau `openTimeout`, không vượt `hardOpenTimeout` tính từ lúc dựng player.
    @MainActor
    private func scheduleOpenCheck(_ playbackID: UUID, playerID: ObjectIdentifier, elapsed: TimeInterval) {
        let step = min(openTimeout, hardOpenTimeout - elapsed)
        guard step > 0.001 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + step) { [weak self] in
            MainActor.assumeIsolated { self?.checkOpened(playbackID, playerID: playerID, elapsed: elapsed + step) }
        }
    }

    /// Kiểm player còn là player của mục, chưa hỏng hẳn, đã cho khung chưa (so với `openBaseline`).
    ///
    /// - Đã có khung: xong (mở muộn thì lên lại).
    /// - Chưa, đã quá `hardOpenTimeout`: bỏ player, hỏng hẳn.
    /// - Chưa, item đã `readyToPlay`: tệp đọc được, máy chỉ đang chậm; chờ thêm một `openTimeout` không báo.
    /// - Chưa, item chưa đọc được (hoặc đọc được mà vẫn chưa có khung sau hai lần `openTimeout`): báo hỏng một lần
    ///   (phần tử không vẽ), giữ player, chờ tiếp tới `hardOpenTimeout`.
    @MainActor
    private func checkOpened(_ playbackID: UUID, playerID: ObjectIdentifier, elapsed: TimeInterval) {
        enum Verdict {
            case done
            case waiting(AVQueuePlayer, alreadyLate: Bool)
            case expired([NSKeyValueObservation], AVPlayerLooper?, AVQueuePlayer)
        }
        let verdict: Verdict = entries.withLockUnchecked { entries in
            guard let entry = entries[playbackID], let live = entry.player, ObjectIdentifier(live) == playerID,
                !entry.failed
            else { return .done }
            let opened = entry.taps.contains { consumer, tap in
                tap.frameCount > entry.openBaseline[consumer, default: 0]
            }
            if opened {
                entry.lateOpen = false
                return .done
            }
            guard elapsed >= hardOpenTimeout - 0.001 else { return .waiting(live, alreadyLate: entry.lateOpen) }
            let old = (entry.observations, entry.looper)
            entry.observations = []
            entry.looper = nil
            entry.player = nil
            entry.lateOpen = false
            return .expired(old.0, old.1, live)
        }
        switch verdict {
        case .done:
            return
        case .expired(let observations, let looper, let player):
            Self.tearDown(observations: observations, looper: looper, player: player)
            markFailed(
                playbackID, reason: UIText.s("Không mở được video trong %@ giây", "\(Int(hardOpenTimeout.rounded()))"))
        case .waiting(let player, let alreadyLate):
            let readable = player.currentItem?.status == .readyToPlay
            if !alreadyLate, !readable || elapsed >= 2 * openTimeout - 0.001 {
                let isLate = entries.withLockUnchecked { entries -> Bool in
                    // Đang thử lại sau hỏng giữa chừng: giữ khung cuối, không bỏ phần tử.
                    guard let entry = entries[playbackID], !entry.failed, entry.midwayFailures == 0 else {
                        return false
                    }
                    entry.lateOpen = true
                    return true
                }
                if isLate, let video = entries.withLockUnchecked({ $0[playbackID]?.video }) {
                    let reason = UIText.s(
                        "Chưa mở được video sau %@ giây, Hệ thống vẫn đang chờ", "\(Int(elapsed.rounded()))")
                    logger.warning("\(reason, privacy: .public): \(video.media.id.rawValue, privacy: .private)")
                    health?.report(.videoFailed(video.media.id), message: reason)
                }
            }
            scheduleOpenCheck(playbackID, playerID: playerID, elapsed: elapsed)
        }
    }

    /// Một lần hỏng của `playbackID`.
    ///
    /// - Player chưa từng cho khung (tệp thiếu, rác, mở quá hạn): hỏng hẳn như cũ, phần tử không vẽ.
    /// - Đã cho khung rồi mới lỗi, hoặc đang trong chuỗi thử lại (TR.6 PR 2): giữ khung cuối ở mọi bên dùng, thử lại
    ///   theo `retrySchedule` từ chỗ hỏng; hết lượt thì đứng ở khung cuối và báo hết (hỏng) một lần.
    @MainActor
    private func markFailed(_ playbackID: UUID, reason: String, deviceMissing: Bool = false) {
        enum Outcome {
            case ignore
            case failed(MediaID, report: Bool)
            case retry(MediaID, attempt: Int, delay: Double)
            case gaveUp(MediaID, report: Bool)
        }
        let position: Double? = entries.withLockUnchecked { $0[playbackID]?.player }.flatMap { player in
            guard let time = player.currentItem?.currentTime(), time.isNumeric else { return nil }
            let seconds = CMTimeGetSeconds(time)
            return seconds.isFinite && seconds > 0 ? seconds : nil
        }
        let retrySchedule = retrySchedule
        let outcome: Outcome = entries.withLockUnchecked { entries in
            guard let entry = entries[playbackID], !entry.failed, !entry.retryPending else { return .ignore }
            let media = entry.video.media.id
            let played =
                entry.player != nil
                && entry.taps.contains { consumer, tap in tap.frameCount > entry.openBaseline[consumer, default: 0] }
            guard played || entry.midwayFailures > 0 || deviceMissing else {
                entry.failed = true
                let report = !entry.reportedEnd
                entry.reportedEnd = true
                return .failed(media, report: report)
            }
            // Đã hết lượt và đang đứng ở khung cuối: lỗi báo thêm của player đã chết không tính nữa.
            if entry.midwayFailures > retrySchedule.delays.count { return .ignore }
            entry.midwayFailures += 1
            entry.lateOpen = false
            if let position { entry.resumeAt = position }
            if let delay = retrySchedule.delay(afterFailure: entry.midwayFailures) {
                entry.retryPending = true
                return .retry(media, attempt: entry.midwayFailures, delay: delay)
            }
            // Hết lượt: không đánh dấu `failed`, để các bên dùng vẫn giữ khung cuối.
            let report = !entry.reportedEnd
            entry.reportedEnd = true
            return .gaveUp(media, report: report)
        }
        switch outcome {
        case .ignore:
            return
        case .failed(let media, let report):
            logger.warning("\(reason, privacy: .public): \(media.rawValue, privacy: .private)")
            health?.report(.videoFailed(media), message: reason)
            if report { reportEnd(playbackID, failed: true) }
        case .retry(let media, let attempt, let delay):
            let total = retrySchedule.delays.count
            let message = UIText.s(
                "%@; giữ khung cuối, thử lại lần %@/%@ sau %@ giây", "\(reason)", "\(attempt)", "\(total)",
                "\(Int(delay))")
            logger.warning("\(message, privacy: .public): \(media.rawValue, privacy: .private)")
            health?.report(.videoFailed(media), message: message)
            entries.withLockUnchecked { $0[playbackID]?.player }?.pause()
            // Hẹn giờ bằng GCD trên luồng chính; mục đã bị dọn (thôi chiếu) thì thôi.
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated { self?.retry(playbackID) }
            }
        case .gaveUp(let media, let report):
            let message = UIText.s(
                "%@; đã thử lại %@ lần, giữ khung cuối", "\(reason)", "\(retrySchedule.delays.count)")
            logger.warning("\(message, privacy: .public): \(media.rawValue, privacy: .private)")
            health?.report(.videoFailed(media), message: message)
            entries.withLockUnchecked { $0[playbackID]?.player }?.pause()
            if report { reportEnd(playbackID, failed: true) }
        }
    }

    /// Tới lượt thử lại sau hỏng giữa chừng: dựng lại player (các bên dùng giữ khung cuối tới khi có khung mới).
    @MainActor
    private func retry(_ playbackID: UUID) {
        let due = entries.withLockUnchecked { entries -> Bool in
            guard let entry = entries[playbackID], entry.retryPending, !entry.failed else { return false }
            entry.retryPending = false
            return true
        }
        guard due else { return }
        logger.info("Thử lại video hỏng giữa chừng")
        rebuildPlayer(playbackID)
    }

    // MARK: - Tiếng mờ dần khi rời màn

    /// Tắt tiếng hay không cho `entry` (gọi dưới khoá `entries`).
    private static func mute(_ entry: Entry, silenced: Bool, now: CFTimeInterval) -> Bool {
        shouldMute(
            entry.video, programLastUse: entry.roleLastUse[.program], fading: entry.audioFade != nil,
            released: entry.audioReleased, silenced: silenced, now: now)
    }

    /// Cảnh mới của vai chính có các video `present`, chuyển bằng `transition`. Video đang có tiếng mà không còn trong
    /// cảnh thì tiếng mờ dần rồi tắt; video quay lại cảnh thì tiếng về như cũ.
    @MainActor
    func programSceneDidChange(present: Set<UUID>, transition: TransitionSpec) {
        let now = CACurrentMediaTime()
        let duration = VideoAudioFade.duration(for: transition)
        let silenced = audioSilenced.withLockUnchecked { $0 }
        var restore: [(AVQueuePlayer, Bool)] = []
        var start: [(AVQueuePlayer, Entry)] = []
        entries.withLockUnchecked { entries in
            for (playbackID, entry) in entries {
                if present.contains(playbackID) {
                    guard entry.audioFade != nil || entry.audioReleased else { continue }
                    entry.audioFade = nil
                    entry.audioReleased = false
                    // Video quay lại cảnh chính thì vai chính sắp vẽ nó: tính như vừa lấy khung. Trước đây lúc mờ không
                    // ai lấy khung quá `programGrace` thì tiếng về rồi bị tắt lại tới lượt dọn kế (tới 1 giây im), và
                    // test quay lại cảnh trượt khi máy tải (CI-61).
                    if entry.roleLastUse[.program] != nil { entry.roleLastUse[.program] = now }
                    if let player = entry.player {
                        restore.append((player, Self.mute(entry, silenced: silenced, now: now)))
                    }
                } else if entry.audioFade == nil, !entry.audioReleased {
                    if let player = entry.player, !player.isMuted, !silenced {
                        start.append((player, entry))
                    } else {
                        // Đang tắt tiếng sẵn (bản xem trước, tắt tiếng, chưa mở xong): giữ tắt tới khi quay lại cảnh.
                        entry.audioReleased = true
                    }
                }
            }
        }
        for (player, mute) in restore {
            player.volume = 1
            if player.isMuted != mute { player.isMuted = mute }
        }
        guard !start.isEmpty else { return }
        entries.withLockUnchecked { _ in
            for (player, entry) in start {
                entry.audioFade = (now, duration, player.volume)
            }
        }
        startFading()
    }

    @MainActor
    private func startFading() {
        guard fadeTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stepFades() }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    /// Một bước của đồng hồ mờ: hạ âm lượng các player đang mờ; mờ xong thì tắt tiếng, trả âm lượng về 1.
    @MainActor
    func stepFades(now: CFTimeInterval = CACurrentMediaTime()) {
        let steps: [(AVQueuePlayer, Float, Bool)] = entries.withLockUnchecked { entries in
            entries.values.compactMap { entry -> (AVQueuePlayer, Float, Bool)? in
                guard let fade = entry.audioFade else { return nil }
                let elapsed = now - fade.start
                let done = elapsed >= fade.duration
                if done {
                    entry.audioFade = nil
                    entry.audioReleased = true
                }
                guard let player = entry.player else { return nil }
                return (player, fade.from * VideoAudioFade.gain(elapsed: elapsed, duration: fade.duration), done)
            }
        }
        for (player, volume, done) in steps {
            if done {
                player.isMuted = true
                player.volume = 1
            } else {
                player.volume = volume
            }
        }
        let fading = entries.withLockUnchecked { entries in entries.values.contains { $0.audioFade != nil } }
        if !fading {
            fadeTimer?.invalidate()
            fadeTimer = nil
        }
    }

    /// Tiếng của video `playbackID` đang mờ dần (cho test).
    func isFadingAudio(_ playbackID: UUID) -> Bool {
        entries.withLockUnchecked { $0[playbackID]?.audioFade != nil }
    }

    /// Player của video `playbackID` đang có tiếng (cho test); `nil` khi chưa có player.
    @MainActor
    func isAudible(_ playbackID: UUID) -> Bool? {
        guard let player = entries.withLockUnchecked({ $0[playbackID]?.player }) else { return nil }
        return !player.isMuted
    }

    @MainActor
    private func startSweeping() {
        guard sweepTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sweep() }
        }
        RunLoop.main.add(timer, forMode: .common)
        sweepTimer = timer
    }

    /// Bỏ các player không còn ai lấy khung trong `idleTimeout` giây.
    @MainActor
    func sweep(now: CFTimeInterval = CACurrentMediaTime()) {
        let stale: [Entry] = entries.withLockUnchecked { entries in
            // Player đang mờ tiếng được giữ tới khi mờ xong, dù không còn ai lấy khung.
            let stale = entries.values.filter { now - $0.lastUse > Self.idleTimeout && $0.audioFade == nil }
            for entry in stale {
                entries[entry.video.playbackID] = nil
            }
            return stale
        }
        for entry in stale {
            let (observations, looper, player) = entries.withLockUnchecked { _ in
                (entry.observations, entry.looper, entry.player)
            }
            Self.tearDown(observations: observations, looper: looper, player: player)
        }
        let silenced = audioSilenced.withLockUnchecked { $0 }
        let live: [(AVQueuePlayer, Bool)] = entries.withLockUnchecked { entries in
            entries.values.compactMap { entry -> (AVQueuePlayer, Bool)? in
                guard let player = entry.player else { return nil }
                return (player, Self.mute(entry, silenced: silenced, now: now))
            }
        }
        for (player, mute) in live where player.isMuted != mute {
            player.isMuted = mute
        }
        if entries.withLockUnchecked({ $0.isEmpty }) {
            sweepTimer?.invalidate()
            sweepTimer = nil
        }
    }

    /// Dừng mọi player (khi tắt lõi dựng hình).
    @MainActor
    func invalidate() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        entries.withLockUnchecked { entries in
            for entry in entries.values { entry.audioFade = nil }
        }
        sweep(now: .infinity)
        for observer in itemObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        itemObservers = []
    }
}

/// Nguồn khung của một bên dùng cho một player: một `AVPlayerItemVideoOutput` trên mỗi item trong hàng đợi.
/// `sync` gọi trên luồng chính; `frame` gọi trên luồng vẽ của bên dùng. Các bản xem trước dùng chung một nguồn, nên
/// `frame` có thể được gọi từ vài luồng vẽ: lần lấy khung nằm dưới khoá riêng (vài micro giây, chỉ các bản xem trước
/// 15 khung/giây tranh nhau; đầu ra thật có nguồn riêng nên không bao giờ chờ).
final class PoolTap: @unchecked Sendable {
    private struct Attached {
        let item: AVPlayerItem
        let output: AVPlayerItemVideoOutput
    }

    private struct State {
        var outputs: [ObjectIdentifier: Attached] = [:]
        var current: ObjectIdentifier?
        var hasFrame = false
        /// Số khung đã nhận (tăng dần, không đặt lại): để biết player mới đã cho khung chưa.
        var frameCount = 0
        /// Khung vẽ (điểm ảnh) và cách đặt mà bên dùng cần; luồng vẽ ghi, luồng chính đọc.
        var wanted: (frame: CGSize, fit: ContentFit)?
        /// Lúc gần nhất có bên dùng xin đúng `wanted`.
        var wantedAt: CFTimeInterval = 0
        /// Cỡ giải mã của các output đang gắn (`nil`: cỡ gốc).
        var decodeSize: CGSize?
    }

    private let textureCache: CVMetalTextureCache
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    /// Khung gần nhất; đọc ghi dưới khoá này cùng lần lấy khung từ output.
    private let last = OSAllocatedUnfairLock<CVMetalTexture?>(uncheckedState: nil)
    /// Ảnh gốc của khung gần nhất và số thứ tự của nó, cho hình nhỏ dòng lớp đọc lại (``latestBuffer()``): giữ thêm một
    /// tham chiếu tới bộ đệm mà texture vốn đã giữ, không giải mã thêm, không lấy khung khỏi output.
    private let lastBuffer = OSAllocatedUnfairLock<(buffer: CVPixelBuffer, count: Int)?>(uncheckedState: nil)

    init(textureCache: CVMetalTextureCache) {
        self.textureCache = textureCache
    }

    /// Đã từng có khung nào chưa.
    var hasFrame: Bool { state.withLockUnchecked { $0.hasFrame } }

    /// Số khung đã nhận từ lúc tạo.
    var frameCount: Int { state.withLockUnchecked { $0.frameCount } }

    /// Ghi khung vẽ mà bên dùng cần. Trả `true` khi khác lần trước (cần tính lại cỡ giải mã).
    ///
    /// Một video ở nhiều vùng của cùng đầu ra (vùng nhỏ và nền phủ kín, TB.2): các vùng dùng chung một lần giải mã, ở
    /// cỡ của vùng lớn nhất. Cỡ nhỏ hơn chỉ được nhận khi cỡ lớn không còn ai xin quá ``shrinkDelay`` giây, để hai vùng
    /// không đổi cỡ giải mã qua lại mỗi khung.
    @discardableResult
    func want(frame: CGSize, fit: ContentFit, now: CFTimeInterval) -> Bool {
        state.withLockUnchecked { state in
            if let wanted = state.wanted {
                if wanted.frame == frame, wanted.fit == fit {
                    state.wantedAt = now
                    return false
                }
                let smaller = frame.width * frame.height < wanted.frame.width * wanted.frame.height
                if smaller, now - state.wantedAt < Self.shrinkDelay {
                    return false
                }
            }
            state.wanted = (frame, fit)
            state.wantedAt = now
            return true
        }
    }

    /// Giây chờ trước khi thu nhỏ cỡ giải mã theo vùng nhỏ hơn.
    static let shrinkDelay: CFTimeInterval = 1

    /// Gắn output cho các item mới, bỏ output của item đã rời hàng đợi, đổi cỡ giải mã khi cần.
    /// Trả `true` khi có output mới gắn vào item hiện tại (đổi cỡ giải mã, item mới): player đang đứng phải giải mã lại
    /// khung đang đứng cho output đó.
    @MainActor
    @discardableResult
    func sync(items: [AVPlayerItem], current: AVPlayerItem?, naturalSize: CGSize?) -> Bool {
        let (attached, wanted, previous) = state.withLockUnchecked { ($0.outputs, $0.wanted, $0.decodeSize) }
        var outputs = attached
        var applied = previous
        var size: CGSize?
        if let naturalSize, let wanted {
            size = VideoPlayerPool.decodeSize(video: naturalSize, frame: wanted.frame, fit: wanted.fit)
        }
        if size != applied {
            // Cỡ giải mã đổi: thay mọi output; khung cuối vẫn giữ tới khi có khung ở cỡ mới.
            for old in outputs.values {
                old.item.remove(old.output)
            }
            outputs.removeAll()
            applied = size
        }
        let live = Set(items.map(ObjectIdentifier.init))
        outputs = outputs.filter { live.contains($0.key) }
        let settings = VideoPlayerPool.outputSettings(size: size)
        var attachedCurrent = false
        for item in items where outputs[ObjectIdentifier(item)] == nil {
            if item === current { attachedCurrent = true }
            let output = AVPlayerItemVideoOutput(outputSettings: settings)
            output.suppressesPlayerRendering = true
            item.add(output)
            outputs[ObjectIdentifier(item)] = Attached(item: item, output: output)
        }
        let currentID = current.map(ObjectIdentifier.init)
        state.withLockUnchecked { state in
            state.outputs = outputs
            state.current = currentID
            state.decodeSize = applied
        }
        return attachedCurrent
    }

    func frame(forHostTime hostTime: CFTimeInterval) -> VideoFrame? {
        let output: AVPlayerItemVideoOutput? = state.withLockUnchecked { state in
            state.current.flatMap { state.outputs[$0]?.output }
        }
        let latest: CVMetalTexture? = last.withLockUnchecked { last in
            if let output {
                let itemTime = output.itemTime(forHostTime: hostTime)
                if output.hasNewPixelBuffer(forItemTime: itemTime),
                    let pixelBuffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil)
                {
                    var texture: CVMetalTexture?
                    let status = CVMetalTextureCacheCreateTextureFromImage(
                        kCFAllocatorDefault,
                        textureCache,
                        pixelBuffer,
                        nil,
                        .bgra8Unorm,
                        CVPixelBufferGetWidth(pixelBuffer),
                        CVPixelBufferGetHeight(pixelBuffer),
                        0,
                        &texture
                    )
                    if status == kCVReturnSuccess, let texture {
                        last = texture
                        let count = state.withLockUnchecked { state in
                            state.hasFrame = true
                            state.frameCount += 1
                            return state.frameCount
                        }
                        lastBuffer.withLockUnchecked { $0 = (pixelBuffer, count) }
                    }
                }
            }
            return last
        }
        // Tệp bị xoá hay item lỗi: giữ khung cuối, không bao giờ trả về khung trống. Bản xem trước lấy sau trong cùng
        // nhịp (khung đã được bản kia lấy) nhận đúng khung mới nhất này.
        guard let latest, let texture = CVMetalTextureGetTexture(latest) else { return nil }
        return VideoFrame(texture: texture, retain: latest)
    }

    /// Khung gần nhất mà các bên dùng đã lấy, kèm số thứ tự (tăng mỗi khung mới). Chỉ đọc lại, không bao giờ lấy khung
    /// mới từ output: số thứ tự đứng yên nghĩa là không bên nào đang vẽ video này (hoặc player đang dừng).
    func latestBuffer() -> (buffer: CVPixelBuffer, count: Int)? {
        lastBuffer.withLockUnchecked { $0 }
    }
}
