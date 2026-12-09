import Foundation
import Security

/// Khoá Zoom trong Keychain: dịch vụ `trinhchieu-probe`, tài khoản `zoom-client-id`, `zoom-client-secret`.
/// Phuoc tự nhập bằng `security add-generic-password -s trinhchieu-probe -a <tài khoản> -w`.
enum ProbeKeychain {
    static let service = "trinhchieu-probe"

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data,
            let value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !value.isEmpty
        else { return nil }
        return value
    }
}
