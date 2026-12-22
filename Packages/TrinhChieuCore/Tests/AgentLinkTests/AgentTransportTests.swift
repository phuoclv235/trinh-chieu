import Foundation
import Testing

@testable import AgentLink

@Suite struct AgentHelloTests {
    let token = AgentToken.make(from: Array(0..<32))!

    @Test func tokenShape() {
        #expect(token.count == 64)
        #expect(AgentToken.isWellFormed(token))
        #expect(!AgentToken.isWellFormed(token.uppercased()))
        #expect(AgentToken.make(from: [1, 2, 3]) == nil)
        #expect(AgentToken.equal(token, token))
        #expect(!AgentToken.equal(token, String(token.dropLast()) + "0"))
        #expect(!AgentToken.equal(token, "ab"))
    }

    @Test func helloRoundTripAndRejects() {
        #expect(AgentHello.token(in: AgentHello.line(token: token)) == token)
        #expect(AgentHello.token(in: #"{"agentLink":2,"token":"\#(token)"}"#) == nil)
        #expect(AgentHello.token(in: #"{"jsonrpc":"2.0","id":1,"method":"initialize"}"#) == nil)
        #expect(AgentHello.token(in: String(repeating: "x", count: 300)) == nil)
    }

    @Test func guardPausesAfterFiveFailures() {
        var guardState = AgentHelloGuard()
        let good = AgentHello.line(token: token)
        let bad = AgentHello.line(token: String(repeating: "0", count: 64))
        for second in 0..<4 {
            do {
                let ok = guardState.check(line: bad, expected: token, at: TimeInterval(second))
                #expect(!ok)
            }
        }
        do {
            let ok = guardState.check(line: good, expected: token, at: 4)
            #expect(ok)
        }
        do {
            let ok = guardState.check(line: bad, expected: token, at: 5)
            #expect(!ok)
        }
        #expect(guardState.isPaused(at: 5))
        // Đang tạm ngưng: mã đúng cũng bị từ chối.
        do {
            let ok = guardState.check(line: good, expected: token, at: 30)
            #expect(!ok)
        }
        do {
            let ok = guardState.check(line: good, expected: token, at: 66)
            #expect(ok)
        }
    }
}

@Suite struct AgentFramerTests {
    @Test func splitsLinesAcrossChunks() {
        var framer = AgentLineFramer()
        do {
            let out = framer.feed(Array("{\"a\":1}\r\n{\"b\"".utf8))
            #expect(out == [.line("{\"a\":1}")])
        }
        do {
            let out = framer.feed(Array(":2}\n".utf8))
            #expect(out == [.line("{\"b\":2}")])
        }
        #expect(framer.pendingByteCount == 0)
    }

    @Test func overflowStopsReading() {
        var framer = AgentLineFramer(maxLineBytes: 8)
        do {
            let out = framer.feed(Array("123456789\nabc\n".utf8))
            #expect(out == [.overflow])
        }
    }

    @Test func invalidUTF8BecomesReplacement() {
        var framer = AgentLineFramer()
        do {
            let out = framer.feed([0xFF, 0x41, 0x0A])
            #expect(out == [.line("\u{FFFD}A")])
        }
    }
}

@Suite struct AgentInstallTests {
    @Test func mergeKeepsOtherServersAndKeys() throws {
        let existing = Data(#"{"globalShortcut":"Ctrl+Space","mcpServers":{"files":{"command":"/bin/files"}}}"#.utf8)
        let merged = try AgentClientConfig.mergeClaudeDesktop(
            existing: existing, relayPath: "/Applications/TrinhChieu.app/Contents/Helpers/trinhchieu-mcp")
        let json = AgentJSON.parse(String(decoding: merged, as: UTF8.self).replacingOccurrences(of: "\n", with: ""))
        #expect(json?["globalShortcut"]?.stringValue == "Ctrl+Space")
        #expect(json?["mcpServers"]?["files"]?["command"]?.stringValue == "/bin/files")
        #expect(
            json?["mcpServers"]?["trinhchieu"]?["command"]?.stringValue
                == "/Applications/TrinhChieu.app/Contents/Helpers/trinhchieu-mcp")
    }

    @Test func mergeCreatesFileAndRefusesGarbage() throws {
        let fresh = try AgentClientConfig.mergeClaudeDesktop(existing: nil, relayPath: "/x")
        #expect(String(decoding: fresh, as: UTF8.self).contains("\"trinhchieu\""))
        #expect(throws: AgentClientConfig.MergeError.unreadable) {
            try AgentClientConfig.mergeClaudeDesktop(existing: Data("{oops".utf8), relayPath: "/x")
        }
        #expect(throws: AgentClientConfig.MergeError.unexpectedShape) {
            try AgentClientConfig.mergeClaudeDesktop(existing: Data(#"{"mcpServers":[]}"#.utf8), relayPath: "/x")
        }
    }

    @Test func claudeCodeCommandQuotesSpaces() {
        #expect(AgentClientConfig.claudeCodeCommand(relayPath: "/a/b") == "claude mcp add trinhchieu -- /a/b")
        #expect(
            AgentClientConfig.claudeCodeCommand(relayPath: "/Volumes/DATA/It's here/mcp")
                == #"claude mcp add trinhchieu -- '/Volumes/DATA/It'\''s here/mcp'"#)
    }

    @Test func relayRepliesOnlyToRequests() {
        let reply = AgentRelayLogic.unavailableReply(to: #"{"jsonrpc":"2.0","id":4,"method":"tools/list"}"#)
        #expect(AgentJSON.parse(reply ?? "")?["error"]?["code"]?.integerValue == AgentRPCCode.serverError)
        #expect(AgentJSON.parse(reply ?? "")?["id"]?.integerValue == 4)
        #expect(AgentRelayLogic.unavailableReply(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(AgentRelayLogic.unavailableReply(to: "rác") == nil)
        #expect(AgentRelayLogic.isPrivateMode(0o100600))
        #expect(!AgentRelayLogic.isPrivateMode(0o100644))
    }

    @Test func socketPathFitsForTypicalHome() {
        let path = AgentPaths.supportDirectory(home: URL(fileURLWithPath: "/Users/oneway"))
            .appendingPathComponent(AgentPaths.socket).path
        #expect(AgentPaths.fits(socketPath: path))
        #expect(!AgentPaths.fits(socketPath: String(repeating: "a", count: 104)))
    }
}

@Suite struct AgentFuzzTests {
    /// 500 dòng rác hạt giống cố định: không treo, không sập; mọi trả lời là JSON-RPC hợp lệ.
    @Test func garbageNeverCrashes() async {
        let session = await initialized(FakeHost())
        var generator = SeededGenerator(seed: 2026_12_22)
        let pieces = [
            "{", "}", "[", "]", "\"", ":", ",", "jsonrpc", "\"2.0\"", "id", "1", "-1", "1e999", "null", "true",
            "method", "\"tools/call\"", "\"name\"", "\"go_live\"", "arguments", "\\u0000", "Ân", "\u{FFFF}", " ",
        ]
        for _ in 0..<500 {
            let count = Int.random(in: 1...30, using: &generator)
            let line = (0..<count).map { _ in pieces.randomElement(using: &generator)! }.joined()
            for output in await session.handle(line: line) {
                let json = AgentJSON.parse(output)
                #expect(json?["jsonrpc"]?.stringValue == "2.0")
                #expect(!output.contains("\n"))
            }
        }
    }
}

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
