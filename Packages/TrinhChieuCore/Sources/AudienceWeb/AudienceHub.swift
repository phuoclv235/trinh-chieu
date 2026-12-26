import Foundation
import LocalWeb

/// Phát ``AudienceState`` tới các điện thoại đang mở trang hội chúng (TI.1 mục 3.2) qua `SSEFanout`.
///
/// Gộp: các lần đổi cách nhau dưới ``coalesceWindow`` chỉ ra một sự kiện mang trạng thái cuối, để bấm trang liên tục
/// không thành hàng trăm sự kiện tới mọi người xem. `current` (cho `/live/state` và người mới vào) luôn là trạng thái
/// mới nhất, không chờ gộp. Độ bền: không ném lỗi; bộ đệm có trần (của `SSEFanout`).
public actor AudienceHub {
    /// Khoảng gộp các lần đổi trạng thái.
    public static let coalesceWindow: TimeInterval = 0.15
    public static let stateEvent = "state"
    public static let closedEvent = "closed"

    /// Giữ kết nối mỗi 15 giây bằng sự kiện `ping` mà trang nghe được (D2): trang báo mất kết nối sau 30 giây im lặng,
    /// nên tầng mạng phải gọi `sendKeepAlives` ít nhất mỗi 5 giây.
    public static let defaultLimits = SSEFanout.Limits(
        maxSubscribers: 300, maxQueue: 8, replay: 4, keepAlive: 15, keepAliveEvent: pingEvent)
    /// Tên sự kiện giữ kết nối của trang hội chúng.
    public static let pingEvent = "ping"

    private let fanout: SSEFanout
    /// Trần của luồng (số người xem, hàng đợi...).
    public nonisolated let limits: SSEFanout.Limits
    private let now: @Sendable () -> Date
    public private(set) var current = AudienceState.empty
    private var lastEmit: Date?
    private var dirty = false
    private var flushScheduled = false

    public init(
        limits: SSEFanout.Limits = AudienceHub.defaultLimits, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        fanout = SSEFanout(limits: limits, now: now)
        self.limits = limits
        self.now = now
    }

    /// D22: đổi số người xem tối đa khi trang đang bật.
    public func setMaxViewers(_ value: Int) async {
        await fanout.setMaxSubscribers(value)
    }

    /// Trạng thái mới. Bỏ qua khi `revision` không đổi.
    public func publish(_ state: AudienceState) async {
        guard state.revision != current.revision else {
            return
        }
        current = state
        await fanout.setSnapshot(state.json)
        let time = now()
        if let lastEmit, time.timeIntervalSince(lastEmit) < Self.coalesceWindow {
            dirty = true
            scheduleFlush(after: Self.coalesceWindow - time.timeIntervalSince(lastEmit))
            return
        }
        await emit()
    }

    /// Phát ngay trạng thái đang chờ gộp (nếu có).
    public func flush() async {
        guard dirty else {
            return
        }
        await emit()
    }

    public var viewerCount: Int {
        get async { await fanout.subscriberCount }
    }

    /// Nối một người xem. `.full` thì tầng mạng trả ``AudienceRouter/busy``.
    public func subscribe(lastEventID: Int?) async -> SSEFanout.SubscribeResult {
        await fanout.subscribe(lastEventID: lastEventID)
    }

    public func unsubscribe(_ id: Int) async {
        await fanout.unsubscribe(id)
    }

    /// Sự kiện kế tiếp của một người xem; chờ nếu chưa có, `nil` khi đã đóng.
    public func nextMessage(_ id: Int) async -> SSEMessage? {
        await fanout.next(id)
    }

    /// Luồng sự kiện của một người xem cho tầng mạng.
    public nonisolated func messages(_ id: Int) -> AsyncStream<SSEMessage> {
        fanout.messages(id)
    }

    /// Lấy hết sự kiện đang chờ mà không đợi (cho test và công cụ phát lại).
    public func takePending(_ id: Int) async -> [SSEMessage] {
        await fanout.takePending(id)
    }

    /// Gửi dòng giữ kết nối; tầng mạng gọi định kỳ.
    public func sendKeepAlives() async {
        await fanout.sendKeepAlives()
    }

    /// Trang tắt: gửi mọi người xem sự kiện cuối `closed` rồi đóng luồng.
    public func closeAll() async {
        dirty = false
        await fanout.closeAll(event: Self.closedEvent, data: "{}")
    }

    // MARK: - Bên trong

    private func emit() async {
        dirty = false
        lastEmit = now()
        await fanout.publish(event: Self.stateEvent, data: current.json)
    }

    private func scheduleFlush(after delay: TimeInterval) {
        guard !flushScheduled else {
            return
        }
        flushScheduled = true
        let nanoseconds = UInt64(max(0, min(delay, Self.coalesceWindow)) * 1_000_000_000)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: nanoseconds)
            await self?.timerFired()
        }
    }

    private func timerFired() async {
        flushScheduled = false
        await flush()
    }
}
