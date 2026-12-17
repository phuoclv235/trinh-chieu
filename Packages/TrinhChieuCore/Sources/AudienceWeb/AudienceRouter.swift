import Foundation
import LocalWeb

/// Trả lời của trang hội chúng.
public enum AudienceResponse: Sendable, Hashable {
    /// Trả trọn một lần rồi đóng kết nối.
    case full(status: Int, headers: [String: String], body: Data)
    /// Mở luồng `text/event-stream`: tầng mạng gọi ``AudienceHub/subscribe(lastEventID:)``; hub báo đầy thì gửi
    /// ``AudienceRouter/busy`` thay thế.
    case eventStream(headers: [String: String], lastEventID: Int?)

    public var status: Int {
        switch self {
        case .full(let status, _, _): status
        case .eventStream: 200
        }
    }

    public var headers: [String: String] {
        switch self {
        case .full(_, let headers, _): headers
        case .eventStream(let headers, _): headers
        }
    }

    public var body: Data {
        switch self {
        case .full(_, _, let body): body
        case .eventStream: Data()
        }
    }
}

/// Bảng đường cố định dưới `/live/` (TI.1 mục 3.2). Nhận `GET`, `HEAD`; riêng `/live/messages` nhận `POST` (PR 2).
/// Không đọc tệp theo đường dẫn người dùng gửi; mọi trả lời mang tiêu đề an toàn. Không phụ thuộc ghép thiết bị (trang công khai trong mạng nội
/// bộ); lọc máy ngoài mạng nội bộ và kiểm `Host` do tầng nối làm (PR 3).
public struct AudienceRouter: Sendable {
    public static let prefix = "/live/"

    public static let messagesPath = "/live/messages"
    /// Trần thân `POST /live/messages`; tầng nối dùng `HTTPRequestParser(maxBody:)` với số này.
    public static let messageBodyLimit = 4_096

    let hub: AudienceHub
    let inbox: AudienceInbox?
    let assets: AudienceAssets
    let settings: @Sendable () -> AudienceSettings

    public init(
        hub: AudienceHub, inbox: AudienceInbox? = nil, assets: AudienceAssets = .bundled,
        settings: @escaping @Sendable () -> AudienceSettings
    ) {
        self.hub = hub
        self.inbox = inbox
        self.assets = assets
        self.settings = settings
    }

    /// Tiêu đề có trên mọi trả lời: chỉ tải từ chính máy chủ, cấm nhúng khung.
    public static let securityHeaders: [String: String] = [
        "Content-Security-Policy": "default-src 'self'; frame-ancestors 'none'",
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
        "X-Frame-Options": "DENY",
    ]

    /// Đường này thuộc trang hội chúng.
    public static func handles(_ path: String) -> Bool {
        path == "/live" || path.hasPrefix(prefix)
    }

    /// `peerAddress` dùng cho lời nhắn (PR 2); PR 1 không đọc.
    public func respond(to request: HTTPRequest, peerAddress: String) async -> AudienceResponse {
        let current = settings()
        guard current.enabled else {
            return Self.text(404, "Không có trang này.")
        }
        if request.path == Self.messagesPath {
            guard request.method == "POST" else {
                var headers = Self.securityHeaders
                headers["Allow"] = "POST"
                return Self.text(405, "Chỉ nhận POST.", headers: headers)
            }
            return await submit(request, peerAddress: peerAddress, settings: current)
        }
        guard request.method == "GET" || request.method == "HEAD" else {
            var headers = Self.securityHeaders
            headers["Allow"] = "GET, HEAD"
            return Self.text(405, "Chỉ nhận GET và HEAD.", headers: headers)
        }
        let response = await route(request)
        guard request.method == "HEAD" else {
            return response
        }
        switch response {
        case .full(let status, var headers, let body):
            headers["Content-Length"] = String(body.count)
            return .full(status: status, headers: headers, body: Data())
        case .eventStream(let headers, _):
            // HEAD không mở luồng: chỉ trả tiêu đề, không giữ chỗ người xem.
            return .full(status: 200, headers: headers, body: Data())
        }
    }

    private func route(_ request: HTTPRequest) async -> AudienceResponse {
        switch request.path {
        case "/live":
            var headers = Self.securityHeaders
            headers["Location"] = Self.prefix
            return Self.text(301, "Trang ở \(Self.prefix)", headers: headers)
        case "/live/":
            return asset(assets.index, type: "text/html; charset=utf-8", request: request)
        case "/live/app.js":
            return asset(assets.script, type: "text/javascript; charset=utf-8", request: request)
        case "/live/app.css":
            return asset(assets.style, type: "text/css; charset=utf-8", request: request)
        case "/live/state":
            let state = await hub.current
            var headers = Self.securityHeaders
            headers["Content-Type"] = "application/json; charset=utf-8"
            headers["Cache-Control"] = "no-cache"
            let etag = Self.etag(state)
            headers["ETag"] = etag
            if request.headers["if-none-match"] == etag {
                return .full(status: 304, headers: headers, body: Data())
            }
            return .full(status: 200, headers: headers, body: Data(state.json.utf8))
        case "/live/events":
            var headers = Self.securityHeaders
            headers["Content-Type"] = "text/event-stream; charset=utf-8"
            headers["Cache-Control"] = "no-store"
            headers["X-Accel-Buffering"] = "no"
            let lastEventID = request.headers["last-event-id"].flatMap { Int($0) }
            return .eventStream(headers: headers, lastEventID: lastEventID)
        default:
            return Self.text(404, "Không có trang này.")
        }
    }

    /// Thân của `POST /live/messages`.
    struct MessageBody: Decodable {
        var kind: String
        var text: String
        var name: String?
        var code: String?
    }

    private func submit(_ request: HTTPRequest, peerAddress: String, settings: AudienceSettings) async
        -> AudienceResponse
    {
        guard request.body.count <= Self.messageBodyLimit else {
            return Self.json(413, ["error": "Lời nhắn quá dài."])
        }
        guard Self.isSameOrigin(request.headers["origin"], host: request.headers["host"]) else {
            return Self.json(403, ["error": "Trang gửi không hợp lệ."])
        }
        guard request.headers["content-type"]?.lowercased().hasPrefix("application/json") == true,
            let body = try? JSONDecoder().decode(MessageBody.self, from: Data(request.body))
        else {
            return Self.json(400, ["error": "Yêu cầu không hợp lệ."])
        }
        guard settings.messagesEnabled, let inbox else {
            return Self.json(403, ["error": "Hiện chưa nhận lời nhắn."])
        }
        let result = await inbox.submit(
            kind: body.kind, text: body.text, name: body.name, code: body.code, peerAddress: peerAddress)
        switch result {
        case .accepted:
            return Self.json(202, ["status": "accepted"])
        case .closed:
            return Self.json(403, ["error": "Hiện chưa nhận lời nhắn."])
        case .tooSoon(let seconds):
            var headers = Self.securityHeaders
            headers["Retry-After"] = String(seconds)
            return Self.json(429, ["error": "Bạn gửi hơi nhanh, thử lại sau ít phút."], headers: headers)
        case .tooMany:
            return Self.json(429, ["error": "Bạn đã gửi đủ số lời nhắn của buổi này."])
        case .full:
            var headers = Self.securityHeaders
            headers["Retry-After"] = "60"
            return Self.json(503, ["error": "Hộp lời nhắn đang đầy, bạn thử lại sau."], headers: headers)
        case .invalid(let field):
            return Self.json(400, ["error": "Yêu cầu không hợp lệ.", "field": field])
        }
    }

    /// `Origin` phải là chính máy chủ (`http://` + `Host`), như `PeerPolicy.isAllowedOrigin` của remote web.
    static func isSameOrigin(_ origin: String?, host: String?) -> Bool {
        guard let origin, let host, !host.isEmpty else {
            return false
        }
        return origin.lowercased() == "http://" + host.lowercased()
    }

    static func json(
        _ status: Int, _ payload: [String: String], headers: [String: String] = securityHeaders
    ) -> AudienceResponse {
        var headers = headers
        headers["Content-Type"] = "application/json; charset=utf-8"
        headers["Cache-Control"] = "no-store"
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let body = (try? encoder.encode(payload)) ?? Data("{}".utf8)
        return .full(status: status, headers: headers, body: body)
    }

    /// `ETag` của `/live/state` theo `revision`.
    public static func etag(_ state: AudienceState) -> String {
        "\"r\(state.revision)\""
    }

    /// Trả lời khi đã đủ người xem: trang chuyển sang hỏi `/live/state` định kỳ.
    public static var busy: AudienceResponse {
        var headers = securityHeaders
        headers["Retry-After"] = "5"
        return text(503, "Đang đông, trang tự cập nhật chậm hơn.", headers: headers)
    }

    /// Trả lời cho yêu cầu bộ đọc từ chối (400, 413, 431, 505).
    public static func rejected(_ status: Int) -> AudienceResponse {
        text(status, "Yêu cầu không hợp lệ.")
    }

    static func text(_ status: Int, _ body: String, headers: [String: String] = securityHeaders) -> AudienceResponse {
        var headers = headers
        headers["Content-Type"] = "text/plain; charset=utf-8"
        headers["Cache-Control"] = "no-store"
        return .full(status: status, headers: headers, body: Data(body.utf8))
    }

    private func asset(_ asset: AudienceAssets.Asset?, type: String, request: HTTPRequest) -> AudienceResponse {
        guard let asset else {
            return Self.text(503, "Trang hội chúng chưa sẵn sàng.")
        }
        var headers = Self.securityHeaders
        headers["Content-Type"] = type
        headers["ETag"] = asset.etag
        headers["Cache-Control"] = "no-cache"
        if request.headers["if-none-match"] == asset.etag {
            return .full(status: 304, headers: headers, body: Data())
        }
        return .full(status: 200, headers: headers, body: asset.data)
    }
}

/// Ba tệp của trang hội chúng, đọc một lần từ tài nguyên của gói.
public struct AudienceAssets: Sendable {
    public struct Asset: Sendable, Hashable {
        public var data: Data
        public var etag: String

        public init(_ data: Data) {
            self.data = data
            // FNV-1a 64 bit: ổn định giữa các lần chạy, đủ để trình duyệt biết tệp đổi.
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in data {
                hash ^= UInt64(byte)
                hash = hash &* 0x100_0000_01b3
            }
            etag = "\"" + String(hash, radix: 16) + "\""
        }
    }

    public var index: Asset?
    public var script: Asset?
    public var style: Asset?

    public init(index: Asset?, script: Asset?, style: Asset?) {
        self.index = index
        self.script = script
        self.style = style
    }

    /// Đọc từ `Resources/audience`. Thiếu tệp thì đường tương ứng trả 503, không làm sập máy chủ.
    public static let bundled: AudienceAssets = {
        func load(_ name: String, _ ext: String) -> Asset? {
            let url =
                Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "audience")
                ?? Bundle.module.url(forResource: name, withExtension: ext)
            guard let url, let data = try? Data(contentsOf: url) else {
                return nil
            }
            return Asset(data)
        }
        return AudienceAssets(index: load("index", "html"), script: load("app", "js"), style: load("app", "css"))
    }()
}
