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

    public var version: Int
    public var nodes: [Node]

    public init(version: Int = NodeRegistryArchive.currentVersion, nodes: [Node] = []) {
        self.version = version
        self.nodes = nodes
    }

    public var description: String {
        "NodeRegistryArchive(version: \(version), nodes: \(nodes.count))"
    }

    public var debugDescription: String { description }

    private enum CodingKeys: String, CodingKey {
        case version
        case nodes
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
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(nodes, forKey: .nodes)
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
