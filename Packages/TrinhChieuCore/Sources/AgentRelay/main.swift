// trinhchieu-mcp: cầu stdio ↔ ổ cắm Unix của Kết nối Claude (TX.1 mục 4.12).
//
// Claude Desktop hay Claude Code chạy tệp này như một máy chủ MCP stdio. Cầu chỉ chép dòng giữa stdin/stdout và
// ổ cắm `agent.sock` của Hệ thống; mọi việc MCP nằm trong ứng dụng (`AgentSession`). Cầu không gọi mạng.
// Trước khi nối: ổ cắm phải là ổ cắm thật (không phải liên kết mềm) của đúng người dùng; tệp mã chỉ chủ đọc được.
// Chưa nối được: yêu cầu nhận lỗi -32000, cầu thử nối lại ở yêu cầu kế. Không bao giờ ghi mã ra stderr.

import AgentLink
import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Thư mục `agent/`: biến `TRINHCHIEU_AGENT_DIR` (để test) hoặc thư mục dữ liệu của ứng dụng.
func agentDirectory() -> String {
    if let override = ProcessInfo.processInfo.environment["TRINHCHIEU_AGENT_DIR"], !override.isEmpty {
        return override
    }
    let home = FileManager.default.homeDirectoryForCurrentUser
    return AgentPaths.supportDirectory(home: home).appendingPathComponent(AgentPaths.directory).path
}

func stderrLine(_ text: String) {
    FileHandle.standardError.write(Data(("trinhchieu-mcp: " + text + "\n").utf8))
}

func writeAll(_ fd: Int32, _ bytes: [UInt8]) -> Bool {
    var offset = 0
    while offset < bytes.count {
        let written = bytes[offset...].withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        if written < 0 {
            if errno == EINTR { continue }
            return false
        }
        offset += written
    }
    return true
}

/// Đọc mã từ tệp: chỉ khi tệp thuộc đúng người dùng và không ai khác đọc được.
func readToken(directory: String) -> String? {
    let fd = open(directory + "/token", O_RDONLY | O_NOFOLLOW)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_uid == getuid(), AgentRelayLogic.isPrivateMode(UInt32(info.st_mode)) else {
        stderrLine("tệp mã có quyền không an toàn, bỏ qua")
        return nil
    }
    var buffer = [UInt8](repeating: 0, count: 128)
    let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
    guard count > 0 else { return nil }
    let token = String(decoding: buffer[0..<count], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    return AgentToken.isWellFormed(token) ? token : nil
}

func connectSocket(directory: String) -> Int32? {
    let path = directory + "/agent.sock"
    guard AgentPaths.fits(socketPath: path) else {
        stderrLine("đường ổ cắm quá dài")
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
        close(fd)
        return nil
    }
    return fd
}

/// Trạng thái nối, dùng chung giữa luồng đọc stdin và luồng đọc ổ cắm.
final class Relay: @unchecked Sendable {
    private let lock = NSLock()
    private var socketFD: Int32 = -1
    private let directory: String
    private let stdoutLock = NSLock()

    init(directory: String) {
        self.directory = directory
    }

    func emit(_ bytes: [UInt8]) {
        stdoutLock.lock()
        defer { stdoutLock.unlock() }
        _ = writeAll(STDOUT_FILENO, bytes)
    }

    /// Ổ cắm đang nối, hoặc thử nối mới (gửi dòng mã rồi mở luồng đọc).
    func currentSocket() -> Int32? {
        lock.lock()
        defer { lock.unlock() }
        if socketFD >= 0 { return socketFD }
        guard let token = readToken(directory: directory), let fd = connectSocket(directory: directory) else {
            return nil
        }
        guard writeAll(fd, Array((AgentHello.line(token: token) + "\n").utf8)) else {
            close(fd)
            return nil
        }
        socketFD = fd
        Thread.detachNewThread { [self] in self.pump(fd) }
        return fd
    }

    func drop(_ fd: Int32) {
        lock.lock()
        defer { lock.unlock() }
        if socketFD == fd {
            close(fd)
            socketFD = -1
        }
    }

    /// Chép ổ cắm → stdout cho tới khi Hệ thống đóng.
    func pump(_ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 64 << 10)
        while true {
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }
            emit(Array(buffer[0..<count]))
        }
        drop(fd)
    }

    func forward(_ line: String) {
        let bytes = Array((line + "\n").utf8)
        // Hai lượt: ổ cắm cũ có thể đã bị Hệ thống đóng (tắt công tắc, mở lại app); lượt sau nối mới.
        for _ in 0..<2 {
            guard let fd = currentSocket() else { break }
            if writeAll(fd, bytes) { return }
            drop(fd)
        }
        if let reply = AgentRelayLogic.unavailableReply(to: line) {
            emit(Array((reply + "\n").utf8))
        }
    }
}

signal(SIGPIPE, SIG_IGN)
let relay = Relay(directory: agentDirectory())
var framer = AgentLineFramer()
var input = [UInt8](repeating: 0, count: 64 << 10)
readLoop: while true {
    let count = input.withUnsafeMutableBytes { read(STDIN_FILENO, $0.baseAddress, $0.count) }
    if count < 0, errno == EINTR { continue }
    guard count > 0 else { break }
    for output in framer.feed(input[0..<count]) {
        switch output {
        case .line(let line):
            if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                relay.forward(line)
            }
        case .overflow:
            stderrLine("dòng vào quá 1 MiB, dừng")
            break readLoop
        }
    }
}
exit(0)
