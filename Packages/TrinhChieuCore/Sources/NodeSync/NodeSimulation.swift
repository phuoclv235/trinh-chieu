import CoreModel
import Foundation
import LocalWeb

/// Kết quả một lần chạy `NodeSimulation`.
public struct NodeSimulationResult: Sendable {
    /// Dòng quan sát được, mỗi dòng một sự kiện, có mốc giờ giả (stdout của `node-replay`).
    public var lines: [String]
    /// Thống kê cuối (stderr của `node-replay`).
    public var stats: [String]
    /// Bất biến bị vi phạm (rỗng là đạt).
    public var violations: [String]
    public var nodes: [NodeSimulationNode]
    /// `epoch` của máy chủ lúc kết thúc.
    public var epoch: UUID
    /// Đã soát bất biến "lặng 3 giây thì mọi máy con `online` vẽ đúng cảnh mới nhất" (kịch bản kết thúc đủ lặng).
    public var checkedSettled: Bool
}

/// Tình trạng cuối của một máy con trong mô phỏng.
public struct NodeSimulationNode: Sendable {
    public var name: String
    public var phase: NodeClientPhase
    public var assignment: NodeAssignment
    public var latencyMs: Double
    public var jitterMs: Double
    /// Độ lệch ước lượng trừ độ lệch thật (giây); `nil` khi chưa có ước lượng.
    public var clockError: TimeInterval?
    /// Thời gian khứ hồi nhanh nhất trong cửa sổ ước lượng.
    public var fastestRoundTrip: TimeInterval?
    /// Cảnh đang vẽ theo Đầu ra đích (kênh chung).
    public var presented: [OutputTarget: NodePresentedScene]
    /// Cảnh đang vẽ theo kênh, kể cả kênh riêng (TM.8).
    public var presentedChannels: [NodeChannel: NodePresentedScene] = [:]
    /// Lệch mốc phát (mili giây, lúc vẽ trừ mốc của máy chủ trừ độ trễ phát) của từng cảnh vẽ khi có độ trễ (TM.16).
    public var playoutLags: [Double] = []
}

/// Bộ sinh số có hạt giống (SplitMix64) cho mô phỏng: tất định, cùng hạt giống cùng dãy số.
struct NodeSimRandom: Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Số trong [0, 1).
    mutating func unit() -> Double {
        Double(next() >> 11) / Double(UInt64(1) << 53)
    }
}

/// Nguồn số có khoá, cho các hàm `@Sendable` mà `NodeRegistry`, `NodeClient` cần (mô phỏng chạy một luồng).
final class NodeSimSource: @unchecked Sendable {
    private let lock = NSLock()
    private var random: NodeSimRandom
    private var counter: UInt64 = 0

    init(seed: UInt64) {
        random = NodeSimRandom(seed: seed)
    }

    func next() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return random.next()
    }

    func bytes(_ count: Int) -> [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        return (0..<max(count, 0)).map { _ in UInt8(truncatingIfNeeded: random.next()) }
    }

    /// UUID đếm: 00000000-0000-0000-0000-000000000001, ...
    func uuid() -> UUID {
        lock.lock()
        defer { lock.unlock() }
        counter += 1
        return NodeSimulation.countedUUID(prefix: "00000000", counter)
    }
}

/// Đồng hồ giả của máy chủ (cho `SSEFanout` và mốc `t3`).
final class NodeSimClock: @unchecked Sendable {
    private let lock = NSLock()
    private var seconds: TimeInterval = 0

    var time: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return seconds
    }

    var date: Date { Date(timeIntervalSince1970: NodeSimulation.masterBase + time) }

    func set(_ value: TimeInterval) {
        lock.lock()
        seconds = value
        lock.unlock()
    }
}

/// Việc bộ nhận camera máy con của mô phỏng ra (gom có khoá để in theo thứ tự, TM.12).
final class NodeSimUplinkLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [(InputSourceID, NodeUplinkReceiverState.Action)] = []

    func add(_ id: InputSourceID, _ action: NodeUplinkReceiverState.Action) {
        lock.withLock { items.append((id, action)) }
    }

    func take() -> [(InputSourceID, NodeUplinkReceiverState.Action)] {
        lock.withLock {
            let all = items
            items = []
            return all
        }
    }
}

/// Mô phỏng một máy chủ thật trong bộ nhớ (`NodeRegistry`, `NodeHub`, `NodeRouter`) và nhiều `NodeClient`, với đồng
/// hồ giả và hàng sự kiện theo thời gian (giai đoạn 2b, TM.4). Lõi của công cụ `node-replay` và test vòng kín.
///
/// Yêu cầu của máy con được ghi thành byte HTTP rồi đọc lại bằng `HTTPRequestParser` trước khi vào bảng đường; luồng
/// SSE của hub được ghi thành byte rồi đưa vào `NodeClient` qua `streamBytes`. Mỗi máy con có đồng hồ đơn điệu lệch
/// riêng và đường nối có trễ, nhiễu (hạt giống), có thể đứt. Sự kiện trùng giờ chạy theo số thứ tự thêm vào: cùng kịch
/// bản và hạt giống cho cùng kết quả từng byte. Không đụng mạng, không ngủ, không đọc đồng hồ thật.
public actor NodeSimulation {
    /// Giờ máy chủ lúc mô phỏng bắt đầu (giây từ 1970).
    public static let masterBase: TimeInterval = 1_800_000_000
    /// Đồng hồ đơn điệu của máy con lúc bắt đầu, trước khi cộng độ lệch.
    public static let nodeUptimeBase: TimeInterval = 1000
    public static let masterID = UUID(uuidString: "DDDDDDDD-0000-0000-0000-000000000004") ?? UUID()
    public static let masterName = "Máy chủ"
    public static let endpoint = NodeMasterEndpoint(
        masterID: masterID, name: masterName, host: "192.168.1.20", port: 8717)
    /// Lặng chừng này giây cuối kịch bản thì soát bất biến "vẽ đúng cảnh mới nhất".
    public static let settleTime: TimeInterval = 3
    /// Lỗi tức thời của đường nối (máy biết ngay cáp rút, máy chủ tắt).
    static let instantFailure: TimeInterval = 0.001
    static let tickInterval: TimeInterval = 1
    /// Gói của luồng bị mất tới trễ thêm chừng này (TCP gửi lại, TM.14).
    static let retransmitDelay: TimeInterval = 0.2
    static let appInfo = NodeAppInfo(version: "1.0", build: "100")

    enum Kind: Sendable {
        case script(Int)
        case client(Int, NodeClientEvent, link: Int)
        case arrive(Int, NodeRequest, stream: Bool, link: Int, generation: Int)
        case timer(Int, NodeTimer, token: Int)
        case tick
        /// TM.12: yêu cầu `POST /node/uplink/<id>` của máy con tới máy chủ.
        case uplinkArrive(Int, InputSourceID, link: Int, generation: Int)
        /// TM.12: máy con nhận kết quả kết nối gửi camera (`101`, mã lỗi, hay `nil` khi đứt).
        case uplinkResult(Int, InputSourceID, status: Int?, retryAfter: TimeInterval?, link: Int)
        /// TM.12: hẹn giờ của ``NodeUplinkSenderState`` trên máy con.
        case uplinkTick(Int, token: Int)
        /// TM.15: đường `GET /node/program-audio` của máy con; `attempt` là lần mở (việc của lần mở cũ bị bỏ).
        case programAudioArrive(Int, link: Int, generation: Int, attempt: Int)
        case programAudioResult(Int, status: Int?, retryAfter: TimeInterval?, link: Int, attempt: Int)
        case programAudioBytes(Int, Data, link: Int, attempt: Int)
        case programAudioTick(Int, token: Int)
        /// TM.11: nhịp xét của máy dự phòng, sự kiện tới bộ nhận quyền của nó, yêu cầu `/node/standby/…` của nó, và lúc máy
        /// chính cũ dò xong các máy chủ khác.
        case standbyTick(Int)
        case takeover(Int, TakeoverPolicy.Event)
        case standbyArrive(Int, NodeRequest, StandbyCall, link: Int, generation: Int)
        case standbyResult(Int, StandbyCall, status: Int?, body: Data, link: Int)
        case masterProbed
    }

    struct Entry: Sendable {
        var time: TimeInterval
        var seq: Int
        var kind: Kind

        func before(_ other: Entry) -> Bool {
            time < other.time || (time == other.time && seq < other.seq)
        }
    }

    /// Hàng sự kiện min-heap theo (giờ, số thứ tự).
    struct Queue: Sendable {
        private var heap: [Entry] = []

        var isEmpty: Bool { heap.isEmpty }
        var first: Entry? { heap.first }

        mutating func push(_ entry: Entry) {
            heap.append(entry)
            var child = heap.count - 1
            while child > 0 {
                let parent = (child - 1) / 2
                guard heap[child].before(heap[parent]) else {
                    break
                }
                heap.swapAt(child, parent)
                child = parent
            }
        }

        mutating func pop() -> Entry? {
            guard !heap.isEmpty else {
                return nil
            }
            heap.swapAt(0, heap.count - 1)
            let top = heap.removeLast()
            var parent = 0
            while true {
                let left = parent * 2 + 1
                let right = left + 1
                var smallest = parent
                if left < heap.count, heap[left].before(heap[smallest]) {
                    smallest = left
                }
                if right < heap.count, heap[right].before(heap[smallest]) {
                    smallest = right
                }
                guard smallest != parent else {
                    break
                }
                heap.swapAt(parent, smallest)
                parent = smallest
            }
            return top
        }
    }

    final class SimNode {
        let name: String
        let index: Int
        let nodeID: NodeID
        var client: NodeClient
        let displays: [NodeDisplay]
        let skew: Double
        var latency: Double
        let jitter: Double
        var random: NodeSimRandom
        var linkUp = true
        /// Tăng mỗi lần đứt: mọi việc đang trên đường của lần nối cũ bị bỏ.
        var link = 0
        var available = Set<MediaID>()
        var manifest: MediaManifest?
        var shownCode: String?
        var timerTokens: [NodeTimer: Int] = [:]
        /// Yêu cầu (không phải luồng) chưa có kết quả.
        var pending = Set<NodeRequestID>()
        var cancelled = Set<NodeRequestID>()
        var streamRequest: NodeRequestID?
        var streamOpened = false
        var subscription: NodeHub.Subscription?
        var subscriptionGeneration = 0
        /// Byte luồng tới theo thứ tự (TCP): lần giao sau không sớm hơn lần trước.
        var streamDeliveredAt: TimeInterval = 0
        /// C6: thân sự kiện trạng thái (vai, tuỳ chọn, Ảnh thử, Danh sách) cuối cùng tới được máy con, cho bất biến cuối.
        var stateEvents: [String: String] = [:]
        /// Bước `stall`: máy con không đọc luồng tới lúc này (hàng ở máy chủ dồn lên).
        var stalledUntil = -Double.infinity
        var presented: [NodeChannel: NodePresentedScene] = [:]
        var warnings = ""
        /// TM.12: camera đang cắm, phía gửi, kết nối gửi camera đang mở (phía máy chủ của kết nối).
        var cameraKeys = Set<String>()
        var sender = NodeUplinkSenderState()
        var uplinkTickToken = 0
        var uplinkSessions: [InputSourceID: NodeUplinkSession] = [:]
        /// TM.15: đường tiếng chương trình của máy con, bộ nhận, và hàng chờ của nó ở máy chủ.
        var programAudio = NodeProgramAudioSubscription()
        var programAudioReceiver = NodeProgramAudioReceiver()
        var programAudioOutbox: NodeProgramAudioOutbox?
        var programAudioAttempt = 0
        var programAudioDeliveredAt: TimeInterval = 0
        var programAudioTickToken = 0
        var programAudioState: NodeProgramAudioReport.State?
        /// TM.14: đường nối và phần trăm mất gói.
        var linkKind = NodeLink.lan
        var loss = 0.0
        var playoutLags: [Double] = []
        /// TM.18: đang hiện Trang chờ.
        var isHolding = false
        /// TM.17: đường có sức chứa (bước `far-cap`) và các nguồn đang mở.
        var farLink: NodeSimFarLink?
        var farInputs = NodeSimFarInputs()
        /// TM.11: phần máy dự phòng; `nil` ở máy con thường.
        var standby: SimStandby?
        /// Đã nhận quyền: máy này không còn là máy con.
        var retired = false
        /// Địa chỉ máy chủ mà máy này không tới được (bước `split`); gói mất, không bị từ chối.
        var cutFrom: String?

        init(
            name: String,
            index: Int,
            client: NodeClient,
            displays: [NodeDisplay],
            skew: Double,
            latency: Double,
            jitter: Double,
            random: NodeSimRandom
        ) {
            self.name = name
            self.index = index
            self.nodeID = client.nodeID
            self.client = client
            self.displays = displays
            self.skew = skew
            self.latency = latency
            self.jitter = jitter
            self.random = random
        }

        var address: String { linkKind == .far ? "10.8.0.\(10 + index)" : "192.168.1.\(100 + index)" }

        /// Bên gọi như `NodeBridge` dựng ở máy chủ thật.
        var peer: NodePeer { NodePeer(address: address, isLocal: true, link: linkKind) }

        /// Một gói có mất không; không đặt `loss` thì không rút số ngẫu nhiên (kịch bản cũ giữ nguyên từng byte).
        func isLost() -> Bool {
            loss > 0 && random.unit() * 100 < loss
        }
    }

    /// Máy chủ kia, còn chạy sau khi máy dự phòng đã nhận quyền (TM.11). Máy chủ có nhiệm kỳ cao nhất luôn là
    /// `registry`, `hub`, `router`.
    struct Rival {
        var hub: NodeHub
        var router: NodeRouter
        var generation: Int
        var endpoint: NodeMasterEndpoint
    }

    private let steps: [NodeScriptStep]
    private let seed: UInt64
    private let clock: NodeSimClock
    private let source: NodeSimSource
    private var queue = Queue()
    private var seq = 0
    private var now: TimeInterval = 0
    private var nodes: [SimNode] = []
    private var lines: [String] = []
    private var violations: [String] = []

    private var registry: NodeRegistry
    private var hub: NodeHub
    private var router: NodeRouter
    private var generation = 1
    private var serverUp = true
    /// Địa chỉ của máy chủ, máy chủ kia (TM.11), các máy mất điện (không từ chối kết nối, chỉ im).
    private var masterEndpoint = NodeSimulation.endpoint
    private var rival: Rival?
    /// Máy lạ giả máy chủ (TM.19): địa chỉ riêng, cùng `masterID`, quảng bá nhiệm kỳ cao.
    private var impostor: NodeImpostorMode?
    static let impostorEndpoint = NodeMasterEndpoint(
        masterID: masterID, name: masterName, host: "192.168.1.66", port: 8717, term: 99)
    static let impostorGeneration = -19
    private var silentHosts = Set<String>()
    private var epochTerms: [UUID: Int] = [:]
    /// Nhiệm kỳ máy chính ban đầu còn giữ trên đĩa.
    private var oldTerm = 0
    private var standbyName: String?
    private var standbySeq: UInt64 = 0
    private var standbyNotice = StandbyNotice()
    /// Lúc luồng chính của máy chủ đứng (bước `beat-stall`).
    private var stalledAt: TimeInterval?
    /// Lần cuối mạng hay máy chủ đổi: sau ``settleTime`` thì mọi máy con phải theo máy có nhiệm kỳ cao nhất.
    private var topologyChangedAt: TimeInterval = 0
    private var manifest: MediaManifest?
    private var manifestVersion: UInt64 = 0
    private var scenes: [OutputTarget: RenderScene] = [:]
    /// Cảnh của kênh riêng đã đưa hub (TM.8); `revision` do hub đếm.
    private var lookScenes: [NodeChannel: RenderScene] = [:]
    /// Tên ngắn của Cảnh đầu ra riêng trong kịch bản, theo mã.
    private var lookNames: [UUID: String] = [:]
    private var published = false
    private var epochs: [UUID] = []
    /// "Đổi đồng khung" (TM.7b, bước `frame-sync`).
    private var frameSync = false
    private var hostFrameSync = NodeHostFrameSync()
    /// Mốc áp đã hẹn của cảnh mới nhất từng kênh (`epoch`, `revision`), để in độ lệch lúc máy con vẽ.
    private var scheduledApply: [NodeChannel: (epoch: UUID, revision: UInt64, at: Date)] = [:]
    /// TM.16: độ trễ phát đặt cho từng máy con, và mốc máy chủ (`applyAt`, không có thì giờ phát) của các cảnh gần đây.
    private var playouts: [String: Int] = [:]
    private var sentScenes: [NodeChannel: [(epoch: UUID, revision: UInt64, at: Date)]] = [:]
    /// TM.12: camera máy con máy chủ đang cần, kế hoạch gần nhất, bộ nhận.
    private var cameraDemands: [NodeScriptCameraDemand] = []
    /// Lớp Âm thanh của máy chủ (TM.13) và số lần phát (cho `playbackID` tất định).
    private var audio: NodeAudio?
    private var audioPlays: UInt64 = 0
    /// Tiếng chương trình (TM.15): công tắc, lựa chọn riêng theo tên máy con, bộ phát, giờ bộ nén mở.
    private var programAudio: NodeProgramAudio?
    private var audioSources: [String: NodeAudioSource] = [:]
    private var programAudioFanout = NodeProgramAudioFanout()
    private var encoderOpenedAt: TimeInterval?
    /// TM.18: Trang chờ đang đặt; LIVE (`nil` là kịch bản không có bước `live`, không ghi nhật ký) và sổ nhật ký (như tệp
    /// trên đĩa, còn qua lần máy chủ mở lại).
    private var holding: NodeHoldingPage?
    private var live: Bool?
    private var journals = NodeServiceJournalBook()
    /// TM.17: hồ sơ hình đường xa; chỉ chạy khi kịch bản có bước `far-cap`.
    private var farPlanner = NodeFarInputPlanner()
    private var farLevels = NodeSimFarLevels()
    private let inputFanout: NodeInputFanout
    private var uplinkPlan = NodeUplinkPlan()
    private var intake: NodeUplinkIntake
    private let uplinkLog = NodeSimUplinkLog()

    private var stats = Stats()

    struct Stats: Sendable {
        var events = 0
        var requests = 0
        var streamBytes = 0
        var presents = 0
        var reconnects = 0
    }

    /// `seed` thay hạt giống của kịch bản (bước `seed`), cho test chạy nhiều hạt giống.
    public init(steps: [NodeScriptStep], seed: UInt64? = nil) {
        self.steps = steps
        var scriptSeed: UInt64 = 1
        for step in steps {
            if case .seed(let value) = step.action {
                scriptSeed = value
                break
            }
        }
        let chosen = seed ?? scriptSeed
        self.seed = chosen
        let clock = NodeSimClock()
        let source = NodeSimSource(seed: chosen ^ 0x5EED)
        self.clock = clock
        self.source = source
        let epoch = Self.countedUUID(prefix: "EEEEEEEE", 1)
        epochs = [epoch]
        registry = NodeRegistry(
            masterID: Self.masterID, masterName: Self.masterName, randomBytes: { source.bytes($0) },
            makeUUID: { source.uuid() })
        hub = NodeHub(masterID: Self.masterID, masterName: Self.masterName, epoch: epoch, clock: { clock.date })
        router = NodeRouter(registry: registry, hub: hub, clock: { clock.date })
        let log = uplinkLog
        intake = NodeUplinkIntake(clock: { clock.time }, deliver: { log.add($0, $1) })
        inputFanout = NodeInputFanout(clock: { clock.time }, onKeyFrameRequest: { _ in })
        for target in OutputTarget.allCases {
            scenes[target] = RenderScene.empty(canvas: .fullHD)
        }
    }

    static func countedUUID(prefix: String, _ value: UInt64) -> UUID {
        let tail = String(value, radix: 16, uppercase: true)
        let text = prefix + "-0000-0000-0000-" + String(repeating: "0", count: max(12 - tail.count, 0)) + tail
        return UUID(uuidString: text) ?? UUID()
    }

    // MARK: - Chạy

    public func run() async -> NodeSimulationResult {
        var endTime: TimeInterval = 0
        var lastActivity: TimeInterval = 0
        for (index, step) in steps.enumerated() {
            schedule(step.at, .script(index))
            endTime = max(endTime, step.at)
            switch step.action {
            case .status, .end, .seed, .journal:
                break
            default:
                lastActivity = max(lastActivity, step.at)
            }
        }
        schedule(Self.tickInterval, .tick)
        while let entry = queue.first, entry.time <= endTime {
            _ = queue.pop()
            now = entry.time
            clock.set(now)
            stats.events += 1
            await handle(entry.kind)
        }
        now = endTime
        clock.set(now)
        let checked = endTime - lastActivity >= Self.settleTime
        if checked {
            await checkSettled()
        }
        checkJournals()
        return NodeSimulationResult(
            lines: lines, stats: statLines(), violations: violations, nodes: nodes.map(summary),
            epoch: hub.epoch, checkedSettled: checked)
    }

    private func schedule(_ time: TimeInterval, _ kind: Kind) {
        seq += 1
        queue.push(Entry(time: time, seq: seq, kind: kind))
    }

    private func handle(_ kind: Kind) async {
        switch kind {
        case .script(let index):
            await perform(steps[index])
        case .client(let index, let event, let link):
            let node = nodes[index]
            guard link == node.link else {
                return
            }
            switch event {
            case .response(let id, _, _, _), .requestFailed(let id):
                if node.streamRequest == id {
                    node.streamRequest = nil
                } else {
                    node.pending.remove(id)
                    if node.cancelled.remove(id) != nil {
                        return
                    }
                }
            case .streamOpened(let id):
                guard node.streamRequest == id else {
                    return
                }
                node.streamOpened = true
            case .streamClosed(let id):
                if node.streamRequest == id {
                    node.streamRequest = nil
                    node.streamOpened = false
                }
            case .streamBytes(_, let data):
                stats.streamBytes += data.count
            default:
                break
            }
            await deliver(index, event)
        case .arrive(let index, let request, let stream, let link, let generation):
            await arrive(index, request, stream: stream, link: link, generation: generation)
        case .timer(let index, let timer, let token):
            guard nodes[index].timerTokens[timer] == token else {
                return
            }
            await deliver(index, .timerFired(timer))
        case .tick:
            schedule(now + Self.tickInterval, .tick)
            await standbyUpkeep()
            if serverUp {
                await hub.sendKeepAlives()
                await pump()
                await noteWarnings()
                await uplinkUpkeep()
                programAudioFrame()
                await noteJournal()
                await farTick()
            }
        case .uplinkArrive(let index, let id, let link, let generation):
            await uplinkArrive(index, id, link: link, generation: generation)
        case .uplinkResult(let index, let id, let status, let retryAfter, let link):
            let node = nodes[index]
            guard link == node.link else {
                return
            }
            let actions: [NodeUplinkSenderState.Action]
            if status == 101 {
                log("\(node.name) gửi camera \(id.rawValue) về máy chủ")
                actions = node.sender.linkOpened(id, now: uptime(node))
            } else {
                log("\(node.name) gửi camera \(id.rawValue): " + (status.map { "máy chủ trả \($0)" } ?? "đứt kết nối"))
                actions = node.sender.linkFailed(id, status: status, retryAfter: retryAfter, now: uptime(node))
            }
            senderActions(actions, node: node)
        case .uplinkTick(let index, let token):
            let node = nodes[index]
            guard node.uplinkTickToken == token else {
                return
            }
            senderActions(node.sender.tick(now: uptime(node)), node: node)
        case .standbyTick(let index):
            schedule(now + Self.standbyTickInterval, .standbyTick(index))
            await takeover(index, .tick)
        case .takeover(let index, let event):
            await takeover(index, event)
        case .standbyArrive(let index, let request, let call, let link, let generation):
            await standbyArrive(index, request, call, link: link, generation: generation)
        case .standbyResult(let index, let call, let status, let body, let link):
            await standbyResult(index, call, status: status, body: body, link: link)
        case .masterProbed:
            await masterProbed()
        case .programAudioArrive(let index, let link, let generation, let attempt):
            await programAudioArrive(index, link: link, generation: generation, attempt: attempt)
        case .programAudioResult(let index, let status, let retryAfter, let link, let attempt):
            let node = nodes[index]
            guard link == node.link, attempt == node.programAudioAttempt else {
                return
            }
            if status == 200 {
                log("\(node.name) mở đường tiếng chương trình")
                node.programAudio.opened(now: uptime(node))
                await programAudioActions([], node: node)
            } else {
                log("\(node.name) đường tiếng chương trình: " + (status.map { "máy chủ trả \($0)" } ?? "đứt kết nối"))
                node.programAudio.failed(status: status, retryAfter: retryAfter, now: uptime(node))
                await programAudioActions([], node: node)
            }
        case .programAudioBytes(let index, let data, let link, let attempt):
            let node = nodes[index]
            guard link == node.link, attempt == node.programAudioAttempt else {
                return
            }
            await programAudioReceive(data, node: node)
        case .programAudioTick(let index, let token):
            let node = nodes[index]
            guard node.programAudioTickToken == token else {
                return
            }
            await programAudioActions(node.programAudio.tick(now: uptime(node)), node: node)
        }
    }

    private func deliver(_ index: Int, _ event: NodeClientEvent) async {
        let node = nodes[index]
        guard !node.retired else {
            return
        }
        let time = NodeClientTime(uptime: uptime(node))
        let effects = node.client.handle(event, now: time)
        await apply(effects, to: index)
    }

    private func uptime(_ node: SimNode) -> TimeInterval {
        Self.nodeUptimeBase + node.skew + now
    }

    private func delay(_ node: SimNode) -> TimeInterval {
        (node.latency + node.random.unit() * node.jitter) / 1000
    }

    private func log(_ text: String) {
        let stamp = String(format: "%.3f", now)
        lines.append(String(repeating: " ", count: max(8 - stamp.count, 0)) + stamp + " " + text)
    }

    // MARK: - Việc của máy con

    private func apply(_ effects: [NodeClientEffect], to index: Int) async {
        let node = nodes[index]
        for effect in effects {
            switch effect {
            case .browse:
                announce(to: node)
            case .request(let request):
                send(request, from: index, stream: false)
            case .openStream(let request):
                node.streamRequest = request.id
                node.streamOpened = false
                send(request, from: index, stream: true)
            case .closeStream(let id):
                if node.streamRequest == id {
                    node.streamRequest = nil
                    node.streamOpened = false
                }
                await dropSubscription(node)
            case .cancelRequest(let id):
                if node.pending.contains(id) {
                    node.cancelled.insert(id)
                }
            case .setTimer(let timer, let after):
                let token = (node.timerTokens[timer] ?? 0) + 1
                node.timerTokens[timer] = token
                schedule(now + after, .timer(index, timer, token: token))
            case .cancelTimer(let timer):
                node.timerTokens[timer] = (node.timerTokens[timer] ?? 0) + 1
            case .present(let scene):
                present(scene, on: node)
            case .assignment(let assignment):
                let text = assignment.displays.keys.sorted().map { id in
                    "\(id)→" + (assignment.channel(for: id).map(label) ?? "")
                }
                log("\(node.name) gán vai: " + (text.isEmpty ? "không dùng màn nào" : text.joined(separator: ", ")))
            case .showPairingCode(let code, _):
                node.shownCode = code
                log("\(node.name) hiện mã ghép \(code)")
            case .hidePairingCode:
                node.shownCode = nil
                log("\(node.name) ẩn mã ghép")
            case .saveCredentials:
                log("\(node.name) lưu mã thiết bị")
            case .clearCredentials:
                log("\(node.name) xoá mã thiết bị")
                if impostor != nil, await registry.node(node.nodeID) != nil {
                    violations.append(String(format: "%.3f", now) + " \(node.name) xoá mã vì máy lạ")
                }
            case .masterSecured:
                // TM.19: ứng dụng lưu cờ cùng mã thiết bị; đầu ra mẫu không in.
                break
            case .masterUnverified(let reason):
                log("\(node.name) máy chủ chưa xác minh được: \(reason.rawValue)")
            case .manifestReceived(let received):
                node.manifest = received
                log("\(node.name) nhận Danh sách cần có v\(received.version) (\(received.items.count) mục)")
                await deliver(index, .mediaChanged(available: node.available, plan: mediaPlan(node)))
            case .phaseChanged(let phase):
                if case .reconnecting = phase {
                    stats.reconnects += 1
                }
                log("\(node.name) pha: \(Self.describe(phase))")
                await programAudioActions(node.programAudio.setPhase(phase, now: uptime(node)), node: node)
            case .masterSaysBye:
                log("\(node.name) máy chủ báo thoát")
            case .testPattern, .videoClock:
                // TM.7: mô phỏng không đặt Ảnh thử hay vị trí video; đầu ra mẫu giữ như cũ.
                break
            case .options(let options):
                // TM.15, TM.14: chỉ kịch bản tiếng chương trình và máy con đường xa có dòng này.
                log(
                    "\(node.name) lựa chọn tiếng: \(options.audioSource.rawValue)"
                        + (options.link == .far ? ", đường xa" : ""))
                await programAudioActions(node.programAudio.setOptions(options, now: uptime(node)), node: node)
            case .playout(let playout):
                // TM.16: chỉ kịch bản mốc phát chung có dòng này.
                log("\(node.name) độ trễ phát \(playout.delayMs) ms")
            case .playoutFlushed:
                // TM.16: mô phỏng không có khung nguồn vào.
                break
            case .showHolding(let media):
                // TM.18: chỉ kịch bản buổi nhóm phòng phụ có hai dòng này.
                if let media, !node.available.contains(media) {
                    violations.append(String(format: "%.3f", now) + " \(node.name) hiện Trang chờ dù chưa có tệp")
                }
                node.isHolding = true
                log("\(node.name) hiện Trang chờ \(media?.rawValue ?? "cấp sẵn")")
            case .leaveHolding:
                node.isHolding = false
                // Không bao giờ đen: phải có cảnh để về.
                for channel in assignedChannels(node).sorted() where node.presented[channel] == nil {
                    violations.append(
                        String(format: "%.3f", now) + " \(node.name) thôi Trang chờ mà \(label(channel)) trống")
                }
                log("\(node.name) thôi Trang chờ")
            case .programAudio(let value):
                log("\(node.name) tiếng chương trình: " + Self.describe(value))
                await programAudioActions(node.programAudio.setProgramAudio(value, now: uptime(node)), node: node)
            case .captions(let captions):
                // TM.10: kịch bản mẫu không đặt phụ đề nên dòng này không có trong đầu ra mẫu.
                log("\(node.name) phụ đề: " + (captions.isVisible ? "hiện" : "bỏ"))
            case .inputs(let inputs):
                // TM.9: kịch bản mẫu không chuyển tiếp nguồn vào nên dòng này không có trong đầu ra mẫu.
                log("\(node.name) nguồn chuyển tiếp: \(inputs.items.count)" + Self.describeFar(inputs))
                node.farInputs.items = inputs.items
            case .audio(let audio):
                // TM.13: chỉ kịch bản nhạc nền có dòng này.
                log("\(node.name) nhạc nền: " + Self.describe(audio))
            case .uplinks(let uplinks):
                // TM.12: chỉ kịch bản camera máy con có dòng này.
                log("\(node.name) máy chủ cần camera: " + Self.list(uplinks.items.map(\.key)))
                senderActions(node.sender.setUplinks(uplinks, now: uptime(node)), node: node)
            case .termRaised(let term):
                // TM.11: chỉ kịch bản máy dự phòng có các dòng này.
                log("\(node.name) ghi nhiệm kỳ \(term)")
                if impostor != nil, term > (host(generation)?.hub.term ?? 0) {
                    violations.append(
                        String(format: "%.3f", now) + " \(node.name) nâng nhiệm kỳ \(term) theo máy lạ")
                }
            case .staleMaster(let term):
                log("\(node.name) từ chối máy chủ nhiệm kỳ \(term), đã thấy \(node.client.highestTerm)")
            case .standby(let event):
                await standbyEffect(event, node: node)
            }
        }
    }

    private func send(_ request: NodeRequest, from index: Int, stream: Bool) {
        let node = nodes[index]
        stats.requests += 1
        if !stream {
            node.pending.insert(request.id)
        }
        if impostor != nil, request.endpoint.host == Self.impostorEndpoint.host, node.linkUp {
            schedule(
                now + delay(node),
                .arrive(index, request, stream: stream, link: node.link, generation: Self.impostorGeneration))
            return
        }
        let route = route(from: node, to: request.endpoint)
        guard case .open(let generation) = route else {
            let wait = route == .silent ? NodeClient.requestTimeout(node.client.link) : Self.instantFailure
            schedule(now + wait, .client(index, .requestFailed(request.id), link: node.link))
            if route == .refused, node.standby != nil {
                schedule(now + wait, .takeover(index, .connectionRefused))
            }
            return
        }
        if !stream, node.isLost() {
            schedule(
                now + NodeClient.requestTimeout(node.client.link),
                .client(index, .requestFailed(request.id), link: node.link))
            return
        }
        schedule(
            now + delay(node),
            .arrive(index, request, stream: stream, link: node.link, generation: generation))
    }

    private func present(_ scene: NodePresentedScene, on node: SimNode) {
        stats.presents += 1
        let state = scene.isComplete ? "đủ" : "thiếu " + scene.pendingMedia.map(\.rawValue).joined(separator: ", ")
        let name = label(scene.channel)
        log("\(node.name) vẽ \(name) \(epochTag(scene.epoch)) r\(scene.revision) \(state)" + applyNote(scene, on: node))
        if !assignedChannels(node).contains(scene.channel) {
            violations.append(String(format: "%.3f", now) + " \(node.name) vẽ \(name) dù không được gán")
        }
        if let last = node.presented[scene.channel], last.epoch == scene.epoch, scene.revision < last.revision {
            violations.append(
                String(format: "%.3f", now) + " \(node.name) \(name) lùi từ r\(last.revision) về r\(scene.revision)")
        }
        if node.isHolding {
            violations.append(String(format: "%.3f", now) + " \(node.name) vẽ cảnh dưới Trang chờ")
        }
        if let term = epochTerms[scene.epoch], term < node.client.highestTerm {
            violations.append(
                String(format: "%.3f", now) + " \(node.name) vẽ cảnh nhiệm kỳ \(term) dù đã thấy "
                    + "\(node.client.highestTerm)")
        }
        node.presented[scene.channel] = scene
    }

    /// Mốc áp cho cảnh sắp phát (TM.7b), như `NodeBridge` ở máy chủ thật.
    private func frameSyncApplyAt() async -> Date? {
        let hasNodes = await hub.hasConnectedNodes
        return hostFrameSync.schedule(now: clock.date, enabled: frameSync, hasNodes: hasNodes)
    }

    /// Ghi mốc áp của cảnh vừa phát. Mốc trước của kênh chưa tới thì giữ mốc đó (như máy chủ và máy con: cảnh đổi liên
    /// tục không bị dời mãi).
    private func noteScheduled(_ channel: NodeChannel, revision: UInt64, applyAt: Date) {
        var at = applyAt
        if let previous = scheduledApply[channel], previous.epoch == hub.epoch, previous.at > clock.date {
            at = min(previous.at, applyAt)
        }
        scheduledApply[channel] = (hub.epoch, revision, at)
    }

    /// Phần đuôi dòng "vẽ" khi cảnh có mốc hẹn: lệch (giờ máy chủ thật lúc vẽ trừ mốc), mili giây.
    private func applyNote(_ scene: NodePresentedScene, on node: SimNode) -> String {
        let delay = node.client.playoutDelay(now: NodeClientTime(uptime: uptime(node)))
        if delay > 0 {
            guard
                let sent = sentScenes[scene.channel]?.last(where: {
                    $0.epoch == scene.epoch && $0.revision == scene.revision
                })
            else {
                return ""
            }
            let lag = clock.date.timeIntervalSince(sent.at) - delay
            node.playoutLags.append(lag * 1000)
            return Self.lagNote(lag)
        }
        guard let entry = scheduledApply[scene.channel], entry.epoch == scene.epoch, entry.revision == scene.revision
        else {
            return ""
        }
        return Self.lagNote(clock.date.timeIntervalSince(entry.at))
    }

    private func noteSent(_ channel: NodeChannel, revision: UInt64, applyAt: Date?) {
        var recent = sentScenes[channel] ?? []
        recent.append((hub.epoch, revision, applyAt ?? clock.date))
        sentScenes[channel] = Array(recent.suffix(200))
    }

    private static func lagNote(_ seconds: TimeInterval) -> String {
        let rounded = (seconds * 10_000).rounded() / 10
        // Không in "-0.0".
        let lag = rounded == 0 ? 0 : rounded
        return String(format: " lệch mốc %+.1f ms", lag)
    }

    /// Kênh máy con nhận theo vai và khả năng của nó.
    private func assignedChannels(_ node: SimNode) -> Set<NodeChannel> {
        node.client.assignment.channels(acceptsLooks: node.client.acceptsLooks)
    }

    /// Tên kênh trong dòng in: `program`, hay `program+sanh` cho kênh riêng.
    private func label(_ channel: NodeChannel) -> String {
        guard let look = channel.look else {
            return channel.target.rawValue
        }
        return channel.target.rawValue + "+" + (lookNames[look] ?? look.uuidString)
    }

    private func lookID(_ name: String) -> UUID {
        let id = UUID(hashing: "node-replay:look:" + name)
        lookNames[id] = name
        return id
    }

    private func mediaPlan(_ node: SimNode) -> NodeMediaReport? {
        guard let manifest = node.manifest else {
            return nil
        }
        let complete = manifest.items.filter { node.available.contains($0.id) }.map {
            MediaCacheEntry(
                id: $0.id, fileExtension: $0.fileExtension, byteCount: $0.byteCount, etag: $0.etag,
                lastUsed: Date(timeIntervalSince1970: Self.masterBase))
        }
        let plan = MediaSyncPlanner.plan(
            manifest: manifest, cache: MediaCacheSnapshot(complete: complete), urgent: node.client.gate.missingMedia)
        return NodeMediaReport(manifestVersion: manifest.version, plan: plan)
    }

    // MARK: - Máy chủ

    private func arrive(_ index: Int, _ request: NodeRequest, stream: Bool, link: Int, generation: Int) async {
        let node = nodes[index]
        guard link == node.link, node.linkUp else {
            return
        }
        if generation == Self.impostorGeneration {
            await impostorArrive(index, request, stream: stream, link: link)
            return
        }
        guard let host = host(generation) else {
            schedule(now + delay(node), .client(index, .requestFailed(request.id), link: node.link))
            return
        }
        let bytes = Self.httpBytes(request)
        var parser = HTTPRequestParser(maxBody: HTTPRequestParser.maxBodyLimit)
        // Nạp hai mẩu để đi qua đường nạp dần của bộ đọc.
        let half = bytes.count / 2
        var parsed = parser.feed(bytes[..<half])
        if parsed == .needMore {
            parsed = parser.feed(bytes[half...])
        }
        let response: NodeResponse
        switch parsed {
        case .request(let http):
            // TM.19: địa chỉ phía máy chủ của kết nối, để ký `addr` của `POST /node/prove`.
            var peer = node.peer
            peer.localAddress = host.endpoint.host
            response = await host.router.respond(to: http, from: peer, now: clock.date)
        case .reject(let status):
            response = .full(status: status, headers: [:], body: Data())
        case .needMore:
            response = .full(status: 400, headers: [:], body: Data())
        }
        let back = now + delay(node)
        switch response {
        case .full(let status, let headers, let body):
            let text = String(decoding: body, as: UTF8.self)
            schedule(
                back, .client(index, .response(request.id, status: status, headers: headers, body: text), link: link))
        case .eventStream(_, let subscription):
            guard stream, node.streamRequest == request.id else {
                await host.hub.unsubscribe(subscription)
                break
            }
            await dropSubscription(node)
            node.subscription = subscription
            node.subscriptionGeneration = generation
            node.streamDeliveredAt = max(back, node.streamDeliveredAt)
            schedule(node.streamDeliveredAt, .client(index, .streamOpened(request.id), link: link))
        case .media, .input, .uplink, .programAudio, .standbyFile:
            let body = NodeCoding.encodeLine(NodeErrorBody(error: "not-found")) ?? "{}"
            schedule(back, .client(index, .response(request.id, status: 404, headers: [:], body: body), link: link))
        }
        await pump()
    }

    static func httpBytes(_ request: NodeRequest) -> [UInt8] {
        var head = "\(request.method) \(request.path) HTTP/1.1\r\n"
        head += "Host: \(request.endpoint.host):\(request.endpoint.port)\r\n"
        for name in request.headers.keys.sorted() {
            head += "\(name): \(request.headers[name] ?? "")\r\n"
        }
        let body = Array(request.body.utf8)
        if !body.isEmpty {
            head += "Content-Length: \(body.count)\r\n"
        }
        head += "\r\n"
        return Array(head.utf8) + body
    }

    /// Đưa sự kiện đang chờ của mọi luồng đang mở thành byte tới máy con.
    private func pump() async {
        for node in nodes {
            guard let subscription = node.subscription, let host = host(node.subscriptionGeneration) else {
                continue
            }
            guard now >= node.stalledUntil else {
                continue
            }
            let messages = await host.hub.takePending(subscription)
            guard !messages.isEmpty, node.cutFrom != host.endpoint.host else {
                continue
            }
            if node.streamRequest != nil, node.linkUp {
                for message in messages where Self.stateEventNames.contains(message.event) {
                    node.stateEvents[message.event] = message.data
                }
            }
            let final = messages.contains { $0.event == NodeEventName.revoked || $0.event == NodeEventName.bye }
            streamDeliver(node, messages.map(\.text).joined(), close: final)
        }
    }

    private func streamDeliver(_ node: SimNode, _ text: String, close: Bool) {
        guard let request = node.streamRequest, node.linkUp else {
            return
        }
        let resend = node.isLost() ? Self.retransmitDelay : 0
        let at = max(now + delay(node) + resend, node.streamDeliveredAt)
        node.streamDeliveredAt = at
        schedule(at, .client(node.index, .streamBytes(request, Data(text.utf8)), link: node.link))
        if close {
            node.subscription = nil
            schedule(at, .client(node.index, .streamClosed(request), link: node.link))
        }
    }

    private func dropSubscription(_ node: SimNode) async {
        if let subscription = node.subscription, let host = host(node.subscriptionGeneration) {
            await host.hub.unsubscribe(subscription)
        }
        node.subscription = nil
    }

    private func noteWarnings() async {
        for status in await hub.statuses(now: clock.date) {
            guard let node = nodes.first(where: { $0.nodeID == status.nodeID }) else {
                continue
            }
            let text = status.warnings.map(Self.describe).joined(separator: "; ")
            if text != node.warnings {
                node.warnings = text
                log("máy chủ cảnh báo \(node.name): " + (text.isEmpty ? "hết" : text))
            }
        }
    }

    // MARK: - Bước kịch bản

    private func perform(_ step: NodeScriptStep) async {
        switch step.action {
        case .seed, .end:
            break
        case .node(let name, let displays, let skew, let latency, let jitter, let acceptsLooks):
            await addNode(
                name: name, displays: displays, skew: skew, latency: latency, jitter: jitter,
                acceptsLooks: acceptsLooks)
        case .approve(let name, let wrong):
            await approve(name, wrong: wrong)
        case .assign(let name, let display, let target, let look):
            guard let node = find(name) else {
                return
            }
            guard let look else {
                let done = await router.setAssignment(
                    nodeID: node.nodeID, displayID: display, target: target, now: clock.date)
                log(
                    "máy chủ gán \(name)·\(display) → \(target?.rawValue ?? "không dùng")"
                        + (done ? "" : " (chưa ghép)"))
                await pump()
                return
            }
            let channel = target.map { NodeChannel(target: $0, look: lookID(look)) }
            let result = await router.setChannel(
                nodeID: node.nodeID, displayID: display, channel: channel, now: clock.date)
            let note: String
            switch result {
            case .applied: note = ""
            case .unknownNode: note = " (chưa ghép)"
            case .tooManyPrivateChannels(let limit): note = " (từ chối: quá \(limit) Cảnh riêng)"
            }
            log("máy chủ gán \(name)·\(display) → \(channel.map(label) ?? "không dùng")" + note)
            if case .applied = result, let channel, let scene = lookScenes[channel] {
                // Như tầng ứng dụng: kênh vừa được gán thì dựng và phát cảnh của nó ngay.
                await hub.publish(lookScenes: [channel: scene], now: clock.date)
            }
            await pump()
        case .publish(let target, let layers, let look):
            if let look {
                await publishLook(NodeChannel(target: target, look: lookID(look)), layers: layers)
            } else {
                await publish(target, layers: layers)
            }
        case .manifest(let items):
            manifestVersion += 1
            let entries = items.map {
                MediaManifestItem(
                    id: $0.id, fileExtension: $0.fileExtension, byteCount: $0.bytes, etag: "\($0.bytes)-1",
                    priority: .onAir)
            }
            let next = MediaManifest(version: manifestVersion, items: entries)
            manifest = next
            log("máy chủ đổi Danh sách cần có v\(manifestVersion) (\(entries.count) mục)")
            if serverUp {
                await hub.setManifest(next)
                await pump()
            }
        case .mediaArrive(let name, let media):
            guard let node = find(name) else {
                return
            }
            node.available.insert(media)
            log("\(name) có tệp \(media.rawValue)")
            await deliver(node.index, .mediaChanged(available: node.available, plan: mediaPlan(node)))
        case .linkDown(let name):
            guard let node = find(name) else {
                return
            }
            await linkDown(node)
        case .linkUp(let name):
            guard let node = find(name), !node.linkUp else {
                return
            }
            node.linkUp = true
            topologyChangedAt = now
            log("\(name) nối lại mạng")
            announce(to: node)
        case .audio(let media, let paused):
            await setAudio(media: media, paused: paused)
        case .programAudio(let on, let delayMs, let sources):
            await setProgramAudio(on: on, delayMs: delayMs, sources: sources)
        case .link(let name, let link):
            guard let node = find(name) else {
                return
            }
            node.linkKind = link
            log("\(name) nối bằng " + (link == .far ? "đường xa" : "mạng nội bộ"))
        case .loss(let name, let percent):
            guard let node = find(name) else {
                return
            }
            node.loss = percent
            log("\(name) mất gói " + String(format: "%.1f%%", percent))
        case .playout(let name, let delayMs):
            guard let node = find(name) else {
                return
            }
            playouts[name] = delayMs
            log("máy chủ đặt độ trễ phát \(name) \(delayMs) ms")
            if serverUp {
                await hub.setPlayout(NodePlayout(delayMs: delayMs), for: node.nodeID)
                await pump()
            }
        case .latency(let name, let ms):
            guard let node = find(name) else {
                return
            }
            node.latency = ms
            log("\(name) trễ mạng " + String(format: "%.0f ms", ms))
        case .holding(let media, let afterSeconds):
            let page = NodeHoldingPage(mediaID: media, afterSeconds: afterSeconds)
            holding = page
            log(
                "máy chủ đặt Trang chờ: "
                    + (page.isActive ? "\(media?.rawValue ?? "cấp sẵn") sau \(page.afterSeconds) giây" : "không"))
            if serverUp {
                await applyHolding()
                await pump()
            }
        case .live(let on):
            live = on
            log("máy chủ " + (on ? "bật" : "tắt") + " LIVE")
        case .farCapacity(let name, let megabits):
            guard let node = find(name) else {
                return
            }
            log("\(name) đường xa còn " + String(format: "%.1f Mb/s", megabits))
            if node.farLink == nil {
                node.farLink = NodeSimFarLink(capacity: megabits * 1_000_000)
                await deliver(node.index, .decodeCapability(NodeDecodeReport(hevc: true)))
            } else {
                node.farLink?.capacity = megabits * 1_000_000
            }
        case .impostor(let mode):
            impostor = mode
            if let mode {
                log("máy lạ giả máy chủ ở \(Self.impostorEndpoint.host), kiểu \(mode.rawValue)")
                for node in nodes where !node.retired && node.linkUp {
                    schedule(
                        now + delay(node), .client(node.index, .masterFound(Self.impostorEndpoint), link: node.link))
                }
            } else {
                log("máy lạ tắt")
            }
        case .stall(let name, let seconds):
            guard let node = find(name) else {
                return
            }
            log("\(name) ngừng đọc luồng " + String(format: "%.0f giây", seconds))
            node.stalledUntil = now + seconds
        case .testPattern(let name, let displays):
            guard let node = find(name) else {
                return
            }
            log("máy chủ " + (displays.isEmpty ? "tắt" : "bật") + " Ảnh thử ở \(name)")
            await hub.setTestPattern(NodeTestPattern(displays: displays), for: node.nodeID)
        case .congest(let name, let seconds):
            guard let node = find(name) else {
                return
            }
            log("\(name) nghẽn " + String(format: "%.0f giây", seconds))
            node.farLink?.congestedUntil = now + seconds
        case .journal:
            printJournal()
        case .frameSync(let on):
            frameSync = on
            log("máy chủ " + (on ? "bật" : "tắt") + " Đổi đồng khung")
        case .masterRestart:
            await restart()
        case .revoke(let name):
            guard let node = find(name) else {
                return
            }
            log("máy chủ gỡ \(name)")
            await registry.revoke(node.nodeID, now: clock.date)
            programAudioFanout.close(for: node.nodeID)
            audioSources[name] = nil
            let drained = await hub.revokeAndDrain(node.nodeID)
            if let subscription = node.subscription, node.subscriptionGeneration == generation,
                let messages = drained[subscription]
            {
                streamDeliver(node, messages.map(\.text).joined(), close: true)
            }
            node.subscription = nil
        case .bye:
            log("máy chủ thoát (bye)")
            programAudioFanout.setRunning(false)
            encoderOpenedAt = nil
            pumpProgramAudio()
            await hub.shutdown()
            await pump()
            serverUp = false
        case .corrupt(let name):
            guard let node = find(name), node.streamOpened else {
                return
            }
            log("chèn cảnh hỏng vào luồng của \(name)")
            let epoch = hub.epoch.uuidString
            let text =
                "event: scene\ndata: {\"epoch\":\"\(epoch)\",\"scene\":{\"revision\":\"x\"},\"target\":\"program\"}\n\n"
            streamDeliver(node, text, close: false)
        case .cameras(let name, let share, let cameras):
            guard let node = find(name) else {
                return
            }
            node.cameraKeys = share == .on ? Set(cameras.map(\.key)) : []
            log("\(name) chia sẻ camera \(share.rawValue): " + Self.list(cameras.map(\.key)))
            await deliver(node.index, .camerasChanged(share: share, cameras: cameras))
            senderActions(node.sender.setLocalCameras(node.cameraKeys, now: uptime(node)), node: node)
        case .cameraDemand(let list):
            cameraDemands = list
            log("máy chủ cần camera máy con: " + Self.list(list.map { "\($0.node)·\($0.key)" }))
            if serverUp {
                await replanUplinks()
            }
        case .standby(let name, let auto):
            await setStandby(name, auto: auto)
        case .beatStall(let on):
            stalledAt = on ? now : nil
            log("luồng chính của máy chủ " + (on ? "đứng" : "chạy lại"))
        case .killMaster(let silent):
            await killMaster(silent: silent)
        case .takeover(let name, let confirmed):
            guard let node = find(name) else {
                return
            }
            log("\(name): bấm Nhận điều khiển" + (confirmed ? " (đã xác nhận)" : ""))
            await takeover(node.index, .takeoverPressed(confirmed: confirmed))
        case .masterReturns:
            log("máy chính cũ mở lại, dò \(Int(MasterStartup.probeTime)) giây")
            schedule(now + MasterStartup.probeTime, .masterProbed)
        case .handover:
            await handOver()
        case .requestHandover(let name):
            requestHandover(name)
        case .split(let on):
            await split(on)
        case .status:
            await printStatus()
        }
    }

    /// Máy chủ đổi lớp Âm thanh (TM.13): bản khác là một lần phát mới; cùng bản thì chỉ tạm dừng hay phát tiếp.
    private func setAudio(media: MediaID?, paused: Bool) async {
        guard let media else {
            audio = .stopped
            log("máy chủ dừng nhạc nền")
            await hub.setAudio(.stopped)
            return
        }
        let date = clock.date
        var state: NodeAudioState
        if let current = audio?.state, current.mediaID == media {
            state = current
            state.offset = NodeAudioSync.position(state: current, nowMaster: date)
            state.startedAt = date
            state.isPaused = paused
        } else {
            audioPlays += 1
            state = NodeAudioState(
                mediaID: media, playbackID: Self.countedUUID(prefix: "AAAAAAAA", audioPlays), startedAt: date,
                isPaused: paused)
        }
        let next = NodeAudio(state: state)
        audio = next
        log("máy chủ nhạc nền: " + Self.describe(next))
        await hub.setAudio(next)
    }

    static func describe(_ value: NodeProgramAudio?) -> String {
        guard let value else {
            return "không có"
        }
        return value.on ? "đang gửi, trễ \(value.delayMs) ms" : "tắt"
    }

    static func describe(_ audio: NodeAudio) -> String {
        guard let state = audio.state else {
            return "dừng"
        }
        let play = "lần \(state.playbackID.uuidString.suffix(4))"
        return (state.isPaused ? "tạm dừng " : "phát ") + state.mediaID.rawValue + " " + play
            + String(format: " từ %.1f giây", state.offset)
    }

    private func find(_ name: String) -> SimNode? {
        nodes.first { $0.name == name }
    }

    private func addNode(
        name: String, displays: [String], skew: Double, latency: Double, jitter: Double, acceptsLooks: Bool
    ) async {
        let index = nodes.count
        let nodeID = NodeID(Self.countedUUID(prefix: String(format: "%08X", index + 1), UInt64(index + 1)))
        let codes = NodeSimSource(seed: seed &+ UInt64(index + 1) &* 0x2545_F491_4F6C_DD1D)
        let client = NodeClient(
            nodeID: nodeID, name: name, app: Self.appInfo, acceptsLooks: acceptsLooks, random: { codes.next() })
        let list = displays.map { NodeDisplay(id: $0, name: "Màn " + $0, pixelSize: .fullHD, refreshRate: 60) }
        let random = NodeSimRandom(seed: seed ^ (UInt64(index + 1) &* 0x9E37_79B9_7F4A_7C15))
        let node = SimNode(
            name: name, index: index, client: client, displays: list, skew: skew, latency: latency, jitter: jitter,
            random: random)
        nodes.append(node)
        log(
            "thêm máy con \(name): màn \(displays.joined(separator: ", ")), lệch \(Self.ms(skew)) ms"
                + (acceptsLooks ? "" : ", bản cũ (không hiểu kênh riêng)"))
        await deliver(index, .displaysChanged(list))
        await deliver(index, .start(savedToken: nil, savedMasterID: nil))
    }

    private func approve(_ name: String, wrong: Bool) async {
        guard let node = find(name) else {
            return
        }
        let pending = await registry.pendingRequests(now: clock.date).first { $0.nodeID == node.nodeID }
        guard let pending, let code = node.shownCode else {
            log("máy chủ: \(name) không có yêu cầu ghép")
            return
        }
        let typed =
            wrong ? String(code.map { $0 == "9" ? "0" : Character(String(($0.wholeNumberValue ?? 0) + 1)) }) : code
        switch await registry.approve(requestID: pending.requestID, typedCode: typed, now: clock.date) {
        case .approved:
            log("máy chủ: người trực gõ mã \(typed), \(name) ghép xong")
        case .wrongCode(let left):
            log("máy chủ: người trực gõ sai mã \(typed) cho \(name), còn \(left) lần")
        case .cancelled:
            log("máy chủ: sai mã lần cuối, huỷ yêu cầu của \(name)")
        case .expired:
            log("máy chủ: yêu cầu của \(name) hết hạn")
        case .notFound:
            log("máy chủ: không thấy yêu cầu của \(name)")
        case .full:
            log("máy chủ: đủ máy con, không ghép \(name)")
        }
    }

    private func publish(_ target: OutputTarget, layers: [NodeScriptLayer]) async {
        let revision = (scenes[target]?.revision ?? 0) + 1
        let scene = RenderScene(revision: revision, canvasSize: .fullHD, layers: layers.map(renderLayer))
        scenes[target] = scene
        published = true
        guard serverUp else {
            log("máy chủ phát \(target.rawValue) r\(revision)")
            return
        }
        let applyAt = await frameSyncApplyAt()
        if let applyAt {
            noteScheduled(.shared(target), revision: revision, applyAt: applyAt)
        }
        noteSent(.shared(target), revision: revision, applyAt: applyAt)
        log("máy chủ phát \(target.rawValue) r\(revision)" + (applyAt == nil ? "" : " hẹn +100 ms"))
        await hub.publish(publication(), now: clock.date, applyAt: applyAt)
        await publishStandbyState()
        await publishFromRival(revision)
        await pump()
    }

    /// Cảnh của kênh riêng (TM.8): như tầng ứng dụng đưa kết quả `NodeLookScenes` vào hub. Hub bỏ kênh chưa ai được
    /// gán; `revision` do hub đếm theo kênh.
    private func publishLook(_ channel: NodeChannel, layers: [NodeScriptLayer]) async {
        let scene = RenderScene(canvasSize: .fullHD, layers: layers.map(renderLayer))
        lookScenes[channel] = scene
        published = true
        if serverUp {
            let before = await hub.publishedScene(for: channel)?.revision
            let applyAt = await frameSyncApplyAt()
            await hub.publish(lookScenes: [channel: scene], now: clock.date, applyAt: applyAt)
            let revision = await hub.publishedScene(for: channel)?.revision
            let note: String
            if let revision {
                if revision != before, let applyAt {
                    noteScheduled(channel, revision: revision, applyAt: applyAt)
                }
                if revision != before {
                    noteSent(channel, revision: revision, applyAt: applyAt)
                }
                note =
                    revision == before
                    ? "r\(revision) trùng cảnh trước, không gửi"
                    : "r\(revision)" + (applyAt == nil ? "" : " hẹn +100 ms")
            } else {
                note = "(chưa ai được gán)"
            }
            log("máy chủ phát \(label(channel)) " + note)
            await pump()
        } else {
            log("máy chủ phát \(label(channel)) (máy chủ đang tắt)")
        }
    }

    private func publication() -> ScenePublication {
        let empty = RenderScene.empty(canvas: .fullHD)
        return ScenePublication(
            program: scenes[.program] ?? empty, broadcast: scenes[.broadcast] ?? empty,
            stage: scenes[.stage] ?? empty)
    }

    private func renderLayer(_ layer: NodeScriptLayer) -> RenderLayer {
        let frame = PixelRect(size: .fullHD)
        switch layer {
        case .text(let text):
            let style = ResolvedTextStyle(
                fontFamily: "system", fontWeight: 400, fontSize: 64, color: .white, alignment: .center,
                verticalAlignment: .middle, lineHeight: 1.2, letterSpacing: 0, stroke: .none, shadow: .none,
                box: .none)
            let block = TextBlock(string: text, style: style, autoFit: .none)
            return RenderLayer(
                kind: .slide, contentID: UUID(hashing: "text:" + text), items: [.text(block, frame: frame)])
        case .image(let id):
            return RenderLayer(
                kind: .background, contentID: id.contentUUID,
                items: [.image(MediaRef(id: id), frame: frame, fit: .fill)])
        case .video(let id):
            let video = VideoRef(
                media: MediaRef(id: id), loop: true, muted: true, playbackID: UUID(hashing: "play:" + id.rawValue),
                startedAt: clock.date)
            return RenderLayer(kind: .clip, contentID: id.contentUUID, items: [.video(video, frame: frame, fit: .fit)])
        case .input(let id):
            return RenderLayer(
                kind: .zoom, contentID: UUID(hashing: "input:" + id.rawValue),
                items: [.input(InputRef(id: id), frame: frame, fit: .fit)])
        case .inset(let id):
            let corner = PixelRect(x: 1400, y: 780, width: 480, height: 270)
            return RenderLayer(
                kind: .zoom, contentID: UUID(hashing: "input:" + id.rawValue),
                items: [.input(InputRef(id: id), frame: corner, fit: .fit)])
        }
    }

    private func linkDown(_ node: SimNode) async {
        guard node.linkUp else {
            return
        }
        log("\(node.name) đứt mạng")
        await dropSubscription(node)
        node.linkUp = false
        node.link += 1
        // TM.12: kết nối gửi camera đứt ở cả hai phía.
        for id in node.uplinkSessions.keys.sorted() {
            node.uplinkSessions[id]?.close()
        }
        node.uplinkSessions = [:]
        drainUplinkLog()
        for item in node.sender.openCameras {
            schedule(
                now + Self.instantFailure,
                .uplinkResult(node.index, item.id, status: nil, retryAfter: nil, link: node.link))
        }
        node.programAudioOutbox?.finish()
        node.programAudioOutbox = nil
        if node.programAudio.isOpen {
            schedule(
                now + Self.instantFailure,
                .programAudioResult(
                    node.index, status: nil, retryAfter: nil, link: node.link, attempt: node.programAudioAttempt))
        }
        // Máy con biết ngay (cáp rút): luồng đóng, yêu cầu đang chờ hỏng.
        if let stream = node.streamRequest {
            let event: NodeClientEvent = node.streamOpened ? .streamClosed(stream) : .requestFailed(stream)
            schedule(now + Self.instantFailure, .client(node.index, event, link: node.link))
        }
        for id in node.pending.sorted() {
            schedule(now + Self.instantFailure, .client(node.index, .requestFailed(id), link: node.link))
        }
    }

    private func restart() async {
        log("máy chủ mở lại")
        for node in nodes {
            if let stream = node.streamRequest, node.linkUp {
                let event: NodeClientEvent = node.streamOpened ? .streamClosed(stream) : .requestFailed(stream)
                schedule(now + delay(node), .client(node.index, event, link: node.link))
            }
            node.subscription = nil
        }
        let archive = await registry.archive
        await newHost(archive: archive, term: hub.term, since: hub.termSince)
        let clock = clock
        // TM.12: kết nối gửi camera của lần chạy trước đứt; bộ nhận mới.
        for node in nodes {
            node.uplinkSessions = [:]
            for item in node.sender.openCameras where node.linkUp {
                schedule(
                    now + delay(node), .uplinkResult(node.index, item.id, status: nil, retryAfter: nil, link: node.link)
                )
            }
        }
        // TM.15: luồng tiếng của lần chạy trước đứt; tuỳ chọn và công tắc đọc lại từ cài đặt trước khi máy con nối.
        programAudioFanout.setRunning(false)
        pumpProgramAudio()
        programAudioFanout = NodeProgramAudioFanout()
        encoderOpenedAt = nil
        intake.closeAll()
        _ = uplinkLog.take()
        let log = uplinkLog
        intake = NodeUplinkIntake(clock: { clock.time }, deliver: { log.add($0, $1) })
        uplinkPlan = NodeUplinkPlan()
        // TM.17: bộ nén và bộ điều khiển tốc độ bắt đầu lại.
        inputFanout.closeAll()
        farPlanner = NodeFarInputPlanner()
        for paired in await registry.nodes {
            await hub.register(nodeID: paired.id, assignment: paired.assignment)
            // TM.16: tầng ứng dụng lưu độ trễ theo máy con và đặt lại khi mở.
            if let name = nodes.first(where: { $0.nodeID == paired.id })?.name, let delayMs = playouts[name] {
                await hub.setPlayout(NodePlayout(delayMs: delayMs), for: paired.id)
            }
        }
        serverUp = true
        if let manifest {
            await hub.setManifest(manifest)
        }
        // TM.13: ứng dụng mở lại đặt lớp Âm thanh khôi phục được ngay khi bật máy con.
        if let audio {
            await hub.setAudio(audio)
        }
        await applyProgramAudio()
        await applyHolding()
        if published {
            // Ứng dụng mở lại dựng cảnh hiện tại từ đầu: `revision` đếm lại trong `epoch` mới.
            for target in OutputTarget.allCases {
                scenes[target]?.revision = 1
            }
            await hub.publish(publication(), now: clock.date)
            if !lookScenes.isEmpty {
                await hub.publish(lookScenes: lookScenes, now: clock.date)
            }
        }
        await restoreStandby()
        for node in nodes where node.linkUp {
            announce(to: node)
        }
    }

    // MARK: - Hình đường xa (TM.17)

    /// Nhịp 1 giây như tầng ứng dụng: chọn nguồn (TM.9), chia bậc cho máy con đường xa, đặt `inputs`, rồi cho các luồng
    /// đang mở chạy một giây qua đường có sức chứa.
    private func farTick() async {
        guard nodes.contains(where: { $0.farLink != nil }) else {
            return
        }
        var scenes: [RenderScene] = []
        var states: [NodeFarInputPlanner.Node] = []
        let statuses = await hub.statuses(now: clock.date)
        for node in nodes {
            let shown = await hub.publishedScenes(forNode: node.nodeID)
            scenes += shown
            guard var link = node.farLink, let status = statuses.first(where: { $0.nodeID == node.nodeID }),
                status.link == .far
            else {
                continue
            }
            var video: [InputSourceID: Double] = [:]
            for (id, profile) in node.farInputs.open {
                video[id] = Double(
                    profile == .far ? farPlanner.plan.far[id]?.bitrate ?? 0 : NodeInputBudget.bitRate(for: id))
            }
            let outcome = link.step(video: video, audio: NodeFarAssumptions.audioBitRate, now: now)
            node.farLink = link
            if outcome.drops > 0 {
                log("hàng chờ hình của \(node.name) bỏ dữ liệu (\(outcome.drops) nguồn)")
            }
            if outcome.isAudioLate {
                violations.append(String(format: "%.3f", now) + " \(node.name) tiếng bị ứ trên đường xa")
            }
            let demands = NodeInputPlanner.areas(in: shown).sorted { $0.key < $1.key }.map { id, area in
                let size = Self.sourceSize(id)
                return NodeFarDemand(id: id, area: area, width: size.width, height: size.height)
            }
            states.append(
                NodeFarInputPlanner.Node(
                    id: node.nodeID, decode: await hub.report(for: node.nodeID)?.decode, demands: demands,
                    stats: status.linkStats, grade: status.linkGrade, isConnected: status.connected,
                    drops: outcome.drops, sentBitsPerSecond: link.sentBitsPerSecond(now: now),
                    recentBitsPerSecond: link.recentBitsPerSecond(now: now)))
        }
        let plan = farPlanner.step(states, now: now)
        let noted = farLevels.note(plan, now: now)
        for line in noted.lines {
            log(line)
        }
        violations += noted.violations.map { String(format: "%.3f", now) + " " + $0 }
        let selected = NodeInputPlanner.plan(scenes: scenes).selected
        inputFanout.setAvailable(Set(selected))
        inputFanout.setFarAvailable(plan.streaming)
        let items = selected.compactMap { id -> NodeInputItem? in
            let source = Self.sourceSize(id)
            return NodeInputBudget.targetSize(width: source.width, height: source.height).map {
                NodeInputItem(id: id, width: $0.width, height: $0.height, fps: NodeInputBudget.fullFrameRate)
            }
        }
        await hub.setInputs(NodeInputs(items: items).attaching(plan.far))
        await pump()
        for node in nodes {
            await openInputs(node)
        }
    }

    /// Máy con mở, đổi, đóng luồng theo `inputs` đã nhận: yêu cầu đi qua `HTTPRequestParser`, bảng đường và bộ phát thật.
    private func openInputs(_ node: SimNode) async {
        guard node.linkUp, node.streamOpened else {
            node.farInputs.open = [:]
            return
        }
        var open: [InputSourceID: NodeInputProfile] = [:]
        for item in node.farInputs.items {
            guard case .stream(let profile) = node.farInputs.book.choice(for: item, link: node.client.link, now: now)
            else {
                continue
            }
            guard node.farInputs.open[item.id] != profile else {
                open[item.id] = profile
                continue
            }
            let status = await openInput(item.id, profile: profile, node: node)
            log("\(node.name) xin hình \(item.id.rawValue) hồ sơ \(profile.rawValue): \(status)")
            if status == 200 {
                open[item.id] = profile
            } else if status == 409 {
                node.farInputs.book.refused(item.id, now: now)
            }
        }
        node.farInputs.book.keep(Set(node.farInputs.items.map(\.id)))
        node.farInputs.open = open
        await deliver(node.index, .inputsReceiving(Set(open.keys)))
        await deliver(
            node.index,
            .inputsReceived(
                open.sorted { $0.key < $1.key }.map { id, profile in
                    let item = node.farInputs.items.first { $0.id == id }
                    let height = profile == .far ? item?.far?.height : item?.height
                    return NodeReceivedInput(id: id, profile: profile, height: height ?? 0)
                }))
    }

    private func openInput(_ id: InputSourceID, profile: NodeInputProfile, node: SimNode) async -> Int {
        var parser = HTTPRequestParser(maxBody: HTTPRequestParser.maxBodyLimit)
        guard let request = node.client.inputRequest(id, profile: profile),
            case .request(let http) = parser.feed(Self.httpBytes(request)[...])
        else {
            return 400
        }
        let response = await router.respond(to: http, from: node.peer, now: clock.date)
        guard case .input(let nodeID, let source, let wanted) = response else {
            return response.status
        }
        switch await inputFanout.open(source, for: nodeID, profile: wanted) {
        case .stream: return 200
        case .noProfile: return 409
        case .busy: return 503
        default: return 404
        }
    }

    /// Cỡ hình gốc giả định: Zoom 720p, còn lại 1080p.
    private static func sourceSize(_ id: InputSourceID) -> (width: Int, height: Int) {
        id.rawValue.hasPrefix("zoom") ? (1280, 720) : (1920, 1080)
    }

    static func describeFar(_ inputs: NodeInputs) -> String {
        let far = inputs.items.compactMap { item in
            item.far.map { "\(item.id.rawValue) " + ($0.paused ? "tạm dừng" : "\($0.height)p") }
        }
        return far.isEmpty ? "" : "; đường xa: " + far.joined(separator: ", ")
    }

    // MARK: - Buổi nhóm phòng phụ (TM.18)

    /// Như tầng ứng dụng: Trang chờ nằm trong tuỳ chọn chung, hub chỉ gửi cho máy con đường xa.
    private func applyHolding() async {
        guard let holding else {
            return
        }
        for node in nodes {
            var options = await hub.currentOptions(for: node.nodeID) ?? NodeOptions()
            options.holding = holding
            await hub.setOptions(options, for: node.nodeID)
        }
    }

    private func noteJournal() async {
        guard let live else {
            return
        }
        let delays = playouts.compactMap { name, delay in find(name).map { ($0.nodeID, delay) } }
        let holdings = holding.map { page in Dictionary(nodes.map { ($0.nodeID, page) }) { $1 } } ?? [:]
        let snapshot = NodeStatusSnapshot(
            live: live, statuses: await hub.statuses(now: clock.date), playouts: Dictionary(delays) { $1 },
            holding: holdings, now: clock.date)
        journals.observe(snapshot, now: clock.date)
    }

    private func printJournal() {
        let names = Dictionary(nodes.map { ($0.nodeID, $0.name) }) { first, _ in first }
        for service in journals.services {
            for line in service.text(names: names, timeZone: .gmt).split(separator: "\n") {
                log("nhật ký: \(line)")
            }
        }
    }

    /// Bất biến của nhật ký: không quá trần, mọi `lost` có `restored` hoặc là lần mất cuối của buổi.
    private func checkJournals() {
        for service in journals.services {
            if service.entries.count > NodeServiceJournal.maxEntries {
                violations.append("nhật ký quá \(NodeServiceJournal.maxEntries) mục")
            }
            for node in nodes {
                let kinds = service.entries.filter {
                    $0.node == node.nodeID && [.lost, .restored].contains($0.kind)
                }.map(\.kind)
                for (first, second) in zip(kinds, kinds.dropFirst()) where first == second {
                    violations.append("nhật ký \(node.name): hai mục \(first.rawValue) liền nhau")
                }
            }
        }
    }

    /// Thay máy chủ bằng một lần chạy mới: `epoch` mới, danh sách máy con nạp từ bản lưu.
    private func newHost(archive: NodeRegistryArchive, term: Int, since: Date?) async {
        generation += 1
        topologyChangedAt = now
        let epoch = Self.countedUUID(prefix: "EEEEEEEE", UInt64(generation))
        epochs.append(epoch)
        epochTerms[epoch] = term
        let source = source
        let clock = clock
        registry = NodeRegistry(
            masterID: Self.masterID, masterName: Self.masterName, randomBytes: { source.bytes($0) },
            makeUUID: { source.uuid() })
        await registry.load(archive)
        hub = NodeHub(
            masterID: Self.masterID, masterName: Self.masterName, epoch: epoch, term: term, termSince: since,
            clock: { clock.date })
        router = NodeRouter(registry: registry, hub: hub, clock: { clock.date })
    }

    private func printStatus() async {
        if serverUp {
            for status in await hub.statuses(now: clock.date) {
                let name = nodes.first { $0.nodeID == status.nodeID }?.name ?? status.nodeID.description
                let behind = status.behind.keys.sorted { $0.rawValue < $1.rawValue }
                    .map { "\($0.rawValue) \(status.behind[$0] ?? 0)" }
                var parts = [
                    "trạng thái \(name): \(status.health.rawValue)", status.connected ? "đang nối" : "không nối",
                ]
                if !behind.isEmpty {
                    parts.append("chậm " + behind.joined(separator: ", "))
                }
                if status.epochMismatch {
                    parts.append("khác epoch")
                }
                let warnings = status.warnings.map(Self.describe)
                parts.append("cảnh báo: " + (warnings.isEmpty ? "không" : warnings.joined(separator: "; ")))
                log(parts.joined(separator: ", "))
                if status.link == .far {
                    log("đường \(name): đường xa, " + Self.describe(status.linkStats, grade: status.linkGrade))
                }
            }
        } else {
            log("trạng thái: máy chủ đang tắt")
        }
        for node in nodes where !node.retired {
            guard let estimate = node.client.clock.estimate else {
                log("đồng hồ \(node.name): chưa có ước lượng")
                continue
            }
            let truth = trueOffset(node)
            let skewEstimate = Self.masterBase - Self.nodeUptimeBase - estimate.offset
            log(
                "đồng hồ \(node.name): lệch ước lượng \(Self.ms(skewEstimate)) ms, thật \(Self.ms(node.skew)) ms, "
                    + "sai \(Self.ms(estimate.offset - truth)) ms, khứ hồi \(Self.ms(estimate.roundTrip).dropFirst()) ms"
            )
        }
    }

    private func trueOffset(_ node: SimNode) -> TimeInterval {
        Self.masterBase - Self.nodeUptimeBase - node.skew
    }

    // MARK: - Máy dự phòng (TM.11)

    static let standbyTickInterval: TimeInterval = 0.5
    /// Một bước nhận quyền, và mở lại ứng dụng, mất chừng này trong mô phỏng.
    static let stepDuration: TimeInterval = 0.05
    static let relaunchDuration: TimeInterval = 2

    enum StandbyCall: Sendable {
        case registry(version: UInt64)
        case progress
        case answer
        case ask
    }

    /// Bản sao và bộ nhận quyền của máy dự phòng.
    struct SimStandby {
        var policy = TakeoverPolicy()
        var state: StandbyStateEnvelope?
        var registry: NodeRegistryArchive?
        var registryVersion: UInt64 = 0
        /// Dấu nhận quyền đã "ghi đĩa".
        var marker: TakeoverMarker?
        var since: Date?
        /// Tiến trình mới chưa mở xong trước giờ này.
        var startsAt: TimeInterval = 0

        var isReady: Bool { state != nil && registry != nil }
    }

    /// Trạng thái buổi nhóm rút gọn: cảnh của ba vai.
    struct SimSnapshot: Codable {
        var scenes: [String: RenderScene]
    }

    enum Route: Equatable {
        case open(Int)
        case refused
        case silent
    }

    private func host(_ generation: Int) -> Rival? {
        if generation == self.generation, serverUp {
            return Rival(hub: hub, router: router, generation: generation, endpoint: announced(masterEndpoint, hub))
        }
        return rival?.generation == generation ? rival : nil
    }

    private func announced(_ endpoint: NodeMasterEndpoint, _ hub: NodeHub) -> NodeMasterEndpoint {
        var endpoint = endpoint
        endpoint.term = hub.term
        return endpoint
    }

    private func route(from node: SimNode, to endpoint: NodeMasterEndpoint) -> Route {
        guard node.linkUp else {
            return .refused
        }
        if node.cutFrom == endpoint.host || silentHosts.contains(endpoint.host) {
            return .silent
        }
        for candidate in [host(generation), rival].compactMap({ $0 }) where candidate.endpoint.host == endpoint.host {
            return .open(candidate.generation)
        }
        return .refused
    }

    /// Bonjour: báo mọi máy chủ đang chạy mà máy con thấy được, máy cũ trước.
    private func announce(to node: SimNode) {
        guard node.linkUp, !node.retired else {
            return
        }
        for candidate in [rival, host(generation)].compactMap({ $0 }) where node.cutFrom != candidate.endpoint.host {
            schedule(now + delay(node), .client(node.index, .masterFound(candidate.endpoint), link: node.link))
        }
        if impostor != nil {
            schedule(now + delay(node), .client(node.index, .masterFound(Self.impostorEndpoint), link: node.link))
        }
    }

    // MARK: - Máy lạ (TM.19)

    /// Máy lạ trả lời theo kiểu đã đặt. Bất biến: máy con không bao giờ gửi mã thiết bị tới nó.
    private func impostorArrive(_ index: Int, _ request: NodeRequest, stream: Bool, link: Int) async {
        let node = nodes[index]
        if request.headers["Authorization"] != nil {
            violations.append(String(format: "%.3f", now) + " \(node.name) gửi mã thiết bị cho máy lạ")
        }
        var status = 401
        var body = NodeCoding.encodeLine(NodeErrorBody(error: "token")) ?? "{}"
        if request.path == NodeProof.path, let mode = impostor {
            switch mode {
            case .old:
                status = 404
                body = NodeCoding.encodeLine(NodeErrorBody(error: "not-found")) ?? "{}"
            case .badProof:
                status = 200
                body =
                    NodeCoding.encodeLine(
                        NodeProveReply(
                            addr: Self.impostorEndpoint.host, epoch: UUID(hashing: "node-replay:impostor"),
                            masterID: Self.masterID, proof: String(repeating: "Q", count: NodeRegistry.tokenLength),
                            status: .paired, term: 99)) ?? "{}"
            case .relay:
                // Chuyển sang máy chủ thật: nó ký đúng nhưng ký địa chỉ của chính nó.
                if let real = host(generation) {
                    var forwarded = request
                    forwarded.endpoint = real.endpoint
                    var parser = HTTPRequestParser(maxBody: HTTPRequestParser.maxBodyLimit)
                    if case .request(let http) = parser.feed(Self.httpBytes(forwarded)[...]) {
                        var peer = NodePeer(address: Self.impostorEndpoint.host, isLocal: true)
                        peer.localAddress = real.endpoint.host
                        if case .full(let code, _, let data) = await real.router.respond(
                            to: http, from: peer, now: clock.date)
                        {
                            status = code
                            body = String(decoding: data, as: UTF8.self)
                        }
                    }
                } else {
                    status = 404
                    body = NodeCoding.encodeLine(NodeErrorBody(error: "not-found")) ?? "{}"
                }
            case .unauthorized:
                break
            }
        }
        schedule(
            now + delay(node),
            .client(index, .response(request.id, status: status, headers: [:], body: body), link: link))
    }

    private func setStandby(_ name: String?, auto: Int?) async {
        guard serverUp else {
            return
        }
        let node = name.flatMap(find)
        standbyName = name
        if let node, node.standby == nil {
            node.standby = SimStandby(policy: TakeoverPolicy(term: node.client.highestTerm))
            schedule(now + Self.standbyTickInterval, .standbyTick(node.index))
        }
        standbyNotice = StandbyNotice(
            library: 1, settings: 1, registry: standbyNotice.registry + 1, autoTakeover: auto)
        let known = await hub.setStandby(node?.nodeID)
        log(
            "máy chủ đặt máy dự phòng: " + (name ?? "không")
                + (standbyNotice.autoTakeover.map { ", tự nhận sau \($0) giây" } ?? "") + (known ? "" : " (chưa ghép)"))
        await hub.setStandbyRegistry(Data(await registry.archive.encoded().utf8))
        await hub.setStandbyNotice(standbyNotice)
        await publishStandbyState()
        await pump()
    }

    /// Máy chủ mở lại: tầng ứng dụng đặt lại máy dự phòng đã lưu.
    private func restoreStandby() async {
        guard let standbyName, let node = find(standbyName), !node.retired else {
            return
        }
        _ = await hub.setStandby(node.nodeID)
        await hub.setStandbyRegistry(Data(await registry.archive.encoded().utf8))
        await hub.setStandbyNotice(standbyNotice)
        await publishStandbyState()
    }

    private func publishStandbyState() async {
        guard standbyName != nil, serverUp else {
            return
        }
        standbySeq += 1
        let snapshot = SimSnapshot(
            scenes: Dictionary(scenes.map { ($0.key.rawValue, $0.value) }, uniquingKeysWith: { first, _ in first }))
        if let line = NodeCoding.encodeLine(snapshot),
            let envelope = StandbyStateEnvelope(term: hub.term, seq: standbySeq, snapshot: Data(line.utf8))
        {
            await hub.setStandbyState(envelope)
        }
    }

    /// Máy cũ còn sống và người trực ở đó vẫn bấm: không máy con nào được vẽ cảnh này.
    private func publishFromRival(_ revision: UInt64) async {
        guard let rival else {
            return
        }
        let scene = RenderScene(
            revision: revision + 1000, canvasSize: .fullHD, layers: [renderLayer(.text("Máy cũ \(revision)"))])
        let empty = RenderScene.empty(canvas: .fullHD)
        await rival.hub.publish(
            ScenePublication(program: scene, broadcast: empty, stage: empty), now: clock.date)
    }

    /// Mỗi giây: nhịp tim, máy cũ đã giao quyền thì thôi, và soát "mọi máy con theo máy có nhiệm kỳ cao nhất".
    private func standbyUpkeep() async {
        guard standbyName != nil || rival != nil else {
            return
        }
        if serverUp {
            let age = stalledAt.map { Int(((now - $0) * 1000).rounded()) } ?? 20
            await hub.beat(StandbyBeat(term: hub.term, at: clock.date, uiAge: age, frameAge: 16, live: true))
            if case .accepted(let term) = await hub.handoverStatus(now: clock.date) {
                log("máy chính đã giao quyền (nhiệm kỳ \(term)), đóng máy chủ")
                await hub.shutdown()
                await pump()
                serverUp = false
                topologyChangedAt = now
            }
        }
        guard now - topologyChangedAt >= Self.settleTime, let best = host(generation) else {
            return
        }
        for node in nodes where node.linkUp && !node.retired && node.cutFrom == nil {
            guard node.client.phase == .online, node.subscriptionGeneration != best.generation else {
                continue
            }
            violations.append(String(format: "%.3f", now) + " \(node.name) còn theo máy chủ nhiệm kỳ thấp")
        }
    }

    private func killMaster(silent: Bool) async {
        guard serverUp else {
            return
        }
        log("máy chính " + (silent ? "mất điện" : "chết"))
        serverUp = false
        oldTerm = hub.term
        topologyChangedAt = now
        if silent {
            silentHosts.insert(masterEndpoint.host)
        }
        for node in nodes where node.subscriptionGeneration == generation {
            node.subscription = nil
            if !silent, let stream = node.streamRequest, node.linkUp {
                let event: NodeClientEvent = node.streamOpened ? .streamClosed(stream) : .requestFailed(stream)
                schedule(now + delay(node), .client(node.index, event, link: node.link))
            }
        }
    }

    private func split(_ on: Bool) async {
        guard let standbyName, let node = find(standbyName) else {
            return
        }
        log("dây giữa máy chính và \(standbyName) " + (on ? "đứt" : "nối lại"))
        topologyChangedAt = now
        if on {
            node.cutFrom = masterEndpoint.host
            return
        }
        node.cutFrom = nil
        if !node.retired {
            // Kết nối cũ đã mất gói: đóng rồi nối lại.
            await dropSubscription(node)
            if let stream = node.streamRequest {
                schedule(now + delay(node), .client(node.index, .streamClosed(stream), link: node.link))
            }
        } else if let rival {
            askOldMaster(term: rival.hub.term, isRunning: true)
        }
    }

    private func masterProbed() async {
        if let rival {
            // Người trực ở máy cũ chọn "Làm máy dự phòng cho máy đó": máy cũ thôi làm máy chủ.
            askOldMaster(term: rival.hub.term, isRunning: true)
            await rival.hub.shutdown()
            await pump()
            self.rival = nil
            return
        }
        silentHosts.remove(Self.endpoint.host)
        guard !askOldMaster(term: oldTerm, isRunning: false), !serverUp else {
            return
        }
        masterEndpoint = Self.endpoint
        await restart()
    }

    /// `true` khi máy cũ thấy máy có nhiệm kỳ cao hơn và hỏi.
    @discardableResult
    private func askOldMaster(term: Int, isRunning: Bool) -> Bool {
        let own = StandbyTermRecord.load(StandbyTermRecord(term: term).encoded())
        let found = serverUp ? [MasterStartup.Found(term: hub.term, since: hub.termSince)] : []
        guard case .ask(let other) = MasterStartup.decide(own: own, found: found) else {
            log("máy chính cũ (nhiệm kỳ \(term)): không thấy máy nào có nhiệm kỳ cao hơn, chạy như thường")
            return false
        }
        let since =
            other.since.map { String(format: " từ giây %.1f", $0.timeIntervalSince1970 - Self.masterBase) } ?? ""
        log(
            "máy chính cũ (nhiệm kỳ \(term)) hỏi: máy dự phòng đang điều khiển, nhiệm kỳ \(other.term)" + since
                + (isRunning ? ", vẫn giữ hình" : ""))
        return true
    }

    private func handOver() async {
        guard serverUp else {
            return
        }
        let next = StandbyHandover(
            term: StandbyTerm.next(after: hub.term),
            deadline: clock.date.addingTimeInterval(StandbyHandover.window))
        await publishStandbyState()
        oldTerm = hub.term
        let sent = await hub.handOver(next, now: clock.date)
        log("máy chính chuyển quyền, nhiệm kỳ \(next.term)" + (sent ? "" : ": không có máy dự phòng đang nối"))
        await pump()
    }

    private func requestHandover(_ name: String) {
        guard let node = find(name) else {
            return
        }
        // Mã yêu cầu theo giờ kịch bản để đầu ra lặp lại được.
        let id = Self.countedUUID(prefix: "BBBBBBBB", UInt64(max(now, 0) * 1000))
        log("\(name) xin giao quyền")
        if let request = node.client.standbyHandoverRequest(StandbyHandoverRequest(id: id)) {
            sendStandby(request, .ask, node: node)
        }
    }

    private func standbyEffect(_ effect: StandbyClientEffect, node: SimNode) async {
        switch effect {
        case .role(let isStandby):
            log("\(node.name) " + (isStandby ? "làm máy dự phòng" : "thôi làm máy dự phòng"))
            await takeover(node.index, .roleChanged(isStandby: isStandby))
        case .connected(let term):
            await takeover(node.index, .masterConnected(term: term))
        case .beat(let beat):
            await takeover(node.index, .beat(beat))
        case .state(let state):
            node.standby?.state = state
            log("\(node.name) giữ ảnh chụp n\(state.term) s\(state.seq)")
            await replicaChanged(node)
        case .notice(let notice):
            await takeover(node.index, .autoTakeoverChanged(notice.autoTakeover))
            if let standby = node.standby, standby.registryVersion != notice.registry,
                let request = node.client.standbyRequest(path: StandbyPath.registry)
            {
                sendStandby(request, .registry(version: notice.registry), node: node)
            }
        case .handover(let handover):
            let masterNow = node.client.masterDate(now: NodeClientTime(uptime: uptime(node)))
            await takeover(node.index, .handover(handover, masterNow: masterNow))
        }
    }

    private func replicaChanged(_ node: SimNode) async {
        guard let standby = node.standby else {
            return
        }
        await takeover(node.index, .replicaChanged(ready: standby.isReady))
        let ack = StandbyAck(
            term: node.client.highestTerm, seq: standby.state?.seq ?? 0, library: .init(have: 1, need: 1),
            ready: standby.isReady)
        if let request = node.client.standbyAckRequest(ack) {
            sendStandby(request, .progress, node: node)
        }
    }

    private func sendStandby(_ request: NodeRequest, _ call: StandbyCall, node: SimNode) {
        stats.requests += 1
        switch route(from: node, to: request.endpoint) {
        case .open(let generation):
            schedule(
                now + delay(node),
                .standbyArrive(node.index, request, call, link: node.link, generation: generation))
        case .refused, .silent:
            schedule(
                now + NodeClient.requestTimeout(node.client.link),
                .standbyResult(node.index, call, status: nil, body: Data(), link: node.link))
        }
    }

    private func standbyArrive(
        _ index: Int, _ request: NodeRequest, _ call: StandbyCall, link: Int, generation: Int
    ) async {
        let node = nodes[index]
        var status: Int?
        var body = Data()
        var parser = HTTPRequestParser(maxBody: HTTPRequestParser.maxBodyLimit)
        if let host = host(generation), link == node.link,
            case .request(let http) = parser.feed(Self.httpBytes(request)[...]),
            case .full(let code, _, let data) = await host.router.respond(to: http, from: node.peer, now: clock.date)
        {
            status = code
            body = data
        }
        schedule(now + delay(node), .standbyResult(index, call, status: status, body: body, link: link))
    }

    private func standbyResult(_ index: Int, _ call: StandbyCall, status: Int?, body: Data, link: Int) async {
        let node = nodes[index]
        guard node.standby != nil, link == node.link else {
            return
        }
        switch call {
        case .progress:
            break
        case .ask:
            let answer = StandbyReclaim.Answer(status: status, body: String(decoding: body, as: UTF8.self))
            log("\(node.name) xin giao quyền: \(answer)")
        case .registry(let version):
            guard status == 200 else {
                log("\(node.name) kéo danh sách máy con: " + (status.map { "máy chủ trả \($0)" } ?? "không được"))
                return
            }
            let archive = NodeRegistryArchive.decode(String(decoding: body, as: UTF8.self))
            node.standby?.registry = archive
            node.standby?.registryVersion = version
            log("\(node.name) giữ danh sách máy con v\(version) (\(archive.nodes.count) máy)")
            await replicaChanged(node)
        case .answer:
            log("\(node.name) trả lời chuyển quyền: " + (status.map { "máy chủ trả \($0)" } ?? "không tới"))
            let answer: TakeoverPolicy.HandoverAnswer =
                switch status {
                case 200: .accepted
                case .some: .refused
                case nil: .failed
                }
            await takeover(index, .handoverAnswered(answer))
        }
    }

    private func takeover(_ index: Int, _ event: TakeoverPolicy.Event) async {
        let node = nodes[index]
        guard var standby = node.standby, now >= standby.startsAt else {
            return
        }
        let effects = standby.policy.handle(event, now: NodeClientTime(uptime: uptime(node)))
        node.standby = standby
        for effect in effects {
            switch effect {
            case .phaseChanged(let phase):
                log("\(node.name) dự phòng: " + Self.describe(phase))
            case .confirmTakeover:
                log("\(node.name) hỏi: máy chính vẫn đang chạy, nhận điều khiển?")
            case .perform(let step, let term):
                await perform(step, term: term, node: node)
            case .answerHandover(let term):
                let ack = StandbyAck(
                    term: term, seq: node.standby?.state?.seq ?? 0, library: .init(have: 1, need: 1), ready: true)
                if let request = node.client.standbyAckRequest(ack) {
                    sendStandby(request, .answer, node: node)
                }
            case .handoverCancelled:
                log("\(node.name) không nhận chuyển quyền")
            case .takeoverFailed(let step):
                log("\(node.name) nhận quyền hỏng ở bước \(step.rawValue)")
            case .takeoverFinished(let term, let failed):
                log(
                    "\(node.name) đang điều khiển, nhiệm kỳ \(term), chưa có: "
                        + Self.list(failed.map(\.rawValue)))
            case .askYield(let term):
                log("\(node.name) thấy máy có nhiệm kỳ \(term), hỏi người trực")
            }
        }
    }

    private func perform(_ step: TakeoverStep, term: Int, node: SimNode) async {
        log("\(node.name) bước \(step.rawValue)")
        var ok = true
        switch step {
        case .saveState:
            let marker = node.standby?.policy.marker
            node.standby?.marker = marker
            node.standby?.since = clock.date
        case .relaunch:
            // Tiến trình cũ thoát: thôi là máy con; tiến trình mới đi tiếp từ dấu nhận quyền.
            await dropSubscription(node)
            node.streamRequest = nil
            node.retired = true
            if let marker = node.standby?.marker {
                node.standby?.policy = TakeoverPolicy(resuming: marker)
                node.standby?.startsAt = now + Self.relaunchDuration
            }
            return
        case .restoreState:
            let snapshot = node.standby?.state.flatMap {
                NodeCoding.decode(SimSnapshot.self, from: String(decoding: $0.snapshot, as: UTF8.self))
            }
            ok = snapshot != nil
            for target in OutputTarget.allCases {
                if var scene = snapshot?.scenes[target.rawValue] {
                    scene.revision = 1
                    scenes[target] = scene
                }
            }
        case .advertise:
            await becomeMaster(node, term: term)
        case .saveTerm, .switchMode, .applySettings, .loadNodes, .deviceCommand, .report:
            break
        }
        schedule(now + Self.stepDuration, .takeover(node.index, .stepFinished(step, ok: ok)))
    }

    /// Máy dự phòng bật máy chủ `/node/` cùng `masterID`, nhiệm kỳ mới. Máy chủ cũ còn chạy thì thành ``Rival``.
    private func becomeMaster(_ node: SimNode, term: Int) async {
        if serverUp {
            rival = host(generation)
        }
        await newHost(archive: node.standby?.registry ?? NodeRegistryArchive(), term: term, since: node.standby?.since)
        // Máy này không còn là máy con của chính nó.
        await registry.revoke(node.nodeID)
        masterEndpoint = NodeMasterEndpoint(
            masterID: Self.masterID, name: Self.masterName, host: node.address, port: Self.endpoint.port)
        serverUp = true
        stalledAt = nil
        standbyName = nil
        for paired in await registry.nodes {
            await hub.register(nodeID: paired.id, assignment: paired.assignment)
        }
        if let manifest {
            await hub.setManifest(manifest)
        }
        await hub.publish(publication(), now: clock.date)
        for other in nodes {
            announce(to: other)
        }
    }

    static func describe(_ phase: TakeoverPhase) -> String {
        switch phase {
        case .inactive: "không phải máy dự phòng"
        case .following: "đang theo máy chính"
        case .suspect: "máy chính chậm phản hồi"
        case .asking(let condition): "bảng lớn, " + describe(condition)
        case .declined(let condition): "chưa cần, " + describe(condition)
        case .handingOver(let term): "đang nhận chuyển quyền, nhiệm kỳ \(term)"
        case .takingOver(let term): "đang nhận quyền, nhiệm kỳ \(term)"
        case .master(let term): "là máy chính, nhiệm kỳ \(term)"
        }
    }

    static func describe(_ condition: MasterCondition) -> String {
        switch condition {
        case .normal: "máy chính bình thường"
        case .suspect: "máy chính chậm phản hồi"
        case .lost: "mất liên lạc với máy chính"
        case .stalled: "máy chính đang đứng"
        }
    }

    // MARK: - Tiếng chương trình (TM.15)

    private func setProgramAudio(on: Bool, delayMs: Int, sources: [String: NodeAudioSource]) async {
        programAudio = NodeProgramAudio(on: on, delayMs: delayMs)
        audioSources.merge(sources) { $1 }
        let chosen = sources.keys.sorted().map { "\($0) \(sources[$0]?.rawValue ?? "")" }
        log(
            "máy chủ " + (on ? "bật gửi" : "tắt gửi") + " tiếng chương trình"
                + (chosen.isEmpty ? "" : "; " + chosen.joined(separator: ", ")))
        guard serverUp else {
            return
        }
        await applyProgramAudio()
        await pump()
    }

    /// Như tầng ứng dụng: đặt tuỳ chọn từng máy con, mở hay đóng bộ nén rồi mới báo máy con.
    private func applyProgramAudio() async {
        guard let programAudio else {
            return
        }
        for name in audioSources.keys.sorted() {
            guard let node = find(name), let source = audioSources[name] else {
                continue
            }
            await hub.setOptions(NodeOptions(audioSource: source), for: node.nodeID)
            if source != .program {
                programAudioFanout.close(for: node.nodeID)
            }
        }
        programAudioFanout.setRunning(programAudio.on)
        if !programAudio.on {
            encoderOpenedAt = nil
        } else if encoderOpenedAt == nil {
            encoderOpenedAt = now
            if let config = NodeProgramAudioRecord.config(NodeProgramAudioConfig(), pts: masterMs) {
                programAudioFanout.publish(config)
            }
        }
        pumpProgramAudio()
        await hub.setProgramAudio(programAudio)
    }

    private var masterMs: UInt64 { UInt64((clock.date.timeIntervalSince1970 * 1000).rounded()) }

    /// Mỗi nhịp 1 giây máy chủ phát một khung giả (khung thật mỗi 21 ms) thu đúng lúc này.
    private func programAudioFrame() {
        guard let encoderOpenedAt else {
            return
        }
        let index = Int64(((now - encoderOpenedAt) * 48_000).rounded())
        let frame = NodeProgramAudioFrame(sampleIndex: index, pts: masterMs, packet: Data([0x21, 0x00]))
        if let record = NodeProgramAudioRecord.frame(frame) {
            programAudioFanout.publish(record)
        }
        pumpProgramAudio()
    }

    /// Đưa bản ghi đang chờ tới máy con; hàng máy chủ đã đóng thì máy con thấy đứt.
    private func pumpProgramAudio() {
        for node in nodes {
            guard let outbox = node.programAudioOutbox else {
                continue
            }
            let data = outbox.takePending().reduce(into: Data()) { $0.append($1) }
            node.programAudioDeliveredAt = max(now + delay(node), node.programAudioDeliveredAt)
            let at = node.programAudioDeliveredAt
            let attempt = node.programAudioAttempt
            if outbox.isClosed {
                outbox.finish()
                node.programAudioOutbox = nil
                schedule(
                    at,
                    .programAudioResult(
                        node.index, status: nil, retryAfter: nil, link: node.link, attempt: attempt))
            } else if !data.isEmpty {
                schedule(at, .programAudioBytes(node.index, data, link: node.link, attempt: attempt))
            }
        }
    }

    /// Thực hiện việc của đường tiếng ở máy con, hẹn lần xét kế tiếp, báo tình trạng khi đổi.
    private func programAudioActions(_ actions: [NodeProgramAudioSubscription.Action], node: SimNode) async {
        for action in actions {
            switch action {
            case .connect:
                node.programAudioAttempt += 1
                node.programAudioReceiver = NodeProgramAudioReceiver()
                let attempt = node.programAudioAttempt
                if node.linkUp, serverUp {
                    schedule(
                        now + delay(node),
                        .programAudioArrive(node.index, link: node.link, generation: generation, attempt: attempt))
                } else {
                    schedule(
                        now + Self.instantFailure,
                        .programAudioResult(
                            node.index, status: nil, retryAfter: nil, link: node.link, attempt: attempt))
                }
            case .disconnect:
                log("\(node.name) đóng đường tiếng chương trình")
                node.programAudioAttempt += 1
                node.programAudioOutbox?.finish()
                node.programAudioOutbox = nil
            }
        }
        node.programAudioTickToken += 1
        if let deadline = node.programAudio.nextDeadline {
            let at = max(deadline - Self.nodeUptimeBase - node.skew, now)
            schedule(at, .programAudioTick(node.index, token: node.programAudioTickToken))
        }
        if !node.programAudio.isWanted {
            await noteProgramAudio(.off, node: node)
        } else if !node.programAudio.isOpen {
            await noteProgramAudio(.silent, node: node)
        }
    }

    private func noteProgramAudio(_ state: NodeProgramAudioReport.State, node: SimNode) async {
        guard state != node.programAudioState, node.programAudioState != nil || state != .off else {
            return
        }
        node.programAudioState = state
        await deliver(node.index, .programAudioStatus(NodeProgramAudioReport(state: state)))
    }

    /// Máy chủ nhận `GET /node/program-audio`: qua `HTTPRequestParser`, bảng đường và bộ phát thật.
    private func programAudioArrive(_ index: Int, link: Int, generation: Int, attempt: Int) async {
        let node = nodes[index]
        guard link == node.link, node.linkUp, attempt == node.programAudioAttempt else {
            return
        }
        let back = now + delay(node)
        guard generation == self.generation, serverUp, let request = node.client.programAudioRequest() else {
            schedule(
                back, .programAudioResult(index, status: nil, retryAfter: nil, link: link, attempt: attempt))
            return
        }
        var parser = HTTPRequestParser(maxBody: HTTPRequestParser.maxBodyLimit)
        var status = 400
        var retryAfter: TimeInterval?
        if case .request(let http) = parser.feed(Self.httpBytes(request)[...]) {
            let peer = node.peer
            switch await router.respond(to: http, from: peer, now: clock.date) {
            case .programAudio(let nodeID):
                switch await programAudioFanout.open(for: nodeID) {
                case .notRunning: status = 404
                case .busy(let seconds):
                    status = 503
                    retryAfter = TimeInterval(seconds)
                case .stream(let outbox):
                    status = 200
                    node.programAudioOutbox = outbox
                    node.programAudioDeliveredAt = back
                }
            case let other:
                status = other.status
            }
        }
        schedule(
            back, .programAudioResult(index, status: status, retryAfter: retryAfter, link: link, attempt: attempt))
        pumpProgramAudio()
    }

    private func programAudioReceive(_ data: Data, node: SimNode) async {
        let time = uptime(node)
        node.programAudio.heard(now: time)
        let clock = node.client.clock
        let delay =
            node.programAudio.programAudio?.playbackDelay(
                playout: node.client.playoutDelay(now: NodeClientTime(uptime: uptime(node)))) ?? 0
        for event in node.programAudioReceiver.receive(data, now: time, clock: clock, delay: delay) {
            switch event {
            case .configure(let config):
                log("\(node.name) nhận cấu hình tiếng \(config.sampleRate) Hz, \(config.channels) kênh")
            case .gap:
                log("\(node.name) tiếng đứt quãng, neo lại")
            case .decode(let frame):
                guard node.programAudioState != .playing,
                    let anchor = node.programAudioReceiver.anchor(clock: clock, delay: delay)
                else {
                    continue
                }
                // Giờ máy chủ thật lúc mẫu ra loa trừ lúc thu: đúng bằng độ trễ phát trừ trễ bộ nén, cộng sai đồng hồ.
                let played = anchor.playTime(ofSample: frame.sampleIndex) + trueOffset(node)
                let lag = played - Double(frame.pts) / 1000
                log(
                    "\(node.name) phát tiếng chương trình, trễ \(Self.ms(lag)) ms"
                        + (anchor.isSynced ? "" : " (đồng hồ chưa sẵn sàng)"))
                await noteProgramAudio(.playing, node: node)
            }
        }
        await programAudioActions([], node: node)
    }

    // MARK: - Camera máy con (TM.12)

    /// Thực hiện việc của phía gửi ở máy con và hẹn lần xét kế tiếp.
    private func senderActions(_ actions: [NodeUplinkSenderState.Action], node: SimNode) {
        for action in actions {
            switch action {
            case .openCamera(let item):
                log("\(node.name) mở camera \(item.key) \(item.width)×\(item.height)")
            case .closeCamera(let id):
                log("\(node.name) tắt camera \(id.rawValue)")
            case .connect(let item):
                if node.linkUp, serverUp {
                    schedule(
                        now + delay(node),
                        .uplinkArrive(node.index, item.id, link: node.link, generation: generation))
                } else {
                    schedule(
                        now + Self.instantFailure,
                        .uplinkResult(node.index, item.id, status: nil, retryAfter: nil, link: node.link))
                }
            case .disconnect(let id):
                node.uplinkSessions.removeValue(forKey: id)?.close()
                drainUplinkLog()
            }
        }
        node.uplinkTickToken += 1
        if let deadline = node.sender.nextDeadline {
            let at = max(deadline - Self.nodeUptimeBase - node.skew, now)
            schedule(at, .uplinkTick(node.index, token: node.uplinkTickToken))
        }
    }

    /// Máy chủ nhận `POST /node/uplink/<id>`: đi qua `HTTPRequestParser` và bảng đường thật, rồi bộ nhận như
    /// `NodeConnection.serveUplink`; nhận thì máy con gửi ngay cấu hình và khung khoá.
    private func uplinkArrive(_ index: Int, _ id: InputSourceID, link: Int, generation: Int) async {
        let node = nodes[index]
        guard link == node.link, node.linkUp else {
            return
        }
        let back = now + delay(node)
        guard generation == self.generation, serverUp, let head = node.client.uplinkRequestHead(id) else {
            schedule(back, .uplinkResult(index, id, status: nil, retryAfter: nil, link: link))
            return
        }
        var parser = HTTPRequestParser(maxBody: HTTPRequestParser.maxBodyLimit)
        var status = 400
        var retryAfter: TimeInterval?
        if case .request(let http) = parser.feed(Array(head)) {
            let peer = node.peer
            switch await router.respond(to: http, from: peer, now: clock.date) {
            case .uplink(let nodeID, let source):
                switch await intake.open(source, from: nodeID) {
                case .notRequested: status = 404
                case .conflict: status = 409
                case .busy(let seconds):
                    status = 503
                    retryAfter = TimeInterval(seconds)
                case .accept(let session):
                    status = 101
                    node.uplinkSessions[source]?.close()
                    node.uplinkSessions[source] = session
                    _ = session.start()
                    _ = session.receive(Self.uplinkOpening(pts: UInt64(max(now, 0) * 1000)))
                }
            case let other:
                status = other.status
            }
        }
        drainUplinkLog()
        schedule(back, .uplinkResult(index, id, status: status, retryAfter: retryAfter, link: link))
    }

    /// Cấu hình 1280×720 và một khung khoá giả, như máy con gửi ngay sau `101`.
    static func uplinkOpening(pts: UInt64) -> Data {
        let sps = Data([0x67, 0x64, 0x00, 0x1F])
        let pps = Data([0x68, 0xEE, 0x3C, 0x80])
        var data = Data()
        if let config = NodeInputRecord.config(
            NodeInputConfig(width: 1280, height: 720, parameterSets: [sps, pps]), pts: pts),
            let bytes = NodeInputRecordWriter.encode(config)
        {
            data.append(bytes)
        }
        let frame = NodeInputRecord(
            type: .frame, isKeyFrame: true, pts: pts, payload: NodeH264.avcc([Data([0x65, 0x88, 0x84, 0x00])]))
        if let bytes = NodeInputRecordWriter.encode(frame) {
            data.append(bytes)
        }
        return data
    }

    /// Lập lại kế hoạch camera máy con từ bảng tình trạng của hub, như nhịp 1 giây của `NodeBridge`.
    private func replanUplinks() async {
        var states: [NodeID: NodeUplinkNodeState] = [:]
        for status in await hub.statuses(now: clock.date) {
            states[status.nodeID] = NodeUplinkNodeState(status: status)
        }
        var demands: [NodeUplinkDemand] = []
        for entry in cameraDemands {
            guard let node = find(entry.node) else {
                continue
            }
            let ref = NodeCameraRef(node: node.nodeID, key: entry.key)
            demands.append(
                NodeUplinkDemand(
                    id: InputSourceID.nodeCamera(node: node.nodeID, key: entry.key), camera: ref, rank: entry.rank))
        }
        let next = NodeUplinkPlanner.plan(demands: demands, nodes: states, previous: Set(uplinkPlan.order))
        let changed = next != uplinkPlan
        uplinkPlan = next
        intake.setRequested(next.owners)
        for paired in await registry.nodes {
            await hub.setUplinks(next.uplinks(for: paired.id), for: paired.id)
        }
        if changed {
            let sending = next.sending.map { entry in
                (nodes.first { $0.nodeID == entry.node }?.name ?? "?") + "·" + entry.item.key
            }
            let held = next.held.map { "\($0.id.rawValue) (\($0.reason.rawValue))" }
            log("máy chủ gửi camera máy con: " + Self.list(sending) + "; giữ: " + Self.list(held))
        }
        drainUplinkLog()
        await pump()
    }

    /// Nhịp 1 giây: kết nối còn mở nhận một nhịp `heartbeat` (máy con đứng hình), soát im lặng, lập lại kế hoạch,
    /// báo máy con các kết nối máy chủ đã đóng.
    private func uplinkUpkeep() async {
        let beat = NodeInputRecordWriter.encode(.heartbeat(pts: UInt64(max(now, 0) * 1000))) ?? Data()
        for node in nodes {
            for id in node.uplinkSessions.keys.sorted() {
                guard let session = node.uplinkSessions[id] else {
                    continue
                }
                if node.linkUp {
                    _ = session.receive(beat)
                }
                if session.expired() || session.isClosed {
                    session.close()
                    node.uplinkSessions[id] = nil
                    schedule(
                        now + delay(node), .uplinkResult(node.index, id, status: nil, retryAfter: nil, link: node.link))
                }
            }
        }
        drainUplinkLog()
        if !cameraDemands.isEmpty || !uplinkPlan.order.isEmpty || !uplinkPlan.held.isEmpty {
            await replanUplinks()
        }
        // Kết nối máy chủ đã đóng (thôi yêu cầu): máy con thấy đứt.
        for node in nodes {
            for id in node.uplinkSessions.keys.sorted() where node.uplinkSessions[id]?.isClosed == true {
                node.uplinkSessions[id] = nil
                schedule(
                    now + delay(node), .uplinkResult(node.index, id, status: nil, retryAfter: nil, link: node.link))
            }
        }
    }

    private func drainUplinkLog() {
        for (id, action) in uplinkLog.take() {
            switch action {
            case .configure(let config):
                log("máy chủ nhận camera \(id.rawValue): cấu hình \(config.width)×\(config.height)")
            case .frame(let record) where record.isKeyFrame:
                log("máy chủ nhận camera \(id.rawValue): khung khoá")
            case .frame, .heartbeat, .requestKeyFrame:
                break
            case .close(let reason):
                log("máy chủ đóng camera \(id.rawValue) (\(reason.rawValue))")
            }
        }
    }

    static func list(_ items: [String]) -> String {
        items.isEmpty ? "không" : items.joined(separator: ", ")
    }

    // MARK: - Soát cuối

    /// Sự kiện trạng thái so ở bất biến cuối (C6, TM.19 mục 8).
    static let stateEventNames: Set<String> = [
        NodeEventName.assign, NodeEventName.config, NodeEventName.testPattern, NodeEventName.manifest,
    ]

    /// C6: hết nghẽn thì vai, tuỳ chọn, Ảnh thử, số Danh sách cần có máy con đã nhận bằng máy chủ.
    private func checkStateEvents() async {
        let emptyPattern = NodeCoding.encodeLine(NodeTestPattern(displays: [], seconds: 0))
        for node in nodes where node.client.phase == .online && !node.retired && node.subscription != nil {
            for companion in await hub.companions(for: node.nodeID)
            where Self.stateEventNames.contains(companion.event) {
                let got = node.stateEvents[companion.event]
                if companion.event == NodeEventName.testPattern, companion.data == emptyPattern {
                    let off =
                        got.flatMap { NodeCoding.decode(NodeTestPattern.self, from: $0) }?.displays.isEmpty ?? true
                    if !off { violations.append("cuối: \(node.name) còn Ảnh thử, máy chủ đã tắt") }
                    continue
                }
                if got != companion.data {
                    violations.append("cuối: \(node.name) \(companion.event) khác máy chủ")
                }
            }
        }
    }

    private func checkSettled() async {
        await checkStateEvents()
        guard published else {
            return
        }
        for node in nodes where node.client.phase == .online && !node.retired {
            for channel in assignedChannels(node).sorted() {
                let latest: RenderScene?
                if channel.isPrivate {
                    latest = await hub.publishedScene(for: channel)
                } else {
                    latest = scenes[channel.target]
                }
                guard let latest else {
                    continue
                }
                let name = label(channel)
                guard let shown = node.presented[channel], shown.epoch == hub.epoch, shown.revision == latest.revision
                else {
                    let shown = node.presented[channel].map { "\(epochTag($0.epoch)) r\($0.revision)" } ?? "không có"
                    violations.append(
                        "cuối: \(node.name) \(name) vẽ \(shown), mới nhất \(epochTag(hub.epoch)) r\(latest.revision)")
                    continue
                }
                if shown.isComplete, shown.scene != latest {
                    violations.append("cuối: \(node.name) \(name) r\(shown.revision) khác cảnh máy chủ")
                }
            }
        }
    }

    private func summary(_ node: SimNode) -> NodeSimulationNode {
        let estimate = node.client.clock.estimate
        let truth = trueOffset(node)
        return NodeSimulationNode(
            name: node.name, phase: node.client.phase, assignment: node.client.assignment, latencyMs: node.latency,
            jitterMs: node.jitter, clockError: estimate.map { $0.offset - truth },
            fastestRoundTrip: estimate?.roundTrip,
            presented: Dictionary(
                node.presented.filter { !$0.key.isPrivate }.map { ($0.key.target, $0.value) },
                uniquingKeysWith: { first, _ in first }),
            presentedChannels: node.presented, playoutLags: node.playoutLags)
    }

    private func statLines() -> [String] {
        var result = [
            "hạt giống: \(seed)",
            "sự kiện mô phỏng: \(stats.events)",
            "yêu cầu HTTP: \(stats.requests)",
            "byte luồng: \(stats.streamBytes)",
            "cảnh vẽ: \(stats.presents)",
            "lần vào nối lại: \(stats.reconnects)",
            "vi phạm bất biến: \(violations.count)",
        ]
        for node in nodes {
            result.append(
                "máy con \(node.name): \(Self.describe(node.client.phase)), sự kiện luồng bỏ qua "
                    + "\(node.client.ignoredEvents), cảnh không đọc được \(node.client.gate.incompatibleCount)")
        }
        result.append(contentsOf: violations.map { "vi phạm: " + $0 })
        return result
    }

    // MARK: - Chữ

    private func epochTag(_ epoch: UUID) -> String {
        if let index = epochs.firstIndex(of: epoch) {
            return "e\(index + 1)"
        }
        return "e?"
    }

    /// Mili giây, một chữ số thập phân, có dấu.
    static func ms(_ seconds: Double) -> String {
        var value = (seconds * 10_000).rounded() / 10
        if value == 0 {
            value = 0
        }
        return String(format: "%+.1f", value)
    }

    static func describe(_ phase: NodeClientPhase) -> String {
        switch phase {
        case .searching: "đang tìm máy chủ"
        case .pairing: "đang ghép"
        case .connecting: "đang nối"
        case .online: "đã nối"
        case .reconnecting(let attempt): "nối lại lần \(attempt)"
        case .revoked: "bị gỡ"
        case .incompatible(let proto): "khác phiên bản (máy chủ \(proto))"
        }
    }

    static func describe(_ stats: NodeLinkStats?, grade: NodeLinkGrade?) -> String {
        guard let stats, let grade else {
            return "chưa đo"
        }
        return grade.rawValue
            + String(
                format: ", khứ hồi %.1f ms, dao động %.1f ms, mất gói %.1f%%", stats.roundTrip * 1000,
                stats.jitter * 1000, stats.lossPercent)
    }

    static func describe(_ warning: NodeWarning) -> String {
        switch warning {
        case .offline: "mất liên lạc"
        case .lagging: "chậm"
        case .versionMismatch: "khác phiên bản"
        case .missingMedia(_, let count): "thiếu \(count) media"
        case .missingFonts(_, let fonts): "thiếu phông " + fonts.joined(separator: ", ")
        case .noInputs(_, let inputs): "không có nguồn vào " + inputs.map(\.rawValue).joined(separator: ", ")
        case .noProgramAudio: "không nhận được tiếng chương trình"
        case .linkWeak: "đường yếu"
        case .holdingShown: "vừa hiện Trang chờ"
        case .remoteLost(_, let seconds): "phòng phụ mất liên lạc \(seconds) giây"
        case .unverifiedMaster: "thấy máy tự nhận là máy chủ"
        }
    }
}
