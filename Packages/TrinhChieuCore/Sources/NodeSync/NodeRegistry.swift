import CoreModel
import Foundation

/// Một máy con đã ghép, như giao diện ở máy chủ thấy. Không chứa mã thiết bị (bí mật nằm riêng trong `NodeRegistry`
/// và `NodeRegistryArchive`).
public struct PairedNode: Sendable, Hashable, Codable, Identifiable {
    public var id: NodeID
    public var name: String
    public var pairedAt: Date
    /// Lần cuối máy chủ nghe được máy con (mọi yêu cầu có mã thiết bị đúng).
    public var lastSeen: Date
    /// Vai từng màn của máy con, lưu theo UUID màn (rút cắm lại là về đúng vai).
    public var assignment: NodeAssignment
    /// Các màn máy con báo lần gần nhất.
    public var displays: [NodeDisplay]
    /// Đường nối lần ghép hay lần nối gần nhất (TM.14): nhãn "Đường xa".
    public var link: NodeLink

    public init(
        id: NodeID,
        name: String,
        pairedAt: Date,
        lastSeen: Date,
        assignment: NodeAssignment = NodeAssignment(),
        displays: [NodeDisplay] = [],
        link: NodeLink = .lan
    ) {
        self.id = id
        self.name = name
        self.pairedAt = pairedAt
        self.lastSeen = lastSeen
        self.assignment = assignment
        self.displays = displays
        self.link = link
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case pairedAt
        case lastSeen
        case assignment
        case displays
        case link
    }

    /// `link` đọc khoan dung (danh sách lưu từ bản trước TM.14 không có): thiếu hay lạ là `lan`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawLink = ((try? container.decodeIfPresent(String.self, forKey: .link)) ?? nil) ?? ""
        self.init(
            id: try container.decode(NodeID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            pairedAt: try container.decode(Date.self, forKey: .pairedAt),
            lastSeen: try container.decode(Date.self, forKey: .lastSeen),
            assignment: try container.decode(NodeAssignment.self, forKey: .assignment),
            displays: try container.decode([NodeDisplay].self, forKey: .displays),
            link: NodeLink(rawValue: rawLink) ?? .lan)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(pairedAt, forKey: .pairedAt)
        try container.encode(lastSeen, forKey: .lastSeen)
        try container.encode(assignment, forKey: .assignment)
        try container.encode(displays, forKey: .displays)
        // Mạng nội bộ không ghi: chuỗi lưu giống từng byte bản trước.
        if link != .lan {
            try container.encode(link, forKey: .link)
        }
    }
}

/// Kết quả `NodeRegistry.requestPairing`.
public enum NodePairingRequestResult: Sendable, Hashable {
    /// Đã nhận; máy con hỏi lại bằng `GET /node/pair/<requestID>` (HTTP 202).
    case accepted(requestID: UUID)
    /// Mã không phải đúng 6 chữ số (HTTP 400).
    case invalidCode
    /// Khác phiên bản giao thức; `expected` là phiên bản của máy chủ (HTTP 409).
    case versionMismatch(expected: Int)
    /// Đã đủ máy con (HTTP 409).
    case full
    /// Đã đủ yêu cầu đang chờ, không yêu cầu nào đủ cũ để bỏ (HTTP 429).
    case busy
}

/// Một yêu cầu ghép đang chờ, cho thẻ Cài đặt › Máy con. Không có mã 6 số.
public struct NodePairingRequestInfo: Sendable, Hashable, Identifiable {
    public var id: UUID { requestID }
    public var requestID: UUID
    public var nodeID: NodeID
    public var name: String
    public var app: NodeAppInfo
    /// Số giây còn lại trước khi hết hạn (làm tròn lên).
    public var secondsLeft: Int
    /// Địa chỉ mạng của máy con lúc gửi yêu cầu (TM.6); `nil` khi không biết.
    public var address: String?
    /// Số màn máy con báo kèm yêu cầu (TM.6); `nil` khi máy con bản cũ không gửi.
    public var displayCount: Int?
    /// Yêu cầu tới từ đường nào (TM.14).
    public var link: NodeLink

    public init(
        requestID: UUID, nodeID: NodeID, name: String, app: NodeAppInfo, secondsLeft: Int, address: String? = nil,
        displayCount: Int? = nil, link: NodeLink = .lan
    ) {
        self.requestID = requestID
        self.nodeID = nodeID
        self.name = name
        self.app = app
        self.secondsLeft = secondsLeft
        self.address = address
        self.displayCount = displayCount
        self.link = link
    }
}

/// Kết quả `NodeRegistry.approve`.
public enum NodeApprovalResult: Sendable, Hashable {
    /// Đúng mã: máy con đã ghép, chờ nó lấy mã thiết bị.
    case approved(PairedNode)
    /// Sai mã; còn ngần ấy lần thử.
    case wrongCode(attemptsLeft: Int)
    /// Sai lần cuối: yêu cầu bị huỷ, máy con sẽ hiện mã mới.
    case cancelled
    /// Quá thời hạn.
    case expired
    /// Không có yêu cầu này (đã duyệt, bị từ chối, bị bỏ).
    case notFound
    /// Đã đủ máy con.
    case full
}

/// Kết quả `NodeRegistry.pollPairing` (`GET /node/pair/<requestID>`).
public enum NodePairingPoll: Sendable, Hashable {
    /// Còn chờ người trực gõ mã (HTTP 202).
    case pending
    /// Đã duyệt: trả mã thiết bị đúng một lần (HTTP 200).
    case approved(token: String, masterID: UUID, masterName: String)
    /// Bị từ chối, hết hạn, sai mã quá số lần, đã lấy mã rồi, hay không có (HTTP 410).
    case gone
}

/// Ghép máy con và xác thực mã thiết bị phía máy chủ (giai đoạn 2b, mục 4.4, 4.5). Không đụng mạng: đồng hồ truyền
/// vào từng lời gọi, nguồn ngẫu nhiên và bộ sinh UUID truyền vào lúc dựng.
///
/// Chiều ghép ngược với remote web: máy con hiện mã 6 số và gửi mã kèm yêu cầu; người trực gõ mã thấy trên màn của máy
/// con ở máy chủ. Sai `Limits.maxWrongAttempts` lần hay quá `Limits.requestLifetime` thì yêu cầu bị huỷ. Đúng mã thì
/// máy con nhận mã thiết bị 32 byte ngẫu nhiên (base64url) đúng một lần. Mọi danh sách có trần; không ném lỗi.
public actor NodeRegistry {
    public struct Limits: Sendable, Hashable {
        /// Số máy con đã ghép tối đa.
        public var maxNodes = 8
        /// Số yêu cầu ghép đang chờ tối đa.
        public var maxPending = 8
        /// Trong đó, số yêu cầu chờ duyệt từ đường xa tối đa (TM.14): một máy trong VPN không làm đầy danh sách.
        public var maxPendingFar = 3
        /// Yêu cầu cũ hơn chừng này giây mới được bỏ để nhường chỗ khi đầy.
        public var evictableAfter: TimeInterval = 30
        /// Thời hạn của một yêu cầu (chờ duyệt, rồi chờ máy con lấy mã).
        public var requestLifetime: TimeInterval = 300
        /// Sai mã lần này thì huỷ yêu cầu.
        public var maxWrongAttempts = 3
        /// Số màn tối đa của một máy con được nhớ.
        public var maxDisplays = 16

        public init() {}
    }

    /// Độ dài tên máy con tối đa (ký tự).
    public static let maxNameLength = 64
    /// Tên khi máy con không gửi tên dùng được.
    /// Lưu vào danh sách máy đã ghép nên không dịch (P31: bản Anh "Nodes" là số nhiều, và tên lưu không đổi theo ngôn ngữ).
    public static let defaultName = "Máy con"
    /// Số byte ngẫu nhiên của mã thiết bị.
    public static let tokenBytes = 32
    /// Độ dài mã thiết bị đã mã hoá base64url không đệm.
    public static let tokenLength = 43

    struct Pending: Sendable {
        var requestID: UUID
        var nodeID: NodeID
        var name: String
        var app: NodeAppInfo
        var code: String
        var createdAt: Date
        /// Địa chỉ máy gọi và các màn máy con báo kèm (TM.6, tuỳ chọn).
        var address: String?
        var displays: [NodeDisplay]?
        var link: NodeLink
        var wrongAttempts = 0
        /// Mã thiết bị đã cấp, chờ máy con lấy.
        var token: String?
        var approvedAt: Date?
    }

    struct Entry: Sendable {
        var node: PairedNode
        var token: String
    }

    /// Số dấu đã gỡ giữ tối đa và thời hạn của mỗi dấu (TM.19 mục 4.4).
    public static let maxRevokedMarks = 16
    public static let revokedMarkLifetime: TimeInterval = 30 * 24 * 3600

    public let limits: Limits
    public let masterID: UUID
    public let masterName: String
    private let randomBytes: @Sendable (Int) -> [UInt8]
    private let makeUUID: @Sendable () -> UUID
    private var pending: [Pending] = []
    private var entries: [Entry] = []
    /// Dấu đã gỡ (TM.19): mã đã chết của máy con bị gỡ, chỉ để ký `status: revoked`, không qua được `authenticate`.
    private var revokedMarks: [NodeRegistryArchive.Revoked] = []
    /// Máy con đã hỏi `prove` từ lúc mở (TM.19): máy con bản cũ không hỏi, thẻ của nó nhắc cập nhật.
    private var provers: Set<NodeID> = []

    public init(
        masterID: UUID,
        masterName: String,
        limits: Limits = Limits(),
        randomBytes: @escaping @Sendable (Int) -> [UInt8] = NodeRegistry.systemRandomBytes,
        makeUUID: @escaping @Sendable () -> UUID = { UUID() }
    ) {
        self.masterID = masterID
        self.masterName = masterName
        self.limits = limits
        self.randomBytes = randomBytes
        self.makeUUID = makeUUID
    }

    public static func systemRandomBytes(_ count: Int) -> [UInt8] {
        var generator = SystemRandomNumberGenerator()
        return (0..<max(count, 0)).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
    }

    // MARK: - Yêu cầu ghép

    /// Máy con gửi yêu cầu ghép (`POST /node/pair`). Cùng `nodeID` gửi lại từ cùng địa chỉ thì thay yêu cầu chưa duyệt cũ
    /// của nó. `address` (địa
    /// chỉ máy gọi) và `displays` (màn máy con báo kèm, TM.6) chỉ để hiện cho người trực; máy con bản cũ không gửi.
    public func requestPairing(
        nodeID: NodeID,
        name: String?,
        code: String,
        app: NodeAppInfo,
        address: String? = nil,
        displays: [NodeDisplay]? = nil,
        link: NodeLink = .lan,
        now: Date
    ) -> NodePairingRequestResult {
        guard Self.isSixDigits(code) else {
            return .invalidCode
        }
        guard NodeProtocolVersion.isCompatible(app.proto) else {
            return .versionMismatch(expected: NodeProtocolVersion.current)
        }
        let alreadyPaired = entries.contains { $0.node.id == nodeID }
        guard alreadyPaired || entries.count < limits.maxNodes else {
            return .full
        }
        dropExpired(now: now)
        // C8: yêu cầu chưa xác thực chỉ thay được yêu cầu chưa duyệt của cùng máy gửi từ cùng địa chỉ; yêu cầu đã duyệt
        // (chờ máy con lấy mã) và yêu cầu từ địa chỉ khác giữ nguyên, để máy lạ mượn `nodeID` không xoá được chúng.
        let cleaned = address.flatMap(Self.cleanAddress)
        pending.removeAll { $0.nodeID == nodeID && $0.token == nil && $0.address == cleaned }
        if link == .far, pending.filter({ $0.link == .far && $0.token == nil }).count >= limits.maxPendingFar {
            return .busy
        }
        if pending.count >= limits.maxPending {
            // Yêu cầu từ đường xa chỉ đẩy được yêu cầu đường xa khác, không đẩy yêu cầu của mạng nội bộ.
            let oldest = pending.indices.filter { link == .lan || pending[$0].link == .far }
                .min { pending[$0].createdAt < pending[$1].createdAt }
            guard let oldest, now.timeIntervalSince(pending[oldest].createdAt) > limits.evictableAfter else {
                return .busy
            }
            pending.remove(at: oldest)
        }
        let request = Pending(
            requestID: makeUUID(), nodeID: nodeID, name: Self.cleanName(name), app: app, code: code, createdAt: now,
            address: address.flatMap(Self.cleanAddress),
            displays: displays.map { Array($0.prefix(limits.maxDisplays)) }, link: link)
        pending.append(request)
        return .accepted(requestID: request.requestID)
    }

    /// Yêu cầu còn chờ duyệt, cũ trước. Không lộ mã 6 số.
    public func pendingRequests(now: Date) -> [NodePairingRequestInfo] {
        dropExpired(now: now)
        return pending.filter { $0.token == nil }.sorted { $0.createdAt < $1.createdAt }.map { request in
            let left = request.createdAt.addingTimeInterval(limits.requestLifetime).timeIntervalSince(now)
            return NodePairingRequestInfo(
                requestID: request.requestID, nodeID: request.nodeID, name: request.name, app: request.app,
                secondsLeft: max(Int(left.rounded(.up)), 0), address: request.address,
                displayCount: request.displays?.count, link: request.link
            )
        }
    }

    /// Người trực gõ mã thấy trên màn của máy con. So mã trong thời gian cố định.
    public func approve(requestID: UUID, typedCode: String, now: Date) -> NodeApprovalResult {
        guard let index = pending.firstIndex(where: { $0.requestID == requestID && $0.token == nil }) else {
            return .notFound
        }
        guard !isExpired(pending[index], now: now) else {
            pending.remove(at: index)
            return .expired
        }
        let typed = String(typedCode.unicodeScalars.filter { !$0.properties.isWhitespace })
        guard NodeConstantTime.equal(typed, pending[index].code) else {
            pending[index].wrongAttempts += 1
            let left = limits.maxWrongAttempts - pending[index].wrongAttempts
            guard left > 0 else {
                pending.remove(at: index)
                return .cancelled
            }
            return .wrongCode(attemptsLeft: left)
        }
        let request = pending[index]
        let token = makeToken()
        let node: PairedNode
        // Ghép lại cùng máy: bỏ dấu đã gỡ cũ (TM.19).
        revokedMarks.removeAll { $0.nodeID == request.nodeID }
        if let existing = entries.firstIndex(where: { $0.node.id == request.nodeID }) {
            // Máy con đã ghép mà mất mã (cài lại, xoá Keychain): cấp mã mới, giữ vai đã gán.
            entries[existing].token = token
            entries[existing].node.name = request.name
            entries[existing].node.lastSeen = now
            entries[existing].node.link = request.link
            if let displays = request.displays, !displays.isEmpty {
                entries[existing].node.displays = displays
            }
            node = entries[existing].node
        } else {
            guard entries.count < limits.maxNodes else {
                return .full
            }
            // Màn máy con báo kèm yêu cầu: người trực gán vai được ngay, không chờ báo cáo đầu tiên.
            node = PairedNode(
                id: request.nodeID, name: request.name, pairedAt: now, lastSeen: now,
                displays: request.displays ?? [], link: request.link)
            entries.append(Entry(node: node, token: token))
        }
        pending[index].token = token
        pending[index].approvedAt = now
        return .approved(node)
    }

    /// Người trực từ chối. Trả `false` nếu không có yêu cầu này.
    @discardableResult
    public func deny(requestID: UUID) -> Bool {
        let before = pending.count
        pending.removeAll { $0.requestID == requestID }
        return pending.count != before
    }

    /// Máy con hỏi kết quả. Mã thiết bị trả đúng một lần, lần sau là `.gone`.
    public func pollPairing(requestID: UUID, now: Date) -> NodePairingPoll {
        dropExpired(now: now)
        guard let index = pending.firstIndex(where: { $0.requestID == requestID }) else {
            return .gone
        }
        guard let token = pending[index].token else {
            return .pending
        }
        pending.remove(at: index)
        return .approved(token: token, masterID: masterID, masterName: masterName)
    }

    // MARK: - Máy con đã ghép

    /// Máy con mang mã thiết bị này. So với mọi máy con trong thời gian cố định, không dừng sớm.
    public func authenticate(token: String) -> NodeID? {
        guard Self.isWellFormedToken(token) else {
            return nil
        }
        var found: NodeID?
        for entry in entries {
            let match = NodeConstantTime.equal(entry.token, token)
            if match {
                found = entry.node.id
            }
        }
        return found
    }

    /// Cập nhật "lần cuối thấy".
    public func touch(_ nodeID: NodeID, now: Date) {
        guard let index = index(of: nodeID) else {
            return
        }
        entries[index].node.lastSeen = now
    }

    /// Đường nối của lần mở luồng gần nhất (TM.14).
    public func setLink(_ link: NodeLink, for nodeID: NodeID) {
        guard let index = index(of: nodeID) else {
            return
        }
        entries[index].node.link = link
    }

    public var nodes: [PairedNode] { entries.map(\.node) }

    public func node(_ nodeID: NodeID) -> PairedNode? {
        index(of: nodeID).map { entries[$0].node }
    }

    @discardableResult
    public func rename(_ nodeID: NodeID, to name: String) -> Bool {
        guard let index = index(of: nodeID) else {
            return false
        }
        entries[index].node.name = Self.cleanName(name)
        return true
    }

    /// Gỡ máy con: mã thiết bị chết ngay. Giữ dấu đã gỡ (TM.19) để máy con đang tắt lúc bị gỡ, khi bật lên hỏi
    /// `prove`, nhận được câu `revoked` có chữ ký. Trả `false` nếu không có.
    @discardableResult
    public func revoke(_ nodeID: NodeID, now: Date = Date()) -> Bool {
        let removed = entries.filter { $0.node.id == nodeID }
        entries.removeAll { $0.node.id == nodeID }
        pending.removeAll { $0.nodeID == nodeID }
        if let entry = removed.first {
            revokedMarks.removeAll { $0.nodeID == nodeID }
            revokedMarks.append(NodeRegistryArchive.Revoked(nodeID: nodeID, token: entry.token, revokedAt: now))
            trimRevoked(now: now)
        }
        return !removed.isEmpty
    }

    /// Câu trả lời `POST /node/prove` (TM.19 mục 4.1) cho máy con `nodeID`: ký bằng mã của nó khi còn ghép
    /// (`paired`), hay bằng mã đã chết khi còn dấu đã gỡ (`revoked`). Không biết máy này thì `nil` (`unknown-node`).
    public func proveReply(
        nodeID: NodeID, nonce: String, term: Int, epoch: UUID, addr: String, now: Date
    ) -> NodeProveReply? {
        trimRevoked(now: now)
        let status: NodeProof.Status
        let token: String
        if let entry = entries.first(where: { $0.node.id == nodeID }) {
            status = .paired
            token = entry.token
            provers.insert(nodeID)
        } else if let mark = revokedMarks.last(where: { $0.nodeID == nodeID }) {
            status = .revoked
            token = mark.token
        } else {
            return nil
        }
        let message = NodeProof.message(
            status: status, nodeID: nodeID, nonce: nonce, masterID: masterID, term: term, epoch: epoch, addr: addr)
        return NodeProveReply(
            addr: addr, epoch: epoch, masterID: masterID, proof: NodeProof.sign(token: token, message: message),
            status: status, term: term)
    }

    /// Máy con này đã từng hỏi `prove` từ lúc mở; `false` thì là bản cũ (hay chưa nối lần nào), thẻ của nó nhắc cập
    /// nhật (``NodeHostText/updateNodeHint``).
    public func hasProved(_ nodeID: NodeID) -> Bool {
        provers.contains(nodeID)
    }

    /// Mọi máy con đã hỏi `prove` từ lúc máy chủ mở (thẻ máy con ở Cài đặt).
    public var provedNodeIDs: Set<NodeID> { provers }

    /// Dấu đã gỡ còn giữ (để test và Cài đặt).
    public var revokedNodeIDs: [NodeID] { revokedMarks.map(\.nodeID) }

    private func trimRevoked(now: Date) {
        revokedMarks.removeAll { now.timeIntervalSince($0.revokedAt) >= Self.revokedMarkLifetime }
        if revokedMarks.count > Self.maxRevokedMarks {
            revokedMarks.removeFirst(revokedMarks.count - Self.maxRevokedMarks)
        }
    }

    /// Gán một màn của máy con chiếu một Đầu ra đích; `target` `nil` là Không dùng. Trả vai mới của cả máy con, hoặc
    /// `nil` khi không có máy con này hay mã màn không hợp lệ.
    /// Màn đổi vai giữ Cảnh đầu ra riêng của nó (TM.8); Không dùng thì bỏ cả Cảnh riêng.
    @discardableResult
    public func setAssignment(nodeID: NodeID, displayID: String, target: OutputTarget?) -> NodeAssignment? {
        let look = index(of: nodeID).flatMap { entries[$0].node.assignment.looks[displayID] }
        return setChannel(
            nodeID: nodeID, displayID: displayID, channel: target.map { NodeChannel(target: $0, look: look) })
    }

    /// Gán một màn của máy con một kênh (vai gốc và Cảnh đầu ra riêng tuỳ chọn, TM.8); `nil` là Không dùng. Trả vai mới
    /// của cả máy con, hoặc `nil` khi không có máy con này hay mã màn không hợp lệ.
    @discardableResult
    public func setChannel(nodeID: NodeID, displayID: String, channel: NodeChannel?) -> NodeAssignment? {
        guard let index = index(of: nodeID),
            let assignment = previewChannel(nodeID: nodeID, displayID: displayID, channel: channel)
        else {
            return nil
        }
        entries[index].node.assignment = assignment
        return assignment
    }

    /// Vai mới của máy con nếu gán `channel` cho màn `displayID`, chưa ghi (để hỏi trần kênh riêng ở `NodeHub` trước).
    public func previewChannel(nodeID: NodeID, displayID: String, channel: NodeChannel?) -> NodeAssignment? {
        guard let index = index(of: nodeID), Self.isValidDisplayID(displayID) else {
            return nil
        }
        var assignment = entries[index].node.assignment
        if let channel {
            guard assignment.displays[displayID] != nil || assignment.displays.count < limits.maxDisplays * 2 else {
                return nil
            }
            assignment.displays[displayID] = channel.target
            assignment.looks[displayID] = channel.look
        } else {
            assignment.displays.removeValue(forKey: displayID)
            assignment.looks.removeValue(forKey: displayID)
        }
        return assignment
    }

    /// Các màn máy con vừa báo (từ `NodeReport.displays`); giữ tối đa `Limits.maxDisplays`.
    public func updateDisplays(_ nodeID: NodeID, displays: [NodeDisplay]) {
        guard let index = index(of: nodeID) else {
            return
        }
        entries[index].node.displays = Array(displays.prefix(limits.maxDisplays))
    }

    // MARK: - Lưu

    /// Dạng lưu (ứng dụng cất Keychain).
    public var archive: NodeRegistryArchive {
        NodeRegistryArchive(
            nodes: entries.map { NodeRegistryArchive.Node(node: $0.node, token: $0.token) }, revoked: revokedMarks)
    }

    /// Nạp danh sách đã lưu. Bỏ mục mã sai dạng, trùng mã hay trùng `nodeID`; giữ tối đa `maxNodes`. Trả số mục bị
    /// bỏ.
    @discardableResult
    public func load(_ archive: NodeRegistryArchive) -> Int {
        var kept: [Entry] = []
        for saved in archive.nodes where Self.isWellFormedToken(saved.token) {
            guard kept.count < limits.maxNodes,
                !kept.contains(where: { $0.node.id == saved.id || $0.token == saved.token })
            else {
                continue
            }
            var node = saved.node
            node.name = Self.cleanName(node.name)
            node.displays = Array(node.displays.prefix(limits.maxDisplays))
            kept.append(Entry(node: node, token: saved.token))
        }
        entries = kept
        pending = []
        // Dấu đã gỡ: mã đúng dạng, không trùng máy còn ghép, giữ dấu mới nhất của mỗi máy, tối đa `maxRevokedMarks`.
        var marks: [NodeRegistryArchive.Revoked] = []
        for mark in archive.revoked.sorted(by: { $0.revokedAt < $1.revokedAt })
        where Self.isWellFormedToken(mark.token) && !kept.contains(where: { $0.node.id == mark.nodeID }) {
            marks.removeAll { $0.nodeID == mark.nodeID }
            marks.append(mark)
        }
        revokedMarks = Array(marks.suffix(Self.maxRevokedMarks))
        return archive.nodes.count - kept.count
    }

    // MARK: - Luật chung

    /// Đúng 6 chữ số ASCII.
    public static func isSixDigits(_ code: String) -> Bool {
        let scalars = Array(code.unicodeScalars)
        return scalars.count == 6 && scalars.allSatisfy { ("0"..."9").contains($0) }
    }

    /// Mã thiết bị đúng dạng: 43 ký tự base64url.
    public static func isWellFormedToken(_ token: String) -> Bool {
        let scalars = Array(token.unicodeScalars)
        return scalars.count == tokenLength
            && scalars.allSatisfy {
                ("A"..."Z").contains($0) || ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-"
                    || $0 == "_"
            }
    }

    /// Bỏ ký tự điều khiển và định dạng, gọn khoảng trắng hai đầu, cắt còn `maxNameLength` ký tự.
    public static func cleanName(_ name: String?) -> String {
        let scalars = (name ?? "").unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned:
                false
            default:
                true
            }
        }
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        let trimmed = String(String(view).prefix(maxNameLength)).trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? defaultName : trimmed
    }

    /// Địa chỉ máy gọi để hiện: chỉ chữ số, chữ cái ASCII, `.`, `:`, `%`, `-`, tối đa 64 ký tự; bỏ tiền tố
    /// `::ffff:` của địa chỉ IPv4 viết kiểu IPv6. Rỗng hay có ký tự lạ thì `nil`.
    public static func cleanAddress(_ address: String) -> String? {
        var text = address.trimmingCharacters(in: .whitespaces)
        if text.lowercased().hasPrefix("::ffff:"), text.dropFirst(7).contains(".") {
            text = String(text.dropFirst(7))
        }
        guard !text.isEmpty, text.count <= 64,
            text.unicodeScalars.allSatisfy({
                $0.isASCII && ($0.properties.isAlphabetic || ".:%-0123456789".unicodeScalars.contains($0))
            })
        else {
            return nil
        }
        return text
    }

    /// Mã màn: không rỗng, tối đa 128 ký tự, không ký tự điều khiển.
    static func isValidDisplayID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 128
            && !id.unicodeScalars.contains { $0.properties.generalCategory == .control }
    }

    /// Mã hoá base64url không đệm.
    static func base64URL(_ bytes: [UInt8]) -> String {
        Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: - Bên trong

    private func makeToken() -> String {
        var bytes = randomBytes(Self.tokenBytes)
        // Nguồn ngẫu nhiên trả thiếu byte thì bù số 0 để mã luôn đúng dạng (nguồn thật luôn đủ).
        if bytes.count < Self.tokenBytes {
            bytes += [UInt8](repeating: 0, count: Self.tokenBytes - bytes.count)
        }
        return Self.base64URL(Array(bytes.prefix(Self.tokenBytes)))
    }

    private func index(of nodeID: NodeID) -> Int? {
        entries.firstIndex { $0.node.id == nodeID }
    }

    private func isExpired(_ request: Pending, now: Date) -> Bool {
        let start = request.approvedAt ?? request.createdAt
        return now.timeIntervalSince(start) >= limits.requestLifetime
    }

    private func dropExpired(now: Date) {
        pending.removeAll { isExpired($0, now: now) }
    }
}

/// So chuỗi bí mật (mã 6 số, mã thiết bị) trong thời gian không phụ thuộc vị trí byte khác đầu tiên. Bản riêng của
/// `NodeSync` (không dùng `ControlWeb`).
enum NodeConstantTime {
    /// Bằng nhau từng byte UTF-8. Khác độ dài thì trả `false` ngay: độ dài mã là công khai.
    static func equal(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8)
        let right = Array(rhs.utf8)
        guard left.count == right.count else {
            return false
        }
        var difference: UInt8 = 0
        for index in left.indices {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }
}
