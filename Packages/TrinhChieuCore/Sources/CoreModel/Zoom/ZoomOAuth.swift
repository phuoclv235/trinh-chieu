import Foundation

/// Đăng nhập tài khoản Zoom cho Cầu nối (TZ.17): OAuth cấp người dùng, mã PKCE, Zoom trả về trang https
/// ``registeredRedirect``, trang đó chuyển về cổng cố định trên máy này; rồi lấy mã ZAK trước mỗi lần
/// vào phòng. Có ZAK, Cầu nối vào phòng như người trong tài khoản: đi thẳng qua phòng chờ khi phòng cho "người trong
/// tài khoản" vào thẳng, và được tự duyệt quyền ghi cục bộ khi phòng tự duyệt cho người trong tài khoản.
///
/// Phần này chỉ dựng địa chỉ, thân yêu cầu và đọc câu trả lời (chạy và test được trên Linux). Băm SHA-256 của mã PKCE,
/// mạng, máy chủ vòng lặp và Keychain ở phía ứng dụng (`ZoomAccount`). Không bao giờ ghi mã truy cập, mã làm mới hay
/// ZAK ra nhật ký.
public enum ZoomOAuth {
    public static let authorizeEndpoint = URL(string: "https://zoom.us/oauth/authorize")!
    public static let tokenEndpoint = URL(string: "https://zoom.us/oauth/token")!
    /// `GET /v2/users/me/zak` (quyền `user:read:zak`). Đường cũ `/users/me/token?type=zak` đòi quyền đọc người dùng
    /// rộng hơn nên bản 0.9.11 bị báo thiếu quyền dù đã thêm `user:read:zak`. ZAK sống khoảng 5 phút kể từ lúc nhận.
    public static let zakEndpoint = URL(string: "https://api.zoom.us/v2/users/me/zak")!
    public static let profileEndpoint = URL(string: "https://api.zoom.us/v2/users/me")!
    public static let callbackPath = "/zoom/callback"
    /// Cổng cố định của máy chủ vòng lặp. Zoom so địa chỉ trả về nguyên văn, kể cả cổng (bản 0.9.8 dùng cổng ngẫu
    /// nhiên nên Zoom báo "Invalid redirect" 4700), nên cổng phải cố định và đăng ký đúng trên Marketplace.
    public static let callbackPort: UInt16 = 47823
    /// Địa chỉ trả về đăng ký trên Zoom Marketplace (Redirect URL và Allow List), chép nguyên văn. Zoom không nhận địa
    /// chỉ `http://127.0.0.1` (0.9.10 vẫn bị "Invalid redirect URL"), nên Zoom trả mã về trang https tĩnh của dự án
    /// (`docs/zoom/callback.html`, GitHub Pages), trang đó chuyển ngay sang ``loopbackRedirect`` trên chính máy này.
    public static let registeredRedirect = "https://phuoclv235.github.io/trinh-chieu/zoom/callback.html"
    /// Nơi máy chủ vòng lặp của Hệ thống nhận mã (trang trung gian chuyển tới đây, giữ nguyên phần `?code=…&state=…`).
    public static let loopbackRedirect = redirectURI(port: callbackPort)

    /// Địa chỉ trả về cho một lần đăng nhập, theo cổng máy chủ vòng lặp đang nghe.
    public static func redirectURI(port: UInt16) -> String {
        "http://127.0.0.1:\(port)\(callbackPath)"
    }

    /// Trang đăng nhập Zoom mở trong trình duyệt mặc định.
    public static func authorizeURL(clientID: String, redirectURI: String, challenge: String, state: String) -> URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "zoom.us"
        parts.path = "/oauth/authorize"
        parts.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]
        return parts.url ?? authorizeEndpoint
    }

    /// Mã PKCE (code verifier) từ 32 byte ngẫu nhiên: base64url không dấu `=`, 43 ký tự.
    public static func verifier(from bytes: [UInt8]) -> String {
        base64URL(Data(bytes))
    }

    public static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: Trình duyệt quay về

    public enum Callback: Equatable, Sendable {
        case code(String)
        /// Người dùng bấm Từ chối, hoặc Zoom báo lỗi (`error` trong địa chỉ).
        case denied(String)
        /// `state` không khớp: không phải lần đăng nhập này, bỏ qua.
        case wrongState
        /// Không phải đường dẫn trả về (ví dụ trình duyệt xin `/favicon.ico`).
        case unrelated
    }

    /// Đọc dòng đầu của yêu cầu HTTP trình duyệt gửi về máy chủ vòng lặp, ví dụ
    /// `GET /zoom/callback?code=abc&state=xyz HTTP/1.1`.
    public static func parseCallback(requestLine: String, expectedState: String) -> Callback {
        let pieces = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard pieces.count >= 2, pieces[0] == "GET" else { return .unrelated }
        guard let parts = URLComponents(string: String(pieces[1])), parts.path == callbackPath else {
            return .unrelated
        }
        let items = parts.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        guard value("state") == expectedState else { return .wrongState }
        if let error = value("error") { return .denied(error) }
        guard let code = value("code") else { return .denied("no_code") }
        return .code(code)
    }

    // MARK: Yêu cầu mã

    /// Thân `application/x-www-form-urlencoded` đổi mã lấy mã truy cập.
    public static func exchangeBody(code: String, redirectURI: String, verifier: String) -> Data {
        form([
            ("grant_type", "authorization_code"), ("code", code), ("redirect_uri", redirectURI),
            ("code_verifier", verifier),
        ])
    }

    /// Thân yêu cầu làm mới. Zoom trả mã làm mới mới mỗi lần (mã cũ hết hiệu lực): luôn cất mã mới.
    public static func refreshBody(refreshToken: String) -> Data {
        form([("grant_type", "refresh_token"), ("refresh_token", refreshToken)])
    }

    /// Đầu `Authorization: Basic …` từ Client ID và Client Secret (cùng khoá với Meeting SDK của ứng dụng General).
    public static func basicAuthorization(clientID: String, clientSecret: String) -> String {
        "Basic " + Data("\(clientID):\(clientSecret)".utf8).base64EncodedString()
    }

    static func form(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let text = pairs.map { key, value in
            let escaped = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            return "\(key)=\(escaped)"
        }
        .joined(separator: "&")
        return Data(text.utf8)
    }

    // MARK: Câu trả lời

    public struct Tokens: Equatable, Sendable {
        public var accessToken: String
        public var refreshToken: String
        public var expiresIn: TimeInterval
        public var scope: String?

        public init(accessToken: String, refreshToken: String, expiresIn: TimeInterval, scope: String? = nil) {
            self.accessToken = accessToken
            self.refreshToken = refreshToken
            self.expiresIn = expiresIn
            self.scope = scope
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        /// Mã làm mới hết hạn hoặc bị thu hồi (đổi mật khẩu, đăng xuất mọi thiết bị, gỡ ứng dụng): đăng nhập lại.
        case signInExpired
        /// Ứng dụng trên Marketplace chưa có quyền lấy ZAK (`user_zak:read` hoặc `user:read:zak`).
        case missingScope
        /// Client ID, Client Secret sai, hoặc địa chỉ trả về chưa đăng ký.
        case badApp(String)
        /// Lỗi mạng, hết hạn chờ, Zoom trả lỗi khác.
        case unavailable(String)

        /// Câu báo cho bạn, xưng "Hệ thống".
        public var message: String {
            switch self {
            case .signInExpired:
                return UIText.t("Phiên đăng nhập Zoom đã hết hạn. Bạn đăng nhập lại để Oneway Studio tự vào phòng.")
            case .missingScope:
                return UIText.t(
                    "Ứng dụng Zoom chưa được cấp quyền lấy mã vào phòng (ZAK). Thêm quyền user:read:zak trên ")
                    + UIText.t("Zoom Marketplace rồi đăng nhập lại.")
            case .badApp(let detail):
                return UIText.s(
                    "Zoom từ chối ứng dụng (%@). Kiểm Client ID, Client Secret và địa chỉ trả về ", "\(detail)")
                    + UIText.s("%@ trên Zoom Marketplace.", "\(ZoomOAuth.registeredRedirect)")
            case .unavailable:
                return UIText.t(
                    "Hệ thống chưa lấy được mã vào phòng từ Zoom. Oneway Studio vào như khách, có thể phải chờ ")
                    + UIText.t("chủ phòng cho vào.")
            }
        }
    }

    /// Đọc câu trả lời của `/oauth/token`.
    public static func parseTokens(status: Int, body: Data) -> Result<Tokens, Failure> {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        guard (200..<300).contains(status) else { return .failure(tokenFailure(status: status, json: json)) }
        guard let access = json["access_token"] as? String, !access.isEmpty,
            let refresh = json["refresh_token"] as? String, !refresh.isEmpty
        else { return .failure(.unavailable(UIText.t("thiếu mã trong câu trả lời"))) }
        let expires = (json["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        let tokens = Tokens(
            accessToken: access, refreshToken: refresh, expiresIn: expires, scope: json["scope"] as? String)
        return .success(tokens)
    }

    static func tokenFailure(status: Int, json: [String: Any]) -> Failure {
        let error = json["error"] as? String ?? ""
        let reason = json["reason"] as? String ?? json["error_description"] as? String ?? ""
        switch error {
        case "invalid_grant": return .signInExpired
        case "invalid_client", "unauthorized_client": return .badApp(error)
        case "invalid_request" where reason.localizedCaseInsensitiveContains("redirect"): return .badApp("redirect_uri")
        default: return .unavailable("HTTP \(status) \(error)")
        }
    }

    /// Đọc câu trả lời của `/v2/users/me/token?type=zak`.
    public static func parseZAK(status: Int, body: Data) -> Result<String, Failure> {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        switch status {
        case 200..<300:
            guard let token = json["token"] as? String, !token.isEmpty else {
                return .failure(.unavailable(UIText.t("thiếu ZAK trong câu trả lời")))
            }
            return .success(token)
        case 400, 401, 403:
            // 4711 hay câu có chữ "scope": thiếu quyền. 401 còn lại (124): mã truy cập hết hạn hoặc bị thu hồi.
            if isScopeError(json) { return .failure(.missingScope) }
            if status == 401 { return .failure(.signInExpired) }
            return .failure(.unavailable("HTTP \(status)"))
        default:
            return .failure(.unavailable("HTTP \(status)"))
        }
    }

    static func isScopeError(_ json: [String: Any]) -> Bool {
        let code = (json["code"] as? NSNumber)?.intValue
        let message = json["message"] as? String ?? ""
        return code == 4711 || message.localizedCaseInsensitiveContains("scope")
    }

    /// Tên và email của tài khoản đã đăng nhập (`/v2/users/me`), để hiện "Đã đăng nhập: …". Thiếu quyền đọc hồ sơ thì
    /// `nil`, không phải lỗi.
    public static func parseProfile(status: Int, body: Data) -> ZoomAccountProfile? {
        guard (200..<300).contains(status),
            let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        else { return nil }
        let first = json["first_name"] as? String ?? ""
        let last = json["last_name"] as? String ?? ""
        let display = (json["display_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let name = display ?? [first, last].filter { !$0.isEmpty }.joined(separator: " ")
        let email = json["email"] as? String ?? ""
        guard !name.isEmpty || !email.isEmpty else { return nil }
        return ZoomAccountProfile(name: name, email: email)
    }
}

/// Người đã đăng nhập Zoom trên máy này (chỉ để hiện, lưu ở cài đặt máy, không phải bí mật).
public struct ZoomAccountProfile: Codable, Equatable, Sendable {
    public var name: String
    public var email: String

    public init(name: String, email: String) {
        self.name = name
        self.email = email
    }

    /// "Tên (email)", hoặc phần nào có.
    public var label: String {
        switch (name.isEmpty, email.isEmpty) {
        case (false, false): return "\(name) (\(email))"
        case (false, true): return name
        default: return email
        }
    }
}

/// Giữ ZAK vừa lấy để các lời gọi liền nhau không gọi Zoom mỗi lần. ZAK của `/users/me/zak` sống khoảng 5 phút, nên
/// Hệ thống chỉ dùng lại trong ``reuseWindow``; lần nối lại sau đó lấy mã mới.
public struct ZoomZAKCache: Sendable {
    public static let reuseWindow: TimeInterval = 60
    private var token: String?
    private var fetchedAt: Date?

    public init() {}

    public func valid(now: Date) -> String? {
        guard let token, let fetchedAt, now.timeIntervalSince(fetchedAt) < Self.reuseWindow,
            now >= fetchedAt
        else { return nil }
        return token
    }

    public mutating func store(_ token: String, now: Date) {
        self.token = token
        fetchedAt = now
    }

    public mutating func clear() {
        token = nil
        fetchedAt = nil
    }
}
