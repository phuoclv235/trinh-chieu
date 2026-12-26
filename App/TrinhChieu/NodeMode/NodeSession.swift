import Foundation
import NodeSync
import os

/// Chạy `NodeClient` (lõi, thuần) bằng mạng thật (TM.6): Bonjour qua ``NodeMasterBrowser``, yêu cầu thường và luồng SSE
/// qua ``NodeHTTP``, hẹn giờ bằng `Task.sleep`. Đồng hồ là `systemUptime` (không nhảy khi máy chỉnh giờ).
///
/// Sự kiện vào một hàng đợi trên luồng chính: một hiệu ứng sinh sự kiện mới (ví dụ hẹn giờ 0 giây) không gọi lồng vào
/// `NodeClient.handle`. Kết quả của yêu cầu đã huỷ (đóng luồng, `cancelRequest`) bị bỏ. Mọi việc mạng chạy ngoài luồng
/// chính có thời hạn; luồng chính chỉ nhận khúc byte đã có. Các hiệu ứng không thuộc mạng (vẽ cảnh, gán vai, mã ghép,
/// mã thiết bị, Danh sách cần có, pha) chuyển cho ``onEffect``.
@MainActor final class NodeSession {
    private(set) var client: NodeClient
    /// Địa chỉ máy chủ nhập tay (`NodeModeSettings.masterAddress`, ô "Nhập địa chỉ máy chủ…" của cửa sổ máy con), dùng
    /// khi Bonjour bị chặn trong mạng: mỗi lần tìm đều thử, Bonjour mất cũng giữ.
    var manualEndpoint: NodeMasterEndpoint?
    var onEffect: ((NodeClientEffect) -> Void)?
    /// Vừa xử lý xong các sự kiện đang chờ (TM.16: cảnh còn giữ tới mốc cũng cho biết trước nguồn vào nó cần).
    var onHandled: (() -> Void)?

    /// Kết nối tới máy chủ bị từ chối ngay (TM.11: máy dự phòng nhận ra máy chính đã tắt).
    var onRefused: (() -> Void)?

    private let http: NodeHTTP
    private var refusals: Task<Void, Never>?
    private var browser: NodeMasterBrowser?
    private var requests: [NodeRequestID: Task<Void, Never>] = [:]
    private var timers: [NodeTimer: Task<Void, Never>] = [:]
    private var queue: [NodeClientEvent] = []
    private var dispatching = false
    private var stopped = false
    private let logger = Logger(.node, "NodeSession")

    init(client: NodeClient) {
        self.client = client
        let (stream, continuation) = AsyncStream.makeStream(of: Bool.self, bufferingPolicy: .bufferingNewest(4))
        http = NodeHTTP(onRefused: { continuation.yield(true) })
        refusals = Task { [weak self] in
            for await _ in stream {
                guard let self else { return }
                self.onRefused?()
            }
        }
    }

    nonisolated static var now: NodeClientTime {
        NodeClientTime(uptime: ProcessInfo.processInfo.systemUptime)
    }

    /// Đưa một sự kiện vào `NodeClient` (theo hàng, không gọi lồng).
    func send(_ event: NodeClientEvent) {
        guard !stopped else { return }
        queue.append(event)
        guard !dispatching else { return }
        dispatch()
        onHandled?()
    }

    private func dispatch() {
        dispatching = true
        defer { dispatching = false }
        while !queue.isEmpty, !stopped {
            let next = queue.removeFirst()
            let effects = client.handle(next, now: Self.now)
            for effect in effects {
                perform(effect)
            }
        }
    }

    /// Dừng hẳn (thoát ứng dụng, đổi chế độ): huỷ mọi yêu cầu, hẹn giờ, Bonjour.
    func stop() {
        stopped = true
        refusals?.cancel()
        queue.removeAll()
        for task in requests.values { task.cancel() }
        requests.removeAll()
        for task in timers.values { task.cancel() }
        timers.removeAll()
        browser?.stop()
        browser = nil
        http.invalidate()
    }

    // MARK: - Hiệu ứng

    private func perform(_ effect: NodeClientEffect) {
        switch effect {
        case .browse:
            browse()
        case .request(let request):
            startRequest(request)
        case .openStream(let request):
            openStream(request)
        case .closeStream(let id), .cancelRequest(let id):
            requests.removeValue(forKey: id)?.cancel()
        case .setTimer(let timer, let delay):
            setTimer(timer, after: delay)
            // Cửa sổ máy con đếm "Thử lại sau … giây".
            if timer == .reconnect { onEffect?(effect) }
        case .cancelTimer(let timer):
            timers.removeValue(forKey: timer)?.cancel()
        default:
            onEffect?(effect)
        }
    }

    private func browse() {
        if browser == nil {
            let browser = NodeMasterBrowser(
                onFound: { [weak self] endpoint in
                    Task { @MainActor in self?.send(.masterFound(endpoint)) }
                },
                onLost: { [weak self] in
                    Task { @MainActor in self?.bonjourLost() }
                })
            self.browser = browser
        }
        browser?.start()
        if let endpoint = manualEndpoint {
            send(.masterFound(endpoint))
        }
    }

    /// Dùng địa chỉ nhập tay vừa thử được (bấm Nối): `NodeClient` đang tìm thì nối ngay.
    func useManual(_ endpoint: NodeMasterEndpoint?) {
        // TM.19: địa chỉ người trực gõ thì không so `addr` của câu chứng minh (đường VPN có thể đổi địa chỉ).
        manualEndpoint = endpoint.map { typed in
            var manual = typed
            manual.source = .manual
            return manual
        }
        if let endpoint = manualEndpoint {
            send(.masterFound(endpoint))
        }
    }

    /// Bonjour không còn thấy máy chủ nào. Có địa chỉ nhập tay thì vẫn giữ nó.
    private func bonjourLost() {
        guard manualEndpoint == nil else { return }
        send(.masterLost)
    }

    private func startRequest(_ request: NodeRequest) {
        let id = request.id
        let http = self.http
        // TM.14, mục 5.4: đường xa theo hạn của lõi; mạng nội bộ giữ như cũ.
        let timeout = client.link == .far ? NodeClient.requestTimeout(.far) : NodeHTTP.requestTimeout
        requests[id] = Task { [weak self] in
            let reply = await http.send(request, timeout: timeout)
            guard !Task.isCancelled, let self, self.requests.removeValue(forKey: id) != nil else { return }
            if let reply {
                self.send(.response(id, status: reply.status, headers: reply.headers, body: reply.body))
            } else {
                self.send(.requestFailed(id))
            }
        }
    }

    private func openStream(_ request: NodeRequest) {
        let id = request.id
        guard
            let urlRequest = NodeHTTP.urlRequest(
                endpoint: request.endpoint, method: request.method, path: request.path, headers: request.headers,
                body: request.body, timeout: NodeHTTP.streamTimeout)
        else {
            // Địa chỉ hỏng: báo lỗi sau lượt hiện tại để `NodeClient` hẹn nối lại.
            queue.append(.requestFailed(id))
            return
        }
        let exchange = http.open(urlRequest, maxPending: NodeStreamBacklog.defaultLimit)
        let logger = logger
        requests[id] = Task { [weak self] in
            guard let response = await exchange.head() else {
                exchange.cancel()
                self?.finish(id, with: .requestFailed(id))
                return
            }
            guard response.statusCode == 200 else {
                let body = await Self.readLimited(exchange.body, limit: NodeHTTP.rejectedBodyLimit)
                exchange.cancel()
                self?.finish(
                    id,
                    with: .response(
                        id, status: response.statusCode, headers: NodeHTTP.headers(of: response), body: body))
                return
            }
            guard let opened = self, opened.isLive(id) else {
                exchange.cancel()
                return
            }
            opened.send(.streamOpened(id))
            do {
                for try await chunk in exchange.body {
                    guard !Task.isCancelled, let self, self.isLive(id) else {
                        exchange.cancel()
                        return
                    }
                    self.send(.streamBytes(id, chunk))
                    exchange.consumed(chunk.count)
                }
            } catch is NodeStreamOverflow {
                // TM.7: luồng chính không theo kịp (máy con quá bận): đóng luồng, nối lại nhận cảnh hiện tại.
                logger.warning(
                    "Luồng sự kiện vượt trần \(NodeStreamBacklog.defaultLimit, privacy: .public) byte, nối lại")
            } catch {
                // Đứt mạng, hết giờ: như máy chủ đóng luồng.
            }
            self?.finish(id, with: .streamClosed(id))
        }
    }

    private func isLive(_ id: NodeRequestID) -> Bool {
        !Task.isCancelled && requests[id] != nil
    }

    private func finish(_ id: NodeRequestID, with event: NodeClientEvent) {
        guard !Task.isCancelled, requests.removeValue(forKey: id) != nil else { return }
        send(event)
    }

    private func setTimer(_ timer: NodeTimer, after delay: TimeInterval) {
        timers[timer]?.cancel()
        let seconds = delay.isFinite ? max(delay, 0) : 1
        // "Đổi đồng khung" (TM.7b): hẹn giờ áp cảnh cần đúng tới mili giây; hẹn giờ khác để hệ thống gộp.
        let tolerance: Duration? = timer == .apply ? .milliseconds(1) : nil
        timers[timer] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds), tolerance: tolerance)
            guard !Task.isCancelled, let self else { return }
            self.timers[timer] = nil
            self.send(.timerFired(timer))
        }
    }

    /// Đọc thân tới `limit` byte (trả lời bị từ chối của luồng), rồi thôi.
    nonisolated private static func readLimited(_ body: AsyncThrowingStream<Data, any Error>, limit: Int) async
        -> String
    {
        var data = Data()
        do {
            for try await chunk in body {
                data.append(chunk.prefix(max(limit - data.count, 0)))
                if data.count >= limit { break }
            }
        } catch {
            // Thân dở dang vẫn dùng được (lời báo lỗi ngắn).
        }
        return String(decoding: data, as: UTF8.self)
    }
}
