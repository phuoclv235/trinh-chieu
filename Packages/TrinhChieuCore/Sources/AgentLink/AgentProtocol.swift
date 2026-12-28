import Foundation

/// Phiên bản giao thức MCP mà Kết nối Claude phục vụ (TY.1 mục 5).
///
/// Danh sách đối chiếu `Sources/MCP/Base/Versioning.swift` của SDK Swift chính thức (22/12/2026). Bỏ `2024-11-05`:
/// bản đó chưa có `structuredContent`, `annotations` mà mọi khách Claude hiện tại đều đã vượt qua.
public enum AgentProtocolVersion {
    /// Đời có bắt tay `initialize`, mới nhất trước.
    public static let handshake = ["2025-11-25", "2025-06-18", "2025-03-26"]
    /// Đời không bắt tay: mỗi yêu cầu mang phiên bản trong `_meta`.
    public static let stateless = ["2026-07-28"]
    public static var supported: [String] { stateless + handshake }

    /// Bản trả lời cho `initialize`: bản khách xin nếu có trong ``handshake``, không thì bản mới nhất ta có.
    public static func negotiate(requested: String?) -> String {
        if let requested, handshake.contains(requested) {
            return requested
        }
        return handshake[0]
    }
}

/// Khoá `_meta` dành riêng của giao thức (đời `2026-07-28`).
public enum AgentMetaKey {
    public static let protocolVersion = "io.modelcontextprotocol/protocolVersion"
    public static let clientInfo = "io.modelcontextprotocol/clientInfo"
    public static let serverInfo = "io.modelcontextprotocol/serverInfo"
}

/// Mã lỗi JSON-RPC dùng ở Kết nối Claude.
public enum AgentRPCCode {
    public static let parseError: Int64 = -32_700
    public static let invalidRequest: Int64 = -32_600
    public static let methodNotFound: Int64 = -32_601
    public static let invalidParams: Int64 = -32_602
    public static let internalError: Int64 = -32_603
    /// Lỗi của máy chủ: chưa được cho phép, Hệ thống chưa mở, quá nhiều lệnh.
    public static let serverError: Int64 = -32_000
    public static let unsupportedProtocolVersion: Int64 = -32_022
}

/// Dựng thân trả lời JSON-RPC.
public enum AgentRPC {
    public static func result(id: AgentJSON, _ result: AgentJSON) -> AgentJSON {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    public static func error(id: AgentJSON, code: Int64, message: String, data: AgentJSON? = nil) -> AgentJSON {
        var error: [String: AgentJSON] = ["code": .integer(code), "message": .string(message)]
        if let data {
            error["data"] = data
        }
        return ["jsonrpc": "2.0", "id": id, "error": .object(error)]
    }
}

/// Thông tin khách tự khai (`clientInfo`). Chỉ để người dùng thấy, không phải ranh giới bảo mật.
public struct AgentClientInfo: Sendable, Hashable, Codable {
    public var name: String
    public var version: String?

    /// Tên tối đa 60 ký tự, bỏ ký tự điều khiển; rỗng thì "Khách không tên".
    public init(name: String, version: String? = nil) {
        self.name = Self.clean(name, limit: 60, fallback: AgentLinkUIText.t("Khách không tên"))
        self.version = version.map { Self.clean($0, limit: 30, fallback: "") }.flatMap { $0.isEmpty ? nil : $0 }
    }

    init(json: AgentJSON?) {
        self.init(name: json?["name"]?.stringValue ?? "", version: json?["version"]?.stringValue)
    }

    static func clean(_ text: String, limit: Int, fallback: String) -> String {
        let scalars = text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let cleaned = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespaces)
        let cut = String(cleaned.prefix(limit))
        return cut.isEmpty ? fallback : cut
    }
}

/// Thông tin máy chủ gửi khách.
public enum AgentServerInfo {
    public static let name = "trinhchieu"
    public static let title = "TrinhChieu"
    public static func json(version: String) -> AgentJSON {
        ["name": .string(name), "title": .string(title), "version": .string(version)]
    }
}
