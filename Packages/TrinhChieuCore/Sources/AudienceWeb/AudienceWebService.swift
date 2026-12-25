import Foundation
import LocalWeb

extension AudienceRouter {
    /// Trả lời cho máy chủ web nội bộ của ứng dụng (TI.1 PR 3): trang hội chúng gắn cùng máy chủ với remote và trang
    /// phụ đề. Luồng SSE mở qua ``AudienceHub`` (đầy chỗ thì `503`); các đường khác trả một lần. `peerAddress` chỉ dùng
    /// cho lời nhắn (PR 4).
    public func reply(to request: HTTPRequest, peerAddress: String) async -> LocalWebReply {
        switch await respond(to: request, peerAddress: peerAddress) {
        case .full(let status, let headers, let body):
            return .full(status: status, headers: headers, body: body)
        case .eventStream(let headers, let lastEventID):
            switch await hub.subscribe(lastEventID: lastEventID) {
            case .full:
                let busy = Self.busy
                return .full(status: busy.status, headers: busy.headers, body: busy.body)
            case .subscribed(let id):
                let hub = hub
                // D21: kéo theo nhịp tầng mạng (không đệm thêm), để trần hàng đợi người xem có tác dụng.
                let retry = RetryGate()
                let chunks = AsyncStream<Data>(
                    unfolding: {
                        // Báo trình duyệt nối lại sau 2 giây khi mất kết nối.
                        if await retry.first() { return Data("retry: 2000\n\n".utf8) }
                        return await hub.nextMessage(id).map { Data($0.text.utf8) }
                    },
                    onCancel: { Task { await hub.unsubscribe(id) } })
                return .stream(headers: headers, chunks: chunks) {
                    await hub.unsubscribe(id)
                }
            }
        }
    }
}

/// Dòng `retry:` chỉ gửi một lần ở đầu luồng.
private actor RetryGate {
    private var sent = false

    func first() -> Bool {
        defer { sent = true }
        return !sent
    }
}
