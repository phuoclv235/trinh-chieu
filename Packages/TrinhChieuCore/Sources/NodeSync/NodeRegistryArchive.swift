import Foundation

/// Danh sách máy con đã ghép dạng lưu được (giai đoạn 2b, mục 4.4): ứng dụng cất chuỗi `encoded()` trong Keychain
/// (mục `node.paired`), không vào `AppSettings`, không ra `.tccfg`, không ghi nhật ký.
///
/// Đọc khoan dung: chuỗi hỏng, cụt hay phiên bản lạ cho danh sách rỗng; một mục hỏng chỉ bỏ mục đó. Mã thiết bị là
/// bí mật: không có trong `description`, `debugDescription`.
public struct NodeRegistryArchive: Sendable, Equatable, Codable, CustomStringConvertible, CustomDebugStringConvertible {
    /// Tên mục trong Keychain.
    public static let keychainName = "node.paired"
    public static let currentVersion = 1
    /// Số mục đọc tối đa (chống tệp phình).
    public static let maxEntries = 64

    /// Một máy con kèm mã thiết bị của nó.
    public struct Node: Sendable, Equatable, Codable, CustomStringConvertible, CustomDebugStringConvertible {
        public var node: PairedNode
        public var token: String

        public init(node: PairedNode, token: String) {
            self.node = node
            self.token = token
        }

        public var id: NodeID { node.id }

        public var description: String {
            "NodeRegistryArchive.Node(id: \(node.id), name: \(node.name))"
        }

        public var debugDescription: String { description }

        private enum CodingKeys: String, CodingKey {
            case node
            case token
        }
    }

    /// Dấu đã gỡ (TM.19 mục 4.4): máy con bị gỡ và mã đã chết của nó, để ký `status: revoked`.
    public struct Revoked: Sendable, Equatable, Codable, CustomStringConvertible, CustomDebugStringConvertible {
        public var nodeID: NodeID
        public var token: String
        public var revokedAt: Date

        public init(nodeID: NodeID, token: String, revokedAt: Date) {
            self.nodeID = nodeID
            self.token = token
            self.revokedAt = revokedAt
        }

        /// Không in mã.
        public var description: String { "NodeRegistryArchive.Revoked(nodeID: \(nodeID))" }
        public var debugDescription: String { description }

        private enum CodingKeys: String, CodingKey {
            case nodeID
            case token
            case revokedAt
        }
    }

    public var version: Int
    public var nodes: [Node]
    /// Khoá tuỳ chọn `revoked`: bản cũ bỏ qua khoá lạ; rỗng thì không ghi khoá (bản lưu không đổi).
    public var revoked: [Revoked]

    public init(version: Int = NodeRegistryArchive.currentVersion, nodes: [Node] = [], revoked: [Revoked] = []) {
        self.version = version
        self.nodes = nodes
        self.revoked = revoked
    }

    public var description: String {
        "NodeRegistryArchive(version: \(version), nodes: \(nodes.count), revoked: \(revoked.count))"
    }

    public var debugDescription: String { description }

    private enum CodingKeys: String, CodingKey {
        case version
        case nodes
        case revoked
    }

    private struct LenientRevoked: Decodable {
        var value: Revoked?

        init(from decoder: any Decoder) throws {
            value = try? Revoked(from: decoder)
        }
    }

    /// Mục hỏng thì thành `nil` thay vì làm hỏng cả danh sách.
    private struct Lenient: Decodable {
        var value: Node?

        init(from decoder: any Decoder) throws {
            value = try? Node(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        let raw = (try? container.decodeIfPresent([Lenient].self, forKey: .nodes)) ?? nil
        nodes = Array((raw ?? []).compactMap(\.value).prefix(Self.maxEntries))
        let marks = (try? container.decodeIfPresent([LenientRevoked].self, forKey: .revoked)) ?? nil
        revoked = Array((marks ?? []).compactMap(\.value).prefix(Self.maxEntries))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(nodes, forKey: .nodes)
        if !revoked.isEmpty {
            try container.encode(revoked, forKey: .revoked)
        }
    }

    /// JSON một dòng (ngày mili giây). Không mã hoá được thì trả danh sách rỗng.
    public func encoded() -> String {
        NodeCoding.encodeLine(self) ?? "{\"nodes\":[],\"version\":\(Self.currentVersion)}"
    }

    /// Đọc lại; hỏng, cụt hay phiên bản lạ thì danh sách rỗng, không ném lỗi.
    public static func decode(_ text: String) -> NodeRegistryArchive {
        guard let archive = NodeCoding.decode(NodeRegistryArchive.self, from: text),
            archive.version == currentVersion
        else {
            return NodeRegistryArchive()
        }
        return archive
    }
}
