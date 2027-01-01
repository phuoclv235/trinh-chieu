import ControlWeb
import CoreGraphics
import CoreModel
import Foundation
import LibraryStore
import LocalWeb
import NodeSync
import Observation
import RenderEngine
import SystemConfiguration
import os

/// Máy chủ của Máy con (TM.5): gắn `NodeRouter` vào máy chủ web chung (``LocalWebHost``, đường `/node/…`), quảng bá
/// Bonjour `_trinhchieu-node._tcp`, chép cảnh đầu ra cho `NodeHub`, lập Danh sách cần có, phục vụ tệp media ở hàng
/// đợi riêng, cất danh sách máy con đã ghép trong Keychain, báo cảnh báo qua ``WarningCenter``.
///
/// Mặc định tắt (`AppSettings.nodeHost.enabled`): không mở `/node/`, không quảng bá. Lỗi của một máy con hay một tệp
/// chỉ làm hỏng phần của nó; luồng chính chỉ chép cảnh (đẩy vào hộp thư giữ bản mới nhất) và đọc tình trạng mỗi giây.
@MainActor @Observable final class NodeBridge {
    struct ApprovalNote: Equatable {
        var text: String
        var isError: Bool
    }

    private(set) var isRunning = false
    /// Dòng của từng máy con đã ghép (Cài đặt › Máy con, bảng nhỏ trên thanh công cụ). Khi tắt là bản đọc từ Keychain.
    private(set) var rows: [NodeRow] = []
    /// Máy con đang xin ghép.
    private(set) var pending: [NodePairingRequestInfo] = []
    /// Cảnh báo đã qua ân hạn khởi động.
    private(set) var activeWarnings: [NodeWarning] = []
    /// Tình trạng theo máy con (cho Kiểm tra trước giờ).
    private(set) var statuses: [NodeID: NodeStatus] = [:]
    /// Danh sách cần có hiện tại.
    private(set) var manifest: MediaManifest?
    /// Danh sách máy con lưu trong Keychain đọc không được (đã báo nhẹ, coi như chưa ghép).
    private(set) var archiveUnreadable = false
    /// Keychain chưa trả danh sách đã ghép (quá hạn, macOS đang hỏi quyền; C4): đọc lại mỗi ``archiveRetryTicks`` giây,
    /// trong lúc đó máy con đã ghép nhận `503` chờ (không phải ghép lại) và không ghi đè danh sách cũ.
    private(set) var archiveUnavailable = false
    private static let archiveRetryTicks = 15
    /// Lời báo sau khi gõ mã, theo yêu cầu ghép.
    private(set) var approvalNotes: [UUID: ApprovalNote] = [:]
    /// Tên máy chủ máy con thấy.
    private(set) var masterName = NodeBridge.computerName
    /// Ảnh thử đang bật trên màn nào của máy con nào (TM.7); tự tắt sau 30 giây.
    private(set) var testPatterns = NodeTestPatternSchedule()
    /// Tên nguồn trên cảnh của máy con bị bỏ vì quá 4 nguồn (TM.9, mẫu `settings-inputs-over`).
    private(set) var heldInputNames: [String] = []
    /// Camera máy con đang được cần mà chưa gửi về được, kèm lý do (TM.12; thẻ camera "Máy con mất liên lạc").
    private(set) var uplinkHeld: [InputSourceID: NodeUplinkHoldReason] = [:]
    /// Camera máy con trong kế hoạch gửi về (TM.12).
    private(set) var uplinkSending: Set<InputSourceID> = []
    /// Kênh riêng (vai gốc + Cảnh đầu ra riêng, TM.8) đang được gán trên mọi máy con; tối đa 4.
    private(set) var usedPrivateChannels: Set<NodeChannel> = []
    /// Ảnh nhỏ của từng kênh cho ô màn ở Cài đặt › Máy con (xem trước = đầu ra), chỉ dựng khi thẻ đang mở.
    private(set) var thumbnails: [NodeChannel: CGImage] = [:]
    /// Thẻ Cài đặt › Máy con đang mở: dựng ảnh nhỏ của các kênh.
    @ObservationIgnored var thumbnailsWanted = false {
        didSet { if thumbnailsWanted { refreshThumbnails() } }
    }

    /// Máy dự phòng nhìn từ máy chính (TM.11): vai, nhịp tim, bản sao, chuyển quyền, hộp hỏi khi máy khác cầm quyền.
    let standby = StandbyHostController()

    @ObservationIgnored private var router: NodeRouter?
    @ObservationIgnored private weak var host: LocalWebHost?
    @ObservationIgnored private var throttle: NodeMediaThrottle?
    /// Máy con đường xa (TM.14): hãm chép media riêng từng máy, tốc độ đang gửi, giá trị khoá thử đã báo sai.
    @ObservationIgnored private var farThrottle: NodeFarMediaThrottle?
    @ObservationIgnored private var sendLedger: NodeSendLedger?
    @ObservationIgnored private var reportedRangesField: String?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var publisher: Task<Void, Never>?
    @ObservationIgnored private var publications: AsyncStream<OutputPush>.Continuation?
    /// "Đổi đồng khung" (TM.7b): mốc áp không lùi cho cảnh giao cho đầu ra.
    @ObservationIgnored private var frameSync = NodeHostFrameSync()
    @ObservationIgnored private var lastPublication: ScenePublication?
    /// Phụ đề lớp hiệu ứng (TM.10): gói gửi gần nhất (bỏ gói trùng liên tiếp) và hộp thư giữ bản mới nhất tới `NodeHub`.
    @ObservationIgnored private var lastCaptions: NodeCaptions?
    @ObservationIgnored private var captionsTask: Task<Void, Never>?
    @ObservationIgnored private var captionsMailbox: AsyncStream<CaptionsPush>.Continuation?
    /// Nhạc nền (TM.13): nơi nhận lớp Âm thanh bọc bộ phát thật, hộp thư giữ bản mới nhất tới `NodeHub`.
    @ObservationIgnored private var audioForwarder: NodeAudioForwarder?
    @ObservationIgnored private var audioTask: Task<Void, Never>?
    @ObservationIgnored private var audioMailbox: AsyncStream<NodeAudio>.Continuation?
    /// Cảnh đầu ra riêng (TM.8): bộ dựng cảnh kênh riêng (luồng chính, như bộ dựng chính), cảnh vừa dựng, hộp thư tới
    /// `NodeHub`, vùng phụ đề theo Cảnh, tên Cảnh (kể cả tên lần cuối của Cảnh đã xoá), ảnh nhỏ.
    @ObservationIgnored private weak var environment: AppEnvironment?
    @ObservationIgnored private let lookScenes = NodeLookScenes()
    @ObservationIgnored private var lookOutputs: [NodeChannel: NodeLookScenes.Output] = [:]
    @ObservationIgnored private var lookTask: Task<Void, Never>?
    @ObservationIgnored private var lookMailbox: AsyncStream<LookPush>.Continuation?
    @ObservationIgnored private var lookPlacements: [UUID: NodeCaptions.Placement] = [:]
    @ObservationIgnored private var lookNames: [UUID: String]?
    @ObservationIgnored private var knownLookNames: [UUID: String] = [:]
    @ObservationIgnored private var lookNamesRevision: Int?
    @ObservationIgnored private var lookProblems: [WarningCenter.NodeProblem] = []
    @ObservationIgnored private var thumbnailScenes: [NodeChannel: RenderScene] = [:]
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    @ObservationIgnored private weak var warnings: WarningCenter?
    @ObservationIgnored private var gate = NodeWarningGate(startedAt: Date())
    @ObservationIgnored private var savedArchive = NodeRegistryArchive()
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var manifestInputs: ManifestInputs?
    @ObservationIgnored private var manifestBuiltAt = Date.distantPast
    @ObservationIgnored private var manifestTask: Task<Void, Never>?
    @ObservationIgnored private var manifestDirty = false
    @ObservationIgnored private var fontsKey: FontsKey?
    @ObservationIgnored private var fonts: [String] = []
    @ObservationIgnored private var mediaURL: (@Sendable (MediaID) -> URL?)?
    @ObservationIgnored private let logger = Logger(.node, "NodeBridge")
    /// Chuyển tiếp Nguồn vào sang máy con (TM.9): bộ nén ở hàng đợi riêng, kế hoạch trước, nhịp khung, cảnh báo nhẹ.
    @ObservationIgnored private var relay: NodeInputRelay?
    @ObservationIgnored private var relayPlan: [InputSourceID] = []
    @ObservationIgnored private var relayRate = NodeInputRateGovernor()
    @ObservationIgnored private var inputProblems: [WarningCenter.NodeProblem] = []
    /// Hình đường xa (TM.17): bộ nén thứ hai của mỗi nguồn, bộ chọn bậc, nguồn đang gửi từng máy con đường xa cho dòng "Hình
    /// gửi đi", máy con đang bị đường truyền ép dưới mức đầu.
    @ObservationIgnored private var farRelay: NodeFarInputRelay?
    @ObservationIgnored private var farPlanner = NodeFarInputPlanner()
    @ObservationIgnored private var pictureParts: [NodeID: [NodeHostText.PictureEntry]] = [:]
    @ObservationIgnored private var reducedPictures: Set<NodeID> = []
    /// Camera máy con gửi về (TM.12): bên nhận, nhu cầu từ `CaptureSourcesController`, kế hoạch đang áp, máy con đang
    /// có `uplinks` không rỗng, mã đã nhận nhu cầu (gỡ khỏi hub khi thôi cần), mốc bắt đầu bị giữ, cảnh báo.
    @ObservationIgnored private var uplinkReceiver: NodeUplinkReceiver?
    @ObservationIgnored private var uplinkDemand: [NodeUplinkDemand] = []
    @ObservationIgnored private var uplinkPlan = NodeUplinkPlan()
    @ObservationIgnored private var uplinkNodes: Set<NodeID> = []
    @ObservationIgnored private var uplinkKnown: Set<InputSourceID> = []
    @ObservationIgnored private var uplinkHeldSince: [InputSourceID: Date] = [:]
    @ObservationIgnored private var uplinkProblems: [WarningCenter.NodeProblem] = []
    /// Phần kế hoạch chuyển tiếp của từng máy con đang nối (tên nguồn đang nhận, tên nguồn giữ hình cũ), cho dòng
    /// "Nguồn vào" (mẫu `settings-inputs`).
    @ObservationIgnored private var relayParts: [NodeID: (received: [String], held: [String])] = [:]

    /// Tiếng chương trình gửi máy con (TM.15): bộ thu và nén, máy con có lựa chọn tiếng riêng đã báo hub, thiết bị thu vắng
    /// từ lúc nào, cảnh báo.
    @ObservationIgnored private var programAudio: NodeProgramAudioSender?
    /// Bản sao của ``programAudioStatus`` cho giao diện (bộ gửi đổi tình trạng trên hàng đợi riêng).
    private(set) var programAudioShown = NodeProgramAudioHostStatus.off
    /// Mức độ trễ trước khi Hệ thống tự tăng vì đường yếu ("tự tăng từ 1,0 vì đường rung"); bỏ khi đường tốt lại.
    @ObservationIgnored private var playoutRaisedFrom: [NodeID: Int] = [:]
    @ObservationIgnored private var nodesWithOwnOptions: Set<NodeID> = []
    @ObservationIgnored private var programAudioMissingSince: Date?
    @ObservationIgnored private var programAudioProblems: [WarningCenter.NodeProblem] = []
    /// Độ trễ phát của máy con đường xa (TM.16): bộ đề nghị theo đường truyền của từng máy.
    @ObservationIgnored private var playoutPlanner = NodePlayoutPlanner()
    /// Phòng phụ (TM.18, mẫu TM.18m), cho giao diện: nhật ký các buổi, kết quả từng phòng, lúc thử gần nhất, đang thử.
    private(set) var farRoomJournal = NodeServiceJournalBook()
    private(set) var farRoomReport: [NodeFarRoomMonitor.Room] = []
    private(set) var farRoomProbedAt: Date?
    private(set) var isProbingFarRooms = false
    /// Tấm Kiểm tra đang mở: mục "Phòng phụ" cập nhật mỗi giây.
    @ObservationIgnored var farRoomReportWanted = false
    @ObservationIgnored private var farRoomRevision = 0
    /// Nhật ký và số liệu kiểm tra, Trang chờ đặt bằng khoá thử, lượt thử đang chạy, màn đang bật Ảnh thử vì lượt thử, việc
    /// canh LIVE trong lúc phát bíp.
    @ObservationIgnored private let farRooms = NodeFarRoomMonitor()
    @ObservationIgnored private var holdingTest: NodeHoldingPage?
    @ObservationIgnored private var holdingKey: HoldingKey?
    @ObservationIgnored private var farRoomProbe: NodeFarRoomProbe?
    @ObservationIgnored private var probePatterns: [NodeID: [String]] = [:]
    @ObservationIgnored private var toneGuard: Task<Void, Never>?

    /// Hàng đợi đọc thông tin tệp cho Danh sách cần có (ổ NAS chậm không giữ luồng chính hay luồng của Swift
    /// Concurrency).
    nonisolated private static let factsQueue = DispatchQueue(label: "app.trinhchieu.node.manifest", qos: .utility)
    /// Danh sách cần có dựng lại ít nhất chừng này giây một lần (tệp đổi trên đĩa).
    nonisolated static let manifestRefresh: TimeInterval = 30

    /// Bản Hệ thống của máy chủ (so với máy con).
    nonisolated static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    /// Tên máy (Cài đặt hệ thống › Chung › Giới thiệu).
    nonisolated static var computerName: String {
        let name = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? ""
        return name.isEmpty ? String(localized: "Máy chủ") : name
    }

    // MARK: - Bật tắt

    /// Bật máy con nếu Cài đặt › Máy con đang bật (lúc mở ứng dụng).
    func startIfEnabled(_ environment: AppEnvironment, mediaURL: @escaping @Sendable (MediaID) -> URL?) {
        self.mediaURL = mediaURL
        guard environment.settings.value.nodeHost.enabled else {
            loadStoredForDisplay(environment)
            return
        }
        start(environment)
    }

    /// Công tắc "Cho máy con nhận cảnh": lưu và bật hoặc tắt ngay.
    func setEnabled(_ enabled: Bool, environment: AppEnvironment) {
        environment.settings.value.nodeHost.enabled = enabled
        if enabled {
            start(environment)
        } else {
            stop()
            loadStoredForDisplay(environment)
        }
    }

    /// "Chép cả thư viện media": Danh sách cần có dựng lại ở nhịp kế.
    func setCopyWholeLibrary(_ value: Bool, environment: AppEnvironment) {
        environment.settings.value.nodeHost.copyWholeLibrary = value
        manifestDirty = true
    }

    /// "Tiếng cho máy con mới ghép" (TM.15, mẫu TM.14m; mặc định tắt). Máy đã ghép mà chưa chọn riêng thì giữ lựa chọn
    /// đang dùng: đổi ô này không làm phòng nào bỗng có tiếng hay mất tiếng.
    func setAudioSource(_ value: NodeAudioSource, environment: AppEnvironment) {
        let settings = environment.settings.value.nodeHost
        guard value != settings.audioSource else { return }
        environment.settings.value.nodeHost.audioSourceByNode = settings.audioSources(frozenFor: rows.map(\.id))
        environment.settings.value.nodeHost.audioSource = value
        pushOptions(environment)
    }

    /// Dòng "Tiếng" của một máy con (TM.15); `nil` là theo lựa chọn chung.
    func setAudioSource(_ value: NodeAudioSource?, node nodeID: NodeID, environment: AppEnvironment) {
        environment.settings.value.nodeHost.audioSourceByNode[nodeID] = value
        pushOptions(environment)
        reattachRows(environment)
    }

    // MARK: - Tiếng chương trình (TM.15)

    /// Tình trạng gửi tiếng chương trình.
    var programAudioStatus: NodeProgramAudioHostStatus { programAudio?.status ?? .off }

    /// Công tắc "Gửi tiếng chương trình": lưu, báo máy con, mở hay đóng bộ thu ngay.
    func setProgramAudioOn(_ value: Bool, environment: AppEnvironment) {
        environment.settings.value.nodeHost.programAudioOn = value
        logger.notice("Gửi tiếng chương trình: \(value ? "bật" : "tắt", privacy: .public)")
        refreshProgramAudioSoon(environment, expected: value ? .starting : .off)
        guard let router, let programAudio else { return }
        programAudio.setRoute(programAudioRoute(environment))
        programAudio.setOn(value)
        Task { await router.hub.setProgramAudio(NodeProgramAudio(on: value)) }
    }

    /// ⌘K, phím gán được, remote web: đổi công tắc. `false` khi máy con chưa bật (không có gì để gửi).
    @discardableResult
    func toggleProgramAudio(_ environment: AppEnvironment) -> Bool {
        guard isRunning else { return false }
        setProgramAudioOn(!environment.settings.value.nodeHost.programAudioOn, environment: environment)
        return true
    }

    /// "Lấy tiếng từ": `uid` và `pair` `nil` là dùng chung với "Tiếng gửi lên Zoom". Đang gửi thì đổi nguồn ngay.
    func setProgramAudioSource(uid: String?, pair: ChannelPair?, environment: AppEnvironment) {
        environment.settings.value.nodeHost.programAudioDeviceUID = uid
        environment.settings.value.nodeHost.programAudioPair = pair
        programAudio?.setRoute(programAudioRoute(environment))
        refreshProgramAudioSoon(environment, expected: nil)
    }

    /// Thanh mức của nguồn đang thu; `nil` khi máy con tắt.
    var programAudioMeter: NodeAudioLevelMeter? { programAudio?.meter }

    /// Đưa tình trạng của bộ gửi lên giao diện. Vừa bấm công tắc thì hiện ngay tình trạng sắp tới rồi đọc lại sau 0,3
    /// giây, không chờ nhịp 1 giây.
    private func refreshProgramAudioSoon(_ environment: AppEnvironment, expected: NodeProgramAudioHostStatus?) {
        guard isRunning else { return }
        if let expected { programAudioShown = expected }
        reattachRows(environment)
        Task { [weak self, weak environment] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, let environment else { return }
            self.showProgramAudio()
            self.reattachRows(environment)
        }
    }

    private func showProgramAudio() {
        let status = programAudioStatus
        if status != programAudioShown { programAudioShown = status }
    }

    /// Dựng lại các dòng "Mạng", "Độ trễ phát", "Tiếng" từ tình trạng đã có, để bấm là thấy ngay.
    private func reattachRows(_ environment: AppEnvironment) {
        let next = rows.map { attachRemote($0, status: statuses[$0.id], settings: environment.settings.value.nodeHost) }
        if next != rows { rows = next }
    }

    private func attachRemote(_ row: NodeRow, status: NodeStatus?, settings: NodeHostSettings) -> NodeRow {
        var row = row
        var setting = settings.playoutByNode[row.id]
        if let test = NodeHostSettings.playoutTestDelayMs {
            setting = NodePlayoutSetting(mode: .manual, delayMs: test)
        }
        row.attachRemote(status: status, setting: setting, raisedFrom: playoutRaisedFrom[row.id])
        row.attachAudio(
            source: settings.audioSource(for: row.id), host: programAudioShown, report: status?.report?.programAudio)
        // TM.17: "Hình gửi đi".
        row.attachPicture(setting: settings.pictureRateByNode[row.id], sources: pictureParts[row.id] ?? [])
        guard row.isFar else { return row }
        // TM.18m: "Đang phát", "Trang chờ", "Gần đây", hộp mất liên lạc.
        let page = NodeHoldingPage.effective(holdingTest ?? settings.holdingByNode[row.id], link: .far)
        let library = environment?.library
        let info = page.mediaID.flatMap { library?.media[$0] }
        let now = Date()
        row.attachFarRoom(
            status: status,
            holding: NodeRow.Holding(
                page: page, mediaName: info?.originalName,
                isMissing: page.mediaID != nil && library != nil && info == nil),
            recent: farRooms.recent(for: row.id, holding: page, now: now), now: now)
        return row
    }

    private func programAudioRoute(_ environment: AppEnvironment) -> NodeProgramAudioSender.Route {
        NodeProgramAudioSender.Route(
            settings: environment.settings.value.nodeHost, zoom: environment.zoomSend.audioCapture.route)
    }

    /// Nhịp 1 giây: nguồn theo cài đặt (kể cả khi đổi "Tiếng gửi lên Zoom"), công tắc trên hub, cảnh báo thiết bị vắng.
    private func updateProgramAudio(_ environment: AppEnvironment, router: NodeRouter, now: Date) async {
        guard let sender = programAudio else { return }
        let isOn = environment.settings.value.nodeHost.programAudioOn
        sender.setRoute(programAudioRoute(environment))
        await router.hub.setProgramAudio(NodeProgramAudio(on: isOn))
        guard programAudio === sender else { return }
        showProgramAudio()
        if sender.status == .noDevice {
            let since = programAudioMissingSince ?? now
            programAudioMissingSince = since
            // Ân hạn 15 giây như cảnh báo máy con.
            programAudioProblems =
                now.timeIntervalSince(since) < 15
                ? []
                : [
                    WarningCenter.NodeProblem(
                        key: "node-program-audio-device", message: NodeHostText.programAudioDeviceWarning)
                ]
        } else {
            programAudioMissingSince = nil
            programAudioProblems = []
        }
    }

    // MARK: - Độ trễ phát (TM.16)

    /// "Độ trễ phát" của một máy con đường xa: lưu và áp ngay khi chỉnh tay; tự chỉnh thì nhịp kế quyết định.
    func setPlayout(_ value: NodePlayoutSetting, node nodeID: NodeID, environment: AppEnvironment) {
        environment.settings.value.nodeHost.playoutByNode[nodeID] = value
        playoutRaisedFrom[nodeID] = nil
        reattachRows(environment)
        guard let router, value.mode == .manual, value.delayMs > 0, NodeHostSettings.playoutTestDelayMs == nil else {
            return
        }
        Task { await router.hub.setPlayout(NodePlayout(delayMs: value.delayMs), for: nodeID) }
    }

    /// "Hình gửi đi" của một máy con đường xa (TM.17): lưu; nhịp kế áp trần mới.
    func setPictureRate(_ value: NodeFarRateSetting, node nodeID: NodeID, environment: AppEnvironment) {
        environment.settings.value.nodeHost.pictureRateByNode[nodeID] = value == .automatic ? nil : value
        reattachRows(environment)
    }

    /// Trước khi mở đường: đưa mức đã lưu cho hub, để lời chào đầu tiên của máy con đường xa đã mang đúng độ trễ. Hub bỏ
    /// qua máy con mạng nội bộ.
    private func restorePlayouts(_ environment: AppEnvironment, router: NodeRouter) async {
        let nodes = await router.registry.nodes.map(\.id)
        let changes = NodePlayoutPlanner.restore(
            nodes: nodes, settings: environment.settings.value.nodeHost.playoutByNode,
            testDelayMs: NodeHostSettings.playoutTestDelayMs)
        for change in changes {
            await router.hub.setPlayout(NodePlayout(delayMs: change.delayMs), for: change.nodeID)
        }
    }

    /// Mỗi 5 giây (hay ngay khi có máy con đường xa chưa được đặt): chọn độ trễ theo đường truyền đo được, lưu theo máy
    /// con. Đang LIVE thì chỉ tăng (``NodePlayoutAdvisor``). Không có máy con đường xa thì không làm gì.
    private func updatePlayouts(_ environment: AppEnvironment, router: NodeRouter, ticks: Int, now: Date) async {
        let nodes = statuses.values.map { NodePlayoutPlanner.Node(status: $0) }
        guard ticks % 5 == 0 || playoutPlanner.needsFirstDelay(nodes) else { return }
        let changes = playoutPlanner.plan(
            nodes: nodes, settings: environment.settings.value.nodeHost.playoutByNode,
            testDelayMs: NodeHostSettings.playoutTestDelayMs, isLive: environment.settings.value.mainOutputAttached,
            now: now)
        for change in changes {
            if let setting = change.setting {
                environment.settings.value.nodeHost.playoutByNode[change.nodeID] = setting
            }
            if change.reason == .weakLink, playoutRaisedFrom[change.nodeID] == nil, let previous = change.previousMs {
                playoutRaisedFrom[change.nodeID] = previous
            }
            let reason = change.reason == .weakLink ? " (đường yếu)" : ""
            logger.notice(
                "Độ trễ phát của một máy con đường xa: \(change.delayMs, privacy: .public) ms\(reason, privacy: .public)"
            )
        }
        for change in changes {
            await router.hub.setPlayout(NodePlayout(delayMs: change.delayMs), for: change.nodeID)
        }
    }

    // MARK: - Phòng phụ (TM.18)

    private struct HoldingKey: Equatable {
        var media: String?
        var seconds: Int?
        var revision: Int
        var mediaCount: Int?
    }

    /// Dòng "Trang chờ" của một máy con đường xa: lưu, báo máy con ngay; tệp mới vào Danh sách cần có ở nhịp kế.
    func setHolding(_ value: NodeHoldingPage, node nodeID: NodeID, environment: AppEnvironment) {
        environment.settings.value.nodeHost.holdingByNode[nodeID] = value
        logger.notice("Trang chờ của một phòng phụ: sau \(value.afterSeconds, privacy: .public) giây")
        pushOptions(environment)
        reattachRows(environment)
    }

    /// Khoá thử ``NodeHostSettings/holdingMediaKey`` đang thắng: ô chọn không có tác dụng.
    var isHoldingForced: Bool { holdingTest != nil }

    /// Mỗi giây: Trang chờ theo khoá thử, nhật ký, lượt "Thử phòng phụ". Không có máy con đường xa thì chỉ đọc khoá thử.
    private func updateFarRooms(_ environment: AppEnvironment, router: NodeRouter, now: Date) async {
        refreshHoldingTest(environment)
        let far = statuses.values.filter { $0.link == .far }.sorted { $0.nodeID < $1.nodeID }
        let asked = NodeHostSettings.takeFarRoomProbeRequest()
        guard !far.isEmpty || farRooms.isActive else {
            if asked { logger.notice("Thử phòng phụ: chưa có máy con đường xa nào") }
            return
        }
        let ids = Set(far.map(\.nodeID))
        let paired = await router.registry.nodes.filter { ids.contains($0.id) }
        var playouts: [NodeID: NodePlayout] = [:]
        for id in ids {
            playouts[id] = await router.hub.currentPlayout(for: id)
        }
        guard self.router === router else { return }
        let live = environment.settings.value.mainOutputAttached
        let saved = environment.settings.value.nodeHost.holdingByNode
        var holdings: [NodeID: NodeHoldingPage] = [:]
        for id in ids {
            holdings[id] = holdingTest ?? saved[id]
        }
        farRooms.update(far: far, nodes: paired, playouts: playouts, holding: holdings, live: live, now: now)
        if asked { startFarRoomProbe(paired, live: live, hub: router.hub, now: now) }
        stepFarRoomProbe(environment, far: far, live: live, hub: router.hub, now: now)
        if farRoomReportWanted { refreshFarRoomReport(environment, noting: false, now: now) }
        showFarRoomJournal()
    }

    /// Đưa nhật ký lên giao diện khi có gì mới.
    private func showFarRoomJournal() {
        guard farRooms.revision != farRoomRevision else { return }
        farRoomRevision = farRooms.revision
        farRoomJournal = farRooms.book
    }

    /// Khoá thử hay thư viện đổi thì tra lại; Trang chờ đổi thì báo máy con đường xa và dựng lại Danh sách cần có.
    private func refreshHoldingTest(_ environment: AppEnvironment) {
        let key = HoldingKey(
            media: NodeHostSettings.holdingTestMedia, seconds: NodeHostSettings.holdingTestSeconds,
            revision: environment.contentRevision, mediaCount: environment.library?.media.count)
        guard key != holdingKey else { return }
        holdingKey = key
        let library = key.media == nil ? [] : (environment.library.map { Array($0.media.values) } ?? [])
        let next = NodeHoldingPage.testValue(key.media, seconds: key.seconds, library: library)
        guard next != holdingTest else { return }
        holdingTest = next
        logger.notice("Khoá thử Trang chờ của phòng phụ: \(next == nil ? "đã bỏ" : "đang dùng", privacy: .public)")
        pushOptions(environment)
    }

    /// Nút "Thử phòng phụ" ở Kiểm tra trước buổi nhóm. Đang LIVE hay đang thử thì không làm gì.
    func probeFarRooms(_ environment: AppEnvironment) {
        guard let router, !isProbingFarRooms, !environment.settings.value.mainOutputAttached else { return }
        let ids = Set(statuses.values.filter { $0.link == .far }.map(\.nodeID))
        Task { [weak self, weak environment] in
            let paired = await router.registry.nodes.filter { ids.contains($0.id) }
            guard let self, let environment, self.router === router else { return }
            self.startFarRoomProbe(
                paired, live: environment.settings.value.mainOutputAttached, hub: router.hub, now: Date())
        }
    }

    /// Một lượt thử (nút, hay khoá ``NodeHostSettings/farRoomProbeKey``): Ảnh thử trên các màn đã gán, bíp, 30 giây.
    private func startFarRoomProbe(_ nodes: [PairedNode], live: Bool, hub: NodeHub, now: Date) {
        guard !live else {
            logger.notice("Thử phòng phụ: đang LIVE nên không thử")
            return
        }
        guard farRoomProbe == nil, !nodes.isEmpty else { return }
        isProbingFarRooms = true
        farRoomProbe = NodeFarRoomProbe(nodes: Set(nodes.map(\.id)), now: now)
        probePatterns = [:]
        logger.notice("Thử phòng phụ: bắt đầu, \(nodes.count, privacy: .public) máy con")
        for node in nodes {
            var pattern: NodeTestPattern?
            for display in node.assignment.displays.keys.sorted()
            where !testPatterns.isOn(node.id, display: display, now: now) {
                pattern = testPatterns.toggle(node.id, display: display, now: now)
                if testPatterns.isOn(node.id, display: display, now: now) {
                    probePatterns[node.id, default: []].append(display)
                }
            }
            guard let pattern else { continue }
            let id = node.id
            Task { await hub.setTestPattern(pattern, for: id) }
        }
    }

    private func stepFarRoomProbe(
        _ environment: AppEnvironment, far: [NodeStatus], live: Bool, hub: NodeHub, now: Date
    ) {
        guard var probe = farRoomProbe else { return }
        guard !live else {
            logger.notice("Thử phòng phụ: LIVE vừa bật, dừng thử")
            cancelFarRoomProbe(hub: hub, now: now)
            return
        }
        let online = Set(far.filter { NodeFarRoomMonitor.isOnline($0) }.map(\.nodeID))
        let step = probe.observe(online: online, audio: programAudioStatus, now: now)
        farRoomProbe = probe
        switch step {
        case .wait:
            break
        case .tone:
            playProbeTone(environment)
        case .finished(let results):
            // Ảnh thử tự tắt sau 30 giây (`NodeTestPatternSchedule`).
            farRoomProbe = nil
            isProbingFarRooms = false
            probePatterns = [:]
            farRooms.finishProbe(results, now: now)
            refreshFarRoomReport(environment, noting: true, now: now)
            for row in farRoomReport {
                for finding in row.findings {
                    let title = NodeHostText.readinessTitle(finding.check)
                    let level = NodeHostText.readinessLevel(finding.level)
                    logger.notice(
                        "Thử phòng phụ: \(title, privacy: .public): \(level, privacy: .public) (\(finding.detailKey, privacy: .public))"
                    )
                }
            }
        }
    }

    /// LIVE bật hay máy con tắt giữa lượt thử: bỏ bíp, tắt Ảnh thử do lượt thử bật.
    private func cancelFarRoomProbe(hub: NodeHub?, now: Date) {
        guard farRoomProbe != nil else { return }
        farRoomProbe = nil
        isProbingFarRooms = false
        toneGuard?.cancel()
        toneGuard = nil
        programAudio?.stopTestTone()
        let patterns = probePatterns
        probePatterns = [:]
        guard let hub else { return }
        for (id, displays) in patterns {
            var pattern: NodeTestPattern?
            for display in displays where testPatterns.isOn(id, display: display, now: now) {
                pattern = testPatterns.toggle(id, display: display, now: now)
            }
            guard let pattern else { continue }
            Task { await hub.setTestPattern(pattern, for: id) }
        }
    }

    /// Bíp 2 giây qua đường tiếng chương trình. Canh LIVE mỗi 0,1 giây, không chờ nhịp 1 giây: bíp không được lọt vào buổi.
    private func playProbeTone(_ environment: AppEnvironment) {
        guard environment.settings.value.nodeHost.programAudioOn, let sender = programAudio else {
            logger.notice("Thử phòng phụ: đang tắt gửi tiếng chương trình nên không có tiếng bíp")
            return
        }
        guard !environment.settings.value.mainOutputAttached else { return }
        sender.playTestTone()
        toneGuard?.cancel()
        toneGuard = Task { [weak environment] in
            for _ in 0..<50 {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                guard let environment, !environment.settings.value.mainOutputAttached else {
                    sender.stopTestTone()
                    return
                }
            }
        }
    }

    private func farRoomHost(_ environment: AppEnvironment) -> NodeFarRoomMonitor.Host {
        let manifestCount = manifest?.items.count ?? 0
        return NodeFarRoomMonitor.Host(
            masterVersion: Self.appVersion, settings: environment.settings.value.nodeHost,
            audioStatus: programAudioStatus, manifestCount: manifestCount,
            programCount: min(manifestInputs?.programCount ?? manifestCount, manifestCount),
            fontCount: manifest?.fonts.count ?? 0, pictures: relayParts.mapValues { $0.received })
    }

    /// Xét lại từng phòng phụ cho tấm Kiểm tra. `noting`: ghi Lỗi vào nhật ký buổi đang chạy.
    func refreshFarRoomReport(_ environment: AppEnvironment, noting: Bool, now: Date = Date()) {
        let isOn = isRunning && NodeHostSettings.farRoomChecks
        let next = isOn ? farRooms.readiness(farRoomHost(environment), noting: noting, now: now) : []
        if next != farRoomReport { farRoomReport = next }
        let probed = farRooms.probedAt(now: now)
        if probed != farRoomProbedAt { farRoomProbedAt = probed }
    }

    /// Điểm của các phòng phụ cho báo cáo Kiểm tra trước giờ (đèn cạnh tên chương trình); rỗng khi khoá
    /// ``NodeHostSettings/farRoomChecksKey`` tắt.
    func preflightFarRooms(_ environment: AppEnvironment) -> [PreflightExternalFinding] {
        refreshFarRoomReport(environment, noting: true)
        return farRoomReport.flatMap {
            NodeRemoteReadiness.preflight(name: $0.name, findings: $0.findings)
        }
    }

    // MARK: - Tuỳ chọn khác gửi máy con

    /// "Khi máy chủ thoát" (TM.7): `true` là Về đen, `false` là Giữ hình (mặc định).
    func setBlackOnExit(_ value: Bool, environment: AppEnvironment) {
        environment.settings.value.nodeHost.blackOnExit = value
        pushOptions(environment)
    }

    /// "Zoom và camera trên máy con" (TM.9): tắt thì nhịp kế tiếp thôi chuyển tiếp mọi nguồn (máy con giữ khung cuối
    /// của lớp).
    func setRelayInputs(_ value: Bool, environment: AppEnvironment) {
        environment.settings.value.nodeHost.relayInputs = value
        logger.info("Chuyển tiếp Nguồn vào sang máy con: \(value ? "bật" : "tắt", privacy: .public)")
    }

    // MARK: - Đường xa qua VPN (TM.14)

    /// "Cho nối từ xa qua VPN": lưu và áp ngay. Tắt hay bỏ dải thì đóng các kết nối từ dải đó; máy con giữ hình cuối và
    /// tự nối lại khi bật lại.
    func setRemoteAccess(_ value: RemoteAccess, environment: AppEnvironment) {
        environment.settings.value.nodeHost.remoteAccess = value
        applyRemoteAccess(environment)
    }

    /// Áp cài đặt (hay khoá thử ``NodeHostSettings/remoteRangesKey``) vào máy chủ web và OSC. Gọi lúc mở ứng dụng, khi
    /// đổi, và mỗi giây khi máy con bật (khoá thử đổi được khi đang chạy). Áp cả khi máy con tắt: dải VPN đã khai không
    /// bao giờ mở remote web hay OSC.
    func applyRemoteAccess(_ environment: AppEnvironment) {
        let settings = environment.settings.value.nodeHost
        let access = settings.effectiveRemoteAccess
        let field = NodeHostSettings.remoteRangesTestField
        if !access.enabled, let field, field != reportedRangesField {
            logger.warning("Khoá thử dải VPN rỗng hay không hợp lệ: coi như tắt")
        }
        reportedRangesField = field
        guard environment.webHost.setRemoteAccess(access) else { return }
        let state = access.enabled ? String(localized: "bật") : String(localized: "tắt")
        logger.notice(
            "Cho nối từ xa qua VPN: \(state, privacy: .public), \(access.ranges.count, privacy: .public) dải")
    }

    nonisolated static func options(
        _ settings: NodeHostSettings, audioSource: NodeAudioSource? = nil, holding: NodeHoldingPage? = nil
    ) -> NodeOptions {
        var options = NodeOptions(
            audioSource: audioSource ?? settings.audioSource, onMasterExit: settings.blackOnExit ? .black : .hold)
        // TM.18: hub chỉ gửi phần này cho máy con đường xa; không đặt thì máy con tự dùng ảnh cấp sẵn sau 30 giây.
        options.holding = holding
        return options
    }

    private func pushOptions(_ environment: AppEnvironment) {
        guard let router else { return }
        let settings = environment.settings.value.nodeHost
        let test = holdingTest
        let options = Self.options(settings, holding: test)
        let chosen = Set(settings.audioSourceByNode.keys).union(settings.holdingByNode.keys)
        let own: [NodeID: NodeOptions] = chosen.reduce(into: [:]) { result, nodeID in
            result[nodeID] = Self.options(
                settings, audioSource: settings.audioSource(for: nodeID),
                holding: test ?? settings.holdingByNode[nodeID])
        }
        let removed = nodesWithOwnOptions.subtracting(own.keys)
        nodesWithOwnOptions = Set(own.keys)
        let hub = router.hub
        let sender = programAudio
        Task {
            await hub.setOptions(options)
            for (nodeID, value) in own {
                await hub.setOptions(value, for: nodeID)
            }
            for nodeID in removed {
                await hub.setOptions(nil, for: nodeID)
            }
            // TM.15: máy con thôi nhận tiếng chương trình thì đóng đường của nó ngay, không chờ nó tự đóng.
            guard let sender else { return }
            for nodeID in sender.subscribers {
                let current = await hub.currentOptions(for: nodeID)
                if current?.audioSource != .program { sender.close(for: nodeID) }
            }
        }
    }

    func start(_ environment: AppEnvironment) {
        guard router == nil, let mediaURL else { return }
        warnings = environment.warnings
        self.environment = environment
        let masterID: UUID
        if let saved = environment.settings.value.nodeHost.masterID {
            masterID = saved
        } else {
            masterID = UUID()
            environment.settings.value.nodeHost.masterID = masterID
        }
        let name = Self.computerName
        masterName = name
        let registry = NodeRegistry(masterID: masterID, masterName: name)
        // TM.11: nhiệm kỳ đã nạp từ đĩa lúc mở ứng dụng (``StandbyHostController/prepareToStart(_:)``); 0 là chưa từng
        // chuyển quyền, mọi tin giữ nguyên như trước.
        let term = standby.term
        let hub = NodeHub(
            masterID: masterID, masterName: name, epoch: UUID(), term: term.term, termSince: term.since)
        let router = NodeRouter(registry: registry, hub: hub)
        standby.attach(router)
        let throttle = NodeMediaThrottle(
            limits: environment.settings.value.mainOutputAttached ? .live : .idle)
        let farThrottle = NodeFarMediaThrottle(isLive: environment.settings.value.mainOutputAttached)
        let sendLedger = NodeSendLedger()
        let files = NodeMediaFiles(
            url: mediaURL, throttle: throttle, farThrottle: farThrottle,
            onStale: { [weak self] _ in
                Task { @MainActor in self?.manifestDirty = true }
            })
        self.router = router
        self.throttle = throttle
        self.farThrottle = farThrottle
        self.sendLedger = sendLedger
        applyRemoteAccess(environment)
        testPatterns = NodeTestPatternSchedule()
        // TM.15: bộ gửi tiếng chương trình. Chỉ thu khi công tắc bật và có máy con đang nhận.
        let audioSender = NodeProgramAudioSender()
        programAudio = audioSender
        programAudioMissingSince = nil
        programAudioProblems = []
        nodesWithOwnOptions = []
        playoutPlanner = NodePlayoutPlanner()
        playoutRaisedFrom = [:]
        let sendsProgramAudio = environment.settings.value.nodeHost.programAudioOn
        audioSender.setRoute(programAudioRoute(environment))
        audioSender.setOn(sendsProgramAudio)
        Task { await hub.setProgramAudio(NodeProgramAudio(on: sendsProgramAudio)) }
        pushOptions(environment)
        isRunning = true
        archiveUnreadable = false
        archiveUnavailable = false
        gate = NodeWarningGate(startedAt: Date())
        manifest = nil
        manifestInputs = nil
        manifestDirty = true

        // Cảnh đầu ra: giữ bản mới nhất, hub mã hoá và phát ở actor của nó.
        let (stream, continuation) = AsyncStream.makeStream(
            of: OutputPush.self, bufferingPolicy: .bufferingNewest(1))
        publications = continuation
        publisher = Task {
            for await push in stream {
                await hub.publish(push.publication, now: Date(), applyAt: push.applyAt)
            }
        }
        if let lastPublication {
            continuation.yield(OutputPush(publication: lastPublication, applyAt: nil))
        }
        // Phụ đề lớp hiệu ứng (TM.10): cùng lối hộp thư; hub bận thì chỉ gói cuối tới (gộp).
        let (captionStream, captionContinuation) = AsyncStream.makeStream(
            of: CaptionsPush.self, bufferingPolicy: .bufferingNewest(1))
        captionsMailbox = captionContinuation
        lastCaptions = nil
        captionsTask = Task {
            for await push in captionStream {
                await hub.setCaptions(push.captions, lookPlacements: push.placements)
            }
        }
        // TM.13: nhạc nền, cùng lối hộp thư giữ bản mới nhất. Luôn đặt bản hiện tại (kể cả dừng) để máy con nối vào
        // epoch mới không giữ nhạc của lần chạy trước.
        let (audioStream, audioContinuation) = AsyncStream.makeStream(
            of: NodeAudio.self, bufferingPolicy: .bufferingNewest(1))
        audioMailbox = audioContinuation
        audioTask = Task {
            for await audio in audioStream {
                await hub.setAudio(audio)
            }
        }
        audioContinuation.yield(audioForwarder?.current ?? .stopped)
        // TM.8: cảnh các kênh riêng, cùng lối hộp thư giữ bản mới nhất.
        let (lookStream, lookContinuation) = AsyncStream.makeStream(
            of: LookPush.self, bufferingPolicy: .bufferingNewest(1))
        lookMailbox = lookContinuation
        lookOutputs = [:]
        lookPlacements = [:]
        lookNames = nil
        lookNamesRevision = nil
        lookProblems = []
        thumbnailScenes = [:]
        thumbnails = [:]
        lookTask = Task {
            for await push in lookStream {
                await hub.publish(lookScenes: push.scenes, now: Date(), applyAt: push.applyAt)
            }
        }

        // TM.9: nén Nguồn vào cho máy con ở hàng đợi riêng; chỉ chạy khi có máy con mở luồng nguồn.
        let farKeyFrames = NodeFarKeyFrameBox()
        let relay = NodeInputRelay(hub: environment.zoomSource.hub, farKeyFrames: farKeyFrames)
        relay.start()
        self.relay = relay
        // TM.17: bộ nén thứ hai cho máy con đường xa; không có máy nào nối đường xa thì không chạy gì.
        farRelay = NodeFarInputRelay(
            hub: environment.zoomSource.hub, fanout: relay.fanout, keyFrames: farKeyFrames)
        farPlanner = NodeFarInputPlanner()
        pictureParts = [:]
        reducedPictures = []
        relayPlan = []
        relayParts = [:]
        heldInputNames = []
        relayRate = NodeInputRateGovernor()
        inputProblems = []
        // TM.12: camera máy con gửi về, giải nén vào cùng hub Nguồn vào của máy chủ.
        let uplinkReceiver = NodeUplinkReceiver(hub: environment.zoomSource.hub)
        self.uplinkReceiver = uplinkReceiver
        uplinkPlan = NodeUplinkPlan()
        uplinkNodes = []
        uplinkKnown = []
        uplinkHeldSince = [:]
        uplinkHeld = [:]
        uplinkProblems = []
        let takeover = Self.takeover(
            router: router, files: files, inputs: relay.fanout, uplinks: uplinkReceiver, programAudio: audioSender,
            sent: sendLedger, standby: standby.access)
        let advertisement = Self.advertisement(masterID: masterID, name: name, term: term.term)
        // Máy chủ dùng chung với remote và trang phụ đề (``AppEnvironment/webHost``): chỉ gắn `/node/…`.
        let host = environment.webHost
        self.host = host
        loop = Task { [weak self, weak environment, weak host] in
            await self?.loadArchive(into: registry, hub: hub, router: router)
            if let environment {
                await self?.restorePlayouts(environment, router: router)
            }
            guard !Task.isCancelled else { return }
            host?.setNodes(takeover, advertisement: advertisement)
            self?.logger.notice("Máy con: đã mở đường /node/ và quảng bá Bonjour")
            self?.gate = NodeWarningGate(startedAt: Date())
            var ticks = 0
            while !Task.isCancelled {
                guard let self, let environment else { return }
                await self.tick(environment, router: router, ticks: ticks)
                ticks += 1
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// `keepsPicture`: dựng lại ngay sau đó, máy con giữ hình dù đặt "Về đen" (TM.11).
    func stop(keepsPicture: Bool = false) {
        guard let router else { return }
        cancelFarRoomProbe(hub: nil, now: Date())
        standby.detach()
        loop?.cancel()
        loop = nil
        publisher?.cancel()
        publisher = nil
        publications?.finish()
        publications = nil
        captionsTask?.cancel()
        captionsTask = nil
        captionsMailbox?.finish()
        captionsMailbox = nil
        lastCaptions = nil
        audioTask?.cancel()
        audioTask = nil
        audioMailbox?.finish()
        audioMailbox = nil
        lookTask?.cancel()
        lookTask = nil
        lookMailbox?.finish()
        lookMailbox = nil
        lookOutputs = [:]
        lookProblems = []
        usedPrivateChannels = []
        thumbnailTask?.cancel()
        thumbnailTask = nil
        thumbnailScenes = [:]
        thumbnails = [:]
        manifestTask?.cancel()
        manifestTask = nil
        farRelay?.stop()
        farRelay = nil
        farPlanner = NodeFarInputPlanner()
        pictureParts = [:]
        reducedPictures = []
        relay?.stop()
        relay = nil
        relayPlan = []
        relayParts = [:]
        heldInputNames = []
        inputProblems = []
        uplinkReceiver?.closeAll()
        uplinkReceiver = nil
        uplinkPlan = NodeUplinkPlan()
        uplinkNodes = []
        uplinkKnown = []
        uplinkHeldSince = [:]
        uplinkHeld = [:]
        uplinkSending = []
        uplinkProblems = []
        programAudio?.setOn(false)
        programAudio = nil
        programAudioShown = .off
        farRoomReport = []
        farRoomProbedAt = nil
        playoutRaisedFrom = [:]
        programAudioMissingSince = nil
        programAudioProblems = []
        host?.setNodes(nil, advertisement: nil)
        host = nil
        self.router = nil
        throttle = nil
        farThrottle = nil
        sendLedger = nil
        testPatterns = NodeTestPatternSchedule()
        isRunning = false
        pending = []
        activeWarnings = []
        statuses = [:]
        approvalNotes = [:]
        warnings?.setNodeProblems([])
        logger.notice("Máy con: đã đóng đường /node/")
        Task { [weak self] in
            await router.hub.shutdown(keepsPicture: keepsPicture)
            await self?.farRooms.flush()
            await self?.saveArchiveIfNeeded(router.registry, force: true)
        }
    }

    /// Dựng lại máy chủ với nhiệm kỳ mới (TM.11, "Lấy lại quyền điều khiển"): máy con nối lại, giữ hình trong lúc chờ. Đầu
    /// ra của máy này không đổi.
    func restart(_ environment: AppEnvironment) async {
        guard let router else { return }
        await saveArchiveIfNeeded(router.registry, force: true)
        guard self.router === router else { return }
        stop(keepsPicture: true)
        start(environment)
    }

    /// Khi thoát: báo `bye` cho máy con (chúng giữ hình cuối) và lưu lần cuối.
    func shutdown() async {
        guard let router else { return }
        standby.detach()
        programAudio?.setOn(false)
        await router.hub.shutdown(keepsPicture: standby.isRelaunching)
        await farRooms.flush()
        await saveArchiveIfNeeded(router.registry, force: true)
    }

    // MARK: - Cảnh

    /// Cảnh vừa giao cho đầu ra (``AppSceneSink``), kèm mốc áp khi "Đổi đồng khung" hoãn (TM.7b). Chỉ đẩy vào hộp
    /// thư; không mã hoá trên luồng chính.
    func publish(_ publication: ScenePublication, applyAt: Date? = nil) {
        lastPublication = publication
        publications?.yield(OutputPush(publication: publication, applyAt: applyAt))
        // TM.8: cảnh vai gốc đổi thì dựng lại cảnh các kênh riêng (sau khi cảnh vai gốc đã vào hộp thư), cùng mốc.
        renderLooks(applyAt: applyAt)
    }

    // MARK: - Đổi đồng khung (TM.7b)

    /// "Đổi đồng khung": lưu; cảnh kế tiếp theo giá trị mới.
    func setFrameSync(_ value: Bool, environment: AppEnvironment) {
        environment.settings.value.nodeHost.frameSync = value
        logger.info("Đổi đồng khung: \(value ? "bật" : "tắt", privacy: .public)")
    }

    /// Có máy con **trong mạng nội bộ** đang nối luồng sự kiện (theo tình trạng đọc mỗi giây). Máy con đường xa phát
    /// theo độ trễ riêng nên đầu ra máy chủ không cần chờ (TM.16).
    var hasConnectedNodes: Bool {
        isRunning && statuses.values.contains { $0.connected && $0.link == .lan }
    }

    /// Mốc áp cho cảnh sắp giao cho đầu ra (``AppSceneSink/outputDelay``): `nil` (áp ngay) khi chưa bật máy con, công
    /// tắc "Đổi đồng khung" tắt hay không có máy con nào đang nối. Chỉ đọc trạng thái đã có ở luồng chính.
    func outputApplyAt() -> Date? {
        let enabled = environment?.settings.value.nodeHost.frameSync ?? false
        return frameSync.schedule(now: Date(), enabled: enabled, hasNodes: hasConnectedNodes)
    }

    // MARK: - Cảnh đầu ra riêng (TM.8)

    /// Dựng cảnh các kênh riêng đang được gán bằng ``NodeLookScenes`` (cùng `ShowState`, thay Cảnh đầu ra của vai gốc)
    /// rồi đẩy vào hộp thư; vùng phụ đề theo Cảnh đổi thì gửi lại gói phụ đề cuối kèm vùng mới. Không có kênh riêng thì
    /// không làm gì. Cảnh không còn (đã xoá) rơi về cảnh vai gốc; cảnh báo ở nhịp 1 giây.
    private func renderLooks(applyAt: Date? = nil) {
        guard lookMailbox != nil, !usedPrivateChannels.isEmpty, let environment, let show = environment.show,
            let provider = environment.content
        else {
            return
        }
        let now = Date()
        let state = show.state
        let remaining = environment.mediaRemaining(now: now)
        let outputs = lookScenes.render(
            channels: usedPrivateChannels, state: state, provider: provider, now: now,
            videoRemaining: remaining.video, audioRemaining: remaining.audio)
        lookOutputs = outputs
        lookMailbox?.yield(LookPush(scenes: outputs.mapValues(\.scene), applyAt: applyAt))
        let placements = lookScenes.captionPlacements(channels: usedPrivateChannels, state: state, provider: provider)
        if placements != lookPlacements {
            lookPlacements = placements
            if let lastCaptions {
                captionsMailbox?.yield(CaptionsPush(captions: lastCaptions, placements: placements))
            }
        }
    }

    /// Chọn Cảnh đầu ra cho một màn của máy con (`nil` là Theo máy chủ). Vượt trần 4 Cảnh riêng thì hub không đổi gì
    /// (giao diện đã khoá Cảnh mới khi đủ 4; đây là lưới an toàn khi hai thao tác chạy đua).
    func setLook(_ look: UUID?, target: OutputTarget, node nodeID: NodeID, display displayID: String) {
        guard let router else { return }
        Task { [weak self] in
            let change = await router.setChannel(
                nodeID: nodeID, displayID: displayID, channel: NodeChannel(target: target, look: look), now: Date())
            if case .tooManyPrivateChannels(let limit) = change {
                self?.logger.notice("Không gán thêm Cảnh riêng: đã đủ \(limit, privacy: .public) Cảnh riêng")
            }
            await self?.saveArchiveIfNeeded(router.registry, force: true)
            await self?.refresh(router, now: Date())
        }
    }

    /// Kênh riêng mới có gán thêm được không (trần 4 trên mọi máy con).
    func canUse(_ channel: NodeChannel) -> Bool {
        !channel.isPrivate || usedPrivateChannels.contains(channel)
            || usedPrivateChannels.count < NodeHub.maxPrivateChannels
    }

    /// Tên các Cảnh đầu ra (dựng sẵn và trong thư viện), chỉ tính lại khi nội dung đổi; gửi hub để máy con hiện tên.
    private func refreshLookNames(_ environment: AppEnvironment, hub: NodeHub) async {
        guard environment.library != nil else { return }
        let revision = environment.contentRevision
        guard revision != lookNamesRevision else { return }
        lookNamesRevision = revision
        var names: [UUID: String] = [:]
        for target in OutputTarget.allCases {
            for look in environment.availableLooks(for: target, includingRemoved: true) where names[look.id] == nil {
                names[look.id] = look.name
            }
        }
        knownLookNames.merge(names) { _, new in new }
        if knownLookNames.count > 256 {
            knownLookNames = names
        }
        let changed = names != lookNames
        lookNames = names
        await hub.setLookNames(names)
        // Cảnh riêng vừa sửa trong trình soạn: dựng lại kênh riêng ngay, không chờ cảnh vai gốc đổi.
        if changed || !usedPrivateChannels.isEmpty {
            renderLooks()
        }
    }

    /// Tên đã biết của một Cảnh (kể cả Cảnh vừa xoá, để hiện "… (đã xoá)").
    func knownLookName(_ look: UUID) -> String? {
        knownLookNames[look]
    }

    /// Cảnh của một kênh như máy con đang chiếu: kênh riêng là cảnh vừa dựng (chưa có thì cảnh vai gốc).
    private func scene(for channel: NodeChannel) -> RenderScene? {
        if channel.isPrivate, let output = lookOutputs[channel] {
            return output.scene
        }
        guard let publication = lastPublication else { return nil }
        switch channel.target {
        case .program: return publication.program
        case .broadcast: return publication.broadcast
        case .stage: return publication.stage
        }
    }

    /// Ảnh nhỏ của các kênh đang gán (xem trước = đầu ra): chỉ khi thẻ Cài đặt › Máy con mở, chỉ kênh có cảnh đổi, dựng
    /// ngoài luồng chính từng ảnh một; dựng lỗi thì ô màn hiện biểu tượng như cũ.
    private func refreshThumbnails() {
        guard thumbnailsWanted, thumbnailTask == nil, let mediaURL else { return }
        var wanted: [NodeChannel: RenderScene] = [:]
        for row in rows {
            for display in row.displays {
                guard let channel = display.channel, let scene = scene(for: channel) else { continue }
                wanted[channel] = scene
            }
        }
        for channel in Array(thumbnails.keys) where wanted[channel] == nil {
            thumbnails[channel] = nil
            thumbnailScenes[channel] = nil
        }
        var jobs: [ThumbnailJob] = []
        for channel in wanted.keys.sorted() {
            guard var bare = wanted[channel] else { continue }
            bare.revision = 0
            guard thumbnailScenes[channel] != bare else { continue }
            thumbnailScenes[channel] = bare
            jobs.append(ThumbnailJob(channel: channel, scene: bare))
        }
        guard !jobs.isEmpty else { return }
        let locator = NodeThumbnailLocator(resolve: mediaURL)
        thumbnailTask = Task { [weak self] in
            for job in jobs {
                let image = await Self.renderThumbnail(job.scene, locator: locator)
                guard !Task.isCancelled, let self else { return }
                if let image { self.thumbnails[job.channel] = image.image }
            }
            self?.thumbnailTask = nil
        }
    }

    nonisolated private static func renderThumbnail(_ scene: RenderScene, locator: NodeThumbnailLocator) async
        -> NodeThumbnailImage?
    {
        do {
            let image = try await RenderEngine.renderOffscreen(
                scene, size: PixelSize(width: 256, height: 144), at: 0.5, mediaLocator: locator)
            return NodeThumbnailImage(image: image)
        } catch {
            return nil
        }
    }

    /// Cảnh báo nhẹ khi Cảnh riêng của một màn không còn (màn đó chiếu theo máy chủ).
    private func updateLookProblems() {
        var problems: [WarningCenter.NodeProblem] = []
        for row in rows {
            for display in row.displays where display.lookMissing {
                problems.append(
                    WarningCenter.NodeProblem(
                        key: "node-look-missing.\(row.id).\(display.id)",
                        message: NodeHostText.lookMissingWarning(node: row.name, display: display.name)))
            }
        }
        if problems != lookProblems {
            lookProblems = problems
            logger.notice("Màn máy con có Cảnh riêng không còn: \(problems.count, privacy: .public)")
        }
    }

    // MARK: - Phụ đề lớp hiệu ứng (TM.10)

    /// Cùng đầu vào `CaptionOverlay.update` của máy chủ (``InterpretationController/refreshOverlay(_:)``): máy con có
    /// màn vai Đầu ra chính vẽ cùng lớp phủ. Máy con tắt thì không làm gì; gói trùng gói trước thì bỏ. Chỉ dựng giá
    /// trị và đẩy vào hộp thư; mã hoá ở actor của hub.
    func publishCaptions(
        vietnamese: [String], english: [String], only: String?, paragraph: Bool,
        placement: (frame: PixelRect, canvas: PixelSize)?
    ) {
        guard captionsMailbox != nil else { return }
        sendCaptions(
            NodeCaptions(
                vietnamese: vietnamese, english: english, only: only, paragraph: paragraph,
                placement: placement.map { NodeCaptions.Placement(frame: $0.frame, canvas: $0.canvas) }))
    }

    /// Bỏ lớp phủ trên máy con (tắt phiên dịch, đổi kiểu). Chưa từng gửi gì thì thôi.
    func clearCaptions() {
        guard captionsMailbox != nil, lastCaptions != nil else { return }
        sendCaptions(.off)
    }

    private func sendCaptions(_ next: NodeCaptions) {
        guard next != lastCaptions else { return }
        lastCaptions = next
        captionsMailbox?.yield(CaptionsPush(captions: next, placements: lookPlacements))
    }

    // MARK: - Nhạc nền (TM.13)

    /// Nơi nhận lớp Âm thanh cho `ShowController`: bộ phát thật nhận trước, máy con nhận cùng trạng thái qua hộp thư (chỉ
    /// khi máy con đang bật; tắt thì chỉ giữ bản mới nhất, không tốn gì thêm). Gọi lại trả cùng một bộ.
    func audioSink(wrapping player: any AudioSink) -> any AudioSink {
        if let audioForwarder, audioForwarder.inner === player {
            return audioForwarder
        }
        let forwarder = NodeAudioForwarder(inner: player)
        forwarder.onChange = { [weak self] audio in self?.audioMailbox?.yield(audio) }
        audioForwarder = forwarder
        return forwarder
    }

    /// Tập dượt (tiếng không ra loa ở máy chủ): máy con dừng nhạc nền; hết Tập dượt thì phát lại đúng vị trí.
    func setAudioRehearsal(_ on: Bool) {
        audioForwarder?.setRehearsal(on)
    }

    // MARK: - Ghép, vai, gỡ

    /// Gõ mã 6 số của một yêu cầu ghép.
    func approve(_ requestID: UUID, code: String) {
        guard let router else { return }
        Task { [weak self] in
            let result = await router.registry.approve(requestID: requestID, typedCode: code, now: Date())
            if case .approved(let node) = result {
                await router.hub.restore([node])
            }
            guard let self else { return }
            let note = NodeHostText.approval(result)
            self.approvalNotes[requestID] = ApprovalNote(text: note.text, isError: note.isError)
            if case .approved = result {
                self.logger.notice("Máy con: đã ghép một máy")
                await self.saveArchiveIfNeeded(router.registry, force: true)
            }
            await self.refresh(router, now: Date())
        }
    }

    /// "Từ chối" một yêu cầu ghép.
    func deny(_ requestID: UUID) {
        guard let router else { return }
        pending.removeAll { $0.requestID == requestID }
        approvalNotes[requestID] = nil
        Task { [weak self] in
            _ = await router.registry.deny(requestID: requestID)
            await self?.refresh(router, now: Date())
        }
    }

    /// Xoá lời báo của yêu cầu đã xong (thẻ đã hiện).
    func clearNote(_ requestID: UUID) {
        approvalNotes[requestID] = nil
    }

    /// Gán vai cho một màn của máy con; `nil` là Không dùng.
    func setRole(_ target: OutputTarget?, node nodeID: NodeID, display displayID: String) {
        guard let router else { return }
        Task { [weak self] in
            await router.setAssignment(nodeID: nodeID, displayID: displayID, target: target, now: Date())
            await self?.saveArchiveIfNeeded(router.registry, force: true)
            await self?.refresh(router, now: Date())
        }
    }

    /// Đổi tên máy con hiện ở máy chủ (TM.6). Tên rỗng hay chỉ khoảng trắng thì bỏ qua; lưu Keychain ngay.
    func rename(_ nodeID: NodeID, to name: String) {
        guard let router, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task { [weak self] in
            guard await router.registry.rename(nodeID, to: name) else { return }
            await self?.saveArchiveIfNeeded(router.registry, force: true)
            await self?.refresh(router, now: Date())
        }
    }

    /// Gỡ máy con: mã chết ngay, phải ghép lại.
    func revoke(_ nodeID: NodeID) {
        guard let router else { return }
        rows.removeAll { $0.id == nodeID }
        testPatterns.forget(nodeID)
        programAudio?.close(for: nodeID)
        nodesWithOwnOptions.remove(nodeID)
        environment?.settings.value.nodeHost.audioSourceByNode[nodeID] = nil
        environment?.settings.value.nodeHost.playoutByNode[nodeID] = nil
        environment?.settings.value.nodeHost.holdingByNode[nodeID] = nil
        environment?.settings.value.nodeHost.pictureRateByNode[nodeID] = nil
        playoutRaisedFrom[nodeID] = nil
        if environment?.settings.value.nodeHost.standby.node == nodeID {
            environment?.settings.value.nodeHost.standby = StandbyHostSettings()
        }
        let farThrottle = farThrottle
        let sendLedger = sendLedger
        Task { [weak self] in
            await router.revoke(nodeID)
            await farThrottle?.forget(nodeID)
            sendLedger?.forget(nodeID)
            await self?.saveArchiveIfNeeded(router.registry, force: true)
            await self?.refresh(router, now: Date())
        }
    }

    // MARK: - Ảnh thử (TM.7)

    /// Nút "Ảnh thử" của một màn: bấm bật, bấm lần nữa tắt; tự tắt sau 30 giây.
    func toggleTestPattern(node nodeID: NodeID, display displayID: String) {
        guard let router else { return }
        let pattern = testPatterns.toggle(nodeID, display: displayID, now: Date())
        Task { await router.hub.setTestPattern(pattern, for: nodeID) }
    }

    func isTestPatternOn(node nodeID: NodeID, display displayID: String) -> Bool {
        testPatterns.isOn(nodeID, display: displayID, now: Date())
    }

    // MARK: - Thanh công cụ, Kiểm tra trước giờ

    /// Cụm máy con trên thanh công cụ; `nil` khi tắt hay chưa ghép máy nào.
    var indicator: (level: NodeHostText.IndicatorLevel, connected: Int, summary: String)? {
        guard isRunning else { return nil }
        return NodeHostText.indicator(rows: rows, warnings: activeWarnings)
    }

    /// Dòng máy con cho Kiểm tra trước giờ; rỗng khi tắt.
    var preflightNodes: [PreflightMachineFacts.Node] {
        guard isRunning else { return [] }
        // TM.18: phòng phụ có mục riêng thì không báo trùng ở đây.
        let skipsFar = NodeHostSettings.farRoomChecks
        return rows.compactMap { row in
            guard let status = statuses[row.id], !(skipsFar && status.link == .far) else { return nil }
            return PreflightMachineFacts.Node(name: row.name, status: status)
        }
    }

    // MARK: - Nhịp mỗi giây

    private func tick(_ environment: AppEnvironment, router: NodeRouter, ticks: Int) async {
        guard self.router === router else { return }
        let now = Date()
        applyRemoteAccess(environment)
        if let throttle {
            await throttle.setLimits(environment.settings.value.mainOutputAttached ? .live : .idle)
        }
        if let farThrottle {
            await farThrottle.setLive(environment.settings.value.mainOutputAttached)
        }
        await updateProgramAudio(environment, router: router, now: now)
        await refresh(router, now: now)
        await standby.tick(environment, router: router, statuses: statuses, now: now)
        await updatePlayouts(environment, router: router, ticks: ticks, now: now)
        await updateFarRooms(environment, router: router, now: now)
        if !testPatterns.entries.isEmpty {
            for (nodeID, pattern) in testPatterns.expire(now: now) {
                await router.hub.setTestPattern(pattern, for: nodeID)
            }
        }
        // Mốc vị trí video thật của máy chủ (TM.7): máy con khớp theo đây thay vì `startedAt`.
        if let engine = environment.engine {
            let positions = Dictionary(
                engine.videoPlaybackStates().map { ($0.playbackID, $0.position) },
                uniquingKeysWith: { first, _ in first })
            if let clock = NodeVideoClock.anchors(at: Date(), publication: lastPublication, positions: positions) {
                await router.hub.publishVideoClock(clock)
            }
        }
        await refreshLookNames(environment, hub: router.hub)
        if archiveUnavailable, ticks > 0, ticks % Self.archiveRetryTicks == 0 {
            await retryArchive(registry: router.registry, hub: router.hub, router: router)
        }
        await updateRelay(environment, router: router)
        await updateUplinks(environment, router: router)
        refreshThumbnails()
        if ticks % 5 == 0 {
            await router.hub.sendKeepAlives()
        }
        // TM.13: gửi lại nhạc nền đang phát để máy con sửa trôi.
        if ticks % Int(NodeAudioSync.resendInterval) == 0 {
            await router.hub.resendAudio()
        }
        if ticks % 10 == 0 {
            await saveArchiveIfNeeded(router.registry)
        }
        refreshManifest(environment, hub: router.hub, now: now)
    }

    /// Đọc máy con, tình trạng, yêu cầu ghép; dựng dòng và cảnh báo.
    /// Máy con đang nối mà mất nối là vắng, nối lại là có lại; thẻ bị xoá thì thôi theo dõi (TR.9 PR 7, sổ sự kiện
    /// và Bảng Tình trạng). Mã máy con chỉ dùng trong bộ nhớ, sổ chỉ ghi vai.
    private func reportNodeLinks(from old: [NodeID: NodeStatus], to new: [NodeID: NodeStatus]) {
        guard let diagnostics = environment?.diagnostics else { return }
        for (id, status) in new {
            let was = old[id]?.connected
            if status.connected, was != true {
                diagnostics.linkBack(.node, device: id.description)
            } else if !status.connected, was == true {
                diagnostics.linkLost(.node, device: id.description)
            }
        }
        for id in old.keys where new[id] == nil {
            diagnostics.linkForget(.node, device: id.description)
        }
    }

    private func refresh(_ router: NodeRouter, now: Date) async {
        let nodes = await router.registry.nodes
        for node in nodes {
            await router.hub.register(nodeID: node.id, assignment: node.assignment)
        }
        // C10: máy con bị gỡ giữa lúc đọc và lúc ghi ở trên thì vừa được ghi lại vào bảng phân vai; gỡ lại.
        let remaining = Set(await router.registry.nodes.map(\.id))
        for node in nodes where !remaining.contains(node.id) {
            await router.hub.revoke(node.id)
        }
        let list = await router.hub.statuses(now: now)
        let requests = await router.registry.pendingRequests(now: now)
        let privateChannels = await router.hub.privateChannels
        // TM.14: đường yếu lúc LIVE thì thôi chép media sang máy con đó.
        if let farThrottle {
            await farThrottle.setWeak(Set(list.filter { $0.linkGrade == .weak }.map(\.nodeID)))
        }
        guard self.router === router else { return }
        if privateChannels != usedPrivateChannels {
            usedPrivateChannels = privateChannels
            renderLooks()
        }
        var byID: [NodeID: NodeStatus] = [:]
        for var status in list {
            // Chỉ đường xa: tình trạng của máy nội bộ không đổi mỗi giây vì tốc độ gửi.
            if status.link == .far {
                status.sendBitsPerSecond = sendLedger?.bitsPerSecond(status.nodeID)
            }
            byID[status.nodeID] = status
        }
        let known = Set(nodes.map(\.id))
        playoutRaisedFrom = playoutRaisedFrom.filter { byID[$0.key]?.linkGrade == .weak }
        let settings = environment?.settings.value.nodeHost ?? NodeHostSettings()
        // TM.19: máy con đang nối mà chưa chứng minh máy chủ lần nào là bản cũ, thẻ nhắc cập nhật.
        let proved = await router.registry.provedNodeIDs
        let fresh = nodes.map { node in
            var row = NodeRow(
                node: node, status: byID[node.id], manifest: manifest, masterVersion: Self.appVersion, now: now,
                lookNames: lookNames)
            row.attachProofHint(proved: proved.contains(node.id), connected: byID[node.id]?.connected == true)
            row.attachLoweredPicture(
                sources: pictureParts[node.id] ?? [], isReduced: reducedPictures.contains(node.id))
            if let part = relayParts[node.id] {
                row.attachInputs(received: part.received, held: part.held)
            }
            // TM.12: dòng "Camera" (mẫu `settings-node-camera`).
            if let report = byID[node.id]?.report {
                row.attachCamera(share: report.cameraShare, cameras: cameraEntries(node: node.id, report.cameras ?? []))
            }
            // TM.14m: dòng "Mạng", "Độ trễ phát", "Tiếng".
            return attachRemote(row, status: byID[node.id], settings: settings)
        }
        if fresh != rows { rows = fresh }
        updateLookProblems()
        let filtered = byID.filter { known.contains($0.key) }
        reportNodeLinks(from: statuses, to: filtered)
        if filtered != statuses { statuses = filtered }
        if requests != pending { pending = requests }
        // Lời báo của yêu cầu đã biến mất (đã ghép, huỷ) giữ tới khi thẻ xoá; yêu cầu còn chờ thì giữ.
        let assigned = Set(nodes.filter { !$0.assignment.displays.isEmpty }.map(\.id))
        var current = gate.warnings(
            statuses: list.filter { known.contains($0.nodeID) }, assigned: assigned, now: now,
            farRoom: NodeHostSettings.farRoomChecks)
        // TM.15: thiết bị thu đang vắng thì lỗi ở máy chủ (một cảnh báo riêng), không báo từng máy con.
        if programAudioStatus == .noDevice {
            current.removeAll { if case .noProgramAudio = $0 { true } else { false } }
        }
        if current != activeWarnings { activeWarnings = current }
        let names = Dictionary(nodes.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let problems = current.compactMap { warning -> WarningCenter.NodeProblem? in
            let id = NodeHostText.nodeID(of: warning)
            // TM.11: máy dự phòng rớt (kể cả ở đường xa) hay khác phiên bản đã có một dòng riêng nói rõ hậu quả.
            if warning.isCoveredByStandbyBanner, standby.coversWarning(of: id, now: now) { return nil }
            return WarningCenter.NodeProblem(
                key: NodeHostText.warningKey(warning),
                message: NodeHostText.warning(
                    warning, name: names[id] ?? NodeRegistry.defaultName, status: byID[id], now: now))
        }
        warnings?.setNodeProblems(
            problems + inputProblems + uplinkProblems + lookProblems + programAudioProblems
                + standby.problems(now: now))
    }

    // MARK: - Chuyển tiếp Nguồn vào (TM.9)

    /// Nhịp 1 giây: nguồn trong cảnh của các Đầu ra đích mà máy con đang nối được gán (tối đa 4, lớn nhất trước), nhịp
    /// khung theo số khung rớt của vòng dựng hình máy chủ, chỉnh hình theo nguồn; danh sách sẵn sàng thành sự kiện
    /// `inputs`. Tắt công tắc "Zoom và camera trên máy con" (``NodeHostSettings/relayInputs``) thì không nguồn nào
    /// được chuyển tiếp.
    private func updateRelay(_ environment: AppEnvironment, router: NodeRouter) async {
        guard let relay else { return }
        let plan: NodeInputPlan
        var nodeScenes: [NodeID: [RenderScene]] = [:]
        if environment.settings.value.nodeHost.relayInputs {
            let targets = await router.hub.connectedTargets
            let scenes = await router.hub.publishedScenes(for: targets)
            plan = NodeInputPlanner.plan(scenes: scenes, previous: relayPlan)
            for row in rows {
                let mine = await router.hub.publishedScenes(forNode: row.id)
                if !mine.isEmpty { nodeScenes[row.id] = mine }
            }
        } else {
            plan = NodeInputPlan()
        }
        guard self.relay === relay else { return }
        let sources = environment.settings.value.inputSources.sources
        // Tên như Thanh lớp (không đếm người: không đánh thức bộ điều khiển Zoom chỉ để lấy tên).
        func name(_ id: InputSourceID) -> String {
            sources.first { $0.id == id }?.name ?? LayerBarSummary.inputName(id, guests: 0)
        }
        var parts: [NodeID: (received: [String], held: [String])] = [:]
        for (nodeID, scenes) in nodeScenes {
            let part = plan.split(for: scenes)
            parts[nodeID] = (part.received.map(name), part.held.map(name))
        }
        relayParts = parts
        let held = plan.dropped.map(name)
        if held != heldInputNames { heldInputNames = held }
        if plan.selected != relayPlan {
            let names = plan.selected.map(\.rawValue).joined(separator: ", ")
            logger.info("Nguồn vào chuyển tiếp cho máy con: \(names, privacy: .public)")
        }
        relayPlan = plan.selected
        let rate = relayRate.record(droppedFrames: environment.frameHealth.droppedPerSecond.last ?? 0)
        var adjusts: [InputSourceID: SourceAdjust] = [:]
        var chromas: [InputSourceID: ChromaKey] = [:]
        for source in environment.settings.value.inputSources.sources {
            if let adjust = source.adjust?.clamped(), !adjust.isNone { adjusts[source.id] = adjust }
            if source.matteMode == .chroma, let key = source.chromaKey { chromas[source.id] = key }
        }
        relay.update(
            plan: Self.withoutOriginOnly(plan, nodeScenes: nodeScenes, nodes: rows.map(\.id)), adjusts: adjusts,
            chromas: chromas, frameRate: rate)
        let far = planFarPictures(
            environment, relay: relay, plan: plan, nodeScenes: nodeScenes,
            isReduced: rate < NodeInputBudget.fullFrameRate, name: name)
        await router.hub.setInputs(relay.inputs.attaching(far.far))
        if let farThrottle { await farThrottle.setYielding(far.yielding) }
        guard self.relay === relay else { return }
        var problems: [WarningCenter.NodeProblem] = []
        if !plan.dropped.isEmpty {
            problems.append(
                WarningCenter.NodeProblem(
                    key: "node-input-budget",
                    message: NodeHostText.inputBudgetWarning(dropped: plan.dropped.count)))
        }
        if !relay.failedSources.isEmpty {
            problems.append(
                WarningCenter.NodeProblem(key: "node-input-encoder", message: NodeHostText.inputEncoderWarning))
        }
        if let failed = farRelay?.failedSources, !failed.isEmpty {
            problems.append(
                WarningCenter.NodeProblem(
                    key: "node-far-encoder", message: NodeHostText.farEncoderWarning(failed.sorted().map(name))))
        }
        if problems != inputProblems {
            inputProblems = problems
        }
    }

    /// Hình đường xa (TM.17), nhịp 1 giây: đưa số liệu đường truyền của từng máy con đường xa cho ``NodeFarInputPlanner``
    /// (lõi), áp bậc cho bộ nén thứ hai, ghi phần đang gửi cho dòng "Hình gửi đi". Không có máy con đường xa thì không
    /// làm gì, danh sách nguồn như TM.9.
    private func planFarPictures(
        _ environment: AppEnvironment, relay: NodeInputRelay, plan: NodeInputPlan, nodeScenes: [NodeID: [RenderScene]],
        isReduced: Bool, name: (InputSourceID) -> String
    ) -> NodeFarInputPlanner.Plan {
        guard let farRelay else { return NodeFarInputPlanner.Plan() }
        let pictureDrops = relay.fanout.takeOverflows()
        let audioDrops = programAudio?.takeOverflows() ?? [:]
        let before = farPlanner.plan
        let farRows = rows.filter { statuses[$0.id]?.link == .far }
        guard !farRows.isEmpty else {
            if before != NodeFarInputPlanner.Plan() || !pictureParts.isEmpty {
                farPlanner = NodeFarInputPlanner()
                pictureParts = [:]
                reducedPictures = []
                farRelay.update(NodeFarInputPlanner.Plan())
            }
            return NodeFarInputPlanner.Plan()
        }
        let inputs = relay.inputs
        let sizes = relay.sourceSizes
        let settings = environment.settings.value.nodeHost
        let testCeiling = NodeHostSettings.farRateTestCeiling
        // Máy này không dựng được bộ nén HEVC thì coi như máy con nào cũng chỉ giải nén được H.264.
        let blocksHEVC = farRelay.isHEVCUnavailable
        var sources: [NodeID: [InputSourceID]] = [:]
        var ceilings: [NodeID: Double] = [:]
        var nodes: [NodeFarInputPlanner.Node] = []
        for row in farRows {
            guard let status = statuses[row.id] else { continue }
            let scenes = nodeScenes[row.id] ?? []
            let areas = NodeInputPlanner.areas(in: scenes)
            // Camera cắm ở chính máy con đó vẽ thẳng tại chỗ (TM.12).
            let own = InputSourceID.nodeCamera(node: row.id, key: "").rawValue
            let ids = plan.split(for: scenes).received.filter { id in
                inputs.ids.contains(id) && !id.rawValue.hasPrefix(own)
            }
            sources[row.id] = ids
            var decode = status.report?.decode
            if blocksHEVC { decode?.hevc = false }
            let ceiling = testCeiling ?? settings.pictureRateByNode[row.id]?.bitsPerSecond
            ceilings[row.id] = ceiling
            nodes.append(
                NodeFarInputPlanner.Node(
                    id: row.id, decode: decode,
                    demands: ids.compactMap { id in
                        sizes[id].map {
                            NodeFarDemand(id: id, area: areas[id] ?? 0, width: $0.width, height: $0.height)
                        }
                    },
                    stats: status.linkStats, grade: status.linkGrade, isConnected: status.connected,
                    drops: (pictureDrops[row.id] ?? 0) + (audioDrops[row.id] ?? 0),
                    sentBitsPerSecond: sendLedger?.bitsPerSecond(row.id) ?? 0,
                    recentBitsPerSecond: sendLedger?.recentBitsPerSecond(row.id), ceiling: ceiling))
        }
        let next = farPlanner.step(
            nodes, held: farRelay.failedSources, lanPixelRate: relay.activePixelRate, isReduced: isReduced,
            now: ProcessInfo.processInfo.systemUptime)
        farRelay.update(next)
        logFarPictures(before: before, after: next)
        let attached = inputs.attaching(next.far)
        pictureParts = sources.mapValues { ids in
            ids.compactMap { id in
                attached.item(id).map { NodeHostText.PictureEntry(name: name(id), item: $0) }
            }
        }
        reducedPictures = Set(
            next.limits.filter { id, limit in
                let start = NodeFarAssumptions.startLimit
                return limit < min(ceilings[id] ?? start, start)
            }.keys)
        return next
    }

    /// Nhật ký khi bậc của một nguồn hay trần của một máy con đổi.
    private func logFarPictures(before: NodeFarInputPlanner.Plan, after: NodeFarInputPlanner.Plan) {
        for (id, far) in after.far.sorted(by: { $0.key < $1.key }) where before.far[id] != far {
            if far.paused {
                logger.notice("Hình đường xa \(id.rawValue, privacy: .public): tạm dừng, nhường nguồn chính")
            } else {
                logger.notice(
                    "Hình đường xa \(id.rawValue, privacy: .public): bậc \(after.levels[id] ?? 0, privacy: .public), \(far.height, privacy: .public)p\(far.fps, privacy: .public) \(far.codec.rawValue, privacy: .public) \(far.bitrate / 1000, privacy: .public) kb/s"
                )
            }
        }
        for (id, limit) in after.limits {
            guard let old = before.limits[id], limit < old else { continue }
            let sign = farPlanner.lastCongestion(id)?.rawValue ?? String(localized: "cài đặt")
            logger.notice(
                "Trần hình gửi \(id.description, privacy: .public) hạ còn \(Int(limit / 1000), privacy: .public) kb/s (\(sign, privacy: .public))"
            )
        }
    }

    /// TM.9 với camera máy con (TM.12): máy con gốc dùng thẳng khung tại chỗ (không mở luồng chuyển tiếp), nên camera
    /// máy con chỉ được chuyển tiếp khi có máy con **khác** dùng nó.
    nonisolated static func withoutOriginOnly(
        _ plan: NodeInputPlan, nodeScenes: [NodeID: [RenderScene]], nodes: [NodeID]
    ) -> [InputSourceID] {
        plan.selected.filter { id in
            guard id.isNodeCamera else { return true }
            guard
                let origin = nodes.first(where: {
                    id.rawValue.hasPrefix(InputSourceID.nodeCamera(node: $0, key: "").rawValue)
                })
            else { return true }
            return nodeScenes.contains { node, scenes in
                node != origin && plan.split(for: scenes).received.contains(id)
            }
        }
    }

    // MARK: - Camera máy con gửi về (TM.12)

    /// Nhu cầu camera máy con (cảnh đang lên, "Luôn sẵn sàng", xem trước ở hộp Thêm camera) từ
    /// `CaptureSourcesController`. Áp ở nhịp 1 giây.
    func setUplinkDemand(_ demands: [NodeUplinkDemand]) {
        uplinkDemand = demands
    }

    /// Một camera máy con chọn được ở hộp Thêm camera.
    struct NodeCameraChoice: Identifiable, Hashable {
        var id: InputSourceID
        var ref: NodeCameraRef
        var name: String
        var nodeName: String
    }

    /// Camera của các máy con đang nối đã cho dùng camera, và tên các máy con đang nối chưa cho dùng (hay chưa có
    /// quyền Camera), cho hộp Thêm camera (mẫu `camera-add-node`).
    func nodeCameraOffer() -> (choices: [NodeCameraChoice], unavailable: [String]) {
        var choices: [NodeCameraChoice] = []
        var unavailable: [String] = []
        for row in rows {
            guard let status = statuses[row.id], status.connected, let report = status.report,
                let share = report.cameraShare
            else { continue }
            guard share == .on else {
                unavailable.append(row.name)
                continue
            }
            for camera in report.cameras ?? [] {
                let ref = NodeCameraRef(node: row.id, key: camera.key)
                choices.append(
                    NodeCameraChoice(
                        id: .nodeCamera(node: row.id, key: camera.key), ref: ref, name: camera.name,
                        nodeName: row.name))
            }
        }
        return (choices, unavailable)
    }

    /// Tên máy con và tên camera (theo báo cáo mới nhất) của một camera máy con; `nil` khi không biết.
    func nodeCameraNames(_ ref: NodeCameraRef) -> (node: String?, camera: String?) {
        guard let node = ref.node else { return (nil, nil) }
        let name = rows.first { $0.id == node }?.name
        let camera = statuses[node]?.report?.cameras?.first { $0.key == ref.key }?.name
        return (name, camera)
    }

    /// Số giây máy con của camera `id` đã mất liên lạc (camera đang được cần); `nil` khi không mất.
    func uplinkLostSeconds(_ id: InputSourceID, now: Date = Date()) -> Int? {
        guard uplinkHeld[id] == .nodeOffline, let since = uplinkHeldSince[id] else { return nil }
        return Int(now.timeIntervalSince(since))
    }

    /// Camera máy con đang nhận khung (10 giây vừa qua).
    func uplinkReceiving(_ id: InputSourceID) -> Bool {
        uplinkReceiver?.receiving(id) ?? false
    }

    private func cameraEntries(node: NodeID, _ cameras: [NodeCameraInfo]) -> [NodeHostText.CameraEntry] {
        let sources = environment?.settings.value.inputSources.sources ?? []
        return cameras.map { camera in
            let id = InputSourceID.nodeCamera(node: node, key: camera.key)
            let source = sources.first { $0.id == id }?.name
            return NodeHostText.CameraEntry(name: camera.name, source: source, sending: uplinkPlan.order.contains(id))
        }
    }

    /// Camera máy con đang có khung (đang gửi hay giữ khung cuối).
    func uplinkHasFrame(_ id: InputSourceID) -> Bool {
        uplinkReceiver?.hasFrame(id) ?? false
    }

    /// Nhịp 1 giây: lập `NodeUplinkPlanner` (tối đa 2 camera, ưu tiên đang lên hình), gửi `uplinks` từng máy con, cho
    /// bên nhận biết nguồn nào được nhận từ máy nào, gỡ khỏi hub nguồn thôi được cần, cảnh báo nguồn bị giữ.
    private func updateUplinks(_ environment: AppEnvironment, router: NodeRouter) async {
        guard let receiver = uplinkReceiver else { return }
        let states = statuses.mapValues { NodeUplinkNodeState(status: $0) }
        let plan = NodeUplinkPlanner.plan(demands: uplinkDemand, nodes: states, previous: Set(uplinkPlan.order))
        let targets = Set(plan.byNode.keys).union(uplinkNodes).sorted()
        for node in targets {
            await router.hub.setUplinks(plan.uplinks(for: node), for: node)
        }
        guard self.router === router, uplinkReceiver === receiver else { return }
        uplinkNodes = Set(plan.byNode.keys)
        receiver.setRequested(plan.owners)
        if plan.order != uplinkPlan.order {
            let names = plan.order.map(\.rawValue).joined(separator: ", ")
            logger.info("Camera máy con gửi về: \(names, privacy: .public)")
        }
        uplinkPlan = plan
        let sending = Set(plan.order)
        if sending != uplinkSending { uplinkSending = sending }
        let demanded = Set(uplinkDemand.map(\.id))
        let gone = uplinkKnown.subtracting(demanded)
        if !gone.isEmpty {
            receiver.forget(gone)
        }
        uplinkKnown = demanded

        let now = Date()
        var held: [InputSourceID: NodeUplinkHoldReason] = [:]
        for item in plan.held {
            held[item.id] = item.reason
        }
        uplinkHeldSince = uplinkHeldSince.filter { held[$0.key] != nil }
        for id in held.keys where uplinkHeldSince[id] == nil {
            uplinkHeldSince[id] = now
        }
        if held != uplinkHeld { uplinkHeld = held }

        let sources = environment.settings.value.inputSources
        let nodeNames = Dictionary(rows.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let demandOf = Dictionary(uplinkDemand.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func cameraName(_ id: InputSourceID) -> String { sources[id]?.name ?? id.rawValue }
        func nodeName(_ id: InputSourceID) -> String {
            demandOf[id]?.camera.node.flatMap { nodeNames[$0] } ?? NodeRegistry.defaultName
        }
        var problems: [WarningCenter.NodeProblem] = []
        let overBudget = plan.held.filter { $0.reason == .overBudget }.map(\.id)
        if !overBudget.isEmpty {
            problems.append(
                WarningCenter.NodeProblem(
                    key: "node-uplink-budget",
                    message: NodeHostText.uplinkHeldWarning(
                        .overBudget, camera: overBudget.map(cameraName).joined(separator: ", "), node: "")))
        }
        for item in plan.held where item.reason != .overBudget {
            // Mất liên lạc: báo sau ân hạn 15 giây như cảnh báo máy con.
            if item.reason == .nodeOffline, let since = uplinkHeldSince[item.id], now.timeIntervalSince(since) < 15 {
                continue
            }
            problems.append(
                WarningCenter.NodeProblem(
                    key: "node-uplink.\(item.id.rawValue)",
                    message: NodeHostText.uplinkHeldWarning(
                        item.reason, camera: cameraName(item.id), node: nodeName(item.id))))
        }
        if problems != uplinkProblems {
            uplinkProblems = problems
        }
    }

    // MARK: - Danh sách cần có

    struct ManifestInputs: Equatable, Sendable {
        var groups: NodeManifestSources.Groups
        var fonts: [String]
        var wholeLibrary: Bool
        /// Số tệp của chương trình và cảnh đang lên màn, không tính Bảng bấm nhanh hay cả thư viện (TM.18).
        var programCount: Int
    }

    private struct FontsKey: Equatable {
        var revision: Int
        var planID: UUID?
    }

    private func refreshManifest(_ environment: AppEnvironment, hub: NodeHub, now: Date) {
        guard manifestTask == nil, let mediaURL else { return }
        let inputs = currentManifestInputs(environment)
        let due = now.timeIntervalSince(manifestBuiltAt) >= Self.manifestRefresh
        guard inputs != manifestInputs || manifestDirty || due else { return }
        manifestInputs = inputs
        manifestDirty = false
        manifestBuiltAt = now
        let previous = manifest
        let ids = inputs.groups.onAir + inputs.groups.next + inputs.groups.rest
        var urls: [MediaID: URL] = [:]
        for id in ids where urls[id] == nil {
            if let url = mediaURL(id) {
                urls[id] = url
            }
        }
        let table = urls
        manifestTask = Task { [weak self] in
            let result = await Self.buildManifest(inputs, urls: table, previous: previous)
            guard !Task.isCancelled, let self, self.router?.hub === hub else { return }
            self.manifestTask = nil
            if result.unresolvedCount > 0 {
                let count = result.unresolvedCount
                self.logger.notice("Danh sách cần có: bỏ \(count, privacy: .public) media không tìm thấy tệp")
            }
            guard result.manifest != previous else { return }
            self.manifest = result.manifest
            await hub.setManifest(result.manifest)
        }
    }

    /// Đọc cỡ, ngày sửa của các tệp ở hàng đợi riêng rồi dựng danh sách.
    nonisolated private static func buildManifest(
        _ inputs: ManifestInputs, urls: [MediaID: URL], previous: MediaManifest?
    ) async -> MediaManifestBuildResult {
        await withCheckedContinuation { continuation in
            factsQueue.async {
                var facts: [MediaID: MediaFileFacts] = [:]
                for (id, url) in urls {
                    guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                        let size = values.fileSize
                    else {
                        continue
                    }
                    facts[id] = MediaFileFacts(
                        fileExtension: url.pathExtension.lowercased(), byteCount: size,
                        modifiedAt: values.contentModificationDate ?? Date(timeIntervalSince1970: 0))
                }
                let result = MediaManifestBuilder.build(
                    onAir: inputs.groups.onAir, next: inputs.groups.next, rest: inputs.groups.rest,
                    facts: { facts[$0] }, fonts: inputs.fonts, wholeLibrary: inputs.wholeLibrary, previous: previous)
                continuation.resume(returning: result)
            }
        }
    }

    /// Ba nhóm media: cảnh đang lên màn, mục kế tiếp của chương trình, phần còn lại (chương trình, Bảng bấm nhanh, cả
    /// thư viện khi bật).
    private func currentManifestInputs(_ environment: AppEnvironment) -> ManifestInputs {
        let library = environment.library
        let plan = environment.activePlan
        let scenes = lastPublication.map { [$0.program, $0.broadcast, $0.stage] } ?? []
        // TM.8: media của Cảnh riêng (ảnh nền, logo) cũng đang lên màn của máy con.
        let lookScenes = lookOutputs.keys.sorted().compactMap { lookOutputs[$0]?.scene }
        let planItems = (plan?.items ?? []).map { item in
            (id: item.id, media: Self.media(of: item, library: library))
        }
        var liveItemID: UUID?
        if case .planItem(let planID, let itemID)? = environment.show?.state.live?.source, planID == plan?.id {
            liveItemID = itemID
        }
        var extra: [MediaID] = []
        for slot in environment.quickBoardAllSlots {
            switch slot.item.target {
            case .media(let id, _):
                extra.append(id)
            case .document(let id), .slide(let id, _):
                if let presentation = library?.presentations[id] {
                    extra.append(contentsOf: LibraryStore.mediaReferences(in: presentation))
                }
            case .macro, .ledCountdown, .zoomRibbon, .input:
                break
            }
        }
        let wholeLibrary = environment.settings.value.nodeHost.copyWholeLibrary
        if wholeLibrary, let library {
            extra.append(contentsOf: library.media.keys.sorted { $0.rawValue < $1.rawValue })
        }
        // TM.13: nhạc đang phát (đứng đầu nhóm đang lên màn) và hàng chờ nhạc (nhóm còn lại).
        let showState = environment.show?.state
        extra.append(contentsOf: showState?.audioQueue ?? [])
        let groups = NodeManifestSources.groups(
            scenes: scenes, lookScenes: lookScenes, planItems: planItems, liveItemID: liveItemID, extra: extra,
            audio: showState?.audio.map { [$0.mediaID] } ?? [],
            holding: holdingMedia(environment))
        let program = Set(groups.onAir + groups.next + planItems.flatMap { $0.media })
        return ManifestInputs(
            groups: groups, fonts: programFonts(environment), wholeLibrary: wholeLibrary, programCount: program.count)
    }

    /// Tệp Trang chờ đã chọn cho các phòng phụ, không trùng, thứ tự cố định.
    private func holdingMedia(_ environment: AppEnvironment) -> [MediaID] {
        let pages = holdingTest.map { [$0] } ?? Array(environment.settings.value.nodeHost.holdingByNode.values)
        return Set(pages.filter(\.isActive).compactMap(\.mediaID)).sorted()
    }

    /// Phông của chương trình, chỉ tính lại khi nội dung hay chương trình đổi.
    private func programFonts(_ environment: AppEnvironment) -> [String] {
        let key = FontsKey(revision: environment.contentRevision, planID: environment.activePlan?.id)
        guard key != fontsKey else { return fonts }
        fontsKey = key
        if let plan = environment.activePlan, let provider = environment.content {
            fonts = PreflightContent.fonts(plan: plan, provider: provider).map(\.family)
        } else {
            fonts = []
        }
        return fonts
    }

    /// Media của một mục, kể cả nhạc của mục (TM.13: tự phát hay không).
    private static func media(of item: ServicePlanItem, library: LibraryStore?) -> [MediaID] {
        var ids = visualMedia(of: item, library: library)
        if let audio = item.audio?.mediaID, !ids.contains(audio) {
            ids.append(audio)
        }
        return ids
    }

    private static func visualMedia(of item: ServicePlanItem, library: LibraryStore?) -> [MediaID] {
        switch item {
        case .media(let value):
            return [value.mediaID]
        case .presentation(let value):
            guard let library, let presentation = library.presentations[value.presentationID] else { return [] }
            var ids = LibraryStore.mediaReferences(in: presentation)
            if let themeID = value.themeID ?? presentation.themeID,
                let background = library.themes[themeID]?.background.mediaID
            {
                ids.append(background)
            }
            return ids
        case .header, .note, .scripture:
            return []
        }
    }

    // MARK: - Keychain

    /// Khi tắt, đọc danh sách đã lưu để thẻ Máy con vẫn hiện (mờ, chỉ xem).
    func loadStoredForDisplay(_ environment: AppEnvironment) {
        guard router == nil else { return }
        Task { [weak self] in
            let loaded = await NodeKeychainStore.load()
            guard let self, self.router == nil else { return }
            switch loaded {
            case .archive(let archive):
                let now = Date()
                let settings = environment.settings.value.nodeHost
                self.rows = archive.nodes.map {
                    self.attachRemote(
                        NodeRow(node: $0.node, status: nil, manifest: nil, masterVersion: Self.appVersion, now: now),
                        status: nil, settings: settings)
                }
            case .empty:
                self.rows = []
            case .unreadable:
                self.archiveUnreadable = true
            case .unavailable:
                self.archiveUnavailable = true
            }
        }
    }

    private func loadArchive(into registry: NodeRegistry, hub: NodeHub, router: NodeRouter) async {
        switch await NodeKeychainStore.load() {
        case .archive(let archive):
            let dropped = await registry.load(archive)
            // Kèm đường nối lần trước (TM.14): máy con đường xa hiện đúng trước khi nối lại.
            await hub.restore(await registry.nodes)
            savedArchive = await registry.archive
            lastSave = Date()
            let count = savedArchive.nodes.count
            logger.notice("Đã nạp \(count, privacy: .public) máy con đã ghép, bỏ \(dropped, privacy: .public)")
        case .empty:
            savedArchive = NodeRegistryArchive()
        case .unreadable:
            archiveUnreadable = true
            savedArchive = NodeRegistryArchive()
        case .unavailable:
            archiveUnavailable = true
            savedArchive = NodeRegistryArchive()
            await router.setCredentialsPending(true)
        }
    }

    /// Đọc lại danh sách đã ghép khi lần trước Keychain chưa trả lời (C4). Nạp được thì gộp với máy vừa ghép trong lúc
    /// chờ (máy vừa ghép thắng khi trùng), lưu ngay, và bỏ `503` chờ để máy con nối lại bằng mã cũ.
    private func retryArchive(registry: NodeRegistry, hub: NodeHub, router: NodeRouter) async {
        let loaded = await NodeKeychainStore.load(attempts: 1)
        guard self.router === router, archiveUnavailable else { return }
        switch loaded {
        case .unavailable:
            return
        case .archive(let archive):
            let fresh = await registry.archive
            var merged = fresh
            for saved in archive.nodes where !fresh.nodes.contains(where: { $0.id == saved.id }) {
                merged.nodes.append(saved)
            }
            _ = await registry.load(merged)
            await hub.restore(await registry.nodes)
            let count = merged.nodes.count
            logger.notice("Đã nạp lại \(count, privacy: .public) máy con đã ghép sau khi Keychain trả lời")
        case .empty:
            break
        case .unreadable:
            archiveUnreadable = true
        }
        archiveUnavailable = false
        await router.setCredentialsPending(false)
        await saveArchiveIfNeeded(registry, force: true)
    }

    private func saveArchiveIfNeeded(_ registry: NodeRegistry, force: Bool = false) async {
        // Chưa đọc được danh sách cũ: ghi lúc này sẽ đè mất các máy đã ghép (C4).
        guard !archiveUnavailable else { return }
        let current = await registry.archive
        let now = Date()
        guard
            force
                ? current != savedArchive
                : NodeRegistryArchive.needsSave(saved: savedArchive, current: current, lastSave: lastSave, now: now)
        else {
            return
        }
        if await NodeKeychainStore.save(current) {
            savedArchive = current
            lastSave = now
            archiveUnreadable = false
        }
    }

    // MARK: - Mạng

    /// Đường `/node/…` trên máy chủ chung. `RemotePeer.origin` do ``RemoteConnection`` tính từ địa chỉ và cài đặt lúc nhận
    /// kết nối: mạng nội bộ, hay dải VPN đang bật (TM.14, đường xa: có trần theo thiết bị và đếm byte đã gửi). Mã thiết bị
    /// đã giữ mọi đường trừ ghép.
    nonisolated static func takeover(
        router: NodeRouter, files: NodeMediaFiles, inputs: (any NodeInputServing)? = nil,
        uplinks: (any NodeUplinkServing)? = nil, programAudio: (any NodeProgramAudioServing)? = nil,
        sent: NodeSendLedger? = nil, standby: StandbyAccess? = nil
    ) -> RemoteConnection.Takeover {
        RemoteConnection.Takeover(
            maxBody: HTTPRequestParser.maxBodyLimit,
            handles: { NodeRouter.handles($0) },
            serve: { request, peer, transport in
                let isFar = peer.origin == .remote
                let nodePeer = NodePeer(
                    address: peer.address, isLocal: peer.origin != .outside, link: isFar ? .far : .lan,
                    localAddress: transport.localAddress)
                var identify: NodeConnection.Identify?
                if isFar {
                    identify = { nodeID in await transport.identify(device: nodeID.description) }
                }
                let outcome = await NodeConnection.serve(
                    request, peer: nodePeer, router: router, files: files, inputs: inputs, uplinks: uplinks,
                    programAudio: programAudio, now: Date(),
                    receive: { maximum in await transport.receive(maximum: maximum) },
                    close: { await transport.close() }, identify: identify, sent: isFar ? sent : nil,
                    library: standby?.files,
                    send: { data in await transport.send(data) })
                if case .answered(let status) = outcome {
                    standby?.served(path: request.path, status: status, address: peer.address)
                }
                switch outcome {
                case .answered(let status): return .answered(status)
                case .streamed: return .streamed
                case .media(let status, _): return .answered(status)
                case .input(let status, _): return status == 200 ? .streamed : .answered(status)
                // TM.12: `101` rồi đọc bản ghi camera máy con tới khi đóng.
                case .uplink(let status, _): return status == 101 ? .streamed : .answered(status)
                }
            })
    }

    /// Quảng bá Bonjour: tên máy chủ, TXT có mã máy chủ, tên, phiên bản giao thức. `NWListener.Service` dựng ở hàng
    /// đợi của máy chủ (``LocalWebServer/Advertisement``).
    nonisolated static func advertisement(masterID: UUID, name: String, term: Int = 0) -> LocalWebServer.Advertisement {
        LocalWebServer.Advertisement(
            name: name, type: NodeBonjour.serviceType,
            txt: NodeBonjour.txt(masterID: masterID, name: name, term: term))
    }
}

/// Cảnh đầu ra gửi `NodeHub` kèm mốc áp ("Đổi đồng khung", TM.7b; `nil` là áp ngay).
struct OutputPush: Sendable {
    var publication: ScenePublication
    var applyAt: Date?
}

/// Cảnh các kênh riêng (TM.8) gửi `NodeHub` kèm mốc áp (TM.7b).
struct LookPush: Sendable {
    var scenes: [NodeChannel: RenderScene]
    var applyAt: Date?
}

/// Một gói phụ đề kèm vùng phụ đề của các Cảnh riêng (TM.8), đi qua hộp thư tới `NodeHub.setCaptions`.
struct CaptionsPush: Sendable {
    var captions: NodeCaptions
    var placements: [UUID: NodeCaptions.Placement]?
}

/// Một ảnh nhỏ cần dựng.
private struct ThumbnailJob: Sendable {
    var channel: NodeChannel
    var scene: RenderScene
}

/// Tìm tệp media cho ảnh nhỏ của kênh máy con (cùng bảng với Danh sách cần có).
private struct NodeThumbnailLocator: MediaLocator {
    let resolve: @Sendable (MediaID) -> URL?

    func url(for id: MediaID) -> URL? {
        resolve(id)
    }
}

/// Ảnh vừa dựng, chuyển từ luồng dựng về luồng chính. `CGImage` không đổi sau khi tạo nên chuyển an toàn.
private final class NodeThumbnailImage: @unchecked Sendable {
    let image: CGImage

    init(image: CGImage) {
        self.image = image
    }
}
