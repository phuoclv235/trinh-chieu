import CoreModel
import Foundation
import NodeSync

/// Khung còn nén của một Nguồn vào chờ tới mốc trên máy con (TM.16): bọc `NodeInputPlayoutQueue` (lõi) và bộ giải nén
/// trong một hàng đợi riêng. ``NodeInputLink`` đưa bản ghi vào, hàng đợi tự thức để giải nén sớm hơn mốc 80 ms, lõi dựng
/// hình trình đúng mốc (``NodeInputFrameSource``). Mất luồng thì phần đã nhận trình nốt rồi mới đứng hình.
///
/// Độ trễ phát 0 (mạng nội bộ): bản ghi giải nén ngay trong ``receive(_:)`` như trước TM.16, không hẹn giờ.
final class NodeInputPlayout: @unchecked Sendable {
    struct Outcome: Sendable {
        /// Giải nén lỗi 3 khung liền: đóng luồng, nối lại.
        var isBroken = false
        /// Đã bỏ khung khoá: mở lại đường để nhận khung khoá ngay.
        var needsKeyFrame = false
        /// Khung vừa trễ mốc quá mức.
        var stalled = false
    }

    /// Đang nhận gì (TM.17), cho báo cáo của máy đường xa.
    struct Received: Sendable, Equatable {
        /// Theo bản ghi cấu hình gần nhất; `nil` khi chưa có.
        var height: Int?
        /// Số khung không trình vì tới muộn, từ lúc mở luồng.
        var lateFrames = 0
    }

    private let lock = NSLock()
    private var current = Received()

    /// Đọc từ luồng bất kỳ.
    var received: Received { lock.withLock { current } }

    private let queue: DispatchQueue
    private let decoder: NodeInputDecoder
    // Từ đây xuống chỉ chạm trên `queue`.
    private var waiting: NodeInputPlayoutQueue
    private var clock: NodePlayoutClock
    private var health = NodeInputStreamHealth(now: 0)
    private var isBroken = false
    private var needsKeyFrame = false
    private var reportedStalls = 0
    private var isStopped = false
    private var wakeAt: TimeInterval?
    private var wakeID = 0

    init(id: InputSourceID, decoder: NodeInputDecoder, clock: NodePlayoutClock, offsetMs: Int) {
        queue = DispatchQueue(label: "app.trinhchieu.node.playout.\(id.rawValue)", qos: .userInitiated)
        self.decoder = decoder
        self.clock = clock
        waiting = NodeInputPlayoutQueue(offsetMs: offsetMs)
    }

    /// Một bản ghi vừa nhận (tác vụ mạng của ``NodeInputLink``, không bao giờ trên luồng chính).
    func receive(_ record: NodeInputRecord) -> Outcome {
        queue.sync {
            guard !isStopped else { return Outcome() }
            if record.type == .heartbeat {
                _ = health.decoded(ok: true)
            }
            if record.isKeyFrame { needsKeyFrame = false }
            if record.isConfig, let config = NodeInputConfig(payload: record.payload) {
                lock.withLock { current.height = config.height }
            }
            decode(waiting.add(record, clock: clock, now: Self.now))
            noteKeyFrameRequest()
            scheduleWake()
            let outcome = Outcome(
                isBroken: isBroken, needsKeyFrame: needsKeyFrame, stalled: waiting.stalls > reportedStalls)
            reportedStalls = waiting.stalls
            needsKeyFrame = false
            return outcome
        }
    }

    /// Đồng hồ máy chủ, độ trễ đang trượt và bù riêng của nguồn (luồng chính, vài lần mỗi giây, không chờ).
    func update(clock next: NodePlayoutClock, offsetMs: Int) {
        queue.async { [weak self] in
            guard let self, !self.isStopped else { return }
            self.clock = next
            self.waiting.offsetMs = offsetMs
            self.advance()
        }
    }

    /// `resync`, máy chủ mở lại, bị gỡ: bỏ khung đang chờ, giữ khung đang hiện.
    func flush() {
        queue.async { [weak self] in
            guard let self, !self.isStopped else { return }
            self.waiting.flush()
            self.noteKeyFrameRequest()
            self.scheduleWake()
        }
    }

    /// Luồng vừa đóng. Còn khung chờ thì trình nốt, bộ giải nén giữ tới cấu hình của luồng sau; không thì về đầu.
    func streamClosed() {
        queue.async { [weak self] in
            guard let self, !self.isStopped else { return }
            if self.isBroken || self.waiting.isEmpty {
                self.reset()
            }
            self.isBroken = false
            self.needsKeyFrame = false
            self.health = NodeInputStreamHealth(now: Self.now)
        }
    }

    /// Đóng nguồn: bỏ hết, thôi hẹn giờ.
    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isStopped = true
            self.reset()
        }
    }

    /// Đổi hồ sơ, nguồn vừa tạm dừng (TM.17): không nhận thêm, trình nốt khung đang chờ rồi mới dừng.
    func finish(after seconds: TimeInterval) {
        queue.asyncAfter(deadline: .now() + min(max(seconds, 0), 5)) { self.stop() }
    }

    // MARK: - Trên `queue`

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func reset() {
        waiting = NodeInputPlayoutQueue(offsetMs: waiting.offsetMs)
        reportedStalls = 0
        wakeID += 1
        wakeAt = nil
        decoder.reset()
    }

    private func noteKeyFrameRequest() {
        if waiting.takeKeyFrameRequest() { needsKeyFrame = true }
    }

    private func advance() {
        decode(waiting.take(clock: clock, now: Self.now))
        scheduleWake()
    }

    private func decode(_ items: [NodeInputPlayoutQueue.Item]) {
        for item in items where !isBroken {
            if item.presentation == .never { lock.withLock { current.lateFrames += 1 } }
            isBroken = health.decoded(ok: decoder.handle(item.record, presentation: item.presentation))
        }
    }

    private func scheduleWake() {
        guard let next = waiting.nextDeadline(clock: clock) else {
            wakeID += 1
            wakeAt = nil
            return
        }
        if let wakeAt, abs(wakeAt - next) < 0.001 { return }
        wakeAt = next
        wakeID += 1
        let mine = wakeID
        let seconds = min(max(next - Self.now, 0.001), 5)
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.wakeID == mine, !self.isStopped else { return }
            self.wakeAt = nil
            self.advance()
        }
    }
}
