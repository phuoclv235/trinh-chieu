import Foundation

/// Đường dẫn của Kết nối Claude, tương đối với thư mục dữ liệu ứng dụng (`~/Library/Application Support/TrinhChieu`).
public enum AgentPaths {
    public static let directory = "agent"
    public static let socket = "agent/agent.sock"
    public static let token = "agent/token"
    /// Trần độ dài đường ổ cắm Unix trên macOS (`sun_path` 104 byte, kể cả byte 0 cuối).
    public static let maxSocketPathBytes = 103
    /// Tên máy chủ trong tệp cấu hình của khách.
    public static let serverKey = "trinhchieu"

    /// Thư mục dữ liệu mặc định của ứng dụng cho một thư mục nhà.
    public static func supportDirectory(home: URL) -> URL {
        home.appendingPathComponent("Library/Application Support/TrinhChieu", isDirectory: true)
    }

    public static func fits(socketPath: String) -> Bool {
        socketPath.utf8.count <= maxSocketPathBytes
    }
}

/// Ghi mục `trinhchieu` vào cấu hình của Claude Desktop (`claude_desktop_config.json`) mà không đụng mục khác.
public enum AgentClientConfig {
    public enum MergeError: Error, Sendable, Equatable {
        /// Tệp có sẵn không phải JSON đối tượng: không ghi đè, báo bạn mở tay.
        case unreadable
        /// `mcpServers` có sẵn nhưng không phải đối tượng.
        case unexpectedShape
    }

    /// Thân tệp mới; `existing` là thân tệp cũ (`nil` khi chưa có tệp). Ứng dụng giữ bản `.bak` trước khi ghi.
    public static func mergeClaudeDesktop(existing: Data?, relayPath: String) throws(MergeError) -> Data {
        var root: [String: AgentJSON] = [:]
        if let existing, !existing.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
            guard let text = String(data: existing, encoding: .utf8), case .object(let object)? = AgentJSON.parse(text)
            else { throw .unreadable }
            root = object
        }
        var servers: [String: AgentJSON] = [:]
        if let current = root["mcpServers"] {
            guard case .object(let object) = current else { throw .unexpectedShape }
            servers = object
        }
        servers[AgentPaths.serverKey] = ["command": .string(relayPath), "args": []]
        root["mcpServers"] = .object(servers)
        return Data(pretty(.object(root)).utf8)
    }

    /// Lệnh cho Claude Code. Đường có khoảng trắng được đặt trong nháy đơn.
    public static func claudeCodeCommand(relayPath: String) -> String {
        "claude mcp add \(AgentPaths.serverKey) -- \(shellQuoted(relayPath))"
    }

    static func shellQuoted(_ text: String) -> String {
        let safe = text.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) || "/._-".unicodeScalars.contains($0)
        }
        return safe ? text : "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func pretty(_ json: AgentJSON) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(json), let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text + "\n"
    }
}

/// Phần thuần của cầu `trinhchieu-mcp`.
public enum AgentRelayLogic {
    /// Trả lời thay Hệ thống khi chưa nối được ổ cắm: yêu cầu có `id` nhận lỗi; thông báo, dòng hỏng thì im.
    public static func unavailableReply(to line: String) -> String? {
        guard let object = AgentJSON.parse(line)?.objectValue, object["method"]?.stringValue != nil,
            let id = object["id"], AgentSession.isValidID(id)
        else { return nil }
        return AgentRPC.error(id: id, code: AgentRPCCode.serverError, message: AgentLinkText.unavailable).line()
    }

    /// Quyền tệp mã phải chỉ cho chủ (`0600` hay chặt hơn).
    public static func isPrivateMode(_ mode: UInt32) -> Bool {
        mode & 0o077 == 0
    }
}
