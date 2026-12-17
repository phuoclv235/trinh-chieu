import Foundation

#if canImport(Glibc)
    import Glibc
#elseif canImport(Darwin)
    import Darwin
#endif

/// Bộ dò dây USB-DMX (TL.5 mục 3.3, 4.2): trên một hàng đợi nền riêng, mỗi giây liệt kê cổng nối tiếp và hỏi số máy
/// các cổng mới thấy (có thời hạn); kết quả ghi vào ``CableBox``. Không bao giờ hỏi cổng đang được đường gửi giữ.
public final class DMXCableMonitor: @unchecked Sendable {
    /// Liệt kê đường dẫn cổng ứng viên; ném lỗi thì lần dò đó bỏ qua, bộ dò chạy tiếp.
    public typealias Lister = @Sendable () throws -> [String]
    /// Hỏi số máy một cổng: trả số máy, hoặc `nil` nếu không trả lời trong thời hạn.
    public typealias Querier = @Sendable (String) -> String?

    public static let scanInterval = 1.0
    public static let queryTimeout = 0.3

    public let box: CableBox
    private let list: Lister
    private let query: Querier
    private let interval: Double
    private let queue = DispatchQueue(label: "trinhchieu.lighting.cable", qos: .utility)
    private let lock = NSLock()
    private var running = false
    private var generation = 0
    private var onChange: (@Sendable () -> Void)?
    // Chỉ `queue` dùng.
    private var answers: [String: String?] = [:]
    private var lastCandidates: [DMXCableCandidate]?

    public init(
        box: CableBox = CableBox(), interval: Double = DMXCableMonitor.scanInterval,
        list: @escaping Lister = { SerialPort.candidatePorts() },
        query: @escaping Querier = { DMXCableMonitor.querySerial(path: $0) }
    ) {
        self.box = box
        self.interval = max(0.01, interval)
        self.list = list
        self.query = query
    }

    /// Bắt đầu dò; `onChange` gọi trên hàng đợi nền khi danh sách cổng đổi.
    public func start(onChange: (@Sendable () -> Void)? = nil) {
        lock.lock()
        guard !running else {
            lock.unlock()
            return
        }
        running = true
        generation += 1
        let mine = generation
        self.onChange = onChange
        lock.unlock()
        queue.async { [weak self] in self?.loop(generation: mine) }
    }

    public func stop() {
        lock.lock()
        running = false
        generation += 1
        onChange = nil
        lock.unlock()
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    /// Dò một lần ngay (đồng bộ trên hàng đợi nền; cho test và lúc bật).
    public func scanNow() {
        queue.sync { scan() }
    }

    private func loop(generation mine: Int) {
        lock.lock()
        let keepGoing = running && generation == mine
        lock.unlock()
        guard keepGoing else { return }
        scan()
        queue.asyncAfter(deadline: .now() + interval) { [weak self] in self?.loop(generation: mine) }
    }

    /// Chỉ chạy trên `queue`.
    private func scan() {
        guard let paths = try? list() else { return }
        let inUse = box.selected?.path
        var candidates: [DMXCableCandidate] = []
        for path in Array(Set(paths)).sorted() {
            if answers[path] == nil {
                // Cổng mới thấy: hỏi số máy, trừ cổng đường gửi đang giữ.
                if path == inUse {
                    answers[path] = .some(box.candidates.first { $0.path == path }?.serial)
                } else {
                    answers[path] = .some(query(path))
                }
            }
            let serial = answers[path] ?? nil
            candidates.append(
                DMXCableCandidate(name: DMXCableCandidate.name(forPath: path), path: path, serial: serial))
        }
        // Cổng biến mất thì quên câu trả lời: cắm lại là hỏi lại.
        let present = Set(paths)
        for path in answers.keys where !present.contains(path) { answers[path] = nil }
        box.update(candidates: candidates)
        if candidates != lastCandidates {
            lastCandidates = candidates
            lock.lock()
            let callback = onChange
            lock.unlock()
            callback?()
        }
    }

    /// Hỏi số máy dây ENTTEC ở `path`: mở cổng, ghi gói hỏi, đọc trả lời trong `timeout` giây, đóng. Không treo.
    public static func querySerial(path: String, timeout: Double = queryTimeout) -> String? {
        guard let port = try? SerialPort(path: path) else { return nil }
        defer { port.close() }
        guard port.write(EnttecProPacket.serialRequest()) == nil else { return nil }
        let deadline = monotonicSeconds() + timeout
        var received: [UInt8] = []
        while monotonicSeconds() < deadline {
            let chunk = port.readAvailable(maximum: 256)
            if chunk.isEmpty {
                usleep(5_000)
                continue
            }
            received += chunk
            if let serial = EnttecProPacket.parseSerialReply(received) { return serial }
            if received.count > 4_096 { return nil }
        }
        return nil
    }
}
