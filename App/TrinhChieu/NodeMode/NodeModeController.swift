import AppKit
import CoreModel
import Foundation
import NodeSync
import Observation
import RenderEngine
import ServiceManagement
import os

/// Chế độ máy con (TM.6): ứng dụng chỉ nhận cảnh từ Máy chủ và vẽ lên màn của máy này. Không mở thư viện, không chạy
/// remote web, Zoom, ghi hình hay bất kỳ dịch vụ nào của Máy chủ (`AppEnvironment.start()` không được gọi).
///
/// Giữ: lõi dựng hình riêng (`RenderEngine` với ``NodeMediaLocator``), `OutputRouter` riêng (vai theo `NodeAssignment`,
/// mỗi màn một đầu ra), Màn chắn (TR.3), ``NodeSession`` (giao thức), `NodeMediaSyncer` (chép media ở nền), màn ghép
/// và màn chờ (``NodeScreenCards``). Mất máy chủ thì đầu ra giữ khung cuối, chỉ cửa sổ máy con báo.
@MainActor @Observable final class NodeModeController {
    enum Stage: Equatable {
        case starting
        case running
        /// Không tạo được lõi dựng hình (máy không có GPU dùng được).
        case failed(String)
    }

    private(set) var stage: Stage = .starting
    private(set) var phase: NodeClientPhase = .searching
    private(set) var hasCredentials = false
    private(set) var masterName: String?
    private(set) var masterHost: String?
    private(set) var pairingCode: String?
    private(set) var assignment = NodeAssignment()
    private(set) var media = NodeMediaSyncStatus()
    private(set) var manifestCount: Int?
    private(set) var clock: ClockEstimate?
    private(set) var unreadableScenes = 0
    private(set) var lostSince: Date?
    private(set) var retryAt: Date?
    /// Đổi mỗi giây để giao diện đếm lại (thời hạn mã ghép, "thử lại sau").
    private(set) var now = Date()
    private(set) var launchAtLogin = false
    /// Lời báo khi bật tắt "Tự mở khi đăng nhập máy" không được.
    var launchAtLoginProblem: String?
    /// Màn đang có nội dung gì (theo UUID), cho cửa sổ máy con.
    private(set) var screens: [String: NodeScreenContent] = [:]
    /// Tuỳ chọn máy chủ đặt (TM.7): tiếng, "Khi máy chủ thoát". Chưa nhận thì mặc định (tắt tiếng, giữ hình).
    private(set) var options = NodeOptions()
    /// Số Nguồn vào máy chủ chuyển tiếp đang có hình trên máy này (TM.9), cho dòng "Đang nhận N nguồn hình".
    private(set) var receivingInputs = 0
    /// Ô "Nhập địa chỉ máy chủ…" (mẫu `node-pairing-manual`): địa chỉ đã lưu, đang thử, lỗi của lần Nối gần nhất.
    private(set) var manualAddress = ""
    private(set) var manualChecking = false
    private(set) var manualProblem: NodeManualAddress.Problem?
    /// "Camera của máy này" (TM.12, mẫu `node-window-camera-*`): công tắc đã lưu, quyền, camera thấy được, camera đang gửi.
    private(set) var shareCameras = false
    private(set) var cameraShare: NodeCameraShare = .off
    private(set) var localCameras: [NodeCameraUplink.LocalCamera] = []
    private(set) var sendingCameras: [NodeUplinkItem] = []

    let nodeName: String
    let outputs = OutputRouter()
    @ObservationIgnored let curtain = CurtainClient()
    @ObservationIgnored private(set) var engine: RenderEngine?
    /// Máy dự phòng (TM.11): chỉ chạy khi máy chính đánh dấu máy này.
    let standby: StandbyReplica
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let locator = NodeMediaLocator()
    @ObservationIgnored private let cards = NodeScreenCards()
    @ObservationIgnored private var session: NodeSession?
    @ObservationIgnored private var syncer: NodeMediaSyncer?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var mediaHTTP: NodeHTTP?
    @ObservationIgnored private var pendingManifest: MediaManifest?
    @ObservationIgnored private(set) var token: String?
    /// Mã máy chủ đã ghép và nhiệm kỳ cao nhất từng thấy của nó (TM.11), nạp cùng mã thiết bị.
    @ObservationIgnored private(set) var masterID: UUID?
    @ObservationIgnored private var savedTerm = 0
    /// TM.19: máy chủ đã ghép từng chứng minh giữ mã (lưu cạnh mã ở Keychain, đưa lại lúc mở).
    @ObservationIgnored private var secured = false
    /// TM.19: lý do máy chủ chưa xác minh được, hiện ở dòng tình trạng; xoá khi nối được máy chủ đã chứng minh.
    private(set) var unverified: NodeMasterUnverified?
    /// Máy này vừa thôi làm máy chính (``StandbyReturnMarker``): bỏ dấu sau lần nối đầu.
    @ObservationIgnored private var returnMarker: StandbyReturnMarker?
    /// Đang mở lại để nhận điều khiển: thoát mà giữ nguyên hình trên các màn.
    @ObservationIgnored private var isRelaunchingForTakeover = false
    /// Dấu tệp của từng media, để máy dự phòng chép trước tệp cảnh đang cần.
    @ObservationIgnored private var mediaTags: [MediaID: String] = [:]
    @ObservationIgnored private var pairingShownAt: Date?
    @ObservationIgnored private var outputAssignments: [OutputAssignment] = []
    @ObservationIgnored private var sentDisplays: [NodeDisplay]?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var statisticsTask: Task<Void, Never>?
    @ObservationIgnored private var screenObserver: (any NSObjectProtocol)?
    @ObservationIgnored private weak var controlWindow: NSWindow?
    @ObservationIgnored private var windowObservers: [any NSObjectProtocol] = []
    /// Màn đang hiện Ảnh thử (để biết màn cửa sổ máy con có bị phủ không).
    @ObservationIgnored private var testPatternOnScreens: Set<String> = []
    /// Mở lại cửa sổ máy con sau khi bạn đóng nó (`openWindow` của SwiftUI, gắn từ ``NodeModeRoot``).
    @ObservationIgnored var reopenControlWindow: (@MainActor () -> Void)?
    /// Bạn chọn "Về chế độ đầy đủ…" ở menu lúc cửa sổ máy con đang đóng: hỏi ngay khi cửa sổ hiện lại.
    @ObservationIgnored private var fullModeRequested = false
    @ObservationIgnored private let logger = Logger(.node, "NodeMode")
    /// Khớp vị trí video (TM.7): cảnh đang vẽ theo Đầu ra đích, sổ khớp, nhịp 250 ms.
    @ObservationIgnored private var drawn: [OutputTarget: RenderScene] = [:]
    @ObservationIgnored private var videoSync = VideoSyncBook()
    @ObservationIgnored private var videoSyncTask: Task<Void, Never>?
    @ObservationIgnored private var lastSyncLog: TimeInterval = 0
    /// Media của từng video đang vẽ, để cách ly tệp giải mã hỏng (TM.7); mỗi `playbackID` cách ly một lần.
    @ObservationIgnored private var playbackMedia: [UUID: MediaID] = [:]
    @ObservationIgnored private var quarantined: Set<UUID> = []
    @ObservationIgnored private var playbackEndsTask: Task<Void, Never>?
    /// Ảnh thử (TM.7).
    @ObservationIgnored private var testPattern = NodeTestPatternState()
    @ObservationIgnored private let testPatternWindows = NodeTestPatternWindows()
    /// Phụ đề lớp hiệu ứng (TM.10): cùng lớp `CaptionOverlay` của máy chủ, vẽ trên các màn vai Đầu ra chính và ô xem
    /// trước; gói đang vẽ và quy tắc tự mờ khi mất máy chủ.
    /// TM.8: một lớp phủ mỗi vai dựng hình (kênh riêng của Đầu ra chính vẽ phụ đề theo vùng của Cảnh riêng), gói đang
    /// giữ theo kênh.
    @ObservationIgnored private var captionOverlays: [OutputTarget: CaptionOverlay] = [:]
    @ObservationIgnored private var captions: [NodeChannel: NodeCaptions] = [:]
    /// Cảnh đầu ra riêng (TM.8): vai dựng hình của từng kênh (``NodeChannelRoles``; kênh riêng mượn vai trống của lõi
    /// dựng hình) và cảnh mới nhất theo kênh (đổi vai thì vẽ lại ngay ở vai mới).
    @ObservationIgnored private var channelRoles: [NodeChannel: OutputTarget] = [:]
    @ObservationIgnored private var channelScenes: [NodeChannel: RenderScene] = [:]
    @ObservationIgnored private var captionExpiry = NodeCaptionExpiry()
    /// Nguồn vào máy chủ chuyển tiếp (TM.9): ô Zoom, Sân khấu Zoom, camera.
    @ObservationIgnored private let inputReceiver: NodeInputReceiver
    /// Camera cắm ở máy này gửi về máy chủ (TM.12); khung tại chỗ vào cùng `InputFrameHub` với ``inputReceiver``.
    @ObservationIgnored private let cameraUplink: NodeCameraUplink
    /// Nhạc nền (TM.13): bộ phát lớp Âm thanh riêng của máy con (loa mặc định), bản máy chủ gửi, bản đang đưa cho bộ
    /// phát (mốc đã đổi sang giờ máy con), tệp nhạc hỏng đang chờ tải lại, hẹn so vị trí lần đầu, việc mờ dần khi máy
    /// chủ thoát.
    @ObservationIgnored private let audioPlayer = AudioLayerPlayer()
    @ObservationIgnored private var masterAudio: NodeAudio?
    @ObservationIgnored private var playingAudio: (master: NodeAudioState, local: AudioLayerState)?
    @ObservationIgnored private var brokenAudio: Set<MediaID> = []
    @ObservationIgnored private var audioCheckDue: TimeInterval?
    @ObservationIgnored private var audioFadeTask: Task<Void, Never>?
    /// Tiếng chương trình máy chủ thu từ bàn trộn (TM.15): chỉ chạy khi "Tiếng trên máy con" là `program`.
    @ObservationIgnored private let programAudio = NodeProgramAudioPlayer()
    /// Phòng phụ (TM.18): việc giữ máy thức, tiếng chương trình đang ra sao, số khung rớt, báo cáo gửi gần nhất.
    @ObservationIgnored private var awakeActivity: (any NSObjectProtocol)?
    /// Tình trạng tiếng của máy này cho mục "Tiếng của máy này"; `nil` khi máy chủ không đặt máy này nhận tiếng chương
    /// trình.
    private(set) var programAudioReport: NodeProgramAudioReport?
    /// "Phát ra" (TM.15): UID thiết bị phát; `nil` là loa mặc định của máy.
    private(set) var audioDeviceUID: String?
    private(set) var testingAudio = false
    private(set) var audioTestFailed = false
    @ObservationIgnored private var droppedFrames = 0
    @ObservationIgnored private var sentPresenting: NodePresentingReport?
    /// Trang chờ (TM.18) đang trên màn máy này; cửa sổ máy con nói theo giá trị này, không theo yêu cầu.
    private(set) var isHolding = false
    /// Đang phải hiện Trang chờ (lõi yêu cầu, có thể còn đang mở thử tệp); tệp riêng được yêu cầu, `nil` là ảnh cấp sẵn.
    @ObservationIgnored private var holdingRequested = false
    @ObservationIgnored private var holdingMedia: MediaID?
    @ObservationIgnored private var holdingPlaybackID: UUID?
    @ObservationIgnored private var holdingTask: Task<Void, Never>?
    /// Đường nối đang yếu (cùng cách chấm hạng với máy chủ), nguồn hình thấp nhất và độ trễ phát: khối tình trạng lớn.
    private(set) var isLinkWeak = false
    private(set) var receivingHeight: Int?
    /// Đường xa đang ép hình xuống (TM.17), cho câu "Hình tạm hạ độ nét.".
    private(set) var isPictureLowered = false
    private(set) var playoutMs = 0
    @ObservationIgnored private var linkGrade = NodeLinkGradeTracker()
    /// Lần thử địa chỉ nhập tay đang chạy (ngoài luồng chính, thời hạn của ``NodeHTTP``).
    @ObservationIgnored private var manualProbe: Task<Void, Never>?

    /// Thời hạn mã ghép trên màn (bằng `NodeRegistry.Limits.requestLifetime` của máy chủ).
    static let pairingLifetime: TimeInterval = 300
    /// Tệp Trang chờ (TM.18) không mở thử xong trong chừng này thì hiện ảnh cấp sẵn.
    static let holdingProbeTimeout: Duration = .seconds(5)
    /// Nhịp khớp vị trí video (ngoài vòng dựng hình, trên luồng chính, chỉ đọc vị trí và đặt tốc độ).
    static let videoSyncInterval: Duration = .milliseconds(250)
    /// Mức cửa sổ máy con khi màn của nó bị phủ: trên màn ghép, màn chờ, cửa sổ đầu ra (`.screenSaver`) và Ảnh thử
    /// (`.screenSaver + 1`), để nút "Về chế độ đầy đủ…" luôn với tới (máy một màn, Phuoc báo 2026-12-21).
    static let raisedControlLevel = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)

    init(settings: SettingsStore) {
        self.settings = settings
        nodeName = NodeBridge.computerName
        launchAtLogin = SMAppService.mainApp.status == .enabled
        manualAddress = settings.value.nodeMode.masterAddress
        shareCameras = settings.value.nodeMode.shareCameras
        let receiver = NodeInputReceiver()
        inputReceiver = receiver
        cameraUplink = NodeCameraUplink(hub: receiver.hub)
        programAudio.setDevice(settings.value.nodeMode.programAudioDeviceUID)
        audioDeviceUID = programAudio.chosenDevice
        standby = StandbyReplica(settings: settings)
        standby.node = self
    }

    /// Thư mục bộ đệm media của máy con: `~/Library/Application Support/TrinhChieu/NodeCache/media`.
    nonisolated static var cacheDirectory: URL {
        let base =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("TrinhChieu/NodeCache/media", isDirectory: true)
    }

    // MARK: - Khởi động, dừng

    func start() async {
        guard stage == .starting, engine == nil else { return }
        let engine: RenderEngine
        do {
            engine = try RenderEngine(mediaLocator: locator, inputs: inputReceiver.hub)
        } catch {
            logger.fault("Không tạo được lõi dựng hình: \(String(describing: error), privacy: .public)")
            stage = .failed(String(describing: error))
            return
        }
        self.engine = engine
        // "Tiếng trên máy con" (TM.7): tắt tới khi máy chủ gửi `config` bật tiếng.
        engine.setAudioSilenced(!options.audio)
        // TM.13: nhạc nền đọc tệp đã chép đủ; máy chủ quyết định bản kế nên `onEnded` chỉ lo lặp khi mất máy chủ.
        let audioFiles = locator
        audioPlayer.url = { audioFiles.url(for: $0) }
        audioPlayer.onEnded = { [weak self] id in self?.audioEnded(id) }
        audioPlayer.onFailed = { [weak self] id in self?.audioFailed(id) }
        curtain.onProblem = { [weak self] text in
            if let text { self?.logger.warning("Màn chắn: \(text, privacy: .public)") }
        }
        outputs.onDisplayOutputsChange = { [weak self] displays in
            self?.curtain.update(displays: displays)
            // Cửa sổ đầu ra mới (cắm màn, đổi vai): gắn lớp phụ đề lên lớp vẽ mới.
            self?.drawCaptions()
        }
        outputs.revealNextAttachWhenSettled = CurtainClient.relaunchedByCurtain
        curtain.setEnabled(settings.value.curtainEnabled, engine: engine)
        restoreAssignment()
        outputs.start(engine: engine, assignments: { [weak self] in self?.outputAssignments ?? [] })
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        watchStatistics(engine)
        watchPlaybackEnds(engine)
        startVideoSync()
        stage = .running

        let credentials = await NodeCredentialStore.load()
        token = credentials?.token
        if settings.value.nodeMode.wasFar, credentials != nil { keepAwake(true) }
        masterID = credentials?.masterID
        secured = credentials?.secured ?? false
        let resumed = await standby.prepare(masterID: credentials?.masterID)
        savedTerm = resumed.seen
        returnMarker = resumed.marker
        masterName = credentials?.masterName ?? settings.value.nodeMode.lastMasterName
        wireCameraUplink()
        wireProgramAudio()
        startSession(credentials: credentials)
        cameraUplink.setEnabled(shareCameras)
        startTicking()
        await startMediaSync()
    }

    // MARK: - Khớp vị trí video, tiếng, khi máy chủ thoát (TM.7)

    /// Nhịp khớp video: đọc vị trí các player, đưa vào `VideoSyncBook` (lõi), áp tốc độ hay tua. Chạy trên luồng chính
    /// ngoài vòng dựng hình; chỉ ở Chế độ máy con (máy chủ không có nhịp này).
    private func startVideoSync() {
        videoSyncTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.videoSyncInterval)
                self?.stepVideoSync()
            }
        }
    }

    private func stepVideoSync() {
        // TM.16: nguồn vào và tiếng theo độ trễ đang trượt (không có độ trễ thì hai lời gọi này không làm gì).
        inputReceiver.refreshPlayout()
        programAudio.refreshPlayout()
        guard let engine else { return }
        let videos = VideoSyncBook.videos(in: OutputTarget.allCases.compactMap { drawn[$0] })
        guard !videos.isEmpty || !videoSync.controllers.isEmpty else { return }
        let uptime = NodeSession.now.uptime
        let masterNow = session?.client.clock.masterDate(atNodeUptime: uptime)
        var samples: [UUID: VideoSyncSample] = [:]
        for state in engine.videoPlaybackStates() {
            samples[state.playbackID] = VideoSyncSample(
                position: state.position, duration: state.duration, rate: state.rate, seeking: state.seeking,
                loop: state.loop)
        }
        let actions = videoSync.step(
            videos: videos, samples: samples, masterNow: masterNow, now: uptime, delay: playoutDelay)
        for (playbackID, action) in actions {
            switch action {
            case .hold:
                break
            case .setRate(let rate):
                engine.setVideoRate(rate, for: playbackID)
            case .seek(let position):
                engine.seekVideo(playbackID, to: position)
            }
        }
        // Nhật ký độ lệch mỗi 10 giây (đo tay hai máy): `log show --predicate 'category == "node.NodeMode"'`.
        if uptime - lastSyncLog >= 10, let error = videoSync.controllers.values.compactMap(\.lastError).first {
            lastSyncLog = uptime
            let milliseconds = Int((error * 1000).rounded())
            logger.info("Video lệch máy chủ \(milliseconds, privacy: .public) ms")
        }
    }

    private func applyOptions(_ next: NodeOptions) {
        guard next != options else { return }
        options = next
        engine?.setAudioSilenced(!next.audio)
        // TM.13: công tắc "Tiếng trên máy con" điều khiển luôn nhạc nền: tắt là dừng, bật là phát ở đúng vị trí.
        applyAudio(crossfade: 0)
        // TM.15: chế độ `program` thì hai dòng trên đã tắt tiếng clip và nhạc nền (đã có trong bản trộn), luồng tiếng mở.
        programAudio.setOptions(next)
        logger.notice(
            "Tuỳ chọn máy chủ: tiếng \(next.audioSource.rawValue, privacy: .public), khi máy chủ thoát \(next.onMasterExit.rawValue, privacy: .public)"
        )
    }

    /// Máy chủ thoát có chủ ý: theo "Khi máy chủ thoát". Giữ hình thì không làm gì (`NodeClient` tự nối lại); về đen
    /// thì mọi đầu ra nhận cảnh trống. Sập hay rớt mạng không qua đây: luôn giữ hình cuối.
    private func masterSaidBye() {
        // TM.11: máy này đang nhận điều khiển, hình trên màn phải giữ nguyên.
        guard !standby.isTakingOver else { return }
        // TM.10: máy chủ thoát có chủ ý thì phụ đề không còn ai cập nhật.
        dropCaptions()
        fadeOutAudio()
        guard options.onMasterExit == .black, let engine else {
            logger.info("Máy chủ thoát có chủ ý; giữ khung cuối")
            return
        }
        logger.notice("Máy chủ thoát có chủ ý; về đen theo cài đặt của máy chủ")
        for target in OutputTarget.allCases {
            let canvas = drawn[target]?.canvasSize ?? PixelSize.fullHD
            let black = RenderScene(revision: drawn[target]?.revision ?? 0, canvasSize: canvas, layers: [])
            engine.setScene(black, for: Self.role(target))
            engine.setPreviewScene(black, for: Self.role(target))
            if drawn[target] != nil { drawn[target] = black }
        }
        notePlaybackMedia()
    }

    // MARK: - Phụ đề lớp hiệu ứng (TM.10)

    /// Gói `captions` của máy chủ: giữ theo kênh (gói có `look` là của kênh riêng, TM.8) rồi vẽ. `off` bỏ lớp phủ của
    /// kênh đó.
    private func receiveCaptions(_ next: NodeCaptions) {
        captionExpiry.received(next, now: NodeSession.now.uptime)
        let channel = NodeChannel(target: .program, look: next.look)
        if next.off {
            captions[channel] = nil
            if captions.isEmpty { captionExpiry.cleared() }
        } else {
            captions[channel] = next
        }
        drawCaptions()
    }

    /// Vẽ các gói đang giữ lên lớp của vai dựng hình của kênh (cửa sổ đầu ra đã gắn màn và ô xem trước). Kênh không còn
    /// màn nào được gán thì bỏ lớp phủ của vai đó; lỗi chỉ làm mất lớp phủ.
    private func drawCaptions() {
        var drawnRoles = Set<OutputTarget>()
        if let engine {
            let assigned = assignment.channels
            for channel in captions.keys.sorted() {
                guard let value = captions[channel], assigned.contains(channel), let role = channelRoles[channel]
                else { continue }
                let overlay = captionOverlays[role] ?? CaptionOverlay()
                captionOverlays[role] = overlay
                overlay.update(
                    vietnamese: value.vietnamese, english: value.english, only: value.only,
                    paragraph: value.paragraph,
                    placement: value.placement.map { (frame: $0.frame, canvas: $0.canvas) },
                    on: engine.overlayHosts(for: Self.role(role)))
                drawnRoles.insert(role)
            }
        }
        for (role, overlay) in captionOverlays where !drawnRoles.contains(role) {
            overlay.clear()
        }
    }

    /// Bỏ hẳn lớp phủ (gói `off`, `bye`, bị thu hồi, rời máy chủ, hết hạn khi mất máy chủ).
    private func dropCaptions() {
        captions = [:]
        captionExpiry.cleared()
        for overlay in captionOverlays.values {
            overlay.clear()
        }
    }

    /// Nhịp 1 giây và khi pha đổi: mất máy chủ quá 10 giây thì chữ mờ đi, hình nền vẫn giữ khung cuối.
    private func checkCaptionExpiry() {
        guard !captions.isEmpty else { return }
        let uptime = NodeSession.now.uptime
        captionExpiry.observe(
            online: phase == .online, lastHeard: session?.client.lastHeardUptime, now: uptime)
        if captionExpiry.shouldDrop(now: uptime) {
            logger.info("Mất máy chủ quá \(Int(NodeCaptionExpiry.holdSeconds), privacy: .public) giây; bỏ phụ đề")
            dropCaptions()
        }
    }

    // MARK: - Nhạc nền (TM.13)

    /// Sự kiện `audio`: bản khác bản đang phát thì đưa cho bộ phát; cùng bản (máy chủ gửi lại mỗi 10 giây) thì so vị trí.
    private func receiveAudio(_ next: NodeAudio) {
        masterAudio = next
        if let state = next.state, let playing = playingAudio, playing.master == state {
            guard playing.local.fadeOutUntil != nil, state.fadeOutUntil == nil else {
                checkAudioDrift()
                return
            }
            // Đang mờ dần vì máy chủ vừa `bye` mà máy chủ nối lại ngay: phát lại ở đúng vị trí.
            stopAudio()
        }
        applyAudio(crossfade: next.crossfade)
    }

    /// Đưa bản của máy chủ (mốc đổi sang giờ máy con) cho bộ phát. Công tắc tắt hay không có bản thì dừng; tệp chưa chép
    /// xong hay đang hỏng thì lớp Âm thanh im, các lớp hình không đổi (phát ngay khi tệp về, ``mediaDidChange(_:)``).
    private func applyAudio(crossfade: Double) {
        guard let state = masterAudio?.state, NodeAudioSync.shouldPlay(options: options, state: state) else {
            stopAudio()
            return
        }
        guard playingAudio?.master != state else { return }
        guard !brokenAudio.contains(state.mediaID), locator.url(for: state.mediaID) != nil else {
            if playingAudio != nil {
                logger.info("Tệp nhạc nền chưa có trên máy con; lớp Âm thanh im tới khi tệp về")
            }
            stopAudio()
            return
        }
        audioFadeTask?.cancel()
        audioFadeTask = nil
        let local = NodeAudioSync.localState(
            state, masterNow: masterNow(), localNow: Date(), delay: playoutDelay)
        playingAudio = (master: state, local: local)
        audioCheckDue = state.isPaused ? nil : NodeSession.now.uptime + NodeAudioSync.firstCheckDelay
        audioPlayer.audioDidChange(local, crossfade: crossfade)
    }

    private func stopAudio() {
        audioFadeTask?.cancel()
        audioFadeTask = nil
        audioCheckDue = nil
        guard playingAudio != nil else { return }
        playingAudio = nil
        audioPlayer.audioDidChange(nil, crossfade: 0)
    }

    /// Bị gỡ, về ghép, rời máy chủ, thoát: dừng hẳn và quên bản của máy chủ.
    private func dropAudio() {
        masterAudio = nil
        stopAudio()
    }

    /// Máy chủ gửi `bye`: mờ dần ``NodeAudioSync/byeFade`` giây rồi dừng. Nối lại thì máy chủ gửi bản thật trong lời chào.
    private func fadeOutAudio() {
        masterAudio = nil
        guard let playing = playingAudio else { return }
        var local = playing.local
        local.fadeOutUntil = Date().addingTimeInterval(NodeAudioSync.byeFade)
        playingAudio = (master: playing.master, local: local)
        audioCheckDue = nil
        audioPlayer.audioDidChange(local, crossfade: 0)
        let playbackID = local.playbackID
        audioFadeTask?.cancel()
        audioFadeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(NodeAudioSync.byeFade))
            guard !Task.isCancelled, let self, self.playingAudio?.local.playbackID == playbackID else { return }
            self.stopAudio()
        }
    }

    /// Bản trên máy con đã hết. Máy chủ quyết định bản kế; chỉ khi mất máy chủ mà bản đang lặp thì tự lặp lại (giống
    /// máy chủ) tới khi nối lại.
    private func audioEnded(_ playbackID: UUID) {
        guard let playing = playingAudio, playing.local.playbackID == playbackID,
            !brokenAudio.contains(playing.master.mediaID), phase != .online, playing.master.loop,
            playing.local.fadeOutUntil == nil, options.audio
        else { return }
        let local = AudioLayerState(mediaID: playing.master.mediaID, startedAt: Date(), loop: true)
        playingAudio = (master: playing.master, local: local)
        audioCheckDue = nil
        logger.info("Mất máy chủ; nhạc nền tự lặp lại")
        audioPlayer.audioDidChange(local, crossfade: 0)
    }

    /// Tệp nhạc thiếu, hỏng hay quá hạn mở: chỉ lớp Âm thanh im. Cách ly như video hỏng: tải lại một lần mỗi `etag`.
    private func audioFailed(_ media: MediaID) {
        if playingAudio?.master.mediaID == media {
            playingAudio = nil
            audioCheckDue = nil
        }
        guard brokenAudio.insert(media).inserted else { return }
        guard let syncer else {
            logger.warning("Nhạc nền không phát được trên máy con; lớp Âm thanh im")
            return
        }
        let logger = logger
        Task {
            let retry = await syncer.quarantine(media)
            logger.warning(
                "Nhạc nền giải mã hỏng trên máy con, \(retry ? "tải lại một lần" : "thôi tải tới khi máy chủ có tệp khác", privacy: .public)"
            )
        }
    }

    /// So vị trí thật của bộ phát với vị trí máy chủ đang phát; lệch từ 0,15 giây thì tua (không chỉnh tốc độ).
    private func checkAudioDrift() {
        guard let playing = playingAudio, playing.local.playbackID == playing.master.playbackID,
            !playing.master.isPaused, playing.master.fadeOutUntil == nil, playing.local.fadeOutUntil == nil,
            let masterNow = masterNow(), let actual = audioPlayer.playingPosition,
            actual.playbackID == playing.local.playbackID
        else { return }
        let expected = NodeAudioSync.position(state: playing.master, nowMaster: masterNow, delay: playoutDelay)
        // Gần hết bản: máy chủ sắp sang bản kế, tua lúc này chỉ làm hụt đuôi bản.
        if let duration = actual.duration, expected >= duration - 0.5 { return }
        guard case .seek(let target) = NodeAudioSync.correction(expected: expected, actual: actual.seconds) else {
            return
        }
        let milliseconds = Int(((actual.seconds - expected) * 1000).rounded())
        logger.info("Nhạc nền lệch máy chủ \(milliseconds, privacy: .public) ms; tua lại")
        audioPlayer.seekCurrent(actual.playbackID, to: target)
    }

    /// Giờ máy chủ ước lượng lúc này; chưa đo được đồng hồ thì `nil`.
    private func masterNow() -> Date? {
        session?.client.clock.masterDate(atNodeUptime: NodeSession.now.uptime)
    }

    // MARK: - Độ trễ phát (TM.16)

    /// Độ trễ đang áp (giây), kể cả khi đang trượt; 0 ở mạng nội bộ. Cảnh, phụ đề, nhạc nền đã được `NodeClient` giữ tới
    /// mốc; ở đây chỉ còn vị trí video, vị trí nhạc, khung nguồn vào và tiếng chương trình.
    private var playoutDelay: TimeInterval {
        session?.client.playoutDelay(now: NodeSession.now) ?? 0
    }

    private func playoutChanged(_ next: NodePlayout) {
        logger.notice("Độ trễ phát: \(next.delayMs, privacy: .public) ms")
        inputReceiver.refreshPlayout()
        programAudio.refreshPlayout()
        checkAudioDrift()
    }

    /// Cảnh còn chờ tới mốc cũng cần nguồn vào của nó: mở luồng ngay khi nhận cảnh, để lúc cảnh lên màn đã có khung. Cảnh
    /// cũ còn trên màn vẫn giữ nguồn của nó nhờ đóng trễ (``NodeInputSubscriptions/closeDelay``).
    private func prepareHeldInputs() {
        guard let session, session.client.playout.delayMs > 0 else { return }
        inputReceiver.setWanted(Set(session.client.gate.sceneInputs))
    }

    // MARK: - Tiếng chương trình (TM.15)

    private func wireProgramAudio() {
        programAudio.playoutDelay = { [weak self] in self?.playoutDelay ?? 0 }
        programAudio.makeRequest = { [weak self] in self?.session?.client.programAudioRequest() }
        programAudio.masterClock = { [weak self] in self?.session?.client.clock }
        programAudio.onStalled = { [weak self] in self?.session?.send(.streamStalled) }
        programAudio.onStatus = { [weak self] report in
            guard let self else { return }
            if report != self.programAudioReport { self.programAudioReport = report }
            self.session?.send(.programAudioStatus(report))
        }
    }

    /// Máy chủ đang đặt máy này nhận tiếng chương trình.
    var receivesProgramAudio: Bool { hasCredentials && programAudioReport != nil }

    var audioMeter: NodeAudioLevelMeter { programAudio.meter }

    var audioStatus: (text: String, pill: String, isPlaying: Bool) {
        if case .reconnecting = phase { return (NodeModeText.audioLostText, String(localized: "Đang chờ"), false) }
        return NodeModeText.audioStatus(programAudioReport, misses: programAudio.misses)
    }

    /// Chọn ở ô "Phát ra": lưu, xoá khoá thử cũ (để "Loa mặc định" thật sự là mặc định), đổi loa ngay.
    func setAudioDevice(_ uid: String?) {
        settings.value.nodeMode.programAudioDeviceUID = uid
        audioDeviceUID = uid
        audioTestFailed = false
        programAudio.setDevice(uid, dropsLegacyKey: true)
    }

    /// Nút "Thử loa".
    func testAudioDevice() {
        guard !testingAudio else { return }
        testingAudio = true
        audioTestFailed = false
        let player = programAudio
        Task { [weak self] in
            let played = await player.playTestTone()
            guard let self else { return }
            self.testingAudio = false
            self.audioTestFailed = !played
        }
    }

    /// "Đường xa · khứ hồi 38 ms · …" ở cửa sổ máy con; `nil` khi mạng nội bộ hay chưa nối.
    var farLine: String? {
        guard phase == .online, let client = session?.client else { return nil }
        return NodeModeText.farLine(
            link: client.link, stats: client.linkStats(now: NodeSession.now), playoutMs: client.playout.delayMs)
    }

    // MARK: - Phòng phụ (TM.18)

    /// Máy con đường xa không được tự ngủ hay tắt màn: phòng phụ thường không có ai trông máy. Máy con mạng nội bộ giữ như
    /// cũ.
    private func keepAwake(_ on: Bool) {
        if on, awakeActivity == nil {
            awakeActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
                reason: "Máy con đang chiếu cho phòng phụ")
            logger.notice("Giữ máy thức: bật")
        } else if !on, let activity = awakeActivity {
            ProcessInfo.processInfo.endActivity(activity)
            awakeActivity = nil
            logger.notice("Giữ máy thức: tắt")
        }
    }

    /// Đường nối trong `config` của máy chủ (tới sau mỗi lần nối).
    private func linkKnown(_ link: NodeLink) {
        let isFar = link == .far
        if settings.value.nodeMode.wasFar != isFar { settings.value.nodeMode.wasFar = isFar }
        keepAwake(isFar)
        if isFar { session?.send(.awake(awakeActivity != nil)) }
    }

    /// Nhịp 1 giây: báo đang phát gì, chỉ khi nối đường xa và có gì đổi.
    private func reportPresenting() {
        guard let session, session.client.link == .far else { return }
        let next = NodePresentingReport(
            video: inputReceiver.lowestReceivingHeight, lateFrames: droppedFrames,
            audio: NodePresentingReport.audio(programAudioReport))
        guard next != sentPresenting else { return }
        sentPresenting = next
        session.send(.presenting(next))
    }

    /// Mất máy chủ đủ lâu: mở thử tệp Trang chờ ở nền rồi mới vẽ. Chưa chọn tệp (`nil`), tệp thiếu, hỏng hay mở quá lâu
    /// thì hiện ảnh cấp sẵn do máy này tự vẽ.
    private func showHolding(_ media: MediaID?) {
        holdingTask?.cancel()
        holdingTask = nil
        holdingRequested = true
        holdingMedia = media
        guard let media else {
            drawBuiltInHolding()
            return
        }
        guard let url = locator.url(for: media),
            !GeneratedBackground.isGeneratedBackground(fileExtension: url.pathExtension)
        else {
            logger.notice("Trang chờ chưa có tệp dùng được; hiện ảnh cấp sẵn")
            drawBuiltInHolding()
            return
        }
        holdingTask = Task { [weak self] in
            let outcome = await Preflight.withDeadline(Self.holdingProbeTimeout, priority: .userInitiated) {
                await MediaDecodeCheck.probe(url)
            }
            guard !Task.isCancelled, let self, self.holdingRequested, self.holdingMedia == media else { return }
            guard let outcome, outcome != .failed else {
                self.logger.warning("Trang chờ không mở được; hiện ảnh cấp sẵn")
                self.drawBuiltInHolding()
                return
            }
            self.drawHolding(media, fileExtension: url.pathExtension)
        }
    }

    private func drawHolding(_ media: MediaID, fileExtension: String) {
        let playbackID = UUID()
        let startedAt = Date()
        holdingPlaybackID = playbackID
        drawHolding { canvas in
            NodeHoldingPage.scene(
                media: media, fileExtension: fileExtension, canvas: canvas, playbackID: playbackID,
                startedAt: startedAt)
        }
    }

    private func drawBuiltInHolding() {
        holdingPlaybackID = nil
        drawHolding { NodeHoldingPage.builtInScene(canvas: $0) }
    }

    /// Vẽ Trang chờ bằng đường dựng hình sẵn có, chỉ lên các vai đang có hình; ô xem trước nhận cùng cảnh với màn.
    private func drawHolding(_ page: (PixelSize) -> RenderScene) {
        guard let engine else { return }
        logger.notice("Mất máy chủ lâu: hiện Trang chờ")
        for target in OutputTarget.allCases {
            guard let last = drawn[target] else { continue }
            var scene = page(last.canvasSize)
            scene.revision = last.revision
            engine.setScene(scene, for: Self.role(target))
            engine.setPreviewScene(scene, for: Self.role(target))
            // Sổ khớp video không được chạm video của Trang chờ (máy chủ không biết nó).
            drawn[target] = RenderScene(revision: last.revision, canvasSize: last.canvasSize, layers: [])
            isHolding = true
        }
        notePlaybackMedia()
    }

    /// Nối lại (hay bị gỡ): vẽ lại cảnh đang có; cảnh mới của máy chủ tới ngay sau đó.
    private func leaveHolding() {
        holdingTask?.cancel()
        holdingTask = nil
        guard holdingRequested else { return }
        holdingRequested = false
        holdingMedia = nil
        holdingPlaybackID = nil
        isHolding = false
        logger.notice("Thôi Trang chờ, về cảnh của máy chủ")
        for (channel, scene) in channelScenes.sorted(by: { $0.key < $1.key }) {
            if let role = channelRoles[channel] ?? (channel.isPrivate ? nil : channel.target) {
                draw(scene, role: role)
            }
        }
    }

    // MARK: - Tệp media giải mã hỏng (TM.7)

    private func notePlaybackMedia() {
        var table: [UUID: MediaID] = [:]
        for video in VideoSyncBook.videos(in: OutputTarget.allCases.compactMap { drawn[$0] }) {
            table[video.playbackID] = video.media.id
        }
        playbackMedia = table
        if quarantined.count > 256 { quarantined.removeAll() }
    }

    /// Video hỏng hẳn trên máy con: xoá tệp khỏi bộ đệm (`NodeMediaSyncer.quarantine`), tải lại một lần; hỏng lần hai thì
    /// thôi tải và báo trong `NodeReport.media.brokenCount`. Chỉ lớp đó trống, phần khác vẫn chiếu.
    private func watchPlaybackEnds(_ engine: RenderEngine) {
        let stream = engine.playbackEnds
        playbackEndsTask = Task { [weak self] in
            for await end in stream where end.failed {
                guard let self else { return }
                if end.playbackID == self.holdingPlaybackID {
                    // Tệp Trang chờ hỏng giữa chừng: không để màn trống.
                    self.logger.warning("Video Trang chờ giải mã hỏng; hiện ảnh cấp sẵn")
                    self.drawBuiltInHolding()
                    continue
                }
                self.quarantineFailed(end.playbackID)
            }
        }
    }

    private func quarantineFailed(_ playbackID: UUID) {
        guard let media = playbackMedia[playbackID], let syncer, quarantined.insert(playbackID).inserted else { return }
        let logger = logger
        Task {
            let retry = await syncer.quarantine(media)
            logger.warning(
                "Video giải mã hỏng trên máy con, \(retry ? "tải lại một lần" : "thôi tải tới khi máy chủ có tệp khác", privacy: .public)"
            )
        }
    }

    // MARK: - Ảnh thử (TM.7)

    private func refreshTestPattern() {
        let uptime = NodeSession.now.uptime
        let active = testPattern.active(now: uptime)
        let seconds = testPattern.secondsLeft(now: uptime)
        let displays = outputs.displays
        var shown: [String: NodeTestPatternText] = [:]
        for (index, display) in displays.enumerated() where active.contains(display.uuid) {
            let node = NodeDisplay(
                id: display.uuid, name: display.name,
                pixelSize: PixelSize(width: Double(display.pixelWidth), height: Double(display.pixelHeight)))
            shown[display.uuid] = NodeModeText.testPattern(
                nodeName: nodeName, display: node, index: index, count: displays.count,
                content: screens[display.uuid] ?? .unused, masterName: masterName, seconds: seconds)
        }
        testPatternWindows.show(shown, screens: { [weak self] uuid in self?.outputs.screen(for: uuid) })
        testPatternOnScreens = Set(shown.keys)
        applyControlLevel()
    }

    /// Thoát ứng dụng: ghi bộ đệm, đóng đầu ra. Gọi từ `AppDelegate`.
    func shutdown() async {
        standby.shutdown()
        guard !isRelaunchingForTakeover else {
            // TM.11: không gửi `bye` cho Màn chắn, không đóng cửa sổ đầu ra: Màn chắn thấy mất kết nối thì giữ khung cuối
            // trên các màn cho tới khi bản mở lại lên hình.
            tickTask?.cancel()
            session?.stop()
            session = nil
            syncTask?.cancel()
            if let syncer { await syncer.flush() }
            return
        }
        tickTask?.cancel()
        statisticsTask?.cancel()
        videoSyncTask?.cancel()
        playbackEndsTask?.cancel()
        holdingTask?.cancel()
        keepAwake(false)
        testPatternWindows.closeAll()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        inputReceiver.shutdown()
        cameraUplink.shutdown()
        manualProbe?.cancel()
        manualProbe = nil
        dropAudio()
        programAudio.shutdown()
        session?.stop()
        session = nil
        syncTask?.cancel()
        if let syncer { await syncer.flush() }
        mediaHTTP?.invalidate()
        cards.closeAll()
        curtain.shutdown()
        outputs.stop()
        engine?.shutdown()
    }

    // MARK: - Camera của máy này (TM.12)

    /// Công tắc "Cho máy chủ dùng camera của máy này" (mặc định tắt). Lưu cài đặt; tắt thì đóng camera ngay.
    func setShareCameras(_ on: Bool) {
        guard on != shareCameras else { return }
        shareCameras = on
        settings.value.nodeMode.shareCameras = on
        cameraUplink.setEnabled(on)
    }

    private func wireCameraUplink() {
        cameraUplink.onReport = { [weak self] share, cameras in
            self?.session?.send(.camerasChanged(share: share, cameras: cameras))
        }
        cameraUplink.onChange = { [weak self] in
            guard let self else { return }
            cameraShare = cameraUplink.share
            localCameras = cameraUplink.cameras
            sendingCameras = cameraUplink.sending
        }
        cameraUplink.requestHead = { [weak self] id in
            guard let client = self?.session?.client, let endpoint = client.endpoint,
                let head = client.uplinkRequestHead(id)
            else { return nil }
            return (head, endpoint)
        }
    }

    // MARK: - Địa chỉ máy chủ nhập tay

    /// Bấm Nối ở ô "Nhập địa chỉ máy chủ…": ô trống thì bỏ địa chỉ nhập tay; sai dạng thì báo ngay; đúng dạng thì thử
    /// ngoài luồng chính (``NodeManualAddress/probe(_:id:nonce:)``), là máy chủ thì lưu và nối, không thì báo lỗi.
    func connectManually(_ text: String) {
        manualProbe?.cancel()
        manualProbe = nil
        manualChecking = false
        switch NodeManualAddress.check(text) {
        case .empty:
            manualProblem = nil
            manualAddress = ""
            settings.value.nodeMode.masterAddress = ""
            session?.useManual(nil)
            logger.info("Bỏ địa chỉ máy chủ nhập tay")
        case .invalid:
            manualProblem = .invalid
        case .valid(let endpoint):
            manualProblem = nil
            manualChecking = true
            let saved = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let request = NodeManualAddress.probe(endpoint, id: NodeRequestID(0), nonce: UUID())
            manualProbe = Task { [weak self] in
                let http = NodeHTTP()
                let reply = await http.send(request)
                http.invalidate()
                guard !Task.isCancelled else { return }
                self?.finishManualProbe(endpoint, text: saved, status: reply?.status)
            }
        }
    }

    private func finishManualProbe(_ endpoint: NodeMasterEndpoint, text: String, status: Int?) {
        manualProbe = nil
        manualChecking = false
        guard NodeManualAddress.isMaster(status: status) else {
            manualProblem = .unreachable
            let code = status.map { String($0) } ?? String(localized: "không trả lời")
            logger.notice("Địa chỉ nhập tay không phải máy chủ (\(code, privacy: .public))")
            return
        }
        manualProblem = nil
        manualAddress = text
        settings.value.nodeMode.masterAddress = text
        session?.useManual(endpoint)
        logger.info("Nối máy chủ ở địa chỉ nhập tay \(text, privacy: .private)")
    }

    private func startSession(credentials: NodeCredentialStore.Credentials?) {
        // TM.8: máy này hiểu kênh riêng (màn có Cảnh đầu ra riêng); máy chủ bản cũ bỏ qua tiêu đề.
        let client = NodeClient(nodeID: nodeID(), name: nodeName, app: Self.appInfo, acceptsLooks: true)
        let session = NodeSession(client: client)
        session.onEffect = { [weak self] effect in self?.handle(effect) }
        session.onRefused = { [weak self] in self?.standby.connectionRefused() }
        if case .valid(let endpoint) = NodeManualAddress.check(settings.value.nodeMode.masterAddress) {
            session.manualEndpoint = endpoint
        }
        self.session = session
        inputReceiver.onReceivingChange = { [weak session, weak self] receiving in
            session?.send(.inputsReceiving(receiving))
            self?.receivingInputs = receiving.count
        }
        inputReceiver.onStreamStalled = { [weak session] in session?.send(.streamStalled) }
        inputReceiver.currentLink = { [weak session] in session?.client.link ?? .lan }
        inputReceiver.onReceivedInputs = { [weak session] in session?.send(.inputsReceived($0)) }
        inputReceiver.playoutClock = { [weak session] in session?.client.playoutClock(now: NodeSession.now) }
        session.onHandled = { [weak self] in self?.prepareHeldInputs() }
        hasCredentials = credentials != nil
        session.send(
            .start(
                savedToken: credentials?.token, savedMasterID: credentials?.masterID,
                savedTerm: credentials == nil ? 0 : savedTerm, secured: credentials != nil && secured))
        // TM.17: máy chủ chỉ cấp hồ sơ đường xa cho máy đã báo giải nén được gì. Hỏi VideoToolbox ngoài luồng chính.
        Task { [weak session] in
            let report = await Task.detached(priority: .utility) { NodeInputDecoder.capability() }.value
            session?.send(.decodeCapability(report))
        }
        // TM.12: phiên mới chưa biết camera của máy này; camera của chính máy này không xin máy chủ chuyển tiếp lại.
        inputReceiver.setOwnCameraPrefix(NodeCameraUplink.ownPrefix(node: client.nodeID))
        cameraUplink.report()
        sentDisplays = nil
        sendDisplays()
        refreshScreens()
    }

    private func startMediaSync() async {
        let root = Self.cacheDirectory
        // Mở bộ đệm đọc đĩa: chạy ngoài luồng chính.
        let store = await Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            return NodeMediaStore(root: root, now: Date())
        }.value
        let http = NodeHTTP()
        mediaHTTP = http
        let syncer = NodeMediaSyncer(
            store: store, transport: NodeHTTPMediaTransport(http: http),
            onChange: { [weak self] status in
                await MainActor.run { self?.mediaDidChange(status) }
            })
        self.syncer = syncer
        syncTask = Task.detached(priority: .utility) { await syncer.run() }
        await updateMediaSource()
        if let manifest = pendingManifest {
            pendingManifest = nil
            await syncer.setManifest(manifest)
        }
    }

    private func nodeID() -> NodeID {
        if let saved = settings.value.nodeMode.nodeID {
            return NodeID(saved)
        }
        let fresh = UUID()
        settings.value.nodeMode.nodeID = fresh
        return NodeID(fresh)
    }

    nonisolated static var appInfo: NodeAppInfo {
        let info = Bundle.main.infoDictionary
        return NodeAppInfo(
            version: info?["CFBundleShortVersionString"] as? String ?? "?",
            build: info?["CFBundleVersion"] as? String ?? "?")
    }

    // MARK: - Hiệu ứng của NodeClient

    private func handle(_ effect: NodeClientEffect) {
        switch effect {
        case .present(let presented):
            present(presented)
        case .assignment(let next):
            assignment = next
            settings.value.nodeMode.lastAssignment = next.displays
            updateChannelRoles()
            refreshScreens()
        case .showPairingCode(let code, let master):
            if pairingCode != code { pairingShownAt = Date() }
            pairingCode = code
            if let master { masterName = master }
            refreshScreens()
        case .hidePairingCode:
            pairingCode = nil
            pairingShownAt = nil
            refreshScreens()
        case .saveCredentials(let token, let masterID):
            self.token = token
            self.masterID = masterID
            hasCredentials = true
            let name = session?.client.endpoint?.name ?? masterName
            masterName = name
            settings.value.nodeMode.lastMasterName = name
            // Ghép mới: máy chủ chưa chứng minh lần nào (lần nối đầu sẽ hỏi `prove`).
            secured = session?.client.secured ?? false
            let credentials = NodeCredentialStore.Credentials(
                token: token, masterID: masterID, masterName: name, secured: secured)
            Task { await NodeCredentialStore.save(credentials) }
            Task { await self.updateMediaSource() }
            refreshScreens()
        case .clearCredentials:
            token = nil
            masterID = nil
            secured = false
            unverified = nil
            hasCredentials = false
            standby.forget()
            Task { await NodeCredentialStore.clear() }
            Task { await self.updateMediaSource() }
            refreshScreens()
        case .manifestReceived(let manifest):
            manifestCount = manifest.items.count
            mediaTags = Dictionary(manifest.items.map { ($0.id, $0.etag) }, uniquingKeysWith: { first, _ in first })
            if let syncer {
                Task { await syncer.setManifest(manifest) }
            } else {
                pendingManifest = manifest
            }
        case .phaseChanged(let next):
            phaseChanged(next)
        case .setTimer(.reconnect, let delay):
            retryAt = Date().addingTimeInterval(delay.isFinite ? max(delay, 0) : 0)
        case .masterSaysBye:
            masterSaidBye()
        case .options(let next):
            applyOptions(next)
            linkKnown(next.link)
        case .showHolding(let media):
            showHolding(media)
        case .leaveHolding:
            leaveHolding()
        case .testPattern(let pattern):
            testPattern.apply(pattern, now: NodeSession.now.uptime)
            refreshTestPattern()
        case .videoClock(let clock):
            videoSync.receive(clock)
        case .captions(let next):
            receiveCaptions(next)
        case .inputs(let next):
            inputReceiver.setInputs(next)
        case .uplinks(let next):
            cameraUplink.setUplinks(next)
        case .audio(let next):
            receiveAudio(next)
        case .programAudio(let next):
            programAudio.setProgramAudio(next)
        case .playout(let next):
            playoutChanged(next)
        case .playoutFlushed:
            inputReceiver.flushPlayout()
        case .termRaised(let next):
            savedTerm = next
            standby.saveSeen(next)
        case .masterSecured:
            secured = true
            unverified = nil
            if let token, let masterID {
                let credentials = NodeCredentialStore.Credentials(
                    token: token, masterID: masterID, masterName: masterName, secured: true)
                Task { await NodeCredentialStore.save(credentials) }
            }
        case .masterUnverified(let reason):
            unverified = reason
            logger.warning("Máy chủ chưa xác minh được: \(String(describing: reason), privacy: .public)")
        case .staleMaster(let term):
            logger.warning("Bỏ qua máy chủ nhiệm kỳ cũ \(term, privacy: .public); tìm máy đang cầm quyền")
        case .standby(let effect):
            standby.receive(effect)
        default:
            break
        }
    }

    private func phaseChanged(_ next: NodeClientPhase) {
        phase = next
        if let client = session?.client {
            hasCredentials = client.hasCredentials
            if let endpoint = client.endpoint {
                masterHost = endpoint.host
                if let name = endpoint.name { masterName = name }
            }
        }
        switch next {
        case .online:
            lostSince = nil
            retryAt = nil
            // Đã xác minh thì chỉ nối tới máy đã chứng minh: lời báo "chưa xác minh" hết nghĩa. Chế độ cũ giữ lời nhắc.
            if session?.client.secured == true { unverified = nil }
            finishReturn()
        case .reconnecting:
            if lostSince == nil { lostSince = Date() }
        case .revoked, .pairing:
            unverified = nil
            // Bị gỡ hay về ghép: Ảnh thử và phụ đề của máy chủ cũ không còn nghĩa.
            testPattern.clear()
            refreshTestPattern()
            dropCaptions()
            dropAudio()
            programAudio.setProgramAudio(nil)
        default:
            break
        }
        programAudio.setPhase(next)
        checkCaptionExpiry()
        Task { await updateMediaSource() }
        refreshScreens()
    }

    private func present(_ presented: NodePresentedScene) {
        let channel = presented.channel
        // Cổng chỉ cho qua kênh được gán; giữ có trần (tối đa ba kênh mỗi máy con).
        if channelScenes[channel] == nil, channelScenes.count >= 8 {
            channelScenes = channelScenes.filter { assignment.channels.contains($0.key) }
        }
        channelScenes[channel] = presented.scene
        if let role = channelRoles[channel] ?? (channel.isPrivate ? nil : channel.target) {
            draw(presented.scene, role: role)
        }
        unreadableScenes = session?.client.gate.unreadableSceneCount ?? 0
        inputReceiver.setWanted(Set(session?.client.gate.sceneInputs ?? []))
        guard let syncer else { return }
        let used = MediaManifestBuilder.mediaIDs(in: presented.scene)
        let urgent = session?.client.gate.missingMedia ?? presented.pendingMedia
        if standby.isActive { standby.setUrgent(Set(urgent.compactMap { mediaTags[$0] })) }
        Task {
            await syncer.markUsed(used)
            await syncer.setUrgent(urgent)
        }
    }

    /// Vẽ một cảnh lên một vai của lõi dựng hình (cả bản xem trước).
    private func draw(_ scene: RenderScene, role target: OutputTarget) {
        guard let engine else { return }
        let role = Self.role(target)
        // TM.16: bộ phát video mở lên hay tua theo mốc đã lùi độ trễ; `drawn` giữ mốc của máy chủ để khớp vị trí.
        let shown = VideoSyncBook.delayed(scene, by: playoutDelay)
        engine.setScene(shown, for: role)
        engine.setPreviewScene(shown, for: role)
        drawn[target] = scene
        notePlaybackMedia()
    }

    /// Chia lại vai dựng hình theo kênh khi vai đổi (TM.8); kênh đổi vai thì vẽ ngay cảnh đã có ở vai mới.
    private func updateChannelRoles() {
        let next = NodeChannelRoles.roles(for: assignment.channels, previous: channelRoles)
        guard next != channelRoles else { return }
        let previous = channelRoles
        channelRoles = next
        channelScenes = channelScenes.filter { next[$0.key] != nil }
        for (channel, role) in next.sorted(by: { $0.key < $1.key }) where previous[channel] != role {
            if let scene = channelScenes[channel] {
                draw(scene, role: role)
            }
        }
        let names = next.sorted(by: { $0.key < $1.key }).map { "\($0.key)→\($0.value.rawValue)" }
        logger.info("Vai dựng hình theo kênh: \(names.joined(separator: ", "), privacy: .public)")
    }

    /// Vai dựng hình của một màn: kênh của màn tra trong bảng vai; màn theo máy chủ dùng vai gốc.
    private func renderRole(forDisplay uuid: String) -> OutputTarget? {
        guard let channel = assignment.channel(for: uuid) else { return nil }
        return channelRoles[channel] ?? (channel.isPrivate ? nil : channel.target)
    }

    static func role(_ target: OutputTarget) -> OutputRole {
        switch target {
        case .program: .program
        case .stage: .stage
        case .broadcast: .broadcast
        }
    }

    private func mediaDidChange(_ status: NodeMediaSyncStatus) {
        let changed = status.files != media.files || status.report != media.report
        media = status
        locator.update(files: status.files)
        // TM.13: tệp nhạc hỏng đã bị cách ly (xoá khỏi bộ đệm) thì lần tải lại được phát thử; tệp vừa về thì phát ngay.
        brokenAudio = brokenAudio.filter { status.files[$0] != nil }
        if masterAudio?.state != nil, playingAudio == nil {
            applyAudio(crossfade: 0)
        }
        if changed {
            session?.send(.mediaChanged(available: status.available, plan: status.report))
        }
    }

    private func updateMediaSource() async {
        let endpoint = token == nil ? nil : session?.client.endpoint
        // TM.9: luồng Nguồn vào đi theo cùng máy chủ, cùng mã thiết bị với tải media.
        inputReceiver.setMaster(endpoint, token: endpoint == nil ? nil : token)
        guard let syncer else { return }
        await syncer.setSource(endpoint: endpoint, token: endpoint == nil ? nil : token)
    }

    // MARK: - Màn

    /// Cửa sổ máy con báo nó đang ở màn nào (màn ghép, màn chờ không phủ màn này khi máy có hơn một màn).
    func setControlWindow(_ window: NSWindow) {
        guard window !== controlWindow else {
            controlWindowShown()
            return
        }
        controlWindow = window
        let center = NotificationCenter.default
        for observer in windowObservers { center.removeObserver(observer) }
        windowObservers = [
            center.addObserver(forName: NSWindow.didChangeScreenNotification, object: window, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.refreshScreens() }
            },
            // Mở lại sau khi đóng (Dock, menu) hay được chọn: nâng mức lại, hỏi "Về chế độ đầy đủ?" nếu đang chờ.
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.controlWindowShown() }
            },
            // Hộp hỏi (sheet) của cửa sổ phải cùng mức với cửa sổ, kẻo nằm dưới màn ghép.
            center.addObserver(forName: NSWindow.willBeginSheetNotification, object: window, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated {
                    // Kiểu ghi rõ: `Task { }` là biểu thức duy nhất của closure thì trình biên dịch không chọn được
                    // `init` (CI-10).
                    let task: Task<Void, Never> = Task { @MainActor [weak self] in self?.applyControlLevel() }
                    _ = task
                }
            },
        ]
        refreshScreens()
        controlWindowShown()
    }

    private func controlWindowShown() {
        applyControlLevel()
        guard fullModeRequested, let window = controlWindow, window.isVisible else { return }
        fullModeRequested = false
        presentFullModeQuestion(on: window)
    }

    /// Màn chứa cửa sổ máy con đang có màn ghép, màn chờ, đầu ra hay Ảnh thử thì nâng cửa sổ (và hộp hỏi của nó) lên
    /// trên các lớp đó; không thì trả về mức thường. Máy một màn mở lên chỉ thấy màn ghép đen là vì thiếu bước này.
    private func applyControlLevel() {
        guard let window = controlWindow else { return }
        let covered = NodeScreenPlan.coversControl(
            screens, controlDisplayID: controlDisplayUUID, testPatternDisplays: testPatternOnScreens)
        let level: NSWindow.Level = covered ? Self.raisedControlLevel : .normal
        if window.level != level {
            window.level = level
            if covered, window.isVisible { window.orderFrontRegardless() }
            logger.notice("Cửa sổ máy con \(covered ? "nâng lên trên màn phủ" : "về mức thường", privacy: .public)")
        }
        if let sheet = window.attachedSheet, sheet.level != level { sheet.level = level }
    }

    /// Bấm biểu tượng trên Dock: đưa cửa sổ máy con ra trước, hay mở lại nếu bạn đã đóng nó.
    func showControlWindow() {
        NSApp.activate()
        if let window = controlWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            applyControlLevel()
        } else if let reopenControlWindow {
            reopenControlWindow()
        } else if let window = controlWindow {
            window.makeKeyAndOrderFront(nil)
            applyControlLevel()
        }
    }

    private var controlDisplayUUID: String? {
        controlWindow?.screen.flatMap(OutputRouter.uuid(of:))
    }

    private func restoreAssignment() {
        let saved = settings.value.nodeMode.lastAssignment
        guard !saved.isEmpty else { return }
        assignment = NodeAssignment(displays: saved)
        updateChannelRoles()
    }

    private func screensChanged() {
        outputs.refresh()
        sendDisplays()
        refreshScreens()
    }

    private func sendDisplays() {
        let list = outputs.displays.map { display in
            NodeDisplay(
                id: display.uuid, name: display.name,
                pixelSize: PixelSize(width: Double(display.pixelWidth), height: Double(display.pixelHeight)),
                refreshRate: Double(display.refreshRate))
        }
        guard list != sentDisplays else { return }
        sentDisplays = list
        session?.send(.displaysChanged(list))
    }

    /// Chia lại màn: đầu ra theo vai, màn ghép, màn chờ.
    private func refreshScreens() {
        let displays = outputs.displays
        let plan = NodeScreenPlan.plan(
            displayIDs: displays.map(\.uuid), controlDisplayID: controlDisplayUUID, phase: phase,
            hasCredentials: hasCredentials, assignment: assignment)
        if plan != screens { screens = plan }
        let wanted: [OutputAssignment] = displays.compactMap { display in
            guard case .output = plan[display.uuid], let role = renderRole(forDisplay: display.uuid) else { return nil }
            return OutputAssignment(displayUUID: display.uuid, role: Self.role(role), displayName: display.name)
        }
        if wanted != outputAssignments {
            outputAssignments = wanted
            outputs.refresh()
        }
        refreshCards()
        refreshTestPattern()
        drawCaptions()
        applyControlLevel()
    }

    private func refreshCards() {
        let displays = outputs.displays
        let left = pairingShownAt.map { Int((Self.pairingLifetime - Date().timeIntervalSince($0)).rounded(.up)) }
        var shown: [String: NodeScreenCard] = [:]
        for (index, display) in displays.enumerated() {
            guard let content = screens[display.uuid] else { continue }
            let node = NodeDisplay(
                id: display.uuid, name: display.name,
                pixelSize: PixelSize(width: Double(display.pixelWidth), height: Double(display.pixelHeight)))
            if let card = NodeModeText.card(
                content: content, nodeName: nodeName, display: node, index: index, count: displays.count,
                phase: phase, code: pairingCode, masterName: masterName, secondsLeft: left.map { max($0, 0) },
                lifetime: Self.pairingLifetime)
            {
                shown[display.uuid] = card
            }
        }
        cards.show(shown, screens: { [weak self] uuid in self?.outputs.screen(for: uuid) })
    }

    // MARK: - Nhịp 1 giây, sức khoẻ

    private func startTicking() {
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.now = Date()
                self.clock = self.session?.client.clock.estimate
                if self.pairingCode != nil { self.refreshCards() }
                if !self.testPattern.displays.isEmpty { self.refreshTestPattern() }
                self.checkCaptionExpiry()
                self.inputReceiver.tick()
                self.programAudio.tick()
                self.reportPresenting()
                self.refreshStatusBlock()
                if let due = self.audioCheckDue, NodeSession.now.uptime >= due {
                    self.audioCheckDue = nil
                    self.checkAudioDrift()
                }
            }
        }
    }

    private func watchStatistics(_ engine: RenderEngine) {
        let stream = engine.statistics
        statisticsTask = Task { [weak self] in
            for await statistics in stream {
                guard let self else { return }
                let outputs = statistics.outputs.filter { $0.id != OutputRouter.broadcastID }
                let fps =
                    outputs.isEmpty ? 0 : Double(outputs.map(\.framesPresented).reduce(0, +)) / Double(outputs.count)
                let dropped = outputs.map(\.droppedFrames).reduce(0, +)
                self.droppedFrames += dropped
                self.session?.send(.health(NodeHealthReport(framesPerSecond: fps, droppedFrames: dropped)))
            }
        }
    }

    // MARK: - Việc của người trực

    /// "Rời máy chủ này…": xoá mã thiết bị, về màn ghép. Máy chủ vẫn giữ máy này trong danh sách tới khi gỡ ở đó
    /// (giao thức chưa có lời "rời").
    func leaveMaster() {
        // TM.7: báo máy chủ để nó gỡ ngay thay vì báo mất liên lạc. Gửi một lần, có thời hạn, không chờ; máy chủ bản cũ
        // trả 404 cũng không sao.
        if let request = session?.client.leaveRequest() {
            let logger = logger
            Task.detached(priority: .utility) {
                let http = NodeHTTP()
                let reply = await http.send(request)
                http.invalidate()
                logger.notice(
                    "Báo rời máy chủ: \(reply.map { String($0.status) } ?? "không gửi được", privacy: .public)")
            }
        }
        standby.forget()
        standby.saveSeen(0)
        savedTerm = 0
        secured = false
        unverified = nil
        testPattern.clear()
        refreshTestPattern()
        dropCaptions()
        dropAudio()
        programAudio.setPhase(.searching)
        programAudio.setProgramAudio(nil)
        leaveHolding()
        sentPresenting = nil
        settings.value.nodeMode.wasFar = false
        keepAwake(false)
        inputReceiver.setMaster(nil, token: nil)
        cameraUplink.setUplinks(.none)
        session?.stop()
        session = nil
        token = nil
        masterID = nil
        pairingCode = nil
        pairingShownAt = nil
        assignment = NodeAssignment()
        settings.value.nodeMode.lastAssignment = [:]
        updateChannelRoles()
        phase = .searching
        Task {
            await NodeCredentialStore.clear()
            await self.updateMediaSource()
        }
        startSession(credentials: nil)
    }

    /// "Về chế độ đầy đủ…" (nút ở cửa sổ máy con và mục menu, ⇧⌘M): một đường hỏi chung. Cửa sổ đang đóng thì mở lại
    /// rồi hỏi khi nó hiện.
    func requestFullMode() {
        if let window = controlWindow, window.isVisible {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            presentFullModeQuestion(on: window)
        } else {
            fullModeRequested = true
            showControlWindow()
        }
    }

    private func presentFullModeQuestion(on window: NSWindow) {
        // Đang có hộp hỏi khác trên cửa sổ (hỏi rời máy chủ, hay hỏi này rồi): chỉ đưa cửa sổ ra trước.
        guard window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = NodeModeText.toFullTitle
        alert.informativeText = NodeModeText.toFullBody
        alert.addButton(withTitle: String(localized: "Thoát và mở lại"))
        let cancel = alert.addButton(withTitle: String(localized: "Huỷ"))
        cancel.keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            MainActor.assumeIsolated { self?.switchToFullMode() }
        }
        applyControlLevel()
    }

    /// Lưu chế độ đầy đủ rồi mở lại ứng dụng (sau khi bạn đồng ý ở ``requestFullMode()``).
    func switchToFullMode() {
        settings.value.appMode = .full
        settings.value.appModeChosen = true
        AppRelaunch.relaunch()
    }

    // MARK: - Máy dự phòng (TM.11)

    /// Trạng thái giao thức hiện tại, cho ``StandbyReplica`` dựng yêu cầu và đọc giờ máy chủ.
    var client: NodeClient? { session?.client }

    /// Máy này vừa thôi làm máy chính và đã nối được máy kia: bỏ dấu, và bỏ địa chỉ lấy từ dấu để lần sau tự tìm.
    private func finishReturn() {
        guard let marker = returnMarker else { return }
        returnMarker = nil
        logger.notice("Đã nối lại làm máy dự phòng, nhiệm kỳ \(marker.term, privacy: .public)")
        if let address = marker.address, address == settings.value.nodeMode.masterAddress {
            settings.value.nodeMode.masterAddress = ""
            manualAddress = ""
            session?.manualEndpoint = nil
        }
        // Còn xin lấy lại quyền điều khiển thì giữ dấu tới khi xong hay thôi, để mở lại giữa chừng vẫn nhớ.
        if standby.reclaim == nil {
            Task { await StandbyFiles.clearReturn() }
        }
    }

    /// Cửa sổ để gắn hộp hỏi; `nil` khi cửa sổ đang đóng.
    var sheetWindow: NSWindow? {
        controlWindow.flatMap { $0.isVisible && $0.attachedSheet == nil ? $0 : nil }
    }

    /// Hiện bảng báo lớn: đưa cửa sổ máy con ra trước, dời khỏi màn đang chiếu nếu còn màn trống, để không che hình hội
    /// chúng đang thấy.
    func presentStandbyAlert() {
        if let window = controlWindow, let uuid = controlDisplayUUID, isShowing(uuid),
            let free = outputs.displays.first(where: { !isShowing($0.uuid) }),
            let screen = outputs.screen(for: free.uuid)
        {
            let area = screen.visibleFrame
            window.setFrameOrigin(
                NSPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
        }
        showControlWindow()
    }

    private func isShowing(_ uuid: String) -> Bool {
        if case .output = screens[uuid] { return true }
        return false
    }

    /// Màn đang chiếu và vai của nó, để máy này lên làm máy chính vẫn ra đúng màn (mỗi vai một màn).
    var takeoverRoles: [(display: DisplayDescriptor, role: OutputRole)] {
        var used: Set<OutputTarget> = []
        var found: [(display: DisplayDescriptor, role: OutputRole)] = []
        for display in outputs.displays {
            guard let target = assignment.channel(for: display.uuid)?.target, target != .broadcast,
                used.insert(target).inserted
            else { continue }
            found.append((display: display, role: Self.role(target)))
        }
        return found
    }

    /// Bước cuối trước khi thoát: hẹn mở lại rồi thoát mà giữ hình. `false` khi không hẹn được (vẫn chạy tiếp).
    func relaunchForTakeover() -> Bool {
        // Màn chắn đang giữ hình thì chính nó mở lại; lời hẹn chậm hơn chỉ để phòng Màn chắn không mở được.
        let isHeld = curtain.isHolding
        if !isHeld { logger.warning("Màn chắn chưa sẵn sàng: màn có thể tối vài giây trong lúc mở lại") }
        guard AppRelaunch.schedule(delay: isHeld ? 3 : 0) else { return false }
        isRelaunchingForTakeover = true
        AppRelaunch.quit()
        return true
    }

    func takeoverCancelled() {
        isRelaunchingForTakeover = false
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginProblem = nil
        } catch {
            logger.warning("Đổi Tự mở khi đăng nhập lỗi: \(String(describing: error), privacy: .public)")
            launchAtLoginProblem =
                enabled
                ? String(
                    localized:
                        "Hệ thống chưa bật được tự mở. Bạn mở Cài đặt hệ thống › Chung › Mục đăng nhập để cho phép.")
                : String(localized: "Hệ thống chưa tắt được tự mở. Bạn tắt ở Cài đặt hệ thống › Chung › Mục đăng nhập.")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Cửa sổ máy con

    /// Máy này nối đường xa; lúc chưa nối lại được thì theo lần nối gần nhất.
    private var isFarNode: Bool {
        session?.client.link == .far || (hasCredentials && settings.value.nodeMode.wasFar)
    }

    /// Nhịp 1 giây: số cho khối tình trạng lớn; chỉ gán khi đổi để cửa sổ không vẽ lại vô ích.
    private func refreshStatusBlock() {
        var weak = false
        if isFarNode, let client = session?.client, let stats = client.linkStats(now: NodeSession.now) {
            let grade = linkGrade.update(stats, health: phase == .online ? .online : .offline, now: now)
            weak = phase == .online && grade == .weak
        } else {
            linkGrade = NodeLinkGradeTracker()
        }
        if isLinkWeak != weak { isLinkWeak = weak }
        let height = inputReceiver.lowestReceivingHeight
        if receivingHeight != height { receivingHeight = height }
        let lowered = inputReceiver.isPictureLowered
        if isPictureLowered != lowered { isPictureLowered = lowered }
        let delay = session?.client.playout.delayMs ?? 0
        if playoutMs != delay { playoutMs = delay }
    }

    /// Khối tình trạng lớn của máy đường xa (mẫu `node-window-audio-status`, `-weak`, `-lost`); `nil` với mạng nội bộ.
    var statusBlock: NodeStatusBlock? {
        guard hasCredentials else { return nil }
        var input = NodeStatusBlockInput(isFar: isFarNode, phase: phase)
        input.isWeak = isLinkWeak
        input.lostFor = lostSince.map { now.timeIntervalSince($0) } ?? 0
        input.isHolding = isHolding
        input.videoHeight = receivingHeight
        input.programAudio = programAudioReport
        input.playoutMs = playoutMs
        input.isPictureLowered = isPictureLowered
        return NodeModeText.statusBlock(input)
    }

    var windowText: NodeWindowText {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let isFar = isFarNode
        // Đường xa: giờ tới giây để đối chiếu với Nhật ký phòng phụ của máy chủ.
        let lostAt = lostSince.map {
            isFar ? NodeHostText.clockTime($0, timeZone: .current) : formatter.string(from: $0)
        }
        let retryIn = retryAt.map { max(Int($0.timeIntervalSince(now).rounded(.up)), 0) }
        var input = NodeWindowInput(
            nodeName: nodeName, phase: phase, hasCredentials: hasCredentials, masterName: masterName,
            masterHost: masterHost, lostSince: lostAt, retryIn: retryIn, clock: clock, media: media.report,
            manifestCount: manifestCount, appVersion: Self.appInfo.version, unreadableScenes: unreadableScenes,
            isFar: isFar)
        input.isWeak = isLinkWeak
        input.unverified = unverified
        return NodeModeText.window(input)
    }

    /// Màn đang cắm kèm nội dung, theo thứ tự trái sang phải.
    var screenRows: [(display: DisplayDescriptor, content: NodeScreenContent)] {
        outputs.displays.map { ($0, screens[$0.uuid] ?? .unused) }
    }

    /// Ô xem trước của một màn: vai dựng hình của kênh màn đó (kênh riêng mượn vai trống, TM.8).
    func previewLayer(forDisplay uuid: String) -> CALayer? {
        guard let role = renderRole(forDisplay: uuid) else { return nil }
        return engine?.previewLayer(for: Self.role(role))
    }

    /// "Cảnh: …" dưới tên vai của màn có Cảnh đầu ra riêng (mẫu `node-window-look`).
    func lookLine(forDisplay uuid: String) -> String? {
        NodeModeText.lookLine(look: assignment.looks[uuid], name: assignment.lookName(for: uuid))
    }

    var pairingCountdown: Int? {
        pairingShownAt.map { max(Int((Self.pairingLifetime - now.timeIntervalSince($0)).rounded(.up)), 0) }
    }
}

/// Mở lại ứng dụng (đổi chế độ). Chép cách của `VirtualCameraController.relaunch()`: `open` chạy sau khi ứng dụng
/// này thoát hẳn.
@MainActor enum AppRelaunch {
    static func relaunch(delay: Int = 0) {
        _ = schedule(delay: delay)
        quit()
    }

    /// Thoát từ vòng chạy của ứng dụng, không từ trong một việc của luồng chính: `terminate` chờ các việc đóng (cũng ở
    /// luồng chính) nên gọi từ trong đó là chờ lẫn nhau.
    static func quit() {
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    /// Hẹn mở lại ứng dụng sau khi bản này thoát hẳn, thêm `delay` giây. `false` khi không chạy được lệnh hẹn.
    static func schedule(delay: Int = 0) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Chờ bản đang chạy thoát hẳn (tối đa 20 giây: đóng tệp ghi hình), không thì `open` chỉ gọi lại bản sắp thoát.
        let script =
            "n=0; while kill -0 \"$1\" 2>/dev/null && [ $n -lt 100 ]; do sleep 0.2; n=$((n+1)); done; "
            + "sleep \"$2\"; /usr/bin/open \"$0\""
        process.arguments = [
            "-c", script, Bundle.main.bundleURL.path, "\(ProcessInfo.processInfo.processIdentifier)",
            "\(max(delay, 0))",
        ]
        do {
            try process.run()
            return true
        } catch {
            Logger(.node, "NodeMode").error("Không mở lại được: \(String(describing: error), privacy: .public)")
            return false
        }
    }
}
