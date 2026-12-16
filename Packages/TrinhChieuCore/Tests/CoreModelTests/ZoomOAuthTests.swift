import Foundation
import Testing

@testable import CoreModel

// TZ.17: Cầu nối đăng nhập tài khoản Zoom (OAuth PKCE, địa chỉ vòng lặp) và lấy ZAK để tự vào phòng.

@Suite("Đăng nhập Zoom cho Cầu nối (TZ.17)")
struct ZoomOAuthTests {
    @Test("Trang đăng nhập: đủ tham số PKCE, địa chỉ trả về vòng lặp theo cổng")
    func authorizeURL() throws {
        let redirect = ZoomOAuth.redirectURI(port: 52731)
        #expect(redirect == "http://127.0.0.1:52731/zoom/callback")
        let url = ZoomOAuth.authorizeURL(clientID: "abc", redirectURI: redirect, challenge: "CH", state: "ST")
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.host == "zoom.us")
        #expect(parts.path == "/oauth/authorize")
        let items = Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(items["response_type"] == "code")
        #expect(items["client_id"] == "abc")
        #expect(items["redirect_uri"] == redirect)
        #expect(items["code_challenge"] == "CH")
        #expect(items["code_challenge_method"] == "S256")
        #expect(items["state"] == "ST")
    }

    @Test("Địa chỉ trả về: https đăng ký trên Marketplace; trang trung gian chuyển về cổng cố định 47823")
    func fixedRedirect() {
        #expect(ZoomOAuth.callbackPort == 47823)
        #expect(ZoomOAuth.registeredRedirect.hasPrefix("https://"))
        #expect(ZoomOAuth.loopbackRedirect == "http://127.0.0.1:47823/zoom/callback")
    }

    @Test("Mã PKCE: base64url, không dấu =, 43 ký tự từ 32 byte")
    func verifier() {
        let bytes = [UInt8](repeating: 0xFB, count: 32)
        let text = ZoomOAuth.verifier(from: bytes)
        #expect(text.count == 43)
        #expect(!text.contains("="))
        #expect(!text.contains("+"))
        #expect(!text.contains("/"))
    }

    @Test("Trình duyệt quay về: lấy mã, từ chối, sai state, đường dẫn lạ")
    func callback() {
        let ok = ZoomOAuth.parseCallback(
            requestLine: "GET /zoom/callback?code=c0de&state=s1 HTTP/1.1", expectedState: "s1")
        #expect(ok == .code("c0de"))
        let denied = ZoomOAuth.parseCallback(
            requestLine: "GET /zoom/callback?error=access_denied&state=s1 HTTP/1.1", expectedState: "s1")
        #expect(denied == .denied("access_denied"))
        let wrong = ZoomOAuth.parseCallback(
            requestLine: "GET /zoom/callback?code=c0de&state=khac HTTP/1.1", expectedState: "s1")
        #expect(wrong == .wrongState)
        #expect(ZoomOAuth.parseCallback(requestLine: "GET /favicon.ico HTTP/1.1", expectedState: "s1") == .unrelated)
        #expect(ZoomOAuth.parseCallback(requestLine: "POST /zoom/callback HTTP/1.1", expectedState: "s1") == .unrelated)
        #expect(ZoomOAuth.parseCallback(requestLine: "rác", expectedState: "s1") == .unrelated)
        let noCode = ZoomOAuth.parseCallback(requestLine: "GET /zoom/callback?state=s1 HTTP/1.1", expectedState: "s1")
        #expect(noCode == .denied("no_code"))
    }

    @Test("Thân yêu cầu: mã hoá phần trăm, đúng loại cấp")
    func bodies() {
        let exchange = String(
            decoding: ZoomOAuth.exchangeBody(
                code: "a/b+c", redirectURI: "http://127.0.0.1:1/zoom/callback", verifier: "v_1"),
            as: UTF8.self)
        #expect(exchange.hasPrefix("grant_type=authorization_code&code=a%2Fb%2Bc&"))
        #expect(exchange.contains("redirect_uri=http%3A%2F%2F127.0.0.1%3A1%2Fzoom%2Fcallback"))
        #expect(exchange.hasSuffix("code_verifier=v_1"))
        let refresh = String(decoding: ZoomOAuth.refreshBody(refreshToken: "r=1"), as: UTF8.self)
        #expect(refresh == "grant_type=refresh_token&refresh_token=r%3D1")
        #expect(ZoomOAuth.basicAuthorization(clientID: "id", clientSecret: "se") == "Basic aWQ6c2U=")
    }

    @Test("Mã truy cập: đọc đủ; invalid_grant là hết phiên; invalid_client là sai ứng dụng; rác không làm sập")
    func tokens() {
        let body = Data(#"{"access_token":"A","refresh_token":"R","expires_in":3599,"scope":"user:read:zak"}"#.utf8)
        #expect(
            ZoomOAuth.parseTokens(status: 200, body: body)
                == .success(.init(accessToken: "A", refreshToken: "R", expiresIn: 3599, scope: "user:read:zak")))
        let expired = Data(#"{"reason":"Invalid Token!","error":"invalid_grant"}"#.utf8)
        #expect(ZoomOAuth.parseTokens(status: 400, body: expired) == .failure(.signInExpired))
        let client = Data(#"{"error":"invalid_client"}"#.utf8)
        #expect(ZoomOAuth.parseTokens(status: 401, body: client) == .failure(.badApp("invalid_client")))
        let redirect = Data(#"{"error":"invalid_request","reason":"Invalid redirect uri"}"#.utf8)
        #expect(ZoomOAuth.parseTokens(status: 400, body: redirect) == .failure(.badApp("redirect_uri")))
        guard case .failure(.unavailable) = ZoomOAuth.parseTokens(status: 200, body: Data("<html>".utf8)) else {
            Issue.record("Câu trả lời rác phải thành lỗi nhẹ")
            return
        }
        guard case .failure(.unavailable) = ZoomOAuth.parseTokens(status: 502, body: Data()) else {
            Issue.record("HTTP 502 phải thành lỗi nhẹ")
            return
        }
    }

    @Test("ZAK: đọc mã; thiếu quyền; mã truy cập hết hạn; lỗi khác nhẹ")
    func zak() {
        #expect(ZoomOAuth.parseZAK(status: 200, body: Data(#"{"token":"Z"}"#.utf8)) == .success("Z"))
        let scope = Data(
            #"{"code":4711,"message":"Invalid access token, does not contain scopes:[user:read:zak]."}"#.utf8)
        #expect(ZoomOAuth.parseZAK(status: 400, body: scope) == .failure(.missingScope))
        #expect(ZoomOAuth.parseZAK(status: 401, body: scope) == .failure(.missingScope))
        #expect(ZoomOAuth.parseZAK(status: 403, body: scope) == .failure(.missingScope))
        let expired = Data(#"{"code":124,"message":"Access token is expired."}"#.utf8)
        #expect(ZoomOAuth.parseZAK(status: 401, body: expired) == .failure(.signInExpired))
        guard case .failure(.unavailable) = ZoomOAuth.parseZAK(status: 200, body: Data("{}".utf8)) else {
            Issue.record("Thiếu token phải thành lỗi nhẹ")
            return
        }
    }

    @Test("Hồ sơ: tên hiển thị, hoặc họ tên; email; thiếu quyền thì nil")
    func profile() {
        let body = Data(#"{"first_name":"Oneway","last_name":"Studio","email":"a@b.c"}"#.utf8)
        let profile = ZoomOAuth.parseProfile(status: 200, body: body)
        #expect(profile == ZoomAccountProfile(name: "Oneway Studio", email: "a@b.c"))
        #expect(profile?.label == "Oneway Studio (a@b.c)")
        let display = Data(#"{"display_name":"Hội Thánh","email":""}"#.utf8)
        #expect(ZoomOAuth.parseProfile(status: 200, body: display)?.label == "Hội Thánh")
        #expect(ZoomOAuth.parseProfile(status: 401, body: body) == nil)
        #expect(ZoomOAuth.parseProfile(status: 200, body: Data("{}".utf8)) == nil)
    }

    @Test("Đệm ZAK: dùng lại trong 60 giây (ZAK sống khoảng 5 phút), quá hạn hoặc đồng hồ lùi thì lấy mới")
    func cache() {
        var cache = ZoomZAKCache()
        let start = Date(timeIntervalSince1970: 1_000_000)
        #expect(cache.valid(now: start) == nil)
        cache.store("Z", now: start)
        #expect(cache.valid(now: start.addingTimeInterval(30)) == "Z")
        #expect(cache.valid(now: start.addingTimeInterval(61)) == nil)
        #expect(ZoomOAuth.zakEndpoint.path == "/v2/users/me/zak")
        #expect(cache.valid(now: start.addingTimeInterval(-5)) == nil)
        cache.clear()
        #expect(cache.valid(now: start) == nil)
    }

    @Test("Câu báo lỗi xưng Hệ thống, không lộ mã")
    func messages() {
        for failure in [
            ZoomOAuth.Failure.signInExpired, .missingScope, .badApp("invalid_client"), .unavailable("HTTP 500"),
        ] {
            #expect(!failure.message.isEmpty)
            #expect(!failure.message.contains("HTTP 500"))
        }
    }
}
