import Foundation
import NodeSync
import Security
import os

/// Danh sách máy con đã ghép trong Keychain (TM.5), mục riêng ``service`` (tài khoản
/// `NodeRegistryArchive.keychainName`): mã thiết bị là bí mật, không vào `AppSettings`, không ra `.tccfg`, không ghi
/// nhật ký. Đọc ghi ở nền có thời hạn, không chặn luồng chính. Hỏng thì coi như chưa ghép máy nào và báo nhẹ.
enum NodeKeychainStore {
    static let service = "TrinhChieu.node"
    /// Danh sách máy con **nhận từ máy chính** khi máy này là máy dự phòng (TM.11); nhận điều khiển mới thành danh sách
    /// của máy này.
    static let standbyAccount = "standby.registry"
    private static let logger = Logger(.node, "NodeKeychainStore")

    enum Loaded: Sendable {
        case archive(NodeRegistryArchive)
        /// Không có gì đã lưu (lần đầu).
        case empty
        /// Có mà đọc không được (hỏng, phiên bản lạ, Keychain quá hạn).
        case unreadable
    }

    static func load(account: String = NodeRegistryArchive.keychainName) async -> Loaded {
        let read = await KeychainVault.inBackground(timeout: .seconds(4), fallback: ReadResult.timedOut) {
            blockingRead(account)
        }
        switch read {
        case .missing:
            return .empty
        case .timedOut:
            logger.warning("Đọc danh sách máy con quá hạn; coi như chưa ghép máy nào")
            return .unreadable
        case .text(let text):
            let archive = NodeRegistryArchive.decode(text)
            // `decode` trả danh sách rỗng khi hỏng: chuỗi có mục mà đọc ra rỗng là hỏng.
            if archive.nodes.isEmpty, text.contains("\"token\"") {
                logger.warning("Danh sách máy con đã ghép đọc không được; coi như chưa ghép máy nào")
                return .unreadable
            }
            return .archive(archive)
        }
    }

    @discardableResult static func save(
        _ archive: NodeRegistryArchive, account: String = NodeRegistryArchive.keychainName
    ) async -> Bool {
        let text = archive.encoded()
        let saved = await KeychainVault.inBackground(timeout: .seconds(4), fallback: false) {
            blockingWrite(text, account)
        }
        if !saved {
            logger.warning("Không lưu được danh sách máy con đã ghép")
        }
        return saved
    }

    static func clear(account: String) async {
        _ = await KeychainVault.inBackground(timeout: .seconds(4), fallback: false) {
            SecItemDelete(base(account) as CFDictionary) == errSecSuccess
        }
    }

    private enum ReadResult: Sendable {
        case text(String)
        case missing
        case timedOut
    }

    private static func base(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func blockingRead(_ account: String) -> ReadResult {
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return .missing
        }
        return .text(String(decoding: data, as: UTF8.self))
    }

    private static func blockingWrite(_ text: String, _ account: String) -> Bool {
        SecItemDelete(base(account) as CFDictionary)
        var item = base(account)
        item[kSecValueData as String] = Data(text.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
