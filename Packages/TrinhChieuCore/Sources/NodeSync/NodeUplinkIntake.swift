import CoreModel
import Foundation

/// Kết quả mở một kết nối `POST /node/uplink/<id>` (TM.12).
public enum NodeUplinkOpenResult: Sendable {
    /// Nguồn không thuộc máy con này hay không còn được yêu cầu: `404`.
    case notRequested
    /// Nguồn đó đã có một kết nối đang gửi: `409`.
    case conflict
    /// Đã đủ ``NodeUplinkBudget/maxCameras`` kết nối: `503` kèm `Retry-After`.
    case busy(retryAfter: Int)
    /// Nhận: trả `101`, đọc bản ghi vào phiên này tới khi đóng.
    case accept(NodeUplinkSession)
}

/// Bên nhận camera máy con do tầng ứng dụng cài (máy chủ có bộ giải nén). ``NodeUplinkIntake`` là cài đặt dùng chung.
public protocol NodeUplinkServing: Sendable {
    func open(_ source: InputSourceID, from nodeID: NodeID) async -> NodeUplinkOpenResult
}

/// Một kết nối camera máy con đang mở ở máy chủ: bọc ``NodeUplinkReceiverState`` sau một khoá. Việc `configure`,
/// `frame`, `heartbeat`, `close` đi tới bộ giải nén qua `deliver` (gọi ngoài khoá, không chờ); xin khung khoá thành byte
/// lệnh chờ ghi về máy con. An toàn đa luồng: bộ giải nén báo kết quả (``decoded(ok:)``) từ luồng của nó.
public final class NodeUplinkSession: @unchecked Sendable {
    public typealias Action = NodeUplinkReceiverState.Action

    public let source: InputSourceID
    public let nodeID: NodeID
    private let lock = NSLock()
    private var state: NodeUplinkReceiverState
    private var commands = Data()
    private var finished = false
    private let clock: @Sendable () -> TimeInterval
    private let deliver: @Sendable (Action) -> Void
    private let onFinish: @Sendable (NodeUplinkSession) -> Void

    init(
        source: InputSourceID, nodeID: NodeID, clock: @escaping @Sendable () -> TimeInterval,
        deliver: @escaping @Sendable (Action) -> Void, onFinish: @escaping @Sendable (NodeUplinkSession) -> Void
    ) {
        self.source = source
        self.nodeID = nodeID
        self.clock = clock
        self.deliver = deliver
        self.onFinish = onFinish
        state = NodeUplinkReceiverState(now: clock())
    }

    /// Đã đóng (bản ghi hỏng, im lặng, lỗi giải nén liền, hay bên gọi đóng).
    public var isClosed: Bool { lock.withLock { finished || state.isClosed } }

    /// Lần cuối nghe được máy con.
    public var lastHeard: TimeInterval { lock.withLock { state.lastHeard } }

    /// Lý do đóng do dữ liệu (không có khi bên gọi đóng).
    public var closeReason: NodeUplinkReceiverState.CloseReason? { lock.withLock { state.closed } }

    /// Byte lệnh ghi ngay sau `101` (xin khung khoá).
    public func start() -> Data {
        run { $0.start() }
        return takeCommands()
    }

    /// Byte vừa đọc từ kết nối. Trả byte lệnh cần ghi về máy con và có phải đóng không.
    public func receive(_ bytes: Data) -> (commands: Data, close: Bool) {
        let now = clock()
        run { $0.receive(bytes, now: now) }
        return (takeCommands(), isClosed)
    }

    /// Bộ giải nén báo một khung (luồng bất kỳ).
    public func decoded(ok: Bool) {
        let now = clock()
        run { $0.decoded(ok: ok, now: now) }
    }

    /// Nhịp kiểm: `true` khi phải đóng (im quá lâu, hay đã đóng).
    public func expired() -> Bool {
        let now = clock()
        run { $0.check(now: now) }
        return isClosed
    }

    /// Lấy byte lệnh đang chờ ghi.
    public func takeCommands() -> Data {
        lock.withLock {
            let pending = commands
            commands = Data()
            return pending
        }
    }

    /// Đóng phiên (gọi nhiều lần không sao). Bộ giải nén nhận `close` nếu dữ liệu chưa tự đóng.
    public func close() {
        let first: Bool = lock.withLock {
            guard !finished else {
                return false
            }
            finished = true
            return true
        }
        guard first else {
            return
        }
        onFinish(self)
    }

    private func run(_ body: (inout NodeUplinkReceiverState) -> [Action]) {
        let actions: [Action] = lock.withLock {
            guard !finished else {
                return []
            }
            let actions = body(&state)
            for action in actions where action == .requestKeyFrame {
                commands.append(NodeUplinkBudget.keyFrameCommand)
            }
            return actions.filter { $0 != .requestKeyFrame }
        }
        for action in actions {
            deliver(action)
        }
    }
}

/// Nhận camera máy con ở máy chủ (TM.12 mục 3.3), cài đặt dùng chung của ``NodeUplinkServing``: chỉ nhận nguồn đang
/// được yêu cầu từ đúng máy con (``setRequested(_:)`` theo ``NodeUplinkPlan/owners``), mỗi nguồn một kết nối (`409`;
/// kết nối cũ im quá ``staleAfter`` giây thì bị thay, máy con vừa nối lại không phải chờ), tối đa
/// ``NodeUplinkBudget/maxCameras`` kết nối (`503`). Thôi yêu cầu thì đóng kết nối. An toàn đa luồng (khoá), không chờ
/// ai.
public final class NodeUplinkIntake: NodeUplinkServing, @unchecked Sendable {
    /// Kết nối cũ của cùng nguồn im quá chừng này giây (hơn một nhịp `heartbeat`) thì kết nối mới thay nó.
    public static let staleAfter: TimeInterval = 3

    private let lock = NSLock()
    private var requested: [InputSourceID: NodeID] = [:]
    private var sessions: [InputSourceID: NodeUplinkSession] = [:]
    private let clock: @Sendable () -> TimeInterval
    private let deliver: @Sendable (InputSourceID, NodeUplinkReceiverState.Action) -> Void
    private let limit: Int

    /// `deliver`: việc cho bộ giải nén của nguồn (gọi ngoài khoá; đóng kết nối cũng ra `close`).
    public init(
        clock: @escaping @Sendable () -> TimeInterval,
        limit: Int = NodeUplinkBudget.maxCameras,
        deliver: @escaping @Sendable (InputSourceID, NodeUplinkReceiverState.Action) -> Void
    ) {
        self.clock = clock
        self.limit = max(limit, 0)
        self.deliver = deliver
    }

    /// Nguồn đang được yêu cầu và máy con gửi từng nguồn. Nguồn thôi yêu cầu (hay đổi máy con) thì kết nối của nó đóng.
    public func setRequested(_ next: [InputSourceID: NodeID]) {
        let closing: [NodeUplinkSession] = lock.withLock {
            requested = next
            // Theo thứ tự mã nguồn: việc đóng ra theo thứ tự cố định (mô phỏng tất định).
            return sessions.values.filter { next[$0.source] != $0.nodeID }.sorted {
                $0.source.rawValue < $1.source.rawValue
            }
        }
        for session in closing {
            session.close()
        }
    }

    public func open(_ source: InputSourceID, from nodeID: NodeID) async -> NodeUplinkOpenResult {
        let now = clock()
        let deliver = deliver
        let session = NodeUplinkSession(
            source: source, nodeID: nodeID, clock: clock, deliver: { deliver(source, $0) },
            onFinish: { [weak self] in self?.finished($0) })
        let (result, replaced): (NodeUplinkOpenResult, NodeUplinkSession?) = lock.withLock {
            guard requested[source] == nodeID else {
                return (.notRequested, nil)
            }
            sessions = sessions.filter { !$0.value.isClosed }
            var replaced: NodeUplinkSession?
            if let current = sessions[source] {
                guard current.nodeID == nodeID, now - current.lastHeard > Self.staleAfter else {
                    return (.conflict, nil)
                }
                replaced = current
                sessions[source] = nil
            }
            guard sessions.count < limit else {
                if let replaced {
                    sessions[source] = replaced
                }
                return (.busy(retryAfter: NodeUplinkBudget.busyRetryAfter), nil)
            }
            sessions[source] = session
            return (.accept(session), replaced)
        }
        replaced?.close()
        return result
    }

    /// Nguồn đang có kết nối mở.
    public func activeSources() -> Set<InputSourceID> {
        lock.withLock { Set(sessions.filter { !$0.value.isClosed }.keys) }
    }

    /// Đóng mọi kết nối và thôi mọi yêu cầu (tắt máy con).
    public func closeAll() {
        setRequested([:])
    }

    private func finished(_ session: NodeUplinkSession) {
        lock.withLock {
            if sessions[session.source] === session {
                sessions[session.source] = nil
            }
        }
        // Dữ liệu đã tự đóng thì bộ giải nén đã nhận `close` kèm lý do.
        if session.closeReason == nil {
            deliver(session.source, .close(.ended))
        }
    }
}
