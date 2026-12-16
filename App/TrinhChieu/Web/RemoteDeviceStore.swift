import ControlWeb
import Foundation
import Security
import os

/// Danh sách thiết bị đã ghép trong Keychain (giai đoạn 5, X3), mục riêng ``service`` để không lẫn với khoá API
/// (Xuất cấu hình `.tccfg` chỉ đọc mục của khoá API, nên mã thiết bị không bao giờ ra tệp). Đọc ghi ở nền có thời hạn,
/// không chặn luồng chính. Danh sách hỏng thì coi như chưa ghép máy nào và báo nhẹ.
enum RemoteDeviceStore {
    static let service = "TrinhChieu.remote"
    private static let logger = Logger(.remote, "RemoteDeviceStore")

    enum Loaded: Sendable {
        case devices([RemoteDevice])
        /// Không có gì đã lưu (lần đầu).
        case empty
        /// Có mà đọc không được (hỏng, phiên bản lạ, Keychain quá hạn).
        case unreadable
    }

    static func load() async -> Loaded {
        let text = await KeychainVault.inBackground(timeout: .seconds(4), fallback: String?.none) {
            blockingRead()
        }
        guard let text else { return .empty }
        guard let devices = RemoteDeviceArchive.decode(text) else {
            logger.warning("Danh sách thiết bị đã ghép đọc không được; coi như chưa ghép máy nào")
            return .unreadable
        }
        return .devices(devices)
    }

    @discardableResult static func save(_ devices: [RemoteDevice]) async -> Bool {
        let text = RemoteDeviceArchive.encode(devices)
        let saved = await KeychainVault.inBackground(timeout: .seconds(4), fallback: false) {
            blockingWrite(text)
        }
        if !saved {
            logger.warning("Không lưu được danh sách thiết bị đã ghép")
        }
        return saved
    }

    private static var base: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: RemoteDeviceArchive.keychainName,
        ]
    }

    private static func blockingRead() -> String? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func blockingWrite(_ text: String) -> Bool {
        SecItemDelete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = Data(text.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
