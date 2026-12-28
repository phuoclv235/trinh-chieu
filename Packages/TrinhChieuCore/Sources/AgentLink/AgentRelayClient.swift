import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Sổ của cầu `trinhchieu-mcp` (TY.1 mục 4.12), phần thuần: nhớ bắt tay của khách để phát lại khi nối lại, theo dõi yêu
/// cầu đang chờ của từng lần nối để trả lỗi khi ổ cắm đóng giữa chừng, nuốt lời đáp của lần phát lại.
///
/// Mỗi lần nối ổ cắm là một `generation` mới. Hệ thống tạo ``AgentSession`` mới cho mỗi lần nối, nên phiên mới chưa
/// `initialize`: cầu gửi lại dòng `initialize` của khách (đổi `id` thành ``replayIDPrefix``…) và
/// `notifications/initialized` trước yêu cầu đầu tiên. Khách không biết đã nối lại.
public struct AgentRelayState: Sendable {
    /// `id` của lần phát lại `initialize`, kèm số thứ tự; khách MCP dùng số hay chuỗi khác hẳn.
    public static let replayIDPrefix = "trinhchieu-mcp-replay-"

    /// Dòng `initialize` gần nhất của khách, nguyên văn.
    public private(set) var initializeLine: String?
    /// Dòng `notifications/initialized` của khách.
    public private(set) var initializedNotice: String?

    private var replayCount = 0
    /// Lần nối đã có `initialize` (của khách hay phát lại).
    private var handshaken: Set<Int> = []
    /// Yêu cầu đã ghi vào ổ cắm, chưa có lời đáp: khoá là `id` dạng dòng JSON.
    private var pending: [String: (id: AgentJSON, generation: Int)] = [:]
    /// `id` của lần phát lại đang chờ lời đáp (để nuốt).
    private var swallow: [String: Int] = [:]
    /// Lần nối bị Hệ thống từ chối vì đã đủ kết nối.
    private var busy: Set<Int> = []

    public init() {}

    /// Số yêu cầu đang chờ lời đáp, mọi lần nối.
    public var pendingCount: Int { pending.count }

    /// Các dòng phải ghi vào lần nối `generation` cho một dòng của khách: dòng phát lại bắt tay (nếu cần) rồi chính dòng
    /// đó. Ghi nhận yêu cầu đang chờ.
    public mutating func outgoing(_ line: String, generation: Int) -> [String] {
        let object = AgentJSON.parse(line)?.objectValue
        let method = object?["method"]?.stringValue
        var lines: [String] = []
        if method == "initialize" {
            initializeLine = line
            handshaken.insert(generation)
        } else if !handshaken.contains(generation), let replay = replayLines(skippingNotice: method) {
            handshaken.insert(generation)
            replayCount += 1
            let id = AgentJSON.string(Self.replayIDPrefix + String(replayCount))
            swallow[id.line()] = generation
            lines.append(Self.replacingID(in: replay.initialize, with: id))
            lines += replay.notice.map { [$0] } ?? []
        }
        if method == "notifications/initialized" {
            initializedNotice = line
        }
        if method != nil, let id = object?["id"], AgentSession.isValidID(id) {
            pending[id.line()] = (id, generation)
        }
        lines.append(line)
        return lines
    }

    /// Dòng của Hệ thống ở lần nối `generation`: trả dòng chuyển cho khách, hay `nil` khi cầu giữ lại (lời đáp phát lại,
    /// lời từ chối vì đủ kết nối).
    public mutating func incoming(_ line: String, generation: Int) -> String? {
        if AgentHello.isBusy(line) {
            busy.insert(generation)
            return nil
        }
        guard let object = AgentJSON.parse(line)?.objectValue, object["method"] == nil, let id = object["id"] else {
            return line
        }
        let key = id.line()
        if swallow[key] == generation {
            swallow[key] = nil
            return nil
        }
        if pending[key]?.generation == generation {
            pending[key] = nil
        }
        return line
    }

    /// Lần nối `generation` đã đóng: lỗi `-32000` cho từng yêu cầu còn chờ của nó (chữ "đã đủ kết nối" nếu Hệ thống
    /// từ chối vì trần). Lần nối sau phải bắt tay lại.
    public mutating func closed(generation: Int) -> [String] {
        let message = busy.contains(generation) ? AgentLinkText.busy : AgentLinkText.unavailable
        let waiting = pending.filter { $0.value.generation == generation }
        for key in waiting.keys { pending[key] = nil }
        swallow = swallow.filter { $0.value != generation }
        // Giữ dấu "đã đủ" của lần nối này: yêu cầu ghi vào sổ ngay sau khi lần nối đóng vẫn phải nhận đúng lời (CI-63).
        busy = busy.filter { $0 >= generation }
        handshaken.remove(generation)
        return waiting.values.map { AgentRPC.error(id: $0.id, code: AgentRPCCode.serverError, message: message).line() }
            .sorted()
    }

    private func replayLines(skippingNotice method: String?) -> (initialize: String, notice: String?)? {
        guard let initializeLine else { return nil }
        // Khách đang tự gửi `notifications/initialized` thì không gửi thêm bản cũ.
        return (initializeLine, method == "notifications/initialized" ? nil : initializedNotice)
    }

    static func replacingID(in line: String, with id: AgentJSON) -> String {
        guard var object = AgentJSON.parse(line)?.objectValue else { return line }
        object["id"] = id
        return AgentJSON.object(object).line()
    }
}

/// Cầu stdio ↔ ổ cắm của Kết nối Claude: nối ổ cắm (kiểm chủ, quyền tệp mã), gửi lời chào, chép dòng hai chiều,
/// tự nối lại và bắt tay lại khi Hệ thống đóng ổ cắm (tắt, bật công tắc; mở lại app). `trinhchieu-mcp` chỉ là vòng đọc
/// stdin quanh kiểu này; test chạy nó với ổ cắm thật trên Linux.
public final class AgentRelayClient: @unchecked Sendable {
    /// Một lần nối. Luồng đọc của lần nối là chủ của số hiệu: chỉ nó đóng, và đóng trong `lock` để luồng ghi không bao giờ
    /// ghi vào số hiệu đã được cấp lại.
    final class Connection: @unchecked Sendable {
        let generation: Int
        private let lock = NSLock()
        private var fd: Int32
        private let finished = DispatchSemaphore(value: 0)

        init(fd: Int32, generation: Int) {
            self.fd = fd
            self.generation = generation
        }

        var descriptor: Int32 { lock.withLock { fd } }

        func write(_ bytes: [UInt8]) -> Bool {
            lock.withLock { fd >= 0 && AgentRelayClient.writeAll(fd, bytes) }
        }

        func close() {
            lock.withLock {
                if fd >= 0 { _ = systemClose(fd) }
                fd = -1
            }
            finished.signal()
        }

        /// Chờ luồng đọc kết thúc (Hệ thống đã đóng thì dữ liệu còn lại được đọc hết trước khi gặp cuối luồng).
        func waitFinished(timeout: TimeInterval) -> Bool {
            guard finished.wait(timeout: .now() + timeout) == .success else { return false }
            finished.signal()  // để người chờ khác cũng qua
            return true
        }
    }

    public let directory: String
    private let emit: @Sendable (String) -> Void
    private let log: @Sendable (String) -> Void

    private let lock = NSLock()
    private var state = AgentRelayState()
    private var current: Connection?
    private var generation = 0

    /// - Parameters:
    ///   - directory: thư mục `agent/`.
    ///   - emit: ghi một dòng (không kèm `\n`) ra cho khách. Gọi từ nhiều luồng, mỗi lần một dòng trọn.
    ///   - log: dòng lỗi ngắn ra stderr; không bao giờ chứa mã.
    public init(
        directory: String, emit: @escaping @Sendable (String) -> Void,
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.directory = directory
        self.emit = emit
        self.log = log
    }

    /// Đang nối ổ cắm.
    public var isConnected: Bool { lock.withLock { current != nil } }

    /// Số yêu cầu đã gửi chưa có lời đáp.
    public var pendingCount: Int { lock.withLock { state.pendingCount } }

    /// Chuyển một dòng của khách. Chưa nối được: yêu cầu nhận lỗi `-32000` ngay. Ghi hỏng (Hệ thống vừa đóng): chờ luồng
    /// đọc trả lỗi cho yêu cầu, yêu cầu sau nối lại.
    public func forward(_ line: String) {
        guard let connection = currentConnection() else {
            if let reply = AgentRelayLogic.unavailableReply(to: line) { emit(reply) }
            return
        }
        let lines = lock.withLock { state.outgoing(line, generation: connection.generation) }
        let bytes = Array(lines.map { $0 + "\n" }.joined().utf8)
        if connection.write(bytes), lock.withLock({ current === connection }) { return }
        // Hệ thống đã đóng phía bên kia: luồng đọc sẽ đọc nốt (có thể là lời từ chối vì đủ kết nối) rồi trả lỗi cho mọi
        // yêu cầu đang chờ của lần nối này, kể cả yêu cầu vừa ghi hỏng.
        if !connection.waitFinished(timeout: 2) {
            _ = shutdown(connection.descriptor, Int32(SHUT_RDWR))
            return
        }
        // Luồng đọc có thể đã trả lỗi xong trước khi yêu cầu này kịp vào sổ: trả nốt, không để khách chờ mãi (CI-63).
        let late = lock.withLock { state.closed(generation: connection.generation) }
        for reply in late { emit(reply) }
    }

    /// Đóng lần nối đang mở (khách thoát).
    public func stop() {
        guard let connection = lock.withLock({ current }) else { return }
        _ = shutdown(connection.descriptor, Int32(SHUT_RDWR))
        _ = connection.waitFinished(timeout: 2)
    }

    private func currentConnection() -> Connection? {
        lock.lock()
        defer { lock.unlock() }
        if let current { return current }
        guard let token = Self.readToken(directory: directory, log: log),
            let fd = Self.connectSocket(directory: directory, log: log)
        else { return nil }
        guard Self.writeAll(fd, Array((AgentHello.line(token: token) + "\n").utf8)) else {
            _ = systemClose(fd)
            return nil
        }
        generation += 1
        let connection = Connection(fd: fd, generation: generation)
        current = connection
        let thread = Thread { [self] in self.pump(connection) }
        thread.name = "AgentRelayClient.pump"
        thread.start()
        return connection
    }

    /// Chép ổ cắm → khách theo từng dòng cho tới khi Hệ thống đóng.
    private func pump(_ connection: Connection) {
        let fd = connection.descriptor
        var framer = AgentLineFramer()
        var buffer = [UInt8](repeating: 0, count: 64 << 10)
        reading: while true {
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }
            for output in framer.feed(buffer[0..<count]) {
                guard case .line(let line) = output else {
                    log("dòng từ Hệ thống quá 1 MiB, nối lại")
                    break reading
                }
                if let forwarded = lock.withLock({ state.incoming(line, generation: connection.generation) }) {
                    emit(forwarded)
                }
            }
        }
        let replies = lock.withLock { () -> [String] in
            if current === connection { current = nil }
            return state.closed(generation: connection.generation)
        }
        for reply in replies { emit(reply) }
        connection.close()
    }

    // MARK: - Ổ cắm

    /// Đọc mã từ tệp: chỉ khi tệp thuộc đúng người dùng và không ai khác đọc được.
    static func readToken(directory: String, log: (String) -> Void) -> String? {
        let fd = open(directory + "/token", O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { _ = systemClose(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), AgentRelayLogic.isPrivateMode(UInt32(info.st_mode))
        else {
            log("tệp mã có quyền không an toàn, bỏ qua")
            return nil
        }
        var buffer = [UInt8](repeating: 0, count: 128)
        let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
        guard count > 0 else { return nil }
        let token = String(decoding: buffer[0..<count], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return AgentToken.isWellFormed(token) ? token : nil
    }

    /// Nối `agent.sock`: chỉ khi là ổ cắm thật (không phải liên kết mềm) của đúng người dùng.
    static func connectSocket(directory: String, log: (String) -> Void) -> Int32? {
        let path = directory + "/agent.sock"
        guard AgentPaths.fits(socketPath: path) else {
            log("đường ổ cắm quá dài")
            return nil
        }
        var info = stat()
        guard lstat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFSOCK, info.st_uid == getuid() else { return nil }
        #if canImport(Darwin)
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        #else
            let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard fd >= 0 else { return nil }
        #if canImport(Darwin)
            var one: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            for (index, byte) in pathBytes.enumerated() { raw[index] = byte }
            raw[pathBytes.count] = 0
        }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            _ = systemClose(fd)
            return nil
        }
        return fd
    }

    /// Ghi trọn; ổ cắm đã đóng thì trả `false`, không phát `SIGPIPE`.
    static func writeAll(_ fd: Int32, _ bytes: [UInt8]) -> Bool {
        AgentSocketServer.writeAll(fd, bytes)
    }
}

/// `close` của hệ điều hành: trong lớp có hàm `close()` riêng nên gọi qua tên khác.
@inline(__always)
private func systemClose(_ fd: Int32) -> Int32 {
    close(fd)
}
