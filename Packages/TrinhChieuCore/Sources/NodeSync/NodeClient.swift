import CoreModel
import Foundation
import LocalWeb

/// Máy trạng thái phía máy con (giai đoạn 2b, TM.4): tìm máy chủ, ghép bằng mã 6 số, mở luồng `/node/events`, nhận
/// cảnh qua `NodeSceneGate`, đo đồng hồ, gửi báo cáo, nối lại. Không đụng mạng, không hẹn giờ thật, không đọc đồng
/// hồ: "sự kiện vào, việc cần làm ra". Tầng ứng dụng (TM.6, `URLSession` và Bonjour) và `NodeSimulation` thực hiện
/// các `NodeClientEffect` rồi đưa kết quả về bằng `NodeClientEvent`.
///
/// Hành vi (hợp đồng ở `docs/giao-thuc-may-con.md`, mục "Hành vi phía máy con"):
/// - Ghép: mã 6 số mới mỗi lần yêu cầu bị huỷ, hết hạn hay sai; hỏi kết quả mỗi 2 giây; `409` khác phiên bản là
///   `incompatible`; `429` chờ theo `Retry-After` (trần 120 giây).
/// - Nối: `401` xoá mã thiết bị, về ghép; đứt hay lỗi thì nối lại theo `NodeReconnectPolicy`, đặt lại nhịp khi nhận
///   `hello` (hay khi máy chủ nhận nối tiếp cùng `epoch`); im lặng quá 35 giây là đứt.
/// - Danh sách cần có: `NodeClient` tự lấy `GET /node/manifest` khi nhận sự kiện `manifest` mới rồi phát
///   `manifestReceived` (không có việc `manifestChanged` riêng): một chỗ giữ mã thiết bị, trần thân và xử lý `401`.
/// - Không bao giờ phát việc "xoá màn": mất máy chủ, đứt mạng, máy chủ mở lại, bị thu hồi đều giữ cảnh đang vẽ.
/// - Trần: thân trả lời 4 MB, sự kiện luồng 4 MB, 16 yêu cầu đang chờ (đầy thì bỏ yêu cầu đồng hồ, báo cáo trước).
public struct NodeClient: Sendable {
    public static let pairPollInterval: TimeInterval = 2
    public static let maxRetryAfter: TimeInterval = 120
    public static let incompatibleRetry: TimeInterval = 60
    public static let fullRetry: TimeInterval = 30
    public static let silenceLimit: TimeInterval = 35
    /// Mất máy chủ chừng này giây thì thôi gửi camera về (TM.12): đèn camera của máy con tắt.
    public static let uplinkHold: TimeInterval = 10
    public static let reportInterval: TimeInterval = 2
    /// Hai báo cáo cách nhau ít nhất chừng này (không quá 4 lần mỗi giây).
    public static let minReportGap: TimeInterval = 0.25
    public static let maxBodyBytes = 4 * 1024 * 1024
    public static let maxInFlight = 16
    /// Số màn gửi kèm yêu cầu ghép tối đa.
    public static let pairDisplayLimit = 8
    /// Yêu cầu đồng hồ, báo cáo chờ quá chừng này thì coi như mất, gửi cái mới.
    public static let staleRequestAge: TimeInterval = 5
    /// Hạn yêu cầu HTTP ngắn theo đường nối (TM.14, mục 5.4).
    public static func requestTimeout(_ link: NodeLink) -> TimeInterval {
        link == .far ? 8 : staleRequestAge
    }

    enum Purpose: Sendable, Hashable {
        case pair
        case pairPoll
        case clock(t1: Double)
        case report
        case manifest
        case scene
        /// TM.19: hỏi máy chủ chứng minh (`POST /node/prove`), không mang mã. `candidate`: địa chỉ khác đang được thử
        /// trong lúc luồng tới địa chỉ cũ vẫn chạy (luật 1).
        case prove(nonce: String, endpoint: NodeMasterEndpoint, candidate: Bool)

        var droppable: Bool {
            switch self {
            case .clock, .report: true
            default: false
            }
        }
    }

    struct InFlight: Sendable, Hashable {
        var purpose: Purpose
        var sentAt: TimeInterval
    }

    struct Stream: Sendable {
        var id: NodeRequestID
        var open = false
        var resumed: Bool
        var parser = SSEParser(maxEventBytes: NodeClient.maxBodyBytes)
        /// Lần cuối có byte (hay lúc mở) để đo im lặng.
        var lastActivity: TimeInterval
        /// Chắc chắn là máy chủ máy con đang theo, nên được tính là "nghe được" cho Trang chờ. Chưa từng thấy nhiệm kỳ nào
        /// (không có máy dự phòng) thì tin ngay; có rồi thì chờ `hello` đạt nhiệm kỳ (TM.11).
        var trusted: Bool
    }

    public let nodeID: NodeID
    public let name: String
    public let app: NodeAppInfo
    /// Máy con hiểu kênh riêng (TM.8): gửi tiêu đề ``NodeChannel/header``, nhận cảnh và phụ đề của kênh riêng theo vai
    /// từng màn. `false` (mặc định, như bản trước TM.8): chỉ nhận kênh chung của các vai gốc.
    public let acceptsLooks: Bool
    private let random: @Sendable () -> UInt64

    public private(set) var phase: NodeClientPhase = .searching
    public private(set) var assignment = NodeAssignment()
    public private(set) var gate = NodeSceneGate()
    /// Ước lượng độ lệch đồng hồ hiện tại (ứng dụng dùng khớp video, TM.7).
    public private(set) var clock = ClockEstimator()
    /// `uptime` lần cuối nghe được máy chủ (byte luồng hay trả lời bất kỳ).
    public private(set) var lastHeardUptime: TimeInterval?
    public private(set) var endpoint: NodeMasterEndpoint?
    /// `epoch` của `hello` gần nhất.
    public private(set) var epoch: UUID?
    /// Nhiệm kỳ cao nhất từng thấy ở `hello` của máy chủ đã ghép (TM.11): máy chủ có số thấp hơn bị từ chối.
    public private(set) var highestTerm = 0
    /// Sự kiện luồng bị bỏ (tên lạ, `hello` hỏng) và sự kiện quá trần, để thống kê.
    public private(set) var ignoredEvents = 0

    /// Đường nối theo `config` gần nhất của máy chủ (TM.14).
    public private(set) var link: NodeLink = .lan
    /// Số đo đường từ các lượt đo đồng hồ (TM.14); chỉ đi trong báo cáo khi ở đường xa.
    private var linkMeter = NodeLinkMeter()

    private var started = false
    /// Đã đưa ra tầng ứng dụng một gói phụ đề có chữ (TM.10): máy chủ mở lại thì bỏ lớp phủ cũ.
    private var captionsShown = false
    /// Như `captionsShown`, theo kênh riêng của Đầu ra chính (TM.8, mã Cảnh).
    private var lookCaptionsShown: Set<UUID> = []
    /// Đã đưa ra tầng ứng dụng một danh sách nguồn chuyển tiếp không rỗng (TM.9).
    private var inputsShown = false
    /// Đã đưa ra một `uplinks` không rỗng (TM.12).
    private var uplinksShown = false
    /// Đã đưa ra một `audio` có bản nhạc (TM.13).
    private var audioShown = false
    /// Đã đưa ra một `programAudio` (TM.15).
    private var programAudioShown = false
    private var programAudioReport: NodeProgramAudioReport?
    /// Lúc mất luồng sự kiện (đồng hồ đơn điệu); `nil` khi đang nối hay chưa từng nối.
    private var offlineSince: TimeInterval?
    private var cameraShare: NodeCameraShare?
    private var cameras: [NodeCameraInfo] = []
    /// Ảnh chụp của máy chính đã đưa ra (TM.11), để bỏ bản cũ tới muộn; đặt lại khi máy chủ mở lại (`seq` đếm lại).
    private var standbyStateSeen: (term: Int, seq: UInt64)?
    private var token: String?
    private var savedMasterID: UUID?
    private var helloMasterID: UUID?
    private var lastEventID: Int?
    /// C6 (TM.19 mục 5 điều 4): máy chủ bản cũ gửi `resync` không kèm trạng thái ngoài cảnh; lấy cảnh xong thì nối lại
    /// không kèm `Last-Event-ID` để nhận lời chào đầy đủ. Không quá một lần mỗi ``freshResyncInterval`` giây.
    private var freshResyncPending = false
    private var lastFreshResync: TimeInterval?
    public static let freshResyncInterval: TimeInterval = 60
    // MARK: TM.19 (C1): máy chủ chứng minh trước khi máy con gửi mã

    /// Lần chứng minh đang dùng (luật 10): địa chỉ và các số máy chủ đã ký.
    struct Proven: Sendable, Hashable {
        var host: String
        var port: Int
        var masterID: UUID
        var term: Int
        var epoch: UUID
    }

    /// Máy chủ đã ghép từng chứng minh được ít nhất một lần; lưu cùng mã thiết bị.
    public private(set) var secured = false
    private var proven: Proven?
    /// Chế độ cũ (luật 8): địa chỉ máy chủ bản cũ được nối như trước khi có TM.19, khi chưa `secured`.
    private var legacyAddress: (host: String, port: Int)?
    /// Địa chỉ vừa chứng minh hỏng, mỗi mục giữ ``distrustTime`` giây, tối đa ``maxDistrusted``.
    private var distrusted: [(host: String, port: Int, until: TimeInterval)] = []
    /// Lúc các lần chứng minh hỏng, để báo cáo đếm trong ``unverifiedWindow``.
    private var unverifiedAt: [TimeInterval] = []
    /// Số lần chứng minh hỏng liên tiếp ở địa chỉ đang dùng (nhịp thử lại 5, 10, 30 giây).
    private var unverifiedAttempt = 0
    /// `hello` lệch lần chứng minh liên tiếp (lần đầu hỏi lại ngay, lần sau theo nhịp nối lại).
    private var helloMismatches = 0
    public static let maxDistrusted = 8
    public static let distrustTime: TimeInterval = 30
    public static let unverifiedWindow: TimeInterval = 600
    static let unverifiedRetry: [TimeInterval] = [5, 10, 30]

    private var nextRequest: UInt64 = 0
    private var inFlight: [NodeRequestID: InFlight] = [:]
    private var armed: Set<NodeTimer> = []
    private var pairingCode: String?
    private var pairRequestID: UUID?
    private var stream: Stream?
    private var reconnect = NodeReconnectPolicy()
    private var reconnectAttempt = 0
    private var displays: [NodeDisplay] = []
    private var missingFonts: [String] = []
    private var health: NodeHealthReport?
    private var mediaReport: NodeMediaReport?
    private var available: Set<MediaID> = []
    private var lastReportAt: TimeInterval?
    private var reportDeadline: TimeInterval?
    private var reportDirty = false
    private var manifestVersion: UInt64?
    private var manifestWanted: UInt64?
    private var out: [NodeClientEffect] = []
    /// Cảnh đang giữ tới mốc `applyAt` ("Đổi đồng khung", TM.7b).
    public private(set) var applySchedule = NodeApplySchedule()
    /// Mốc của hẹn giờ `.apply` đang chạy (đồng hồ đơn điệu), để không hẹn lại khi mốc sớm nhất không đổi.
    private var applyArmedAt: TimeInterval?
    /// `revision` đã thật sự đưa ra vẽ theo kênh (cho báo cáo `applied` khi có cảnh đang giữ).
    private var shownRevisions: [NodeChannel: UInt64] = [:]

    /// Độ trễ phát đang áp (TM.16). Không có thì mọi thứ dưới đây rỗng và máy con chạy như trước.
    private var playoutSlew = NodePlayoutSlew()
    /// Phụ đề (theo kênh) và nhạc nền đang chờ tới mốc.
    private var heldCaptions: [UUID?: NodePlayoutQueue<NodeCaptions>] = [:]
    private var heldAudio = NodePlayoutQueue<NodeAudio>(limit: 16, merges: true)
    private var lastHandledAt: TimeInterval?
    /// Máy chủ có nhiệm kỳ thấp: chờ ít nhất chừng này giây rồi mới thử lại (TM.11).
    static let staleMasterRetry: TimeInterval = 1
    /// Cứ chừng này lần nối hỏng thì tìm lại, chịu cả máy chủ quảng bá nhiệm kỳ thấp hơn (TM.11).
    static let rediscoverAttempts = 3
    static let maxHeldCaptions = 32
    static let maxCaptionChannels = 8
    /// Hai lần xét cách nhau quá chừng này giây mà còn hàng chờ: máy vừa ngủ dậy hay đồng hồ nhảy.
    static let playoutStall: TimeInterval = 5

    /// Trang chờ khi mất liên lạc (TM.18). Máy chủ không đặt thì mọi thứ dưới đây đứng yên.
    private var holdingOptions = NodeHoldingPage.none
    /// Đang hiện Trang chờ.
    public private(set) var isHolding = false
    private var masterSaidBye = false
    /// `uptime` lần cuối nghe được máy chủ mà máy con theo. Khác ``lastHeardUptime``: không tính máy chủ chưa rõ nhiệm kỳ
    /// hay bị từ chối vì nhiệm kỳ thấp (TM.11), để máy cũ trả lời không làm Trang chờ tắt sớm hay mãi không hiện.
    private var followedHeardAt: TimeInterval?
    /// Đã nghe lại máy chủ khi đang hiện Trang chờ: tới lúc này mà chưa có cảnh nào thì thôi Trang chờ, về cảnh cũ.
    private var leaveHoldingAt: TimeInterval?
    private var holdingLeftAt: TimeInterval?
    /// Các kênh mà cảnh đầu tiên sau Trang chờ áp ngay, không chờ độ trễ phát.
    private var immediateChannels: Set<NodeChannel> = []
    /// Nối lại mà cảnh không đổi thì máy chủ không gửi cảnh nào: chờ chừng này giây rồi về cảnh đang có.
    static let holdingFallback: TimeInterval = 1
    /// Báo cáo còn ghi `holding` chừng này giây sau khi thôi, để máy chủ (đọc mỗi giây) chắc chắn thấy.
    static let holdingReportHold: TimeInterval = 3
    static let holdingRetry: TimeInterval = 1
    private var awake: Bool?
    private var presenting: NodePresentingReport?
    /// TM.17: khả năng giải nén và các nguồn đang nhận, chỉ đi trong báo cáo khi ở đường xa.
    private var decode: NodeDecodeReport?
    private var receivedInputs: [NodeReceivedInput] = []

    /// `random` sinh mã ghép (mỗi lần một số 64 bit); mặc định lấy từ hệ thống. Công cụ phát lại truyền bộ sinh có hạt
    /// giống.
    public init(
        nodeID: NodeID,
        name: String,
        app: NodeAppInfo,
        acceptsLooks: Bool = false,
        random: @escaping @Sendable () -> UInt64 = {
            var generator = SystemRandomNumberGenerator()
            return generator.next()
        }
    ) {
        self.nodeID = nodeID
        self.name = name
        self.app = app
        self.acceptsLooks = acceptsLooks
        self.random = random
    }

    /// Đường nối theo lần cuối nghe được máy chủ (chưa nghe bao giờ là `offline`).
    public func linkHealth(now: NodeClientTime) -> NodeLinkHealth {
        NodeLinkHealth.health(
            secondsSinceLastHeard: lastHeardUptime.map { now.uptime - $0 } ?? .infinity, link: link)
    }

    /// Số đo đường nối (cửa sổ máy con, TM.14); `nil` khi chưa đo.
    public func linkStats(now: NodeClientTime) -> NodeLinkStats? {
        linkMeter.stats(now: now.uptime)
    }

    /// Độ trễ phát máy chủ đặt cho máy này (TM.16); `.immediate` ở mạng nội bộ.
    public var playout: NodePlayout { playoutSlew.playout }

    /// Độ trễ phát đang áp (giây), kể cả khi đang trượt: cho video, nhạc nền (``VideoSyncBook``, ``NodeAudioSync``) và tiếng
    /// chương trình (``NodeProgramAudio/playbackDelay(playout:)``).
    public func playoutDelay(now: NodeClientTime) -> TimeInterval {
        playoutSlew.delay(at: now.uptime)
    }

    /// Đổi giờ máy chủ sang mốc trình trên máy này (nguồn vào, ``NodeInputPlayoutQueue``).
    public func playoutClock(now: NodeClientTime) -> NodePlayoutClock {
        NodePlayoutClock(delay: playoutDelay(now: now), clock: clock)
    }

    /// Đã có mã thiết bị (không lộ mã).
    public var hasCredentials: Bool { token != nil }

    /// Số yêu cầu đang chờ (cho test).
    public var inFlightCount: Int { inFlight.count }

    /// Lời báo rời máy chủ (`POST /node/leave`, TM.7) cho "Rời máy chủ này…": `nil` khi chưa có mã thiết bị hay chưa
    /// biết máy chủ. Tầng ứng dụng gửi một lần, có thời hạn ngắn, rồi xoá mã; máy chủ bản cũ trả `404` cũng không sao.
    public func leaveRequest() -> NodeRequest? {
        guard let token = authorizedToken, let endpoint else {
            return nil
        }
        return NodeRequest(
            id: NodeRequestID(UInt64.max), endpoint: endpoint, method: "POST", path: "/node/leave",
            headers: ["Authorization": "Bearer " + token], body: "")
    }

    /// Phần đầu yêu cầu `POST /node/uplink/<id>` gửi camera về máy chủ (TM.12; tầng ứng dụng viết thẳng ra một kết nối
    /// TCP rồi chờ `101`). `nil` khi chưa có mã thiết bị hay chưa biết máy chủ.
    public func uplinkRequestHead(_ id: InputSourceID) -> Data? {
        guard let token = authorizedToken, let endpoint else {
            return nil
        }
        return NodeUplinkCommands.requestHead(id: id, token: token, host: endpoint.host, port: endpoint.port)
    }

    /// Yêu cầu mở luồng tiếng chương trình (`GET /node/program-audio`, TM.15) khi ``NodeProgramAudioSubscription`` ra
    /// `connect`. `nil` khi chưa có mã thiết bị hay chưa biết máy chủ. `id` không dùng: tầng ứng dụng tự giữ kết nối này.
    public func programAudioRequest() -> NodeRequest? {
        guard let token = authorizedToken, let endpoint else {
            return nil
        }
        return NodeRequest(
            id: NodeRequestID(UInt64.max), endpoint: endpoint, method: "GET", path: NodeProgramAudio.path,
            headers: ["Authorization": "Bearer " + token])
    }

    /// Yêu cầu mở luồng một Nguồn vào theo hồ sơ (``NodeInputProfileBook``, TM.17). `409` là không có hồ sơ `far`: xin lại
    /// `lan`. `nil` khi chưa có mã thiết bị, chưa biết máy chủ hay mã nguồn hỏng. `id` không dùng, như
    /// ``programAudioRequest()``.
    public func inputRequest(_ source: InputSourceID, profile: NodeInputProfile = .lan) -> NodeRequest? {
        guard let token = authorizedToken, let endpoint, let path = NodeInputItem.path(source, profile: profile) else {
            return nil
        }
        return NodeRequest(
            id: NodeRequestID(UInt64.max), endpoint: endpoint, method: "GET", path: path,
            headers: ["Authorization": "Bearer " + token])
    }

    // MARK: - Sự kiện

    public mutating func handle(_ event: NodeClientEvent, now: NodeClientTime) -> [NodeClientEffect] {
        out = []
        let t = now.uptime
        advancePlayout(now: t)
        switch event {
        case .start(let savedToken, let savedMasterID, let savedTerm, let savedSecured):
            start(token: savedToken, masterID: savedMasterID, term: savedTerm, secured: savedSecured)
        case .masterFound(let found):
            masterFound(found, now: t)
        case .masterLost:
            // Chỉ ghi nhận: đường nối tự biết khi đứt; địa chỉ mới tới bằng `masterFound`. Nhiệm kỳ quảng bá không còn
            // giá trị (TM.11).
            endpoint?.term = nil
        case .displaysChanged(let list):
            if list != displays {
                displays = list
                reportSoon(now: t)
            }
        case .response(let id, let status, let headers, let body):
            guard let request = inFlight.removeValue(forKey: id) else {
                if stream?.id == id, stream?.open == false {
                    streamRejected(status: status, headers: headers, now: t)
                }
                break
            }
            // TM.19: câu trả lời `prove` chưa chắc của máy chủ đã ghép; chỉ tính khi nó chứng minh xong.
            let isProve: Bool
            if case .prove = request.purpose { isProve = true } else { isProve = false }
            if !isProve {
                lastHeardUptime = t
                if highestTerm == 0 || stream?.trusted == true {
                    followedHeardAt = t
                }
            }
            if body.utf8.count > Self.maxBodyBytes {
                failed(request.purpose, now: t)
            } else {
                responded(request, status: status, headers: Self.lowercased(headers), body: body, now: t)
            }
        case .requestFailed(let id):
            if let request = inFlight.removeValue(forKey: id) {
                failed(request.purpose, now: t)
            } else if stream?.id == id {
                stream = nil
                scheduleReconnect(after: nil, now: t)
            }
        case .streamOpened(let id):
            streamOpened(id, now: t)
        case .streamBytes(let id, let data):
            streamBytes(id, data, now: t)
        case .streamClosed(let id):
            if stream?.id == id {
                stream = nil
                scheduleReconnect(after: nil, now: t)
            }
        case .timerFired(let timer):
            if armed.remove(timer) != nil {
                timerFired(timer, now: t)
            }
        case .mediaChanged(let newSet, let plan):
            mediaChanged(newSet, plan: plan, now: t)
        case .health(let report):
            health = report
        case .fontsMissing(let fonts):
            if fonts != missingFonts {
                missingFonts = fonts
                reportSoon(now: t)
            }
        case .inputsReceiving(let ids):
            if gate.setReceivingInputs(ids) {
                reportSoon(now: t)
            }
        case .camerasChanged(let share, let list):
            let cleaned = share == .on ? NodeCameraInfo.cleaned(list) : []
            if share != cameraShare || cleaned != cameras {
                cameraShare = share
                cameras = cleaned
                reportSoon(now: t)
            }
        case .programAudioStatus(let report):
            let changed = report?.state != programAudioReport?.state
            programAudioReport = report
            if changed {
                reportSoon(now: t)
            }
        case .streamStalled:
            linkMeter.stalled(now: t)
        case .awake(let value):
            if value != awake {
                awake = value
                if link == .far {
                    reportSoon(now: t)
                }
            }
        case .presenting(let report):
            presenting = report
        case .decodeCapability(let value):
            if value != decode {
                decode = value
                if link == .far {
                    reportSoon(now: t)
                }
            }
        case .inputsReceived(let list):
            receivedInputs = NodeReceivedInput.cleaned(list)
        }
        if playoutSlew.isActive(at: t) {
            rearmApply(now: t)
        }
        let result = out
        out = []
        return result
    }

    // MARK: - Tìm, ghép

    private mutating func start(token saved: String?, masterID: UUID?, term: Int, secured savedSecured: Bool) {
        closeStream()
        for timer in NodeTimer.allCases {
            disarm(timer)
        }
        for id in inFlight.keys.sorted() {
            out.append(.cancelRequest(id))
        }
        inFlight = [:]
        flushPlayout()
        resetPlayout()
        clearUplinks()
        offlineSince = nil
        leaveHolding(now: nil)
        holdingOptions = .none
        masterSaidBye = false
        started = true
        token = saved.flatMap { NodeRegistry.isWellFormedToken($0) ? $0 : nil }
        savedMasterID = token == nil ? nil : masterID
        highestTerm = token != nil && StandbyTerm.isValid(term) ? term : 0
        secured = token != nil && savedSecured
        forgetProof()
        distrusted = []
        unverifiedAt = []
        standbyStateSeen = nil
        pairingCode = nil
        pairRequestID = nil
        endpoint = nil
        setPhase(.searching)
        out.append(.browse)
    }

    private mutating func masterFound(_ found: NodeMasterEndpoint, now: TimeInterval) {
        guard started else {
            return
        }
        if token != nil, let saved = savedMasterID, let id = found.masterID, id != saved {
            // Máy chủ khác máy đã ghép: bỏ qua, tiếp tục tìm.
            return
        }
        // TM.19: `term` của Bonjour không còn được tin (ai cũng quảng bá được); địa chỉ vừa chứng minh hỏng thì thôi.
        if token != nil, isDistrusted(found, now: now) {
            return
        }
        // TM.19 luật 1: đang có luồng tới địa chỉ khác thì chỉ hỏi `prove`, luồng đang chạy không bị đụng tới.
        if token != nil, stream != nil, let endpoint, !endpoint.isSameAddress(as: found) {
            if !hasInFlight(where: { if case .prove = $0 { true } else { false } }) {
                sendProve(to: found, candidate: true, now: now)
            }
            return
        }
        switch phase {
        case .searching:
            endpoint = found
            if token != nil {
                connect(now: now)
            } else {
                beginPairing(newCode: true, now: now)
            }
        case .reconnecting:
            if token != nil, let endpoint, !endpoint.isSameAddress(as: found),
                hasInFlight(where: { if case .prove = $0 { true } else { false } })
            {
                // Đang hỏi `prove` địa chỉ khác: hỏi xong rồi mới tới địa chỉ này.
                return
            }
            endpoint = found
            if armed.contains(.reconnect) {
                // Máy chủ vừa hiện lại (có thể ở địa chỉ mới): thử ngay.
                disarm(.reconnect)
                connect(now: now)
            }
        case .incompatible:
            endpoint = found
            disarm(.reconnect)
            disarm(.pairRetry)
            if token != nil {
                connect(now: now)
            } else {
                beginPairing(newCode: false, now: now)
            }
        case .pairing, .connecting, .online, .revoked:
            break
        }
    }

    private mutating func beginPairing(newCode: Bool, now: TimeInterval) {
        if newCode || pairingCode == nil {
            let code = makeCode()
            pairingCode = code
            out.append(.showPairingCode(code, masterName: endpoint?.name))
        }
        pairRequestID = nil
        disarm(.pairPoll)
        disarm(.pairRetry)
        setPhase(.pairing(code: pairingCode ?? ""))
        // Màn đang cắm đi kèm (tối đa `pairDisplayLimit`, thân `POST /node/pair` có trần 4 KB): máy chủ hiện số màn và
        // gán vai được ngay sau khi ghép.
        let shown = Array(displays.prefix(Self.pairDisplayLimit))
        let body = NodePairBody(
            nodeID: nodeID, name: name, code: pairingCode ?? "", app: app, displays: shown.isEmpty ? nil : shown)
        send(.pair, method: "POST", path: "/node/pair", body: NodeCoding.encodeLine(body) ?? "{}", now: now)
    }

    private mutating func makeCode() -> String {
        let range: UInt64 = 1_000_000
        let limit = UInt64.max - UInt64.max % range
        var value = random()
        var tries = 0
        while value >= limit, tries < 8 {
            value = random()
            tries += 1
        }
        let text = String(value % range)
        return String(repeating: "0", count: 6 - text.count) + text
    }

    private mutating func pairResponded(status: Int, headers: [String: String], body: String, now: TimeInterval) {
        switch status {
        case 202:
            guard let pending = NodeCoding.decode(NodePairPending.self, from: body) else {
                arm(.pairRetry, after: reconnect.nextDelay())
                return
            }
            pairRequestID = pending.requestID
            arm(.pairPoll, after: Self.pairPollInterval)
        case 409:
            let error = NodeCoding.decode(NodeErrorBody.self, from: body)
            if error?.error == "version" {
                setPhase(.incompatible(masterProto: error?.proto ?? 0))
                arm(.pairRetry, after: Self.incompatibleRetry)
            } else {
                arm(.pairRetry, after: Self.fullRetry)
            }
        case 429:
            arm(.pairRetry, after: Self.retryAfter(headers, default: Self.fullRetry))
        case 400:
            // Máy chủ chê mã (không nên xảy ra): đổi mã, gửi lại sau một nhịp.
            let code = makeCode()
            pairingCode = code
            out.append(.showPairingCode(code, masterName: endpoint?.name))
            setPhase(.pairing(code: code))
            arm(.pairRetry, after: Self.pairPollInterval)
        default:
            arm(.pairRetry, after: reconnect.nextDelay())
        }
    }

    private mutating func pollResponded(status: Int, body: String, now: TimeInterval) {
        switch status {
        case 200:
            guard let approved = NodeCoding.decode(NodePairApproved.self, from: body),
                NodeRegistry.isWellFormedToken(approved.token)
            else {
                beginPairing(newCode: true, now: now)
                return
            }
            guard NodeProtocolVersion.isCompatible(approved.proto) else {
                setPhase(.incompatible(masterProto: approved.proto))
                arm(.pairRetry, after: Self.incompatibleRetry)
                return
            }
            token = approved.token
            savedMasterID = approved.masterID
            // TM.19: ghép mới chưa xác minh; lần nối đầu hỏi `prove` và đặt `secured`.
            secured = false
            forgetProof()
            pairingCode = nil
            pairRequestID = nil
            out.append(.saveCredentials(token: approved.token, masterID: approved.masterID))
            out.append(.hidePairingCode)
            reconnect.reset()
            connect(now: now)
        case 410, 400:
            // Bị từ chối, hết hạn, sai mã quá số lần: mã mới, gửi lại ngay.
            beginPairing(newCode: true, now: now)
        default:
            arm(.pairPoll, after: Self.pairPollInterval)
        }
    }

    // MARK: - Luồng

    /// Chỉ đọc khoá `state` của thân `resync` (các khoá khác không cần).
    private struct ResyncState: Decodable {
        var state: Int?
    }

    /// Sau `resync` của máy chủ bản cũ (C6): nối lại không kèm `Last-Event-ID`, không đổi dòng tình trạng.
    private mutating func reopenAfterOldResync(now: TimeInterval) {
        guard freshResyncPending else { return }
        freshResyncPending = false
        guard stream != nil, token != nil, endpoint != nil else { return }
        lastEventID = nil
        connect(now: now, quiet: true)
    }

    private mutating func connect(now: TimeInterval, quiet: Bool = false) {
        guard token != nil, let endpoint else {
            setPhase(.searching)
            out.append(.browse)
            return
        }
        closeStream()
        disarm(.reconnect)
        // TM.19: mã thiết bị chỉ đi tới địa chỉ đã chứng minh (hay máy chủ bản cũ ở chế độ cũ).
        guard let token = authorizedToken else {
            if !isReconnecting, !quiet {
                setPhase(.connecting)
            }
            if !hasInFlight(where: {
                if case .prove(_, let target, false) = $0 { target.isSameAddress(as: endpoint) } else { false }
            }) {
                sendProve(to: endpoint, candidate: false, now: now)
            }
            return
        }
        var headers = ["Authorization": "Bearer " + token]
        if acceptsLooks {
            headers[NodeChannel.header] = NodeChannel.headerValue
        }
        if highestTerm > 0 {
            headers[NodeHello.termHeader] = String(highestTerm)
        }
        let sameMaster = savedMasterID == nil || helloMasterID == savedMasterID
        var resumed = false
        if let lastEventID, let epoch, sameMaster {
            headers["Last-Event-ID"] = String(lastEventID)
            headers["X-Node-Epoch"] = epoch.uuidString
            resumed = true
        }
        let id = makeID()
        stream = Stream(id: id, resumed: resumed, lastActivity: now, trusted: highestTerm == 0)
        if !isReconnecting, !quiet {
            setPhase(.connecting)
        }
        out.append(
            .openStream(NodeRequest(id: id, endpoint: endpoint, method: "GET", path: "/node/events", headers: headers)))
        arm(.silence, after: Self.silenceLimit)
    }

    private mutating func streamOpened(_ id: NodeRequestID, now: TimeInterval) {
        guard var current = stream, current.id == id, !current.open else {
            return
        }
        current.open = true
        current.lastActivity = now
        stream = current
        lastHeardUptime = now
        if current.trusted {
            followedMasterOpened(now: now)
        }
        arm(.silence, after: Self.silenceLimit)
        if current.resumed {
            // Máy chủ nhận nối tiếp cùng `epoch` thì không gửi `hello`: coi như đã nối được.
            reconnect.reset()
            reconnectAttempt = 0
        }
        setPhase(.online)
        if epoch != nil, !armed.contains(.clock), !hasInFlight(where: { if case .clock = $0 { true } else { false } }) {
            sendClock(now: now)
        }
        reportSoon(now: now)
    }

    private mutating func streamRejected(status: Int, headers: [String: String], now: TimeInterval) {
        stream = nil
        lastHeardUptime = now
        if highestTerm == 0 {
            followedHeardAt = now
        }
        switch status {
        case 401:
            rejectedByMaster(now: now)
        case 503:
            scheduleReconnect(after: Self.retryAfter(Self.lowercased(headers), default: 5), now: now)
        default:
            scheduleReconnect(after: nil, now: now)
        }
    }

    private mutating func streamBytes(_ id: NodeRequestID, _ data: Data, now: TimeInterval) {
        guard var current = stream, current.id == id, current.open else {
            return
        }
        let overflowBefore = current.parser.overflowCount
        let messages = current.parser.feed(data)
        current.lastActivity = now
        ignoredEvents += current.parser.overflowCount - overflowBefore
        if let id = current.parser.lastEventID {
            lastEventID = id
        }
        // Nối tiếp cùng `epoch` thì không có `hello`; máy chủ khác luôn mở đầu bằng `hello`. Dòng giữ kết nối tới trước mọi
        // sự kiện nghĩa là được nối tiếp thật.
        let keptAlive = current.resumed && messages.isEmpty && data.first == UInt8(ascii: ":")
        stream = current
        lastHeardUptime = now
        if current.trusted {
            followedHeardAt = now
            heardWhileHolding(now: now)
        } else if keptAlive {
            trustStream(now: now)
        }
        // Có độ trễ phát thì cảnh chưa tới mốc không thay cảnh trước nó: mỗi cảnh lên đúng lúc của mình.
        let delay = playoutSlew.delay(at: now)
        let superseded = Self.supersededScenes(messages) { [clock] message in
            guard delay > 0, let timing = NodeCoding.decode(NodeSceneTiming.self, from: message.data) else {
                return false
            }
            return NodeApplySchedule.dueTime(
                applyAt: timing.applyAt, sentAt: timing.sentAt, delay: delay, clock: clock, now: now) != nil
        }
        for (index, message) in messages.enumerated() where !superseded.contains(index) {
            guard stream?.id == id else {
                // `revoked`, `bye` hay `hello` khác phiên bản đã đóng luồng: bỏ phần còn lại.
                break
            }
            if message.event != NodeEventName.hello {
                // `hello` tự xét nhiệm kỳ; sự kiện khác tới được đây là của máy chủ đang theo.
                trustStream(now: now)
            }
            receive(message, now: now)
        }
    }

    /// Chỉ áp cảnh mới nhất của mỗi kênh trong một khối byte (nối lại nhận dồn nhiều cảnh cũ): cảnh bị một cảnh sau
    /// cùng kênh thay thế, không có `hello`, `assign`, `resync` xen giữa, thì bỏ. Phụ đề (`captions`, TM.10) chỉ gói
    /// cuối của mỗi kênh trong khối có nghĩa: máy con chậm nhận dồn nhiều gói thì vẽ một lần. `waits`: cảnh còn phải chờ
    /// mốc (TM.16) nên không thay cảnh trước nó.
    static func supersededScenes(
        _ messages: [SSEMessage], waits: (SSEMessage) -> Bool = { _ in false }
    ) -> Set<Int> {
        var result = Set<Int>()
        var latest: [NodeChannel: [Int]] = [:]
        var latestCaptions: [UUID?: Int] = [:]
        var latestInputs: Int?
        var latestUplinks: Int?
        var latestAudio: Int?
        var latestProgramAudio: Int?
        var latestStandby: [String: Int] = [:]
        for (index, message) in messages.enumerated() {
            switch message.event {
            case NodeEventName.beat, NodeEventName.standbyState, NodeEventName.standby, NodeEventName.handover:
                // TM.11: chỉ bản cuối của mỗi loại có nghĩa; không đụng cảnh.
                if let previous = latestStandby[message.event] {
                    result.insert(previous)
                }
                latestStandby[message.event] = index
            case NodeEventName.audio:
                // TM.13: trạng thái đầy đủ, chỉ bản cuối của khối có nghĩa.
                if let previous = latestAudio {
                    result.insert(previous)
                }
                latestAudio = index
            case NodeEventName.programAudio:
                if let previous = latestProgramAudio {
                    result.insert(previous)
                }
                latestProgramAudio = index
            case NodeEventName.uplinks:
                if let previous = latestUplinks {
                    result.insert(previous)
                }
                latestUplinks = index
            case NodeEventName.inputs:
                if let previous = latestInputs {
                    result.insert(previous)
                }
                latestInputs = index
            case NodeEventName.captions:
                let look = NodeCoding.decode(NodeCaptionsKey.self, from: message.data)?.look
                if let previous = latestCaptions[look] {
                    result.insert(previous)
                }
                latestCaptions[look] = index
            case NodeEventName.scene:
                guard let header = NodeCoding.decode(NodeSceneHeader.self, from: message.data) else {
                    continue
                }
                if waits(message) {
                    latest[header.channel, default: []].append(index)
                } else {
                    result.formUnion(latest[header.channel] ?? [])
                    latest[header.channel] = [index]
                }
            case NodeEventName.manifest:
                continue
            default:
                latest = [:]
            }
        }
        return result
    }

    private mutating func receive(_ message: SSEMessage, now: TimeInterval) {
        switch message.event {
        case NodeEventName.hello:
            hello(message.data, now: now)
        case NodeEventName.assign:
            guard let value = NodeCoding.decode(NodeAssignment.self, from: message.data) else {
                ignoredEvents += 1
                return
            }
            gate.setAssignedChannels(value.channels(acceptsLooks: acceptsLooks))
            applySchedule.retain(gate.assignedChannels)
            rearmApply(now: now)
            if value != assignment {
                let wasStandby = assignment.standby
                assignment = value
                out.append(.assignment(value))
                if value.standby != wasStandby {
                    out.append(.standby(.role(value.standby)))
                    if value.standby {
                        // `hello` tới trước `assign` nên lúc đó chưa biết vai.
                        out.append(.standby(.connected(term: highestTerm)))
                    }
                }
                reportSoon(now: now)
            }
        case NodeEventName.scene:
            scene(message.data, now: now)
        case NodeEventName.manifest:
            guard let notice = NodeCoding.decode(NodeManifestNotice.self, from: message.data) else {
                ignoredEvents += 1
                return
            }
            if notice.version != manifestVersion {
                manifestWanted = notice.version
                fetchManifest(now: now)
            }
        case NodeEventName.resync:
            flushPlayout()
            let notice = NodeCoding.decode(ResyncState.self, from: message.data)
            if notice?.state == nil, lastFreshResync.map({ now - $0 >= Self.freshResyncInterval }) ?? true {
                freshResyncPending = true
                lastFreshResync = now
            }
            if !hasInFlight(where: { $0 == .scene }) {
                send(.scene, method: "GET", path: "/node/scene", now: now)
            }
        case NodeEventName.revoked:
            revoked(now: now)
        case NodeEventName.bye:
            if playoutSlew.isActive(at: now) {
                // "Khi máy chủ thoát" có thể là về đen: không để cảnh đang chờ hiện lên sau đó.
                flushPlayout()
            }
            masterSaidBye = true
            leaveHolding(now: now)
            out.append(.masterSaysBye)
            closeStream()
            scheduleReconnect(after: nil, now: now)
        case NodeEventName.config:
            guard let value = NodeCoding.decode(NodeOptions.self, from: message.data) else {
                ignoredEvents += 1
                return
            }
            if value.link != link {
                link = value.link
                linkMeter.reset()
            }
            if value.effectiveHolding != holdingOptions {
                holdingOptions = value.effectiveHolding
                if !isHolding {
                    disarm(.holding)
                    watchHolding()
                }
            }
            out.append(.options(value))
        case NodeEventName.testPattern:
            guard let value = NodeCoding.decode(NodeTestPattern.self, from: message.data) else {
                ignoredEvents += 1
                return
            }
            out.append(.testPattern(value))
        case NodeEventName.videoClock:
            guard let value = NodeCoding.decode(NodeVideoClock.self, from: message.data) else {
                ignoredEvents += 1
                return
            }
            out.append(.videoClock(value))
        case NodeEventName.captions:
            guard let value = NodeCoding.decode(NodeCaptions.self, from: message.data) else {
                ignoredEvents += 1
                return
            }
            receiveCaptions(value, now: now)
        case NodeEventName.inputs:
            guard let value = NodeCoding.decode(NodeInputs.self, from: message.data) else {
                ignoredEvents += 1
                return
            }
            emitInputs(value)
        case NodeEventName.uplinks:
            guard let value = NodeCoding.decode(NodeUplinks.self, from: message.data) else {
                ignoredEvents += 1
                return
            }
            emitUplinks(value)
        case NodeEventName.audio:
            guard let value = NodeCoding.decode(NodeAudio.self, from: message.data) else {
                ignoredEvents += 1
                return
            }
            receiveAudio(value, now: now)
        case NodeEventName.programAudio:
            guard let value = NodeCoding.decode(NodeProgramAudio.self, from: message.data) else {
                ignoredEvents += 1
                return
            }
            emitProgramAudio(value)
        case NodeEventName.playout:
            guard let value = NodeCoding.decode(NodePlayout.self, from: message.data) else {
                ignoredEvents += 1
                return
            }
            receivePlayout(value, now: now)
        case NodeEventName.beat, NodeEventName.standbyState, NodeEventName.standby, NodeEventName.handover:
            receiveStandby(message)
        default:
            // Máy chủ mới hơn có sự kiện máy con này chưa biết.
            ignoredEvents += 1
        }
    }

    private mutating func hello(_ data: String, now: TimeInterval) {
        guard let hello = NodeCoding.decode(NodeHello.self, from: data) else {
            ignoredEvents += 1
            return
        }
        guard NodeProtocolVersion.isCompatible(hello.proto) else {
            closeStream()
            goOffline()
            setPhase(.incompatible(masterProto: hello.proto))
            arm(.reconnect, after: Self.incompatibleRetry)
            return
        }
        if let proven {
            // TM.19 luật 5: lời chào phải khớp lần chứng minh; lệch (máy chủ vừa mở lại, vừa đổi nhiệm kỳ, hay luồng
            // không tới từ máy đã chứng minh) thì không áp gì, hỏi lại.
            guard hello.masterID == proven.masterID, hello.term == proven.term, hello.epoch == proven.epoch else {
                if hello.masterID == proven.masterID, hello.term < highestTerm {
                    // Máy chính cũ trả lời ở địa chỉ này: không theo, như trước TM.19. Không đổi nhiệm kỳ nên an toàn
                    // dù lời chào chưa được ký.
                    self.proven = nil
                    staleMaster(hello.term, now: now)
                    return
                }
                helloMismatches += 1
                closeStream()
                self.proven = nil
                if helloMismatches == 1 {
                    connect(now: now, quiet: true)
                } else {
                    scheduleReconnect(after: nil, now: now)
                }
                return
            }
            helloMismatches = 0
        } else if savedMasterID == nil || savedMasterID == hello.masterID {
            // Chế độ cũ: nhiệm kỳ đọc từ `hello`, chỉ so được trong cùng một cặp máy chủ (cùng `masterID`).
            guard StandbyTerm.follows(hello.term, highest: highestTerm) else {
                staleMaster(hello.term, now: now)
                return
            }
            raiseTerm(to: hello.term)
        }
        trustStream(now: now)
        helloMasterID = hello.masterID
        offlineSince = nil
        reconnect.reset()
        reconnectAttempt = 0
        setPhase(.online)
        if hello.epoch != epoch {
            // Máy chủ vừa mở lại (hay máy chủ khác): đo đồng hồ lại từ đầu, đo dồn. Phụ đề của lần chạy trước không
            // còn nghĩa: bỏ lớp phủ (máy chủ đang dịch thì gói mới tới ngay sau cảnh).
            if epoch != nil {
                clearCaptions()
            }
            // Nguồn chuyển tiếp của lần chạy trước đã đóng ở máy chủ; danh sách mới tới trong lời chào.
            if epoch != nil, inputsShown {
                emitInputs(.none)
            }
            // TM.12: camera máy chủ cũ cần không còn nghĩa; máy chủ mới gửi lại trong lời chào nếu cần.
            if epoch != nil {
                clearUplinks()
                clearProgramAudio()
            }
            flushPlayout()
            resetPlayout()
            epoch = hello.epoch
            standbyStateSeen = nil
            manifestVersion = nil
            clock.reset()
            disarm(.clock)
            sendClock(now: now)
        } else if !armed.contains(.clock), !hasInFlight(where: { if case .clock = $0 { true } else { false } }) {
            sendClock(now: now)
        }
        if assignment.standby {
            out.append(.standby(.connected(term: highestTerm)))
        }
    }

    // MARK: - Máy dự phòng (TM.11)

    /// Máy chính cũ: không áp gì của nó, tìm máy khác. `lastEventID`, mẫu đồng hồ vừa nhận là của nó nên bỏ.
    private mutating func staleMaster(_ term: Int, now: TimeInterval) {
        out.append(.staleMaster(term: term))
        closeStream()
        cancelRequests()
        lastEventID = nil
        clock.reset()
        endpoint?.term = nil
        out.append(.browse)
        scheduleReconnect(after: max(reconnect.nextDelay(), Self.staleMasterRetry), now: now)
    }

    private mutating func raiseTerm(to next: Int) {
        if next > highestTerm {
            highestTerm = next
            out.append(.termRaised(next))
        }
    }

    /// Mã thiết bị bị xoá: máy chủ sau có thể là máy khác, đếm lại từ đầu.
    private mutating func forgetStandby() {
        if assignment.standby {
            assignment.standby = false
            out.append(.standby(.role(false)))
        }
        standbyStateSeen = nil
        if highestTerm > 0 {
            highestTerm = 0
            out.append(.termRaised(0))
        }
    }

    private mutating func receiveStandby(_ message: SSEMessage) {
        guard assignment.standby else {
            ignoredEvents += 1
            return
        }
        switch message.event {
        case NodeEventName.beat:
            if let value = NodeCoding.decode(StandbyBeat.self, from: message.data) {
                out.append(.standby(.beat(value)))
                return
            }
        case NodeEventName.standby:
            if let value = NodeCoding.decode(StandbyNotice.self, from: message.data) {
                out.append(.standby(.notice(value)))
                return
            }
        case NodeEventName.handover:
            if let value = NodeCoding.decode(StandbyHandover.self, from: message.data) {
                out.append(.standby(.handover(value)))
                return
            }
        default:
            if let value = StandbyStateEnvelope(line: message.data) {
                receiveStandbyState(value)
                return
            }
        }
        ignoredEvents += 1
    }

    private mutating func receiveStandbyState(_ value: StandbyStateEnvelope) {
        if let seen = standbyStateSeen, (value.term, value.seq) <= (seen.term, seen.seq) {
            return
        }
        standbyStateSeen = (value.term, value.seq)
        out.append(.standby(.state(value)))
    }

    /// Yêu cầu của máy dự phòng tới máy chính đang theo (``StandbyPath``, `GET /node/term`); tầng ứng dụng tự gửi, có thời
    /// hạn. `id` không dùng. `nil` khi chưa có mã thiết bị hay chưa biết máy chủ.
    public func standbyRequest(path: String, headers extra: [String: String] = [:]) -> NodeRequest? {
        guard let token = authorizedToken, let endpoint else {
            return nil
        }
        var headers = extra
        headers["Authorization"] = "Bearer " + token
        return NodeRequest(
            id: NodeRequestID(UInt64.max), endpoint: endpoint, method: "GET", path: path, headers: headers)
    }

    /// `POST /node/standby/ack`: tiến độ bản sao, hay câu nhận bàn giao (``TakeoverPolicy/Effect/answerHandover(term:)``).
    public func standbyAckRequest(_ ack: StandbyAck) -> NodeRequest? {
        standbyPost(StandbyPath.ack, ack)
    }

    /// `POST /node/standby/request-handover`: xin máy đang điều khiển giao quyền (``StandbyReclaim``).
    public func standbyHandoverRequest(_ ask: StandbyHandoverRequest) -> NodeRequest? {
        standbyPost(StandbyPath.requestHandover, ask)
    }

    private func standbyPost(_ path: String, _ value: some Encodable) -> NodeRequest? {
        guard var request = standbyRequest(path: path), let body = NodeCoding.encodeLine(value) else {
            return nil
        }
        request.method = "POST"
        request.headers["Content-Type"] = "application/json"
        request.body = body
        return request
    }

    /// Giờ máy chủ ước lượng lúc này; `nil` khi chưa đo được đồng hồ.
    public func masterDate(now: NodeClientTime) -> Date? {
        clock.masterDate(atNodeUptime: now.uptime)
    }

    private mutating func cancelRequests() {
        for id in inFlight.keys.sorted() {
            out.append(.cancelRequest(id))
        }
        inFlight = [:]
    }

    private mutating func scene(_ data: String, now: TimeInterval) {
        let media = available
        switch gate.receive(data, hasMedia: { media.contains($0) }) {
        case .apply(let presented):
            leaveHolding(now: now)
            // TM.18: cảnh đầu tiên sau Trang chờ lên ngay, các cảnh sau theo độ trễ phát.
            let immediate =
                immediateChannels.remove(presented.channel) != nil
                && (holdingLeftAt.map { now - $0 < Self.holdingFallback } ?? false)
            switch applySchedule.admit(
                presented, applyAt: immediate ? nil : gate.lastApplyAt, sentAt: immediate ? nil : gate.lastSentAt,
                clock: clock, now: now)
            {
            case .presentNow:
                present(presented)
                reportSoon(now: now)
            case .hold:
                // Báo cáo khi cảnh thật sự lên màn (hẹn giờ `.apply`).
                break
            }
            rearmApply(now: now)
        case .incompatible:
            reportSoon(now: now)
        case .dropStale, .unassigned:
            break
        }
    }

    // MARK: - Độ trễ phát (TM.16)

    private mutating func receivePlayout(_ value: NodePlayout, now: TimeInterval) {
        if playoutSlew.receive(value, now: now) {
            out.append(.playout(playoutSlew.playout))
        }
        applySchedule.delay = playoutSlew.delay(at: now)
    }

    /// Đầu mỗi lần xét: áp bản đang giữ, cập nhật độ trễ đang trượt, nhận ra máy vừa ngủ dậy.
    private mutating func advancePlayout(now: TimeInterval) {
        defer { lastHandledAt = now }
        guard playoutSlew.isActive(at: now) || applySchedule.delay > 0 else {
            return
        }
        if playoutSlew.advance(now: now) {
            out.append(.playout(playoutSlew.playout))
        }
        applySchedule.delay = playoutSlew.delay(at: now)
        guard let lastHandledAt, abs(now - lastHandledAt) > Self.playoutStall, hasHeldPlayout else {
            return
        }
        flushPlayout()
        if isOnline, !hasInFlight(where: { $0 == .scene }) {
            send(.scene, method: "GET", path: "/node/scene", now: now)
        }
    }

    // MARK: - Trang chờ (TM.18)

    /// Hẹn lần xét kế tiếp: đúng lúc máy chủ im đủ ``NodeHoldingPage/afterSeconds`` giây.
    private mutating func watchHolding(after: TimeInterval? = nil) {
        guard holdingOptions.isActive, !isHolding else {
            return
        }
        if let after {
            arm(.holding, after: after)
        } else if !armed.contains(.holding) {
            arm(.holding, after: TimeInterval(holdingOptions.afterSeconds))
        }
    }

    private mutating func holdingTimerFired(now: TimeInterval) {
        if isHolding {
            if let leaveHoldingAt, now >= leaveHoldingAt - NodeFrameSync.fireTolerance {
                leaveHolding(now: now)
                immediateChannels = []
            }
            return
        }
        // Đã báo thoát thì chờ tới khi nối lại (`streamOpened` hẹn lại).
        guard holdingOptions.isActive, !masterSaidBye, let heard = followedHeardAt else {
            return
        }
        let left = TimeInterval(holdingOptions.afterSeconds) - (now - heard)
        guard left <= NodeFrameSync.fireTolerance else {
            watchHolding(after: left)
            return
        }
        if let stream, stream.open, stream.resumed, !stream.trusted {
            // Đang nối tiếp mà chưa rõ máy nào: đường có thể đã lành, xét lại sau. Máy cũ bị từ chối thì luồng đóng và các
            // lần sau không còn nối tiếp, nên chỉ hoãn một lần, dài nhất ``silenceLimit``.
            watchHolding(after: Self.holdingRetry)
            return
        }
        let decision = NodeHoldingPagePolicy.decide(
            lostFor: now - heard + NodeFrameSync.fireTolerance, playoutDrained: !hasHeldPlayout,
            options: holdingOptions,
            mediaAvailable: holdingOptions.mediaID.map(available.contains) ?? false, masterSaidBye: masterSaidBye)
        guard decision != .keepLast else {
            // Còn phần đang chạy nốt: giữ khung cuối, xét lại sau.
            watchHolding(after: Self.holdingRetry)
            return
        }
        isHolding = true
        leaveHoldingAt = nil
        out.append(.showHolding(decision == .holding ? holdingOptions.mediaID : nil))
    }

    /// Luồng đang mở vừa tỏ ra là của máy chủ máy con theo. Gọi lại trên luồng đã tin thì không làm gì.
    private mutating func trustStream(now: TimeInterval) {
        guard let current = stream, !current.trusted else {
            return
        }
        stream?.trusted = true
        followedMasterOpened(now: now)
    }

    private mutating func followedMasterOpened(now: TimeInterval) {
        followedHeardAt = now
        masterSaidBye = false
        heardWhileHolding(now: now)
        watchHolding()
    }

    /// Vừa nghe được máy chủ qua luồng sự kiện trong lúc đang hiện Trang chờ.
    private mutating func heardWhileHolding(now: TimeInterval) {
        guard isHolding, leaveHoldingAt == nil else {
            return
        }
        leaveHoldingAt = now + Self.holdingFallback
        arm(.holding, after: Self.holdingFallback)
    }

    /// Thôi Trang chờ (nếu đang hiện). `now` `nil`: bắt đầu lại từ đầu, không cần báo máy chủ.
    private mutating func leaveHolding(now: TimeInterval?) {
        guard isHolding else {
            return
        }
        isHolding = false
        leaveHoldingAt = nil
        holdingLeftAt = now
        immediateChannels = now == nil ? [] : gate.assignedChannels
        disarm(.holding)
        out.append(.leaveHolding)
        if now != nil, !masterSaidBye {
            watchHolding()
        }
    }

    /// Bị gỡ khỏi máy chủ: Trang chờ của nó không còn nghĩa, về cảnh đang có.
    private mutating func forgetHolding(now: TimeInterval) {
        leaveHolding(now: now)
        holdingOptions = .none
        disarm(.holding)
    }

    private func holdingReport(now: TimeInterval) -> Bool? {
        guard holdingOptions.isActive else {
            return nil
        }
        return isHolding || (holdingLeftAt.map { now - $0 < Self.holdingReportHold } ?? false)
    }

    private var hasHeldPlayout: Bool {
        !applySchedule.isEmpty || !heldCaptions.isEmpty || !heldAudio.isEmpty
    }

    private mutating func resetPlayout() {
        if playoutSlew.playout.delayMs != 0 {
            out.append(.playout(.immediate))
        }
        playoutSlew.reset()
        applySchedule.delay = 0
    }

    /// Đưa ra ngay bản mới nhất của mọi thứ đang chờ.
    private mutating func flushPlayout() {
        if applySchedule.delay > 0 {
            out.append(.playoutFlushed)
        }
        flushHeld()
        for key in captionKeys {
            if let value = heldCaptions.removeValue(forKey: key)?.entries.last?.value {
                emitCaptions(value)
            }
        }
        if let audio = heldAudio.flush() {
            emitAudio(audio)
        }
    }

    /// Kênh phụ đề đang có gói chờ, thứ tự cố định.
    private var captionKeys: [UUID?] {
        heldCaptions.keys.sorted { ($0?.uuidString ?? "") < ($1?.uuidString ?? "") }
    }

    /// Mốc (chưa cộng độ trễ) của một tin không mang giờ máy chủ: lúc nhận trừ nửa khứ hồi. `nil` thì đưa ra ngay.
    private func arrivalBase(now: TimeInterval) -> TimeInterval? {
        guard applySchedule.delay > 0, let estimate = clock.estimate,
            estimate.sampleCount >= NodeFrameSync.minClockSamples
        else {
            return nil
        }
        return now - estimate.roundTrip / 2
    }

    private mutating func receiveCaptions(_ value: NodeCaptions, now: TimeInterval) {
        guard value.look == nil || acceptsLooks else {
            return
        }
        guard let base = arrivalBase(now: now),
            heldCaptions[value.look] != nil || heldCaptions.count < Self.maxCaptionChannels
        else {
            heldCaptions[value.look] = nil
            emitCaptions(value)
            return
        }
        heldCaptions[value.look, default: NodePlayoutQueue(limit: Self.maxHeldCaptions, merges: true)].add(
            value, base: base)
        rearmApply(now: now)
    }

    private mutating func receiveAudio(_ value: NodeAudio, now: TimeInterval) {
        guard let base = arrivalBase(now: now) else {
            _ = heldAudio.flush()
            emitAudio(value)
            return
        }
        heldAudio.add(value, base: base)
        rearmApply(now: now)
    }

    /// Phụ đề, nhạc nền đã tới mốc.
    private mutating func releasePlayout(now: TimeInterval) {
        for key in captionKeys {
            if let value = heldCaptions[key]?.takeDue(now: now, delay: applySchedule.delay) {
                emitCaptions(value)
            }
            if heldCaptions[key]?.isEmpty == true {
                heldCaptions[key] = nil
            }
        }
        if let audio = heldAudio.takeDue(now: now, delay: applySchedule.delay) {
            emitAudio(audio)
        }
    }

    /// Mốc sớm nhất cần hẹn giờ `.apply`.
    private var nextPlayoutDue: TimeInterval? {
        let bases = heldCaptions.values.compactMap(\.nextBase) + [heldAudio.nextBase].compactMap { $0 }
        let waiting = bases.min().map { $0 + applySchedule.delay }
        return [applySchedule.nextDue, waiting, playoutSlew.nextDeadline].compactMap { $0 }.min()
    }

    private mutating func emitCaptions(_ value: NodeCaptions) {
        if let look = value.look {
            // Máy con không hiểu kênh riêng thì không vẽ gói của kênh riêng (máy chủ cũng không gửi).
            guard acceptsLooks else {
                return
            }
            if value.isVisible {
                lookCaptionsShown.insert(look)
            } else {
                lookCaptionsShown.remove(look)
            }
        } else {
            captionsShown = value.isVisible
        }
        out.append(.captions(value))
    }

    /// Bỏ mọi lớp phủ phụ đề đang hiện (kênh chung và từng kênh riêng).
    private mutating func clearCaptions() {
        heldCaptions = [:]
        if captionsShown {
            emitCaptions(.off)
        }
        for look in lookCaptionsShown.sorted(by: { $0.uuidString < $1.uuidString }) {
            emitCaptions(NodeCaptions.off.forLook(look))
        }
    }

    private mutating func emitInputs(_ value: NodeInputs) {
        inputsShown = !value.items.isEmpty
        gate.setPausedInputs(link == .far ? value.pausedIDs : [])
        out.append(.inputs(value))
    }

    private mutating func emitUplinks(_ value: NodeUplinks) {
        uplinksShown = !value.items.isEmpty
        out.append(.uplinks(value))
    }

    private mutating func emitAudio(_ value: NodeAudio) {
        audioShown = value.state != nil
        out.append(.audio(value))
    }

    /// Dừng nhạc nền (nếu đang có). Không gọi khi mất máy chủ hay máy chủ mở lại: nhạc chạy tiếp, máy chủ gửi bản thật
    /// trong lời chào (TM.13).
    private mutating func clearAudio() {
        _ = heldAudio.flush()
        if audioShown {
            emitAudio(.stopped)
        }
    }

    private mutating func emitProgramAudio(_ value: NodeProgramAudio?) {
        programAudioShown = value != nil
        out.append(.programAudio(value))
    }

    /// TM.15: máy chủ cũ hay lần chạy cũ không còn gửi tiếng chương trình.
    private mutating func clearProgramAudio() {
        if programAudioShown {
            emitProgramAudio(nil)
        }
    }

    /// Dừng mọi camera đang gửi về (nếu có).
    private mutating func clearUplinks() {
        if uplinksShown {
            emitUplinks(.none)
        }
    }

    /// Mất máy chủ quá ``uplinkHold`` giây thì thôi gửi camera (đèn camera tắt). Xét lúc vào nối lại và mỗi lần hẹn giờ
    /// nối lại chạy (tối đa 5 giây một lần), nên trễ nhất ``uplinkHold`` + 5 giây.
    private mutating func checkUplinkHold(now: TimeInterval) {
        if offlineSince == nil {
            offlineSince = now
        }
        if let since = offlineSince, now - since >= Self.uplinkHold {
            clearUplinks()
        }
    }

    private mutating func revoked(now: TimeInterval) {
        clearCaptions()
        clearAudio()
        clearProgramAudio()
        if inputsShown {
            emitInputs(.none)
        }
        clearUplinks()
        forgetHolding(now: now)
        out.append(.clearCredentials)
        token = nil
        savedMasterID = nil
        helloMasterID = nil
        lastEventID = nil
        secured = false
        forgetProof()
        forgetStandby()
        closeStream()
        goOffline()
        resetPlayout()
        setPhase(.revoked)
        // Cảnh đang vẽ giữ nguyên; về màn ghép với mã mới.
        beginPairing(newCode: true, now: now)
    }

    private mutating func credentialsRejected(now: TimeInterval) {
        forgetHolding(now: now)
        clearUplinks()
        clearAudio()
        clearProgramAudio()
        out.append(.clearCredentials)
        secured = false
        forgetProof()
        token = nil
        savedMasterID = nil
        helloMasterID = nil
        lastEventID = nil
        forgetStandby()
        closeStream()
        goOffline()
        resetPlayout()
        beginPairing(newCode: true, now: now)
    }

    // MARK: - Chứng minh máy chủ (TM.19)

    /// Mã thiết bị khi địa chỉ đang dùng đã chứng minh (luật 10) hay đang ở chế độ cũ (luật 8); còn lại `nil`.
    var authorizedToken: String? {
        guard let token, let endpoint else {
            return nil
        }
        if let proven, proven.host == endpoint.host, proven.port == endpoint.port {
            return token
        }
        if let legacyAddress, legacyAddress.host == endpoint.host, legacyAddress.port == endpoint.port {
            return token
        }
        return nil
    }

    private mutating func forgetProof() {
        proven = nil
        legacyAddress = nil
        unverifiedAttempt = 0
        helloMismatches = 0
    }

    private func isDistrusted(_ found: NodeMasterEndpoint, now: TimeInterval) -> Bool {
        distrusted.contains { $0.host == found.host && $0.port == found.port && $0.until > now }
    }

    /// Số lần chứng minh hỏng trong 10 phút gần nhất (báo cáo `unverifiedMasters`).
    private func unverifiedCount(now: TimeInterval) -> Int {
        unverifiedAt.filter { now - $0 < Self.unverifiedWindow }.count
    }

    /// `nonce`: 32 byte từ bộ sinh ngẫu nhiên đã truyền vào, base64url không đệm (43 ký tự).
    private mutating func makeNonce() -> String {
        var bytes: [UInt8] = []
        while bytes.count < NodeProof.nonceBytes {
            var value = random()
            for _ in 0..<8 {
                bytes.append(UInt8(truncatingIfNeeded: value))
                value >>= 8
            }
        }
        return NodeRegistry.base64URL(Array(bytes.prefix(NodeProof.nonceBytes)))
    }

    private mutating func sendProve(to target: NodeMasterEndpoint, candidate: Bool, now: TimeInterval) {
        let nonce = makeNonce()
        guard let body = NodeCoding.encodeLine(NodeProveRequest(nodeID: nodeID, nonce: nonce)) else {
            return
        }
        if inFlight.count >= Self.maxInFlight,
            let victim = inFlight.keys.sorted().first(where: { inFlight[$0]?.purpose.droppable == true })
        {
            inFlight[victim] = nil
            out.append(.cancelRequest(victim))
        }
        let id = makeID()
        inFlight[id] = InFlight(purpose: .prove(nonce: nonce, endpoint: target, candidate: candidate), sentAt: now)
        out.append(
            .request(
                NodeRequest(
                    id: id, endpoint: target, method: "POST", path: NodeProof.path,
                    headers: ["Content-Type": "application/json"], body: body)))
    }

    /// Luật 2 đến 8 của mục 4.3.
    private mutating func proveResponded(
        nonce: String, endpoint target: NodeMasterEndpoint, candidate: Bool, status: Int, headers: [String: String],
        body: String, now: TimeInterval
    ) {
        guard let token else {
            return
        }
        switch status {
        case 200:
            guard let reply = NodeProveReply.decode(body),
                NodeProof.verify(reply, nodeID: nodeID, nonce: nonce, token: token),
                savedMasterID.map({ $0 == reply.masterID }) ?? true,
                addressMatches(reply.addr, target)
            else {
                unverified(target, reason: .mismatch, candidate: candidate, now: now)
                return
            }
            if reply.status == .revoked {
                // Luật 4: lời gỡ có chữ ký của máy chủ đã ghép, có hiệu lực như sự kiện `revoked`.
                revoked(now: now)
                return
            }
            proved(reply, at: target, candidate: candidate, now: now)
        case 404:
            let code = NodeCoding.decode(NodeErrorBody.self, from: body)?.error
            if code == "unknown-node" {
                unverified(target, reason: .refused, candidate: candidate, now: now)
            } else if secured {
                // Không hạ cấp: đã từng xác minh thì máy chủ bản cũ (hay máy giả bản cũ) không được mã.
                unverified(target, reason: .outdated, candidate: candidate, now: now)
            } else if !candidate {
                // Luật 8: chế độ cũ, nối như trước TM.19.
                legacyAddress = (target.host, target.port)
                out.append(.masterUnverified(.outdated))
                endpoint = target
                connect(now: now, quiet: true)
            }
        default:
            // Luật 9: `429`, lỗi máy chủ: nối không được.
            guard !candidate, stream == nil else {
                return
            }
            let wait = status == 429 ? Self.retryAfter(headers, default: 60) : nil
            scheduleReconnect(after: wait, now: now)
        }
    }

    /// Địa chỉ tìm qua Bonjour phải bằng `addr` máy chủ ký (luật 4.2); địa chỉ gõ tay không so.
    private func addressMatches(_ addr: String, _ target: NodeMasterEndpoint) -> Bool {
        guard target.source == .bonjour else {
            return true
        }
        guard let called = NodeProof.normalizedAddress(target.host), let signed = NodeProof.normalizedAddress(addr)
        else {
            return false
        }
        return called == signed
    }

    /// Luật 3: câu chứng minh hợp lệ, `status` là `paired`.
    private mutating func proved(
        _ reply: NodeProveReply, at target: NodeMasterEndpoint, candidate: Bool, now: TimeInterval
    ) {
        if reply.term < highestTerm {
            // Máy chính cũ: không theo.
            if !candidate {
                staleMaster(reply.term, now: now)
            }
            return
        }
        if candidate {
            // Đang có luồng tới địa chỉ khác: chỉ sang khi nhiệm kỳ cao hơn (máy dự phòng vừa nhận quyền).
            let current = proven?.term ?? highestTerm
            guard reply.term > current || stream == nil else {
                return
            }
            cancelRequests()
        }
        if savedMasterID == nil {
            savedMasterID = reply.masterID
        }
        endpoint = target
        proven = Proven(
            host: target.host, port: target.port, masterID: reply.masterID, term: reply.term, epoch: reply.epoch)
        legacyAddress = nil
        unverifiedAttempt = 0
        if !secured {
            secured = true
            out.append(.masterSecured)
        }
        raiseTerm(to: reply.term)
        connect(now: now, quiet: isReconnecting)
    }

    /// Luật 7: không chứng minh được. Giữ mã, giữ hình, tìm tiếp.
    private mutating func unverified(
        _ target: NodeMasterEndpoint, reason: NodeMasterUnverified, candidate: Bool, now: TimeInterval
    ) {
        distrusted.removeAll { $0.until <= now || ($0.host == target.host && $0.port == target.port) }
        distrusted.append((target.host, target.port, now + Self.distrustTime))
        if distrusted.count > Self.maxDistrusted {
            distrusted.removeFirst(distrusted.count - Self.maxDistrusted)
        }
        unverifiedAt = unverifiedAt.filter { now - $0 < Self.unverifiedWindow } + [now]
        if unverifiedAt.count > 99 {
            unverifiedAt.removeFirst(unverifiedAt.count - 99)
        }
        reportSoon(now: now)
        guard !candidate else {
            return
        }
        if let proven, proven.host == target.host, proven.port == target.port {
            self.proven = nil
        }
        out.append(.masterUnverified(reason))
        let delay = Self.unverifiedRetry[min(unverifiedAttempt, Self.unverifiedRetry.count - 1)]
        unverifiedAttempt += 1
        out.append(.browse)
        scheduleReconnect(after: delay, now: now)
    }

    /// Luật 6: `401` hay luồng bị từ chối. Ở chế độ cũ xoá mã như trước; có xác minh thì chỉ bỏ lần chứng minh và hỏi
    /// lại (máy lạ trả `401` không xoá được mã của máy con).
    private mutating func rejectedByMaster(now: TimeInterval) {
        if legacyAddress != nil, proven == nil {
            credentialsRejected(now: now)
            return
        }
        proven = nil
        closeStream()
        scheduleReconnect(after: nil, now: now)
    }

    private mutating func scheduleReconnect(after: TimeInterval?, now: TimeInterval) {
        // Có độ trễ phát thì người xem còn thấy nốt phần đã nhận rồi mới đứng hình (TM.16).
        goOffline(keepsPlayout: playoutSlew.isActive(at: now) && token != nil)
        checkUplinkHold(now: now)
        guard token != nil else {
            beginPairing(newCode: false, now: now)
            return
        }
        reconnectAttempt += 1
        if reconnectAttempt % Self.rediscoverAttempts == 0 {
            if let term = endpoint?.term, term > highestTerm {
                // TM.11: máy quảng bá nhiệm kỳ cao hơn mà không nối được: đừng bỏ rơi máy chủ còn sống.
                endpoint?.term = nil
            }
            // C5: máy chủ có thể đã đổi địa chỉ (DHCP cấp sau, chuyển Wi-Fi sang dây): hỏi Bonjour lại thay vì thử mãi
            // địa chỉ cũ.
            out.append(.browse)
        }
        setPhase(.reconnecting(attempt: reconnectAttempt))
        let delay = after ?? reconnect.nextDelay()
        arm(.reconnect, after: delay)
    }

    private mutating func goOffline(keepsPlayout: Bool = false) {
        // Mất máy chủ, bị thu hồi, đổi phiên bản: cảnh đang giữ áp ngay (``NodeApplySchedule/flush()``).
        if !keepsPlayout {
            flushPlayout()
        }
        disarm(.silence)
        disarm(.clock)
        disarm(.report)
        reportDeadline = nil
        // Đứt lại trước khi có cảnh: giữ Trang chờ tới lần nối sau.
        leaveHoldingAt = nil
    }

    private mutating func closeStream() {
        freshResyncPending = false
        if let current = stream {
            out.append(.closeStream(current.id))
            stream = nil
        }
    }

    // MARK: - Hẹn giờ

    private mutating func timerFired(_ timer: NodeTimer, now: TimeInterval) {
        switch timer {
        case .pairPoll:
            guard case .pairing = phase, let requestID = pairRequestID else {
                return
            }
            send(.pairPoll, method: "GET", path: "/node/pair/" + requestID.uuidString, now: now)
        case .pairRetry:
            if token != nil {
                connect(now: now)
            } else {
                beginPairing(newCode: false, now: now)
            }
        case .reconnect:
            checkUplinkHold(now: now)
            if token != nil {
                connect(now: now)
            } else {
                beginPairing(newCode: false, now: now)
            }
        case .clock:
            sendClock(now: now)
        case .report:
            reportDeadline = nil
            sendReport(now: now)
            if manifestWanted != nil {
                fetchManifest(now: now)
            }
        case .apply:
            applyArmedAt = nil
            let due = applySchedule.takeDue(now: now)
            for scene in due {
                present(scene)
            }
            releasePlayout(now: now)
            rearmApply(now: now)
            if !due.isEmpty {
                reportSoon(now: now)
            }
        case .holding:
            holdingTimerFired(now: now)
        case .silence:
            guard let current = stream else {
                return
            }
            let quiet = now - current.lastActivity
            if quiet >= Self.silenceLimit {
                closeStream()
                scheduleReconnect(after: nil, now: now)
            } else {
                arm(.silence, after: Self.silenceLimit - quiet)
            }
        }
    }

    /// Đưa một cảnh ra vẽ và ghi `revision` đã vẽ của kênh.
    private mutating func present(_ scene: NodePresentedScene) {
        shownRevisions[scene.channel] = scene.revision
        out.append(.present(scene))
    }

    /// Áp ngay mọi cảnh đang giữ (luật 4 của ``NodeApplySchedule``).
    private mutating func flushHeld() {
        let scenes = applySchedule.flush()
        for scene in scenes {
            present(scene)
        }
        if applyArmedAt != nil {
            applyArmedAt = nil
            disarm(.apply)
        }
    }

    /// Hẹn giờ `.apply` theo mốc sớm nhất đang chờ; hết cảnh chờ thì huỷ.
    private mutating func rearmApply(now: TimeInterval) {
        guard let next = nextPlayoutDue else {
            if applyArmedAt != nil {
                applyArmedAt = nil
                disarm(.apply)
            }
            return
        }
        // Độ trễ đang trượt làm mốc nhích dần: chỉ hẹn lại khi lệch đáng kể.
        if let armed = applyArmedAt, abs(armed - next) < (playoutSlew.isActive(at: now) ? 0.0005 : .ulpOfOne) {
            return
        }
        applyArmedAt = next
        arm(.apply, after: next - now)
    }

    private mutating func arm(_ timer: NodeTimer, after: TimeInterval) {
        armed.insert(timer)
        out.append(.setTimer(timer, after: max(after, 0)))
    }

    private mutating func disarm(_ timer: NodeTimer) {
        if armed.remove(timer) != nil {
            out.append(.cancelTimer(timer))
        }
    }

    // MARK: - Đồng hồ, báo cáo, Danh sách cần có, cảnh

    private var isOnline: Bool { stream?.open == true }

    private var isReconnecting: Bool {
        if case .reconnecting = phase {
            return true
        }
        return false
    }

    private mutating func sendClock(now: TimeInterval) {
        guard isOnline else {
            return
        }
        dropStale(where: { if case .clock = $0 { true } else { false } }, now: now)
        guard !hasInFlight(where: { if case .clock = $0 { true } else { false } }) else {
            return
        }
        let body = NodeCoding.encodeLine(NodeClockRequest(t1: now)) ?? "{}"
        send(.clock(t1: now), method: "POST", path: "/node/clock", body: body, now: now)
    }

    private mutating func clockResponded(t1: Double, status: Int, body: String, now: TimeInterval) {
        if status == 200, let reply = NodeCoding.decode(NodeClockReply.self, from: body), abs(reply.t1 - t1) < 1e-9 {
            let sample = ClockSample(t1: t1, t2: reply.t2, t3: reply.t3, t4: now)
            clock.add(sample)
            // Trả lời tới sau hạn là mất, kể cả khi thời gian nằm ở phía máy chủ.
            if now - t1 > NodeLinkMeter.timeout {
                linkMeter.lost()
            } else {
                linkMeter.answered(roundTrip: sample.roundTrip)
            }
        }
        if isOnline {
            arm(.clock, after: clock.nextSampleDelay())
        }
    }

    /// Có thay đổi đáng kể: gửi báo cáo ngay, hoặc ngay khi được (cách lần trước ít nhất `minReportGap`).
    private mutating func reportSoon(now: TimeInterval) {
        guard isOnline else {
            return
        }
        if hasInFlight(where: { $0 == .report }) {
            reportDirty = true
            return
        }
        let earliest = (lastReportAt ?? -.infinity) + Self.minReportGap
        if now >= earliest {
            sendReport(now: now)
        } else if reportDeadline.map({ earliest < $0 }) ?? true {
            reportDeadline = earliest
            arm(.report, after: earliest - now)
        }
    }

    private mutating func sendReport(now: TimeInterval) {
        guard isOnline else {
            return
        }
        dropStale(where: { $0 == .report }, now: now)
        if hasInFlight(where: { $0 == .report }) {
            reportDirty = true
        } else {
            var report = gate.makeReport(
                nodeID: nodeID, app: app, displays: displays, missingFonts: missingFonts, clock: clock,
                health: health, media: mediaReport)
            // TM.12: chỉ khi ứng dụng đã báo công tắc (máy chưa bao giờ báo thì báo cáo giữ như cũ).
            report.cameraShare = cameraShare
            report.setCameras(cameraShare == .on ? cameras : nil)
            report.programAudio = programAudioReport
            report.setUnverifiedMasters(unverifiedCount(now: now))
            // TM.14: máy nội bộ không gửi, báo cáo giữ như cũ.
            report.link = link == .far ? linkMeter.stats(now: now) : nil
            if link == .far {
                report.awake = awake
                report.holding = holdingReport(now: now)
                report.presenting = presenting
                report.decode = decode
                report.setInputs(receivedInputs.isEmpty ? nil : receivedInputs)
            }
            // `applied` chỉ tính cảnh đã thật sự lên màn: kênh có cảnh đang giữ báo `revision` đã vẽ trước đó.
            for channel in applySchedule.heldChannels where !channel.isPrivate {
                report.applied[channel.target] = shownRevisions[channel]
            }
            if let body = NodeCoding.encodeLine(report) {
                lastReportAt = now
                reportDirty = false
                send(.report, method: "POST", path: "/node/report", body: body, now: now)
            }
        }
        reportDeadline = now + Self.reportInterval
        arm(.report, after: Self.reportInterval)
    }

    private mutating func fetchManifest(now: TimeInterval) {
        guard isOnline, !hasInFlight(where: { $0 == .manifest }) else {
            return
        }
        send(.manifest, method: "GET", path: "/node/manifest", now: now)
    }

    private mutating func sceneSnapshot(_ body: String, now: TimeInterval) {
        guard let snapshot = NodeCoding.decode(LenientSnapshot.self, from: body) else {
            return
        }
        // TM.16: trước cảnh, để cảnh chờ đúng mốc (máy chủ bản cũ không có khoá này).
        if let playout = snapshot.playout {
            receivePlayout(playout, now: now)
        }
        for entry in snapshot.scenes {
            let json: String
            if let envelope = entry.envelope, let line = NodeCoding.encodeLine(envelope) {
                json = line
            } else if let header = entry.header, let line = NodeCoding.encodeLine(header) {
                // Cảnh không đọc được: đưa phần đầu qua cổng để đếm "khác phiên bản".
                json = line
            } else {
                json = "{}"
            }
            scene(json, now: now)
        }
        // TM.10: sau `resync` lấy lại phụ đề hiện tại (máy chủ bản cũ không có khoá này).
        if let captions = snapshot.captions {
            receiveCaptions(captions, now: now)
        }
        // TM.8: phụ đề các kênh riêng (máy chủ bản cũ không có khoá này).
        for captions in snapshot.lookCaptions where captions.look != nil {
            receiveCaptions(captions, now: now)
        }
        // TM.9: danh sách nguồn chuyển tiếp hiện tại (máy chủ bản cũ không có khoá này).
        if let inputs = snapshot.inputs {
            emitInputs(inputs)
        }
        // TM.12: camera máy chủ đang cần từ máy này (máy chủ bản cũ không có khoá này).
        if let uplinks = snapshot.uplinks {
            emitUplinks(uplinks)
        }
        // TM.13: nhạc nền hiện tại (máy chủ bản cũ không có khoá này).
        if let audio = snapshot.audio {
            receiveAudio(audio, now: now)
        }
        // TM.15: tiếng chương trình hiện tại (máy chủ bản cũ không có khoá này).
        if let programAudio = snapshot.programAudio {
            emitProgramAudio(programAudio)
        }
        // TM.11: chỉ máy dự phòng có hai khoá này; ảnh chụp giữ nguyên byte, không mã hoá lại.
        if assignment.standby {
            if let notice = snapshot.standby {
                out.append(.standby(.notice(notice)))
            }
            let bytes = Array(body.utf8)
            if let raw = StandbyJSON.fields(bytes)?["standbyState"],
                let state = StandbyStateEnvelope(bytes: bytes[raw])
            {
                receiveStandbyState(state)
            }
        }
    }

    private mutating func mediaChanged(_ newSet: Set<MediaID>, plan: NodeMediaReport?, now: TimeInterval) {
        let added = newSet.subtracting(available).sorted()
        available = newSet
        var changed = plan != mediaReport
        mediaReport = plan
        for id in added {
            for presented in gate.mediaArrived(id, hasMedia: { newSet.contains($0) }) {
                if applySchedule.refresh(presented) {
                    // Cảnh đang chờ mốc: thay nội dung, vẽ đúng mốc.
                    continue
                }
                present(presented)
                changed = true
            }
        }
        if changed {
            reportSoon(now: now)
        }
    }

    // MARK: - Yêu cầu

    private mutating func makeID() -> NodeRequestID {
        nextRequest += 1
        return NodeRequestID(nextRequest)
    }

    private func hasInFlight(where match: (Purpose) -> Bool) -> Bool {
        inFlight.values.contains { match($0.purpose) }
    }

    /// Bỏ yêu cầu cùng loại đã chờ quá ``requestTimeout(_:)``.
    private mutating func dropStale(where match: (Purpose) -> Bool, now: TimeInterval) {
        for id in inFlight.keys.sorted() {
            guard let request = inFlight[id], match(request.purpose), now - request.sentAt >= Self.requestTimeout(link)
            else {
                continue
            }
            inFlight[id] = nil
            out.append(.cancelRequest(id))
            if case .clock = request.purpose {
                linkMeter.lost()
            }
        }
    }

    private mutating func send(_ purpose: Purpose, method: String, path: String, body: String = "", now: TimeInterval) {
        guard let endpoint else {
            return
        }
        if inFlight.count >= Self.maxInFlight {
            let sorted = inFlight.keys.sorted()
            if let victim = sorted.first(where: { inFlight[$0]?.purpose.droppable == true }) {
                inFlight[victim] = nil
                out.append(.cancelRequest(victim))
            } else if purpose.droppable {
                return
            } else if let oldest = sorted.first {
                inFlight[oldest] = nil
                out.append(.cancelRequest(oldest))
            }
        }
        var headers: [String: String] = [:]
        if purpose != .pair, purpose != .pairPoll {
            // TM.19: không có yêu cầu mang mã nào tới địa chỉ chưa chứng minh.
            guard let token = authorizedToken else {
                return
            }
            headers["Authorization"] = "Bearer " + token
        }
        if !body.isEmpty {
            headers["Content-Type"] = "application/json"
        }
        if purpose == .scene, acceptsLooks {
            headers[NodeChannel.header] = NodeChannel.headerValue
        }
        let id = makeID()
        inFlight[id] = InFlight(purpose: purpose, sentAt: now)
        out.append(
            .request(
                NodeRequest(id: id, endpoint: endpoint, method: method, path: path, headers: headers, body: body)))
    }

    private mutating func responded(
        _ request: InFlight,
        status: Int,
        headers: [String: String],
        body: String,
        now: TimeInterval
    ) {
        if case .prove(let nonce, let target, let candidate) = request.purpose {
            proveResponded(
                nonce: nonce, endpoint: target, candidate: candidate, status: status, headers: headers, body: body,
                now: now)
            return
        }
        if status == 401, request.purpose != .pair, request.purpose != .pairPoll {
            if token != nil {
                rejectedByMaster(now: now)
            }
            return
        }
        switch request.purpose {
        case .pair:
            guard case .pairing = phase else {
                return
            }
            pairResponded(status: status, headers: headers, body: body, now: now)
        case .pairPoll:
            guard case .pairing = phase else {
                return
            }
            pollResponded(status: status, body: body, now: now)
        case .clock(let t1):
            clockResponded(t1: t1, status: status, body: body, now: now)
        case .report:
            if reportDirty {
                reportSoon(now: now)
            }
        case .manifest:
            guard status == 200, let manifest = NodeCoding.decode(MediaManifest.self, from: body) else {
                return
            }
            if manifestWanted.map({ manifest.version >= $0 }) ?? true {
                manifestWanted = nil
            }
            if manifest.version != manifestVersion {
                manifestVersion = manifest.version
                out.append(.manifestReceived(manifest))
            }
        case .scene:
            if status == 200 {
                sceneSnapshot(body, now: now)
            }
            reopenAfterOldResync(now: now)
        case .prove:
            break
        }
    }

    private mutating func failed(_ purpose: Purpose, now: TimeInterval) {
        switch purpose {
        case .pair:
            if case .pairing = phase {
                arm(.pairRetry, after: reconnect.nextDelay())
            }
        case .pairPoll:
            if case .pairing = phase {
                arm(.pairPoll, after: Self.pairPollInterval)
            }
        case .clock:
            linkMeter.lost()
            if isOnline {
                arm(.clock, after: clock.nextSampleDelay())
            }
        case .report, .manifest:
            // Báo cáo gửi lại ở nhịp kế; Danh sách cần có lấy lại ở nhịp báo cáo kế.
            break
        case .scene:
            // Cảnh: `resync` sau sẽ hỏi lại; lời chào đầy đủ cũng có cảnh.
            reopenAfterOldResync(now: now)
        case .prove(_, _, let candidate):
            // Luật 9: lỗi mạng, hết hạn là nối không được, theo nhịp nối lại.
            if !candidate, token != nil, stream == nil {
                scheduleReconnect(after: nil, now: now)
            }
        }
    }

    // MARK: - Chung

    private mutating func setPhase(_ next: NodeClientPhase) {
        if next != phase {
            phase = next
            out.append(.phaseChanged(next))
        }
    }

    static func lowercased(_ headers: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in headers {
            result[key.lowercased()] = value
        }
        return result
    }

    /// `Retry-After` (giây) trong khoảng 0 đến 120; thiếu hay hỏng thì `fallback`.
    static func retryAfter(_ headers: [String: String], default fallback: TimeInterval) -> TimeInterval {
        guard let text = headers["retry-after"]?.trimmingCharacters(in: .whitespaces), let value = Double(text),
            value.isFinite
        else {
            return fallback
        }
        return min(max(value, 0), maxRetryAfter)
    }
}

/// Thân `GET /node/scene` đọc khoan dung: một cảnh hỏng (khác bản) không làm mất các cảnh khác.
private struct LenientSnapshot: Decodable {
    struct Entry: Decodable {
        var envelope: NodeSceneEnvelope?
        var header: NodeSceneHeader?

        init(from decoder: any Decoder) throws {
            envelope = try? NodeSceneEnvelope(from: decoder)
            header = try? NodeSceneHeader(from: decoder)
        }
    }

    var scenes: [Entry]
    /// TM.10: khoá vắng hay hỏng là không có.
    var captions: NodeCaptions?
    /// TM.9: khoá vắng hay hỏng là không có.
    var inputs: NodeInputs?
    /// TM.8: khoá vắng hay hỏng là rỗng.
    var lookCaptions: [NodeCaptions]
    /// TM.12: khoá vắng hay hỏng là không có.
    var uplinks: NodeUplinks?
    /// TM.13: khoá vắng hay hỏng là không có.
    var audio: NodeAudio?
    /// TM.15: khoá vắng hay hỏng là không có.
    var programAudio: NodeProgramAudio?
    /// TM.16: khoá vắng hay hỏng là không có.
    var playout: NodePlayout?
    /// TM.11: khoá vắng hay hỏng là không có.
    var standby: StandbyNotice?

    private enum CodingKeys: String, CodingKey {
        case scenes
        case standby
        case captions
        case inputs
        case lookCaptions
        case uplinks
        case audio
        case programAudio
        case playout
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scenes = try container.decode([Entry].self, forKey: .scenes)
        captions = (try? container.decodeIfPresent(NodeCaptions.self, forKey: .captions)) ?? nil
        inputs = (try? container.decodeIfPresent(NodeInputs.self, forKey: .inputs)) ?? nil
        lookCaptions = ((try? container.decodeIfPresent([NodeCaptions].self, forKey: .lookCaptions)) ?? nil) ?? []
        uplinks = (try? container.decodeIfPresent(NodeUplinks.self, forKey: .uplinks)) ?? nil
        audio = (try? container.decodeIfPresent(NodeAudio.self, forKey: .audio)) ?? nil
        programAudio = (try? container.decodeIfPresent(NodeProgramAudio.self, forKey: .programAudio)) ?? nil
        playout = (try? container.decodeIfPresent(NodePlayout.self, forKey: .playout)) ?? nil
        standby = (try? container.decodeIfPresent(StandbyNotice.self, forKey: .standby)) ?? nil
    }
}

/// Chỉ các mốc giờ của một sự kiện `scene` (TM.16).
private struct NodeSceneTiming: Decodable {
    var sentAt: Date
    var applyAt: Date?
}

/// Chỉ khoá `look` của một gói `captions`, để gộp gói theo kênh trong một khối byte (TM.8).
private struct NodeCaptionsKey: Decodable {
    var look: UUID?

    private enum CodingKeys: String, CodingKey {
        case look
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        look = (try? container.decodeIfPresent(UUID.self, forKey: .look)) ?? nil
    }
}
