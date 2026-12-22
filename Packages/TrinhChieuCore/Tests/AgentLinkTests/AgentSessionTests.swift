import Foundation
import Testing

@testable import AgentLink

/// Host giả: ghi lại lời gọi, trả kết quả cố định.
final class FakeHost: AgentToolHost, @unchecked Sendable {
    private let lock = NSLock()
    private var _gate: AgentGate
    private var _approval: AgentApproval = .allowed
    private var _calls: [AgentCall] = []
    var nextAdded: [AgentPlanItemRef] = []

    init(settings: AgentLinkSettings = AgentLinkSettings(enabled: true), locked: Bool = false) {
        _gate = AgentGate(settings: settings, locked: locked)
    }

    var calls: [AgentCall] { lock.withLock { _calls } }

    func set(settings: AgentLinkSettings? = nil, locked: Bool? = nil, approval: AgentApproval? = nil) {
        lock.withLock {
            if let settings { _gate.settings = settings }
            if let locked { _gate.locked = locked }
            if let approval { _approval = approval }
        }
    }

    func gate() async -> AgentGate { lock.withLock { _gate } }
    func approval(for client: AgentClientInfo) async -> AgentApproval { lock.withLock { _approval } }
    func run(_ call: AgentCall, client: AgentClientInfo) async -> AgentToolOutcome {
        lock.withLock {
            _calls.append(call)
            let added = nextAdded
            nextAdded = []
            return .done("Xong", ["ok": true], added: added)
        }
    }
}

/// Đồng hồ giả cho hạn mức.
final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time = Date(timeIntervalSinceReferenceDate: 1_000)
    var now: Date { lock.withLock { time } }
    func advance(_ seconds: TimeInterval) { lock.withLock { time += seconds } }
}

func request(_ id: Int64, _ method: String, _ params: AgentJSON? = nil) -> String {
    var object: [String: AgentJSON] = ["jsonrpc": "2.0", "id": .integer(id), "method": .string(method)]
    if let params { object["params"] = params }
    return AgentJSON.object(object).line()
}

func call(_ id: Int64, _ tool: String, _ arguments: AgentJSON = [:]) -> String {
    request(id, "tools/call", ["name": .string(tool), "arguments": arguments])
}

func reply(_ session: AgentSession, _ line: String) async -> AgentJSON? {
    let lines = await session.handle(line: line)
    guard let first = lines.first else { return nil }
    return AgentJSON.parse(first)
}

func initialized(_ host: FakeHost, clock: FakeClock = FakeClock()) async -> AgentSession {
    let session = AgentSession(host: host, serverVersion: "1.0", now: { clock.now })
    _ = await session.handle(
        line: request(
            0, "initialize",
            [
                "protocolVersion": "2025-11-25", "clientInfo": ["name": "claude-code", "version": "2.1"],
                "capabilities": [:],
            ]))
    _ = await session.handle(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
    return session
}

@Suite struct AgentHandshakeTests {
    @Test func negotiatesKnownVersionAndFallsBackForUnknown() async {
        for (asked, expected) in [
            ("2025-06-18", "2025-06-18"), ("2024-11-05", "2025-11-25"), ("1999-01-01", "2025-11-25"),
        ] {
            let session = AgentSession(host: FakeHost(), serverVersion: "1.0")
            let result = await reply(session, request(1, "initialize", ["protocolVersion": .string(asked)]))
            #expect(result?["result"]?["protocolVersion"]?.stringValue == expected)
            #expect(result?["result"]?["capabilities"]?["tools"]?["listChanged"] == false)
            #expect(result?["result"]?["serverInfo"]?["name"]?.stringValue == "trinhchieu")
        }
    }

    @Test func secondInitializeIsRejected() async {
        let session = await initialized(FakeHost())
        let result = await reply(session, request(2, "initialize", ["protocolVersion": "2025-11-25"]))
        #expect(result?["error"]?["code"]?.integerValue == AgentRPCCode.invalidRequest)
    }

    @Test func toolsBeforeInitializeAreRejectedButPingWorks() async {
        let session = AgentSession(host: FakeHost(), serverVersion: "1.0")
        #expect(
            await reply(session, request(1, "tools/list"))?["error"]?["code"]?.integerValue
                == AgentRPCCode.invalidRequest)
        #expect(await reply(session, request(2, "ping"))?["result"] == [:])
    }

    @Test func statelessRequestNeedsNoHandshakeAndCarriesResultType() async {
        let session = AgentSession(host: FakeHost(), serverVersion: "1.0")
        let meta: AgentJSON = [
            "_meta": [AgentMetaKey.protocolVersion: "2026-07-28", AgentMetaKey.clientInfo: ["name": "claude-ai"]]
        ]
        let list = await reply(session, request(1, "tools/list", meta))
        #expect(list?["result"]?["resultType"]?.stringValue == "complete")
        #expect((list?["result"]?["tools"]?.arrayValue?.count ?? 0) > 0)
        #expect(await session.clientInfo.name == "claude-ai")
        let discover = await reply(session, request(2, "server/discover"))
        #expect(discover?["result"]?["supportedVersions"]?.arrayValue?.first == "2026-07-28")
    }

    @Test func unknownStatelessVersionGetsMinus32022() async {
        let session = AgentSession(host: FakeHost(), serverVersion: "1.0")
        let result = await reply(
            session, request(1, "tools/list", ["_meta": [AgentMetaKey.protocolVersion: "2099-01-01"]]))
        #expect(result?["error"]?["code"]?.integerValue == AgentRPCCode.unsupportedProtocolVersion)
        #expect(result?["error"]?["data"]?["requested"]?.stringValue == "2099-01-01")
    }

    @Test func malformedInputGetsProtocolErrors() async {
        let session = await initialized(FakeHost())
        #expect(await reply(session, "{nope")?["error"]?["code"]?.integerValue == AgentRPCCode.parseError)
        #expect(await reply(session, "[1,2]")?["error"]?["code"]?.integerValue == AgentRPCCode.invalidRequest)
        #expect(
            await reply(session, #"{"jsonrpc":"1.0","id":1,"method":"ping"}"#)?["error"]?["code"]?.integerValue
                == AgentRPCCode.invalidRequest)
        #expect(
            await reply(session, #"{"jsonrpc":"2.0","id":null,"method":"ping"}"#)?["error"]?["code"]?.integerValue
                == AgentRPCCode.invalidRequest)
        #expect(
            await reply(session, request(3, "resources/list"))?["error"]?["code"]?.integerValue
                == AgentRPCCode.methodNotFound)
        let deep = String(repeating: "[", count: 100) + String(repeating: "]", count: 100)
        #expect(await reply(session, deep)?["error"]?["code"]?.integerValue == AgentRPCCode.parseError)
        // Thông báo, trả lời của khách, dòng trắng: không trả gì.
        #expect(
            await session.handle(line: #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{}}"#).isEmpty)
        #expect(await session.handle(line: #"{"jsonrpc":"2.0","id":9,"result":{}}"#).isEmpty)
        #expect(await session.handle(line: "   ").isEmpty)
    }

    @Test func stringIDIsEchoed() async {
        let session = await initialized(FakeHost())
        let result = await reply(session, #"{"jsonrpc":"2.0","id":"abc-1","method":"ping"}"#)
        #expect(result?["id"]?.stringValue == "abc-1")
    }
}

@Suite struct AgentGateTests {
    @Test func switchOffRefusesEverything() async {
        let host = FakeHost(settings: .off)
        let session = await initialized(host)
        #expect(
            await reply(session, request(1, "tools/list"))?["error"]?["code"]?.integerValue == AgentRPCCode.serverError)
        #expect(
            await reply(session, call(2, "get_status"))?["error"]?["code"]?.integerValue == AgentRPCCode.serverError)
        #expect(host.calls.isEmpty)
    }

    @Test func pendingAndDeniedApprovalBlock() async {
        let host = FakeHost()
        let session = await initialized(host)
        host.set(approval: .pending)
        #expect(
            await reply(session, call(1, "get_status"))?["error"]?["message"]?.stringValue
                == AgentLinkText.pendingApproval)
        host.set(approval: .denied)
        #expect(await reply(session, call(2, "get_status"))?["error"]?["message"]?.stringValue == AgentLinkText.denied)
        host.set(approval: .allowed)
        #expect(await reply(session, call(3, "get_status"))?["result"]?["isError"] == false)
        #expect(host.calls == [.getStatus])
    }

    @Test func liveToolsAreHiddenAndRefusedByDefault() async {
        let host = FakeHost()
        let session = await initialized(host)
        let names =
            await reply(session, request(1, "tools/list"))?["result"]?["tools"]?.arrayValue?
            .compactMap { $0["name"]?.stringValue } ?? []
        #expect(names.contains("preview"))
        #expect(!names.contains("go_live"))
        #expect(!names.contains("next_slide"))
        let result = await reply(session, call(2, "next_slide"))
        #expect(result?["result"]?["isError"] == true)
        #expect(result?["result"]?["structuredContent"]?["reason"]?.stringValue == "permission")
        #expect(host.calls.isEmpty)
    }

    @Test func liveWorksOnlyWhenGrantedAndNotLocked() async {
        let host = FakeHost(settings: AgentLinkSettings(enabled: true, groups: [.read, .live]))
        let session = await initialized(host)
        #expect(await reply(session, call(1, "go_live", ["slideIndex": 2]))?["result"]?["isError"] == false)
        host.set(locked: true)
        let locked = await reply(session, call(2, "next_slide"))
        #expect(locked?["result"]?["structuredContent"]?["reason"]?.stringValue == "locked")
        // Đọc vẫn chạy khi Khoá.
        #expect(await reply(session, call(3, "get_status"))?["result"]?["isError"] == false)
        #expect(host.calls == [.goLive(slideIndex: 2), .getStatus])
    }

    @Test func lockBlocksComposeAndPreview() async {
        let host = FakeHost(locked: true)
        let session = await initialized(host)
        let plan = await reply(session, call(1, "create_plan", ["title": "Buổi nhóm Chúa Nhật", "date": "2026-12-27"]))
        #expect(plan?["result"]?["structuredContent"]?["reason"]?.stringValue == "locked")
        let preview = await reply(
            session, call(2, "preview", ["target": ["kind": "scripture", "reference": "Giăng 3:16"]]))
        #expect(preview?["result"]?["structuredContent"]?["reason"]?.stringValue == "locked")
        #expect(host.calls.isEmpty)
    }

    @Test func unknownToolIsProtocolError() async {
        let session = await initialized(FakeHost())
        #expect(
            await reply(session, call(1, "delete_everything"))?["error"]?["code"]?.integerValue
                == AgentRPCCode.invalidParams)
    }

    @Test func rateLimitOverallAndLive() async {
        let host = FakeHost(settings: AgentLinkSettings(enabled: true, groups: [.read, .live]))
        let clock = FakeClock()
        let session = await initialized(host, clock: clock)
        var refused = 0
        for index in 0..<25 {
            let result = await reply(session, call(Int64(index), "get_status"))
            if result?["result"]?["structuredContent"]?["reason"]?.stringValue == "rate-limited" { refused += 1 }
        }
        #expect(refused == 5)
        clock.advance(11)
        #expect(await reply(session, call(100, "next_slide"))?["result"]?["isError"] == false)
        #expect(await reply(session, call(101, "next_slide"))?["result"]?["isError"] == false)
        #expect(
            await reply(session, call(102, "next_slide"))?["result"]?["structuredContent"]?["reason"]?.stringValue
                == "rate-limited")
        clock.advance(1.1)
        #expect(await reply(session, call(103, "next_slide"))?["result"]?["isError"] == false)
    }

    @Test func removeOnlyItemsAddedInThisSession() async {
        let host = FakeHost()
        let session = await initialized(host)
        let plan = UUID()
        let mine = UUID()
        let theirs = UUID()
        host.nextAdded = [AgentPlanItemRef(planID: plan, itemID: mine)]
        _ = await reply(
            session,
            call(
                1, "add_plan_items",
                ["planID": .string(plan.uuidString), "items": [["kind": "header", "text": "Thờ phượng"]]]))
        let refused = await reply(
            session,
            call(2, "remove_plan_item", ["planID": .string(plan.uuidString), "itemID": .string(theirs.uuidString)]))
        #expect(refused?["result"]?["structuredContent"]?["reason"]?.stringValue == "not-added-here")
        let removed = await reply(
            session,
            call(3, "remove_plan_item", ["planID": .string(plan.uuidString), "itemID": .string(mine.uuidString)]))
        #expect(removed?["result"]?["isError"] == false)
        // Gỡ rồi thì không gỡ lần hai.
        let again = await reply(
            session,
            call(4, "remove_plan_item", ["planID": .string(plan.uuidString), "itemID": .string(mine.uuidString)]))
        #expect(again?["result"]?["structuredContent"]?["reason"]?.stringValue == "not-added-here")
        #expect(host.calls.count == 2)
    }

    @Test func activityIsRecordedWithoutArguments() async {
        let entries = ActivityBox()
        let host = FakeHost()
        let session = AgentSession(host: host, serverVersion: "1.0", onActivity: { entries.append($0) })
        _ = await session.handle(
            line: request(0, "initialize", ["protocolVersion": "2025-11-25", "clientInfo": ["name": "claude-ai"]]))
        _ = await session.handle(line: call(1, "search_library", ["query": "bí mật riêng"]))
        _ = await session.handle(line: call(2, "next_slide"))
        let list = entries.all
        #expect(list.map(\.tool) == ["search_library", "next_slide"])
        #expect(list.map(\.result) == [.done, .refused])
        #expect(list.allSatisfy { !$0.summary.contains("bí mật riêng") })
        #expect(list.first?.client == "claude-ai")
    }
}

final class ActivityBox: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [AgentActivityEntry] = []
    func append(_ entry: AgentActivityEntry) { lock.withLock { entries.append(entry) } }
    var all: [AgentActivityEntry] { lock.withLock { entries } }
}
