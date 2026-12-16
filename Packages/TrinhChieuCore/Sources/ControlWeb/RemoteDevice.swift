import Foundation

/// Một thiết bị đã ghép (giai đoạn 5, mục 2.3). Ứng dụng lưu danh sách trong Keychain (`remote.devices`), không vào
/// `AppSettings`, không xuất ra `.tccfg`, không ghi nhật ký.
public struct RemoteDevice: Sendable, Hashable, Codable, Identifiable {
    /// Định danh công khai (hiện ở Cài đặt, ghi nhật ký được).
    public var id: String
    /// Mã thiết bị bí mật: 64 chữ số hex (32 byte ngẫu nhiên).
    public var token: String
    public var name: String
    public var role: RemoteRole
    public var pairedAt: Date
    public var lastSeen: Date

    public init(id: String, token: String, name: String, role: RemoteRole, pairedAt: Date, lastSeen: Date) {
        self.id = id
        self.token = token
        self.name = name
        self.role = role
        self.pairedAt = pairedAt
        self.lastSeen = lastSeen
    }

    /// Tên dài nhất giữ lại.
    public static let maximumNameLength = 40
    /// Tên khi thiết bị không gửi tên.
    public static let defaultName = "Thiết bị"

    /// Làm sạch tên do trang gửi: bỏ ký tự điều khiển, gộp khoảng trắng, cắt 40 ký tự; rỗng thì tên mặc định.
    public static func cleanName(_ raw: String?) -> String {
        guard let raw else {
            return defaultName
        }
        let visible = raw.unicodeScalars.map { scalar -> Character in
            CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar)
                ? " " : Character(scalar)
        }
        let words = String(visible).split(whereSeparator: \.isWhitespace)
        let joined = words.joined(separator: " ")
        guard !joined.isEmpty else {
            return defaultName
        }
        return String(joined.prefix(maximumNameLength))
    }

    /// Mã đúng dạng (64 chữ số hex thường).
    static func isWellFormedToken(_ token: String) -> Bool {
        token.utf8.count == 64 && token.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

/// Mã ghép 6 chữ số đang mở. Dùng một lần, sống `PairingRegistry.Limits.codeLifetime`.
public struct PairingCode: Sendable, Hashable {
    public var code: String
    public var expiresAt: Date

    public init(code: String, expiresAt: Date) {
        self.code = code
        self.expiresAt = expiresAt
    }
}
