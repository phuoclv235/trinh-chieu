import Foundation
import LiveCaption

/// Phát phụ đề tới các trang điện thoại (TP.7): so ảnh chụp khung phụ đề mới với cái trước theo `CaptionLine.id`, sinh
/// sự kiện `line`, `revise`, `status`, giữ lịch sử có trần cho người vào sau và nối lại bằng `Last-Event-ID`.
///
/// Độ bền: không bao giờ ném lỗi ra ngoài; mọi bộ đệm có trần (lịch sử, sự kiện gần đây, hàng đợi mỗi người xem,
/// số người xem); không giữ tham chiếu tới `CaptionSession`. Người xem chậm không làm phình bộ nhớ hay chậm người khác:
/// hàng đợi quá `maxQueue` thì bỏ cả hàng và thay bằng một `resync`.
public actor CaptionBroadcastHub {
    public struct Limits: Sendable, Hashable {
        /// Số người xem tối đa (kẹp 50...1.000).
        public var maxViewers: Int
        /// Hàng đợi tối đa của một người xem.
        public var maxQueue: Int
        /// Số dòng giữ mỗi ngôn ngữ.
        public var history: Int
        /// Số dòng gửi cho người mới vào.
        public var resyncLines: Int
        /// Số sự kiện gần đây giữ để nối lại bằng `Last-Event-ID`.
        public var replay: Int
        /// Không có gì gửi trong chừng này giây thì gửi một dòng giữ kết nối.
        public var keepAlive: TimeInterval

        public static let viewerRange = 50...1_000

        public init(
            maxViewers: Int = 300, maxQueue: Int = 64, history: Int = 200, resyncLines: Int = 30, replay: Int = 256,
            keepAlive: TimeInterval = 15
        ) {
            self.maxViewers = min(max(maxViewers, Self.viewerRange.lowerBound), Self.viewerRange.upperBound)
            self.maxQueue = max(maxQueue, 1)
            self.history = max(history, 1)
            self.resyncLines = min(max(resyncLines, 1), self.history)
            self.replay = max(replay, 1)
            self.keepAlive = keepAlive.isFinite && keepAlive > 0 ? keepAlive : 15
        }
    }

    /// Một người xem đang nối.
    public struct Subscription: Sendable, Hashable {
        public let id: Int
        public let language: WebLanguage
    }

    public enum SubscribeResult: Sendable, Hashable {
        case subscribed(Subscription)
        /// Đã đủ người xem: trang báo "Đang đông, thử lại sau ít phút" (HTTP 503).
        case full
    }

    /// Trạng thái của một ngôn ngữ.
    struct Channel {
        /// Lịch sử dòng (tối đa `limits.history`), dòng cũ trước.
        var lines: [WebLine] = []
        /// Sự kiện gần đây (tối đa `limits.replay`) để nối lại bằng `Last-Event-ID`.
        var recent: [WebEvent] = []
        var sequence = 0
    }

    final class Viewer {
        let language: WebLanguage
        var queue: [WebEvent] = []
        var waiter: CheckedContinuation<WebEvent?, Never>?
        var lastSent: Date
        var closed = false

        init(language: WebLanguage, now: Date) {
            self.language = language
            lastSent = now
        }
    }

    public let limits: Limits
    private let clock: any CaptionClock
    private var channels: [WebLanguage: Channel] = [:]
    private var viewers: [Int: Viewer] = [:]
    private var nextViewer = 0
    public private(set) var status = WebStatus.waiting
    private var church: String?
    private var service: String?
    /// `resync` dựng gần nhất của mỗi ngôn ngữ: nhiều người xem chậm tràn cùng lúc thì chỉ mã hoá JSON một lần.
    private var resyncCache: [WebLanguage: WebEvent] = [:]

    public init(limits: Limits = Limits(), clock: any CaptionClock = SystemCaptionClock()) {
        self.limits = limits
        self.clock = clock
    }

    // MARK: - Vào

    /// Khung phụ đề mới của `CaptionSession`. Ngôn ngữ ngoài `vi`, `en` bị bỏ qua.
    public func update(frame: CaptionFrame) {
        for (language, lines) in frame.lines {
            guard let web = WebLanguage(language) else {
                continue
            }
            apply(lines, to: web)
        }
    }

    /// Các câu lời gốc gần nhất (ảnh chụp, dòng cũ trước), cho người xem chọn "Lời gốc".
    public func update(original lines: [CaptionLine]) {
        apply(lines, to: .source)
    }

    public func setStatus(_ status: WebStatus) {
        guard status != self.status else {
            return
        }
        self.status = status
        let data = WebJSON.encode(StatusPayload(state: status))
        for language in WebLanguage.allCases {
            publish(.status, data: data, to: language)
        }
    }

    /// Tên Hội Thánh và buổi nhóm ở đầu trang. Người đang xem nhận ở lần `resync` sau; người mới vào nhận ngay.
    public func setTitle(church: String?, service: String?) {
        self.church = church.map { String($0.prefix(120)) }
        self.service = service.map { String($0.prefix(120)) }
        resyncCache = [:]
    }

    /// Xoá lịch sử (bắt đầu phiên dịch mới). Người đang xem nhận `resync` rỗng.
    public func reset() {
        for language in WebLanguage.allCases {
            var channel = channels[language] ?? Channel()
            channel.lines = []
            channel.recent = []
            // Chừa một số trống: người nối lại bằng số cũ rơi ra ngoài bộ đệm và nhận `resync` rỗng.
            channel.sequence += 1
            channels[language] = channel
            for viewer in viewers.values where viewer.language == language {
                enqueue(resyncEvent(language), to: viewer, replacing: true)
            }
        }
    }

    // MARK: - Người xem

    /// Nối một người xem. Có `lastEventID` còn trong bộ đệm thì gửi tiếp từ sau nó; không thì bắt đầu bằng `resync`.
    public func subscribe(language: WebLanguage, lastEventID: Int? = nil) -> SubscribeResult {
        guard viewers.count < limits.maxViewers else {
            return .full
        }
        let viewer = Viewer(language: language, now: clock.now)
        nextViewer += 1
        viewers[nextViewer] = viewer
        let channel = channels[language] ?? Channel()
        let oldest = channel.recent.first?.sequence ?? (channel.sequence + 1)
        if let lastEventID, lastEventID >= oldest - 1, lastEventID <= channel.sequence {
            viewer.queue = channel.recent.filter { $0.sequence > lastEventID }
        } else {
            viewer.queue = [resyncEvent(language)]
        }
        return .subscribed(Subscription(id: nextViewer, language: language))
    }

    /// Kết nối đóng. Gọi nhiều lần không sao.
    public func unsubscribe(_ subscription: Subscription) {
        guard let viewer = viewers.removeValue(forKey: subscription.id) else {
            return
        }
        viewer.closed = true
        viewer.queue = []
        if let waiter = viewer.waiter {
            viewer.waiter = nil
            waiter.resume(returning: nil)
        }
    }

    /// Trang tắt (D4, dò lỗi 25/12): đóng luồng của mọi người xem để kết nối không treo im lặng giữ chỗ trong trần, và
    /// trang trên điện thoại tự nối lại khi bật trang lại.
    public func closeAll() {
        for (id, viewer) in viewers.sorted(by: { $0.key < $1.key }) {
            unsubscribe(Subscription(id: id, language: viewer.language))
        }
    }

    /// Sự kiện kế tiếp cho người xem; chờ nếu chưa có. `nil` khi đã huỷ đăng ký.
    public func next(_ subscription: Subscription) async -> WebEvent? {
        guard let viewer = viewers[subscription.id] else {
            return nil
        }
        if !viewer.queue.isEmpty {
            viewer.lastSent = clock.now
            return viewer.queue.removeFirst()
        }
        guard viewer.waiter == nil else {
            // Một người xem chỉ có một người đọc; lời gọi thứ hai kết thúc ngay.
            return nil
        }
        return await withCheckedContinuation { continuation in
            viewer.waiter = continuation
        }
    }

    /// Lấy hết sự kiện đang chờ mà không đợi (cho `caption-replay --sse` và test).
    public func takePending(_ subscription: Subscription) -> [WebEvent] {
        guard let viewer = viewers[subscription.id] else {
            return []
        }
        defer { viewer.queue = [] }
        return viewer.queue
    }

    /// Luồng sự kiện cho tầng mạng. Huỷ tác vụ đọc hoặc ngừng lặp thì huỷ đăng ký.
    public nonisolated func events(_ subscription: Subscription) -> AsyncStream<WebEvent> {
        AsyncStream { continuation in
            let task = Task {
                while let event = await self.next(subscription) {
                    continuation.yield(event)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await self.unsubscribe(subscription) }
            }
        }
    }

    /// Gửi dòng giữ kết nối cho người xem không nhận gì trong `limits.keepAlive` giây. Tầng mạng gọi định kỳ
    /// (`runKeepAlive()`); test gọi thẳng sau khi đẩy đồng hồ giả.
    public func sendKeepAlives() {
        let now = clock.now
        for viewer in viewers.values where viewer.queue.isEmpty {
            if now.timeIntervalSince(viewer.lastSent) >= limits.keepAlive {
                enqueue(.keepAlive, to: viewer, replacing: false)
            }
        }
    }

    /// Vòng gửi giữ kết nối, chạy tới khi tác vụ bị huỷ.
    public func runKeepAlive() async {
        while !Task.isCancelled {
            do {
                try await clock.sleep(for: limits.keepAlive / 3)
            } catch {
                return
            }
            sendKeepAlives()
        }
    }

    // MARK: - Đọc

    /// Số người xem theo ngôn ngữ, cho màn điều khiển.
    public func viewerCounts() -> [WebLanguage: Int] {
        var counts: [WebLanguage: Int] = [:]
        for viewer in viewers.values {
            counts[viewer.language, default: 0] += 1
        }
        return counts
    }

    public var viewerCount: Int { viewers.count }

    /// Trạng thái và các dòng cuối, cho `/state` và `resync`.
    public func snapshot(_ language: WebLanguage) -> WebSnapshot {
        let lines = channels[language]?.lines.suffix(limits.resyncLines) ?? []
        return WebSnapshot(state: status, lines: Array(lines), church: church, service: service)
    }

    /// Số thứ tự mới nhất của một ngôn ngữ (cho test).
    func latestSequence(_ language: WebLanguage) -> Int {
        channels[language]?.sequence ?? 0
    }

    /// Số sự kiện đang chờ của một người xem (cho test).
    func queuedCount(_ subscription: Subscription) -> Int {
        viewers[subscription.id]?.queue.count ?? 0
    }

    /// Tổng số phần tử đang giữ trong mọi bộ đệm (cho test trần bộ nhớ).
    func bufferedCount() -> Int {
        let channelCount = channels.values.reduce(0) { $0 + $1.lines.count + $1.recent.count }
        return channelCount + viewers.values.reduce(0) { $0 + $1.queue.count }
    }

    // MARK: - Bên trong

    private func apply(_ lines: [CaptionLine], to language: WebLanguage) {
        var channel = channels[language] ?? Channel()
        var events: [(WebEvent.Kind, String)] = []
        for line in lines {
            let web = WebLine(line)
            if let index = channel.lines.lastIndex(where: { $0.id == web.id }) {
                guard channel.lines[index].text != web.text else {
                    continue
                }
                channel.lines[index].text = web.text
                events.append((.revise, WebJSON.encode(RevisePayload(id: web.id, text: web.text))))
            } else {
                channel.lines.append(web)
                events.append((.line, WebJSON.encode(web)))
            }
        }
        if channel.lines.count > limits.history {
            channel.lines.removeFirst(channel.lines.count - limits.history)
        }
        channels[language] = channel
        for (kind, data) in events {
            publish(kind, data: data, to: language)
        }
    }

    private func publish(_ kind: WebEvent.Kind, data: String, to language: WebLanguage) {
        var channel = channels[language] ?? Channel()
        channel.sequence += 1
        let event = WebEvent(sequence: channel.sequence, kind: kind, data: data)
        channel.recent.append(event)
        if channel.recent.count > limits.replay {
            channel.recent.removeFirst(channel.recent.count - limits.replay)
        }
        channels[language] = channel
        for viewer in viewers.values where viewer.language == language {
            enqueue(event, to: viewer, replacing: false)
        }
    }

    private func enqueue(_ event: WebEvent, to viewer: Viewer, replacing: Bool) {
        guard !viewer.closed else {
            return
        }
        if let waiter = viewer.waiter {
            viewer.waiter = nil
            viewer.lastSent = clock.now
            waiter.resume(returning: event)
            return
        }
        if replacing {
            viewer.queue = [event]
        } else if viewer.queue.count >= limits.maxQueue {
            // Người xem chậm: bỏ cả hàng, gửi lại toàn bộ trạng thái một lần.
            viewer.queue = [resyncEvent(viewer.language)]
        } else {
            viewer.queue.append(event)
        }
    }

    private func resyncEvent(_ language: WebLanguage) -> WebEvent {
        let sequence = channels[language]?.sequence ?? 0
        if let cached = resyncCache[language], cached.sequence == sequence {
            return cached
        }
        let event = WebEvent(sequence: sequence, kind: .resync, data: WebJSON.encode(snapshot(language)))
        resyncCache[language] = event
        return event
    }
}
