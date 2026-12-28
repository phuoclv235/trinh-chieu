import Foundation
import Testing

@testable import AgentLink

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Dòng cầu ghi ra cho khách (thay stdout), chờ được theo số dòng.
private final class Outbox: @unchecked Sendable {
    private let condition = NSCondition()
    private var lines: [String] = []

    func append(_ line: String) {
        condition.lock()
        lines.append(line)
        condition.broadcast()
        condition.unlock()
    }

    var all: [String] {
        condition.lock()
        defer { condition.unlock() }
        return lines
    }

    /// Chờ tới khi có ít nhất `count` dòng, tối đa `timeout` giây (chờ trên luồng riêng, không giữ nhóm luồng Swift).
    func wait(count: Int, timeout: TimeInterval = 10) async -> [String] {
        await withCheckedContinuation { continuation in
            let thread = Thread {
                let deadline = Date().addingTimeInterval(timeout)
                self.condition.lock()
                while self.lines.count < count, self.condition.wait(until: deadline) {}
                let result = self.lines
                self.condition.unlock()
                continuation.resume(returning: result)
            }
            thread.start()
        }
    }
}

/// Host giữ bước cho phép tới khi test thả (tối đa 2 phút), để có yêu cầu còn chờ khi Hệ thống đóng ổ cắm, kể cả khi
/// máy CI chậm.
private final class SlowHost: AgentToolHost, @unchecked Sendable {
    private let lock = NSLock()
    private var released = false

    func release() { lock.withLock { released = true } }

    func gate() async -> AgentGate { AgentGate(settings: AgentLinkSettings(enabled: true), locked: false) }
    func approval(for client: AgentClientInfo) async -> AgentApproval {
        for _ in 0..<2_400 where !lock.withLock({ released }) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return .allowed
    }
    func run(_ call: AgentCall, client: AgentClientInfo) async -> AgentToolOutcome { .done("Xong", [:]) }
}

private let initializeLine =
    #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"claude-code","version":"2.1"}}}"#
private let initializedNotice = #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#

private func makeDirectory() -> String {
    "/tmp/tc-relay-\(UUID().uuidString.prefix(8))"
}

/// Chờ một điều kiện (trên luồng riêng), tối đa `timeout` giây.
private func eventually(timeout: TimeInterval = 5, _ check: @escaping @Sendable () -> Bool) async -> Bool {
    await withCheckedContinuation { continuation in
        let thread = Thread {
            let deadline = Date().addingTimeInterval(timeout)
            while !check(), Date() < deadline { usleep(10_000) }
            continuation.resume(returning: check())
        }
        thread.start()
    }
}

private func parsed(_ line: String) -> AgentJSON? { AgentJSON.parse(line) }

@Suite("Cầu trinhchieu-mcp với ổ cắm thật (K5, K14, K19)")
struct AgentRelayClientTests {
    private func makeServer(_ directory: String, host: any AgentToolHost = FakeHost()) -> AgentSocketServer {
        AgentSocketServer(directory: directory, makeSession: { AgentSession(host: host, serverVersion: "test") })
    }

    @Test("Tắt rồi bật công tắc (mã mới): lệnh sau chạy được, khách không phải initialize lại (K5)")
    func reconnectReplaysHandshake() async throws {
        let directory = makeDirectory()
        let server = makeServer(directory)
        try server.start()
        defer {
            server.stop()
            try? FileManager.default.removeItem(atPath: directory)
        }
        let outbox = Outbox()
        let relay = AgentRelayClient(directory: directory, emit: outbox.append)
        defer { relay.stop() }
        relay.forward(initializeLine)
        relay.forward(initializedNotice)
        relay.forward(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#)
        let first = await outbox.wait(count: 2)
        #expect(first.count == 2)
        #expect(parsed(first[1])?["result"]?["tools"] != nil)

        server.stop()
        #expect(await eventually { !relay.isConnected })
        try server.start()
        relay.forward(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        let after = await outbox.wait(count: 3)
        #expect(after.count == 3)
        let reply = try #require(after.last.flatMap(parsed))
        #expect(reply["id"]?.integerValue == 2)
        #expect(reply["result"]?["tools"] != nil)
        #expect(reply["error"] == nil)
        // Lời đáp của lần phát lại `initialize` không lọt ra cho khách.
        #expect(!after.contains { $0.contains(AgentRelayState.replayIDPrefix) })
        #expect(after.filter { parsed($0)?["result"]?["protocolVersion"] != nil }.count == 1)
    }

    @Test("Quá trần kết nối: máy chủ trả lỗi `busy` rõ ràng, khách không chờ hết hạn 30 giây (K14)")
    func busyAnswersFast() async throws {
        let directory = makeDirectory()
        let server = makeServer(directory)
        try server.start()
        defer {
            server.stop()
            try? FileManager.default.removeItem(atPath: directory)
        }
        var relays: [AgentRelayClient] = []
        for index in 0..<AgentLimits.maxConnections {
            let outbox = Outbox()
            let relay = AgentRelayClient(directory: directory, emit: outbox.append)
            relay.forward(#"{"jsonrpc":"2.0","id":\#(index),"method":"ping"}"#)
            #expect(await outbox.wait(count: 1).count == 1)
            relays.append(relay)
        }
        #expect(server.connectionCount == AgentLimits.maxConnections)

        let outbox = Outbox()
        let extra = AgentRelayClient(directory: directory, emit: outbox.append)
        // Không đo đồng hồ (CI-53): lời "busy" là dòng máy chủ gửi, cầu không có hạn chờ riêng, nên có lời đáp mang
        // đúng chữ `busy` là đủ chứng minh khách không phải chờ hết hạn 30 giây. Hạn chờ dài chỉ để test không treo.
        extra.forward(#"{"jsonrpc":"2.0","id":9,"method":"ping"}"#)
        let lines = await outbox.wait(count: 1, timeout: 60)
        let reply = try #require(lines.first.flatMap(parsed))
        #expect(server.connectionCount == AgentLimits.maxConnections)
        #expect(reply["id"]?.integerValue == 9)
        #expect(reply["error"]?["code"]?.integerValue == AgentRPCCode.serverError)
        #expect(reply["error"]?["message"]?.stringValue == AgentLinkText.busy)
        #expect(!lines.contains { $0.contains("agentLink") })

        // Đóng bớt một khách thì khách thừa nối được ở lệnh kế.
        relays.removeLast().stop()
        #expect(await eventually { server.connectionCount < AgentLimits.maxConnections })
        extra.forward(#"{"jsonrpc":"2.0","id":10,"method":"ping"}"#)
        let next = await outbox.wait(count: 2)
        #expect(next.count == 2 && parsed(next[1])?["result"] != nil)
        extra.stop()
        for relay in relays { relay.stop() }
    }

    @Test("Hệ thống đóng ổ cắm khi còn yêu cầu chờ: yêu cầu nhận -32000 ngay (K19)")
    func pendingRequestsGetErrorOnClose() async throws {
        let directory = makeDirectory()
        let host = SlowHost()
        let server = makeServer(directory, host: host)
        try server.start()
        defer {
            host.release()
            try? FileManager.default.removeItem(atPath: directory)
        }
        let outbox = Outbox()
        let relay = AgentRelayClient(directory: directory, emit: outbox.append)
        defer { relay.stop() }
        relay.forward(initializeLine)
        relay.forward(initializedNotice)
        #expect(await outbox.wait(count: 1).count == 1)
        relay.forward(#"{"jsonrpc":"2.0","id":"cho","method":"tools/list"}"#)
        #expect(await eventually { relay.pendingCount == 1 })
        server.stop()
        let lines = await outbox.wait(count: 2, timeout: 3)
        let reply = try #require(lines.count == 2 ? parsed(lines[1]) : nil)
        #expect(reply["id"]?.stringValue == "cho")
        #expect(reply["error"]?["code"]?.integerValue == AgentRPCCode.serverError)
        #expect(relay.pendingCount == 0)
    }

    @Test("Chưa mở Hệ thống: yêu cầu nhận -32000, thông báo thì im")
    func unavailableWithoutServer() async {
        let outbox = Outbox()
        let relay = AgentRelayClient(directory: makeDirectory(), emit: outbox.append)
        relay.forward(initializedNotice)
        relay.forward(#"{"jsonrpc":"2.0","id":3,"method":"ping"}"#)
        let lines = outbox.all
        #expect(lines.count == 1)
        #expect(parsed(lines[0])?["error"]?["message"]?.stringValue == AgentLinkText.unavailable)
    }
}

@Suite("Sổ của cầu: phát lại bắt tay, yêu cầu đang chờ")
struct AgentRelayStateTests {
    @Test("Lần nối đầu chỉ chuyển nguyên dòng; lần nối sau phát lại initialize (id riêng) và initialized trước")
    func replayOnNewGeneration() throws {
        var state = AgentRelayState()
        #expect(state.outgoing(initializeLine, generation: 1) == [initializeLine])
        #expect(state.incoming(#"{"jsonrpc":"2.0","id":0,"result":{}}"#, generation: 1) != nil)
        #expect(state.outgoing(initializedNotice, generation: 1) == [initializedNotice])
        let ping = #"{"jsonrpc":"2.0","id":5,"method":"ping"}"#
        #expect(state.outgoing(ping, generation: 1) == [ping])
        #expect(state.incoming(#"{"jsonrpc":"2.0","id":5,"result":{}}"#, generation: 1) != nil)
        #expect(state.closed(generation: 1).isEmpty)

        let lines = state.outgoing(ping, generation: 2)
        #expect(lines.count == 3)
        let replay = try #require(AgentJSON.parse(lines[0]))
        #expect(replay["method"]?.stringValue == "initialize")
        #expect(replay["id"]?.stringValue == AgentRelayState.replayIDPrefix + "1")
        #expect(replay["params"]?["clientInfo"]?["name"]?.stringValue == "claude-code")
        #expect(lines[1] == initializedNotice)
        #expect(lines[2] == ping)
        // Lời đáp phát lại bị nuốt; lời đáp của khách thì qua.
        let replayReply = AgentRPC.result(id: replay["id"]!, ["protocolVersion": "2025-06-18"]).line()
        #expect(state.incoming(replayReply, generation: 2) == nil)
        #expect(state.incoming(#"{"jsonrpc":"2.0","id":5,"result":{}}"#, generation: 2) != nil)
        // Lần nối 2 đã bắt tay: không phát lại nữa.
        #expect(state.outgoing(ping, generation: 2) == [ping])
    }

    @Test("Khách chưa initialize (đời không bắt tay): không có gì để phát lại")
    func noReplayWithoutHandshake() {
        var state = AgentRelayState()
        let line = #"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":{}}}"#
        #expect(state.outgoing(line, generation: 1) == [line])
        _ = state.closed(generation: 1)
        #expect(state.outgoing(line, generation: 2) == [line])
    }

    @Test("Bị từ chối vì đủ kết nối, lần nối đóng trước khi yêu cầu vào sổ: yêu cầu vẫn nhận lời `busy` (CI-63)")
    func busyBeforeRequestIsRecorded() {
        var state = AgentRelayState()
        #expect(state.incoming(AgentHello.busyLine, generation: 1) == nil)
        #expect(state.closed(generation: 1).isEmpty)
        _ = state.outgoing(#"{"jsonrpc":"2.0","id":9,"method":"ping"}"#, generation: 1)
        let replies = state.closed(generation: 1)
        #expect(replies.count == 1)
        #expect(replies.first.flatMap(parsed)?["error"]?["message"]?.stringValue == AgentLinkText.busy)
        #expect(state.pendingCount == 0)
    }

    @Test("Đóng lần nối: lỗi cho đúng yêu cầu chờ của lần đó; bị từ chối vì đủ kết nối thì chữ busy")
    func closedAnswersPending() throws {
        var state = AgentRelayState()
        _ = state.outgoing(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#, generation: 1)
        _ = state.outgoing(#"{"jsonrpc":"2.0","method":"notifications/cancelled"}"#, generation: 1)
        #expect(state.incoming(AgentHello.busyLine, generation: 1) == nil)
        let replies = state.closed(generation: 1)
        #expect(replies.count == 1)
        let reply = try #require(AgentJSON.parse(replies[0]))
        #expect(reply["id"]?.integerValue == 1)
        #expect(reply["error"]?["message"]?.stringValue == AgentLinkText.busy)
        #expect(state.pendingCount == 0)
        #expect(state.closed(generation: 1).isEmpty)
    }

    @Test("Khách tự gửi notifications/initialized ngay sau khi nối lại: không gửi trùng")
    func noDuplicateNotice() {
        var state = AgentRelayState()
        _ = state.outgoing(initializeLine, generation: 1)
        _ = state.outgoing(initializedNotice, generation: 1)
        _ = state.closed(generation: 1)
        let lines = state.outgoing(initializedNotice, generation: 2)
        #expect(lines.count == 2)
        #expect(lines.filter { $0 == initializedNotice }.count == 1)
    }

    @Test("Dòng busy chỉ nhận đúng dạng")
    func busyLineShape() {
        #expect(AgentHello.isBusy(AgentHello.busyLine))
        #expect(!AgentHello.isBusy(#"{"agentLink":2,"error":"busy"}"#))
        #expect(!AgentHello.isBusy(#"{"jsonrpc":"2.0","id":1,"result":{}}"#))
    }
}
