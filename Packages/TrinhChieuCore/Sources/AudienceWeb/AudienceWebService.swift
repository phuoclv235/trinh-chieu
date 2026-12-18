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
                let messages = hub.messages(id)
                let chunks = AsyncStream<Data> { continuation in
                    let task = Task {
                        // Báo trình duyệt nối lại sau 2 giây khi mất kết nối.
                        continuation.yield(Data("retry: 2000\n\n".utf8))
                        for await message in messages {
                            continuation.yield(Data(message.text.utf8))
                        }
                        continuation.finish()
                    }
                    continuation.onTermination = { _ in task.cancel() }
                }
                return .stream(headers: headers, chunks: chunks) {
                    await hub.unsubscribe(id)
                }
            }
        }
    }
}
