import ControlLink
import CoreModel
import Foundation
import Network
import Synchronization
import Testing

@testable import TrinhChieu

/// TL.13 PR 2: kết nối Telnet tới grandMA2, thử với một "PC MA2 giả" nghe TCP trên máy này. Không nối tới máy thật.
@Suite("grandMA2 qua Telnet: máy giả")
struct GrandMA2LinkTests {
    static let exec = GrandMA2Command.Executor(page: 1, number: 5)

    @Test("Gửi thử: nối, đăng nhập, không gửi lệnh nào")
    func probe() async throws {
        let server = try await FakeMA2.start(password: "pw")
        defer { server.stop() }
        let link = GrandMA2Link(host: "127.0.0.1", port: server.port, user: "telnet", password: "pw")
        defer { link.stop() }
        let result = await link.probe()
        #expect(result == .ok(reply: "Đã vào · telnet"))
        #expect(server.lines == ["Login \"telnet\" \"pw\""])
    }

    @Test("Gửi lệnh: đăng nhập rồi gửi đúng dòng; lần sau dùng lại kết nối")
    func sendCommands() async throws {
        let server = try await FakeMA2.start(password: "pw")
        defer { server.stop() }
        let link = GrandMA2Link(host: "127.0.0.1", port: server.port, user: "telnet", password: "pw")
        defer { link.stop() }
        #expect(await link.send(.gotoCue(cue: 3, Self.exec)) == .ok(reply: "Đã vào · telnet"))
        #expect(await link.send(.fader(Self.exec, percent: 60)) == .ok(reply: nil))
        try await Task.sleep(for: .milliseconds(200))
        #expect(server.lines == ["Login \"telnet\" \"pw\"", "Goto Cue 3 Executor 1.5", "Executor 1.5 At 60"])
        #expect(server.connections == 1)
    }

    @Test("Sai mật khẩu: báo lỗi mật khẩu, không gửi lệnh")
    func wrongPassword() async throws {
        let server = try await FakeMA2.start(password: "dung")
        defer { server.stop() }
        let link = GrandMA2Link(host: "127.0.0.1", port: server.port, user: "telnet", password: "sai")
        defer { link.stop() }
        let result = await link.send(.go(Self.exec))
        guard case .failed(_, let fault) = result else {
            Issue.record("phải báo lỗi, nhận \(result)")
            return
        }
        #expect(fault == .password)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!server.lines.contains("Go Executor 1.5"))
    }

    @Test("Không có PC nghe: báo lỗi trong 2 giây, lệnh không chạy muộn khi PC bật lên")
    func nobodyListening() async throws {
        let port = UInt16.random(in: 50_000...59_000)
        let link = GrandMA2Link(host: "127.0.0.1", port: port, user: "telnet", password: "pw")
        defer { link.stop() }
        let start = ContinuousClock.now
        let result = await link.send(.go(Self.exec))
        #expect(ContinuousClock.now - start < .seconds(3))
        guard case .failed = result else {
            Issue.record("phải báo lỗi, nhận \(result)")
            return
        }
        // PC bật lên ở đúng cổng đó: kết nối tự nối lại nhưng không gửi "Go" cũ.
        let server = try await FakeMA2.start(password: "pw", port: port)
        defer { server.stop() }
        try await Task.sleep(for: .seconds(3))
        #expect(!server.lines.contains("Go Executor 1.5"))
    }

    @Test("Lệnh không hợp lệ bị từ chối trước khi nối")
    func invalidCommand() async {
        let link = GrandMA2Link(host: "127.0.0.1", port: 1, user: "telnet", password: "pw")
        defer { link.stop() }
        let result = await link.send(.raw("Go\r\nOff"))
        #expect(result == .failed("Lệnh grandMA2 không hợp lệ.", .other))
    }
}

/// PC grandMA2 giả: chào như MA2, nhận `Login "tên" "mật khẩu"`, trả "Logged in as …" hay "Login failed", ghi lại
/// mọi dòng nhận được (bỏ `\r\n`).
private final class FakeMA2: @unchecked Sendable {
    private let listener: NWListener
    private let password: String
    private let state = Mutex<(lines: [String], connections: Int)>(([], 0))
    private let queue = DispatchQueue(label: "test.fake-ma2")

    var port: UInt16 { listener.port?.rawValue ?? 0 }
    var lines: [String] { state.withLock { $0.lines } }
    var connections: Int { state.withLock { $0.connections } }

    private init(listener: NWListener, password: String) {
        self.listener = listener
        self.password = password
    }

    static func start(password: String, port: UInt16? = nil) async throws -> FakeMA2 {
        let nwPort = port.flatMap(NWEndpoint.Port.init(rawValue:)) ?? .any
        let listener = try NWListener(using: .tcp, on: nwPort)
        let server = FakeMA2(listener: listener, password: password)
        listener.newConnectionHandler = { [server] connection in server.accept(connection) }
        listener.start(queue: server.queue)
        for _ in 0..<50 where server.port == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(50))
        return server
    }

    func stop() {
        listener.cancel()
    }

    private func accept(_ connection: NWConnection) {
        state.withLock { $0.connections += 1 }
        connection.start(queue: queue)
        // MA2 thật chào và hiện như đã vào bằng khách: lớp mạng không được tính dòng này.
        let hello = "\u{1B}[32mWelcome to grandMA2\r\nLogged in as Guest\r\n[Channel]>"
        connection.send(content: Data(hello.utf8), completion: .contentProcessed { _ in })
        receive(connection, pending: "")
    }

    private func receive(_ connection: NWConnection, pending: String) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [self] data, _, done, error in
            var buffer = pending + String(decoding: data ?? Data(), as: UTF8.self)
            while let range = buffer.range(of: "\r\n") {
                let line = String(buffer[..<range.lowerBound])
                buffer.removeSubrange(..<range.upperBound)
                state.withLock { $0.lines.append(line) }
                if line.hasPrefix("Login ") {
                    let reply =
                        line.hasSuffix("\"\(password)\"") ? "Logged in as telnet\r\n" : "Login failed\r\n"
                    connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in })
                }
            }
            if done || error != nil {
                connection.cancel()
            } else {
                receive(connection, pending: buffer)
            }
        }
    }
}
