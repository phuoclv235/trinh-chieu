import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.4: vòng kín máy chủ và máy con (NodeSimulation, node-replay)")
struct NodeSimulationTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")

    static func sampleSteps() throws -> [NodeScriptStep] {
        let text = try String(contentsOf: fixtures.appendingPathComponent("kich-ban-mau.jsonl"), encoding: .utf8)
        return try NodeScript.parse(text).get()
    }

    @Test("Kịch bản mẫu cho đúng tệp mẫu, hai lần như nhau")
    func sample() async throws {
        let steps = try Self.sampleSteps()
        let first = await NodeSimulation(steps: steps).run()
        let second = await NodeSimulation(steps: steps).run()
        #expect(first.lines == second.lines)
        let expected = try String(contentsOf: Self.fixtures.appendingPathComponent("kich-ban-mau.txt"), encoding: .utf8)
        #expect(first.lines.joined(separator: "\n") + "\n" == expected)
        #expect(first.violations.isEmpty)
        #expect(first.checkedSettled)
    }

    @Test("TM.19: máy lạ giả máy chủ cho đúng tệp mẫu; 20 hạt giống không gửi mã, không xoá mã, không đổi nhiệm kỳ")
    func impostor() async throws {
        let text = try String(
            contentsOf: Self.fixtures.appendingPathComponent("kich-ban-may-la.jsonl"), encoding: .utf8)
        let steps = try NodeScript.parse(text).get()
        let first = await NodeSimulation(steps: steps).run()
        let expected = try String(
            contentsOf: Self.fixtures.appendingPathComponent("kich-ban-may-la.txt"), encoding: .utf8)
        #expect(first.lines.joined(separator: "\n") + "\n" == expected)
        #expect(first.violations.isEmpty)
        #expect(first.nodes.allSatisfy { $0.phase == .online })
        for seed in UInt64(1)...20 {
            let result = await NodeSimulation(steps: steps, seed: seed).run()
            #expect(result.violations.isEmpty, "hạt giống \(seed): \(result.violations)")
        }
    }

    @Test("TM.8: kịch bản kênh riêng cho đúng tệp mẫu; 20 hạt giống không vi phạm bất biến theo kênh")
    func lookChannels() async throws {
        let text = try String(
            contentsOf: Self.fixtures.appendingPathComponent("kich-ban-kenh-rieng.jsonl"), encoding: .utf8)
        let steps = try NodeScript.parse(text).get()
        let first = await NodeSimulation(steps: steps).run()
        let expected = try String(
            contentsOf: Self.fixtures.appendingPathComponent("kich-ban-kenh-rieng.txt"), encoding: .utf8)
        #expect(first.lines.joined(separator: "\n") + "\n" == expected)
        #expect(first.violations.isEmpty)
        #expect(first.checkedSettled)
        let nodeA = try #require(first.nodes.first { $0.name == "A" })
        #expect(nodeA.presentedChannels.keys.contains { $0.isPrivate })
        let nodeC = try #require(first.nodes.first { $0.name == "C" })
        #expect(nodeC.presentedChannels.keys.allSatisfy { !$0.isPrivate })
        #expect(nodeC.presented[.program] != nil)
        for seed in UInt64(1)...20 {
            let result = await NodeSimulation(steps: steps, seed: seed).run()
            #expect(result.violations.isEmpty, "hạt giống \(seed): \(result.violations)")
        }
    }

    @Test("20 hạt giống: revision không lùi, không vẽ đích không gán, lặng thì vẽ cảnh mới nhất, đồng hồ đúng")
    func invariants() async throws {
        let steps = try Self.sampleSteps()
        for seed in UInt64(1)...20 {
            let result = await NodeSimulation(steps: steps, seed: seed).run()
            #expect(result.violations.isEmpty, "hạt giống \(seed): \(result.violations)")
            #expect(result.checkedSettled)
            let online = result.nodes.filter { $0.phase == .online }
            #expect(!online.isEmpty, "hạt giống \(seed)")
            for node in result.nodes {
                let error = try #require(node.clockError, "hạt giống \(seed) máy \(node.name)")
                let roundTrip = try #require(node.fastestRoundTrip)
                if node.jitterMs == 0 {
                    #expect(abs(error) < 0.002, "hạt giống \(seed) máy \(node.name): sai \(error)")
                } else {
                    let limit = roundTrip / 2 + 0.001
                    #expect(abs(error) < limit, "hạt giống \(seed) máy \(node.name): sai \(error), trần \(limit)")
                }
            }
        }
    }

    @Test("Máy con online sau cùng vẽ đúng epoch mới và revision mới nhất")
    func finalState() async throws {
        let result = await NodeSimulation(steps: try Self.sampleSteps()).run()
        let nodeA = try #require(result.nodes.first { $0.name == "A" })
        #expect(nodeA.phase == .online)
        let program = try #require(nodeA.presented[.program])
        #expect(program.epoch == result.epoch && program.revision == 2 && program.isComplete)
        // B bị thu hồi: về ghép nhưng vẫn giữ cảnh đang vẽ.
        let nodeB = try #require(result.nodes.first { $0.name == "B" })
        let pairing: Bool = if case .pairing = nodeB.phase { true } else { false }
        #expect(pairing)
        #expect(nodeB.presented[.stage] != nil)
    }

    @Test("Kịch bản hỏng báo đúng số dòng, không sập")
    func brokenScript() {
        let cases: [(String, Int)] = [
            ("{\"at\":0,\"op\":\"node\",\"name\":\"A\"}\nkhông phải JSON\n", 2),
            ("# chú thích\n\n{\"at\":1,\"op\":\"approve\",\"node\":\"Z\"}\n", 3),
            ("{\"op\":\"status\"}\n", 1),
            ("{\"at\":0,\"op\":\"publish\",\"target\":\"program\",\"layers\":[\"sao:1\"]}\n", 1),
            ("{\"at\":0,\"op\":\"bay\"}\n", 1),
        ]
        for (text, line) in cases {
            guard case .failure(let error) = NodeScript.parse(text) else {
                Issue.record("phải hỏng: \(text)")
                continue
            }
            #expect(error.line == line, "\(text)")
        }
    }

    @Test("Lớp viết gọn")
    func compactLayers() {
        #expect(NodeScriptLayer(compact: "text:\"Trang 1\"") == .text("Trang 1"))
        #expect(NodeScriptLayer(compact: "image:nen-1") == .image("nen-1"))
        #expect(NodeScriptLayer(compact: "video:clip") == .video("clip"))
        #expect(NodeScriptLayer(compact: "input:zoom-window") == .input(.zoomWindow))
        #expect(NodeScriptLayer(compact: "image:") == nil)
        #expect(NodeScriptLayer(compact: "khong") == nil)
    }
}
