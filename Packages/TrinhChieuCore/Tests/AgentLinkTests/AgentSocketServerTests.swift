import Foundation
import Testing

@testable import AgentLink

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Nối ổ cắm Unix như cầu `trinhchieu-mcp`, gửi và đọc từng dòng.
private final class TestClient: @unchecked Sendable {
    let fd: Int32
    private var framer = AgentLineFramer()
    private var pending: [String] = []

    init?(path: String) {
        #if canImport(Darwin)
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        #else
            let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard fd >= 0 else { return nil }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            for (index, byte) in bytes.enumerated() { raw[index] = byte }
            raw[bytes.count] = 0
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
        #if canImport(Darwin)
            // Máy chủ đóng kết nối (mã sai, quá số kết nối) rồi test vẫn gửi: `write` trên macOS phát SIGPIPE làm chết cả
            // tiến trình test (CI-27, signal 13). Ổ cắm của máy chủ đã đặt cờ này; ổ của test cũng phải đặt.
            var one: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        // 30 giây: đủ cho máy CI bận; bình thường trả lời trong vài mili giây.
        var timeout = timeval(tv_sec: 30, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        self.fd = fd
    }

    deinit { close(fd) }

    func send(_ line: String) {
        _ = AgentSocketServer.writeAll(fd, Array((line + "\n").utf8))
    }

    /// Dòng kế tiếp, hay `nil` khi máy chủ đóng kết nối hoặc hết 30 giây.
    /// Đọc dòng kế tiếp ở một luồng riêng, không giữ luồng của nhóm luồng Swift: máy chủ cần nhóm luồng đó để trả lời
    /// (`AgentSession.handle` là `async`). Đọc chặn ngay trong test (chạy trên nhóm luồng) làm cạn nhóm luồng trên máy ít
    /// nhân như máy CI macOS 3 nhân, máy chủ không trả lời được tới hết hạn chờ (CI-40).
    func next() async -> String? {
        await withCheckedContinuation { continuation in
            let thread = Thread { continuation.resume(returning: self.receive()) }
            thread.start()
        }
    }

    func receive() -> String? {
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while pending.isEmpty {
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            guard count > 0 else { return nil }
            for output in framer.feed(buffer[0..<count]) {
                if case .line(let line) = output { pending.append(line) }
            }
        }
        return pending.removeFirst()
    }
}

/// Thư mục tạm ngắn (đường ổ cắm tối đa 103 byte).
private func makeDirectory() -> String {
    "/tmp/tc-agent-\(UUID().uuidString.prefix(8))"
}

private func mode(_ path: String) -> UInt32 {
    var info = stat()
    guard lstat(path, &info) == 0 else { return 0 }
    return UInt32(info.st_mode) & 0o777
}

private func readToken(_ server: AgentSocketServer) -> String {
    ((try? String(contentsOfFile: server.tokenPath, encoding: .utf8)) ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

@Suite("Ổ cắm Kết nối Claude (TY.1 PR 2)")
struct AgentSocketServerTests {
    private func makeServer(_ directory: String) -> AgentSocketServer {
        AgentSocketServer(
            directory: directory,
            makeSession: { AgentSession(host: FakeHost(), serverVersion: "test") })
    }

    @Test("Mở: thư mục 0700, ổ cắm và tệp mã 0600, mã 64 hex; đóng thì xoá cả hai")
    func permissions() async throws {
        let directory = makeDirectory()
        let server = makeServer(directory)
        try server.start()
        #expect(mode(directory) == 0o700)
        #expect(mode(server.socketPath) == 0o600)
        #expect(mode(server.tokenPath) == 0o600)
        #expect(AgentToken.isWellFormed(readToken(server)))
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: server.socketPath))
        #expect(!FileManager.default.fileExists(atPath: server.tokenPath))
        try? FileManager.default.removeItem(atPath: directory)
    }

    @Test("Lời chào đúng: bắt tay MCP qua ổ cắm thật")
    func handshake() async throws {
        let directory = makeDirectory()
        let server = makeServer(directory)
        try server.start()
        defer {
            server.stop()
            try? FileManager.default.removeItem(atPath: directory)
        }
        let client = try #require(TestClient(path: server.socketPath))
        client.send(AgentHello.line(token: readToken(server)))
        client.send(
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"thu","version":"1"}}}"#
        )
        let reply = try #require(await client.next().flatMap(AgentJSON.parse))
        #expect(reply["id"]?.integerValue == 1)
        #expect(reply["result"]?["protocolVersion"]?.stringValue == "2025-06-18")
    }

    @Test("Nhóm luồng Swift bận hết: máy chủ vẫn trả lời ngay (CI-40)")
    func answersWhilePoolBusy() async throws {
        let directory = makeDirectory()
        let server = makeServer(directory)
        try server.start()
        defer {
            server.stop()
            try? FileManager.default.removeItem(atPath: directory)
        }
        let client = try #require(TestClient(path: server.socketPath))
        let hello = AgentHello.line(token: readToken(server))
        // Chiếm mọi luồng của nhóm 2,5 giây (ngủ chặn, cố ý), rồi hỏi máy chủ từ một luồng riêng.
        let hogs = (0..<(ProcessInfo.processInfo.activeProcessorCount + 2)).map { _ in
            Task.detached { usleep(2_500_000) }
        }
        let elapsed: TimeInterval? = await withCheckedContinuation { continuation in
            let thread = Thread {
                Thread.sleep(forTimeInterval: 0.3)
                let start = Date()
                client.send(hello)
                client.send(#"{"jsonrpc":"2.0","id":5,"method":"ping"}"#)
                let reply = client.receive()
                continuation.resume(returning: reply == nil ? nil : Date().timeIntervalSince(start))
            }
            thread.start()
        }
        for hog in hogs { await hog.value }
        let seconds = try #require(elapsed)
        #expect(seconds < 1.5)
    }

    @Test("Mã sai: đóng kết nối, không trả lời; mã cũ sau khi mở lại cũng sai")
    func wrongToken() async throws {
        let directory = makeDirectory()
        let server = makeServer(directory)
        try server.start()
        let old = readToken(server)
        server.stop()
        try server.start()
        defer {
            server.stop()
            try? FileManager.default.removeItem(atPath: directory)
        }
        #expect(old != readToken(server))
        let client = try #require(TestClient(path: server.socketPath))
        client.send(AgentHello.line(token: old))
        client.send(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#)
        #expect(await client.next() == nil)
    }

    @Test("Không chào mà gửi lệnh ngay: bị đóng")
    func noHello() async throws {
        let directory = makeDirectory()
        let server = makeServer(directory)
        try server.start()
        defer {
            server.stop()
            try? FileManager.default.removeItem(atPath: directory)
        }
        let client = try #require(TestClient(path: server.socketPath))
        client.send(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#)
        #expect(await client.next() == nil)
    }

    @Test("Tối đa 4 kết nối; kết nối thừa nhận dòng busy rồi bị đóng, không treo (K14)")
    func connectionLimit() async throws {
        let directory = makeDirectory()
        let server = makeServer(directory)
        try server.start()
        defer {
            server.stop()
            try? FileManager.default.removeItem(atPath: directory)
        }
        let token = readToken(server)
        var open: [TestClient] = []
        for index in 0..<AgentLimits.maxConnections {
            let client = try #require(TestClient(path: server.socketPath))
            client.send(AgentHello.line(token: token))
            client.send(#"{"jsonrpc":"2.0","id":\#(index),"method":"ping"}"#)
            #expect(await client.next() != nil)
            open.append(client)
        }
        let extra = try #require(TestClient(path: server.socketPath))
        extra.send(AgentHello.line(token: token))
        extra.send(#"{"jsonrpc":"2.0","id":9,"method":"ping"}"#)
        #expect(await extra.next() == AgentHello.busyLine)
        #expect(await extra.next() == nil)
        #expect(open.count == AgentLimits.maxConnections)
        // Sai mã khi đã đủ kết nối: vẫn đóng im lặng (mục 4.4), không lộ là mã sai hay đủ chỗ.
        let wrong = try #require(TestClient(path: server.socketPath))
        wrong.send(AgentHello.line(token: String(repeating: "0", count: AgentToken.hexLength)))
        #expect(await wrong.next() == nil)
    }

    @Test("Ổ cắm cũ còn lại (app tắt đột ngột): mở lại được; liên kết mềm ở chỗ ổ cắm: từ chối")
    func staleSocket() async throws {
        let directory = makeDirectory()
        let server = makeServer(directory)
        try server.start()
        // Giả app tắt đột ngột: không gọi stop, ổ cắm còn trên đĩa.
        let second = makeServer(directory)
        try second.start()
        second.stop()
        server.stop()
        _ = mkdir(directory, 0o700)
        let target = directory + "/khac"
        FileManager.default.createFile(atPath: target, contents: Data())
        _ = symlink(target, server.socketPath)
        #expect(throws: AgentSocketServer.StartError.unsafeDirectory) { try server.start() }
        try? FileManager.default.removeItem(atPath: directory)
    }
}
