import Foundation
import NodeSync
import os

/// Đường HTTP của máy con tới máy chủ (TM.6): `URLSession` riêng, không bộ đệm, không cookie, có thời hạn. Yêu cầu
/// thường trả trọn thân (trần 4 MB như `NodeClient`); luồng SSE và tệp media nhận theo khúc qua bộ uỷ quyền riêng của
/// từng lượt (``NodeHTTPExchange``), không đọc từng byte. Không chạy trên luồng chính: mọi lời gọi là `async`.
final class NodeHTTP: Sendable {
    /// Thời hạn chờ một yêu cầu thường (ghép, đồng hồ, báo cáo, Danh sách cần có, cảnh).
    static let requestTimeout: TimeInterval = 10
    /// Thời hạn chờ giữa hai gói của luồng SSE (máy chủ gửi dòng giữ kết nối mỗi 15 giây; `NodeClient` tự đóng sau 35
    /// giây im lặng).
    static let streamTimeout: TimeInterval = 45
    /// Thời hạn chờ giữa hai gói khi tải media.
    static let mediaTimeout: TimeInterval = 20
    /// Thân trả lời tối đa đọc từ một luồng bị từ chối (không phải `200`).
    static let rejectedBodyLimit = 64 * 1_024

    let session: URLSession
    /// Máy chủ từ chối kết nối ngay (cổng đóng, máy không có trên mạng), khác hết giờ chờ: máy dự phòng tính là máy chính
    /// đã tắt sau vài lần liền (TM.11). Gọi ở luồng nền bất kỳ.
    let onRefused: (@Sendable () -> Void)?

    init(onRefused: (@Sendable () -> Void)? = nil) {
        self.onRefused = onRefused
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        // Trần chung là thời hạn dài nhất (luồng SSE); từng `URLRequest` đặt thời hạn riêng ngắn hơn.
        configuration.timeoutIntervalForRequest = Self.streamTimeout
        configuration.waitsForConnectivity = false
        configuration.httpMaximumConnectionsPerHost = 6
        session = URLSession(configuration: configuration)
    }

    func invalidate() {
        session.invalidateAndCancel()
    }

    /// Dựng `URLRequest`; địa chỉ hỏng thì `nil`.
    static func urlRequest(
        endpoint: NodeMasterEndpoint, method: String, path: String, headers: [String: String], body: String,
        timeout: TimeInterval
    ) -> URLRequest? {
        guard let base = endpoint.baseURLString, let url = URL(string: base + path) else {
            return nil
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if !body.isEmpty {
            request.httpBody = Data(body.utf8)
        }
        return request
    }

    struct Reply: Sendable {
        var status: Int
        var headers: [String: String]
        var body: String
    }

    /// Một yêu cầu thường của `NodeClient`. `nil` khi lỗi mạng hay hết giờ.
    /// C9: thân trả lời đọc theo khúc và dừng ngay khi vượt `maxBytes` (trả `nil` như lỗi mạng), không nạp trọn vào
    /// bộ nhớ rồi mới so.
    func send(
        _ request: NodeRequest, timeout: TimeInterval = NodeHTTP.requestTimeout,
        maxBytes: Int = NodeClient.maxBodyBytes
    ) async -> Reply? {
        guard
            let urlRequest = Self.urlRequest(
                endpoint: request.endpoint, method: request.method, path: request.path, headers: request.headers,
                body: request.body, timeout: timeout)
        else {
            return nil
        }
        do {
            let exchange = open(urlRequest)
            defer { exchange.cancel() }
            guard let http = await exchange.head(), http.expectedContentLength <= Int64(maxBytes) else {
                return nil
            }
            var data = Data()
            for try await chunk in exchange.body {
                exchange.consumed(chunk.count)
                guard data.count + chunk.count <= maxBytes else { return nil }
                data.append(chunk)
            }
            return Reply(
                status: http.statusCode, headers: Self.headers(of: http), body: String(decoding: data, as: UTF8.self))
        } catch {
            // Lượt nhận đã tự báo `onRefused` khi máy chủ từ chối kết nối.
            return nil
        }
    }

    static func isRefused(_ error: any Error) -> Bool {
        (error as? URLError)?.code == .cannotConnectToHost
    }

    /// Mở một lượt nhận theo khúc (luồng SSE, tệp media). `maxPending` (TM.7): trần số byte đã nhận mà bên đọc chưa
    /// báo ``NodeHTTPExchange/consumed(_:)``; quá trần thì lượt bị huỷ, ``NodeHTTPExchange/body`` ném
    /// ``NodeStreamOverflow``.
    func open(_ request: URLRequest, maxPending: Int? = nil, pauseAbove: Int? = nil) -> NodeHTTPExchange {
        NodeHTTPExchange(
            session: session, request: request, maxPending: maxPending, pauseAbove: pauseAbove, onRefused: onRefused)
    }

    static func headers(of response: HTTPURLResponse) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let key = key as? String, let value = value as? String {
                result[key.lowercased()] = value
            }
        }
        return result
    }
}

/// Hàng chờ của luồng vượt trần (máy con nhận nhanh hơn xử lý): lượt bị đóng để nối lại.
struct NodeStreamOverflow: Error {}

/// Một lượt HTTP nhận thân theo khúc: chờ phần đầu (mã, tiêu đề) bằng ``head()``, rồi đọc ``body``. Huỷ lượt (``cancel()``
/// hay ngừng đọc ``body``) là huỷ tác vụ `URLSession`.
final class NodeHTTPExchange: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    /// Thân theo khúc; đứt giữa chừng thì ném lỗi.
    let body: AsyncThrowingStream<Data, any Error>
    private let continuation: AsyncThrowingStream<Data, any Error>.Continuation
    private let lock = NSLock()
    /// `nil`: chưa có phần đầu; `.some(nil)`: hỏng trước khi có trả lời.
    private var headResult: HTTPURLResponse??
    private var waiter: CheckedContinuation<HTTPURLResponse?, Never>?
    private var task: URLSessionDataTask?
    /// Byte đã nhận chưa xử lý (chỉ khi có trần), giữ dưới `lock`.
    private var backlog: NodeStreamBacklog?
    private let onRefused: (@Sendable () -> Void)?

    /// C12: phản áp. Byte đã nhận mà bên đọc chưa lấy vượt mức này thì tạm dừng tác vụ (TCP tự giảm tốc), lấy bớt
    /// xuống nửa mức thì chạy lại. Khác `maxPending` (quá trần là huỷ).
    private let pauseAbove: Int?
    private var paced = 0
    private var paused = false

    init(
        session: URLSession, request: URLRequest, maxPending: Int? = nil, pauseAbove: Int? = nil,
        onRefused: (@Sendable () -> Void)? = nil
    ) {
        self.onRefused = onRefused
        self.pauseAbove = pauseAbove.map { max($0, 64 * 1_024) }
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Data.self, throwing: (any Error).self)
        body = stream
        self.continuation = continuation
        super.init()
        if let maxPending {
            backlog = NodeStreamBacklog(limit: maxPending)
        }
        let task = session.dataTask(with: request)
        // Bộ uỷ quyền riêng của lượt (macOS 12+): `URLSession` giữ nó tới khi lượt xong.
        task.delegate = self
        lock.withLock { self.task = task }
        continuation.onTermination = { @Sendable _ in task.cancel() }
        task.resume()
    }

    /// Chờ phần đầu trả lời; `nil` khi lỗi mạng, hết giờ hay bị huỷ trước khi có trả lời.
    func head() async -> HTTPURLResponse? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (waiting: CheckedContinuation<HTTPURLResponse?, Never>) in
                if let ready = takeResultOrWait(waiting) {
                    waiting.resume(returning: ready.response)
                }
            }
        } onCancel: {
            cancel()
        }
    }

    func cancel() {
        let task = lock.withLock { self.task }
        task?.cancel()
    }

    /// Bên đọc đã xử lý xong `count` byte (chỉ có nghĩa khi mở có trần hay có phản áp).
    func consumed(_ count: Int) {
        let resume: URLSessionDataTask? = lock.withLock {
            backlog?.consumed(count)
            guard let pauseAbove else { return nil }
            paced = max(paced - max(count, 0), 0)
            guard paused, paced <= pauseAbove / 2 else { return nil }
            paused = false
            return task
        }
        resume?.resume()
    }

    /// Thân có phản áp: mỗi khúc bên đọc lấy ra được tính là đã xử lý, nên tác vụ chỉ nhận trước tối đa
    /// `pauseAbove` byte (mở bằng ``NodeHTTP/open(_:maxPending:pauseAbove:)``).
    var pacedBody: AsyncThrowingStream<Data, any Error> {
        let reader = PacedReader(iterator: body.makeAsyncIterator())
        return AsyncThrowingStream(unfolding: { [self] in
            guard let chunk = try await reader.next() else { return nil }
            consumed(chunk.count)
            return chunk
        })
    }

    /// Giữ bộ lặp của ``body`` cho ``pacedBody`` (chỉ một bên đọc).
    private final class PacedReader: @unchecked Sendable {
        var iterator: AsyncThrowingStream<Data, any Error>.AsyncIterator
        init(iterator: AsyncThrowingStream<Data, any Error>.AsyncIterator) { self.iterator = iterator }
        func next() async throws -> Data? { try await iterator.next() }
    }

    private struct Ready {
        var response: HTTPURLResponse?
    }

    private func takeResultOrWait(_ waiting: CheckedContinuation<HTTPURLResponse?, Never>) -> Ready? {
        lock.withLock {
            if let result = headResult {
                return Ready(response: result)
            }
            waiter = waiting
            return nil
        }
    }

    private func resolveHead(_ response: HTTPURLResponse?) {
        let waiting: CheckedContinuation<HTTPURLResponse?, Never>? = lock.withLock {
            guard headResult == nil else {
                return nil
            }
            headResult = .some(response)
            let current = waiter
            waiter = nil
            return current
        }
        waiting?.resume(returning: response)
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse
    ) async -> URLSession.ResponseDisposition {
        resolveHead(response as? HTTPURLResponse)
        return .allow
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let pause: Bool = lock.withLock {
            guard let pauseAbove else { return false }
            paced += data.count
            guard !paused, paced > pauseAbove else { return false }
            paused = true
            return true
        }
        if pause { dataTask.suspend() }
        let accepted: Bool = lock.withLock {
            guard backlog != nil else { return true }
            return backlog?.received(data.count) ?? true
        }
        guard accepted else {
            // Quá trần: thôi nhận, đóng luồng; `NodeClient` nối lại theo `NodeReconnectPolicy`.
            dataTask.cancel()
            continuation.finish(throwing: NodeStreamOverflow())
            return
        }
        continuation.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        resolveHead(nil)
        if let error {
            if NodeHTTP.isRefused(error) { onRefused?() }
            continuation.finish(throwing: error)
        } else {
            continuation.finish()
        }
    }
}

/// Đường tải media thật cho `NodeMediaSyncer` (lõi).
struct NodeHTTPMediaTransport: NodeMediaTransport {
    let http: NodeHTTP
    /// Nhận trước tối đa 8 MB chưa ghi xuống ổ.
    static let pauseAbove = 8 * 1_024 * 1_024

    func fetch(_ request: NodeMediaFetch) async -> NodeMediaFetchResponse? {
        guard
            let urlRequest = NodeHTTP.urlRequest(
                endpoint: request.endpoint, method: "GET", path: request.path, headers: request.headers, body: "",
                timeout: NodeHTTP.mediaTimeout)
        else {
            return nil
        }
        // C12: ổ ghi chậm hơn mạng thì tạm dừng nhận, không dồn cả tệp vào bộ nhớ.
        let exchange = http.open(urlRequest, pauseAbove: Self.pauseAbove)
        guard let response = await exchange.head() else {
            exchange.cancel()
            return nil
        }
        return NodeMediaFetchResponse(
            status: response.statusCode, headers: NodeHTTP.headers(of: response), body: exchange.pacedBody)
    }
}
