import Foundation
import Lighting

/// Vòng gửi đèn (TL.2 mục 2.2): một luồng riêng, nhịp 25 ms theo mốc tuyệt đối, mỗi nhịp lấy ảnh chụp mới nhất, dựng
/// khung bằng ``LightingEngine`` và gửi mọi đường xuất đang bật. Luồng chính khựng không làm đèn khựng.
///
/// Quy tắc an toàn: không gửi gì cho tới khi nhận ảnh chụp đầu tiên có ít nhất một nguồn (đèn giữ nguyên như lúc mở
/// Hệ thống); dừng kiểu `.hold` thì không gửi thêm gì (thiết bị giữ khung cuối), không bao giờ gửi khung toàn 0 khi dừng.
public final class LightingRunner: LightingSnapshotSink, @unchecked Sendable {
    public enum StopMode: Sendable {
        /// Ngừng gửi ngay, không gửi gì thêm.
        case hold
        /// Mờ về ảnh chụp này trong ngần ấy giây rồi ngừng.
        case fadeTo(LightingSnapshot, seconds: Double)
    }

    /// Dựng đường gửi cho một đường xuất (ứng dụng truyền vào; test dùng đường gửi giả).
    public typealias TransportFactory = @Sendable (OutputRoute) -> (any DMXTransport)?

    public static let interval = 0.025
    /// Trễ quá ngần này thì bỏ các nhịp lỡ, không gửi bù dồn.
    public static let maximumLag = 0.1
    /// Số nguồn đã nhả giữ lại chờ `takeFinishedReleases`.
    public static let maximumFinished = 64

    private let makeTransport: TransportFactory
    private let clock: any LightingClock
    private let lock = NSLock()
    private var pending: LightingSnapshot?
    private var running = false
    private var stopAt: Double?
    private var thread: Thread?
    private var latestMeter = LightingMeter()
    private var latestHealth: [UUID: TransportHealth] = [:]
    private var finished: [UUID] = []
    private var ticks = 0
    /// Tăng mỗi lần `start`/`stop`; luồng cũ thấy khác số của mình thì thoát (dừng rồi chạy lại ngay không thành hai luồng).
    private var generation = 0

    // Chỉ luồng gửi dùng.
    private let engine = LightingEngine()
    private var transports: [UUID: (route: OutputRoute, transport: any DMXTransport)] = [:]
    private var sequences: [UUID: UInt8] = [:]
    private var armed = false
    private let loopLock = NSLock()
    private var lastRoutes: [OutputRoute] = []

    /// - Parameter clock: phải là đồng hồ của bộ điều phối (`LightingController`), để quãng mờ không lệch.
    public init(clock: any LightingClock = MonotonicLightingClock(), makeTransport: @escaping TransportFactory) {
        self.clock = clock
        self.makeTransport = makeTransport
    }

    /// Giờ của máy đèn (dùng cho `ActiveSource.activatedAt`).
    public func now() -> Double { clock.now() }

    /// Giao ảnh chụp mới; nhịp sau dùng. Không chặn (chỉ giữ khoá rất ngắn).
    public func submit(_ snapshot: LightingSnapshot) {
        lock.lock()
        pending = snapshot
        lock.unlock()
    }

    public func start() {
        lock.lock()
        defer { lock.unlock() }
        guard !running else { return }
        running = true
        stopAt = nil
        generation += 1
        let mine = generation
        let worker = Thread { [weak self] in self?.loop(generation: mine) }
        worker.name = "trinhchieu.lighting.runner"
        worker.qualityOfService = .userInteractive
        thread = worker
        worker.start()
    }

    public func stop(mode: StopMode) {
        switch mode {
        case .hold:
            lock.lock()
            running = false
            generation += 1
            lock.unlock()
        case .fadeTo(let snapshot, let seconds):
            submit(snapshot)
            lock.lock()
            stopAt = clock.now() + max(0, seconds)
            lock.unlock()
        }
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    /// Giá trị đang ra sau nhịp gần nhất.
    public func meter() -> LightingMeter {
        lock.lock()
        defer { lock.unlock() }
        return latestMeter
    }

    /// Sức khoẻ từng đường xuất theo mã `OutputRoute`.
    public func healthSummary() -> [UUID: TransportHealth] {
        lock.lock()
        defer { lock.unlock() }
        return latestHealth
    }

    /// Nguồn đã nhả xong (bộ điều phối gỡ khỏi ảnh chụp); đọc là xoá.
    public func takeFinishedReleases() -> [UUID] {
        lock.lock()
        defer { lock.unlock() }
        let result = finished
        finished = []
        return result
    }

    /// Số nhịp đã chạy (cho test và chẩn đoán).
    public var tickCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return ticks
    }

    // MARK: Luồng gửi

    private func loop(generation mine: Int) {
        // Luồng của lần chạy trước có thể còn dở nhịp cuối: chờ nó thoát rồi mới đụng máy đèn và đường gửi.
        loopLock.lock()
        defer {
            closeTransports()
            loopLock.unlock()
        }
        syncTransports()
        let start = clock.now()
        var tick: Double = 0
        while true {
            let target = start + tick * Self.interval
            let wait = target - clock.now()
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
            lock.lock()
            let keepGoing = running && generation == mine
            // D29: luồng thế hệ cũ không lấy ảnh chụp, để luồng mới nhận đủ.
            let snapshot = keepGoing ? pending : nil
            if keepGoing { pending = nil }
            let deadline = stopAt
            lock.unlock()
            guard keepGoing else { break }
            let now = clock.now()
            if let snapshot { apply(snapshot) }
            if armed {
                let frames = engine.render(at: now)
                send(frames)
            }
            publish()
            if let deadline, now >= deadline {
                lock.lock()
                running = false
                lock.unlock()
                break
            }
            tick += 1
            let behind = clock.now() - (start + tick * Self.interval)
            if behind > Self.maximumLag { tick += (behind / Self.interval).rounded(.down) }
        }
    }

    /// Đóng mọi đường gửi kiểu giữ khung cuối (không gửi khung 0, không gói kết thúc); lần chạy sau dựng lại.
    private func closeTransports() {
        for entry in transports.values { entry.transport.close(sendFinal: false) }
        transports = [:]
        // Giữ số thứ tự: chạy lại tiếp tục đếm, bên nhận sACN không bỏ gói vì số lùi.
    }

    private func apply(_ snapshot: LightingSnapshot) {
        engine.update(snapshot)
        if !snapshot.sources.isEmpty { armed = true }
        lastRoutes = snapshot.rig.routes
        syncTransports()
    }

    private func syncTransports() {
        // Đổi đường xuất khi đang chạy: đường mới nhận ngay khung hiện tại, đường gỡ đóng theo `.hold`.
        let wanted = Dictionary(
            lastRoutes.filter(\.isEnabled).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, entry) in transports where wanted[id] != entry.route {
            entry.transport.close(sendFinal: false)
            transports[id] = nil
            sequences[id] = nil
        }
        for (id, route) in wanted where transports[id] == nil {
            if let transport = makeTransport(route) { transports[id] = (route, transport) }
        }
    }

    private func send(_ frames: [UniverseFrame]) {
        for (id, entry) in transports {
            guard let frame = frames.first(where: { $0.universe == entry.route.universe }) else { continue }
            let sequence = sequences[id, default: 0]
            entry.transport.send(frame: frame, sequence: sequence)
            sequences[id] = sequence &+ 1
        }
    }

    private func publish() {
        let meter = engine.meter
        let released = engine.finishedReleases
        var health: [UUID: TransportHealth] = [:]
        for (id, entry) in transports { health[id] = entry.transport.health }
        lock.lock()
        latestMeter = meter
        latestHealth = health
        for id in released where !finished.contains(id) { finished.append(id) }
        // D28: không ai đọc thì danh sách không lớn mãi; giữ những nguồn nhả gần nhất.
        if finished.count > Self.maximumFinished { finished.removeFirst(finished.count - Self.maximumFinished) }
        ticks += 1
        lock.unlock()
    }
}
