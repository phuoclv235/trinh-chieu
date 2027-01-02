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
        /// Có mà đọc ra hỏng (phiên bản lạ, dữ liệu sai).
        case unreadable
        /// Keychain quá hạn hay từ chối sau vài lần thử: danh sách có thể vẫn còn, đọc lại sau; không được ghi đè (D10).
        case unavailable
    }

    static func load(attempts: Int = 3) async -> Loaded {
        switch await KeychainItemRead.load(
            service: service, account: RemoteDeviceArchive.keychainName, attempts: attempts)
        {
        case .missing:
            return .empty
        case .unavailable:
            logger.warning("Chưa đọc được danh sách thiết bị đã ghép (Keychain quá hạn hoặc từ chối); sẽ đọc lại")
            return .unavailable
        case .data(let data):
            guard let devices = RemoteDeviceArchive.decode(String(decoding: data, as: UTF8.self)) else {
                logger.warning("Danh sách thiết bị đã ghép đọc không được; coi như chưa ghép máy nào")
                return .unreadable
            }
            return .devices(devices)
        }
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

    private static func blockingWrite(_ text: String) -> Bool {
        KeychainGate.delete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = Data(text.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return KeychainGate.add(item as CFDictionary, nil) == errSecSuccess
    }
}
