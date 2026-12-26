import AppKit
import CoreModel
import CryptoKit
import Foundation
import Network
import Observation
import Security
import os

/// Tài khoản Zoom đã đăng nhập trên máy này (TZ.17), để Cầu nối "Oneway Studio" tự vào phòng như người trong tài
/// khoản: đi thẳng qua phòng chờ và được tự duyệt quyền ghi cục bộ (theo cài đặt phòng), không cần chủ phòng bấm.
///
/// Đăng nhập một lần: Hệ thống mở trang đăng nhập Zoom trong trình duyệt mặc định (OAuth cấp người dùng, PKCE), nghe
/// trả về ở `127.0.0.1` và cất mã làm mới vào Keychain (``refreshKey``, gắn với máy, không đi theo tệp `.tccfg`). Trước
/// mỗi lần vào phòng, ``zakForJoin()`` làm mới mã truy cập và xin ZAK (sống 2 giờ), có thời hạn ``zakTimeout``: quá hạn
/// hay lỗi thì trả `nil` và Cầu nối vào như khách như trước, không bao giờ chặn lần vào phòng.
///
/// Dùng chung Client ID, Client Secret với Meeting SDK (ứng dụng General trên Zoom Marketplace, cần thêm địa chỉ trả
/// về ``ZoomOAuth/registeredRedirect`` và quyền `user_zak:read`). Không ghi mã nào ra nhật ký.
@MainActor @Observable final class ZoomAccount {
    enum Phase: Equatable {
        case signedOut
        /// Đang chờ bạn đăng nhập trong trình duyệt.
        case signingIn
        case signedIn
    }

    nonisolated static let refreshKey = "zoom-oauth-refresh"
    static let profileKey = "zoomAccount.profile"
    /// Chờ bạn đăng nhập trong trình duyệt tối đa ngần này.
    static let signInTimeout: Duration = .seconds(300)
    /// Lấy ZAK trước khi vào phòng tối đa ngần này; quá hạn thì vào như khách.
    static let zakTimeout: Duration = .seconds(8)
    static let requestTimeout: TimeInterval = 6

    private(set) var phase: Phase
    private(set) var profile: ZoomAccountProfile?
    /// Câu báo lỗi gần nhất (đăng nhập hoặc lấy ZAK), xưng "Hệ thống". `nil` khi ổn.
    private(set) var notice: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private var zakCache = ZoomZAKCache()
    @ObservationIgnored private var access: (token: String, expires: Date)?
    /// Lần lấy ZAK đang chạy: mã làm mới đổi sau mỗi lần dùng, nên không bao giờ làm mới hai lần song song.
    @ObservationIgnored private var inFlight: Task<String?, Never>?
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private var server: ZoomLoopbackServer?
    @ObservationIgnored private let logger = Logger(.zoom, "ZoomAccount")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = Self.requestTimeout
        config.timeoutIntervalForResource = Self.requestTimeout * 2
        config.urlCache = nil
        session = URLSession(configuration: config)
        let saved = defaults.data(forKey: Self.profileKey).flatMap {
            try? JSONDecoder().decode(ZoomAccountProfile.self, from: $0)
        }
        // Không đọc Keychain trên luồng chính: dựa vào hồ sơ đã lưu, rồi kiểm lại ở nền.
        phase = saved != nil || KeychainSecrets.cachedValue(Self.refreshKey) != nil ? .signedIn : .signedOut
        profile = saved
        Task { await self.refreshPhase() }
    }

    /// Đọc lại mã làm mới ở nền (có thời hạn) để biết đã đăng nhập chưa.
    func refreshPhase() async {
        guard phase != .signingIn else { return }
        let stored = await KeychainSecrets.value(Self.refreshKey)
        guard phase != .signingIn else { return }
        phase = stored != nil ? .signedIn : .signedOut
        if stored == nil, profile != nil { forgetProfile() }
    }

    // MARK: Đăng nhập, đăng xuất

    /// Mở trang đăng nhập Zoom trong trình duyệt và chờ Zoom trả về. Gọi lại khi đang chờ thì mở lại trang.
    func signIn() {
        signInTask?.cancel()
        server?.stop()
        server = nil
        notice = nil
        phase = .signingIn
        signInTask = Task { [weak self] in
            await self?.runSignIn()
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
        signInTask = nil
        server?.stop()
        server = nil
        if phase == .signingIn { phase = .signedOut }
    }

    /// Quên tài khoản trên máy này: xoá mã làm mới và mã đang nhớ. Lần vào phòng sau, Cầu nối vào như khách.
    func signOut() {
        cancelSignIn()
        inFlight?.cancel()
        inFlight = nil
        _ = KeychainSecrets.write(Self.refreshKey, value: "")
        access = nil
        zakCache.clear()
        forgetProfile()
        notice = nil
        phase = .signedOut
    }

    private func runSignIn() async {
        // Z28: bấm Đăng nhập lần nữa thì lượt cũ bị huỷ; lượt cũ không được ghi đè trạng thái hay cổng của lượt mới.
        let app = await Self.appCredentials()
        guard !Task.isCancelled else { return }
        guard let app else {
            finishSignIn(
                failure: String(
                    localized: "Chưa có Client ID và Client Secret của ứng dụng Zoom. Bạn dán ở Thiết lập Zoom trước."))
            return
        }
        let verifier = ZoomOAuth.verifier(from: Self.randomBytes(32))
        let challenge = ZoomOAuth.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = ZoomOAuth.verifier(from: Self.randomBytes(16))
        let listener = ZoomLoopbackServer(expectedState: state)
        server = listener
        let started = await listener.start() != nil
        guard !Task.isCancelled else {
            listener.stop()
            if server === listener { server = nil }
            return
        }
        guard started else {
            finishSignIn(
                failure: UIText.s(
                    """
                    Hệ thống chưa mở được cổng %@ để nhận trả về của Zoom (có thể ứng dụng khác đang dùng). Thử \
                    lại sau ít giây.
                    """, "\(ZoomOAuth.callbackPort)"))
            return
        }
        let redirect = ZoomOAuth.registeredRedirect
        let url = ZoomOAuth.authorizeURL(
            clientID: app.id, redirectURI: redirect, challenge: challenge, state: state)
        NSWorkspace.shared.open(url)
        let callback = await listener.waitForCallback(timeout: Self.signInTimeout)
        listener.stop()
        if server === listener { server = nil }
        guard !Task.isCancelled else { return }
        switch callback {
        case .code(let code)?:
            await exchange(code: code, redirect: redirect, verifier: verifier, app: app)
        case .denied(let reason)?:
            let text =
                reason == "access_denied"
                ? String(localized: "Bạn đã từ chối cho phép trên Zoom.")
                : UIText.s("Zoom báo lỗi khi đăng nhập (%@).", "\(reason)")
            finishSignIn(failure: text)
        case .wrongState?, .unrelated?, nil:
            finishSignIn(failure: String(localized: "Hết thời gian chờ đăng nhập Zoom. Bấm Đăng nhập Zoom để thử lại."))
        }
    }

    private func exchange(code: String, redirect: String, verifier: String, app: AppCredentials) async {
        var request = URLRequest(url: ZoomOAuth.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let basic = ZoomOAuth.basicAuthorization(clientID: app.id, clientSecret: app.secret)
        request.setValue(basic, forHTTPHeaderField: "Authorization")
        request.httpBody = ZoomOAuth.exchangeBody(code: code, redirectURI: redirect, verifier: verifier)
        let (status, body) = await send(request)
        switch ZoomOAuth.parseTokens(status: status, body: body) {
        case .failure(let failure):
            finishSignIn(failure: failure.message)
        case .success(let tokens):
            guard await KeychainSecrets.save(Self.refreshKey, value: tokens.refreshToken) else {
                finishSignIn(failure: String(localized: "Keychain chưa cho lưu phiên đăng nhập Zoom. Thử lại."))
                return
            }
            access = (tokens.accessToken, Date().addingTimeInterval(tokens.expiresIn - 60))
            zakCache.clear()
            await loadProfile(accessToken: tokens.accessToken)
            phase = .signedIn
            notice = nil
            logger.info("Đã đăng nhập Zoom cho Cầu nối")
            // Thử lấy ZAK ngay để báo sớm nếu ứng dụng thiếu quyền.
            _ = await zakForJoin()
        }
    }

    private func finishSignIn(failure: String) {
        notice = failure
        phase = KeychainSecrets.cachedValue(Self.refreshKey) != nil ? .signedIn : .signedOut
        logger.notice("Đăng nhập Zoom chưa xong")
    }

    private func loadProfile(accessToken: String) async {
        var request = URLRequest(url: ZoomOAuth.profileEndpoint)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (status, body) = await send(request)
        guard let found = ZoomOAuth.parseProfile(status: status, body: body) else { return }
        profile = found
        defaults.set(try? JSONEncoder().encode(found), forKey: Self.profileKey)
    }

    private func forgetProfile() {
        profile = nil
        defaults.removeObject(forKey: Self.profileKey)
    }

    // MARK: ZAK

    /// ZAK cho lần vào phòng sắp tới; `nil` khi chưa đăng nhập, quá ``zakTimeout`` hay Zoom báo lỗi (Cầu nối vào như
    /// khách). Lời gọi song song dùng chung một lần lấy.
    func zakForJoin() async -> String? {
        guard phase == .signedIn else { return nil }
        if let cached = zakCache.valid(now: Date()) { return cached }
        if let inFlight { return await inFlight.value }
        let task = Task { [weak self] () -> String? in
            guard let self else { return nil }
            return await self.fetchZAK()
        }
        inFlight = task
        let result = await Self.race(task, timeout: Self.zakTimeout)
        if inFlight == task { inFlight = nil }
        if result == nil, notice == nil {
            notice = ZoomOAuth.Failure.unavailable(String(localized: "hết hạn chờ")).message
        }
        return result
    }

    private func fetchZAK() async -> String? {
        guard let app = await Self.appCredentials() else { return nil }
        guard let token = await accessToken(app: app) else { return nil }
        var request = URLRequest(url: ZoomOAuth.zakEndpoint)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (status, body) = await send(request)
        switch ZoomOAuth.parseZAK(status: status, body: body) {
        case .success(let zak):
            zakCache.store(zak, now: Date())
            notice = nil
            return zak
        case .failure(.signInExpired):
            // Mã truy cập bị thu hồi giữa chừng: thử làm mới một lần.
            access = nil
            guard let fresh = await accessToken(app: app) else { return nil }
            request.setValue("Bearer \(fresh)", forHTTPHeaderField: "Authorization")
            let (again, data) = await send(request)
            if case .success(let zak) = ZoomOAuth.parseZAK(status: again, body: data) {
                zakCache.store(zak, now: Date())
                notice = nil
                return zak
            }
            notice = ZoomOAuth.Failure.unavailable("").message
            return nil
        case .failure(let failure):
            notice = failure.message
            logger.notice("Chưa lấy được ZAK")
            return nil
        }
    }

    /// Mã truy cập còn hạn, hoặc làm mới bằng mã làm mới trong Keychain (cất ngay mã làm mới mới).
    private func accessToken(app: AppCredentials) async -> String? {
        if let access, access.expires > Date() { return access.token }
        guard let refresh = await KeychainSecrets.value(Self.refreshKey) else {
            phase = .signedOut
            return nil
        }
        var request = URLRequest(url: ZoomOAuth.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let basic = ZoomOAuth.basicAuthorization(clientID: app.id, clientSecret: app.secret)
        request.setValue(basic, forHTTPHeaderField: "Authorization")
        request.httpBody = ZoomOAuth.refreshBody(refreshToken: refresh)
        let (status, body) = await send(request)
        switch ZoomOAuth.parseTokens(status: status, body: body) {
        case .success(let tokens):
            if await !KeychainSecrets.save(Self.refreshKey, value: tokens.refreshToken) {
                logger.error("Keychain chưa cất được mã làm mới Zoom mới")
            }
            access = (tokens.accessToken, Date().addingTimeInterval(tokens.expiresIn - 60))
            return tokens.accessToken
        case .failure(.signInExpired):
            _ = await KeychainSecrets.save(Self.refreshKey, value: "")
            access = nil
            zakCache.clear()
            phase = .signedOut
            notice = ZoomOAuth.Failure.signInExpired.message
            return nil
        case .failure(let failure):
            notice = failure.message
            return nil
        }
    }

    // MARK: Phụ trợ

    struct AppCredentials: Sendable {
        var id: String
        var secret: String
    }

    private static func appCredentials() async -> AppCredentials? {
        guard let id = await KeychainSecrets.value(ZoomJWT.clientIDKey),
            let secret = await KeychainSecrets.value(ZoomJWT.clientSecretKey)
        else { return nil }
        return AppCredentials(id: id, secret: secret)
    }

    /// Gửi yêu cầu; lỗi mạng thành mã 0 (câu trả lời rỗng), không ném.
    private func send(_ request: URLRequest) async -> (Int, Data) {
        do {
            let (data, response) = try await session.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        } catch {
            return (0, Data())
        }
    }

    private static func randomBytes(_ count: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        if SecRandomCopyBytes(kSecRandomDefault, count, &bytes) != errSecSuccess {
            var generator = SystemRandomNumberGenerator()
            for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255, using: &generator) }
        }
        return bytes
    }

    /// Chờ `task` tối đa `timeout`; quá hạn thì trả `nil` (việc nền vẫn chạy tiếp và nhớ kết quả cho lần sau).
    /// Z7: nhóm tác vụ chờ hết việc con trước khi trả, nên hạn trước đây không có tác dụng; nay chạy đua bằng
    /// `Preflight.withDeadline` (trả ngay khi tới hạn, việc nền chạy tiếp).
    private static func race(_ task: Task<String?, Never>, timeout: Duration) async -> String? {
        await Preflight.withDeadline(timeout) { await task.value }
    }
}

/// Máy chủ HTTP tối giản trên `127.0.0.1`, cổng cố định ``ZoomOAuth/callbackPort``, chỉ để nhận một lần trình duyệt
/// quay về từ Zoom (TZ.17). Chỉ đọc dòng đầu của yêu cầu, trả một trang ngắn, rồi đóng. Không nghe trên mạng nội bộ.
final class ZoomLoopbackServer: @unchecked Sendable {
    private let expectedState: String
    private let queue = DispatchQueue(label: "app.trinhchieu.zoom-oauth")
    private var listener: NWListener?
    private var result: ZoomOAuth.Callback?
    private var waiter: CheckedContinuation<ZoomOAuth.Callback?, Never>?
    private var stopped = false

    init(expectedState: String) {
        self.expectedState = expectedState
    }

    /// Mở cổng; trả số cổng, hoặc `nil` khi không mở được trong 5 giây.
    func start() async -> UInt16? {
        let parameters = NWParameters.tcp
        // Cổng cố định: Zoom so địa chỉ trả về nguyên văn với Redirect URL đã đăng ký (TZ.17, bản 0.9.8 bị 4700).
        guard let fixed = NWEndpoint.Port(rawValue: ZoomOAuth.callbackPort) else { return nil }
        // NWListener bỏ qua cổng trong `requiredLocalEndpoint` và tự chọn cổng ngẫu nhiên (bản 0.9.9 vẫn bị 4700):
        // cổng phải truyền qua `on:`. `acceptLocalOnly` chặn mọi kết nối không đến từ chính máy này.
        parameters.allowLocalEndpointReuse = true
        parameters.acceptLocalOnly = true
        guard let listener = try? NWListener(using: parameters, on: fixed) else { return nil }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.serve(connection)
        }
        let once = ZoomLoopbackOnce()
        return await withCheckedContinuation { (continuation: CheckedContinuation<UInt16?, Never>) in
            once.set(continuation)
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    // Chỉ nhận khi nghe đúng cổng đã đăng ký; cổng khác thì Zoom sẽ báo Invalid redirect.
                    let port = self?.listener?.port?.rawValue
                    once.resume(port == ZoomOAuth.callbackPort ? port : nil)
                case .failed, .cancelled: once.resume(nil)
                default: break
                }
            }
            listener.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 5) { once.resume(nil) }
        }
    }

    /// Chờ trình duyệt quay về với mã (hoặc lời từ chối); `nil` khi hết hạn hay đã dừng.
    func waitForCallback(timeout: Duration) async -> ZoomOAuth.Callback? {
        await withCheckedContinuation { continuation in
            queue.async {
                if let result = self.result {
                    continuation.resume(returning: result)
                } else if self.stopped {
                    continuation.resume(returning: nil)
                } else {
                    self.waiter = continuation
                    let seconds = Double(timeout.components.seconds)
                    self.queue.asyncAfter(deadline: .now() + seconds) { self.finish(nil) }
                }
            }
        }
    }

    func stop() {
        queue.async {
            self.stopped = true
            self.listener?.cancel()
            self.listener = nil
            self.finish(nil)
        }
    }

    private func finish(_ value: ZoomOAuth.Callback?) {
        if let value, result == nil { result = value }
        guard let waiter else { return }
        self.waiter = nil
        waiter.resume(returning: result ?? value)
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else {
                connection.cancel()
                return
            }
            let text = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            let callback = ZoomOAuth.parseCallback(requestLine: line, expectedState: self.expectedState)
            let page: (status: String, body: String)
            switch callback {
            case .code:
                page = (
                    "200 OK",
                    String(localized: "Đã đăng nhập Zoom cho Hệ thống. Bạn có thể đóng thẻ này và quay lại Hệ thống.")
                )
            case .denied:
                page = (
                    "200 OK",
                    String(localized: "Chưa đăng nhập Zoom. Bạn có thể đóng thẻ này và thử lại trong Hệ thống.")
                )
            case .wrongState:
                page = (
                    "400 Bad Request",
                    String(localized: "Lần đăng nhập này đã cũ. Bấm Đăng nhập Zoom trong Hệ thống để thử lại.")
                )
            case .unrelated:
                page = ("404 Not Found", "")
            }
            let html =
                String(localized: "<!doctype html><meta charset=utf-8><title>Hệ thống</title>")
                + "<body style=\"font:16px -apple-system;background:#141210;color:#eee;padding:48px\">"
                + "<p>\(page.body)</p></body>"
            let bodyData = Data(html.utf8)
            let head =
                "HTTP/1.1 \(page.status)\r\nContent-Type: text/html; charset=utf-8\r\n"
                + "Content-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
            connection.send(
                content: Data(head.utf8) + bodyData,
                completion: .contentProcessed { _ in connection.cancel() })
            switch callback {
            case .code, .denied: self.finish(callback)
            case .wrongState, .unrelated: break
            }
        }
    }
}

/// Continuation tiếp tục đúng một lần, ai tới trước thắng (sẵn sàng, lỗi hay hết hạn).
private final class ZoomLoopbackOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<UInt16?, Never>?
    private var pending: UInt16??

    func set(_ continuation: CheckedContinuation<UInt16?, Never>) {
        lock.lock()
        if let pending {
            lock.unlock()
            continuation.resume(returning: pending)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func resume(_ value: UInt16?) {
        lock.lock()
        guard pending == nil else {
            lock.unlock()
            return
        }
        pending = .some(value)
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: value)
    }
}
