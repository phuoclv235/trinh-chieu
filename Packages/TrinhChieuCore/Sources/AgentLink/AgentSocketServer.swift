import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Máy nghe ổ cắm Unix của Kết nối Claude (TY.1 mục 4, PR 2). Không cổng mạng: chỉ `agent/agent.sock` trong thư mục
/// dữ liệu của ứng dụng.
///
/// Bảo vệ, theo thứ tự: thư mục `0700` của đúng người dùng; ổ cắm `0600`; người nối phải cùng mã người dùng
/// (`getpeereid`, Linux `SO_PEERCRED`); dòng đầu phải là lời chào có mã 32 byte đúng (so thời gian hằng, sai 5 lần
/// trong 1 phút thì ngừng nhận 1 phút); tối đa ``AgentLimits/maxConnections`` kết nối (quá trần thì gửi
/// ``AgentHello/busyLine`` rồi đóng, để cầu báo lỗi rõ ngay). Mỗi lần ``start()`` sinh mã
/// mới và ghi `agent/token` (`0600`), nên mã cũ hết dùng.
///
/// Mỗi kết nối một luồng đọc riêng (không chiếm bể luồng Swift Concurrency); dòng xử lý tuần tự qua một
/// ``AgentSession`` riêng. Lỗi của một kết nối chỉ đóng kết nối đó.
public final class AgentSocketServer: @unchecked Sendable {
    public enum StartError: Error, Sendable, Equatable {
        case pathTooLong
        case unsafeDirectory
        case token
        case socket(Int32)
    }

    /// Hạn gửi lời chào sau khi nối.
    public static let helloTimeout: TimeInterval = 5

    public let directory: String
    private let makeSession: @Sendable () -> AgentSession
    private let now: @Sendable () -> TimeInterval
    private let onEvent: @Sendable (String) -> Void

    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var clients: Set<Int32> = []
    private var token = ""
    private var helloGuard = AgentHelloGuard()
    private var running = false

    /// - Parameters:
    ///   - directory: thư mục `agent/` (tạo nếu chưa có).
    ///   - makeSession: phiên mới cho mỗi kết nối.
    ///   - onEvent: dòng nhật ký ngắn (không chứa mã hay nội dung).
    public init(
        directory: String, makeSession: @escaping @Sendable () -> AgentSession,
        now: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSinceReferenceDate },
        onEvent: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.directory = directory
        self.makeSession = makeSession
        self.now = now
        self.onEvent = onEvent
    }

    public var socketPath: String { directory + "/agent.sock" }
    public var tokenPath: String { directory + "/token" }

    public var isRunning: Bool { lock.withLock { running } }

    /// Số kết nối đã qua lời chào và đang mở.
    public var connectionCount: Int { lock.withLock { clients.count } }

    /// Mở ổ cắm và bắt đầu nhận. Đang chạy thì không làm gì.
    public func start() throws(StartError) {
        if isRunning { return }
        guard AgentPaths.fits(socketPath: socketPath) else { throw .pathTooLong }
        try prepareDirectory()
        guard let fresh = Self.makeToken() else { throw .token }
        try writeToken(fresh)
        let fd = try openListener()
        lock.withLock {
            token = fresh
            listenFD = fd
            running = true
            helloGuard = AgentHelloGuard()
        }
        let thread = Thread { [weak self] in
            guard let self else {
                close(fd)
                return
            }
            self.acceptLoop(fd)
        }
        thread.name = "AgentSocketServer.accept"
        thread.start()
        onEvent("Mở ổ cắm Kết nối Claude")
    }

    /// Đóng ổ cắm, ngắt mọi kết nối, xoá ổ cắm và tệp mã.
    public func stop() {
        // Ngắt kết nối ngay trong khoá: luồng phục vụ chỉ đóng số hiệu của mình sau khi gỡ khỏi
        // `clients` (cũng trong khoá), nên không bao giờ ngắt nhầm số hiệu đã được cấp lại cho kết nối khác.
        // Ổ nghe do luồng nhận tự đóng khi thấy `running` tắt, cùng lý do.
        let wasRunning = lock.withLock { () -> Bool in
            let result = running
            for client in clients { _ = shutdown(client, Int32(SHUT_RDWR)) }
            listenFD = -1
            clients = []
            running = false
            token = ""
            return result
        }
        guard wasRunning else { return }
        unlink(socketPath)
        unlink(tokenPath)
        onEvent("Đóng ổ cắm Kết nối Claude")
    }

    // MARK: - Chuẩn bị

    private func prepareDirectory() throws(StartError) {
        if mkdir(directory, 0o700) != 0, errno != EEXIST { throw .unsafeDirectory }
        var info = stat()
        guard lstat(directory, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == getuid() else {
            throw .unsafeDirectory
        }
        if info.st_mode & 0o777 != 0o700, chmod(directory, 0o700) != 0 { throw .unsafeDirectory }
        // Ổ cắm cũ (app tắt đột ngột): chỉ xoá khi đúng là ổ cắm của mình, không đi theo liên kết mềm.
        var old = stat()
        if lstat(socketPath, &old) == 0 {
            guard (old.st_mode & S_IFMT) == S_IFSOCK, old.st_uid == getuid() else { throw .unsafeDirectory }
            unlink(socketPath)
        }
    }

    static func makeToken() -> String? {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<AgentToken.hexLength / 2).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return AgentToken.make(from: bytes)
    }

    private func writeToken(_ token: String) throws(StartError) {
        unlink(tokenPath)
        let fd = open(tokenPath, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw .token }
        defer { close(fd) }
        let bytes = Array((token + "\n").utf8)
        let written = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        guard fchmod(fd, 0o600) == 0, written == bytes.count else { throw .token }
    }

    private func openListener() throws(StartError) -> Int32 {
        #if canImport(Darwin)
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        #else
            let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard fd >= 0 else { throw .socket(errno) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            for (index, byte) in pathBytes.enumerated() { raw[index] = byte }
            raw[pathBytes.count] = 0
        }
        // Không đổi `umask` (chung cả tiến trình, làm hỏng quyền tệp của luồng khác). Khe hở giữa
        // `bind` và `chmod` vô hại: thư mục chứa là 0700 của chính mình, người khác không tới được.
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, chmod(socketPath, 0o600) == 0, listen(fd, 4) == 0 else {
            let code = errno
            close(fd)
            unlink(socketPath)
            throw .socket(code)
        }
        return fd
    }

    // MARK: - Nhận kết nối

    private func acceptLoop(_ fd: Int32) {
        defer { close(fd) }
        while lock.withLock({ running && listenFD == fd }) {
            // Chờ có kết nối tối đa 0,2 giây rồi xem lại `running`: `close` hay `shutdown` ổ nghe từ
            // luồng khác không đánh thức `accept` chắc chắn trên macOS.
            var waiting = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&waiting, 1, Self.acceptPollMilliseconds)
            if ready < 0 {
                if Self.isFatalListenError(errno) { return stopAfterFailure(fd) }
                continue
            }
            guard ready > 0 else { continue }
            let client = accept(fd, nil, nil)
            if client < 0 {
                let code = errno
                if Self.isFatalListenError(code) { return stopAfterFailure(fd) }
                // Lỗi thoáng qua (hết số hiệu tệp, hết bộ nhớ, khách bỏ ngang): nghỉ chút rồi nhận tiếp, không để
                // luồng nhận thoát trong khi Cài đặt vẫn báo đang chạy (K15).
                if code != EINTR, code != EAGAIN, code != ECONNABORTED {
                    usleep(Self.acceptRetryMicroseconds)
                }
                continue
            }
            guard isRunning else {
                close(client)
                return
            }
            #if canImport(Darwin)
                var one: Int32 = 1
                setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            #endif
            guard Self.peerUID(client) == getuid() else {
                onEvent("Từ chối kết nối của người dùng khác")
                close(client)
                continue
            }
            let thread = Thread { [weak self] in
                guard let self else {
                    close(client)
                    return
                }
                self.serve(client)
            }
            thread.name = "AgentSocketServer.client"
            thread.start()
        }
    }

    static func peerUID(_ fd: Int32) -> uid_t? {
        #if canImport(Darwin)
            var uid = uid_t()
            var gid = gid_t()
            return getpeereid(fd, &uid, &gid) == 0 ? uid : nil
        #else
            // `struct ucred { pid_t pid; uid_t uid; gid_t gid; }` (Glibc chỉ khai báo khi có _GNU_SOURCE).
            var credentials: (Int32, UInt32, UInt32) = (0, 0, 0)
            var size = socklen_t(MemoryLayout<(Int32, UInt32, UInt32)>.size)
            return getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &credentials, &size) == 0 ? credentials.1 : nil
        #endif
    }

    static let acceptPollMilliseconds: Int32 = 200
    static let acceptRetryMicroseconds: useconds_t = 100_000

    /// Ổ nghe không còn dùng được (đã đóng, sai số hiệu): chỉ những lỗi này làm luồng nhận dừng.
    static func isFatalListenError(_ code: Int32) -> Bool {
        code == EBADF || code == EINVAL || code == ENOTSOCK
    }

    /// Luồng nhận dừng vì ổ nghe hỏng mà chưa ai gọi ``stop()``: dọn như ``stop()`` để Cài đặt thấy đã tắt, không báo
    /// đang chạy trong khi không ai nối được.
    private func stopAfterFailure(_ fd: Int32) {
        guard lock.withLock({ running && listenFD == fd }) else { return }
        onEvent("Ổ cắm Kết nối Claude ngừng nhận kết nối, đã đóng")
        stop()
    }

    private func serve(_ fd: Int32) {
        defer { close(fd) }
        Self.setReceiveTimeout(fd, seconds: Self.helloTimeout)
        var framer = AgentLineFramer()
        var pending: [AgentLineFramer.Output] = []
        guard let hello = Self.readLine(fd, framer: &framer, pending: &pending) else { return }
        switch admit(fd, hello: hello) {
        case .accepted: break
        case .refused: return
        case .busy:
            // Đúng mã mà đã đủ kết nối: báo một dòng để cầu trả lỗi rõ ngay, khách không phải chờ hết hạn 30 giây.
            _ = Self.writeAll(fd, Array((AgentHello.busyLine + "\n").utf8))
            return
        }
        defer { lock.withLock { _ = clients.remove(fd) } }
        Self.setReceiveTimeout(fd, seconds: 0)
        let session = makeSession()
        while let output = Self.next(fd, framer: &framer, pending: &pending) {
            guard case .line(let line) = output else {
                let reply = AgentRPC.error(id: .null, code: AgentRPCCode.invalidRequest, message: "Dòng quá dài")
                _ = Self.writeAll(fd, Array((reply.line() + "\n").utf8))
                return
            }
            let replies = Self.wait { await session.handle(line: line) } ?? []
            for reply in replies where !Self.writeAll(fd, Array((reply + "\n").utf8)) {
                return
            }
        }
    }

    private enum Admission {
        case accepted
        /// Sai mã, đang tạm ngừng nhận hay đang đóng: đóng im lặng.
        case refused
        /// Đúng mã nhưng đã đủ kết nối.
        case busy
    }

    private func admit(_ fd: Int32, hello: String) -> Admission {
        lock.withLock {
            guard running, !token.isEmpty else { return .refused }
            guard helloGuard.check(line: hello, expected: token, at: now()) else {
                onEvent("Lời chào sai hoặc đang tạm ngừng nhận")
                return .refused
            }
            guard clients.count < AgentLimits.maxConnections else {
                onEvent("Đã đủ \(AgentLimits.maxConnections) kết nối")
                return .busy
            }
            clients.insert(fd)
            return .accepted
        }
    }

    // MARK: - Đọc, ghi

    private static func readLine(
        _ fd: Int32, framer: inout AgentLineFramer, pending: inout [AgentLineFramer.Output]
    ) -> String? {
        guard case .line(let line) = next(fd, framer: &framer, pending: &pending) else { return nil }
        return line
    }

    /// Dòng kế tiếp, hay `nil` khi kết nối đóng hoặc lỗi.
    private static func next(
        _ fd: Int32, framer: inout AgentLineFramer, pending: inout [AgentLineFramer.Output]
    ) -> AgentLineFramer.Output? {
        var buffer = [UInt8](repeating: 0, count: 16 << 10)
        while pending.isEmpty {
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            pending = framer.feed(buffer[0..<count])
        }
        return pending.removeFirst()
    }

    static func writeAll(_ fd: Int32, _ bytes: [UInt8]) -> Bool {
        var offset = 0
        while offset < bytes.count {
            #if canImport(Darwin)
                let written = bytes[offset...].withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            #else
                let written = bytes[offset...].withUnsafeBytes {
                    send(fd, $0.baseAddress, $0.count, Int32(MSG_NOSIGNAL))
                }
            #endif
            if written < 0 {
                if errno == EINTR { continue }
                return false
            }
            offset += written
        }
        return true
    }

    private static func setReceiveTimeout(_ fd: Int32, seconds: TimeInterval) {
        var value = timeval(tv_sec: Int(seconds), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &value, socklen_t(MemoryLayout<timeval>.size))
    }

    /// Chờ một việc async trên luồng đọc riêng (không phải luồng của bể Swift Concurrency).
    /// Chạy việc `async` của phiên và chờ ở luồng phục vụ. Việc chạy trên ``AgentSessionExecutor`` (hàng đợi riêng),
    /// không trên nhóm luồng Swift: nhóm luồng bận (dựng hình, giải mã, hay cả bộ test chạy song song) không làm Claude
    /// phải chờ (CI-40).
    private static func wait<Value: Sendable>(_ work: @escaping @Sendable () async -> Value) -> Value? {
        let box = ResultBox<Value>()
        let semaphore = DispatchSemaphore(value: 0)
        Task(executorPreference: AgentSessionExecutor.shared) {
            box.set(await work())
            semaphore.signal()
        }
        semaphore.wait()
        return box.take()
    }
}

private final class ResultBox<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value?

    func set(_ new: Value) { lock.withLock { value = new } }

    func take() -> Value? { lock.withLock { value } }
}

/// Nơi chạy việc `async` của các phiên Kết nối Claude: một hàng đợi GCD riêng, ngoài nhóm luồng Swift.
final class AgentSessionExecutor: TaskExecutor, @unchecked Sendable {
    static let shared = AgentSessionExecutor()

    private let queue = DispatchQueue(label: "AgentSocketServer.session", qos: .userInitiated, attributes: .concurrent)

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        let executor = asUnownedTaskExecutor()
        queue.async { job.runSynchronously(on: executor) }
    }
}
