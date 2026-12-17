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
    }

    static func load() async -> Credentials? {
        let data = await KeychainVault.inBackground(timeout: .seconds(4), fallback: ReadResult.timedOut) {
            blockingRead()
        }
        switch data {
        case .missing:
            return nil
        case .timedOut:
            logger.warning("Đọc mã thiết bị quá hạn; coi như chưa ghép")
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
            SecItemDelete(base as CFDictionary) == errSecSuccess
        }
    }

    private enum ReadResult: Sendable {
        case data(Data)
        case missing
        case timedOut
    }

    private static var base: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func blockingRead() -> ReadResult {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return .missing
        }
        return .data(data)
    }

    private static func blockingWrite(_ data: Data) -> Bool {
        SecItemDelete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
