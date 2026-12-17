import Foundation
import LiveCaption

extension CaptionWebRouter {
    /// Trả lời cho máy chủ web nội bộ của ứng dụng (TP.7 PR 2): trang phụ đề gắn cùng máy chủ với remote. Đường
    /// `/events` mở luồng SSE (đầy chỗ thì trả `503`); các đường khác trả một lần.
    public func reply(to request: HTTPRequest) async -> LocalWebReply {
        switch await respond(to: request) {
        case .full(let status, let headers, let body):
            return .full(status: status, headers: headers, body: body)
        case .eventStream(let headers, let language, let lastEventID):
            switch await hub.subscribe(language: language, lastEventID: lastEventID) {
            case .full:
                guard case .full(let status, let headers, let body) = Self.busy else {
                    return .full(status: 503, headers: Self.securityHeaders, body: Data())
                }
                return .full(status: status, headers: headers, body: body)
            case .subscribed(let subscription):
                let hub = hub
                let events = hub.events(subscription)
                let chunks = AsyncStream<Data> { continuation in
                    let task = Task {
                        // Báo trình duyệt nối lại sau 2 giây khi mất kết nối (mặc định của trình duyệt là 3).
                        continuation.yield(Data("retry: 2000\n\n".utf8))
                        for await event in events {
                            continuation.yield(Data(event.sse.utf8))
                        }
                        continuation.finish()
                    }
                    continuation.onTermination = { _ in task.cancel() }
                }
                return .stream(headers: headers, chunks: chunks) {
                    await hub.unsubscribe(subscription)
                }
            }
        }
    }

    /// Bộ đáp gọn để gắn vào `RemoteConnection.serve(other:)`.
    public var routes: @Sendable (HTTPRequest) async -> LocalWebReply? {
        { request in await self.reply(to: request) }
    }
}

/// Trạng thái trang điện thoại theo phiên dịch trên máy (TP.7 PR 2, mục 3a). Tắt quá ``endedAfter`` giây sau khi đã
/// chạy thì coi như buổi nhóm đã kết thúc; tắt ngắn (sửa micrô, đổi chiều) chỉ là tạm dừng.
public enum CaptionWebStatus {
    public static let endedAfter: TimeInterval = 15 * 60

    /// - Parameters:
    ///   - running: đang dịch (có phụ đề).
    ///   - resting: đang nghỉ dịch vì mục đang chiếu là bài hát.
    ///   - stoppedAt: lúc tắt gần nhất sau khi đã chạy; `nil` là chưa chạy lần nào.
    public static func status(running: Bool, resting: Bool, stoppedAt: Date?, now: Date) -> WebStatus {
        if running {
            return resting ? .paused : .live
        }
        guard let stoppedAt else {
            return .waiting
        }
        return now.timeIntervalSince(stoppedAt) >= endedAfter ? .ended : .paused
    }
}

/// Các câu lời gốc gần nhất cho người chọn "Lời gốc" (người khiếm thính). Giữ tối đa ``limit`` câu, câu cũ trước;
/// mỗi câu một id nên gửi lại cả danh sách không tạo dòng trùng.
public struct SourceLineBuffer: Sendable {
    public let limit: Int
    public private(set) var lines: [CaptionLine] = []

    public init(limit: Int = 30) {
        self.limit = max(1, limit)
    }

    /// Thêm một câu đã chốt. Câu rỗng bỏ qua; cùng id thì thay chữ (bộ gom câu sửa lại).
    public mutating func append(id: UUID, text: String, at date: Date) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let index = lines.firstIndex(where: { $0.id == id }) {
            lines[index].text = trimmed
            return
        }
        lines.append(CaptionLine(id: id, text: trimmed, origin: .passthrough, readyAt: date))
        if lines.count > limit {
            lines.removeFirst(lines.count - limit)
        }
    }

    public mutating func removeAll() {
        lines = []
    }
}
