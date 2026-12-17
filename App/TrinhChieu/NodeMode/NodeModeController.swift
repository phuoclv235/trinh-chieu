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

    let nodeName: String
    let outputs = OutputRouter()
    @ObservationIgnored let curtain = CurtainClient()
    @ObservationIgnored private(set) var engine: RenderEngine?
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let locator = NodeMediaLocator()
    @ObservationIgnored private let cards = NodeScreenCards()
    @ObservationIgnored private var session: NodeSession?
    @ObservationIgnored private var syncer: NodeMediaSyncer?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var mediaHTTP: NodeHTTP?
    @ObservationIgnored private var pendingManifest: MediaManifest?
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var pairingShownAt: Date?
    @ObservationIgnored private var outputAssignments: [OutputAssignment] = []
    @ObservationIgnored private var sentDisplays: [NodeDisplay]?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var statisticsTask: Task<Void, Never>?
    @ObservationIgnored private var screenObserver: (any NSObjectProtocol)?
    @ObservationIgnored private weak var controlWindow: NSWindow?
    @ObservationIgnored private var windowObserver: (any NSObjectProtocol)?
    @ObservationIgnored private let logger = Logger(.node, "NodeMode")

    /// Thời hạn mã ghép trên màn (bằng `NodeRegistry.Limits.requestLifetime` của máy chủ).
    static let pairingLifetime: TimeInterval = 300

    init(settings: SettingsStore) {
        self.settings = settings
        nodeName = NodeBridge.computerName
        launchAtLogin = SMAppService.mainApp.status == .enabled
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
            engine = try RenderEngine(mediaLocator: locator)
        } catch {
            logger.fault("Không tạo được lõi dựng hình: \(String(describing: error), privacy: .public)")
            stage = .failed(String(describing: error))
            return
        }
        self.engine = engine
        // Tiếng trên máy con: TM.7. Tới lúc đó máy con không phát tiếng video.
        engine.setAudioSilenced(true)
        curtain.onProblem = { [weak self] text in
            if let text { self?.logger.warning("Màn chắn: \(text, privacy: .public)") }
        }
        outputs.onDisplayOutputsChange = { [weak self] displays in self?.curtain.update(displays: displays) }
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
        stage = .running

        let credentials = await NodeCredentialStore.load()
        token = credentials?.token
        masterName = credentials?.masterName ?? settings.value.nodeMode.lastMasterName
        startSession(credentials: credentials)
        startTicking()
        await startMediaSync()
    }

    /// Thoát ứng dụng: ghi bộ đệm, đóng đầu ra. Gọi từ `AppDelegate`.
    func shutdown() async {
        tickTask?.cancel()
        statisticsTask?.cancel()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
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

    private func startSession(credentials: NodeCredentialStore.Credentials?) {
        let client = NodeClient(nodeID: nodeID(), name: nodeName, app: Self.appInfo)
        let session = NodeSession(client: client)
        session.onEffect = { [weak self] effect in self?.handle(effect) }
        self.session = session
        hasCredentials = credentials != nil
        session.send(.start(savedToken: credentials?.token, savedMasterID: credentials?.masterID))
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
            hasCredentials = true
            let name = session?.client.endpoint?.name ?? masterName
            masterName = name
            settings.value.nodeMode.lastMasterName = name
            let credentials = NodeCredentialStore.Credentials(token: token, masterID: masterID, masterName: name)
            Task { await NodeCredentialStore.save(credentials) }
            Task { await self.updateMediaSource() }
            refreshScreens()
        case .clearCredentials:
            token = nil
            hasCredentials = false
            Task { await NodeCredentialStore.clear() }
            Task { await self.updateMediaSource() }
            refreshScreens()
        case .manifestReceived(let manifest):
            manifestCount = manifest.items.count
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
            // "Khi máy chủ thoát" chưa có trong giao thức (TM.7): giữ khung cuối, NodeClient tự nối lại.
            logger.info("Máy chủ thoát có chủ ý; giữ khung cuối")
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
        case .reconnecting:
            if lostSince == nil { lostSince = Date() }
        default:
            break
        }
        Task { await updateMediaSource() }
        refreshScreens()
    }

    private func present(_ presented: NodePresentedScene) {
        guard let engine else { return }
        let role = Self.role(presented.target)
        engine.setScene(presented.scene, for: role)
        engine.setPreviewScene(presented.scene, for: role)
        unreadableScenes = session?.client.gate.unreadableSceneCount ?? 0
        guard let syncer else { return }
        let used = MediaManifestBuilder.mediaIDs(in: presented.scene)
        let urgent = session?.client.gate.missingMedia ?? presented.pendingMedia
        Task {
            await syncer.markUsed(used)
            await syncer.setUrgent(urgent)
        }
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
        if changed {
            session?.send(.mediaChanged(available: status.available, plan: status.report))
        }
    }

    private func updateMediaSource() async {
        guard let syncer else { return }
        let endpoint = token == nil ? nil : session?.client.endpoint
        await syncer.setSource(endpoint: endpoint, token: endpoint == nil ? nil : token)
    }

    // MARK: - Màn

    /// Cửa sổ máy con báo nó đang ở màn nào (màn ghép, màn chờ không phủ màn này khi máy có hơn một màn).
    func setControlWindow(_ window: NSWindow) {
        guard window !== controlWindow else { return }
        controlWindow = window
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeScreenNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshScreens() }
        }
        refreshScreens()
    }

    private var controlDisplayUUID: String? {
        controlWindow?.screen.flatMap(OutputRouter.uuid(of:))
    }

    private func restoreAssignment() {
        let saved = settings.value.nodeMode.lastAssignment
        guard !saved.isEmpty else { return }
        assignment = NodeAssignment(displays: saved)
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
            guard case .output(let target) = plan[display.uuid] else { return nil }
            return OutputAssignment(displayUUID: display.uuid, role: Self.role(target), displayName: display.name)
        }
        if wanted != outputAssignments {
            outputAssignments = wanted
            outputs.refresh()
        }
        refreshCards()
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
                self.session?.send(.health(NodeHealthReport(framesPerSecond: fps, droppedFrames: dropped)))
            }
        }
    }

    // MARK: - Việc của người trực

    /// "Rời máy chủ này…": xoá mã thiết bị, về màn ghép. Máy chủ vẫn giữ máy này trong danh sách tới khi gỡ ở đó
    /// (giao thức chưa có lời "rời").
    func leaveMaster() {
        session?.stop()
        session = nil
        token = nil
        pairingCode = nil
        pairingShownAt = nil
        assignment = NodeAssignment()
        settings.value.nodeMode.lastAssignment = [:]
        phase = .searching
        Task {
            await NodeCredentialStore.clear()
            await self.updateMediaSource()
        }
        startSession(credentials: nil)
    }

    /// "Về chế độ đầy đủ…": lưu chế độ rồi mở lại ứng dụng.
    func switchToFullMode() {
        settings.value.appMode = .full
        settings.value.appModeChosen = true
        AppRelaunch.relaunch()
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
                ? "Hệ thống chưa bật được tự mở. Bạn mở Cài đặt hệ thống › Chung › Mục đăng nhập để cho phép."
                : "Hệ thống chưa tắt được tự mở. Bạn tắt ở Cài đặt hệ thống › Chung › Mục đăng nhập."
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Cửa sổ máy con

    var windowText: NodeWindowText {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let retryIn = retryAt.map { max(Int($0.timeIntervalSince(now).rounded(.up)), 0) }
        return NodeModeText.window(
            NodeWindowInput(
                nodeName: nodeName, phase: phase, hasCredentials: hasCredentials, masterName: masterName,
                masterHost: masterHost, lostSince: lostSince.map(formatter.string(from:)), retryIn: retryIn,
                clock: clock, media: media.report, manifestCount: manifestCount, appVersion: Self.appInfo.version,
                unreadableScenes: unreadableScenes))
    }

    /// Màn đang cắm kèm nội dung, theo thứ tự trái sang phải.
    var screenRows: [(display: DisplayDescriptor, content: NodeScreenContent)] {
        outputs.displays.map { ($0, screens[$0.uuid] ?? .unused) }
    }

    func previewLayer(for target: OutputTarget) -> CALayer? {
        engine?.previewLayer(for: Self.role(target))
    }

    var pairingCountdown: Int? {
        pairingShownAt.map { max(Int((Self.pairingLifetime - now.timeIntervalSince($0)).rounded(.up)), 0) }
    }
}

/// Mở lại ứng dụng (đổi chế độ). Chép cách của `VirtualCameraController.relaunch()`: `open` chạy sau khi ứng dụng
/// này thoát hẳn.
@MainActor enum AppRelaunch {
    static func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundleURL.path]
        do {
            try process.run()
        } catch {
            Logger(.node, "NodeMode").error("Không mở lại được: \(String(describing: error), privacy: .public)")
        }
        NSApp.terminate(nil)
    }
}
