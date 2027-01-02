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
        /// Có mà đọc ra hỏng (phiên bản lạ, dữ liệu sai): các máy phải ghép lại.
        case unreadable
        /// Keychain quá hạn hay từ chối (có thể macOS đang hỏi quyền) sau vài lần thử: danh sách có thể vẫn còn, đọc
        /// lại sau; không được ghi đè (C4).
        case unavailable
    }

    static func load(account: String = NodeRegistryArchive.keychainName, attempts: Int = 3) async -> Loaded {
        switch await KeychainItemRead.load(service: service, account: account, attempts: attempts) {
        case .missing:
            return .empty
        case .unavailable:
            logger.warning("Chưa đọc được danh sách máy con (Keychain quá hạn hoặc từ chối); sẽ đọc lại")
            return .unavailable
        case .data(let data):
            let text = String(decoding: data, as: UTF8.self)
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
            KeychainGate.delete(base(account) as CFDictionary) == errSecSuccess
        }
    }

    private static func base(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func blockingWrite(_ text: String, _ account: String) -> Bool {
        KeychainGate.delete(base(account) as CFDictionary)
        var item = base(account)
        item[kSecValueData as String] = Data(text.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return KeychainGate.add(item as CFDictionary, nil) == errSecSuccess
    }
}
