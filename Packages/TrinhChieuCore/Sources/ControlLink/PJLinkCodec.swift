import CoreModel
import Foundation

/// PJLink lớp 1 cho máy chiếu (N11.2). Thuần: dựng dòng lệnh, đọc lời chào và lời đáp. Phần băm MD5 nhận hàm băm
/// truyền vào (ứng dụng đưa `Insecure.MD5` của CryptoKit; test Linux dùng vector có sẵn).
public enum PJLinkCodec {
    /// Lời chào của máy chiếu khi vừa nối.
    public enum Greeting: Sendable, Hashable {
        /// `PJLINK 0`: không cần mật khẩu.
        case open
        /// `PJLINK 1 <số ngẫu nhiên>`: phải ghép mật khẩu.
        case authenticate(random: String)
        /// `PJLINK ERRA`: sai mật khẩu.
        case authenticationError
    }

    /// Lời đáp một lệnh.
    public enum Reply: Sendable, Hashable {
        case ok
        /// `ERR1` lệnh lạ, `ERR2` tham số sai, `ERR3` máy đang bận (đang khởi động, làm nguội), `ERR4` máy hỏng.
        case error(Int)
        /// Sai mật khẩu (`PJLINK ERRA`).
        case authenticationError
        /// Lời đáp truy vấn (`%1POWR=1`): phần sau dấu `=`.
        case value(String)
    }

    /// Dòng dài nhất đọc từ máy chiếu (theo chuẩn tối đa 136 byte).
    public static let maxLineLength = 136

    /// Phần thân lệnh (không có tiền tố xác thực, có `\r`).
    public static func line(for command: PJLinkCommand) -> String? {
        switch command {
        case .powerOn: return "%1POWR 1\r"
        case .powerOff: return "%1POWR 0\r"
        case .shutter(let closed): return closed ? "%1AVMT 31\r" : "%1AVMT 30\r"
        case .input(let input):
            guard (11...99).contains(input) else { return nil }
            return "%1INPT \(input)\r"
        }
    }

    /// Lệnh đầy đủ gửi đi: có xác thực thì đặt `md5(random + mật khẩu)` dạng 32 chữ hex thường lên trước.
    public static func request(
        _ command: PJLinkCommand, greeting: Greeting, password: String?, md5Hex: (String) -> String
    ) -> String? {
        guard let body = line(for: command) else { return nil }
        return request(body: body, greeting: greeting, password: password, md5Hex: md5Hex)
    }

    /// Lệnh hỏi trạng thái nguồn, dùng cho nút "Gửi thử" (không bật tắt gì).
    public static let powerQuery = "%1POWR ?\r"

    /// Như ``request(_:greeting:password:md5Hex:)`` với thân lệnh có sẵn (ví dụ ``powerQuery``).
    public static func request(
        body: String, greeting: Greeting, password: String?, md5Hex: (String) -> String
    ) -> String? {
        switch greeting {
        case .open: return body
        case .authenticate(let random):
            guard let password, !password.isEmpty else { return nil }
            let digest = md5Hex(random + password).lowercased()
            guard digest.count == 32, digest.allSatisfy(\.isHexDigit) else { return nil }
            return digest + body
        case .authenticationError: return nil
        }
    }

    /// Đọc lời chào. Dòng lạ, cụt, quá dài: `nil`.
    public static func greeting(_ raw: String) -> Greeting? {
        guard let line = clean(raw) else { return nil }
        let parts = line.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.first?.uppercased() == "PJLINK", parts.count >= 2 else { return nil }
        switch parts[1].uppercased() {
        case "0": return parts.count == 2 ? .open : nil
        case "1":
            guard parts.count == 3, parts[2].count == 8, parts[2].allSatisfy(\.isHexDigit) else { return nil }
            return .authenticate(random: String(parts[2]))
        case "ERRA": return .authenticationError
        default: return nil
        }
    }

    /// Đọc lời đáp một lệnh `%1XXXX=...`.
    public static func reply(_ raw: String) -> Reply? {
        guard let line = clean(raw) else { return nil }
        if line.uppercased() == "PJLINK ERRA" { return .authenticationError }
        guard line.hasPrefix("%1"), line.count >= 7, let equals = line.firstIndex(of: "=") else { return nil }
        let value = String(line[line.index(after: equals)...])
        switch value.uppercased() {
        case "OK": return .ok
        case "ERR1": return .error(1)
        case "ERR2": return .error(2)
        case "ERR3": return .error(3)
        case "ERR4": return .error(4)
        case "ERRA": return .authenticationError
        default: return value.isEmpty ? nil : .value(value)
        }
    }

    static func clean(_ raw: String) -> String? {
        guard raw.utf8.count <= maxLineLength else { return nil }
        let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))
        guard !line.isEmpty, line.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value < 127 }) else { return nil }
        return line
    }
}
