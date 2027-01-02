import AppKit
import CoreModel
import Importers
import LibraryStore
import Observation
import RenderEngine
import Scripture
import UniformTypeIdentifiers
import os

/// Chế độ của cửa sổ chính.
enum WorkspaceMode: String, CaseIterable, Sendable {
    case live
    case editor
}

/// Mọi thành phần sống suốt phiên chạy, tạo đúng thứ tự ở ``start()`` và truyền qua `environment`.
///
/// Thứ tự (đặc tả T1.7 mục 1): lõi dựng hình → thư viện → Kinh Thánh, nguồn nội dung, bộ dựng cảnh, nơi nhận cảnh,
/// lõi điều phối → nối thay đổi thư viện vào lõi điều phối → gắn đầu ra theo cài đặt.
@MainActor @Observable final class AppEnvironment {
    enum Phase: Equatable {
        case starting
        case ready
        /// Máy không có Metal: báo rồi thoát.
        case renderUnavailable(String)
        /// Thư mục thư viện trong cài đặt không còn (ổ ngoài rút ra).
        case libraryMissing(URL)
        /// Mở thư viện lỗi.
        case libraryFailed(URL, String)
    }

    private(set) var phase: Phase = .starting
    let settings: SettingsStore
    let outputs = OutputRouter()
    /// Nguồn Zoom: chụp cửa sổ Zoom làm nguồn vào (TZ.3).
    let zoomSource = ZoomSourceController()
    /// Khung hình Zoom nhận riêng qua Cầu nối (TZ.7), cùng vào Hub Nguồn vào với chụp cửa sổ.
    let zoomFeeds = ZoomFeedHub()
    /// Sân khấu Zoom dựng sẵn (`zoom-stage`, TZ.8 + TZ.12 đợt 1b).
    @ObservationIgnored private(set) lazy var zoomStage = ZoomStageSource(feeds: zoomFeeds)
    /// Phòng Zoom vào bằng Cầu nối (TZ.8): phòng đã lưu, vào, rời, người đang nói lên `zoom-speaker`.
    /// Dải Zoom dưới LED dựng sẵn (`zoom-ribbon`, TB.6).
    @ObservationIgnored private(set) lazy var zoomRibbon = ZoomRibbonSource(feeds: zoomFeeds)
    @ObservationIgnored private(set) lazy var zoomMeeting = ZoomMeetingController(
        feeds: zoomFeeds, stage: zoomStage, ribbon: zoomRibbon, audio: zoomAudio)
    /// Tiếng Zoom ra hội trường (TZ.13a): chỉ khi hình Zoom đang trên LED, không tập dượt.
    @ObservationIgnored let zoomAudio = ZoomAudioOutput()
    /// Sân khấu đang tản ra trước khi rời LED (`F4`), chặn bấm lại giữa chừng.
    @ObservationIgnored var zoomStageLeaving = false
    /// ``RibbonSample``: đã đặt khối Dải Zoom theo `TC_DIAG_RIBBON_FRAME` (chỉ lần đầu).
    @ObservationIgnored var ribbonSampleFrameApplied = false
    /// Dải tua dưới khung LED (T1.24): lớp người dùng chọn để tua; `nil` thì tự chọn (Clip, Nền, Lớp phủ, Âm thanh).
    var transportChoice: TransportLayer?
    /// Đích tua đang gộp từ lệnh tua bước (chưa gửi): dải tua hiện kim mờ ở đó.
    var transportPending: TransportPending?
    @ObservationIgnored var transportPendingTask: Task<Void, Never>?
    /// Hẹn xét lại "clip có tiếng đang phát" lúc clip phát hết (``refreshClipAudioForZoom()``).
    @ObservationIgnored var clipAudioRecheck: Task<Void, Never>?
    /// Nút "Quay lại" hiện 5 giây sau khi kéo chuột tua (hàng lớp, thanh tua LED), Phuoc chọn A 2026-12-30.
    var seekUndo: SeekUndoOffer?
    @ObservationIgnored var seekUndoTask: Task<Void, Never>?
    /// Gửi hình gửi Zoom lên phòng qua Cầu nối (TZ.14).
    @ObservationIgnored private(set) lazy var zoomSend = ZoomSendController()
    /// Ghi hình (TG.1): ghi "hình gửi Zoom" hoặc Màn LED ra tệp .mov kèm tiếng.
    let recording = RecordingController()
    /// Chế độ Chỉnh vị trí khối Zoom và phụ đề trên xem trước LED (TB.8).
    let livePlacementEditor = LivePlacementEditor()
    /// Nguồn bắt hình của máy: cửa sổ, ứng dụng, màn hình (TZ.4).
    let captureSources = CaptureSourcesController()
    /// Camera ảo cho Zoom, Meet, Teams (TZ.2).
    let virtualCamera = VirtualCameraController()
    /// Chia sẻ hình sang app khác qua Syphon (TX.1).
    let sharedOutputs = SharedOutputController()
    /// Cài, cập nhật gói Cầu nối Zoom ngay trong app (TZ.16).
    let zoomKit = ZoomBridgeKitInstaller()
    let warnings = WarningCenter()
    /// Màn chắn (TR.3): giữ hình trên màn đầu ra và mở lại Hệ thống khi sập.
    let curtain = CurtainClient()
    /// Giám sát treo và nhật ký sự cố cục bộ (TR.4).
    let diagnostics = AppDiagnostics()
    private(set) var frameHealth = FrameHealth()
    /// Hộp sửa Nền chuyển động đang mở (N7.3): `media` là `nil` khi tạo nền mới. Khung Media trình bày hộp này.
    var generatedBackgroundEdit: GeneratedBackgroundEditRequest?
    /// Bảng "Mốc của clip" đang mở (N3b.2). Khung Media trình bày bảng này.
    var mediaCueEdit: MediaCueEditRequest?
    /// Bảng "Lệch tiếng" của một clip đang mở từ menu thẻ (Phuoc 2026-12-30). Khung Media trình bày bảng này.
    var audioOffsetEdit: AudioOffsetEditRequest?
    /// Lần bấm "Về đang chiếu" gần nhất (`⌃⌘L`): khung Chương trình, lưới trang, vùng giữa theo dõi số đếm để quay về.
    var liveReveal: LiveRevealRequest?
    /// "Phông camera: Mờ" ở ô Zoom (TV.6): làm mờ phông camera trên hình gửi Zoom cho buổi này. Không lưu: mở lại app
    /// thì về theo bố cục.
    private(set) var broadcastBlurCamera = false
    /// Thẻ media khung Media phải mở tới, chờ khung Media nhận (khung đang ẩn thì nhận khi hiện lại).
    var pendingMediaReveal: LiveReveal.MediaTarget?

    private(set) var engine: RenderEngine?
    private(set) var library: LibraryStore?
    private(set) var bible: BibleStore?
    private(set) var content: LibraryProvider?
    private(set) var show: ShowController?
    /// Lớp Âm thanh ngay sau khi Hệ thống tạm dừng vì mất loa; cắm lại mà lớp vẫn y vậy thì tự phát tiếp.
    @ObservationIgnored private var audioPausedForDeviceLoss: AudioLayerState?
    /// Sổ trạng thái buổi nhóm (TR.2): ảnh chụp để mở lại sau crash.
    private var journal: ShowJournal?
    /// Lần mở này đã khôi phục buổi nhóm, hoặc vào chế độ an toàn (TR.2). Dải báo ở màn điều khiển đọc giá trị này.
    var recovery: RecoveryNotice?
    @ObservationIgnored private var didCheckRecovery = false
    /// Dịch vụ cả phiên đã bật (``startServices()``), và đang chờ thư viện mở được để bật.
    @ObservationIgnored private var servicesStarted = false
    @ObservationIgnored private var servicesPending = false
    /// Đang mở thư viện: lần gọi chồng bị bỏ qua.
    @ObservationIgnored private var isOpeningLibrary = false
    /// Thông báo gắn, tháo ổ của macOS (theo dõi ổ thư viện).
    @ObservationIgnored private var volumeObservers: [any NSObjectProtocol] = []
    /// Thư mục thư viện có ổ vừa bị tháo (giữ cả khi bạn đã ẩn cảnh báo), để biết lúc gắn lại cần theo dõi lại.
    @ObservationIgnored private var unmountedLibraryRoot: URL?
    /// Phiên trước đọc lúc quyết khôi phục, chờ báo vào nhật ký sự cố (TR.4).
    @ObservationIgnored private var pendingLaunchCheck:
        (previous: ShowJournal.PreviousSession?, lastAlive: Date?, lastCommands: [String], at: Date)?
    /// Bản dịch Kinh Thánh đã mở được, theo tên.
    private(set) var translations: [TranslationInfo] = []
    /// Bản dịch đã mở, theo mã viết thường.
    private(set) var openedTranslations: [String: BibleTranslation] = [:]
    /// Tăng mỗi khi thư viện báo nội dung đổi: giao diện đọc số này để dựng lại lưới trang của nguồn đang xem.
    private(set) var contentRevision = 0
    /// Bộ trình chiếu bạn bấm "Soạn" ở chế độ Trực tiếp; chế độ Soạn thảo mở bộ này (T1.9).
    var editingPresentationID: UUID?
    /// Tăng mỗi lần "Sửa bài hát…" ở màn trình chiếu: mở cửa sổ Soạn thảo riêng (2026-12-03).
    private(set) var editRequest = 0
    /// Danh sách phát vừa xoá (T1.21): `⌘Z` ở chế độ Trực tiếp khôi phục từ thùng rác. Sửa chương trình thì bỏ.
    @ObservationIgnored var playlistUndo: TrashTicket? {
        didSet { undoOrder.track(.playlist, present: playlistUndo != nil) }
    }
    /// Lớp đang phát tiếp theo danh sách phát (T1.21 phần video), theo lớp.
    @ObservationIgnored var playlistFollows: [LayerKind: PlaylistFollow] = [:]
    /// Bài hát, bộ trình chiếu vừa xoá khỏi thư viện, để `⌘Z` lấy lại (T1.15 PR 2).
    @ObservationIgnored var presentationUndo: TrashTicket? {
        didSet { undoOrder.track(.presentation, present: presentationUndo != nil) }
    }
    /// Mẫu chương trình vừa xoá vào thùng rác, để `⌘Z` lấy lại (TD.1).
    @ObservationIgnored var templateUndo: TrashTicket? {
        didSet { undoOrder.track(.template, present: templateUndo != nil) }
    }
    /// Chương trình buổi nhóm vừa xoá vào thùng rác, để `⌘Z` lấy lại (2026-12-20).
    @ObservationIgnored var planUndo: PlanUndo? {
        didSet { undoOrder.track(.plan, present: planUndo != nil) }
    }
    /// Thay đổi gần nhất của Claude ngoài chương trình đang mở (K7): `⌘Z` gỡ được.
    @ObservationIgnored var agentUndo: AgentUndo? {
        didSet { undoOrder.track(.agent, present: agentUndo != nil) }
    }
    /// Thao tác nhanh vừa xoá vào thùng rác (TD.4 PR 2b), để Hoàn tác.
    @ObservationIgnored var macroUndo: TrashTicket?
    /// Bản nháp của trình soạn Cảnh đầu ra (cảnh đang lên màn, chưa áp dụng); giữ khi đóng cửa sổ (TB.2).
    @ObservationIgnored var lookEditorDraft: OutputLook?
    /// Hộp Quản lý Thao tác nhanh đang mở; giá trị là Thao tác nhanh chọn sẵn (`nil` trong hộp: chọn cái đầu).
    var macroManager: MacroManagerRequest?
    /// Bảng "Lưu đang chiếu thành Thao tác nhanh" đang mở (TD.10), kèm ô sẽ ghim.
    var macroCapture: MacroCaptureRequest?
    /// Bảng "Hành động của mục" đang mở (TD.9 PR 2), kèm mục chương trình.
    var itemActions: ItemActionsRequest?
    /// Hộp thoại "Tạo Vòng trước giờ nhóm" đang mở (TD.6), kèm media chọn sẵn.
    var preServiceLoopDraft: PreServiceLoopDraft?
    /// Hộp "Mở gói mang đi" đang mở (G2), kèm tệp `.tcbundle` đã chọn.
    var bundleOpen: BundleOpenRequest?
    /// Lần tới giờ nhóm người trực đã bấm "Bỏ qua" ở dải báo (TD.6), theo giờ bắt đầu.
    var dismissedPlannedStart: Date?
    /// Vòng báo giây còn lại của video, nhạc cho chữ động (TD.5 PR 2).
    @ObservationIgnored var mediaRemainingTask: Task<Void, Never>?
    /// Ngăn cũ của các media vừa chuyển ngăn (T1.23): `⌘Z` ở chế độ Trực tiếp trả về. Xoá danh sách phát thì bỏ.
    @ObservationIgnored var mediaRoleUndo: [MediaID: MediaRole?]? {
        didSet { undoOrder.track(.mediaRole, present: mediaRoleUndo != nil) }
    }
    /// Media vừa xoá khỏi thư viện từ khung Media (2026-12-20): `⌘Z` ở chế độ Trực tiếp khôi phục từ thùng rác media.
    @ObservationIgnored var mediaDeleteUndo: MediaTrashTicket? {
        didSet { undoOrder.track(.mediaDelete, present: mediaDeleteUndo != nil) }
    }
    /// Lần thay media bằng tệp khác gần nhất (Phuoc 2026-12-30): `⌘Z` trả mọi chỗ dùng về media cũ.
    @ObservationIgnored var mediaReplaceUndo: MediaReplaceTicket? {
        didSet { undoOrder.track(.mediaReplace, present: mediaReplaceUndo != nil) }
    }
    /// Tên media vừa xoá ở khung Media, cho thông báo "Mở thùng rác · Hoàn tác" (2026-12-29); `nil` là không hiện.
    var mediaDeletedNotice: String?
    /// Chọn nhiều thẻ ở khung Media để xoá một lần (Phuoc 2026-12-30).
    let mediaSelection = MediaSelection()
    /// Lần gắn, gỡ ở trang gần nhất từ màn Trực tiếp (T1.29), để `⌘Z` hoàn tác. Sửa chương trình thì bỏ.
    @ObservationIgnored var slideEditUndo: SlideEditOutcome? {
        didSet { undoOrder.track(.slideEdit, present: slideEditUndo != nil) }
    }
    /// Cảnh đi kèm cũ của lần gắn, đổi, gỡ gần nhất (T1.31), để `⌘Z` hoàn tác.
    @ObservationIgnored var attachedLookUndo: AttachedLookUndo? {
        didSet { undoOrder.track(.attachedLook, present: attachedLookUndo != nil) }
    }
    /// Đang gửi "Chiếu lần này, giữ Cảnh đang có" (``keepingCurrentLook(_:)``).
    @ObservationIgnored var keepsLookWhileSending = false
    /// Bước hoàn tác mới nhất giữa các biến `…Undo` ở trên và chồng hoàn tác của chương trình (G3): `⌘Z` hoàn tác
    /// thao tác vừa làm, không theo thứ tự cố định.
    @ObservationIgnored var undoOrder = UndoOrder<UndoSlot>() {
        didSet { undoRevision &+= 1 }
    }
    /// Tăng mỗi khi `undoOrder` đổi: các biến `…Undo` không quan sát được, menu Sửa đọc số này để ghi lại tên việc sẽ
    /// hoàn tác (đề xuất 57).
    private(set) var undoRevision = 0
    /// Ô Xem thử đang mở (T1.28, `PreviewTrialCommands.swift`); `nil` khi đóng.
    var previewTrial: PreviewTrial?
    @ObservationIgnored var previewTrialTask: Task<Void, Never>?
    /// Lời báo sau khi gắn vào trang (T1.29), ở đáy lưới trang.
    var slideAttachNotice: SlideAttachNotice?
    /// Ảnh trong suốt đang được ghi ngăn Lớp phủ (tránh ghi trùng khi ảnh thu nhỏ đổi liên tục).
    @ObservationIgnored var pendingOverlayRoles: Set<MediaID> = []

    /// Mở bộ trình chiếu trong Soạn thảo từ màn trình chiếu. Chỉ mở để sửa, không đổi gì trên màn.
    func requestEdit(_ id: UUID) {
        editingPresentationID = id
        editRequest &+= 1
    }
    /// Ảnh thu nhỏ của thẻ trang chiếu.
    let thumbnails: SlideThumbnailCache
    /// Ảnh thu nhỏ của thẻ media trong khung Media (T1.17).
    let mediaThumbnails = MediaThumbnails()
    /// Bộ phát lớp Âm thanh (T1.18).
    let audioPlayer = AudioLayerPlayer()
    /// Nơi `ShowController` giao lớp Âm thanh: bộ phát trên, kèm chuyển sang máy con (TM.13, ``NodeBridge``).
    @ObservationIgnored private var audioSink: (any AudioSink)?
    /// Nghe cắm, rút thiết bị âm thanh (TR.6 PR 2).
    @ObservationIgnored let deviceWatcher = DeviceWatcher()
    /// Giữ vai thiết bị âm thanh đã chọn: vắng thì im lặng, có lại thì gắn lại (TR.6 PR 2).
    @ObservationIgnored let audioOutputGuard = AudioOutputGuard()
    /// Cặp kênh cho tiếng clip và lớp Âm thanh (TK.1): quyết định bộ phát ra thiết bị thật hay thiết bị gộp riêng tư.
    @ObservationIgnored let clipRoute = ClipAudioRoute()
    /// Chương trình buổi nhóm đang mở ở chế độ Trực tiếp.
    let planEditing = PlanEditing()
    /// Phản hồi của Khoá khi đang nhóm: thao tác bị chặn, lời nhắc đã bỏ qua (TD.2).
    let lockFeedback = LockFeedback()
    /// Kiểm tra trước buổi nhóm (TD.8): tự kiểm phần Nội dung, bấm thì kiểm cả phần Máy.
    let preflight = PreflightController()
    /// Tự xuất gói mang đi của chương trình sắp tới (TS.4 PR 2).
    let backup = BackupScheduler()
    /// Bộ trình chiếu đang mở ở chế độ Soạn thảo (T1.9).
    let presentationEditing = PresentationEditing()
    /// Cửa sổ Trợ lý soạn (TA.2): chữ đang dán và bản nháp, giữ tới khi thoát ứng dụng.
    let composeAssistant = ComposeAssistantModel()
    /// Máy chủ web nội bộ dùng chung của remote, trang phụ đề trên điện thoại (TP.7 PR 2) và máy con (TM.5).
    let webHost = LocalWebHost()
    /// Remote web (giai đoạn 5, X3, X5): mặc định tắt; bật ở Cài đặt > Từ xa.
    let remoteWeb = RemoteBridge()
    /// Trang phụ đề trên điện thoại (TP.7 PR 2): mặc định tắt; bật ở khối Phiên dịch.
    let captionWeb = CaptionWebBridge()
    /// Trang hội chúng (TI.1 PR 3).
    let audienceWeb = AudienceBridge()
    /// Dò theo lời hát, chế độ Gợi ý (TA.7 PR 2).
    let lyricFollow = LyricFollowCoordinator()
    /// Phụ đề gốc của Zoom, nút CC (TP.6): dán mã API của cuộc họp ở khối Phiên dịch; mã chỉ giữ trong bộ nhớ.
    let zoomCaptions = ZoomCaptionBridge()
    /// Mảng Đèn (TL.5): mặc định tắt; bật ở Cài đặt › Đèn.
    let lighting = LightingModule()
    /// Nơi `ShowController` giao lệnh đèn (TL.8): dựng một lần, tự trả "không có" khi công tắc Đèn tắt.
    @ObservationIgnored private var lightingBridge: LightingShowBridge?
    /// Máy chủ của Máy con (TM.5): mặc định tắt; bật ở Cài đặt › Máy con. Gắn `/node/…` vào ``webHost``.
    let nodes = NodeBridge()
    /// Lần mở ngay sau khi máy dự phòng nhận điều khiển (TM.11): mở thư viện bản sao, dải "Đã nhận điều khiển".
    let takeover = StandbyTakeover()
    /// Nút MIDI và OSC (N11.3, N11.4): MIDI luôn nghe, OSC theo Cài đặt › Thiết bị.
    let controlLink = ControlLinkService()
    /// Kết nối Claude (TY.1): ổ cắm Unix cho cầu `trinhchieu-mcp`, tắt sẵn; bật ở Cài đặt › Claude.
    let agentLink = AgentLinkService()
    /// Lệnh ra thiết bị ngoài (N11.5): nơi nhận `DeviceCommandSink` của `ShowController`.
    let devices = DeviceCommandDispatcher()
    /// Camera PTZ (TV.4): vị trí nhớ vừa gọi, bảng Điều khiển camera đang mở, hình thu nhỏ đã đọc.
    let ptz = PTZState()
    /// Sự kiện phát ra (ĐC14): OSC tới thiết bị có "Nhận sự kiện", SSE `/api/v1/events`.
    let showEvents = ShowEventBroadcaster()
    /// Việc menu chuột phải "Gán phím tắt…" nhờ thẻ Cài đặt > Phím tắt mở sẵn ô ghi phím (giai đoạn 5, K3b). Thẻ
    /// xoá sau khi nhận.
    var shortcutRequest: ControlAction?
    /// Tăng mỗi lần Nhập cấu hình ghi xong (E8): thẻ Cài đặt đang mở chụp sẵn giá trị (Phím tắt, Màn hình nhắc) đọc lại,
    /// lần sửa kế không ghi đè giá trị vừa nhập.
    var settingsImportRevision = 0
    /// Bảng lệnh (`⌘K`) đang mở.
    var isCommandPalettePresented = false
    /// Ô gõ số trang ở màn Trực tiếp (Phuoc 2026-12-23): gõ số rồi `↩` mới lên màn (`SlideNumberCommands.swift`).
    var slideNumberEntry = SlideNumberEntry()
    /// Câu báo ngắn dưới ô gõ số, hay khi phím theo đoạn không có đoạn ("Bài này không có Cầu nối"); tự tắt.
    var slideNumberNotice: String?
    /// Lần báo của ``slideNumberNotice``, để hẹn tắt chỉ tắt đúng lần của nó.
    @ObservationIgnored var slideNumberNoticeToken = 0
    /// Lúc bấm `⌘K` (hoặc bấm ô tìm), để đo thời gian mở Bảng lệnh (tiêu chí 4 của T1.10).
    @ObservationIgnored var commandPaletteRequestedAt: ContinuousClock.Instant?
    /// Bản dịch (mã và lần nhập) đã gửi lập chỉ mục lời câu cho Tìm mọi thứ (T1.25), để khỏi gửi lại mỗi lần tìm.
    @ObservationIgnored var indexedScriptureKey: String??
    /// Trang chiếu gần nhất (giữ lại sau khi xoá chữ F2 hoặc xoá tất cả F1), để `→` đi tiếp trang kế thay vì về trang đầu.
    @ObservationIgnored var lastLivePosition: LivePosition?
    /// Lần "Về đang chiếu" trước: giờ bấm và lớp media đã mở tới, để bấm lặp sang lớp media kế.
    @ObservationIgnored var lastLiveReveal: (at: Date, layer: LayerKind?)?

    @ObservationIgnored let mediaLocator: LibraryMediaLocator
    @ObservationIgnored private var sink: AppSceneSink?
    @ObservationIgnored private var clock: SystemShowClock?
    @ObservationIgnored private var statisticsTask: Task<Void, Never>?
    /// Áp lực lên Màn LED (TV.5 mục 3.6), đo mỗi giây từ thống kê đầu ra.
    @ObservationIgnored private(set) var outputPressure = OutputPressureMeter()
    @ObservationIgnored private let pressureEpoch = ContinuousClock.now
    @ObservationIgnored private var playbackEndTask: Task<Void, Never>?
    @ObservationIgnored private var mediaTask: Task<Void, Never>?
    @ObservationIgnored private let log = OSLogSink()
    @ObservationIgnored private let logger = Logger(.app, "App")

    init(settings: SettingsStore = SettingsStore()) {
        self.settings = settings
        let locator = LibraryMediaLocator()
        mediaLocator = locator
        thumbnails = SlideThumbnailCache(mediaLocator: locator)
    }

    // MARK: - Khởi động

    /// Tạo lõi dựng hình rồi mở thư viện theo cài đặt. Gọi một lần khi cửa sổ chính xuất hiện.
    func start() async {
        guard phase == .starting, engine == nil, !Self.isRunningTests else { return }
        applyAppearance()
        startDiagnostics()
        // TM.14: trước mọi trang web và OSC, để máy ở dải VPN không lọt vào lúc khởi động.
        nodes.applyRemoteAccess(self)
        KeychainSecrets.onWaitingChange = { [weak self] waiting in
            guard let self else { return }
            self.warnings.keychainWaiting = waiting
            // Hộp hỏi quyền vừa được bấm: đọc lại khoá Zoom để nút Zoom thôi báo "Thiết lập".
            if !waiting { Task { await self.zoomMeeting.refreshCredentials() } }
        }
        do {
            zoomSource.configure(
                settings: { [weak self] in self?.settings.value.zoomSource ?? ZoomSourceSettings() },
                save: { [weak self] in self?.settings.value.zoomSource = $0 })
            zoomFeeds.register(in: zoomSource.hub)
            zoomSource.hub.register(zoomStage)
            zoomSource.hub.register(zoomRibbon)
            zoomMeeting.ribbonWanted = { [weak self] in self?.isZoomRibbonLive ?? false }
            // Sân khấu xếp người theo dáng khối Zoom trên LED, kể cả lúc đang kéo ở Chỉnh vị trí (Phuoc 2026-12-28).
            zoomMeeting.stageCanvas = { [weak self] in
                guard let show = self?.show, let content = self?.content else { return nil }
                return SceneResolver().zoomStageCanvas(state: show.state, provider: content)
            }
            // TM.12: nhu cầu camera máy con đi thẳng tới Máy chủ của Máy con (áp ở nhịp 1 giây của nó).
            captureSources.onNodeCameraDemand = { [weak self] demands in self?.nodes.setUplinkDemand(demands) }
            captureSources.hasNodeCameras = { [weak self] in !(self?.nodes.nodeCameraOffer().choices.isEmpty ?? true) }
            // TR.9 PR 6: camera rớt, có lại vào sổ sự kiện và Bảng Tình trạng (phần gắn lại do bộ bắt hình làm).
            captureSources.onCameraLink = { [weak self] id, back in
                guard let diagnostics = self?.diagnostics else { return }
                switch back {
                case true?: diagnostics.linkBack(.camera, device: id.rawValue)
                case false?: diagnostics.linkLost(.camera, device: id.rawValue)
                case nil: diagnostics.linkForget(.camera, device: id.rawValue)
                }
            }
            zoomMeeting.onBridgeLink = { [weak self] back in
                if back {
                    self?.diagnostics.linkBack(.zoomBridge, device: "bridge")
                } else {
                    self?.diagnostics.linkLost(.zoomBridge, device: "bridge")
                }
            }
            zoomMeeting.onSendAudioStall = { [weak self] in
                self?.diagnostics.record(DiagnosticEvent(at: Date(), code: .zoomAudioStalled))
            }
            captureSources.start(
                hub: zoomSource.hub,
                load: { [weak self] in self?.settings.value.inputSources ?? InputSourceList() },
                save: { [weak self] in self?.settings.value.inputSources = $0 },
                onListChange: { [weak self] list in
                    guard let self, let content = self.content else { return }
                    Self.syncInputRefs(list, into: content)
                    self.show?.send(.contentDidChange(ids: []))
                })
            // TH.1: trang web đỗ ở góc màn điều khiển, không bao giờ chạm màn đầu ra.
            captureSources.webPages.outputFrames = { [weak self] in self?.outputs.outputScreenFrames ?? [] }
            captureSources.webPages.warnings = warnings
            captureSources.webPages.isLive = { [weak self] id in self?.show?.state.layer(holdingInput: id) != nil }
            // TV.3b: Trễ tiếng của camera đang chạy lùi tiếng gửi Zoom cho khớp miệng.
            captureSources.onSendAudioDelay = { [weak self] milliseconds in
                self?.zoomSend.audioCapture.setDelay(milliseconds: milliseconds)
            }
            let engine = try RenderEngine(mediaLocator: mediaLocator, inputs: zoomSource.hub)
            clipRoute.onDevice = { [weak self, weak engine] uid in
                engine?.setAudioOutputDevice(uid)
                self?.audioPlayer.setDevice(uid)
            }
            clipRoute.apply(device: settings.value.audioOutputDeviceID, pair: settings.value.clipAudioPair)
            captureSources.webPages.audio.apply(
                device: settings.value.audioOutputDeviceID, pair: settings.value.clipAudioPair)
            zoomAudio.setDevice(settings.value.audioOutputDeviceID)
            self.engine = engine
            syncZoomRibbon()
            diagnostics.watchRenderStalls(engine.renderStalls)
            engine.onSurfaceDrops = { [weak self] id, change in
                Task { @MainActor in
                    self?.diagnostics.surfaceDrops(change, output: Self.surfaceOutputName(id))
                }
            }
            watchAudioDevice()
            watchLibraryDrive()
            listen(to: engine)
            virtualCamera.start(engine: engine)
            startCurtain(engine: engine)
            zoomSend.warnings = warnings
            zoomSend.diagnostics = diagnostics
            zoomSend.start(engine: engine, meeting: zoomMeeting)
            startRecording(engine: engine)
            sharedOutputs.start(
                engine: engine,
                settings: { [weak self] in self?.settings.value.sharedOutputs ?? SharedOutputSettings() },
                canvas: { [weak self] target in
                    guard let self else { return .fullHD }
                    if target == .broadcast { return self.settings.value.broadcastWindow.pixelSize }
                    return self.outputCanvas(for: target) ?? .fullHD
                },
                pressure: { [weak self] in self?.outputPressure.pressure ?? .normal })
            zoomKit.meetingActive = { [weak self] in self?.zoomMeeting.currentRoom != nil }
            let probe = MeetingLoadProbe.shared
            probe.inAppMeeting = { [weak self] in self?.zoomMeeting.currentRoom != nil }
            probe.broadcastWindowOpen = { [weak self] in self?.settings.value.broadcastWindow.enabled ?? false }
            probe.virtualCameraInUse = { [weak self] in self?.virtualCamera.state.isInUse ?? false }
            zoomKit.refresh()
        } catch {
            logger.fault("Không tạo được lõi dựng hình: \(String(describing: error), privacy: .public)")
            phase = .renderUnavailable(String(describing: error))
            return
        }
        // TM.11 mục 5.4: máy dự phòng đang điều khiển thì hỏi trước khi phát cảnh nào. `false`: sắp mở lại làm máy dự
        // phòng của máy đó.
        // Vừa nhận điều khiển thì khỏi hỏi: mở thẳng buổi nhóm của máy chính.
        await takeover.load()
        guard await nodes.standby.prepareToStart(self, takenOver: takeover.term) else { return }
        if takeover.isResuming {
            await takeover.open(self)
        } else {
            let url = settings.value.libraryURL
            if settings.value.libraryPath != nil, await !Self.folderExists(url) {
                // Các dịch vụ (remote, trang web, đèn, máy con…) bật khi thư viện mở được lần đầu, kể cả qua nút
                // "Thử lại": trước đây chúng tắt suốt phiên mà không báo gì (dò lỗi 25/12, E1).
                servicesPending = true
                phase = .libraryMissing(url)
                return
            }
            await openLibrary(at: url)
        }
        await startServices()
    }

    /// Ổ ngoài hay NAS đang tháo dở có thể làm lời hỏi thư mục chờ lâu: hỏi ở nền, quá 5 giây coi như không có.
    private static func folderExists(_ url: URL) async -> Bool {
        let path = url.path
        let found = await Preflight.withDeadline(.seconds(5), priority: .userInitiated) {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool?, Never>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    var isDirectory: ObjCBool = false
                    let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
                    continuation.resume(returning: exists && isDirectory.boolValue)
                }
            }
        }
        return found ?? false
    }

    /// Bật các dịch vụ chạy cả phiên, một lần. Gọi ở cuối ``start()`` hoặc khi thư viện mở được sau màn "Không thấy
    /// thư mục thư viện".
    private func startServices() async {
        guard !servicesStarted else { return }
        servicesStarted = true
        servicesPending = false
        remoteWeb.startIfEnabled(self)
        captionWeb.startIfEnabled(self)
        audienceWeb.startIfEnabled(self)
        lighting.startIfEnabled(self)
        let locator = mediaLocator
        nodes.startIfEnabled(self, mediaURL: { locator.url(for: $0) })
        controlLink.start(self)
        agentLink.start(self)
        devices.warnings = warnings
        devices.update(settings.value.externalDevices)
        showEvents.start(self)
        await takeover.finish(self)
    }

    /// Nhận điều khiển (TM.11): mở thư viện bản sao với trạng thái của máy chính. Không hỏi khôi phục, không đụng tới sổ
    /// cũ của máy này, nhạc đang phát ở máy chính thì phát tiếp. `false` khi không mở được thư viện.
    func openAfterTakeover(at url: URL, snapshot: ShowSnapshot?) async -> Bool {
        let journal = self.journal ?? Self.makeJournal(breadcrumbs: diagnostics.breadcrumbs)
        self.journal = journal
        didCheckRecovery = true
        await journal.markLaunched(now: Date())
        // Màn chắn đang giữ khung cuối: chờ hình đứng yên rồi mới lên trên nó.
        outputs.revealNextAttachWhenSettled = true
        await openLibrary(at: url, forcedRecovery: snapshot)
        recovery = nil
        guard show != nil else { return false }
        if snapshot?.hasRunningAudio == true, show?.state.audio?.isPaused == true {
            send(.setAudioPaused(false))
        }
        return true
    }

    /// Mở (hoặc tạo) thư viện tại `url`, thay thư viện đang mở nếu có. Lưu đường dẫn vào cài đặt khi mở được.
    func openLibrary(at url: URL, forcedRecovery: ShowSnapshot? = nil) async {
        guard let engine else { return }
        // Bấm đúp "Thử lại" trên NAS chậm từng mở hai kho, kho đầu không được đóng (dò lỗi 25/12, E5).
        guard !isOpeningLibrary else {
            logger.info("Đang mở thư viện, bỏ qua lần gọi chồng")
            return
        }
        isOpeningLibrary = true
        defer { isOpeningLibrary = false }
        await closeLibrary()
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let store = try await LibraryStore.open(
                at: url, fileWatcher: FSEventsWatcher(), configuration: LibraryStoreConfiguration(log: log))
            let bible = BibleStore(directory: url.appendingPathComponent("bibles", isDirectory: true))
            let content = diagnostics.activity.run("mở thư viện", module: .lib) {
                let content = LibraryProvider(store: store, log: log)
                Self.syncInputRefs(captureSources.list, into: content)
                content.lightSceneSource = { [weak module = self.lighting] in module?.sceneDirectory ?? .unavailable }
                return content
            }
            let sink = AppSceneSink(engine: engine)
            sink.onScenes = { [weak self] program, broadcast, preview in
                self?.captureSources.updateDemand(program: program, broadcast: broadcast, preview: preview)
            }
            sink.onOutputs = { [weak self] publication, applyAt in self?.nodes.publish(publication, applyAt: applyAt) }
            sink.outputDelay = { [weak self] in self?.nodes.outputApplyAt() }
            let clock = SystemShowClock()
            let journal = self.journal ?? Self.makeJournal(breadcrumbs: diagnostics.breadcrumbs)
            self.journal = journal
            let initialState = await recoveredState(
                journal: journal, content: content, forced: forcedRecovery,
                fallback: ShowState(settings: showSettings))
            let resolver = SceneResolver(log: log)
            let lightingBridge = self.lightingBridge ?? LightingShowBridge(module: lighting)
            self.lightingBridge = lightingBridge
            let audioSink = nodes.audioSink(wrapping: audioPlayer)
            self.audioSink = audioSink
            let show = ShowController(
                provider: content, sink: sink, resolver: resolver, log: store, clock: clock,
                state: initialState,
                audioSink: audioSink,
                // TM.11: máy dự phòng nhận cùng trạng thái; chưa chọn máy nào thì chỉ còn sổ.
                journal: StandbyJournalTee(journal: journal, feed: nodes.standby.stateFeed),
                commandObserver: diagnostics.breadcrumbs,
                deviceSink: devices, lightingSink: lightingBridge)
            if let check = pendingLaunchCheck {
                pendingLaunchCheck = nil
                let recoveryShown = recovery != nil
                Task { [diagnostics] in
                    await diagnostics.reportPreviousRun(
                        previous: check.previous, lastAlive: check.lastAlive, lastCommands: check.lastCommands,
                        launchedAt: check.at,
                        recoveryShown: recoveryShown)
                }
            }
            // Thiết lập của máy (cỡ chữ màn hình nhắc) thắng bản khôi phục.
            show.updateSettings(showSettings)
            // Video, âm thanh chưa biết thời lượng hay rãnh tiếng (nhập từ trước): quét bù ở nền, ưu tiên thấp.
            Task(priority: .background) { [weak self] in await self?.probeMissingDurations() }
            content.startObserving { [weak self, weak show] change in
                if self?.mediaLocator.update(from: self?.library) == true { self?.engine?.audioOffsetsDidChange() }
                show?.send(.contentDidChange(ids: change.documentIDs))
                self?.contentRevision &+= 1
                self?.syncActivePlan()
                self?.syncEditingPresentation()
            }
            library = store
            self.bible = bible
            self.content = content
            content.externalDevices = Dictionary(
                settings.value.externalDevices.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            self.sink = sink
            self.clock = clock
            self.show = show
            show.recordingSink = recording
            startMediaRemainingFeed(resolver: resolver)
            mediaLocator.update(from: store)
            let locator = mediaLocator
            audioPlayer.url = { locator.url(for: $0) }
            audioPlayer.onEnded = { [weak show] id in show?.send(.advanceAudio(playbackID: id)) }
            audioPlayer.onFailed = { [weak self] id in self?.warnings.audioFailed(id) }
            audioPlayer.onGiveUp = { [weak show] id in
                // Chỉ dừng khi bản hỏng vẫn đang là bản của lớp (bạn chưa bấm bản khác).
                guard show?.state.audio?.playbackID == id else { return }
                show?.send(.stopAudio(fade: 0))
            }
            settings.value.libraryPath = url == AppSettings.defaultLibraryURL ? nil : url.path
            await loadTranslations()
            diagnostics.activity.run("áp cảnh đầu ra", module: .output) {
                restoreOutputLooks()
                // Giao cảnh đầu tiên (nền đen của mẫu) để đầu ra vừa gắn có hình ngay.
                show.tick()
            }
            phase = .ready
            warmUpCommandPalette()
            outputs.displayAwake = outputs.displayAwake ?? DisplayAwake()
            outputs.onAttachedChange = { [weak self] in
                self?.syncOutputCanvases()
                self?.captureSources.webPages.reparkAll()
            }
            outputs.onMissingChange = { [weak self] missing in
                self?.diagnostics.displaysMissingChanged(Set(missing.map(\.displayUUID)))
            }
            outputs.onFlappingWait = { [weak self] seconds in
                self?.diagnostics.onNotice?(
                    UIText.s("Màn đầu ra chập chờn: Hệ thống chờ %@ giây đứng yên rồi mới gắn lại.", "\(seconds)"))
            }
            outputs.onControlDisplayRestored = { [weak self] in
                self?.diagnostics.onNotice?(
                    String(localized: "macOS vừa ngắt màn điều khiển. Hệ thống đã bật lại, bạn dùng tiếp bình thường."))
            }
            outputs.onBroadcastFrameChange = { [weak self] frame in
                self?.settings.value.broadcastWindow.frame = frame
            }
            outputs.start(
                engine: engine,
                assignments: { [weak self] in self?.settings.value.outputAssignments ?? [] },
                broadcast: { [weak self] in self?.settings.value.broadcastWindow ?? BroadcastWindowSettings() },
                mainHold: { [weak self] in self?.mainOutputHold ?? .attached })
            logger.info("Đã mở thư viện \(url.path, privacy: .private)")
            await lighting.libraryDidChange(root: url)
            unmountedLibraryRoot = nil
            warnings.libraryDriveMissing = nil
            if servicesPending {
                await startServices()
            }
        } catch {
            logger.error("Mở thư viện lỗi: \(String(describing: error), privacy: .public)")
            phase = .libraryFailed(url, (error as? LibraryStoreError)?.message ?? error.localizedDescription)
        }
    }

    /// Ghi nốt và đóng thư viện đang mở. Đầu ra vẫn gắn, giữ khung cuối cho tới cảnh kế tiếp.
    private func closeLibrary() async {
        guard let library else { return }
        // Bản sửa chưa lên màn ghi ra tệp nháp trước tiên, khi kho nháp (theo thư viện) còn: trước đây gọi sau khi đã
        // bỏ thư viện nên kho nháp rỗng, lần sửa trong 1 giây cuối mất khi thoát hay đổi thư viện (dò lỗi 25/12, E12).
        flushLyrics()
        writeHeldDraft(waitUntilWritten: true)
        await lighting.libraryDidChange(root: nil)
        content?.stopObserving()
        clock?.stopTicking()
        // Qua nơi nhận chung để máy con cũng dừng nhạc nền (TM.13).
        let audioOut: any AudioSink = audioSink ?? audioPlayer
        audioOut.audioDidChange(nil, crossfade: 0)
        await library.close()
        self.library = nil
        content = nil
        show = nil
        sink = nil
        clock = nil
        bible = nil
        translations = []
        openedTranslations = [:]
        indexedScriptureKey = nil
        editingPresentationID = nil
        planEditing.reset()
        presentationEditing.reset()
        thumbnails.removeAll()
        mediaLocator.update(from: nil)
    }

    /// Bật, tắt Kinh Thánh song ngữ: `code` là bản hiện dưới bản đang chiếu (ví dụ `kjv`), `nil` là một bản. Trang
    /// Kinh Thánh đang chiếu dựng lại ngay.
    func setBilingualTranslation(_ code: String?) {
        settings.value.bilingualTranslation = code
        content?.bilingualTranslation = code
        if let live = show?.state.live {
            show?.send(.contentDidChange(ids: [live.slideID]))
        }
        contentRevision &+= 1
    }

    /// Đổi Mẫu chữ khi chiếu (`nil` là "Theo từng bài"). Trang đang chiếu và bản xem trước dựng lại ngay.
    func setLiveTextChoice(_ choice: LiveTextChoice?) {
        settings.value.liveTextChoice = choice
        applyLiveTextStyle()
    }

    /// Đổi Hiệu ứng chữ ghi đè cả buổi (TE.1). Trang đang chiếu và bản xem trước dựng lại ngay (lần đổi trang sau mới
    /// chạy hiệu ứng mới).
    func setLiveTextMotion(_ choice: TextMotionChoice) {
        settings.value.liveTextMotion = choice
        applyLiveTextMotion()
        applyBroadcastOverrides()
    }

    /// "Bấm nhanh thì bỏ hiệu ứng" (TE.1): áp ngay cho mọi đầu ra.
    func setTextMotionBurst(_ seconds: Double) {
        settings.value.textMotionBurst = seconds
        TextMotionBurst.threshold = seconds
    }

    /// "Hiệu ứng trên hình gửi Zoom": Giống LED hay chỉ Mờ chéo.
    func setBroadcastTextMotion(_ on: Bool) {
        settings.value.broadcastTextMotion = on
        applyBroadcastOverrides()
    }

    /// Bật tắt "Phông camera: Mờ" trên hình gửi Zoom (ô Zoom, ⌘K "Mờ phông camera").
    func toggleBroadcastBlurCamera() {
        broadcastBlurCamera.toggle()
        applyBroadcastOverrides()
    }

    /// Bật tắt "Gửi cả nguồn vào lên Zoom": nguồn đang ở lớp Zoom của LED cũng lên hình gửi Zoom, trừ hình Zoom và
    /// cửa sổ phần mềm họp (lõi tự chặn). Lưu trên máy này. Không có trang đang chiếu thì nhịp mỗi giây dựng lại.
    func setBroadcastSendInputs(_ on: Bool) {
        settings.value.broadcastSendInputs = on
        applyBroadcastOverrides()
    }

    /// Nguồn đang ở lớp Zoom của LED mang hình họp (nguồn Zoom, cửa sổ app Zoom chụp bằng Nguồn bắt hình): hình gửi
    /// Zoom không mang nó dù "Gửi cả nguồn vào lên Zoom" bật. Ô Zoom hiện dòng vàng nói rõ.
    var zoomLayerInputBlockedOnBroadcast: Bool {
        guard case .input(let ref)? = show?.state.layers[.zoom] else { return false }
        return ref.id.isZoom || content?.carriesMeeting(ref.id) == true
    }

    /// Đưa ghi đè của hình gửi Zoom vào nguồn nội dung; dựng lại trang đang chiếu nếu có đổi.
    func applyBroadcastOverrides() {
        TextMotionBurst.threshold = settings.value.textMotionBurst
        let overrides = BroadcastOverrides(
            textMotion: settings.value.broadcastTextMotion, blurCamera: broadcastBlurCamera,
            sendInputs: settings.value.broadcastSendInputs)
        guard let content, content.broadcastOverrides != overrides else { return }
        content.broadcastOverrides = overrides
        if let live = show?.state.live {
            show?.send(.contentDidChange(ids: [live.slideID]))
        }
        contentRevision &+= 1
    }

    /// Nhịp của kiểu ghi đè đang chọn (giữ khi đổi kiểu bằng ⌘K); chưa chọn kiểu thì Vừa.
    var liveTextMotionPace: TextMotion.Pace {
        if case .fixed(let motion) = settings.value.liveTextMotion { return motion.pace }
        return .normal
    }

    /// Đưa Hiệu ứng chữ ghi đè vào nguồn nội dung.
    func applyLiveTextMotion() {
        guard let content, content.textMotionChoice != settings.value.liveTextMotion else { return }
        content.textMotionChoice = settings.value.liveTextMotion
        if let live = show?.state.live {
            show?.send(.contentDidChange(ids: [live.slideID]))
        }
        contentRevision &+= 1
    }

    /// Đưa Mẫu chữ khi chiếu đang chọn vào nguồn nội dung. Gọi lại khi Mẫu chữ được sửa hay xoá. Mẫu đã xoá thì về
    /// "Theo từng bài" ở đầu ra (lựa chọn vẫn giữ để menu báo).
    func applyLiveTextStyle() {
        guard let content else { return }
        let style: LiveTextStyle? = settings.value.liveTextChoice.flatMap { choice in
            settings.value.textTemplates.first { $0.id == choice.templateID }.map {
                LiveTextStyle(style: $0.style, lyrics: choice.lyrics, scripture: choice.scripture)
            }
        }
        guard content.liveTextStyle != style else { return }
        content.liveTextStyle = style
        if let live = show?.state.live {
            show?.send(.contentDidChange(ids: [live.slideID]))
        }
        contentRevision &+= 1
    }

    /// Bản tiếng Anh để làm bối cảnh dịch câu Kinh Thánh: bản song ngữ đang chọn nếu là tiếng Anh, không thì `kjv`,
    /// không thì bản tiếng Anh đầu tiên đã mở.
    var englishTranslationCode: String? {
        let english = translations.filter { $0.language.lowercased().hasPrefix("en") }
        if let chosen = settings.value.bilingualTranslation, english.contains(where: { $0.code == chosen }) {
            return chosen
        }
        return english.first { $0.code == "kjv" }?.code ?? english.first?.code
    }

    /// Đọc lại danh sách bản dịch Kinh Thánh và đăng ký các bản mở được cho nguồn nội dung.
    func loadTranslations() async {
        guard let bible, let content else { return }
        let infos = (try? await bible.translations()) ?? []
        var opened: [TranslationInfo] = []
        var byCode: [String: BibleTranslation] = [:]
        for info in infos {
            do {
                let translation = try await bible.open(info.code)
                content.register(translation)
                opened.append(translation.info)
                byCode[translation.info.code.lowercased()] = translation
            } catch {
                logger.error("Không mở được bản dịch \(info.code, privacy: .public): \(String(describing: error))")
            }
        }
        translations = opened
        openedTranslations = byCode
        content.bilingualTranslation = settings.value.bilingualTranslation
        applyLiveTextStyle()
        applyLiveTextMotion()
        let current = settings.value.defaultTranslation
        if !opened.contains(where: { $0.code == current }) {
            settings.value.defaultTranslation = opened.first?.code
        }
        // Bản dịch vừa nhập lại hoặc đổi bản đang chọn: lập lại chỉ mục lời câu cho Tìm mọi thứ (chạy ở nền).
        syncScriptureIndex(force: true)
    }

    private func listen(to engine: RenderEngine) {
        let stream = engine.statistics
        // TR.7, T1.16: `TC_DIAG_FRAME_CSV` bật thì ghi số đo mỗi giây ra CSV cho kịch bản đo.
        let csv = FrameStatsCSV.fromEnvironment()
        statisticsTask = Task { [weak self] in
            for await statistics in stream {
                guard let self else { return }
                csv?.record(statistics)
                self.frameHealth.record(statistics)
                self.diagnostics.healthSampler?.record(statistics)  // TR.9: khung rớt vào số đo sức khoẻ
                // TV.5, TZ.18: áp lực lên Màn LED (khung rớt của đầu ra chính), cho việc phụ nhường LED.
                let drops = statistics.outputs.filter { $0.role == .program }.reduce(0) { $0 + $1.droppedFrames }
                self.outputPressure.observe(droppedProgramFrames: drops, now: ContinuousClock.now - self.pressureEpoch)
                self.captureSources.setOutputPressure(self.outputPressure.pressure)
                self.warnings.ingest(statistics.warnings)
            }
        }
        // T1.19: video trên đầu ra phát hết hoặc hỏng hẳn thì báo lõi; lõi làm theo "Khi phát hết" của media và trang.
        let ends = engine.playbackEnds
        playbackEndTask = Task { [weak self] in
            for await end in ends {
                guard let self else { return }
                self.send(.mediaDidEnd(playbackID: end.playbackID, failed: end.failed))
                // T1.21: clip hết có thể đã phát tiếp mục kế của danh sách: đặt bước sau.
                self.refreshPlaylistFollows()
            }
        }
    }

    /// Gói test chạy bên trong ứng dụng: không tạo thư viện hay đầu ra thật trên máy chạy test.
    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    // MARK: - Thao tác

    /// Gửi lệnh trình chiếu. Giao diện không gọi thẳng lõi dựng hình.
    @discardableResult func send(_ command: ShowCommand) -> CommandResult? {
        let result = keepsLookWhileSending ? show?.sendKeepingLook(command) : show?.send(command)
        let rehearsal = show?.state.isRehearsal == true
        audioPlayer.setMuted(rehearsal)
        nodes.setAudioRehearsal(rehearsal)
        updateZoomAudio()
        refreshClipAudioForZoom()
        syncZoomRibbonSize()
        diagnostics.context.set(rehearsal: rehearsal, showing: isShowingOnProgram)
        return result
    }

    /// Ô Bảng bấm nhanh đang chạy (mỗi lúc chỉ một ô, Phuoc 2027-01-02): ô khác lên thì gỡ những gì ô này đưa lên mà
    /// còn đúng dấu (``QuickBoardResolver/press(_:run:provider:state:send:)``). Chỉ trong phiên.
    var quickRun: QuickRun?

    /// Ô Bảng bấm nhanh đang mở bảng Sửa ô từ `⌘K` (ô tự mở bảng nổi khi mã khớp, đóng thì về `nil`).
    var editingQuickItemID: UUID?

    /// Trang Bảng bấm nhanh đang mở (0 đến 3; Phuoc 2027-01-01 "Ở trang nào thì bấm phím tắt ứng với trang đó"): `⌃1`
    /// đến `⌃9` bấm ô của trang này. Nhớ theo máy.
    var quickBoardPage: Int =
        min(max(UserDefaults.standard.integer(forKey: "live.quickBoard.page"), 0), QuickBoard.pageCount - 1)
    {
        didSet {
            let clamped = min(max(quickBoardPage, 0), QuickBoard.pageCount - 1)
            if clamped != quickBoardPage {
                quickBoardPage = clamped
                return
            }
            UserDefaults.standard.set(quickBoardPage, forKey: "live.quickBoard.page")
        }
    }

    /// Tiếng Zoom ra hội trường: "Theo hình" (Zoom trên LED), "Bật", "Tắt", chọn ở ô Zoom.
    var zoomAudioMode: ZoomAudioMode =
        ZoomAudioMode(rawValue: UserDefaults.standard.string(forKey: ZoomAudioMode.key) ?? "") ?? .withVideo
    {
        didSet {
            UserDefaults.standard.set(zoomAudioMode.rawValue, forKey: ZoomAudioMode.key)
            updateZoomAudio()
        }
    }

    func updateZoomAudio() {
        let open: Bool
        switch zoomAudioMode {
        case .withVideo: open = isZoomSourceLive
        case .on: open = true
        case .off: open = false
        }
        zoomAudio.setOpen(open && show?.state.isRehearsal != true)
    }

    /// Đổi cài đặt "Hết trang thì sang mục kế".
    /// Bật, tắt cửa sổ phát (TZ.1) rồi gắn lại đầu ra.
    func setBroadcastEnabled(_ enabled: Bool) {
        settings.value.broadcastWindow.enabled = enabled
        outputs.refresh()
    }

    /// Đổi cỡ hình của cửa sổ phát (1080 hoặc 720) rồi mở lại cửa sổ.
    func setBroadcastHeight(_ height: Int) {
        settings.value.broadcastWindow.pixelHeight = height
        outputs.refresh()
    }

    func setAdvanceToNextItem(_ enabled: Bool) {
        settings.value.advanceToNextItem = enabled
        show?.updateSettings(showSettings)
    }

    /// Thiết lập trình chiếu lấy từ cài đặt của máy.
    var showSettings: ShowSettings {
        var value = show?.state.settings ?? ShowSettings()
        value.advanceToNextItem = settings.value.advanceToNextItem
        value.stageTextScale = Self.storedStageTextScale
        value.stage = Self.storedStageDisplay
        value.clearFadeDuration = Self.storedClearFade
        value.zoomLookID = settings.value.zoomLookID
        value.zoomBackdrop = settings.value.zoomBackdrop
        value.followPageTiming = Self.storedFollowPageTiming
        settings.value.countdown.apply(to: &value)
        value.zoomRibbonStyle = settings.value.zoomRibbon
        value.livePlacements = livePlacementEditor.applyingDraft(to: settings.value.livePlacements)
        value.layerMorph = Self.storedLayerMorph
        // Đang kéo dở trong Chỉnh vị trí: lớp bám tay, không chờ nhịp morph.
        value.placementDragging = livePlacementEditor.draft != nil
        return value
    }

    /// Cảnh Màn LED khi bật Zoom; `nil` là bật Zoom không đổi Cảnh. Có hiệu lực từ lần bật Zoom kế tiếp.
    func setZoomLook(_ lookID: UUID?) {
        settings.value.zoomLookID = lookID
        show?.updateSettings(showSettings)
    }

    /// Bật, tắt phông Zoom (mờ, tối Nền và Trang chiếu dưới khung Zoom). Có hiệu lực ngay.
    func setZoomBackdrop(_ isOn: Bool) {
        settings.value.zoomBackdrop = isOn
        show?.updateSettings(showSettings)
    }

    /// Gán vai cho một màn rồi gắn lại đầu ra.
    func assign(_ role: OutputRole?, to display: DisplayDescriptor) {
        settings.value.assign(role, toDisplay: display.uuid, name: display.name)
        outputs.refresh()
        warnings.pruneDismissed(outputs: outputs)
    }

    func setAudioOutputDevice(_ uniqueID: String?) {
        settings.value.audioOutputDeviceID = uniqueID
        if engine != nil {
            clipRoute.apply(device: uniqueID, pair: settings.value.clipAudioPair)
            captureSources.webPages.audio.apply(device: uniqueID, pair: settings.value.clipAudioPair)
        } else {
            audioPlayer.setDevice(uniqueID)
        }
        zoomAudio.setDevice(uniqueID)
        // Trước khi lõi dựng hình chạy thì `watchAudioDevice` sẽ kiểm; kiểm sớm hơn làm bộ giữ nhớ trạng thái mà chưa
        // có ai nhận báo.
        if engine != nil { audioOutputGuard.evaluate(wanted: uniqueID) }
    }

    /// Đổi cặp kênh tiếng clip (TK.1). Có hiệu lực ngay, kể cả khi clip đang phát.
    func setClipAudioPair(_ pair: ChannelPair) {
        settings.value.clipAudioPair = pair.first == 0 ? nil : pair
        guard engine != nil else { return }
        clipRoute.apply(device: settings.value.audioOutputDeviceID, pair: settings.value.clipAudioPair)
        captureSources.webPages.audio.apply(
            device: settings.value.audioOutputDeviceID, pair: settings.value.clipAudioPair)
    }

    // MARK: - Thiết bị âm thanh (TR.6 PR 2)

    /// Bắt đầu nghe cắm, rút thiết bị âm thanh và kiểm ngay thiết bị đã chọn (máy mở khi Wing chưa cắm).
    /// Ổ thư viện bị tháo: cảnh báo nhẹ, thư viện trong bộ nhớ vẫn chiếu. Ổ gắn lại: theo dõi thay đổi lại từ đầu và đọc
    /// bù phần đã đổi; đang ở màn "Không thấy thư mục thư viện" thì tự mở (dò lỗi 25/12, thử thật trên Mac Studio: tháo
    /// rồi gắn lại ổ thì Hệ thống không báo gì và không theo dõi lại).
    private func watchLibraryDrive() {
        guard volumeObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let unmount = center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) {
            [weak self] note in
            let volume = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
            MainActor.assumeIsolated { self?.volumeDidUnmount(volume) }
        }
        let mount = center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) {
            [weak self] note in
            let volume = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
            MainActor.assumeIsolated { self?.volumeDidMount(volume) }
        }
        volumeObservers = [unmount, mount]
    }

    private func volumeDidUnmount(_ volume: URL?) {
        guard let root = library?.root, let volume, Self.isOnVolume(root, volume: volume) else { return }
        unmountedLibraryRoot = root
        warnings.libraryDriveMissing = root
        diagnostics.linkLost(.libraryDrive, device: "library")  // TR.9 PR 7: vào sổ và Bảng Tình trạng
        logger.warning("Ổ chứa thư viện đã bị tháo")
    }

    private func volumeDidMount(_ volume: URL?) {
        guard let volume else { return }
        if case .libraryMissing(let url) = phase, Self.isOnVolume(url, volume: volume) {
            Task { [weak self] in
                guard await Self.folderExists(url) else { return }
                await self?.openLibrary(at: url)
            }
            return
        }
        guard let library, let missing = unmountedLibraryRoot, Self.isOnVolume(missing, volume: volume) else {
            return
        }
        Task { [weak self] in
            guard await Self.folderExists(missing) else { return }
            guard let self, self.library === library else { return }
            self.unmountedLibraryRoot = nil
            self.warnings.libraryDriveMissing = nil
            self.diagnostics.linkBack(.libraryDrive, device: "library")
            self.logger.info("Ổ chứa thư viện đã gắn lại, theo dõi lại")
            await library.restartWatching()
        }
    }

    /// `url` nằm trên ổ gắn ở `volume` (không tính ổ máy `/`).
    nonisolated static func isOnVolume(_ url: URL, volume: URL) -> Bool {
        let path = url.standardizedFileURL.path
        var root = volume.standardizedFileURL.path
        guard root != "/" else { return false }
        if !root.hasSuffix("/") { root += "/" }
        return path == String(root.dropLast()) || path.hasPrefix(root)
    }

    private func watchAudioDevice() {
        audioOutputGuard.onLost = { [weak self] uid in self?.audioDeviceLost(uid) }
        audioOutputGuard.onRegained = { [weak self] uid in self?.audioDeviceRegained(uid) }
        deviceWatcher.onAudioDevicesChanged = { [weak self] in
            guard let self else { return }
            audioOutputGuard.evaluate(wanted: settings.value.audioOutputDeviceID)
        }
        deviceWatcher.start()
        audioOutputGuard.evaluate(wanted: settings.value.audioOutputDeviceID)
    }

    /// Thiết bị đã chọn vắng: tắt tiếng video, tạm dừng lớp Âm thanh, cảnh báo nhẹ. Không tự chuyển sang loa máy; các
    /// lớp hình và phím điều khiển chạy như thường. Cắm lại thì lớp Âm thanh tự phát tiếp nếu bạn chưa đụng tới nó
    /// (giả lập loa ảo 26/12: nhạc không tự trở lại).
    private func audioDeviceLost(_ uniqueID: String) {
        engine?.setAudioSilenced(true)
        audioPlayer.setSilenced(true)
        if let audio = show?.state.audio, !audio.isPaused {
            show?.send(.setAudioPaused(true))
            audioPausedForDeviceLoss = show?.state.audio
        }
        // Sau khi đã tắt tiếng: rời thiết bị gộp (nếu có) rồi mới huỷ nó, để bộ phát không hỏng item (TK.1).
        clipRoute.deviceLost()
        captureSources.webPages.audio.deviceLost()
        warnings.audioDeviceMissing = audioOutputGuard.displayName(of: uniqueID)
        logger.warning("Thiết bị âm thanh đã chọn vắng, giữ im lặng")
        diagnostics.audioDeviceLost(uniqueID)
    }

    /// Thiết bị có lại (hoặc bạn chọn thiết bị khác): gắn lại đúng thiết bị khi còn tắt tiếng, rồi mở tiếng.
    private func audioDeviceRegained(_ uniqueID: String?) {
        // Dựng lại thiết bị gộp của cặp kênh (TK.1) rồi mới mở tiếng, để tiếng không lọt một nhịp ra kênh 1–2.
        captureSources.webPages.audio.apply(device: uniqueID, pair: settings.value.clipAudioPair)
        clipRoute.apply(device: uniqueID, pair: settings.value.clipAudioPair) { [weak self] in
            self?.engine?.setAudioSilenced(false)
            self?.audioPlayer.setSilenced(false)
            self?.resumeAudioAfterDeviceLoss()
        }
        warnings.audioDeviceMissing = nil
        logger.info("Thiết bị âm thanh đã có lại, mở tiếng")
        diagnostics.audioDeviceRegained()
    }

    /// Lớp Âm thanh do mất loa mà tạm dừng, và vẫn y như lúc đó (bạn chưa phát tiếp, tua, đổi bài hay dừng): phát tiếp.
    private func resumeAudioAfterDeviceLoss() {
        defer { audioPausedForDeviceLoss = nil }
        guard let paused = audioPausedForDeviceLoss, let audio = show?.state.audio, audio == paused, audio.isPaused
        else { return }
        logger.info("Loa đã có lại, lớp Âm thanh phát tiếp")
        show?.send(.setAudioPaused(false))
    }

    /// Hệ thống chỉ có giao diện tối (Phuoc chốt 2026-11-28), không theo chế độ sáng của macOS.
    private func applyAppearance() {
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    /// Đầu ra chính đang gắn và đang có nội dung: thoát lúc này sẽ làm mất hình.
    var isShowingOnProgram: Bool {
        guard outputs.attached[.program] != nil, let scene = show?.lastProgramPublished else { return false }
        return scene.layers.contains { !$0.items.isEmpty }
    }

    /// Thư viện chưa có bộ trình chiếu và chương trình nào.
    var isLibraryEmpty: Bool {
        guard let library else { return false }
        return library.presentations.isEmpty && library.plans.isEmpty
    }

    /// Ghi mọi thứ xuống đĩa và dừng đầu ra (khi thoát).
    func shutdown() async {
        // E16: chữ vừa gõ ở ô soạn lời còn chờ nhịp gộp (`lyricsTask`) vào bài trước khi thư viện ghi xuống đĩa.
        flushLyrics()
        // Đóng tệp ghi hình trước khi gỡ nguồn hình, để tệp không mất phần cuối.
        await recording.stopForQuit()
        zoomMeeting.shutdown()
        zoomKit.cancel()
        controlLink.stop()
        agentLink.stop()
        showEvents.stop()
        await captureSources.stop()
        logger.info("Thoát Hệ thống: ghi thư viện và nhật ký buổi nhóm")
        await lighting.shutdown()
        await nodes.shutdown()
        await library?.flush()
        await closeLibrary()
        await journal?.flush()
        await journal?.markCleanExit()
        guard !nodes.standby.isRelaunching || !curtain.isHolding else {
            // TM.11: mở lại làm máy dự phòng. Không gửi `bye`, không đóng cửa sổ đầu ra: Màn chắn giữ khung cuối trên các
            // màn của máy này rồi mở lại Hệ thống.
            virtualCamera.stop()
            sharedOutputs.stop()
            await diagnostics.shutdown()
            return
        }
        // Sau khi sổ đã ghi thoát sạch: Màn chắn đóng cửa sổ, không mở lại.
        curtain.shutdown()
        outputs.stop()
        virtualCamera.stop()
        sharedOutputs.stop()
        statisticsTask?.cancel()
        playbackEndTask?.cancel()
        engine?.shutdown()
        await diagnostics.shutdown()
    }

    // MARK: - Màn chắn (TR.3)

    private func startCurtain(engine: RenderEngine) {
        curtain.onProblem = { [weak self] text in self?.warnings.curtainProblem = text }
        outputs.onDisplayOutputsChange = { [weak self] displays in self?.curtain.update(displays: displays) }
        outputs.revealNextAttachWhenSettled = CurtainClient.relaunchedByCurtain
        curtain.setEnabled(settings.value.curtainEnabled, engine: engine)
    }

    /// Công tắc trong Cài đặt > Đầu ra.
    func setCurtainEnabled(_ value: Bool) {
        settings.value.curtainEnabled = value
        guard let engine else { return }
        curtain.setEnabled(value, engine: engine)
    }

    // MARK: - Chẩn đoán cục bộ (TR.4)

    /// Bật bộ canh luồng chính, MetricKit; lời báo sự cố lên thanh cảnh báo sẵn có.
    private func startDiagnostics() {
        let folder = diagnostics.directory
        diagnostics.onNotice = { [weak self] text in
            self?.warnings.reportDiagnostic(text, folder: folder)
        }
        diagnostics.start()
        diagnostics.setLibraryFolder(settings.value.libraryURL)  // TR.9: đo chỗ trống của ổ thư viện
    }

    // MARK: - Khôi phục sau crash (TR.2)

    /// Thư mục sổ trạng thái: `Application Support/TrinhChieu/Journal`; bản thử (bundle khác) dùng thư mục riêng để
    /// không đụng sổ của bản thật.
    /// `breadcrumbs`: 20 lệnh gần nhất của nhật ký sự cố, ghi kèm ảnh chụp để bản ghi `uncleanExit` lần sau có lệnh.
    private static func makeJournal(breadcrumbs: CommandBreadcrumbs) -> ShowJournal {
        let directory = journalDirectory()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return ShowJournal(directory: directory, appBuild: build, commandNames: { breadcrumbs.names() })
    }

    /// Thư mục `Journal` dùng chung cho sổ buổi nhóm (`show.json`) và sổ đèn (`lighting.json`, TL.5).
    nonisolated static func journalDirectory() -> URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let bundle = Bundle.main.bundleIdentifier ?? "app.trinhchieu.TrinhChieu"
        let name = bundle == "app.trinhchieu.TrinhChieu" ? "Journal" : "Journal-\(bundle)"
        return support.appendingPathComponent("TrinhChieu/\(name)", isDirectory: true)
    }

    /// Trạng thái mở đầu: lần trước thoát không sạch thì khôi phục từ ảnh chụp; hai lần liền trong 60 giây thì chế độ
    /// an toàn (màn trống, người trực tự bấm khôi phục). Chỉ quyết một lần mỗi lần mở ứng dụng.
    private func recoveredState(
        journal: ShowJournal, content: LibraryProvider, forced: ShowSnapshot?, fallback: ShowState
    ) async -> ShowState {
        let now = Date()
        var snapshot = forced
        if forced == nil, !didCheckRecovery {
            didCheckRecovery = true
            let previous = await journal.previousSession()
            var lastAlive: Date?
            var lastCommands: [String] = []
            if previous?.cleanExit == false {
                lastAlive = await journal.latestSnapshot()?.savedAt
                lastCommands = await journal.lastCommands()
            }
            pendingLaunchCheck = (previous, lastAlive, lastCommands, now)
            startLiveOffUnlessCrashed(previousCleanExit: previous?.cleanExit)
            let decision = await journal.loadForRecovery(now: now)
            await journal.markLaunched(now: now)
            switch decision {
            case .none:
                return fallback
            case .safeMode(let saved):
                logger.notice("Mở ở chế độ an toàn sau hai lần thoát đột ngột")
                // Đầu ra đen là chủ ý của chế độ an toàn: không chờ khung đứng yên (TR.3 mục 1.7).
                outputs.revealNextAttachWhenSettled = false
                recovery = RecoveryNotice(kind: .safeMode, savedAt: saved?.savedAt, snapshot: saved)
                return fallback
            case .restore(let saved):
                snapshot = saved
            }
        }
        guard let snapshot else { return fallback }
        var (state, dropped) = snapshot.restoredState(provider: content, now: now)
        state.settings.advanceToNextItem = settings.value.advanceToNextItem
        state.settings.clearFadeDuration = Self.storedClearFade
        state.settings.layerMorph = Self.storedLayerMorph
        logger.notice("Khôi phục buổi nhóm, bỏ \(dropped.count) mục không còn")
        recovery = RecoveryNotice(
            kind: .restored(hasAudio: state.audio != nil, droppedCount: dropped.count), savedAt: snapshot.savedAt,
            snapshot: nil)
        return state
    }

    /// Mở app bình thường (lần trước thoát sạch, kể cả khi Sparkle mở lại sau khi cài bản mới) thì mặc định không chiếu:
    /// tắt LIVE, để Hệ thống kiểm được bản mới ngay lúc mở (Phuoc 30/12: "Lúc mở App thì mặc định không chiếu để có thể
    /// check update, chỉ trừ khi app bị crash tự mở lên thì mới nối tất cả chiếu tiếp"). Lần trước sập thì giữ LIVE
    /// như cũ để chiếu tiếp cùng bản khôi phục. Gọi trước `outputs.start` nên màn LED không bị gắn rồi gỡ.
    private func startLiveOffUnlessCrashed(previousCleanExit: Bool?) {
        guard !MainOutputLaunch.startsLive(previousCleanExit: previousCleanExit),
            settings.value.mainOutputAttached
        else { return }
        settings.value.mainOutputAttached = false
        // giữ tiếng Việt: dòng nhật ký
        logger.notice("Mở app bình thường: tắt LIVE, bấm LIVE để chiếu")
    }

    /// Nút "Khôi phục buổi nhóm" ở chế độ an toàn: mở lại thư viện với ảnh chụp đã lưu.
    func restoreFromSafeMode() async {
        guard case .safeMode = recovery?.kind, let snapshot = recovery?.snapshot, let url = library?.root else {
            return
        }
        recovery = nil
        await openLibrary(at: url, forcedRecovery: snapshot)
    }

    /// Nút "Phát tiếp nhạc" sau khi khôi phục.
    func resumeRecoveredAudio() {
        if show?.state.audio?.isPaused == true {
            send(.setAudioPaused(false))
        }
        recovery = nil
    }

    /// Nút "Bỏ, bắt đầu trống": xoá các lớp và nhạc, giữ chương trình đang chọn.
    func discardRecovery() {
        send(.stopAudio(fade: 0))
        send(.clearAll)
        recovery = nil
    }

    // MARK: - Nhập

    /// Nhập tệp lời bài hát (văn bản, OpenLyrics) vào thư viện. Trả câu tóm tắt cho bạn.
    func importLyrics(from urls: [URL]) async -> String {
        guard let library else { return "" }
        let report = await ImportRegistry.standard.importFiles(at: urls)
        diagnostics.activity.run("nhập tệp", module: .importer) {
            for presentation in report.presentations {
                library.save(presentation)
            }
        }
        return report.summary
    }

    /// Nhập một bản dịch Kinh Thánh (OSIS, Zefania, USFM). Mã lấy từ tên tệp; giấy phép ghi "chỉ dùng nội bộ" cho tới
    /// khi bạn xác minh.
    /// "Thêm bản dịch…" ở tab Kinh Thánh và Cài đặt > Thư viện: chọn tệp, nhập, báo kết quả bằng hộp thoại. Thư viện đã
    /// có bản dịch vẫn thêm được bản mới (màn chào chỉ hiện khi chưa có).
    func chooseAndImportBible() {
        let urls = FilePicker.files(
            message: String(localized: "Choose the files of one Bible translation"),
            prompt: String(localized: "Add"), types: [.xml, .plainText, .data])
        guard !urls.isEmpty else { return }
        Task {
            let alert = NSAlert()
            do {
                let info = try await importBible(from: urls)
                alert.messageText = String(format: String(localized: "Added translation \"%@\"."), info.name)
            } catch {
                alert.alertStyle = .warning
                alert.messageText = String(localized: "Hệ thống chưa nhập được bản dịch này")
                alert.informativeText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            alert.runModal()
        }
    }

    func importBible(from urls: [URL]) async throws -> TranslationInfo {
        guard let bible, let first = urls.first else { throw ImportError.empty(filename: "") }
        // Đọc tệp và phân tích cả bản dịch ở nền (66 sách mất hơn 300 ms, chưa kể đọc tệp trên ổ chậm, dò lỗi 25/12, T16).
        let outcome = try await Task.detached(priority: .userInitiated) {
            let files = try urls.map { (data: try Data(contentsOf: $0), filename: $0.lastPathComponent) }
            return try BibleImportRegistry.standard.importBible(files: files)
        }.value
        let code = Self.translationCode(from: first.deletingPathExtension().lastPathComponent)
        try await outcome.write(to: bible, code: code, license: BibleLicense.internalUseOnly)
        await loadTranslations()
        return translations.first { $0.code == code } ?? outcome.translationInfo(code: code, license: "")
    }

    /// "Bản Truyền Thống 1925.xml" → "ban-truyen-thong-1925".
    nonisolated static func translationCode(from filename: String) -> String {
        let folded = filename.lowercased()
            .replacingOccurrences(of: "đ", with: "d")
            .folding(options: [.diacriticInsensitive], locale: Locale(identifier: "vi"))
        let parts = folded.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let code = parts.joined(separator: "-")
        return code.isEmpty ? "ban-dich" : String(code.prefix(40))
    }

    // MARK: - Nguồn bắt hình (TZ.4)

    /// Đặt vùng cắt của mọi Nguồn bắt hình vào nguồn nội dung; nguồn đã xoá thì bỏ (Nguồn Zoom giữ nguyên).
    static func syncInputRefs(_ list: InputSourceList, into content: LibraryProvider) {
        for id in content.inputs.keys where id.rawValue.hasPrefix("capture-") && list[id] == nil {
            content.inputs[id] = nil
        }
        for source in list.sources {
            content.inputs[source.id] = source.ref
        }
        // Bí danh Camera chính (TV.2): bố cục "Camera, chữ dải dưới", "Người cạnh chữ" trỏ tới `camera-main`.
        content.inputs[.mainCamera] = list.inputRef(for: .mainCamera)
        // TV.5: camera bật "Tách nền" trên máy này.
        content.cutoutCameras = Set(list.cameras.filter(\.allowsCutout).map(\.id))
        // P7: nguồn bật Khoá màu không đục, kể cả khi phủ kín khung.
        content.keyedInputs = Set(list.sources.filter { $0.matteMode == .chroma }.map(\.id))
        // Nguồn chụp cửa sổ, ứng dụng họp (Zoom…): hình gửi Zoom luôn bỏ, kể cả khi "Gửi cả nguồn vào lên Zoom" bật.
        content.meetingCaptures = Set(list.sources.filter(\.showsMeetingApp).map(\.id))
    }

    /// Bấm thẻ Nguồn bắt hình: đang lên lớp nào thì gỡ khỏi lớp đó, chưa lên thì lên lớp Zoom (T1.27).
    func toggleCaptureSource(_ id: InputSourceID) {
        guard let show else { return }
        if let layer = show.state.layer(holdingInput: id) {
            show.send(.setLayerInput(layer, nil))
        } else {
            putCaptureSource(id, on: .zoom)
        }
    }

    /// Đưa Nguồn bắt hình lên lớp Zoom, Nền hay Lớp phủ (T1.27); đang ở đúng lớp đó thì gỡ. Một nguồn một lớp: lõi
    /// tự gỡ nguồn khỏi lớp cũ.
    @discardableResult func toggleCaptureSource(_ id: InputSourceID, on layer: LayerKind) -> Bool {
        guard let show else { return false }
        if show.state.layer(holdingInput: id) == layer {
            return show.send(.setLayerInput(layer, nil)) == .applied
        }
        return putCaptureSource(id, on: layer)
    }

    @discardableResult private func putCaptureSource(_ id: InputSourceID, on layer: LayerKind) -> Bool {
        guard let show, let content, captureSources.list[id] != nil else { return false }
        Self.syncInputRefs(captureSources.list, into: content)
        return show.send(.setLayerInput(layer, id)) == .applied
    }

    /// Tên một nguồn vào ở ô Lớp (T1.27): tên Nguồn bắt hình, không phải thì tên nguồn Zoom.
    func inputDisplayName(_ id: InputSourceID) -> String {
        if let source = captureSources.list[id] {
            return source.name.isEmpty ? String(localized: "Nguồn không tên") : source.name
        }
        return LayerBarSummary.inputName(id, guests: zoomMeeting.guests.count)
    }

    /// Lưu hộp thiết lập; nguồn đang lên lớp nào thì đưa lại lên lớp đó để vùng cắt mới có hiệu lực ngay.
    func saveCaptureSource(_ source: InputSource) {
        captureSources.commitEditing(source)
        if let layer = show?.state.layer(holdingInput: source.id) {
            putCaptureSource(source.id, on: layer)
        }
    }

    /// Lưu hộp Thêm/Thiết lập trang web (TH.1 PR 3). Trang đang lên một lớp thì đẩy lại lớp đó cho khớp tên, cỡ.
    func saveWebPage(_ source: InputSource, isNew: Bool) {
        guard captureSources.saveWebPage(source) else { return }
        captureSources.webPages.editing = nil
        if let layer = show?.state.layer(holdingInput: source.id) {
            putCaptureSource(source.id, on: layer)
        }
    }

    /// Xoá một nguồn: đang lên lớp nào thì gỡ khỏi lớp đó trước.
    func removeCaptureSource(_ id: InputSourceID) {
        if let layer = show?.state.layer(holdingInput: id) {
            show?.send(.setLayerInput(layer, nil))
        }
        captureSources.remove(id)
    }
}

extension AppEnvironment {
    /// Tên đầu ra bề mặt cho lời báo bỏ khung.
    static func surfaceOutputName(_ id: OutputID) -> String {
        switch id {
        case RecordingController.outputID: return String(localized: "Ghi hình")
        case VirtualCameraController.outputID: return String(localized: "Hình gửi Zoom")
        default: return String(localized: "Hình chia sẻ")
        }
    }
}
