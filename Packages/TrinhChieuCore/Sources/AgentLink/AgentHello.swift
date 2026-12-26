import Foundation

/// Dòng mở đầu của mỗi kết nối ổ cắm từ cầu `trinhchieu-mcp` (TY.1 mục 4.4): `{"agentLink":1,"token":"<mã>"}`.
public enum AgentHello {
    public static let version: Int64 = 1

    public static func line(token: String) -> String {
        AgentJSON.object(["agentLink": .integer(version), "token": .string(token)]).line()
    }

    /// Dòng máy chủ gửi trước khi đóng một kết nối đúng mã nhưng đã đủ ``AgentLimits/maxConnections`` kết nối:
    /// `{"agentLink":1,"error":"busy"}`. Sai mã hay đang tạm ngừng nhận thì vẫn đóng im lặng (mục 4.4).
    public static let busyLine = AgentJSON.object(["agentLink": .integer(version), "error": .string("busy")]).line()

    /// Dòng từ máy chủ là lời từ chối ``busyLine``.
    public static func isBusy(_ line: String) -> Bool {
        guard line.utf8.count <= 256, let json = AgentJSON.parse(line), json["agentLink"]?.integerValue == version
        else { return false }
        return json["error"]?.stringValue == "busy"
    }

    /// Mã trong dòng mở đầu; `nil` nếu dòng sai dạng hay sai phiên bản.
    public static func token(in line: String) -> String? {
        guard line.utf8.count <= 256, let json = AgentJSON.parse(line), json["agentLink"]?.integerValue == version,
            let token = json["token"]?.stringValue, AgentToken.isWellFormed(token)
        else { return nil }
        return token
    }
}

/// Mã bí mật của Kết nối Claude: 64 chữ số hex thường.
public enum AgentToken {
    public static let hexLength = 64

    public static func isWellFormed(_ token: String) -> Bool {
        token.utf8.count == hexLength && token.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// Mã từ 32 byte ngẫu nhiên. Ứng dụng lấy byte bằng `SecRandomCopyBytes`; test truyền byte cố định.
    public static func make(from bytes: [UInt8]) -> String? {
        guard bytes.count == hexLength / 2 else { return nil }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// So trong thời gian không phụ thuộc vị trí byte khác đầu tiên. Khác độ dài thì `false` ngay (độ dài công khai).
    public static func equal(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8)
        let right = Array(rhs.utf8)
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for index in left.indices {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }
}

/// Chặn dò mã: sai 5 lần trong 1 phút thì ngừng nhận kết nối mới 1 phút (TY.1 mục 4.4).
public struct AgentHelloGuard: Sendable {
    public static let maxFailures = 5
    public static let window: TimeInterval = 60
    public static let pause: TimeInterval = 60

    private var failures: [TimeInterval] = []
    private var pausedUntil: TimeInterval = -.infinity

    public init() {}

    public func isPaused(at now: TimeInterval) -> Bool {
        now < pausedUntil
    }

    /// Kiểm dòng mở đầu với mã đang dùng. Đang tạm ngưng thì luôn `false`.
    public mutating func check(line: String, expected: String, at now: TimeInterval) -> Bool {
        guard !isPaused(at: now) else { return false }
        if let token = AgentHello.token(in: line), AgentToken.equal(token, expected) {
            return true
        }
        failures = failures.filter { now - $0 < Self.window } + [now]
        if failures.count >= Self.maxFailures {
            pausedUntil = now + Self.pause
            failures = []
        }
        return false
    }
}

/// Tách luồng byte thành dòng (MCP stdio: mỗi thông điệp một dòng, không có `\n` bên trong).
public struct AgentLineFramer: Sendable {
    public enum Output: Sendable, Equatable {
        case line(String)
        /// Dòng vượt trần: người gọi đóng kết nối.
        case overflow
    }

    private var buffer: [UInt8] = []
    public let maxLineBytes: Int

    public init(maxLineBytes: Int = AgentLimits.maxLineBytes) {
        self.maxLineBytes = maxLineBytes
    }

    /// Nạp thêm byte, trả các dòng đủ (bỏ `\r` cuối). Byte UTF-8 hỏng được thay bằng U+FFFD.
    public mutating func feed(_ bytes: some Sequence<UInt8>) -> [Output] {
        var outputs: [Output] = []
        for byte in bytes {
            if byte == 0x0A {
                if buffer.last == 0x0D { buffer.removeLast() }
                outputs.append(.line(String(decoding: buffer, as: UTF8.self)))
                buffer.removeAll(keepingCapacity: true)
            } else {
                buffer.append(byte)
                if buffer.count > maxLineBytes {
                    buffer.removeAll()
                    outputs.append(.overflow)
                    return outputs
                }
            }
        }
        return outputs
    }

    public var pendingByteCount: Int { buffer.count }
}
