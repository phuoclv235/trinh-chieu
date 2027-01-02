import Foundation
import Security
import os

/// Mã thiết bị của máy con (TM.6) trong Keychain, mục riêng ``service``: khác mục `TrinhChieu.node` của máy chủ, không
/// vào `AppSettings`, không ra `.tccfg`, không ghi nhật ký. Đọc ghi ở nền có thời hạn, không chặn luồng chính. Hỏng
/// hay quá hạn thì coi như chưa ghép: máy con hiện mã ghép lại, không treo.
enum NodeCredentialStore {
    static let service = "TrinhChieu.nodeClient"
    static let account = "credentials"
    private static let logger = Logger(.node, "NodeCredentialStore")

    struct Credentials: Codable, Equatable, Sendable {
        var token: String
        var masterID: UUID
        var masterName: String?
        /// TM.19: máy chủ đã ghép từng chứng minh giữ mã thiết bị (`POST /node/prove`). Bản lưu cũ không có khoá này
        /// (đọc là `nil`, coi như chưa); từ đó máy con không hạ cấp xuống chế độ cũ nữa.
        var secured: Bool?
    }

    /// Keychain trục trặc (quá hạn, macOS đang hỏi quyền) thì đọc lại vài lần trước khi coi như chưa ghép (C4): một
    /// lần đọc lỗi lúc mở không được làm máy con hiện mã ghép mới khi mã cũ vẫn còn.
    static func load(attempts: Int = 5) async -> Credentials? {
        switch await KeychainItemRead.load(service: service, account: account, attempts: attempts, pause: .seconds(3)) {
        case .missing:
            return nil
        case .unavailable:
            logger.warning("Đọc mã thiết bị không được sau nhiều lần thử; coi như chưa ghép")
            return nil
        case .data(let bytes):
            guard let credentials = try? JSONDecoder().decode(Credentials.self, from: bytes),
                !credentials.token.isEmpty
            else {
                logger.warning("Mã thiết bị đã lưu đọc không được; coi như chưa ghép")
                return nil
            }
            return credentials
        }
    }

    @discardableResult static func save(_ credentials: Credentials) async -> Bool {
        guard let data = try? JSONEncoder().encode(credentials) else { return false }
        let saved = await KeychainVault.inBackground(timeout: .seconds(4), fallback: false) {
            blockingWrite(data)
        }
        if !saved {
            logger.warning("Không lưu được mã thiết bị; mở lại ứng dụng sẽ phải ghép lại")
        }
        return saved
    }

    static func clear() async {
        _ = await KeychainVault.inBackground(timeout: .seconds(4), fallback: false) {
            KeychainGate.delete(base as CFDictionary) == errSecSuccess
        }
    }

    private static var base: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func blockingWrite(_ data: Data) -> Bool {
        KeychainGate.delete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return KeychainGate.add(item as CFDictionary, nil) == errSecSuccess
    }
}
