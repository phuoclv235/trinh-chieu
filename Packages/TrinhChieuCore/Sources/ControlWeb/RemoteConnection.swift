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
    /// Yêu cầu trên kết nối này đã xác thực là của thiết bị `device` (TM.14): tầng mạng chuyển kết nối ở dải VPN sang
    /// trần theo thiết bị. `false` khi thiết bị đã đủ kết nối.
    func identify(device: String) async -> Bool
    /// Địa chỉ phía máy này của kết nối (TM.19: máy chủ ký địa chỉ này trong câu chứng minh); `nil` khi không biết.
    var localAddress: String? { get }
}

extension WebTransport {
    public func identify(device: String) async -> Bool { true }
    public var localAddress: String? { nil }
}

/// Phục vụ một kết nối của máy chủ web nội bộ (giai đoạn 5, X3), phần không đụng mạng: đọc một yêu cầu có trần và
/// hạn giờ, chuyển đường `/remote/…` cho ``ControlWebRouter``, ghi trả lời hay giữ luồng SSE tới khi luồng dừng hoặc
/// máy kia đi. Mỗi kết nối một yêu cầu. Không ném lỗi: yêu cầu hỏng trả mã HTTP rồi đóng.
public enum RemoteConnection {
    /// Trả lời các đường không phải remote (trang phụ đề trên điện thoại TP.7 PR 2, trang hội chúng TI.1); `nil` là
    /// `404`. `RemotePeer` là máy gọi (đã tính `origin`): trang hội chúng băm địa chỉ để chặn gửi lời nhắn dồn (TI.1
    /// PR 4), không lưu địa chỉ thô.
    public typealias OtherRoutes = @Sendable (HTTPRequest, RemotePeer) async -> LocalWebReply?

    /// Kết quả của một kết nối, cho nhật ký và test (không mang đường dẫn hay mã thiết bị).
    public enum Outcome: Sendable, Hashable {
        /// Đã trả một lần với mã này.
        case answered(Int)
        /// Đã giữ luồng SSE rồi đóng.
        case streamed
        /// Máy kia đóng hoặc hết giờ trước khi gửi xong yêu cầu.
        case abandoned
        /// Máy ở dải VPN xin đường ngoài máy con (TM.14): đã trả `403` thân rỗng.
        case refused
    }

    /// Đường do tầng khác giữ trọn kết nối (máy con `/node/…`, TM.5). ``OtherRoutes`` không đủ cho máy con: bộ đọc
    /// kẹp thân ở 4 KB trước khi biết đường (máy con gửi báo cáo tới 64 KB), luồng `LocalWebReply.stream` luôn là `200`
    /// không `Content-Length` (tệp media cần `206`, `Content-Range`, `Content-Length` và hãm tốc độ theo từng lần ghi),
    /// và không có địa chỉ máy gọi. `serve` ghi trả lời; ``RemoteConnection`` đóng kết nối sau khi nó xong.
    /// `maxBody` là trần thân của các đường này (bộ đọc vẫn kẹp ở `HTTPRequestParser.maxBodyLimit`); đường khác giữ
    /// trần `HTTPRequestParser.remoteBodyLimit` như cũ.
    public struct Takeover: Sendable {
        public var maxBody: Int
        public var handles: @Sendable (String) -> Bool
        public var serve: @Sendable (HTTPRequest, RemotePeer, any WebTransport) async -> Outcome

        public init(
            maxBody: Int,
            handles: @escaping @Sendable (String) -> Bool,
            serve: @escaping @Sendable (HTTPRequest, RemotePeer, any WebTransport) async -> Outcome
        ) {
            self.maxBody = maxBody
            self.handles = handles
            self.serve = serve
        }
    }

    /// `router` `nil`: remote web đang tắt (máy chủ chỉ mở cho máy con), đường `/remote/…` trả `404`.
    ///
    /// `access` (TM.14): dải VPN được nối vào đường máy con. Máy gọi ở dải đó chỉ tới được `takeover` (mọi đường khác
    /// `403` thân rỗng rồi đóng); không có `takeover` thì đóng ngay như máy lạ. Mặc định tắt: như trước TM.14.
    public static func serve(
        _ transport: some WebTransport, peer: RemotePeer, router: ControlWebRouter?,
        policy: ConnectionPolicy = .standard, other: OtherRoutes? = nil, takeover: Takeover? = nil,
        access: RemoteAccess = .off
    ) async -> Outcome {
        var peer = peer
        peer.origin = PeerPolicy.origin(peer.address, access: access)
        // Máy ngoài mạng nội bộ: đóng ngay, không đọc gì (mục 2.3 bước 5).
        guard peer.origin == .local || (peer.origin == .remote && takeover != nil) else {
            await transport.close()
            return .abandoned
        }
        let deadline = Task {
            try? await Task.sleep(nanoseconds: UInt64(max(policy.headerTimeout, 0.1) * 1_000_000_000))
            if !Task.isCancelled {
                await transport.close()
            }
        }
        let parsed = await read(
            transport, maxBody: max(HTTPRequestParser.remoteBodyLimit, takeover?.maxBody ?? 0))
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
            if let takeover, takeover.handles(request.path) {
                let outcome = await takeover.serve(request, peer, transport)
                await transport.close()
                return outcome
            }
            guard peer.origin == .local else {
                _ = await answer(transport, status: 403, headers: ControlWebRouter.securityHeaders, body: Data())
                return .refused
            }
            // Bộ đọc có thể đã nhận thân lớn hơn cho đường của `takeover`: đường khác giữ trần cũ.
            guard request.body.count <= HTTPRequestParser.remoteBodyLimit else {
                return await answer(transport, status: 413, headers: ControlWebRouter.securityHeaders, body: Data())
            }
            // Remote tắt (chỉ trang phụ đề hay máy con đang mở): đường `/remote/…` cũng là 404.
            guard let router, ControlWebRouter.handles(request.path) else {
                switch await other?(request, peer) {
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
    static func read(
        _ transport: some WebTransport, maxBody: Int = HTTPRequestParser.remoteBodyLimit
    ) async -> HTTPRequestParser.Result? {
        var parser = HTTPRequestParser(maxBody: maxBody)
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
