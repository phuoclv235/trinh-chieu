import CoreModel
import Foundation

// Tệp nguy hiểm: tên trường JSON (`cameras`, `cameraShare` của báo cáo; sự kiện `uplinks`), đường
// `POST /node/uplink/<id>`, tiêu đề `Upgrade: trinhchieu-input` và lệnh một byte `K` là hợp đồng giữa máy chủ và máy con
// (TM.12, `plans/giai-doan-2b/TM.12-camera-cua-may-con.md`). Đổi thì tăng `NodeProtocolVersion.current` và sửa
// `docs/giao-thuc-may-con.md` mục "Camera máy con".

/// Ngân sách camera máy con gửi về máy chủ (TM.12 mục 3.1).
public enum NodeUplinkBudget {
    /// Số camera máy con gửi về cùng lúc tối đa trên cả hệ thống.
    public static let maxCameras = 2
    public static let maxWidth = 1280
    public static let maxHeight = 720
    public static let frameRate = 30
    public static let bitRate = 6_000_000
    /// Khung khoá ít nhất mỗi chừng này giây (và ngay khi máy chủ xin bằng ``keyFrameCommand``).
    public static let keyFrameInterval: TimeInterval = 2
    /// Cỡ hình hợp lệ (cạnh, điểm ảnh) của cấu hình và định dạng camera máy con báo.
    public static let dimensions = 16...4096
    /// Bộ nén ở máy con hỏng thì thử lại sau chừng này giây.
    public static let encoderRetry: TimeInterval = 30
    /// `Retry-After` của `503` khi đã đủ ``maxCameras`` kết nối.
    public static let busyRetryAfter = 5
    /// Giá trị tiêu đề `Upgrade` của `POST /node/uplink/<id>` và trả lời `101`.
    public static let upgradeToken = "trinhchieu-input"
    /// Lệnh máy chủ ghi ngược về máy con: xin khung khoá ngay (`K`).
    public static let keyFrameCommand: UInt8 = 0x4B
}

// MARK: - Camera máy con báo trong `POST /node/report`

/// Một định dạng camera máy con báo: JSON là mảng hai số `[rộng, cao]`.
public struct NodeCameraFormat: Sendable, Hashable, Codable, Comparable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public var isValid: Bool {
        NodeUplinkBudget.dimensions.contains(width) && NodeUplinkBudget.dimensions.contains(height)
    }

    public init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        width = try container.decode(Int.self)
        height = try container.decode(Int.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(width)
        try container.encode(height)
    }

    public static func < (lhs: NodeCameraFormat, rhs: NodeCameraFormat) -> Bool {
        (lhs.width, lhs.height) < (rhs.width, rhs.height)
    }
}

/// Một camera của máy con (khoá `cameras` của báo cáo, TM.12). `key` là mã bền của thiết bị trên máy con: 16 ký tự
/// hex đầu của SHA-256 mã thiết bị macOS (máy con không gửi mã thô). Máy chủ không tin máy con: tên làm sạch như tên
/// Nguồn vào (``InputSource/cleanName(_:)``), định dạng ngoài 16...4096 bị bỏ, tối đa ``maxFormats``.
public struct NodeCameraInfo: Sendable, Hashable, Codable {
    public static let maxFormats = 16
    public static let maxKeyLength = 32

    public private(set) var key: String
    public private(set) var name: String
    public private(set) var formats: [NodeCameraFormat]

    /// `nil` khi `key` không hợp lệ (``isValidKey(_:)``).
    public init?(key: String, name: String, formats: [NodeCameraFormat] = []) {
        guard Self.isValidKey(key) else {
            return nil
        }
        self.key = key
        self.name = InputSource.cleanName(name)
        var seen = Set<NodeCameraFormat>()
        self.formats = Array(formats.filter { $0.isValid && seen.insert($0).inserted }.prefix(Self.maxFormats))
    }

    /// Chữ số và chữ thường ASCII, 1 tới ``maxKeyLength`` ký tự (đi vào mã nguồn và đường dẫn).
    public static func isValidKey(_ key: String) -> Bool {
        !key.isEmpty && key.unicodeScalars.count <= maxKeyLength
            && key.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) }
    }

    private enum CodingKeys: String, CodingKey {
        case key, name, formats
    }

    private struct LenientFormat: Decodable {
        var value: NodeCameraFormat?

        init(from decoder: any Decoder) throws {
            value = try? NodeCameraFormat(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let key = try container.decode(String.self, forKey: .key)
        let name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? nil
        let raw = (try? container.decodeIfPresent([LenientFormat].self, forKey: .formats)) ?? nil
        guard let value = NodeCameraInfo(key: key, name: name ?? "", formats: (raw ?? []).compactMap(\.value)) else {
            throw DecodingError.dataCorruptedError(forKey: .key, in: container, debugDescription: "key lạ")
        }
        self = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(key, forKey: .key)
        try container.encode(name, forKey: .name)
        try container.encode(formats, forKey: .formats)
    }

    /// Làm sạch danh sách máy con gửi: mục hỏng đã bị bỏ lúc giải mã, trùng `key` giữ mục đầu, tối đa ``maxCameras``.
    public static let maxCameras = 8

    public static func cleaned(_ cameras: [NodeCameraInfo]) -> [NodeCameraInfo] {
        var seen = Set<String>()
        return Array(cameras.filter { seen.insert($0.key).inserted }.prefix(maxCameras))
    }
}

/// Công tắc "Cho máy chủ dùng camera của máy này" ở máy con (khoá `cameraShare` của báo cáo, TM.12).
public enum NodeCameraShare: String, Sendable, Hashable, Codable, CaseIterable {
    case off
    /// Bật nhưng macOS từ chối quyền Camera.
    case denied
    case on
}

// MARK: - Mã nguồn

extension InputSourceID {
    /// Tiền tố mã Nguồn vào của camera máy con (sau `camera-` nên ``isCamera`` đúng).
    public static let nodeCameraPrefix = "camera-node-"

    /// Mã Nguồn vào của camera `key` trên máy con `node` (TM.12): `camera-node-<8 ký tự đầu mã máy con>-<key>`, chữ
    /// thường. Cùng máy con, cùng camera thì cùng mã ở mọi lần mở.
    public static func nodeCamera(node: NodeID, key: String) -> InputSourceID {
        let prefix = String(node.rawValue.uuidString.lowercased().prefix(8))
        return InputSourceID(nodeCameraPrefix + prefix + "-" + key)
    }

    /// Mã của một camera máy con (tiền tố ``nodeCameraPrefix``).
    public var isNodeCamera: Bool { rawValue.hasPrefix(Self.nodeCameraPrefix) }
}

extension NodeCameraRef {
    public init(node: NodeID, key: String) {
        self.init(nodeID: node.rawValue.uuidString, key: key)
    }

    /// Mã máy con; `nil` khi `nodeID` không phải chuỗi UUID.
    public var node: NodeID? {
        UUID(uuidString: nodeID).map(NodeID.init)
    }

    /// Mã Nguồn vào tương ứng; `nil` khi `nodeID` hỏng.
    public var sourceID: InputSourceID? {
        node.map { InputSourceID.nodeCamera(node: $0, key: key) }
    }
}

// MARK: - Sự kiện `uplinks`

/// Một camera máy chủ cần máy con gửi về (một mục của sự kiện `uplinks`, TM.12).
public struct NodeUplinkItem: Sendable, Hashable, Codable {
    /// Mã Nguồn vào ở máy chủ (``InputSourceID/nodeCamera(node:key:)``), cũng là đuôi của `POST /node/uplink/<id>`.
    public var id: InputSourceID
    /// Camera trên máy con (``NodeCameraInfo/key``).
    public var key: String
    /// Cỡ nén (điểm ảnh, chẵn, vừa 1280×720).
    public var width: Int
    public var height: Int
    public var fps: Int
    /// Bit mỗi giây.
    public var bitrate: Int

    public init(
        id: InputSourceID, key: String, width: Int, height: Int, fps: Int = NodeUplinkBudget.frameRate,
        bitrate: Int = NodeUplinkBudget.bitRate
    ) {
        self.id = id
        self.key = key
        self.width = width
        self.height = height
        self.fps = fps
        self.bitrate = bitrate
    }

    var isValid: Bool {
        NodeInputItem.isValidID(id.rawValue) && id.isNodeCamera && NodeCameraInfo.isValidKey(key)
            && NodeUplinkBudget.dimensions.contains(width) && NodeUplinkBudget.dimensions.contains(height)
            && (1...60).contains(fps) && (100_000...50_000_000).contains(bitrate)
    }
}

/// Thân sự kiện `uplinks` (TM.12, máy chủ gửi riêng từng máy con): các camera của máy con này máy chủ đang cần. Thay
/// cả danh sách; rỗng là dừng hết. Giải mã khoan dung như `inputs`: mục hỏng bị bỏ riêng, trùng mã giữ mục đầu, tối đa
/// ``maxItems`` mục.
public struct NodeUplinks: Sendable, Hashable, Codable {
    public static let maxItems = 8
    public static let none = NodeUplinks(items: [])

    public private(set) var items: [NodeUplinkItem]

    public init(items: [NodeUplinkItem]) {
        self.items = Self.cleaned(items)
    }

    public var ids: Set<InputSourceID> { Set(items.map(\.id)) }

    public func item(_ id: InputSourceID) -> NodeUplinkItem? {
        items.first { $0.id == id }
    }

    private enum CodingKeys: String, CodingKey {
        case items
    }

    private struct Lenient: Decodable {
        var value: NodeUplinkItem?

        init(from decoder: any Decoder) throws {
            value = try? NodeUplinkItem(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? container.decodeIfPresent([Lenient].self, forKey: .items)) ?? nil
        items = Self.cleaned((raw ?? []).compactMap(\.value))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(items, forKey: .items)
    }

    static func cleaned(_ items: [NodeUplinkItem]) -> [NodeUplinkItem] {
        var seen = Set<InputSourceID>()
        var result: [NodeUplinkItem] = []
        for item in items where item.isValid && seen.insert(item.id).inserted {
            result.append(item)
            if result.count == maxItems {
                break
            }
        }
        return result
    }
}

// MARK: - Kế hoạch ở máy chủ

/// Hạng ưu tiên của một camera máy con đang được cần (nhỏ hơn là trước).
public enum NodeUplinkRank: Int, Sendable, Hashable, Comparable, CaseIterable {
    /// Đang lên cảnh (Đầu ra chính, Cửa sổ phát, Màn hình nhắc, gửi Zoom, ghi hình).
    case onAir = 0
    /// "Luôn sẵn sàng".
    case keepWarm = 1
    /// Đang xem thử (hộp Thêm camera).
    case preview = 2

    public static func < (lhs: NodeUplinkRank, rhs: NodeUplinkRank) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Một camera máy con máy chủ đang cần.
public struct NodeUplinkDemand: Sendable, Hashable {
    /// Mã Nguồn vào ở máy chủ.
    public var id: InputSourceID
    public var camera: NodeCameraRef
    public var rank: NodeUplinkRank

    public init(id: InputSourceID, camera: NodeCameraRef, rank: NodeUplinkRank) {
        self.id = id
        self.camera = camera
        self.rank = rank
    }
}

/// Tình trạng một máy con cho kế hoạch: đang nối luồng sự kiện không, công tắc chia sẻ và danh sách camera trong báo
/// cáo mới nhất.
public struct NodeUplinkNodeState: Sendable, Hashable {
    public var online: Bool
    public var share: NodeCameraShare?
    public var cameras: [NodeCameraInfo]

    public init(online: Bool, share: NodeCameraShare?, cameras: [NodeCameraInfo]) {
        self.online = online
        self.share = share
        self.cameras = cameras
    }

    /// Từ bảng tình trạng của hub.
    public init(status: NodeStatus) {
        self.init(online: status.connected, share: status.report?.cameraShare, cameras: status.report?.cameras ?? [])
    }
}

/// Lý do một camera máy con đang được cần mà không được gửi về.
public enum NodeUplinkHoldReason: String, Sendable, Hashable, CaseIterable {
    /// Đã đủ ``NodeUplinkBudget/maxCameras`` camera ưu tiên hơn.
    case overBudget
    /// Máy con không nối (hay không biết máy con này).
    case nodeOffline
    /// Máy con chưa bật "Cho máy chủ dùng camera của máy này" (hay bản cũ).
    case shareOff
    /// macOS trên máy con từ chối quyền Camera.
    case denied
    /// Máy con không còn thấy camera này (đã rút).
    case cameraMissing
}

/// Kết quả lập kế hoạch: camera được gửi theo thứ tự ưu tiên, `uplinks` của từng máy con, camera bị giữ lại kèm lý do.
public struct NodeUplinkPlan: Sendable, Hashable {
    public struct Held: Sendable, Hashable {
        public var id: InputSourceID
        public var reason: NodeUplinkHoldReason

        public init(id: InputSourceID, reason: NodeUplinkHoldReason) {
            self.id = id
            self.reason = reason
        }
    }

    /// Camera được gửi về, theo thứ tự ưu tiên, kèm máy con gửi.
    public var sending: [(node: NodeID, item: NodeUplinkItem)] {
        order.compactMap { id in owners[id].flatMap { node in byNode[node]?.item(id).map { (node, $0) } } }
    }

    /// Mã các camera được gửi, theo thứ tự ưu tiên.
    public private(set) var order: [InputSourceID]
    /// Máy con của từng camera được gửi (cho ``NodeUplinkIntake/setRequested(_:)``).
    public private(set) var owners: [InputSourceID: NodeID]
    /// Thân `uplinks` của từng máy con có camera được gửi.
    public private(set) var byNode: [NodeID: NodeUplinks]
    public private(set) var held: [Held]

    public init(
        order: [InputSourceID] = [], owners: [InputSourceID: NodeID] = [:], byNode: [NodeID: NodeUplinks] = [:],
        held: [Held] = []
    ) {
        self.order = order
        self.owners = owners
        self.byNode = byNode
        self.held = held
    }

    /// `uplinks` cho một máy con (rỗng khi nó không phải gửi gì).
    public func uplinks(for node: NodeID) -> NodeUplinks {
        byNode[node] ?? .none
    }

    public static func == (lhs: NodeUplinkPlan, rhs: NodeUplinkPlan) -> Bool {
        lhs.order == rhs.order && lhs.owners == rhs.owners && lhs.byNode == rhs.byNode && lhs.held == rhs.held
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(order)
        hasher.combine(byNode)
        hasher.combine(held)
    }
}

/// Chọn camera máy con được gửi về (TM.12 mục 3.3, phía máy chủ, thuần). Vào là các camera đang được cần (mỗi mã một
/// lần, giữ hạng cao nhất) và tình trạng từng máy con; ra là kế hoạch tối đa ``NodeUplinkBudget/maxCameras`` camera
/// trên cả hệ thống. Thứ tự: hạng (``NodeUplinkRank``), rồi camera đang gửi (`previous`, dính như `NodeInputPlanner`:
/// camera ngang hạng mới không chiếm chỗ), rồi thứ tự vào. Camera không gửi được vì máy con thì không tính vào ngân
/// sách.
public enum NodeUplinkPlanner {
    public static func plan(
        demands: [NodeUplinkDemand],
        nodes: [NodeID: NodeUplinkNodeState],
        previous: Set<InputSourceID> = [],
        budget: Int = NodeUplinkBudget.maxCameras
    ) -> NodeUplinkPlan {
        // Mỗi mã một lần, giữ hạng cao nhất (thứ tự vào của lần gặp đầu).
        var firstIndex: [InputSourceID: Int] = [:]
        var best: [InputSourceID: NodeUplinkDemand] = [:]
        for (index, demand) in demands.enumerated() {
            if firstIndex[demand.id] == nil {
                firstIndex[demand.id] = index
            }
            if let current = best[demand.id], current.rank <= demand.rank {
                continue
            }
            best[demand.id] = demand
        }
        var held: [NodeUplinkPlan.Held] = []
        var eligible: [(demand: NodeUplinkDemand, node: NodeID, camera: NodeCameraInfo)] = []
        let ordered = best.values.sorted { lhs, rhs in
            if lhs.rank != rhs.rank {
                return lhs.rank < rhs.rank
            }
            let leftSticky = previous.contains(lhs.id)
            let rightSticky = previous.contains(rhs.id)
            if leftSticky != rightSticky {
                return leftSticky
            }
            let left = firstIndex[lhs.id] ?? Int.max
            let right = firstIndex[rhs.id] ?? Int.max
            return left != right ? left < right : lhs.id < rhs.id
        }
        for demand in ordered {
            guard let node = demand.camera.node, let state = nodes[node], state.online else {
                held.append(.init(id: demand.id, reason: .nodeOffline))
                continue
            }
            switch state.share {
            case .on?:
                break
            case .denied?:
                held.append(.init(id: demand.id, reason: .denied))
                continue
            case .off?, nil:
                held.append(.init(id: demand.id, reason: .shareOff))
                continue
            }
            guard let camera = state.cameras.first(where: { $0.key == demand.camera.key }) else {
                held.append(.init(id: demand.id, reason: .cameraMissing))
                continue
            }
            eligible.append((demand, node, camera))
        }
        let limit = max(budget, 0)
        var order: [InputSourceID] = []
        var owners: [InputSourceID: NodeID] = [:]
        var items: [NodeID: [NodeUplinkItem]] = [:]
        for (index, entry) in eligible.enumerated() {
            guard index < limit else {
                held.append(.init(id: entry.demand.id, reason: .overBudget))
                continue
            }
            let size = encodeSize(formats: entry.camera.formats)
            order.append(entry.demand.id)
            owners[entry.demand.id] = entry.node
            items[entry.node, default: []].append(
                NodeUplinkItem(id: entry.demand.id, key: entry.camera.key, width: size.width, height: size.height))
        }
        held.sort { lhs, rhs in
            let left = firstIndex[lhs.id] ?? Int.max
            let right = firstIndex[rhs.id] ?? Int.max
            return left != right ? left < right : lhs.id < rhs.id
        }
        return NodeUplinkPlan(
            order: order, owners: owners, byNode: items.mapValues { NodeUplinks(items: $0) }, held: held)
    }

    /// Cỡ nén cho một camera: định dạng gần 1280×720 nhất (ưu tiên định dạng không nhỏ hơn), thu vào 1280×720 giữ tỉ
    /// lệ, số chẵn. Không có định dạng thì 1280×720.
    public static func encodeSize(formats: [NodeCameraFormat]) -> (width: Int, height: Int) {
        let fallback = (NodeUplinkBudget.maxWidth, NodeUplinkBudget.maxHeight)
        let valid = formats.filter(\.isValid)
        guard !valid.isEmpty else {
            return fallback
        }
        let target = NodeUplinkBudget.maxWidth * NodeUplinkBudget.maxHeight
        let large = valid.filter { $0.width * $0.height >= target }
        let pool = large.isEmpty ? valid : large
        let chosen = pool.min { lhs, rhs in
            let left = abs(lhs.width * lhs.height - target)
            let right = abs(rhs.width * rhs.height - target)
            return left != right ? left < right : lhs < rhs
        }
        guard let chosen, let size = NodeInputBudget.targetSize(width: chosen.width, height: chosen.height),
            NodeUplinkBudget.dimensions.contains(size.width), NodeUplinkBudget.dimensions.contains(size.height)
        else {
            return fallback
        }
        return size
    }
}

// MARK: - Nhận ở máy chủ

/// Một kết nối `POST /node/uplink/<id>` ở máy chủ, phần thuần (TM.12 mục 3.3): ăn khúc byte vào
/// ``NodeInputRecordParser``, ra việc cho bộ giải nén của tầng ứng dụng; quyết định xin khung khoá (lúc mới nối, sau khi
/// giải nén lỗi) và đóng (bản ghi hỏng, cấu hình hỏng hay cỡ ngoài 16...4096, lỗi giải nén 3 khung liền, im quá 10 giây:
/// ``NodeInputStreamHealth``). Dữ liệu từ máy con không tin được: không bao giờ ép mở, không ném lỗi. Đồng hồ truyền
/// vào.
public struct NodeUplinkReceiverState: Sendable {
    public enum CloseReason: String, Sendable, Hashable {
        /// Bộ đọc bản ghi hỏng (độ dài quá 4 MB).
        case badRecord
        /// Cấu hình không đọc được hay cỡ ngoài 16...4096.
        case badConfig
        /// Giải nén lỗi ``NodeInputStreamHealth/maxDecodeFailures`` khung liền.
        case decodeFailures
        /// Không khung, không nhịp quá ``NodeInputStreamHealth/silenceLimit`` giây.
        case silent
        /// Kết nối đóng (máy con đi, thôi yêu cầu, kết nối mới thay); dữ liệu không có lỗi.
        case ended
    }

    public enum Action: Sendable, Hashable {
        /// Cấu hình mới: tạo (lại) bộ giải nén.
        case configure(NodeInputConfig)
        /// Một khung AVCC đưa vào bộ giải nén (đã có cấu hình; sau lỗi thì chờ tới khung khoá).
        case frame(NodeInputRecord)
        /// Nhịp: luồng còn sống, nguồn đứng hình.
        case heartbeat
        /// Ghi ``NodeUplinkBudget/keyFrameCommand`` về máy con.
        case requestKeyFrame
        /// Đóng kết nối (lớp camera giữ khung cuối).
        case close(CloseReason)
    }

    private var parser = NodeInputRecordParser()
    private var health: NodeInputStreamHealth
    public private(set) var config: NodeInputConfig?
    /// Bỏ khung thường tới khung khoá kế (mới nối, sau lỗi giải nén).
    public private(set) var waitingForKeyFrame = true
    public private(set) var closed: CloseReason?
    /// Số khung đã đưa giải nén, số khung bỏ (chưa có cấu hình, chờ khung khoá).
    public private(set) var frames = 0
    public private(set) var droppedFrames = 0

    public init(now: TimeInterval) {
        health = NodeInputStreamHealth(now: now)
    }

    public var isClosed: Bool { closed != nil }

    /// Lúc mới nối (sau `101`): xin khung khoá ngay.
    public mutating func start() -> [Action] {
        isClosed ? [] : [.requestKeyFrame]
    }

    /// Byte vừa đọc từ kết nối, cắt ở bất kỳ đâu.
    public mutating func receive(_ bytes: Data, now: TimeInterval) -> [Action] {
        guard !isClosed else {
            return []
        }
        let records = parser.feed(bytes)
        var actions: [Action] = []
        for record in records {
            health.heard(now: now)
            switch record.type {
            case .config?:
                guard let value = NodeInputConfig(payload: record.payload),
                    NodeUplinkBudget.dimensions.contains(value.width),
                    NodeUplinkBudget.dimensions.contains(value.height)
                else {
                    return actions + close(.badConfig)
                }
                if value != config {
                    config = value
                    waitingForKeyFrame = true
                    actions.append(.configure(value))
                }
            case .frame?:
                guard config != nil, !waitingForKeyFrame || record.isKeyFrame else {
                    droppedFrames += 1
                    continue
                }
                guard NodeH264.nalUnits(record.payload)?.isEmpty == false else {
                    // AVCC hỏng: như một lần giải nén lỗi, không đưa vào bộ giải nén.
                    droppedFrames += 1
                    actions += decoded(ok: false, now: now)
                    if isClosed {
                        return actions
                    }
                    continue
                }
                waitingForKeyFrame = false
                frames += 1
                actions.append(.frame(record))
            case .heartbeat?:
                actions.append(.heartbeat)
            case nil:
                continue
            }
        }
        if parser.isBroken {
            return actions + close(.badRecord)
        }
        return actions
    }

    /// Bộ giải nén báo kết quả một khung. Lỗi: xin khung khoá, bỏ khung thường tới khung khoá; lỗi đủ số lần liền thì
    /// đóng.
    public mutating func decoded(ok: Bool, now: TimeInterval) -> [Action] {
        guard !isClosed else {
            return []
        }
        if health.decoded(ok: ok) {
            return close(.decodeFailures)
        }
        guard !ok else {
            return []
        }
        waitingForKeyFrame = true
        return [.requestKeyFrame]
    }

    /// Nhịp kiểm (mỗi giây): im quá lâu thì đóng.
    public mutating func check(now: TimeInterval) -> [Action] {
        guard !isClosed, health.isSilent(now: now) else {
            return []
        }
        return close(.silent)
    }

    /// Lần cuối nghe được máy con trên kết nối này.
    public var lastHeard: TimeInterval { health.lastHeard }

    private mutating func close(_ reason: CloseReason) -> [Action] {
        closed = reason
        return [.close(reason)]
    }
}

// MARK: - Gửi ở máy con

/// Phía máy con (TM.12 mục 3.3, thuần): theo `uplinks` mới nhất và các camera đang cắm, ra việc mở, đóng camera và
/// kết nối `POST /node/uplink/<id>`; nối lại theo ``NodeReconnectPolicy`` (`503` chờ `Retry-After`); bộ nén lỗi thì
/// đóng camera, thử lại sau ``NodeUplinkBudget/encoderRetry`` giây. Camera chỉ mở khi máy chủ đang cần và nó đang cắm.
/// Hàng chờ gửi của mỗi kết nối là ``NodeInputOutbox`` (chậm thì bỏ khung tới khung khoá, trần 1 giây hay 2 MB).
/// Đồng hồ truyền vào.
public struct NodeUplinkSenderState: Sendable {
    public enum Action: Sendable, Hashable {
        /// Mở camera `key` (định dạng gần cỡ nén nhất) và bộ nén theo mục; đã mở mà mục đổi thì cấu hình lại.
        case openCamera(NodeUplinkItem)
        case closeCamera(InputSourceID)
        /// Mở kết nối `POST /node/uplink/<id>`, chờ `101` (báo lại bằng ``linkOpened(_:now:)``).
        case connect(NodeUplinkItem)
        case disconnect(InputSourceID)
    }

    enum Link: Sendable, Hashable {
        case idle
        case connecting
        case open
        case waiting(until: TimeInterval)
    }

    struct Entry: Sendable {
        var item: NodeUplinkItem
        var cameraOpen = false
        var link: Link = .idle
        var policy = NodeReconnectPolicy()
        /// Bộ nén hỏng: không mở lại trước lúc này.
        var encoderBlockedUntil: TimeInterval?
    }

    private var uplinks = NodeUplinks.none
    private var localKeys: Set<String> = []
    private var entries: [InputSourceID: Entry] = [:]

    public init() {}

    /// Camera đang mở (đèn camera sáng), theo mã. Cho dòng "Đang gửi camera: …".
    public var openCameras: [NodeUplinkItem] {
        entries.values.filter(\.cameraOpen).map(\.item).sorted { $0.id < $1.id }
    }

    /// Camera đang có kết nối mở tới máy chủ.
    public var streaming: Set<InputSourceID> {
        Set(entries.filter { $0.value.link == .open }.keys)
    }

    /// Lúc sớm nhất cần gọi ``tick(now:)`` (chờ nối lại, chờ thử lại bộ nén); `nil` khi không có.
    public var nextDeadline: TimeInterval? {
        entries.values.compactMap { entry -> TimeInterval? in
            var times: [TimeInterval] = []
            if case .waiting(let until) = entry.link {
                times.append(until)
            }
            if let blocked = entry.encoderBlockedUntil {
                times.append(blocked)
            }
            return times.min()
        }.min()
    }

    /// `uplinks` mới (từ ``NodeClientEffect/uplinks(_:)``).
    public mutating func setUplinks(_ next: NodeUplinks, now: TimeInterval) -> [Action] {
        uplinks = next
        return reconcile(now: now)
    }

    /// Các camera đang cắm ở máy con (theo ``NodeCameraInfo/key``). Rút ra thì đóng; cắm lại thì tự gửi tiếp.
    public mutating func setLocalCameras(_ keys: Set<String>, now: TimeInterval) -> [Action] {
        localKeys = keys
        return reconcile(now: now)
    }

    /// Kết nối vừa nhận `101`.
    public mutating func linkOpened(_ id: InputSourceID, now: TimeInterval) -> [Action] {
        guard var entry = entries[id], entry.link == .connecting else {
            return []
        }
        entry.link = .open
        entry.policy.reset()
        entries[id] = entry
        return []
    }

    /// Kết nối hỏng hay đóng: `status` là mã HTTP khi máy chủ trả lời không phải `101` (`nil`: lỗi mạng, đứt giữa
    /// chừng); `retryAfter` theo tiêu đề của `503`.
    public mutating func linkFailed(
        _ id: InputSourceID, status: Int? = nil, retryAfter: TimeInterval? = nil, now: TimeInterval
    ) -> [Action] {
        guard var entry = entries[id], entry.link == .connecting || entry.link == .open else {
            return []
        }
        var delay = entry.policy.nextDelay()
        if status == 503, let retryAfter, retryAfter.isFinite {
            delay = min(max(retryAfter, delay), 120)
        }
        entry.link = .waiting(until: now + delay)
        entries[id] = entry
        return []
    }

    /// Bộ nén hay camera của mục hỏng: đóng camera và kết nối, thử lại sau ``NodeUplinkBudget/encoderRetry`` giây.
    public mutating func encoderFailed(_ id: InputSourceID, now: TimeInterval) -> [Action] {
        guard var entry = entries[id] else {
            return []
        }
        var actions: [Action] = []
        if entry.link == .connecting || entry.link == .open {
            actions.append(.disconnect(id))
        }
        if entry.cameraOpen {
            actions.append(.closeCamera(id))
        }
        entry.cameraOpen = false
        entry.link = .idle
        entry.encoderBlockedUntil = now + NodeUplinkBudget.encoderRetry
        entries[id] = entry
        return actions
    }

    /// Đã tới ``nextDeadline``.
    public mutating func tick(now: TimeInterval) -> [Action] {
        reconcile(now: now)
    }

    /// Đóng hết (tắt công tắc, rời máy chủ, thoát).
    public mutating func stopAll() -> [Action] {
        uplinks = .none
        return reconcile(now: 0)
    }

    private mutating func reconcile(now: TimeInterval) -> [Action] {
        var actions: [Action] = []
        let wanted = Dictionary(
            uplinks.items.filter { localKeys.contains($0.key) }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for id in entries.keys.sorted() where wanted[id] == nil {
            if let entry = entries.removeValue(forKey: id) {
                if entry.link == .connecting || entry.link == .open {
                    actions.append(.disconnect(id))
                }
                if entry.cameraOpen {
                    actions.append(.closeCamera(id))
                }
            }
        }
        for id in wanted.keys.sorted() {
            guard let item = wanted[id] else {
                continue
            }
            var entry = entries[id] ?? Entry(item: item)
            if let blocked = entry.encoderBlockedUntil {
                guard now >= blocked else {
                    entry.item = item
                    entries[id] = entry
                    continue
                }
                entry.encoderBlockedUntil = nil
            }
            if !entry.cameraOpen || entry.item != item {
                entry.item = item
                entry.cameraOpen = true
                actions.append(.openCamera(item))
            }
            switch entry.link {
            case .idle:
                entry.link = .connecting
                actions.append(.connect(item))
            case .waiting(let until) where now >= until:
                entry.link = .connecting
                actions.append(.connect(item))
            case .waiting, .connecting, .open:
                break
            }
            entries[id] = entry
        }
        return actions
    }
}

/// Lệnh máy chủ ghi ngược trên kết nối `uplink`: mỗi byte ``NodeUplinkBudget/keyFrameCommand`` là một lần xin khung
/// khoá; byte khác bị bỏ (lệnh của bản sau). Thuần.
public enum NodeUplinkCommands {
    /// `true` khi trong khúc byte có ít nhất một lần xin khung khoá.
    public static func wantsKeyFrame(_ bytes: Data) -> Bool {
        bytes.contains(NodeUplinkBudget.keyFrameCommand)
    }

    /// Đầu trả lời `101 Switching Protocols` của máy chủ (viết tay: `HTTPHead` chỉ có trả lời có thân hay luồng).
    public static func switchingHead() -> Data {
        var lines = ["HTTP/1.1 101 Switching Protocols"]
        lines.append("Cache-Control: no-store")
        lines.append("Connection: Upgrade")
        lines.append("Upgrade: " + NodeUplinkBudget.upgradeToken)
        lines.append("X-Content-Type-Options: nosniff")
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    /// Phần đầu yêu cầu máy con gửi (tầng ứng dụng viết thẳng ra `NWConnection`). `nil` khi mã nguồn hay mã thiết bị có
    /// ký tự không được phép.
    public static func requestHead(id: InputSourceID, token: String, host: String, port: Int) -> Data? {
        guard NodeInputItem.isValidID(id.rawValue), NodeRegistry.isWellFormedToken(token),
            !host.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\n" || $0 == "\0" })
        else {
            return nil
        }
        let path =
            "/node/uplink/"
            + (id.rawValue.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(["/"]))
                ?? id.rawValue)
        let hostPart = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        let lines = [
            "POST \(path) HTTP/1.1",
            "Host: \(hostPart):\(port)",
            "Authorization: Bearer \(token)",
            "Connection: Upgrade",
            "Upgrade: " + NodeUplinkBudget.upgradeToken,
            "Content-Length: 0",
        ]
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }
}
