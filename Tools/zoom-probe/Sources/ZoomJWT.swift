import CryptoKit
import Foundation

/// Mã JWT (HS256) cho Meeting SDK, ký tại chỗ bằng CryptoKit (kế hoạch TZ.5 mục 5.3).
/// Không in khoá hay mã ra nhật ký.
enum ZoomJWT {
    /// - Parameters:
    ///   - meetingNumber: số phòng (`mn`). Để trống thì mã dùng cho mọi phòng.
    ///   - lifetime: hạn của mã, tối đa 48 giờ theo Zoom; mặc định 2 giờ.
    static func make(
        clientID: String, clientSecret: String, meetingNumber: String?, now: Date = Date(),
        lifetime: TimeInterval = 2 * 3600
    ) -> String {
        let iat = Int(now.timeIntervalSince1970) - 30  // lùi 30 giây phòng lệch đồng hồ
        let exp = iat + Int(lifetime)
        var payload: [String: Any] = [
            "appKey": clientID, "sdkKey": clientID, "role": 0, "iat": iat, "exp": exp, "tokenExp": exp,
        ]
        if let meetingNumber, !meetingNumber.isEmpty { payload["mn"] = meetingNumber }
        let header = #"{"alg":"HS256","typ":"JWT"}"#
        let body = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data()
        let signingInput = base64URL(Data(header.utf8)) + "." + base64URL(body)
        let mac = HMAC<SHA256>.authenticationCode(
            for: Data(signingInput.utf8), using: SymmetricKey(data: Data(clientSecret.utf8)))
        return signingInput + "." + base64URL(Data(mac))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
