import CoreModel
import Foundation

/// Hàng chờ của một kết nối `/node/input/…` ở máy chủ (TM.9 mục 3.3): **chậm thì bỏ khung**. Quá ``maxAge`` giây dữ
/// liệu hay ``maxBytes`` byte thì bỏ hết khung tới khung khoá kế và xin bộ nén ra khung khoá ngay. Bản ghi cấu hình mới
/// nhất không bao giờ bị bỏ (máy con cần nó trước khung khoá). Mới mở thì cũng chờ khung khoá. Thuần, đồng hồ truyền vào.
public struct NodeInputBacklog: Sendable {
    public static let maxBytes = 2 * 1024 * 1024
    public static let maxAge: TimeInterval = 1

    public enum Kind: Sendable, Hashable {
        case config
        case keyFrame
        case frame
        case heartbeat
        /// Loại máy chủ này không biết (không xảy ra ở máy chủ; giữ cho đủ).
        case other
    }

    public enum Decision: Sendable, Hashable {
        case queued
        /// Bỏ bản ghi này (đang chờ khung khoá, hay nhịp khi hàng còn dữ liệu).
        case dropped
        /// Hàng vượt trần: đã bỏ khung tới khung khoá kế; bên gọi xin bộ nén ra khung khoá ngay.
        case overflowRequestKeyFrame
    }

    struct Entry: Sendable {
        var data: Data
        var kind: Kind
        var at: TimeInterval
    }

    private var entries: [Entry] = []
    public private(set) var bytes = 0
    /// Đang chờ khung khoá: khung thường bị bỏ.
    public private(set) var waitingForKeyFrame = true
    /// Số bản ghi khung đã bỏ (thống kê).
    public private(set) var droppedFrames = 0

    public init() {}

    public var count: Int { entries.count }
    public var isEmpty: Bool { entries.isEmpty }

    public static func kind(of record: NodeInputRecord) -> Kind {
        switch record.type {
        case .config: .config
        case .frame: record.isKeyFrame ? .keyFrame : .frame
        case .heartbeat: .heartbeat
        case nil: .other
        }
    }

    /// Thêm một bản ghi đã mã hoá (`data`) loại `kind` lúc `now`.
    public mutating func push(_ data: Data, kind: Kind, now: TimeInterval) -> Decision {
        switch kind {
        case .frame, .other:
            guard !waitingForKeyFrame else {
                droppedFrames += 1
                return .dropped
            }
        case .keyFrame:
            waitingForKeyFrame = false
        case .heartbeat:
            guard entries.isEmpty else {
                return .dropped
            }
        case .config:
            // Chỉ cấu hình mới nhất có nghĩa.
            removeAll { $0.kind == .config }
        }
        append(Entry(data: data, kind: kind, at: now))
        guard bytes > Self.maxBytes || (age(now: now) ?? 0) > Self.maxAge else {
            return .queued
        }
        // Vượt trần: bỏ mọi khung, giữ cấu hình. Khung khoá vừa vào thì giữ lại nếu một mình nó vừa trần.
        let newest = entries.last
        let before = entries.filter { $0.kind == .keyFrame || $0.kind == .frame || $0.kind == .other }.count
        removeAll { $0.kind != .config }
        if kind == .keyFrame, let newest, newest.data.count <= Self.maxBytes {
            append(newest)
            droppedFrames += before - 1
            waitingForKeyFrame = false
        } else {
            droppedFrames += before
            waitingForKeyFrame = true
        }
        return .overflowRequestKeyFrame
    }

    public mutating func push(_ record: NodeInputRecord, now: TimeInterval) -> Decision {
        guard let data = NodeInputRecordWriter.encode(record) else {
            return .dropped
        }
        return push(data, kind: Self.kind(of: record), now: now)
    }

    /// Lấy bản ghi cũ nhất để gửi.
    public mutating func pop() -> Data? {
        guard !entries.isEmpty else {
            return nil
        }
        let entry = entries.removeFirst()
        bytes -= entry.data.count
        return entry.data
    }

    /// Tuổi bản ghi cũ nhất (không tính cấu hình).
    public func age(now: TimeInterval) -> TimeInterval? {
        entries.first { $0.kind != .config }.map { now - $0.at }
    }

    private mutating func append(_ entry: Entry) {
        entries.append(entry)
        bytes += entry.data.count
    }

    private mutating func removeAll(where predicate: (Entry) -> Bool) {
        entries.removeAll(where: predicate)
        bytes = entries.reduce(0) { $0 + $1.data.count }
    }
}

/// Hàng chờ của một kết nối `/node/input/…` dùng được từ nhiều luồng: bên nén ``push(_:)`` (không bao giờ chờ), bên
/// gửi ``next()`` (chờ tới khi có dữ liệu hay hàng đóng). Bọc ``NodeInputBacklog`` sau một khoá.
public final class NodeInputOutbox: @unchecked Sendable {
    private let lock = NSLock()
    private var backlog = NodeInputBacklog()
    private var waiter: CheckedContinuation<Data?, Never>?
    private var closed = false
    private let clock: @Sendable () -> TimeInterval
    private let onKeyFrameRequest: @Sendable () -> Void

    public init(
        clock: @escaping @Sendable () -> TimeInterval,
        onKeyFrameRequest: @escaping @Sendable () -> Void
    ) {
        self.clock = clock
        self.onKeyFrameRequest = onKeyFrameRequest
    }

    public var isClosed: Bool { lock.withLock { closed } }

    /// Số bản ghi khung đã bỏ vì máy con chậm.
    public var droppedFrames: Int { lock.withLock { backlog.droppedFrames } }

    @discardableResult
    public func push(_ record: NodeInputRecord) -> NodeInputBacklog.Decision {
        let now = clock()
        let (decision, ready): (NodeInputBacklog.Decision, (CheckedContinuation<Data?, Never>, Data)?) = lock.withLock {
            guard !closed else {
                return (.dropped, nil)
            }
            let decision = backlog.push(record, now: now)
            guard let waiting = waiter, let data = backlog.pop() else {
                return (decision, nil)
            }
            waiter = nil
            return (decision, (waiting, data))
        }
        if let ready {
            ready.0.resume(returning: ready.1)
        }
        if decision == .overflowRequestKeyFrame {
            onKeyFrameRequest()
        }
        return decision
    }

    /// Bản ghi kế tiếp để gửi; `nil` khi hàng đã đóng (hay tác vụ bị huỷ).
    public func next() async -> Data? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
                let immediate: Data?? = lock.withLock {
                    if let data = backlog.pop() {
                        return .some(data)
                    }
                    if closed || waiter != nil {
                        return .some(nil)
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

    /// Đóng hàng: bên gửi nhận `nil`, bên nén thôi đẩy. Gọi nhiều lần không sao.
    public func close() {
        let waiting: CheckedContinuation<Data?, Never>? = lock.withLock {
            closed = true
            let current = waiter
            waiter = nil
            return current
        }
        waiting?.resume(returning: nil)
    }
}

/// Kết quả mở một luồng `/node/input/<id>`.
public enum NodeInputOpenResult: Sendable {
    /// Nguồn không đang chuyển tiếp: `404`.
    case notRelayed
    /// Quá ngân sách kết nối: `503` kèm `Retry-After`.
    case busy(retryAfter: Int)
    /// Mở được: gửi bản ghi từ hàng này tới khi nó đóng hay máy con đi.
    case stream(NodeInputOutbox)
}

/// Bên phục vụ đường `/node/input/<id>` do tầng ứng dụng cài (máy chủ có bộ nén). ``NodeInputFanout`` là cài đặt dùng
/// chung.
public protocol NodeInputServing: Sendable {
    func open(_ source: InputSourceID, for nodeID: NodeID) async -> NodeInputOpenResult
}

/// Phát bản ghi của các nguồn đang chuyển tiếp tới mọi kết nối máy con (TM.9 mục 3.3). Mỗi kết nối một
/// ``NodeInputOutbox`` riêng: máy con chậm chỉ bỏ khung của nó, không làm chậm bộ nén hay máy con khác. Một máy con mở
/// lại cùng nguồn thì kết nối cũ đóng. Giữ bản ghi cấu hình mới nhất của mỗi nguồn để kết nối mới nhận ngay. An toàn đa
/// luồng (khoá), không chờ ai.
public final class NodeInputFanout: NodeInputServing, @unchecked Sendable {
    /// Kết nối cùng lúc tối đa (mọi nguồn cộng lại): 8 máy con × 4 nguồn.
    public static let maxConnections = 32
    public static let busyRetryAfter = 5

    private struct Key: Hashable {
        var source: InputSourceID
        var node: NodeID
    }

    private let lock = NSLock()
    private var available: Set<InputSourceID> = []
    private var outboxes: [Key: NodeInputOutbox] = [:]
    private var configs: [InputSourceID: NodeInputRecord] = [:]
    private let clock: @Sendable () -> TimeInterval
    private let onKeyFrameRequest: @Sendable (InputSourceID) -> Void

    /// `onKeyFrameRequest`: một kết nối mới mở hay vừa bỏ khung, bộ nén của nguồn nên ra khung khoá ngay. Gọi ngoài khoá.
    public init(
        clock: @escaping @Sendable () -> TimeInterval,
        onKeyFrameRequest: @escaping @Sendable (InputSourceID) -> Void
    ) {
        self.clock = clock
        self.onKeyFrameRequest = onKeyFrameRequest
    }

    /// Nguồn đang chuyển tiếp. Nguồn bị gỡ thì đóng các kết nối của nó và quên cấu hình.
    public func setAvailable(_ sources: Set<InputSourceID>) {
        let closing: [NodeInputOutbox] = lock.withLock {
            available = sources
            configs = configs.filter { sources.contains($0.key) }
            let gone = outboxes.filter { !sources.contains($0.key.source) }
            for key in gone.keys {
                outboxes[key] = nil
            }
            return Array(gone.values)
        }
        for outbox in closing {
            outbox.close()
        }
    }

    public func open(_ source: InputSourceID, for nodeID: NodeID) async -> NodeInputOpenResult {
        let key = Key(source: source, node: nodeID)
        let request = onKeyFrameRequest
        let outbox = NodeInputOutbox(clock: clock, onKeyFrameRequest: { request(source) })
        let result: (NodeInputOpenResult, NodeInputOutbox?, NodeInputRecord?) = lock.withLock {
            guard available.contains(source) else {
                return (.notRelayed, nil, nil)
            }
            outboxes = outboxes.filter { !$0.value.isClosed }
            let previous = outboxes[key]
            guard previous != nil || outboxes.count < Self.maxConnections else {
                return (.busy(retryAfter: Self.busyRetryAfter), nil, nil)
            }
            outboxes[key] = outbox
            return (.stream(outbox), previous, configs[source])
        }
        result.1?.close()
        if case .stream = result.0 {
            if let config = result.2 {
                outbox.push(config)
            }
            request(source)
        }
        return result.0
    }

    /// Bản ghi mới của một nguồn: tới mọi kết nối đang mở của nó.
    public func publish(_ record: NodeInputRecord, source: InputSourceID) {
        let targets: [NodeInputOutbox] = lock.withLock {
            guard available.contains(source) else {
                return []
            }
            if record.type == .config {
                configs[source] = record
            }
            outboxes = outboxes.filter { !$0.value.isClosed }
            return outboxes.filter { $0.key.source == source }.map(\.value)
        }
        for outbox in targets {
            outbox.push(record)
        }
    }

    /// Số kết nối đang mở của một nguồn (không ai nghe thì bộ nén không cần chạy).
    public func subscriberCount(_ source: InputSourceID) -> Int {
        lock.withLock { outboxes.filter { $0.key.source == source && !$0.value.isClosed }.count }
    }

    /// Số nguồn đang nhận của từng máy con (cho dòng tình trạng).
    public func sourceCounts() -> [NodeID: Int] {
        lock.withLock {
            var result: [NodeID: Int] = [:]
            for (key, outbox) in outboxes where !outbox.isClosed {
                result[key.node, default: 0] += 1
            }
            return result
        }
    }

    /// Đóng mọi kết nối (tắt chuyển tiếp, tắt máy con).
    public func closeAll() {
        setAvailable([])
    }
}
