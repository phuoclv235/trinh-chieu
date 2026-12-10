import CryptoKit
import Foundation

/// Mã JWT (HS256) cho Zoom Meeting SDK, ký tại chỗ bằng Client ID và Client Secret (TZ.5 mục 5.3). Hạn 2 giờ, tạo mỗi
/// lần vào phòng. Không ghi mã ra nhật ký.
enum ZoomJWT {
    static let lifetime: TimeInterval = 2 * 3600
    /// Lùi 30 giây phòng đồng hồ máy lệch so với Zoom.
    static let clockSkew: TimeInterval = 30

    /// Tên khoá trong Keychain (dịch vụ của ``KeychainSecrets``; bản thử TZ.5 lưu ở `trinhchieu-probe`).
    static let clientIDKey = "zoom-client-id"
    static let clientSecretKey = "zoom-client-secret"

    static func make(clientID: String, clientSecret: String, now: Date = Date()) -> String {
        let iat = Int(now.timeIntervalSince1970 - clockSkew)
        let exp = iat + Int(lifetime)
        // Thứ tự khoá cố định để mã tất định (dễ kiểm).
        let payload =
            "{\"appKey\":\(quoted(clientID)),\"exp\":\(exp),\"iat\":\(iat),\"role\":0,\"sdkKey\":\(quoted(clientID)),\"tokenExp\":\(exp)}"
        let header = "{\"alg\":\"HS256\",\"typ\":\"JWT\"}"
        let input = base64URL(Data(header.utf8)) + "." + base64URL(Data(payload.utf8))
        let mac = HMAC<SHA256>.authenticationCode(
            for: Data(input.utf8), using: SymmetricKey(data: Data(clientSecret.utf8)))
        return input + "." + base64URL(Data(mac))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func quoted(_ text: String) -> String {
        let data = (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}
