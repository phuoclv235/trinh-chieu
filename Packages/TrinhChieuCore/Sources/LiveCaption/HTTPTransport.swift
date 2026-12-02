import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Khoá bí mật (khoá API) cho bộ chuyển đổi gọi dịch vụ ngoài. Tầng Mac cài bằng Keychain; test dùng khoá giả.
///
/// Khoá không bao giờ được ghi vào nhật ký, thông báo lỗi hay thân yêu cầu.
public protocol SecretProviding: Sendable {
    /// Khoá tên `name`, `nil` khi chưa đặt.
    func secret(named name: String) async -> String?
}

/// Khoá cố định trong bộ nhớ (công cụ thử tay, test).
public struct StaticSecrets: SecretProviding {
    private let values: [String: String]

    public init(_ values: [String: String]) {
        self.values = values
    }

    public func secret(named name: String) async -> String? {
        values[name]
    }
}

/// Trả lời HTTP đã đọc hết thân.
public struct HTTPResponse: Sendable, Hashable {
    public var status: Int
    /// Tên tiêu đề viết thường.
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { $1 })
        self.body = body
    }
}

/// Đường gửi HTTP. Bộ dịch gọi qua giao thức này để test thay bằng máy chủ giả trong tiến trình.
public protocol HTTPTransport: Sendable {
    /// Gửi `request`; ném lỗi khi không có trả lời (mất mạng, hết hạn, bị huỷ). Trả lời mã lỗi HTTP không ném.
    func send(_ request: URLRequest) async throws -> HTTPResponse
}

/// Gửi bằng `URLSession` (trên Linux là `FoundationNetworking`): phiên tạm, không bộ đệm, không cookie.
public final class URLSessionTransport: HTTPTransport, @unchecked Sendable {
    // `URLSession` an toàn giữa các luồng; `@unchecked` vì trên Linux kiểu chưa khai báo `Sendable`.
    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        #if !canImport(FoundationNetworking)
            // Trên Linux thuộc tính chỉ đọc (luôn `false`).
            configuration.waitsForConnectivity = false
        #endif
        self.session = URLSession(configuration: configuration)
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        let box = TaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<HTTPResponse, any Error>) in
                let task = session.dataTask(with: request) { data, response, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    guard let http = response as? HTTPURLResponse else {
                        continuation.resume(throwing: URLError(.badServerResponse))
                        return
                    }
                    var headers: [String: String] = [:]
                    for (key, value) in http.allHeaderFields {
                        headers[String(describing: key).lowercased()] = String(describing: value)
                    }
                    continuation.resume(
                        returning: HTTPResponse(status: http.statusCode, headers: headers, body: data ?? Data()))
                }
                box.set(task)
                task.resume()
            }
        } onCancel: {
            box.cancel()
        }
    }

    /// Giữ việc tải để huỷ từ trình xử lý huỷ.
    private final class TaskBox: @unchecked Sendable {
        private let lock = NSLock()
        private var task: URLSessionTask?
        private var cancelled = false

        func set(_ task: URLSessionTask) {
            lock.lock()
            self.task = task
            let cancelNow = cancelled
            lock.unlock()
            if cancelNow { task.cancel() }
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let task = self.task
            lock.unlock()
            task?.cancel()
        }
    }
}
