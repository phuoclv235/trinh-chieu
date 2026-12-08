import Foundation
import LiveCaption
import Security

/// Khoá API của dịch vụ phiên dịch trong Keychain của máy (mục mật khẩu chung, dịch vụ ``service``). Khoá không bao
/// giờ ghi ra tệp, nhật ký hay thông báo lỗi.
struct KeychainSecrets: SecretProviding {
    static let service = "TrinhChieu.interpretation"
    /// Nơi bản thử SpeechProbe (TP.0) lưu khoá; dùng lại khi chưa đặt khoá trong Hệ thống.
    static let probeService = "trinhchieu-probe"

    func secret(named name: String) async -> String? {
        Self.read(name)
    }

    static func read(_ name: String) -> String? {
        read(name, service: service) ?? read(name, service: probeService)
    }

    private static func read(_ name: String, service: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: name, kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        let value = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    /// Tên mọi khoá đã lưu dưới ``service`` (dùng khi xuất cấu hình, TC.1). Không đọc giá trị.
    static func storedNames() -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let items = result as? [[String: Any]]
        else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    /// Lưu `value`; chuỗi rỗng thì xoá khoá. `true` khi thành công.
    @discardableResult static func write(_ name: String, value: String) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: name,
        ]
        SecItemDelete(base as CFDictionary)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        var item = base
        item[kSecValueData as String] = Data(trimmed.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
