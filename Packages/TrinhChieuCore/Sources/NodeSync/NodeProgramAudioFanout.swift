import Foundation

/// Hàng chờ của một kết nối `/node/program-audio` ở máy chủ (TM.15 mục 3.3). Tiếng cũ không có giá trị: hàng quá
/// ``maxDuration`` giây tiếng hay ``maxBytes`` byte thì bỏ sạch, chèn `đứt quãng`, gửi tiếp từ khung mới nhất, nên trễ
/// không bao giờ cộng dồn. Cấu hình mới nhất không bị bỏ. Thuần: tuổi tiếng đo bằng `pts` của khung.
struct NodeProgramAudioBacklog: Sendable {
    static let maxBytes = 256 * 1024
    static let maxDuration: TimeInterval = 1.5

    private struct Entry: Sendable {
        var data: Data
        var type: NodeProgramAudioRecordType
        var pts: UInt64
    }

    private var entries: [Entry] = []
    private(set) var bytes = 0
    /// Số khung đã bỏ vì máy con chậm (thống kê).
    private(set) var droppedFrames = 0
    /// Số lần tràn từ lần đọc trước (TM.17); không tính khung bỏ vì bộ nén mở lại hay `đứt quãng`.
    fileprivate(set) var overflows = 0

    var count: Int { entries.count }

    mutating func push(_ record: NodeInputRecord) {
        guard let type = NodeProgramAudioRecordType(rawValue: record.rawType),
            let data = NodeInputRecordWriter.encode(record)
        else {
            return
        }
        let entry = Entry(data: data, type: type, pts: record.pts)
        switch type {
        case .config:
            // Bộ nén mở lại, số mẫu đếm lại từ đầu: khung của lần trước không còn nghĩa.
            clear(keepConfig: false)
            append(entry)
        case .gap:
            // Máy con xoá bộ đệm khi gặp `đứt quãng`: khung đứng trước không cần gửi nữa.
            clear(keepConfig: true)
            append(entry)
        case .heartbeat:
            if entries.isEmpty {
                append(entry)
            }
        case .frame:
            append(entry)
            let oldest = entries.first { $0.type == .frame }?.pts ?? record.pts
            let span = record.pts > oldest ? TimeInterval(record.pts - oldest) / 1000 : 0
            if bytes > Self.maxBytes || span > Self.maxDuration {
                clear(keepConfig: true)
                droppedFrames -= 1
                overflows += 1
                let gap = NodeProgramAudioRecord.gap(pts: record.pts)
                if let marker = NodeInputRecordWriter.encode(gap) {
                    append(Entry(data: marker, type: .gap, pts: record.pts))
                }
                append(entry)
            }
        }
    }

    mutating func pop() -> Data? {
        guard !entries.isEmpty else {
            return nil
        }
        let entry = entries.removeFirst()
        bytes -= entry.data.count
        return entry.data
    }

    private mutating func append(_ entry: Entry) {
        entries.append(entry)
        bytes += entry.data.count
    }

    private mutating func clear(keepConfig: Bool) {
        droppedFrames += entries.reduce(0) { $0 + ($1.type == .frame ? 1 : 0) }
        entries = keepConfig ? entries.filter { $0.type == .config } : []
        bytes = entries.reduce(0) { $0 + $1.data.count }
    }
}

/// Hàng chờ dùng được từ nhiều luồng: bên nén đẩy vào (không bao giờ chờ), bên gửi ``next()`` (chờ tới khi có dữ liệu
/// hay hàng đóng).
public final class NodeProgramAudioOutbox: @unchecked Sendable {
    private let lock = NSLock()
    private var backlog = NodeProgramAudioBacklog()
    private var waiter: CheckedContinuation<Data?, Never>?
    private var closed = false
    private var finished = false
    private var closeHandler: (@Sendable () -> Void)?

    init() {}

    public var isClosed: Bool { lock.withLock { closed } }
    public var droppedFrames: Int { lock.withLock { backlog.droppedFrames } }
    fileprivate func takeOverflows() -> Int {
        lock.withLock {
            defer { backlog.overflows = 0 }
            return backlog.overflows
        }
    }

    /// Bên gửi đã xong hẳn (kết nối mạng đã thôi dùng hàng này).
    var isFinished: Bool { lock.withLock { finished } }

    func push(_ record: NodeInputRecord) {
        let ready: (CheckedContinuation<Data?, Never>, Data)? = lock.withLock {
            guard !closed else {
                return nil
            }
            backlog.push(record)
            guard let waiting = waiter, let data = backlog.pop() else {
                return nil
            }
            waiter = nil
            return (waiting, data)
        }
        ready?.0.resume(returning: ready?.1)
    }

    /// Bản ghi kế tiếp để gửi; `nil` khi hàng đã đóng (phần còn chờ bị bỏ: tắt gửi thì máy con phải im ngay) hay tác vụ
    /// bị huỷ.
    public func next() async -> Data? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
                let immediate: Data?? = lock.withLock {
                    if closed || waiter != nil {
                        return .some(nil)
                    }
                    if let data = backlog.pop() {
                        return .some(data)
                    }
                    waiter = continuation
                    return nil
                }
                if let immediate {
                    continuation.resume(returning: immediate)
                }
            }
        } onCancel: {
            close()
        }
    }

    /// Lấy hết bản ghi đang chờ mà không đợi (mô phỏng và test).
    func takePending() -> [Data] {
        lock.withLock {
            var result: [Data] = []
            while let data = backlog.pop() {
                result.append(data)
            }
            return result
        }
    }

    /// Việc làm một lần khi hàng đóng (đóng kết nối mạng, để lần gửi đang kẹt trả về). Đã đóng thì làm ngay.
    func onClose(_ handler: @escaping @Sendable () -> Void) {
        let now = lock.withLock {
            guard !closed else {
                return true
            }
            closeHandler = handler
            return false
        }
        if now {
            handler()
        }
    }

    /// Gọi nhiều lần không sao.
    public func close() {
        let (waiting, handler) = lock.withLock {
            closed = true
            let current = (waiter, closeHandler)
            waiter = nil
            closeHandler = nil
            return current
        }
        waiting?.resume(returning: nil)
        handler?()
    }

    /// Bên gửi thôi dùng hàng: đóng và trả chỗ trong trần kết nối của ``NodeProgramAudioFanout``.
    public func finish() {
        lock.withLock {
            finished = true
            closeHandler = nil
        }
        close()
    }
}

/// Kết quả mở luồng `/node/program-audio`.
public enum NodeProgramAudioOpenResult: Sendable {
    /// Công tắc tắt hay nguồn chưa chạy: `404`.
    case notRunning
    /// Quá trần kết nối: `503` kèm `Retry-After`.
    case busy(retryAfter: Int)
    /// Gửi bản ghi từ hàng này tới khi nó đóng hay máy con đi, rồi gọi ``NodeProgramAudioOutbox/finish()``.
    case stream(NodeProgramAudioOutbox)
}

/// Bên phục vụ `/node/program-audio` do tầng ứng dụng cài; ``NodeProgramAudioFanout`` là cài đặt dùng chung.
public protocol NodeProgramAudioServing: Sendable {
    func open(for nodeID: NodeID) async -> NodeProgramAudioOpenResult
}

/// Phát bản ghi tiếng chương trình tới mọi kết nối máy con (TM.15 mục 3.3). Mỗi kết nối một hàng riêng: máy con chậm chỉ
/// mất tiếng của nó. Kết nối mới nhận ngay cấu hình mới nhất và thay kết nối cũ của cùng máy con. An toàn đa luồng
/// (khoá), không chờ ai; ``publish(_:)`` gọi từ hàng đợi của bộ nén, không gọi từ luồng thu thời gian thực.
public final class NodeProgramAudioFanout: NodeProgramAudioServing, @unchecked Sendable {
    /// Tính cả kết nối cũ đã bị thay mà tầng mạng chưa đóng xong.
    public static let maxConnectionsPerNode = 2
    public static let maxConnections = 16
    public static let busyRetryAfter = 5

    private let lock = NSLock()
    private var running = false
    private var config: NodeInputRecord?
    private var outboxes: [NodeID: [NodeProgramAudioOutbox]] = [:]

    public init() {}

    /// Bộ thu và bộ nén đang chạy. Dừng thì đóng mọi kết nối, quên cấu hình, đường trả `404`.
    public func setRunning(_ next: Bool) {
        let closing: [NodeProgramAudioOutbox] = lock.withLock {
            guard next != running else {
                return []
            }
            running = next
            config = nil
            return next ? [] : outboxes.values.flatMap { $0 }
        }
        for outbox in closing {
            outbox.close()
        }
    }

    public func open(for nodeID: NodeID) async -> NodeProgramAudioOpenResult {
        let (result, replaced): (NodeProgramAudioOpenResult, [NodeProgramAudioOutbox]) = lock.withLock {
            guard running else {
                return (.notRunning, [])
            }
            prune()
            let existing = outboxes[nodeID] ?? []
            let total = outboxes.values.reduce(0) { $0 + $1.count }
            guard existing.count < Self.maxConnectionsPerNode, total < Self.maxConnections else {
                return (.busy(retryAfter: Self.busyRetryAfter), [])
            }
            let outbox = NodeProgramAudioOutbox()
            // Trước khi vào bảng, nên cấu hình luôn đứng trước khung đầu tiên.
            if let config {
                outbox.push(config)
            }
            outboxes[nodeID] = existing + [outbox]
            return (.stream(outbox), existing)
        }
        for outbox in replaced {
            outbox.close()
        }
        return result
    }

    /// Bản ghi mới, tới mọi kết nối đang mở. Chưa ``setRunning(_:)`` thì bỏ.
    public func publish(_ record: NodeInputRecord) {
        let targets: [NodeProgramAudioOutbox] = lock.withLock {
            guard running else {
                return []
            }
            if record.rawType == NodeProgramAudioRecordType.config.rawValue {
                config = record
            }
            prune()
            return outboxes.values.flatMap { $0 }
        }
        for outbox in targets {
            outbox.push(record)
        }
    }

    /// Đóng kết nối của một máy con (đổi lựa chọn tiếng, bị gỡ).
    public func close(for nodeID: NodeID) {
        let closing = lock.withLock { outboxes[nodeID] ?? [] }
        for outbox in closing {
            outbox.close()
        }
    }

    /// Máy con đang nhận ("Đang gửi tới N máy con").
    public var subscribers: Set<NodeID> {
        lock.withLock { Set(outboxes.filter { $0.value.contains { !$0.isClosed } }.keys) }
    }

    /// Số lần hàng chờ tiếng của từng máy con tràn từ lần gọi trước (TM.17, cộng vào ``NodeFarInputPlanner/Node/drops``).
    public func takeOverflows() -> [NodeID: Int] {
        lock.withLock {
            outboxes.mapValues { $0.reduce(0) { $0 + $1.takeOverflows() } }.filter { $0.value > 0 }
        }
    }

    /// Bỏ hàng mà bên gửi đã xong. Gọi trong khoá.
    private func prune() {
        outboxes = outboxes.compactMapValues { list in
            let kept = list.filter { !$0.isFinished }
            return kept.isEmpty ? nil : kept
        }
    }
}
