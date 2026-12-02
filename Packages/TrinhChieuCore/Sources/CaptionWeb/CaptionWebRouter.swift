import CoreModel
import Foundation

/// Trả lời của máy chủ phụ đề.
public enum WebResponse: Sendable, Hashable {
    /// Trả trọn một lần rồi đóng kết nối.
    case full(status: Int, headers: [String: String], body: Data)
    /// Mở luồng `text/event-stream`: tầng mạng gọi `CaptionBroadcastHub.subscribe` với các tham số này; hub báo đầy
    /// thì gửi `CaptionWebRouter.busy` thay thế.
    case eventStream(headers: [String: String], language: WebLanguage, lastEventID: Int?)

    public var status: Int {
        switch self {
        case .full(let status, _, _): status
        case .eventStream: 200
        }
    }

    public var headers: [String: String] {
        switch self {
        case .full(_, let headers, _): headers
        case .eventStream(let headers, _, _): headers
        }
    }
}

/// Bảng đường cố định của trang phụ đề (TP.7 mục 2.2). Chỉ đọc: chỉ nhận `GET`, `HEAD`; không đọc tệp theo đường dẫn
/// người dùng gửi; mọi trả lời mang tiêu đề an toàn.
public struct CaptionWebRouter: Sendable {
    let hub: CaptionBroadcastHub
    let assets: PhoneAssets

    public init(hub: CaptionBroadcastHub, assets: PhoneAssets = .bundled) {
        self.hub = hub
        self.assets = assets
    }

    /// Tiêu đề có trên mọi trả lời.
    public static let securityHeaders: [String: String] = [
        "Content-Security-Policy": "default-src 'self'",
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
    ]

    public func respond(to request: HTTPRequest) async -> WebResponse {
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
        case .eventStream(let headers, _, _):
            // HEAD không mở luồng: chỉ trả tiêu đề, không giữ chỗ người xem.
            return .full(status: 200, headers: headers, body: Data())
        }
    }

    private func route(_ request: HTTPRequest) async -> WebResponse {
        switch request.path {
        case "/":
            return asset(assets.index, type: "text/html; charset=utf-8", request: request)
        case "/app.js":
            return asset(assets.script, type: "text/javascript; charset=utf-8", request: request)
        case "/app.css":
            return asset(assets.style, type: "text/css; charset=utf-8", request: request)
        case "/healthz":
            return Self.text(200, "ok")
        case "/state":
            guard let language = Self.language(request) else {
                return Self.text(400, "Tham số lang chỉ nhận vi, en, src.")
            }
            let snapshot = await hub.snapshot(language)
            var headers = Self.securityHeaders
            headers["Content-Type"] = "application/json; charset=utf-8"
            headers["Cache-Control"] = "no-store"
            return .full(status: 200, headers: headers, body: Data(WebJSON.encode(snapshot).utf8))
        case "/events":
            guard let language = Self.language(request) else {
                return Self.text(400, "Tham số lang chỉ nhận vi, en, src.")
            }
            var headers = Self.securityHeaders
            headers["Content-Type"] = "text/event-stream; charset=utf-8"
            headers["Cache-Control"] = "no-store"
            headers["X-Accel-Buffering"] = "no"
            let lastEventID = request.headers["last-event-id"].flatMap { Int($0) }
            return .eventStream(headers: headers, language: language, lastEventID: lastEventID)
        default:
            return Self.text(404, "Không có trang này.")
        }
    }

    /// Trả lời khi đã đủ người xem.
    public static var busy: WebResponse {
        var headers = securityHeaders
        headers["Retry-After"] = "60"
        return text(503, "Đang đông, thử lại sau ít phút.", headers: headers)
    }

    /// Trả lời cho yêu cầu bộ đọc từ chối (400, 431, 505).
    public static func rejected(_ status: Int) -> WebResponse {
        text(status, "Yêu cầu không hợp lệ.")
    }

    static func language(_ request: HTTPRequest) -> WebLanguage? {
        WebLanguage(rawValue: request.query["lang"] ?? "vi")
    }

    static func text(_ status: Int, _ body: String, headers: [String: String] = securityHeaders) -> WebResponse {
        var headers = headers
        headers["Content-Type"] = "text/plain; charset=utf-8"
        headers["Cache-Control"] = "no-store"
        return .full(status: status, headers: headers, body: Data(body.utf8))
    }

    private func asset(_ asset: PhoneAssets.Asset?, type: String, request: HTTPRequest) -> WebResponse {
        guard let asset else {
            return Self.text(503, "Trang phụ đề chưa sẵn sàng.")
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

    /// Dòng trạng thái và tiêu đề HTTP/1.1 để tầng mạng ghi ra (không gồm thân).
    public static func head(status: Int, headers: [String: String], contentLength: Int?) -> Data {
        var lines = ["HTTP/1.1 \(status) \(reason(status))"]
        var all = headers
        if let contentLength {
            all["Content-Length"] = all["Content-Length"] ?? String(contentLength)
        }
        all["Connection"] = contentLength == nil ? "keep-alive" : "close"
        for key in all.keys.sorted() {
            lines.append("\(key): \(all[key] ?? "")")
        }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    static func reason(_ status: Int) -> String {
        switch status {
        case 200: "OK"
        case 304: "Not Modified"
        case 400: "Bad Request"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 431: "Request Header Fields Too Large"
        case 503: "Service Unavailable"
        case 505: "HTTP Version Not Supported"
        default: "Status"
        }
    }
}

/// Ba tệp của trang điện thoại, đọc một lần từ tài nguyên của gói.
public struct PhoneAssets: Sendable {
    public struct Asset: Sendable, Hashable {
        public var data: Data
        public var etag: String

        public init(_ data: Data) {
            self.data = data
            let text = String(decoding: data, as: UTF8.self)
            etag = "\"" + UUID(hashing: text).uuidString.prefix(16).lowercased() + "\""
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

    /// Đọc từ `Resources/phone`. Thiếu tệp thì đường tương ứng trả 503, không làm sập máy chủ.
    public static let bundled: PhoneAssets = {
        func load(_ name: String, _ ext: String) -> Asset? {
            let url =
                Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "phone")
                ?? Bundle.module.url(forResource: name, withExtension: ext)
            guard let url, let data = try? Data(contentsOf: url) else {
                return nil
            }
            return Asset(data)
        }
        return PhoneAssets(index: load("index", "html"), script: load("app", "js"), style: load("app", "css"))
    }()
}
