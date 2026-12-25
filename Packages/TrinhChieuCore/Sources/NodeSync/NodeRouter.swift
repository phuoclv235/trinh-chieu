import CoreModel
import Foundation
import LocalWeb

// Tệp nguy hiểm: tên đường, mã trạng thái và tên trường JSON ở đây là hợp đồng giữa máy chủ và máy con (hai máy có
// thể khác bản). Đổi thì tăng `NodeProtocolVersion.current` và sửa `docs/giao-thuc-may-con.md`.

/// Trả lời của bảng đường máy con. Tầng mạng (TM.5) ghi ra bằng `HTTPHead`.
public enum NodeResponse: Sendable, Hashable {
    /// Trả trọn một lần rồi đóng kết nối.
    case full(status: Int, headers: [String: String], body: Data)
    /// Mở luồng `text/event-stream`: tầng mạng đọc `NodeHub.messages(subscription)` và gọi `unsubscribe` khi đóng.
    case eventStream(headers: [String: String], subscription: NodeHub.Subscription)
    /// Phục vụ tệp media: bảng đường không đọc tệp. Tầng ứng dụng (TM.5) gọi `NodeMediaResponse.plan` với mục của
    /// Danh sách cần có (`NodeHub.manifestItem`) rồi đọc byte ở nền; mã ngoài danh sách là `404`.
    case media(nodeID: NodeID, request: NodeMediaRequest)
    /// Luồng Nguồn vào (TM.9, `GET /node/input/<id>`): bảng đường chỉ soát mã nguồn và mã thiết bị; tầng ứng dụng
    /// hỏi ``NodeInputServing`` (``NodeConnection``): không chuyển tiếp là `404`, quá ngân sách `503`, không có hồ sơ được
    /// xin (`?profile=far`, TM.17) `409`.
    case input(nodeID: NodeID, source: InputSourceID, profile: NodeInputProfile = .lan)
    /// Camera máy con gửi về (TM.12, `POST /node/uplink/<id>`): bảng đường đã soát mã thiết bị, `Upgrade` và nguồn nằm
    /// trong `uplinks` của đúng máy con; tầng ứng dụng hỏi ``NodeUplinkServing`` (``NodeConnection/serveUplink``): trả
    /// `101` rồi đọc bản ghi, `409` khi nguồn đã có kết nối, `503` khi quá ngân sách.
    case uplink(nodeID: NodeID, source: InputSourceID)
    /// Tiếng chương trình (TM.15, `GET /node/program-audio`): bảng đường đã soát mã thiết bị, công tắc và lựa chọn tiếng
    /// của máy con; tầng ứng dụng hỏi ``NodeProgramAudioServing`` (``NodeConnection/serveProgramAudio``).
    case programAudio(nodeID: NodeID)
    /// Tệp thư viện cho máy dự phòng (TM.11, `GET /node/standby/file/<đường dẫn>`): bảng đường đã soát vai, đường dẫn và
    /// tra mục trong ``LibraryManifest``; tầng ứng dụng đọc tệp ở nền (``NodeConnection/serveLibraryFile``).
    case standbyFile(nodeID: NodeID, request: StandbyFileRequest)

    public var status: Int {
        switch self {
        case .full(let status, _, _): status
        case .eventStream, .media, .input, .programAudio, .standbyFile: 200
        case .uplink: 101
        }
    }

    /// Máy con đã xác thực của các trả lời kéo dài (luồng, media); `nil` với trả lời trọn một lần.
    public var nodeID: NodeID? {
        switch self {
        case .full: nil
        case .eventStream(_, let subscription): subscription.nodeID
        case .media(let nodeID, _), .input(let nodeID, _, _), .uplink(let nodeID, _), .programAudio(let nodeID),
            .standbyFile(let nodeID, _):
            nodeID
        }
    }

    public var headers: [String: String] {
        switch self {
        case .full(_, let headers, _): headers
        case .eventStream(let headers, _): headers
        case .media, .input, .uplink, .programAudio, .standbyFile: NodeRouter.securityHeaders
        }
    }

    public var body: Data {
        if case .full(_, _, let body) = self {
            return body
        }
        return Data()
    }
}

/// Bên gọi của một yêu cầu, do tầng mạng điền. `isLocal` là kết quả lọc máy gọi trong mạng nội bộ (`PeerPolicy` và
/// kiểm `Host` của tầng ứng dụng, TM.5); bảng đường không tự lọc để `NodeSync` không phụ thuộc `ControlWeb`.
public struct NodePeer: Sendable, Hashable {
    /// Địa chỉ máy gọi (khoá giới hạn tốc độ ghép).
    public var address: String
    /// Được phép nối: trong mạng nội bộ, hay (TM.14) trong dải VPN đang bật.
    public var isLocal: Bool
    /// Đường nối (TM.14): `far` khi máy gọi ở dải VPN. Tầng ứng dụng đổi từ `PeerOrigin.remote`.
    public var link: NodeLink
    /// Địa chỉ phía máy này của kết nối TCP (TM.19), để ký `addr` của `POST /node/prove`; `nil` thì `addr` rỗng.
    public var localAddress: String?

    public init(address: String, isLocal: Bool, link: NodeLink = .lan, localAddress: String? = nil) {
        self.address = address
        self.isLocal = isLocal
        self.link = link
        self.localAddress = localAddress
    }
}

/// Thân `POST /node/pair`.
public struct NodePairBody: Sendable, Hashable, Codable {
    public var nodeID: NodeID
    public var name: String?
    /// Mã 6 số đang hiện trên màn của máy con.
    public var code: String
    public var app: NodeAppInfo
    /// Các màn đang cắm vào máy con (TM.6, tuỳ chọn): người trực thấy số màn ở yêu cầu ghép và gán vai được ngay sau
    /// khi ghép. Máy chủ bản cũ bỏ qua trường lạ; máy con bản cũ không gửi.
    public var displays: [NodeDisplay]?

    public init(nodeID: NodeID, name: String?, code: String, app: NodeAppInfo, displays: [NodeDisplay]? = nil) {
        self.nodeID = nodeID
        self.name = name
        self.code = code
        self.app = app
        self.displays = displays
    }
}

/// Trả lời `202` của `POST /node/pair` và `GET /node/pair/<requestID>` khi còn chờ.
public struct NodePairPending: Sendable, Hashable, Codable {
    public var requestID: UUID
    public var status: String

    public init(requestID: UUID, status: String = "pending") {
        self.requestID = requestID
        self.status = status
    }
}

/// Trả lời `200` của `GET /node/pair/<requestID>`: mã thiết bị, trả đúng một lần.
public struct NodePairApproved: Sendable, Hashable, Codable {
    public var token: String
    public var masterID: UUID
    public var masterName: String
    public var proto: Int

    public init(token: String, masterID: UUID, masterName: String, proto: Int = NodeProtocolVersion.current) {
        self.token = token
        self.masterID = masterID
        self.masterName = masterName
        self.proto = proto
    }
}

/// Thân lỗi: `{"error":"<mã>"}`, kèm `proto` của máy chủ khi khác phiên bản.
public struct NodeErrorBody: Sendable, Hashable, Codable {
    public var error: String
    public var proto: Int?

    public init(error: String, proto: Int? = nil) {
        self.error = error
        self.proto = proto
    }
}

/// Thân `GET /node/scene`.
public struct NodeSceneSnapshot: Sendable, Equatable, Codable {
    public var epoch: UUID
    /// Cảnh của các Đầu ra đích được gán; mỗi phần tử y như `data` của một sự kiện `scene`.
    public var scenes: [NodeSceneEnvelope]
    /// Phụ đề lớp hiệu ứng hiện tại (TM.10), chỉ khi máy con được gán Đầu ra chính và máy chủ đã từng đặt; vắng thì
    /// không có khoá (máy con bản cũ không thấy khác). Máy con nhận `resync` lấy lại phụ đề ở đây.
    public var captions: NodeCaptions?
    /// Nguồn vào đang chuyển tiếp (TM.9), khi máy chủ đã từng đặt; vắng thì không có khoá.
    public var inputs: NodeInputs?
    /// Phụ đề của các kênh riêng của Đầu ra chính (TM.8), mỗi gói có `look`; vắng khi không có (máy con bản cũ không
    /// thấy khác).
    public var lookCaptions: [NodeCaptions]?
    /// Camera của máy con này máy chủ đang cần (TM.12), khi máy chủ đã từng đặt cho nó; vắng thì không có khoá. Máy
    /// con nhận `resync` lấy lại ở đây (sự kiện `uplinks` có thể đã rơi khỏi hàng).
    public var uplinks: NodeUplinks?
    /// Lớp Âm thanh hiện tại (TM.13), khi máy chủ đã từng đặt; vắng thì không có khoá. Máy con nhận `resync` lấy lại ở
    /// đây.
    public var audio: NodeAudio?
    /// Tiếng chương trình (TM.15), khi máy chủ đã từng đặt; vắng thì không có khoá.
    public var programAudio: NodeProgramAudio?
    /// Độ trễ phát của máy con này (TM.16), khi máy chủ đã gửi `playout` cho nó; vắng thì không có khoá.
    public var playout: NodePlayout?
    /// Số phiên bản các phần bản sao (TM.11), chỉ cho máy dự phòng. Ảnh chụp trạng thái (`standbyState`) là JSON thô nên
    /// bảng đường ghép vào sau (``NodeRouter/scene(_:standbyState:)``), không nằm ở kiểu này.
    public var standby: StandbyNotice?

    public init(
        epoch: UUID, scenes: [NodeSceneEnvelope], captions: NodeCaptions? = nil, inputs: NodeInputs? = nil,
        lookCaptions: [NodeCaptions]? = nil, uplinks: NodeUplinks? = nil, audio: NodeAudio? = nil,
        programAudio: NodeProgramAudio? = nil, playout: NodePlayout? = nil
    ) {
        self.epoch = epoch
        self.scenes = scenes
        self.captions = captions
        self.inputs = inputs
        self.lookCaptions = lookCaptions
        self.uplinks = uplinks
        self.audio = audio
        self.programAudio = programAudio
        self.playout = playout
    }
}

/// Thân `POST /node/clock`: đồng hồ đơn điệu của máy con lúc gửi (giây).
public struct NodeClockRequest: Sendable, Hashable, Codable {
    public var t1: Double

    public init(t1: Double) {
        self.t1 = t1
    }
}

/// Trả lời `POST /node/clock`: `t2`, `t3` là giờ máy chủ (mili giây từ 1970, có phần lẻ).
public struct NodeClockReply: Sendable, Hashable, Codable {
    public var t1: Double
    public var t2: Date
    public var t3: Date

    public init(t1: Double, t2: Date, t3: Date) {
        self.t1 = t1
        self.t2 = t2
        self.t3 = t3
    }

    /// Mẫu đo cho `ClockEstimator`, khi máy con nhận trả lời lúc `t4`.
    public func sample(t4: TimeInterval) -> ClockSample {
        ClockSample(t1: t1, t2: t2, t3: t3, t4: t4)
    }
}

/// Bảng đường `/node/…` của máy chủ (giai đoạn 2b, mục 4.1), phần không đụng mạng. Hợp đồng:
/// `docs/giao-thuc-may-con.md`.
///
/// Thứ tự kiểm: máy gọi trong mạng nội bộ (`403`), đường (`404`) và phương thức (`405`), giới hạn tốc độ ghép
/// (`429`), mã thiết bị (`401`), trần thân (`413`), thân (`400`). Không ném lỗi.
public actor NodeRouter {
    /// Trả Danh sách cần có (JSON) của một máy con; `nil` khi chưa có. Không truyền thì đọc thẳng từ
    /// `NodeHub.setManifest`.
    public typealias ManifestProvider = @Sendable (NodeID) async -> String?

    public static let prefix = "/node/"
    /// Trần thân theo đường.
    public static let pairBodyLimit = 4 * 1024
    public static let clockBodyLimit = 1024
    public static let reportBodyLimit = 256 * 1024
    public static let standbyAckBodyLimit = 4 * 1024
    public static let handoverRequestBodyLimit = 1024
    /// Số lần `POST /node/pair` tối đa từ một địa chỉ trong `pairWindow` giây.
    public static let pairAttemptsPerWindow = 6
    public static let pairWindow: TimeInterval = 60
    /// Số lần `POST /node/prove` tối đa từ một địa chỉ trong `pairWindow` giây (TM.19).
    public static let proveAttemptsPerWindow = 30
    /// Số địa chỉ nhớ để giới hạn tốc độ tối đa.
    static let maxTrackedAddresses = 256
    /// Độ dài mã media tối đa trên đường dẫn.
    static let maxMediaIDLength = 256

    public static let securityHeaders: [String: String] = [
        "X-Content-Type-Options": "nosniff",
        "Cache-Control": "no-store",
    ]

    public nonisolated let registry: NodeRegistry
    public nonisolated let hub: NodeHub
    private let manifest: ManifestProvider?
    private let clock: @Sendable () -> Date
    private var pairAttempts: [String: [Date]] = [:]
    private var proveAttempts: [String: [Date]] = [:]
    /// Danh sách đã ghép chưa nạp được (Keychain quá hạn, macOS đang hỏi quyền; C4 dò lỗi 25/12): mã thiết bị lạ trả
    /// `503` kèm `Retry-After` thay vì `401`, để máy con chờ rồi nối lại chứ không xoá mã và đòi ghép lại.
    public private(set) var credentialsPending = false

    /// `clock` cho mốc `t3` của `POST /node/clock` (lúc trả); mọi việc khác dùng `now` của từng yêu cầu.
    public init(
        registry: NodeRegistry,
        hub: NodeHub,
        clock: @escaping @Sendable () -> Date = { Date() },
        manifest: ManifestProvider? = nil
    ) {
        self.registry = registry
        self.hub = hub
        self.clock = clock
        self.manifest = manifest
    }

    public static func handles(_ path: String) -> Bool {
        path == "/node" || path.hasPrefix(prefix)
    }

    enum Route: Equatable {
        case pair
        case pairPoll(String)
        /// TM.19: máy chủ chứng minh mình trước khi máy con gửi mã (`POST /node/prove`), không cần mã.
        case prove
        case events
        case scene
        case clock
        case report
        case manifest
        case media(String)
        /// TM.7: máy con rời máy chủ (`POST /node/leave`).
        case leave
        /// TM.9: luồng một Nguồn vào (`GET /node/input/<id>`).
        case input(String)
        /// TM.12: camera máy con gửi về (`POST /node/uplink/<id>`).
        case uplink(String)
        /// TM.15: luồng tiếng chương trình (`GET /node/program-audio`).
        case programAudio
        /// TM.11: nhiệm kỳ của máy chủ (`GET /node/term`), mọi máy có mã thiết bị.
        case term
        /// TM.11: các đường `/node/standby/…`, chỉ máy dự phòng.
        case standbyLibrary
        case standbyFile(String)
        case standbySettings
        case standbyRegistry
        case standbyAck
        case standbyRequestHandover

        var method: String {
            switch self {
            case .pair, .prove, .clock, .report, .leave, .uplink, .standbyAck, .standbyRequestHandover: "POST"
            case .pairPoll, .events, .scene, .manifest, .media, .input, .programAudio, .term, .standbyLibrary,
                .standbyFile, .standbySettings, .standbyRegistry:
                "GET"
            }
        }

        var isStandbyOnly: Bool {
            switch self {
            case .standbyLibrary, .standbyFile, .standbySettings, .standbyRegistry, .standbyAck,
                .standbyRequestHandover:
                true
            default: false
            }
        }

        init?(path: String) {
            switch path {
            case "/node/pair": self = .pair
            case NodeProof.path: self = .prove
            case "/node/events": self = .events
            case "/node/scene": self = .scene
            case "/node/clock": self = .clock
            case "/node/report": self = .report
            case "/node/manifest": self = .manifest
            case "/node/leave": self = .leave
            case NodeProgramAudio.path: self = .programAudio
            case "/node/term": self = .term
            case StandbyPath.library: self = .standbyLibrary
            case StandbyPath.settings: self = .standbySettings
            case StandbyPath.registry: self = .standbyRegistry
            case StandbyPath.ack: self = .standbyAck
            case StandbyPath.requestHandover: self = .standbyRequestHandover
            case _ where path.hasPrefix(StandbyPath.file):
                // Đường dẫn tệp có dấu `/`; rỗng hay xấu thì `400` sau khi soát vai.
                self = .standbyFile(String(path.dropFirst(StandbyPath.file.count)))
            default:
                if let rest = Self.suffix(path, after: "/node/pair/") {
                    self = .pairPoll(rest)
                } else if let rest = Self.suffix(path, after: "/node/media/") {
                    self = .media(rest)
                } else if let rest = Self.suffix(path, after: "/node/input/") {
                    self = .input(rest)
                } else if let rest = Self.suffix(path, after: "/node/uplink/") {
                    self = .uplink(rest)
                } else {
                    return nil
                }
            }
        }

        private static func suffix(_ path: String, after prefix: String) -> String? {
            guard path.hasPrefix(prefix) else {
                return nil
            }
            let rest = String(path.dropFirst(prefix.count))
            return rest.isEmpty || rest.contains("/") ? nil : rest
        }
    }

    /// `now`: giờ máy chủ lúc nhận xong yêu cầu (cũng là `t2` của `POST /node/clock`).
    public func respond(to request: HTTPRequest, from peer: NodePeer, now: Date) async -> NodeResponse {
        guard peer.isLocal else {
            return Self.error(403, "not-local")
        }
        guard let route = Route(path: request.path) else {
            return Self.error(404, "not-found")
        }
        guard request.method == route.method else {
            return Self.error(405, "method")
        }
        switch route {
        case .pair:
            return await pair(request, peer: peer, now: now)
        case .pairPoll(let raw):
            guard let requestID = UUID(uuidString: raw) else {
                return Self.error(400, "request-id")
            }
            return await poll(requestID, now: now)
        case .prove:
            return await prove(request, peer: peer, now: now)
        default:
            break
        }
        guard let nodeID = await authenticate(request) else {
            if credentialsPending, request.headers["authorization"]?.hasPrefix("Bearer ") == true {
                return Self.withHeader(Self.error(503, "credentials-pending"), "Retry-After", "5")
            }
            return Self.error(401, "token")
        }
        if route.isStandbyOnly, await hub.standbyNode != nodeID {
            return Self.error(403, "not-standby")
        }
        await registry.touch(nodeID, now: now)
        await hub.noteHeard(nodeID, now: now)
        switch route {
        case .events:
            // TM.14: ghi trước lời chào để `config` mang đúng đường nối.
            await registry.setLink(peer.link, for: nodeID)
            await hub.setLink(peer.link, for: nodeID)
            // TM.11: máy con đã theo một máy chủ nhiệm kỳ cao hơn thì máy này biết để hỏi người trực.
            if let seen = request.headers[NodeHello.termHeader.lowercased()].flatMap({ Int($0) }) {
                await hub.noteNodeTerm(seen)
            }
            return await events(request, nodeID: nodeID, now: now)
        case .scene:
            let looks = Self.acceptsLooks(request)
            let lookCaptions = await hub.currentLookCaptions(for: nodeID, acceptsLooks: looks)
            var snapshot = NodeSceneSnapshot(
                epoch: hub.epoch, scenes: await hub.currentScenes(for: nodeID, acceptsLooks: looks),
                captions: await hub.currentCaptions(for: nodeID, acceptsLooks: looks),
                inputs: await hub.currentInputs(for: nodeID),
                lookCaptions: lookCaptions.isEmpty ? nil : lookCaptions, uplinks: await hub.currentUplinks(for: nodeID),
                audio: await hub.currentAudio, programAudio: await hub.currentProgramAudio(for: nodeID),
                playout: await hub.currentPlayout(for: nodeID))
            guard await hub.standbyNode == nodeID else {
                return Self.encoded(200, snapshot)
            }
            snapshot.standby = await hub.currentStandbyNotice
            return Self.scene(snapshot, standbyState: await hub.currentStandbyState)
        case .clock:
            return clockSample(request, now: now)
        case .report:
            return await report(request, nodeID: nodeID, now: now)
        case .manifest:
            // Chưa có Danh sách cần có thì 404.
            let json: String?
            if let manifest {
                json = await manifest(nodeID)
            } else {
                json = await hub.manifestJSON(for: nodeID)
            }
            guard let json else {
                return Self.error(404, "no-manifest")
            }
            return Self.raw(200, json)
        case .media(let raw):
            guard let mediaID = Self.mediaID(raw) else {
                return Self.error(400, "media-id")
            }
            let media = NodeMediaRequest(
                id: mediaID, range: request.headers["range"], ifRange: request.headers["if-range"],
                ifNoneMatch: request.headers["if-none-match"])
            return .media(nodeID: nodeID, request: media)
        case .input(let raw):
            guard let decoded = raw.removingPercentEncoding, NodeInputItem.isValidID(decoded) else {
                return Self.error(400, "input-id")
            }
            let profile = NodeInputProfile(query: request.query[NodeInputProfile.queryName])
            // TM.17: hồ sơ đường xa chỉ dành cho máy con đang nối bằng đường xa.
            guard profile == .lan || peer.link == .far else {
                return Self.error(409, "no-profile")
            }
            return .input(nodeID: nodeID, source: InputSourceID(decoded), profile: profile)
        case .uplink(let raw):
            guard request.body.isEmpty else {
                return Self.error(413, "too-large")
            }
            guard let decoded = raw.removingPercentEncoding, NodeInputItem.isValidID(decoded),
                InputSourceID(decoded).isNodeCamera
            else {
                return Self.error(400, "input-id")
            }
            guard request.headers["upgrade"]?.lowercased() == NodeUplinkBudget.upgradeToken else {
                return Self.error(400, "upgrade")
            }
            let source = InputSourceID(decoded)
            // Chỉ nguồn máy chủ đang cần từ chính máy con này (máy con lạ không gửi được vào nguồn của máy khác).
            guard await hub.uplinkItem(source, for: nodeID) != nil else {
                return Self.error(404, "not-requested")
            }
            return .uplink(nodeID: nodeID, source: source)
        case .programAudio:
            guard await hub.currentProgramAudio?.on == true else {
                return Self.error(404, "not-running")
            }
            guard await hub.currentOptions(for: nodeID)?.audioSource == .program else {
                return Self.error(409, "not-program")
            }
            return .programAudio(nodeID: nodeID)
        case .term:
            return Self.encoded(200, await hub.termReply)
        case .standbyLibrary:
            return Self.standbyBody(await hub.standbyLibraryBody, missing: "no-library")
        case .standbySettings:
            return Self.standbyBody(await hub.standbySettingsBody, missing: "no-settings")
        case .standbyRegistry:
            return Self.standbyBody(await hub.standbyRegistryBody, missing: "no-registry")
        case .standbyFile(let raw):
            guard let path = raw.removingPercentEncoding, LibraryPath.isSafe(path) else {
                return Self.error(400, "path")
            }
            guard let item = await hub.standbyLibraryItem(path) else {
                return Self.error(404, "not-in-library")
            }
            return .standbyFile(
                nodeID: nodeID,
                request: StandbyFileRequest(
                    item: item, range: request.headers["range"], ifRange: request.headers["if-range"],
                    ifNoneMatch: request.headers["if-none-match"]))
        case .standbyAck:
            return await standbyAck(request, now: now)
        case .standbyRequestHandover:
            return await handoverRequest(request, nodeID: nodeID, now: now)
        case .leave:
            // Máy con rời có chủ ý: gỡ ngay (mã chết, luồng còn mở nhận `revoked`) thay vì báo mất liên lạc.
            await revoke(nodeID)
            return Self.encoded(200, ["result": "ok"])
        case .pair, .pairPoll, .prove:
            return Self.error(404, "not-found")
        }
    }

    // MARK: - Việc ở Cài đặt › Máy con

    /// Gỡ máy con: mã chết, luồng nhận `revoked`.
    public func revoke(_ nodeID: NodeID) async {
        await registry.revoke(nodeID, now: clock())
        await hub.revoke(nodeID)
    }

    /// Gán một màn của máy con; máy con nhận `assign` và cảnh mới ngay. `target` `nil` là Không dùng.
    /// Màn có Cảnh riêng giữ Cảnh đó khi đổi vai (TM.8). `false` khi không có máy con, mã màn sai, hay vượt trần kênh
    /// riêng.
    @discardableResult
    public func setAssignment(nodeID: NodeID, displayID: String, target: OutputTarget?, now: Date) async -> Bool {
        let look = await registry.node(nodeID)?.assignment.looks[displayID]
        let channel = target.map { NodeChannel(target: $0, look: look) }
        return await setChannel(nodeID: nodeID, displayID: displayID, channel: channel, now: now) == .applied
    }

    /// Gán một màn của máy con một kênh (vai gốc và Cảnh đầu ra riêng tuỳ chọn, TM.8); `nil` là Không dùng. Hỏi trần
    /// kênh riêng ở hub trước khi ghi: vượt thì không đổi gì, trả ``NodeAssignmentChange/tooManyPrivateChannels(limit:)``
    /// để giao diện báo. Máy con nhận `assign` và cảnh của kênh mới ngay (kênh riêng chưa có cảnh thì tới khi tầng ứng
    /// dụng dựng xong, ``NodeHub/publish(lookScenes:now:)``).
    public func setChannel(nodeID: NodeID, displayID: String, channel: NodeChannel?, now: Date) async
        -> NodeAssignmentChange
    {
        guard let candidate = await registry.previewChannel(nodeID: nodeID, displayID: displayID, channel: channel)
        else {
            return .unknownNode
        }
        guard await hub.admits(candidate, for: nodeID) else {
            return .tooManyPrivateChannels(limit: NodeHub.maxPrivateChannels)
        }
        guard let assignment = await registry.setChannel(nodeID: nodeID, displayID: displayID, channel: channel)
        else {
            return .unknownNode
        }
        return await hub.assignmentChanged(nodeID: nodeID, assignment: assignment, now: now)
    }

    // MARK: - Đường

    private func pair(_ request: HTTPRequest, peer: NodePeer, now: Date) async -> NodeResponse {
        guard allowPairAttempt(from: peer.address, now: now) else {
            return Self.withHeader(Self.error(429, "rate"), "Retry-After", String(Int(Self.pairWindow)))
        }
        guard request.body.count <= Self.pairBodyLimit else {
            return Self.error(413, "too-large")
        }
        guard let body = Self.decode(NodePairBody.self, request.body) else {
            return Self.error(400, "body")
        }
        let result = await registry.requestPairing(
            nodeID: body.nodeID, name: body.name, code: body.code, app: body.app, address: peer.address,
            displays: body.displays, link: peer.link, now: now)
        switch result {
        case .accepted(let requestID):
            return Self.encoded(202, NodePairPending(requestID: requestID))
        case .invalidCode:
            return Self.error(400, "code")
        case .versionMismatch(let expected):
            return Self.encoded(409, NodeErrorBody(error: "version", proto: expected))
        case .full:
            return Self.error(409, "too-many-nodes")
        case .busy:
            return Self.withHeader(Self.error(429, "busy"), "Retry-After", "30")
        }
    }

    /// `POST /node/prove` (TM.19 mục 4.1): không đọc `Authorization`; ký bằng mã của máy con kèm địa chỉ phía máy chủ
    /// của kết nối này (`NodePeer.localAddress`), để máy lạ chuyển tiếp câu hỏi sang máy chủ thật cũng không dùng được.
    private func prove(_ request: HTTPRequest, peer: NodePeer, now: Date) async -> NodeResponse {
        guard Self.allowAttempt(&proveAttempts, from: peer.address, limit: Self.proveAttemptsPerWindow, now: now) else {
            return Self.withHeader(Self.error(429, "rate"), "Retry-After", String(Int(Self.pairWindow)))
        }
        guard request.body.count <= NodeProof.maxBodyBytes else {
            return Self.error(413, "too-large")
        }
        guard let body = Self.decode(NodeProveRequest.self, request.body) else {
            return Self.error(400, "body")
        }
        guard NodeProof.isWellFormedNonce(body.nonce) else {
            return Self.error(400, "nonce")
        }
        let addr = peer.localAddress.flatMap(NodeProof.normalizedAddress) ?? ""
        guard
            let reply = await registry.proveReply(
                nodeID: body.nodeID, nonce: body.nonce, term: hub.term, epoch: hub.epoch, addr: addr, now: now)
        else {
            return Self.error(404, "unknown-node")
        }
        return Self.encoded(200, reply)
    }

    private func poll(_ requestID: UUID, now: Date) async -> NodeResponse {
        switch await registry.pollPairing(requestID: requestID, now: now) {
        case .pending:
            return Self.encoded(202, NodePairPending(requestID: requestID))
        case .approved(let token, let masterID, let masterName):
            return Self.encoded(200, NodePairApproved(token: token, masterID: masterID, masterName: masterName))
        case .gone:
            return Self.error(410, "gone")
        }
    }

    private func events(_ request: HTTPRequest, nodeID: NodeID, now: Date) async -> NodeResponse {
        let lastEventID = request.headers["last-event-id"].flatMap { Int($0) }
        let resumeEpoch = request.headers["x-node-epoch"].flatMap { UUID(uuidString: $0) }
        let assignment = await registry.node(nodeID)?.assignment ?? NodeAssignment()
        guard
            let subscription = await hub.subscribe(
                nodeID: nodeID, assignment: assignment, lastEventID: lastEventID, resumeEpoch: resumeEpoch,
                acceptsLooks: Self.acceptsLooks(request), now: now)
        else {
            return Self.withHeader(Self.error(503, "busy"), "Retry-After", "5")
        }
        var headers = Self.securityHeaders
        headers["Content-Type"] = "text/event-stream; charset=utf-8"
        headers["X-Accel-Buffering"] = "no"
        return .eventStream(headers: headers, subscription: subscription)
    }

    /// Máy con báo hiểu kênh riêng (TM.8) bằng tiêu đề ``NodeChannel/header``.
    static func acceptsLooks(_ request: HTTPRequest) -> Bool {
        request.headers[NodeChannel.header.lowercased()] == NodeChannel.headerValue
    }

    private func clockSample(_ request: HTTPRequest, now: Date) -> NodeResponse {
        guard request.body.count <= Self.clockBodyLimit else {
            return Self.error(413, "too-large")
        }
        guard let body = Self.decode(NodeClockRequest.self, request.body), body.t1.isFinite else {
            return Self.error(400, "body")
        }
        return Self.encoded(200, NodeClockReply(t1: body.t1, t2: now, t3: clock()))
    }

    private func report(_ request: HTTPRequest, nodeID: NodeID, now: Date) async -> NodeResponse {
        guard request.body.count <= Self.reportBodyLimit else {
            return Self.error(413, "too-large")
        }
        guard let report = Self.decode(NodeReport.self, request.body) else {
            return Self.error(400, "body")
        }
        guard report.nodeID == nodeID else {
            return Self.error(403, "node-id")
        }
        await hub.record(report: report, now: now)
        await registry.updateDisplays(nodeID, displays: report.displays)
        return Self.encoded(200, ["result": "ok"])
    }

    /// Tiến độ bản sao, hay câu nhận bàn giao (TM.11). Nhận bàn giao khi máy chính không (còn) chờ thì `409`: máy dự phòng
    /// không được nhận quyền.
    private func standbyAck(_ request: HTTPRequest, now: Date) async -> NodeResponse {
        guard request.body.count <= Self.standbyAckBodyLimit else {
            return Self.error(413, "too-large")
        }
        guard let ack = Self.decode(StandbyAck.self, request.body) else {
            return Self.error(400, "body")
        }
        guard await hub.record(standbyAck: ack, now: now) else {
            return Self.error(409, "handover")
        }
        return Self.encoded(200, ["result": "ok"])
    }

    /// Máy dự phòng xin giao quyền (TM.11): `202` là đang chờ người trực, `409` kèm lý do khi chưa nhận hay đã đóng.
    private func handoverRequest(_ request: HTTPRequest, nodeID: NodeID, now: Date) async -> NodeResponse {
        guard request.body.count <= Self.handoverRequestBodyLimit else {
            return Self.error(413, "too-large")
        }
        guard let body = Self.decode(StandbyHandoverRequest.self, request.body) else {
            return Self.error(400, "body")
        }
        let name = await registry.node(nodeID)?.name ?? NodeRegistry.defaultName
        if let refusal = await hub.record(handoverRequest: body, name: name, now: now) {
            return Self.error(409, refusal.rawValue)
        }
        return body.isCancelled
            ? Self.encoded(200, ["result": "ok"]) : Self.encoded(202, ["result": "pending"])
    }

    // MARK: - Bên trong

    private static func standbyBody(_ body: Data?, missing: String) -> NodeResponse {
        guard let body else {
            return error(404, missing)
        }
        return json(200, body)
    }

    /// Thân `GET /node/scene` của máy dự phòng: thêm khoá `standbyState` là ảnh chụp thô (không mã hoá lại).
    static func scene(_ snapshot: NodeSceneSnapshot, standbyState: StandbyStateEnvelope?) -> NodeResponse {
        guard let standbyState, let line = NodeCoding.encodeLine(snapshot), line.hasSuffix("}"), line.count > 2 else {
            return encoded(200, snapshot)
        }
        return raw(200, line.dropLast() + ",\"standbyState\":" + standbyState.line + "}")
    }

    /// Đặt khi danh sách đã ghép chưa nạp được (xem ``credentialsPending``); bỏ khi đã nạp lại.
    public func setCredentialsPending(_ pending: Bool) {
        credentialsPending = pending
    }

    private func authenticate(_ request: HTTPRequest) async -> NodeID? {
        guard let header = request.headers["authorization"], header.hasPrefix("Bearer ") else {
            return nil
        }
        return await registry.authenticate(token: String(header.dropFirst("Bearer ".count)))
    }

    /// Cửa sổ trượt: tối đa `pairAttemptsPerWindow` lần trong `pairWindow` giây mỗi địa chỉ. Bảng có trần.
    private func allowPairAttempt(from address: String, now: Date) -> Bool {
        Self.allowAttempt(&pairAttempts, from: address, limit: Self.pairAttemptsPerWindow, now: now)
    }

    /// Cửa sổ trượt `pairWindow` giây, tối đa `limit` lần mỗi địa chỉ; bảng có trần `maxTrackedAddresses`.
    private static func allowAttempt(
        _ table: inout [String: [Date]], from address: String, limit: Int, now: Date
    ) -> Bool {
        let recent = (table[address] ?? []).filter { now.timeIntervalSince($0) < pairWindow }
        guard recent.count < limit else {
            table[address] = recent
            return false
        }
        table[address] = recent + [now]
        if table.count > maxTrackedAddresses {
            table = table.filter { entry in
                entry.value.contains { now.timeIntervalSince($0) < pairWindow }
            }
            // Vẫn quá trần (bị dội từ rất nhiều địa chỉ): quên các địa chỉ khác, giữ địa chỉ đang gọi.
            if table.count > maxTrackedAddresses {
                table = [address: recent + [now]]
            }
        }
        return true
    }

    /// Mã media trên đường dẫn: giải mã phần trăm; không rỗng, không `/`, không `..`, không ký tự điều khiển.
    static func mediaID(_ raw: String) -> MediaID? {
        guard let decoded = raw.removingPercentEncoding, !decoded.isEmpty, decoded.count <= maxMediaIDLength,
            !decoded.contains("/"), !decoded.contains("\\"), decoded != ".", decoded != "..",
            !decoded.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
        else {
            return nil
        }
        return MediaID(decoded)
    }

    static func decode<T: Decodable>(_ type: T.Type, _ body: [UInt8]) -> T? {
        try? NodeCoding.makeDecoder().decode(type, from: Data(body))
    }

    static func error(_ status: Int, _ code: String) -> NodeResponse {
        encoded(status, NodeErrorBody(error: code))
    }

    static func encoded<T: Encodable>(_ status: Int, _ value: T) -> NodeResponse {
        raw(status, NodeCoding.encodeLine(value) ?? "{\"error\":\"encode\"}")
    }

    static func raw(_ status: Int, _ json: String) -> NodeResponse {
        Self.json(status, Data(json.utf8))
    }

    static func json(_ status: Int, _ body: Data) -> NodeResponse {
        var headers = securityHeaders
        headers["Content-Type"] = "application/json; charset=utf-8"
        return .full(status: status, headers: headers, body: body)
    }

    static func withHeader(_ response: NodeResponse, _ name: String, _ value: String) -> NodeResponse {
        guard case .full(let status, var headers, let body) = response else {
            return response
        }
        headers[name] = value
        return .full(status: status, headers: headers, body: body)
    }
}
