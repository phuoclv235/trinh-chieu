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
        case nil: record.isConfig ? .config : .other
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
    /// Nguồn đang chuyển tiếp mà không có hồ sơ được xin (TM.17): `409`, máy con xin lại hồ sơ `lan`.
    case noProfile
    /// Quá ngân sách kết nối: `503` kèm `Retry-After`.
    case busy(retryAfter: Int)
    /// Mở được: gửi bản ghi từ hàng này tới khi nó đóng hay máy con đi.
    case stream(NodeInputOutbox)
}

/// Bên phục vụ đường `/node/input/<id>` do tầng ứng dụng cài (máy chủ có bộ nén). ``NodeInputFanout`` là cài đặt dùng
/// chung.
public protocol NodeInputServing: Sendable {
    func open(_ source: InputSourceID, for nodeID: NodeID) async -> NodeInputOpenResult
    /// Mở theo hồ sơ (TM.17). Không cài thì chỉ có hồ sơ `lan`.
    func open(_ source: InputSourceID, for nodeID: NodeID, profile: NodeInputProfile) async -> NodeInputOpenResult
}

extension NodeInputServing {
    public func open(
        _ source: InputSourceID, for nodeID: NodeID, profile: NodeInputProfile
    ) async -> NodeInputOpenResult {
        profile == .lan ? await open(source, for: nodeID) : .noProfile
    }
}

/// Phát bản ghi của các nguồn đang chuyển tiếp tới mọi kết nối máy con (TM.9 mục 3.3). Mỗi kết nối một
/// ``NodeInputOutbox`` riêng: máy con chậm chỉ bỏ khung của nó, không làm chậm bộ nén hay máy con khác. Một máy con mở
/// lại cùng nguồn thì kết nối cũ đóng. Giữ bản ghi cấu hình mới nhất của mỗi nguồn để kết nối mới nhận ngay. An toàn đa
/// luồng (khoá), không chờ ai.
///
/// TM.17: mỗi nguồn có thể có thêm hồ sơ `far` (bộ nén riêng, ``setFarAvailable(_:)``, `publish(_:source:profile:)`). Một máy
/// con chỉ có một kết nối mỗi nguồn, bất kể hồ sơ: đổi hồ sơ thì kết nối cũ đóng.
public final class NodeInputFanout: NodeInputServing, @unchecked Sendable {
    /// Kết nối cùng lúc tối đa (mọi nguồn cộng lại): 8 máy con × 4 nguồn.
    public static let maxConnections = 32
    public static let busyRetryAfter = 5

    private struct Key: Hashable {
        var source: InputSourceID
        var node: NodeID
    }

    /// Một bộ nén: nguồn và hồ sơ.
    private struct Feed: Hashable {
        var source: InputSourceID
        var profile: NodeInputProfile
    }

    private struct Connection {
        var outbox: NodeInputOutbox
        var profile: NodeInputProfile
    }

    private let lock = NSLock()
    private var available: Set<InputSourceID> = []
    private var farAvailable: Set<InputSourceID> = []
    private var outboxes: [Key: Connection] = [:]
    private var configs: [Feed: NodeInputRecord] = [:]
    /// Số lần hàng chờ của từng máy con bỏ dữ liệu từ lần ``takeOverflows()`` trước.
    private var overflows: [NodeID: Int] = [:]
    private let clock: @Sendable () -> TimeInterval
    private let onKeyFrameRequest: @Sendable (InputSourceID) -> Void
    private let onFarKeyFrameRequest: @Sendable (InputSourceID) -> Void

    /// `onFarKeyFrameRequest` là của bộ nén `far` (TM.17; bên nén hãm bằng ``NodeFarKeyFrames``). `onKeyFrameRequest`: một kết nối mới mở hay vừa bỏ khung, bộ nén của nguồn nên ra khung khoá ngay. Gọi ngoài khoá.
    public init(
        clock: @escaping @Sendable () -> TimeInterval,
        onKeyFrameRequest: @escaping @Sendable (InputSourceID) -> Void,
        onFarKeyFrameRequest: @escaping @Sendable (InputSourceID) -> Void = { _ in }
    ) {
        self.clock = clock
        self.onKeyFrameRequest = onKeyFrameRequest
        self.onFarKeyFrameRequest = onFarKeyFrameRequest
    }

    /// Nguồn đang chuyển tiếp. Nguồn bị gỡ thì đóng các kết nối của nó và quên cấu hình.
    public func setAvailable(_ sources: Set<InputSourceID>) {
        let closing: [NodeInputOutbox] = lock.withLock {
            available = sources
            return removeUnavailable()
        }
        for outbox in closing {
            outbox.close()
        }
    }

    /// Nguồn đang có hồ sơ `far` (``NodeFarInputPlanner/Plan/streaming``, TM.17); chỉ có nghĩa với nguồn cũng nằm trong
    /// ``setAvailable(_:)``. Nguồn bị gỡ (tạm dừng, bộ nén `far` lỗi) thì chỉ kết nối `far` của nó đóng.
    public func setFarAvailable(_ sources: Set<InputSourceID>) {
        let closing: [NodeInputOutbox] = lock.withLock {
            farAvailable = sources
            return removeUnavailable()
        }
        for outbox in closing {
            outbox.close()
        }
    }

    /// Gọi trong khoá: quên cấu hình và lấy ra các kết nối của nguồn, hồ sơ không còn.
    private func removeUnavailable() -> [NodeInputOutbox] {
        configs = configs.filter { isAvailable($0.key) }
        let gone = outboxes.filter { !isAvailable(Feed(source: $0.key.source, profile: $0.value.profile)) }
        for key in gone.keys {
            outboxes[key] = nil
        }
        return gone.values.map(\.outbox)
    }

    private func isAvailable(_ feed: Feed) -> Bool {
        available.contains(feed.source) && (feed.profile == .lan || farAvailable.contains(feed.source))
    }

    public func open(_ source: InputSourceID, for nodeID: NodeID) async -> NodeInputOpenResult {
        await open(source, for: nodeID, profile: .lan)
    }

    public func open(
        _ source: InputSourceID, for nodeID: NodeID, profile: NodeInputProfile
    ) async -> NodeInputOpenResult {
        let key = Key(source: source, node: nodeID)
        let feed = Feed(source: source, profile: profile)
        let request = profile == .far ? onFarKeyFrameRequest : onKeyFrameRequest
        let outbox = NodeInputOutbox(clock: clock, onKeyFrameRequest: { request(source) })
        let result: (NodeInputOpenResult, NodeInputOutbox?, NodeInputRecord?) = lock.withLock {
            guard available.contains(source) else {
                return (.notRelayed, nil, nil)
            }
            guard isAvailable(feed) else {
                return (.noProfile, nil, nil)
            }
            outboxes = outboxes.filter { !$0.value.outbox.isClosed }
            let previous = outboxes[key]?.outbox
            guard previous != nil || outboxes.count < Self.maxConnections else {
                return (.busy(retryAfter: Self.busyRetryAfter), nil, nil)
            }
            outboxes[key] = Connection(outbox: outbox, profile: profile)
            return (.stream(outbox), previous, configs[feed])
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
    public func publish(_ record: NodeInputRecord, source: InputSourceID, profile: NodeInputProfile = .lan) {
        let feed = Feed(source: source, profile: profile)
        let targets: [(node: NodeID, outbox: NodeInputOutbox)] = lock.withLock {
            guard isAvailable(feed) else {
                return []
            }
            if record.isConfig {
                configs[feed] = record
            }
            outboxes = outboxes.filter { !$0.value.outbox.isClosed }
            return outboxes.filter { $0.key.source == source && $0.value.profile == profile }
                .map { ($0.key.node, $0.value.outbox) }
        }
        for target in targets where target.outbox.push(record) == .overflowRequestKeyFrame {
            lock.withLock { overflows[target.node, default: 0] += 1 }
        }
    }

    /// Số lần hàng chờ hình của từng máy con bỏ dữ liệu từ lần gọi trước (TM.17, cho ``NodeFarRateController``).
    public func takeOverflows() -> [NodeID: Int] {
        lock.withLock {
            defer { overflows = [:] }
            return overflows
        }
    }

    /// Số kết nối đang mở của một nguồn (không ai nghe thì bộ nén không cần chạy).
    public func subscriberCount(_ source: InputSourceID, profile: NodeInputProfile = .lan) -> Int {
        lock.withLock {
            outboxes.filter { $0.key.source == source && $0.value.profile == profile && !$0.value.outbox.isClosed }
                .count
        }
    }

    /// Số nguồn đang nhận của từng máy con (cho dòng tình trạng).
    public func sourceCounts() -> [NodeID: Int] {
        lock.withLock {
            var result: [NodeID: Int] = [:]
            for (key, connection) in outboxes where !connection.outbox.isClosed {
                result[key.node, default: 0] += 1
            }
            return result
        }
    }

    /// Đóng mọi kết nối (tắt chuyển tiếp, tắt máy con).
    public func closeAll() {
        setFarAvailable([])
        setAvailable([])
    }
}
