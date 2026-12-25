import CoreModel
import Foundation
import LocalWeb

/// Trả lời của bảng đường remote.
public enum RemoteResponse: Sendable, Hashable {
    /// Trả trọn một lần rồi đóng kết nối.
    case full(status: Int, headers: [String: String], body: Data)
    /// Mở luồng `text/event-stream`: tầng mạng đọc `RemoteHub.messages(subscription)` và gọi `unsubscribe` khi đóng.
    case eventStream(headers: [String: String], subscription: RemoteHub.Subscription)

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
        if case .full(_, _, let body) = self {
            return body
        }
        return Data()
    }
}

/// Bên gọi của một yêu cầu, do tầng mạng điền.
public struct RemotePeer: Sendable, Hashable {
    /// Địa chỉ máy gọi.
    public var address: String
    /// Các địa chỉ của chính máy (để kiểm `Host`).
    public var localAddresses: [String]
    /// Tên máy trong mạng (`<tên>.local`), nếu có.
    public var hostName: String?
    /// Mạng nội bộ hay dải VPN (TM.14). ``RemoteConnection`` luôn tính lại từ địa chỉ và cài đặt; mặc định như khi
    /// chưa bật "Cho nối từ xa qua VPN".
    public var origin: PeerOrigin

    public init(address: String, localAddresses: [String], hostName: String? = nil) {
        self.address = address
        self.localAddresses = localAddresses
        self.hostName = hostName
        origin = PeerPolicy.origin(address, access: .off)
    }
}

/// Ba tệp của trang remote (`Resources/remote`, X4). Thiếu thì trang trả `503`.
public struct RemoteAssets: Sendable, Hashable {
    public var index: Data?
    public var script: Data?
    public var style: Data?

    public init(index: Data?, script: Data?, style: Data?) {
        self.index = index
        self.script = script
        self.style = style
    }

    public static let missing = RemoteAssets(index: nil, script: nil, style: nil)

    /// Đọc từ `Resources/remote` (X4). Thiếu tệp thì đường tương ứng trả 503, không làm sập máy chủ.
    public static let bundled: RemoteAssets = {
        func load(_ name: String, _ ext: String) -> Data? {
            let url =
                Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "remote")
                ?? Bundle.module.url(forResource: name, withExtension: ext)
            guard let url else {
                return nil
            }
            return try? Data(contentsOf: url)
        }
        return RemoteAssets(index: load("index", "html"), script: load("app", "js"), style: load("app", "css"))
    }()

    /// Trang theo ngôn ngữ giao diện của Hệ thống (TQ.1): `"en"` đặt `<html lang="en">`, `app.js` đọc thẻ này để đổi
    /// chữ của trang sang tiếng Anh. Mã khác giữ trang tiếng Việt như cũ.
    public func localized(_ language: String) -> RemoteAssets {
        guard language == "en", let index, let html = String(data: index, encoding: .utf8) else {
            return self
        }
        var copy = self
        copy.index = Data(html.replacingOccurrences(of: "<html lang=\"vi\">", with: "<html lang=\"en\">").utf8)
        return copy
    }
}

/// Bảng đường của remote web (giai đoạn 5, mục 2.2), phần không đụng mạng. Hợp đồng: `docs/giao-thuc-remote-web.md`.
///
/// Thứ tự kiểm: máy gọi trong mạng nội bộ (`403`), `Host` của chính máy (`421`), `Origin` trùng `Host` với `POST`
/// (`403`), rồi tới đường. Mọi trả lời mang tiêu đề an toàn và `Cache-Control: no-store`. Không ném lỗi: thân rác,
/// hành động lạ trả mã lỗi.
public actor ControlWebRouter {
    /// Chạy một hành động đã qua kiểm quyền; ứng dụng chuyển sang luồng chính (cùng đường với phím bấm).
    public typealias Performer = @Sendable (ControlAction, RemoteDevice) async -> RemoteActionResult

    /// Lệnh đang chờ chạy tối đa (hộp thư sang luồng chính); đầy thì `429`.
    public static let maxInFlight = 32

    public let registry: PairingRegistry
    public let hub: RemoteHub
    private let assets: RemoteAssets
    private let perform: Performer
    private let now: @Sendable () -> Date
    private var ledger = RemoteCommandLedger()
    private var inFlight = 0
    /// Danh sách thiết bị đã ghép chưa nạp được (Keychain quá hạn, macOS đang hỏi quyền; D10 dò lỗi 25/12): mã lạ nhận
    /// `503` chờ thay vì `401`, để điện thoại đã ghép không tự quên mã.
    public private(set) var credentialsPending = false
    /// Lần gọi `/api/v1/do` gần nhất theo thiết bị: chống dội và trần tốc độ (N11.2b).
    private var apiCalls: [String: [(action: ControlAction, at: Date)]] = [:]

    /// Cùng hành động từ cùng thiết bị trong chừng này giây thì bỏ lần sau (nút Stream Deck dội).
    public static let apiDebounce: TimeInterval = 0.15
    /// Lần gọi `/api/v1/do` tối đa mỗi giây mỗi thiết bị.
    public static let apiRatePerSecond = 30
    /// Đường cho Bộ điều khiển (Companion, kịch bản; N11.2b).
    public static let apiPrefix = "/api/v1/"

    public init(
        registry: PairingRegistry, hub: RemoteHub, assets: RemoteAssets = .bundled,
        now: @escaping @Sendable () -> Date = { Date() }, perform: @escaping Performer
    ) {
        self.registry = registry
        self.hub = hub
        self.assets = assets
        self.now = now
        self.perform = perform
    }

    /// Tiêu đề có trên mọi trả lời.
    public static let securityHeaders: [String: String] = [
        "Content-Security-Policy": "default-src 'self'",
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
        "Cache-Control": "no-store",
    ]

    /// Đường của remote bắt đầu bằng tiền tố này; phần còn lại thuộc trang phụ đề.
    public static let prefix = "/remote/"

    public static func handles(_ path: String) -> Bool {
        path == "/remote" || path.hasPrefix(prefix) || path.hasPrefix(apiPrefix)
    }

    public func respond(to request: HTTPRequest, from peer: RemotePeer) async -> RemoteResponse {
        // Máy ở dải VPN không bao giờ tới remote web, kể cả khi địa chỉ thuộc RFC1918 (TM.14).
        guard peer.origin == .local, PeerPolicy.isLocal(peer.address) else {
            return Self.json(403, ["error": "not-local"])
        }
        guard
            PeerPolicy.isAllowedHost(
                request.headers["host"], localAddresses: peer.localAddresses, hostName: peer.hostName)
        else {
            return Self.json(421, ["error": "host"])
        }
        // Bộ điều khiển (Companion, curl) không gửi `Origin`; trình duyệt luôn gửi khi POST khác nguồn, nên với
        // `/api/v1/` chỉ kiểm khi có. Mã thiết bị vẫn bắt buộc.
        let isAPI = request.path.hasPrefix(Self.apiPrefix)
        if request.method == "POST", !(isAPI && request.headers["origin"] == nil),
            !PeerPolicy.isAllowedOrigin(request.headers["origin"], host: request.headers["host"])
        {
            return Self.json(403, ["error": "origin"])
        }
        switch (request.method, request.path) {
        case ("GET", "/remote"):
            var headers = Self.securityHeaders
            headers["Location"] = Self.prefix
            return .full(status: 301, headers: headers, body: Data())
        case ("GET", "/remote/"):
            return asset(assets.index, type: "text/html; charset=utf-8")
        case ("GET", "/remote/app.js"):
            return asset(assets.script, type: "text/javascript; charset=utf-8")
        case ("GET", "/remote/app.css"):
            return asset(assets.style, type: "text/css; charset=utf-8")
        case ("POST", "/remote/pair"):
            return await pair(request, peer: peer)
        case ("GET", "/remote/events"):
            return await events(request)
        case ("GET", "/remote/state"):
            guard let device = await device(bearer: request) else {
                return unauthorized()
            }
            return Self.raw(200, await hub.resyncJSON(device.role))
        case ("POST", "/remote/do"):
            return await act(request)
        case ("POST", "/api/v1/do"):
            return await apiAct(request)
        case ("GET", "/api/v1/state"):
            guard let device = await device(bearer: request) else {
                return unauthorized()
            }
            return Self.raw(200, await hub.resyncJSON(device.role))
        case ("GET", "/api/v1/events"):
            return await events(request)
        case ("POST", "/remote/unpair"):
            guard let device = await device(bearer: request) else {
                return unauthorized()
            }
            await registry.revoke(id: device.id)
            ledger.forget(device: device.id)
            await hub.disconnect(deviceID: device.id, reason: "unpaired")
            return Self.json(200, ["result": "unpaired"])
        default:
            let known =
                ["/remote/", "/remote/app.js", "/remote/app.css", "/remote/pair", "/remote/events"]
                + ["/remote/state", "/remote/do", "/remote/unpair", "/api/v1/do", "/api/v1/state", "/api/v1/events"]
            guard known.contains(request.path) else {
                return Self.json(404, ["error": "not-found"])
            }
            return Self.json(405, ["error": "method"])
        }
    }

    /// Đặt khi danh sách đã ghép chưa nạp được (xem ``credentialsPending``); bỏ khi đã nạp lại.
    public func setCredentialsPending(_ pending: Bool) {
        credentialsPending = pending
    }

    /// `401` khi mã sai; `503` kèm `Retry-After` khi danh sách đã ghép chưa nạp được.
    private func unauthorized() -> RemoteResponse {
        guard credentialsPending else {
            return Self.json(401, ["error": "token"])
        }
        var response = Self.json(503, ["error": "credentials-pending"])
        if case .full(let status, var headers, let data) = response {
            headers["Retry-After"] = "5"
            response = .full(status: status, headers: headers, body: data)
        }
        return response
    }

    // MARK: - Đường

    struct PairBody: Decodable {
        var code: String
        var name: String?
    }

    struct PairReply: Encodable {
        var token: String
        var deviceID: String
        var role: RemoteRole
        var name: String
    }

    private func pair(_ request: HTTPRequest, peer: RemotePeer) async -> RemoteResponse {
        guard let body = try? JSONDecoder().decode(PairBody.self, from: Data(request.body)) else {
            return Self.json(400, ["error": "body"])
        }
        switch await registry.pair(code: body.code, name: body.name, from: peer.address) {
        case .paired(let device):
            let reply = PairReply(token: device.token, deviceID: device.id, role: device.role, name: device.name)
            return Self.raw(200, RemoteStateBuilder.json(reply))
        case .wrongCode:
            return Self.json(403, ["error": "wrong-code"])
        case .noCode:
            return Self.json(403, ["error": "no-code"])
        case .blocked(let retryAfter):
            var response = Self.json(429, ["error": "blocked"])
            if case .full(let status, var headers, let data) = response {
                headers["Retry-After"] = String(retryAfter)
                response = .full(status: status, headers: headers, body: data)
            }
            return response
        case .full:
            return Self.json(409, ["error": "too-many-devices"])
        }
    }

    private func events(_ request: HTTPRequest) async -> RemoteResponse {
        // Trang remote gửi mã ở `?t=` (EventSource không đặt được tiêu đề); Bộ điều khiển dùng `Authorization`.
        guard let device = await streamDevice(request) else {
            return unauthorized()
        }
        let lastEventID = request.headers["last-event-id"].flatMap { Int($0) }
        let subscribed = await hub.subscribe(device: device, lastEventID: lastEventID)
        if let subscribed {
            // D14: thiết bị bị gỡ hay đổi quyền chen vào giữa lúc xác thực và lúc đăng ký thì `hub.disconnect` đã chạy
            // trước khi luồng này có mặt: xét lại, bỏ luồng mang quyền cũ. Đổi quyền thì trả 503 để trang nối lại với
            // quyền mới, bị gỡ thì 401.
            let current = await streamDevice(request)
            guard let current, current.id == device.id, current.role == device.role else {
                await hub.unsubscribe(subscribed)
                guard current != nil else {
                    return unauthorized()
                }
                var response = Self.json(503, ["error": "role-changed"])
                if case .full(let status, var headers, let data) = response {
                    headers["Retry-After"] = "1"
                    response = .full(status: status, headers: headers, body: data)
                }
                return response
            }
        }
        guard let subscription = subscribed else {
            var response = Self.json(503, ["error": "busy"])
            if case .full(let status, var headers, let data) = response {
                headers["Retry-After"] = "5"
                response = .full(status: status, headers: headers, body: data)
            }
            return response
        }
        var headers = Self.securityHeaders
        headers["Content-Type"] = "text/event-stream; charset=utf-8"
        headers["X-Accel-Buffering"] = "no"
        return .eventStream(headers: headers, subscription: subscription)
    }

    /// Thiết bị của luồng sự kiện: trang remote gửi mã ở `?t=`, Bộ điều khiển dùng `Authorization`.
    private func streamDevice(_ request: HTTPRequest) async -> RemoteDevice? {
        if let token = request.query["t"] {
            return await registry.authenticate(token: token)
        }
        return await device(bearer: request)
    }

    struct DoBody: Decodable {
        var seq: Int
        var action: ControlAction
    }

    private func act(_ request: HTTPRequest) async -> RemoteResponse {
        guard let device = await device(bearer: request) else {
            return unauthorized()
        }
        guard let body = try? JSONDecoder().decode(DoBody.self, from: Data(request.body)), body.seq > 0 else {
            return Self.json(400, ["error": "body"])
        }
        guard device.role.allows(body.action) else {
            return Self.json(403, ["error": "forbidden"])
        }
        guard inFlight < Self.maxInFlight else {
            return Self.json(429, ["error": "busy"])
        }
        switch ledger.check(device: device.id, seq: body.seq, now: now()) {
        case .duplicate(let previous):
            return Self.raw(200, RemoteStateBuilder.json(previous))
        case .stale:
            let result = RemoteActionResult(
                result: "ignored", reason: "stale", lastSeq: ledger.lastSeq(device: device.id))
            return Self.raw(200, RemoteStateBuilder.json(result))
        case .rateLimited:
            var response = Self.json(429, ["error": "rate"])
            if case .full(let status, var headers, let data) = response {
                headers["Retry-After"] = "1"
                response = .full(status: status, headers: headers, body: data)
            }
            return response
        case .proceed:
            break
        }
        inFlight += 1
        let result = await perform(body.action, device)
        inFlight -= 1
        ledger.record(device: device.id, seq: body.seq, result: result)
        return Self.raw(200, RemoteStateBuilder.json(result))
    }

    struct APIDoBody: Decodable {
        var action: ControlAction
    }

    /// `POST /api/v1/do` (N11.2b): như `/remote/do` nhưng không cần `seq`; chống dội 150 ms cho cùng hành động, trần
    /// 30 lần mỗi giây mỗi thiết bị.
    private func apiAct(_ request: HTTPRequest) async -> RemoteResponse {
        guard let device = await device(bearer: request) else {
            return unauthorized()
        }
        guard let body = try? JSONDecoder().decode(APIDoBody.self, from: Data(request.body)) else {
            return Self.json(400, ["error": "body"])
        }
        guard device.role.allows(body.action) else {
            return Self.json(403, ["error": "forbidden"])
        }
        guard inFlight < Self.maxInFlight else {
            return Self.json(429, ["error": "busy"])
        }
        let current = now()
        var recent = (apiCalls[device.id] ?? []).filter {
            let age = current.timeIntervalSince($0.at)
            return age >= 0 && age < 1
        }
        if recent.contains(where: { $0.action == body.action && current.timeIntervalSince($0.at) < Self.apiDebounce }) {
            apiCalls[device.id] = recent
            let result = RemoteActionResult(result: "ignored", reason: "debounced")
            return Self.raw(200, RemoteStateBuilder.json(result))
        }
        guard recent.count < Self.apiRatePerSecond else {
            apiCalls[device.id] = recent
            var response = Self.json(429, ["error": "rate"])
            if case .full(let status, var headers, let data) = response {
                headers["Retry-After"] = "1"
                response = .full(status: status, headers: headers, body: data)
            }
            return response
        }
        recent.append((body.action, current))
        if apiCalls[device.id] == nil, apiCalls.count >= 64 {
            apiCalls.removeAll()
        }
        apiCalls[device.id] = recent
        inFlight += 1
        let result = await perform(body.action, device)
        inFlight -= 1
        return Self.raw(200, RemoteStateBuilder.json(result))
    }

    /// Gỡ thiết bị từ Cài đặt: mã chết, luồng nhận `revoked`.
    public func revoke(deviceID: String) async {
        await registry.revoke(id: deviceID)
        ledger.forget(device: deviceID)
        apiCalls[deviceID] = nil
        await hub.disconnect(deviceID: deviceID)
    }

    /// Đổi quyền từ Cài đặt: luồng cũ đóng (`revoked` lý do `role`), trang nối lại với quyền mới.
    public func setRole(_ role: RemoteRole, deviceID: String) async {
        guard await registry.setRole(role, for: deviceID) else {
            return
        }
        await hub.disconnect(deviceID: deviceID, reason: "role")
    }

    // MARK: - Bên trong

    private func device(bearer request: HTTPRequest) async -> RemoteDevice? {
        guard let header = request.headers["authorization"], header.hasPrefix("Bearer ") else {
            return nil
        }
        return await registry.authenticate(token: String(header.dropFirst("Bearer ".count)))
    }

    private func asset(_ data: Data?, type: String) -> RemoteResponse {
        guard let data else {
            return Self.json(503, ["error": "page-missing"])
        }
        var headers = Self.securityHeaders
        headers["Content-Type"] = type
        return .full(status: 200, headers: headers, body: data)
    }

    static func json(_ status: Int, _ value: [String: String]) -> RemoteResponse {
        raw(status, RemoteStateBuilder.json(value))
    }

    static func raw(_ status: Int, _ json: String) -> RemoteResponse {
        var headers = securityHeaders
        headers["Content-Type"] = "application/json; charset=utf-8"
        return .full(status: status, headers: headers, body: Data(json.utf8))
    }
}
