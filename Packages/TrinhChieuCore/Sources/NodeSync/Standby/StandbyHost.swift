import Foundation

/// Lần đầu máy dự phòng báo đang giữ ảnh chụp `seq` (``NodeHub/currentStandbyAckMark``).
public struct StandbyAckMark: Sendable, Hashable {
    public var seq: UInt64
    public var at: Date

    public init(seq: UInt64, at: Date) {
        self.seq = seq
        self.at = at
    }
}

/// Số phiên bản, số thứ tự máy chính gửi máy dự phòng. Bắt đầu từ giờ hiện tại (mili giây) chứ không từ 1: máy chính mở
/// lại với cùng nhiệm kỳ thì số mới vẫn lớn hơn số máy dự phòng đang giữ, nếu không ảnh chụp mới bị coi là cũ và phần đã
/// đổi bị coi là chưa đổi.
public enum StandbySequence {
    public static func start(now: Date) -> UInt64 {
        let millis = now.timeIntervalSince1970 * 1000
        return millis.isFinite ? UInt64(min(max(millis, 1), 9e15)) : 1
    }
}

/// Độ trễ trạng thái buổi nhóm ở máy dự phòng: từ lúc máy chính gửi một ảnh chụp tới lúc máy dự phòng báo đã giữ. Thuần,
/// giờ truyền vào.
public struct StandbyStateLag: Sendable {
    /// Số ảnh chụp chờ nhớ tối đa: máy dự phòng im lặng thì không phình.
    static let maxPending = 64

    private var pending: [StandbyAckMark] = []
    private var latest: UInt64?
    private var measured: TimeInterval?
    /// Lúc máy chính gửi bản máy dự phòng đang giữ.
    public private(set) var heldAt: Date?

    public init() {}

    public mutating func sent(seq: UInt64, at: Date) {
        if let latest, seq <= latest {
            return
        }
        latest = seq
        pending.append(StandbyAckMark(seq: seq, at: at))
        if pending.count > Self.maxPending {
            // Giữ bản chờ lâu nhất để độ trễ vẫn tăng đúng.
            pending.remove(at: 1)
        }
    }

    public mutating func acknowledged(_ mark: StandbyAckMark?) {
        guard let mark, let index = pending.lastIndex(where: { $0.seq <= mark.seq }) else {
            return
        }
        heldAt = pending[index].at
        measured = max(mark.at.timeIntervalSince(pending[index].at), 0)
        pending.removeFirst(index + 1)
    }

    /// `nil` khi máy dự phòng chưa báo giữ bản nào. Có bản gửi rồi mà chưa báo thì độ trễ tăng dần.
    public func value(now: Date) -> TimeInterval? {
        guard let measured else {
            return nil
        }
        guard let oldest = pending.first else {
            return measured
        }
        return max(measured, now.timeIntervalSince(oldest.at))
    }

    /// Máy dự phòng vừa nối (hay nối lại): bản cuối được gửi lại lúc này, thời gian nó vắng mặt không tính vào độ trễ.
    public mutating func connected(at: Date) {
        guard let latest else {
            return
        }
        pending = [StandbyAckMark(seq: latest, at: at)]
        measured = nil
    }

    /// Vai dự phòng đổi máy.
    public mutating func reset() {
        self = StandbyStateLag()
    }
}

/// Danh sách máy con gửi máy dự phòng (`GET /node/standby/registry`).
public enum StandbyRegistry {
    /// Danh sách đã ghép **trừ chính máy dự phòng** (lúc dùng tới thì nó là máy chủ), thêm một mục cho **máy chính** (mã
    /// máy con và mã thiết bị của máy này) để máy chính cũ mở lại là vào được làm máy con, không phải gõ mã ghép.
    /// `assignment`: vai các màn đang cắm ở máy chính, để máy đó mở lại vẫn chiếu đúng màn của nó.
    /// Bỏ mục trùng mã với máy chính. Mã thiết bị sai dạng thì không thêm.
    public static func bundle(
        _ archive: NodeRegistryArchive, standby: NodeID, master: NodeID, masterName: String, masterToken: String,
        assignment: NodeAssignment = NodeAssignment(), now: Date
    ) -> NodeRegistryArchive {
        var nodes = archive.nodes.filter { $0.id != standby && $0.id != master && $0.token != masterToken }
        if NodeRegistry.isWellFormedToken(masterToken) {
            let node = PairedNode(
                id: master, name: NodeRegistry.cleanName(masterName), pairedAt: now, lastSeen: now,
                assignment: assignment)
            nodes.append(NodeRegistryArchive.Node(node: node, token: masterToken))
        }
        return NodeRegistryArchive(version: archive.version, nodes: nodes)
    }

    /// Hai danh sách có khác nhau ở phần máy dự phòng cần không: bỏ qua lần cuối thấy (đổi liên tục).
    public static func isSame(_ lhs: NodeRegistryArchive, _ rhs: NodeRegistryArchive) -> Bool {
        func bare(_ archive: NodeRegistryArchive) -> [NodeRegistryArchive.Node] {
            archive.nodes.map { entry in
                var copy = entry
                copy.node.lastSeen = Date(timeIntervalSince1970: 0)
                copy.node.pairedAt = Date(timeIntervalSince1970: 0)
                return copy
            }
        }
        return lhs.version == rhs.version && bare(lhs) == bare(rhs)
    }

    /// Mã thiết bị mới của máy chính: 32 byte ngẫu nhiên của hệ thống, cùng dạng với mã máy con.
    public static func newToken() -> String {
        NodeRegistry.base64URL(NodeRegistry.systemRandomBytes(NodeRegistry.tokenBytes))
    }
}

extension StandbyReplicaFacts {
    /// Dựng từ tình trạng máy con, tiến độ máy dự phòng báo và độ trễ. Mất liên lạc thì phần báo cáo cũ vẫn để đó
    /// (``StandbyReadiness`` xét kết nối trước).
    public init(
        name: String, status: NodeStatus?, ack: StandbyAck?, lag: StandbyStateLag, hasSentSettings: Bool,
        masterVersion: String, lastRehearsal: Date?, now: Date
    ) {
        self.init(
            name: name, isConnected: status?.connected ?? false, library: ack?.library, stateLag: lag.value(now: now),
            isStateUnreadable: ack?.isStateUnreadable ?? false, stateHeldAt: lag.heldAt,
            hasSettings: hasSentSettings && ack != nil, hasAPIKeys: ack?.hasAPIKeys,
            hasZoomBridge: ack?.hasZoomBridge, version: ack?.version ?? status?.report?.app.version ?? "",
            masterVersion: masterVersion, lastRehearsal: lastRehearsal)
    }
}

/// Dấu ghi trước khi máy chính mở lại sau khi giao quyền, hay sau khi người trực chọn "Làm máy dự phòng cho máy đó": lần
/// mở sau máy này vào vai máy dự phòng của máy đang cầm quyền. Không chứa mã thiết bị (mã ở Keychain).
public struct StandbyReturnMarker: Sendable, Hashable, Codable {
    /// Nhiệm kỳ của máy đang cầm quyền: máy con không theo máy chủ có số thấp hơn.
    public var term: Int
    public var masterID: UUID
    public var masterName: String?
    /// Địa chỉ `máy:cổng` đã biết của máy đó; `nil` thì tự tìm bằng Bonjour.
    public var address: String?
    public var at: Date
    /// Người trực chọn "Lấy lại quyền điều khiển": chép đủ bản sao rồi xin máy kia giao quyền (``StandbyReclaim``). Vắng
    /// là không (dấu của bản cũ).
    public var wantsControl: Bool?

    public init(
        term: Int, masterID: UUID, masterName: String?, address: String?, at: Date, wantsControl: Bool? = nil
    ) {
        self.term = term
        self.masterID = masterID
        self.masterName = masterName
        self.address = address
        self.at = at
        self.wantsControl = wantsControl
    }
}
