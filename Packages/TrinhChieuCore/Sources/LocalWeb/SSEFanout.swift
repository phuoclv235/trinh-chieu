import Foundation

/// Một sự kiện trên luồng `text/event-stream`.
public struct SSEMessage: Sendable, Hashable {
    /// Số thứ tự tăng dần của luồng; `resync` mang số của sự kiện mới nhất lúc dựng. 0 với dòng giữ kết nối.
    public var sequence: Int
    /// Tên sự kiện (`state`, `resync`, `revoked`...); rỗng với dòng giữ kết nối.
    public var event: String
    /// JSON một dòng.
    public var data: String
    /// Dòng giữ kết nối gửi thành sự kiện có tên này (không có `id`, không đổi `Last-Event-ID`) thay cho dòng chú
    /// thích. Trang web cần biết luồng còn sống (D2: trang hội chúng báo mất kết nối khi rảnh) dùng tên này, vì
    /// `EventSource` không báo dòng chú thích lên JavaScript.
    public var keepAliveEvent: String?

    public init(sequence: Int, event: String, data: String) {
        self.sequence = sequence
        self.event = event
        self.data = data
        keepAliveEvent = nil
    }

    public static let keepAlive = SSEMessage(sequence: 0, event: "", data: "")

    /// Dòng giữ kết nối dạng sự kiện tên `event` (xem `keepAliveEvent`).
    public static func keepAlive(event: String) -> SSEMessage {
        var message = SSEMessage.keepAlive
        message.keepAliveEvent = oneLine(event)
        return message
    }
    public static let resyncEvent = "resync"

    public var isKeepAlive: Bool { event.isEmpty }

    /// Văn bản đúng định dạng `text/event-stream`, kết thúc bằng một dòng trống. Ký tự xuống dòng trong `data` hay
    /// `event` bị thay bằng dấu cách để một sự kiện không thể bẻ thành hai.
    public var text: String {
        if isKeepAlive {
            if let name = keepAliveEvent, !name.isEmpty {
                return "event: \(name)\ndata: {}\n\n"
            }
            // giữ tiếng Việt: dòng chú thích của luồng SSE, trình duyệt không hiện
            return ": giữ kết nối\n\n"
        }
        return "id: \(sequence)\nevent: \(Self.oneLine(event))\ndata: \(Self.oneLine(data))\n\n"
    }

    static func oneLine(_ value: String) -> String {
        value.contains(where: \.isNewline) ? String(value.map { $0.isNewline ? " " : $0 }) : value
    }
}

/// Sự kiện đi kèm `resync` khi bỏ hàng (``SSEFanout/setSnapshot(_:companions:)``). `until`: quá mốc này thì không gửi
/// (lời mời nhận quyền đã hết hạn).
public struct SSECompanion: Sendable, Hashable {
    public var event: String
    public var data: String
    public var until: Date?

    public init(event: String, data: String, until: Date? = nil) {
        self.event = event
        self.data = data
        self.until = until
    }
}

/// Phát một luồng sự kiện SSE tới nhiều người nghe (giai đoạn 5, X1), dùng cho remote web; có thể dùng cho trang khác
/// cùng kiểu (trạng thái đẩy về, nối lại bằng `Last-Event-ID`).
///
/// Độ bền: không ném lỗi; mọi bộ đệm có trần (sự kiện gần đây, hàng đợi mỗi người nghe, số người nghe). Người nghe
/// chậm không làm phình bộ nhớ hay chậm người khác: hàng đợi đầy thì bỏ cả hàng, thay bằng một `resync` mang ảnh
/// chụp mới nhất (`setSnapshot`). Nối lại với số còn trong bộ đệm thì nhận tiếp không lặp, không sót.
public actor SSEFanout {
    public struct Limits: Sendable, Hashable {
        /// Số người nghe tối đa.
        public var maxSubscribers: Int
        /// Hàng đợi tối đa của một người nghe.
        public var maxQueue: Int
        /// Số sự kiện gần đây giữ để nối lại.
        public var replay: Int
        /// Không có gì gửi trong chừng này giây thì gửi một dòng giữ kết nối.
        public var keepAlive: TimeInterval
        /// Tên sự kiện cho dòng giữ kết nối; `nil` là dòng chú thích (xem `SSEMessage.keepAliveEvent`).
        public var keepAliveEvent: String?
        /// Số thứ tự trước sự kiện đầu (D26). Ứng dụng đặt ``SSEFanout/launchSequenceBase(now:)`` để số của lần mở này
        /// luôn lớn hơn mọi số trang còn giữ từ lần mở trước, nên trang cũ nối lại nhận `resync` chứ không nhận nhầm
        /// phần nối tiếp. Test để 0.
        public var firstSequence: Int

        public init(
            maxSubscribers: Int = 16, maxQueue: Int = 32, replay: Int = 64, keepAlive: TimeInterval = 15,
            keepAliveEvent: String? = nil, firstSequence: Int = 0
        ) {
            self.firstSequence = max(0, firstSequence)
            self.maxSubscribers = max(maxSubscribers, 1)
            self.maxQueue = max(maxQueue, 1)
            self.replay = max(replay, 1)
            self.keepAlive = keepAlive.isFinite && keepAlive > 0 ? keepAlive : 15
            self.keepAliveEvent = keepAliveEvent.flatMap { $0.isEmpty ? nil : $0 }
        }
    }

    public enum SubscribeResult: Sendable, Hashable {
        case subscribed(Int)
        /// Đã đủ người nghe (HTTP 503).
        case full
    }

    final class Listener {
        var queue: [SSEMessage] = []
        var waiter: CheckedContinuation<SSEMessage?, Never>?
        var lastSent: Date
        var closed = false
        /// Gửi xong hàng đợi thì đóng (sự kiện cuối như `revoked`).
        var closeAfterQueue = false

        init(now: Date) {
            lastSent = now
        }
    }

    public private(set) var limits: Limits
    private let now: @Sendable () -> Date
    private var listeners: [Int: Listener] = [:]
    private var nextID = 0
    private var sequence = 0
    private var recent: [SSEMessage] = []
    private var snapshot = "{}"
    /// Sự kiện đi kèm ngay sau `resync` khi bỏ hàng (C6, TM.19 mục 5): trạng thái ngoài ảnh chụp.
    private var companions: [SSECompanion] = []
    /// Trần số sự kiện kèm.
    public static let maxCompanions = 8

    /// D22: đổi trần số người nghe khi đang chạy. Người đang nghe vượt trần mới vẫn giữ; chỉ người mới bị chặn.
    public func setMaxSubscribers(_ value: Int) {
        limits.maxSubscribers = max(value, 1)
    }

    public init(limits: Limits = Limits(), now: @escaping @Sendable () -> Date = { Date() }) {
        self.limits = limits
        self.now = now
        sequence = limits.firstSequence
    }

    // MARK: - Phát

    /// Ảnh chụp trạng thái cho `resync` (người mới vào, nối lại quá cũ, người nghe chậm). Không phát gì.
    /// Không có sự kiện kèm (bỏ các sự kiện kèm đã đặt trước đó).
    public func setSnapshot(_ data: String) {
        snapshot = data
        companions = []
    }

    /// Như trên, kèm các sự kiện (tối đa ``maxCompanions``, theo thứ tự) đi ngay sau `resync` khi một người nghe chậm bị
    /// bỏ hàng. Sự kiện kèm mang cùng số thứ tự với `resync` và không vào bộ đệm nối lại, nên `Last-Event-ID` không
    /// lệch. Người mới vào hay nối lại quá cũ chỉ nhận `resync` như cũ (bên gọi tự gửi lời chào).
    public func setSnapshot(_ data: String, companions: [SSECompanion]) {
        snapshot = data
        self.companions = Array(companions.prefix(Self.maxCompanions))
    }

    /// Phát một sự kiện tới mọi người nghe; trả số thứ tự của nó.
    @discardableResult
    public func publish(event: String, data: String) -> Int {
        sequence += 1
        let message = SSEMessage(sequence: sequence, event: event, data: data)
        recent.append(message)
        if recent.count > limits.replay {
            recent.removeFirst(recent.count - limits.replay)
        }
        for listener in listeners.values {
            enqueue(message, to: listener)
        }
        return sequence
    }

    /// Phát một sự kiện mà chỉ bản mới nhất có nghĩa (TM.11): bản cùng tên còn chờ gửi hay còn trong bộ đệm nối lại bị bỏ,
    /// nên người nghe chậm không ứ hàng và sự kiện dày (nhịp mỗi giây) không đẩy sự kiện khác khỏi bộ đệm.
    @discardableResult
    public func publishLatest(event: String, data: String) -> Int {
        recent.removeAll { $0.event == event }
        for listener in listeners.values {
            listener.queue.removeAll { $0.event == event }
        }
        return publish(event: event, data: data)
    }

    /// Gửi riêng một người nghe một sự kiện cuối (như `revoked`) rồi đóng luồng của họ. Không vào bộ đệm nối lại.
    public func sendFinal(event: String, data: String, to id: Int) {
        guard let listener = listeners[id], !listener.closed else {
            return
        }
        listener.queue = [SSEMessage(sequence: sequence, event: event, data: data)]
        listener.closeAfterQueue = true
        if let waiter = listener.waiter {
            listener.waiter = nil
            listener.lastSent = now()
            waiter.resume(returning: listener.queue.removeFirst())
        }
    }

    /// Gửi mọi người nghe một sự kiện cuối rồi đóng luồng của họ (trang tắt). Không vào bộ đệm nối lại.
    public func closeAll(event: String, data: String) {
        for id in listeners.keys.sorted() {
            sendFinal(event: event, data: data, to: id)
        }
    }

    // MARK: - Người nghe

    /// Nối một người nghe. `lastEventID` còn trong bộ đệm thì gửi tiếp từ sau nó; không thì bắt đầu bằng `resync`.
    public func subscribe(lastEventID: Int? = nil) -> SubscribeResult {
        guard listeners.count < limits.maxSubscribers else {
            return .full
        }
        let listener = Listener(now: now())
        nextID += 1
        listeners[nextID] = listener
        let oldest = recent.first?.sequence ?? (sequence + 1)
        if let lastEventID, lastEventID >= oldest - 1, lastEventID <= sequence {
            listener.queue = recent.filter { $0.sequence > lastEventID }
        } else {
            listener.queue = [resync()]
        }
        return .subscribed(nextID)
    }

    /// Kết nối đóng. Gọi nhiều lần không sao.
    public func unsubscribe(_ id: Int) {
        guard let listener = listeners.removeValue(forKey: id) else {
            return
        }
        listener.closed = true
        listener.queue = []
        if let waiter = listener.waiter {
            listener.waiter = nil
            waiter.resume(returning: nil)
        }
    }

    /// Sự kiện kế tiếp; chờ nếu chưa có. `nil` khi đã huỷ đăng ký hoặc sau sự kiện cuối.
    public func next(_ id: Int) async -> SSEMessage? {
        guard let listener = listeners[id] else {
            return nil
        }
        if !listener.queue.isEmpty {
            listener.lastSent = now()
            return listener.queue.removeFirst()
        }
        if listener.closeAfterQueue {
            unsubscribe(id)
            return nil
        }
        guard listener.waiter == nil else {
            // Một người nghe chỉ có một người đọc; lời gọi thứ hai kết thúc ngay.
            return nil
        }
        return await withCheckedContinuation { continuation in
            listener.waiter = continuation
        }
    }

    /// Lấy hết sự kiện đang chờ mà không đợi (cho công cụ phát lại và test).
    public func takePending(_ id: Int) -> [SSEMessage] {
        guard let listener = listeners[id] else {
            return []
        }
        defer { listener.queue = [] }
        if !listener.queue.isEmpty {
            // Như `next`: vừa gửi đi, dòng giữ kết nối chỉ cần sau `keepAlive` giây im lặng nữa.
            listener.lastSent = now()
        }
        return listener.queue
    }

    /// Luồng sự kiện cho tầng mạng. Huỷ tác vụ đọc thì huỷ đăng ký; ngừng lặp thì bên gọi tự `unsubscribe`.
    ///
    /// D21: luồng kéo theo nhịp người đọc (chỉ lấy sự kiện kế khi tầng mạng gửi xong sự kiện trước), nên trần hàng đợi
    /// của người nghe có tác dụng: mạng chậm thì hàng đợi đầy và người nghe nhận `resync`, không ứ trong bộ đệm luồng.
    public nonisolated func messages(_ id: Int) -> AsyncStream<SSEMessage> {
        AsyncStream(
            unfolding: { await self.next(id) },
            onCancel: { Task { await self.unsubscribe(id) } })
    }

    /// Gửi dòng giữ kết nối cho người nghe không nhận gì trong `limits.keepAlive` giây.
    public func sendKeepAlives() {
        let current = now()
        for listener in listeners.values where listener.queue.isEmpty && !listener.closeAfterQueue {
            if current.timeIntervalSince(listener.lastSent) >= limits.keepAlive {
                enqueue(limits.keepAliveEvent.map { SSEMessage.keepAlive(event: $0) } ?? .keepAlive, to: listener)
            }
        }
    }

    public var subscriberCount: Int { listeners.count }

    /// Số thứ tự khởi đầu cho một lần mở ứng dụng: mili giây kể từ 2026 (luôn tăng giữa các lần mở; 2^53 còn xa).
    public static func launchSequenceBase(now: Date = Date()) -> Int {
        let since = now.timeIntervalSince(Date(timeIntervalSince1970: 1_767_225_600))
        guard since.isFinite, since > 0 else { return 0 }
        return Int(min(since, 1e12) * 1_000)
    }

    /// Số thứ tự mới nhất.
    public var latestSequence: Int { sequence }

    /// Số sự kiện đang chờ của một người nghe (cho test).
    func queuedCount(_ id: Int) -> Int {
        listeners[id]?.queue.count ?? 0
    }

    /// Người nghe đang chờ trong `next` (cho test).
    func isWaiting(_ id: Int) -> Bool {
        listeners[id]?.waiter != nil
    }

    // MARK: - Bên trong

    private func enqueue(_ message: SSEMessage, to listener: Listener) {
        guard !listener.closed, !listener.closeAfterQueue else {
            return
        }
        if let waiter = listener.waiter {
            listener.waiter = nil
            listener.lastSent = now()
            waiter.resume(returning: message)
            return
        }
        if listener.queue.count >= limits.maxQueue {
            // Người nghe chậm: bỏ cả hàng, gửi lại toàn bộ trạng thái một lần, kèm trạng thái ngoài ảnh chụp. Tin vừa tới
            // (`message`) đã có trong trạng thái đó nên không xếp thêm.
            let current = now()
            let kept = companions.filter { $0.until.map { current < $0 } ?? true }
            listener.queue =
                [resync()] + kept.map { SSEMessage(sequence: sequence, event: $0.event, data: $0.data) }
        } else {
            listener.queue.append(message)
        }
    }

    private func resync() -> SSEMessage {
        SSEMessage(sequence: sequence, event: SSEMessage.resyncEvent, data: snapshot)
    }
}
