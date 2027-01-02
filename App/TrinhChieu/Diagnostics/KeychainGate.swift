import Foundation
import Security

/// Mọi lệnh Keychain của app đi qua đây (coordinator dặn 2027-01-02). Bản Debug có `TC_DIAG_NO_KEYCHAIN=1` thì app coi
/// Keychain như trống: đọc trả "không có", ghi và xoá báo xong mà không chạm Keychain thật. Mỗi bản dựng thử có chữ ký
/// mới nên macOS hỏi mật khẩu lại, khoá bàn phím khi chụp tự động; công tắc này tránh việc đó và không đụng tới khoá
/// đang có. Bản phát hành luôn gọi thẳng Keychain.
enum KeychainGate {
    #if DEBUG
        static let disabled = ProcessInfo.processInfo.environment["TC_DIAG_NO_KEYCHAIN"] == "1"
    #else
        static let disabled = false
    #endif

    static func copyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        disabled ? errSecItemNotFound : SecItemCopyMatching(query, result)
    }

    @discardableResult
    static func add(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        disabled ? errSecSuccess : SecItemAdd(attributes, result)
    }

    static func update(_ query: CFDictionary, _ attributes: CFDictionary) -> OSStatus {
        disabled ? errSecSuccess : SecItemUpdate(query, attributes)
    }

    @discardableResult
    static func delete(_ query: CFDictionary) -> OSStatus {
        disabled ? errSecSuccess : SecItemDelete(query)
    }
}
