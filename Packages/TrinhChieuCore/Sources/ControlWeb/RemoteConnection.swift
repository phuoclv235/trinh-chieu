import Foundation
import LocalWeb

/// Đường truyền của một kết nối, do tầng mạng của ứng dụng cung cấp (`NWConnection`); test dùng bản giả.
public protocol WebTransport: Sendable {
    /// Đọc tiếp tối đa `maximum` byte; `nil` khi kết nối đã đóng hay lỗi.
    func receive(maximum: Int) async -> [UInt8]?
    /// Ghi; `false` khi không ghi được (máy kia đã đi), bên gọi thôi ghi tiếp.
    func send(_ data: Data) async -> Bool
    /// Đóng kết nối. Gọi nhiều lần không sao; một lần `receive` đang chờ phải trả `nil`.
    func close() async
}

/// Phục vụ một kết nối của máy chủ web nội bộ (giai đoạn 5, X3), phần không đụng mạng: đọc một yêu cầu có trần và
/// hạn giờ, chuyển đường `/remote/…` cho ``ControlWebRouter``, ghi trả lời hay giữ luồng SSE tới khi luồng dừng hoặc
/// máy kia đi. Mỗi kết nối một yêu cầu. Không ném lỗi: yêu cầu hỏng trả mã HTTP rồi đóng.
public enum RemoteConnection {
    /// Trả lời các đường không phải remote (trang phụ đề trên điện thoại, TP.7 PR 2); `nil` là `404`.
    public typealias OtherRoutes = @Sendable (HTTPRequest) async -> LocalWebReply?

    /// Kết quả của một kết nối, cho nhật ký và test (không mang đường dẫn hay mã thiết bị).
    public enum Outcome: Sendable, Hashable {
        /// Đã trả một lần với mã này.
        case answered(Int)
        /// Đã giữ luồng SSE rồi đóng.
        case streamed
        /// Máy kia đóng hoặc hết giờ trước khi gửi xong yêu cầu.
        case abandoned
    }

    public static func serve(
        _ transport: some WebTransport, peer: RemotePeer, router: ControlWebRouter?,
        policy: ConnectionPolicy = .standard, other: OtherRoutes? = nil
    ) async -> Outcome {
        // Máy ngoài mạng nội bộ: đóng ngay, không đọc gì (mục 2.3 bước 5).
        guard PeerPolicy.isLocal(peer.address) else {
            await transport.close()
            return .abandoned
        }
        let deadline = Task {
            try? await Task.sleep(nanoseconds: UInt64(max(policy.headerTimeout, 0.1) * 1_000_000_000))
            if !Task.isCancelled {
                await transport.close()
            }
        }
        let parsed = await read(transport)
        deadline.cancel()
        switch parsed {
        case nil:
            await transport.close()
            return .abandoned
        case .reject(let status)?:
            return await answer(transport, status: status, headers: ControlWebRouter.securityHeaders, body: Data())
        case .needMore?:
            await transport.close()
            return .abandoned
        case .request(let request)?:
            // Remote tắt (chỉ trang phụ đề đang mở): đường `/remote/…` cũng là 404.
            guard let router, ControlWebRouter.handles(request.path) else {
                switch await other?(request) {
                case .full(let status, let headers, let body)?:
                    return await answer(transport, status: status, headers: headers, body: body)
                case .stream(let headers, let chunks, let onClose)?:
                    await stream(transport, headers: headers, chunks: chunks)
                    await onClose()
                    return .streamed
                case nil:
                    break
                }
                let body = Data("{\"error\":\"not-found\"}".utf8)
                var headers = ControlWebRouter.securityHeaders
                headers["Content-Type"] = "application/json; charset=utf-8"
                return await answer(transport, status: 404, headers: headers, body: body)
            }
            switch await router.respond(to: request, from: peer) {
            case .full(let status, let headers, let body):
                return await answer(transport, status: status, headers: headers, body: body)
            case .eventStream(let headers, let subscription):
                await stream(transport, headers: headers, subscription: subscription, hub: router.hub)
                return .streamed
            }
        }
    }

    /// Đọc tới khi có một yêu cầu đủ, bị từ chối, hay kết nối đóng (`nil`).
    static func read(_ transport: some WebTransport) async -> HTTPRequestParser.Result? {
        var parser = HTTPRequestParser(maxBody: HTTPRequestParser.remoteBodyLimit)
        while let bytes = await transport.receive(maximum: 8_192) {
            guard !bytes.isEmpty else {
                continue
            }
            let result = parser.feed(bytes)
            if result != .needMore {
                return result
            }
        }
        return nil
    }

    static func answer(
        _ transport: some WebTransport, status: Int, headers: [String: String], body: Data
    ) async -> Outcome {
        _ = await transport.send(HTTPHead.full(status: status, headers: headers, body: body))
        await transport.close()
        return .answered(status)
    }

    /// Giữ luồng của trang khác: ghi phần đầu rồi từng khúc; ghi lỗi hay luồng dừng thì đóng. Bên gọi trả chỗ.
    static func stream(_ transport: some WebTransport, headers: [String: String], chunks: AsyncStream<Data>) async {
        if await transport.send(HTTPHead.data(status: 200, headers: headers, contentLength: nil)) {
            for await chunk in chunks {
                guard await transport.send(chunk) else {
                    break
                }
            }
        }
        await transport.close()
    }

    /// Giữ luồng SSE: ghi phần đầu rồi từng sự kiện; ghi lỗi (máy kia đi) hay luồng dừng (`revoked`) thì huỷ đăng ký
    /// và đóng.
    static func stream(
        _ transport: some WebTransport, headers: [String: String], subscription: RemoteHub.Subscription,
        hub: RemoteHub
    ) async {
        if await transport.send(HTTPHead.data(status: 200, headers: headers, contentLength: nil)) {
            for await message in await hub.messages(subscription) {
                guard await transport.send(Data(message.text.utf8)) else {
                    break
                }
            }
        }
        await hub.unsubscribe(subscription)
        await transport.close()
    }
}
