import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.11: vòng kín máy chính, máy dự phòng, máy con (NodeSimulation)")
struct StandbySimulationTests {
    /// Ba máy con đã ghép, B là máy dự phòng từ giây 5.
    static func base(auto: Int? = nil) -> String {
        var lines = ["{\"at\":0,\"op\":\"seed\",\"seed\":3}"]
        for (name, jitter) in [("A", 3), ("B", 1), ("C", 6)] {
            lines.append(
                "{\"at\":0,\"op\":\"node\",\"name\":\"\(name)\",\"displays\":[\"D1\"],\"latency\":2,\"jitter\":\(jitter)}"
            )
            lines.append("{\"at\":1,\"op\":\"approve\",\"node\":\"\(name)\"}")
            lines.append(
                "{\"at\":3,\"op\":\"assign\",\"node\":\"\(name)\",\"display\":\"D1\",\"target\":\"program\"}")
        }
        lines.append("{\"at\":4,\"op\":\"publish\",\"target\":\"program\",\"layers\":[\"text:\\\"Trang 1\\\"\"]}")
        lines.append("{\"at\":5,\"op\":\"standby\",\"node\":\"B\"" + (auto.map { ",\"auto\":\($0)" } ?? "") + "}")
        return lines.joined(separator: "\n") + "\n"
    }

    static func publish(_ at: Double, _ text: String) -> String {
        "{\"at\":\(at),\"op\":\"publish\",\"target\":\"program\",\"layers\":[\"text:\\\"\(text)\\\"\"]}\n"
    }

    static func run(_ text: String, seed: UInt64? = nil) async throws -> NodeSimulationResult {
        await NodeSimulation(steps: try NodeScript.parse(text).get(), seed: seed).run()
    }

    @Test("Kịch bản mẫu cho đúng tệp mẫu")
    func sample() async throws {
        let fixtures = NodeSimulationTests.fixtures
        let text = try String(contentsOf: fixtures.appendingPathComponent("kich-ban-du-phong.jsonl"), encoding: .utf8)
        let result = try await Self.run(text)
        let expected = try String(
            contentsOf: fixtures.appendingPathComponent("kich-ban-du-phong.txt"), encoding: .utf8)
        #expect(result.lines.joined(separator: "\n") + "\n" == expected)
        #expect(result.violations.isEmpty && result.checkedSettled)
        for seed in UInt64(1)...20 {
            let other = try await Self.run(text, seed: seed)
            #expect(other.violations.isEmpty, "hạt giống \(seed): \(other.violations)")
        }
    }

    @Test("Đứt dây giữa hai máy, tự nhận sau 5 giây: hai máy cùng chạy, máy con chỉ theo máy có nhiệm kỳ cao")
    func split() async throws {
        let text =
            Self.base(auto: 5) + "{\"at\":10,\"op\":\"split\",\"on\":true}\n" + Self.publish(15, "Trang 2")
            + Self.publish(28, "Trang 3") + "{\"at\":32,\"op\":\"split\",\"on\":false}\n" + Self.publish(34, "Trang 4")
            + "{\"at\":35,\"op\":\"master-returns\"}\n{\"at\":42,\"op\":\"end\"}\n"
        let result = try await Self.run(text)
        #expect(result.violations.isEmpty, "\(result.violations)")
        #expect(result.lines.contains { $0.contains("B đang điều khiển, nhiệm kỳ 1") })
        #expect(result.lines.contains { $0.contains("máy chính cũ (nhiệm kỳ 0) hỏi") && $0.contains("vẫn giữ hình") })
        for name in ["A", "C"] {
            let node = try #require(result.nodes.first { $0.name == name })
            #expect(node.phase == .online && node.presented[.program]?.epoch == result.epoch)
        }
    }

    @Test("Máy chính mất điện (chỉ im, không từ chối): máy dự phòng nhận ra sau 4 giây, máy con sang máy mới")
    func powerLoss() async throws {
        let text =
            Self.base() + "{\"at\":10.2,\"op\":\"kill-master\",\"silent\":true}\n"
            + "{\"at\":16,\"op\":\"takeover\",\"node\":\"B\"}\n{\"at\":26,\"op\":\"master-returns\"}\n"
            + Self.publish(27, "Trang 2") + "{\"at\":34,\"op\":\"end\"}\n"
        let result = try await Self.run(text)
        #expect(result.violations.isEmpty, "\(result.violations)")
        let lost = try #require(result.lines.first { $0.contains("bảng lớn, mất liên lạc") })
        let at = try #require(Double(lost.split(separator: " ").first ?? ""))
        #expect(at > 13.9 && at < 15)
        #expect(result.nodes.filter { $0.name != "B" }.allSatisfy { $0.phase == .online })
        #expect(result.lines.contains { $0.contains("máy chính cũ (nhiệm kỳ 0) hỏi") })
    }

    @Test("Máy chính chết rồi mở lại khi chưa ai nhận quyền: chạy như thường, vẫn có máy dự phòng")
    func returnsAlone() async throws {
        let text =
            Self.base() + "{\"at\":10,\"op\":\"kill-master\"}\n{\"at\":14,\"op\":\"master-returns\"}\n"
            + Self.publish(20, "Trang 2") + "{\"at\":28,\"op\":\"end\"}\n"
        let result = try await Self.run(text)
        #expect(result.violations.isEmpty, "\(result.violations)")
        #expect(result.nodes.allSatisfy { $0.phase == .online })
        #expect(result.lines.contains { $0.contains("chạy như thường") })
        #expect(result.lines.last { $0.contains("B dự phòng:") }?.contains("đang theo máy chính") == true)
    }

    @Test("Chuyển quyền có chủ ý: máy chính chờ máy dự phòng nhận rồi mới thôi làm máy chủ")
    func handover() async throws {
        let text =
            Self.base() + "{\"at\":10,\"op\":\"handover\"}\n" + Self.publish(20, "Trang 2")
            + "{\"at\":28,\"op\":\"end\"}\n"
        let result = try await Self.run(text)
        #expect(result.violations.isEmpty, "\(result.violations)")
        #expect(result.lines.contains { $0.contains("máy chính đã giao quyền (nhiệm kỳ 1)") })
        #expect(result.lines.contains { $0.contains("B đang điều khiển, nhiệm kỳ 1") })
        // Máy dự phòng đang mất mạng: không giao, máy chính giữ quyền.
        let cut =
            Self.base() + "{\"at\":9,\"op\":\"link-down\",\"node\":\"B\"}\n{\"at\":10,\"op\":\"handover\"}\n"
            + "{\"at\":28,\"op\":\"end\"}\n"
        let kept = try await Self.run(cut)
        #expect(kept.violations.isEmpty, "\(kept.violations)")
        #expect(kept.lines.contains { $0.contains("không có máy dự phòng đang nối") })
        #expect(!kept.lines.contains { $0.contains("đang điều khiển") })
    }

    @Test("Máy dự phòng xin giao quyền: máy chính chỉ ghi nhận, giao rồi mới đổi máy điều khiển")
    func requestHandover() async throws {
        let ask = "{\"at\":10,\"op\":\"request-handover\",\"node\":\"B\"}\n"
        let waiting = try await Self.run(Self.base() + ask + "{\"at\":28,\"op\":\"end\"}\n")
        #expect(waiting.violations.isEmpty, "\(waiting.violations)")
        #expect(waiting.lines.contains { $0.contains("B xin giao quyền: accepted") })
        #expect(!waiting.lines.contains { $0.contains("đang điều khiển") })
        let given = try await Self.run(
            Self.base() + ask + "{\"at\":12,\"op\":\"handover\"}\n" + Self.publish(22, "Trang 2")
                + "{\"at\":30,\"op\":\"end\"}\n")
        #expect(given.violations.isEmpty, "\(given.violations)")
        #expect(given.lines.contains { $0.contains("B đang điều khiển, nhiệm kỳ 1") })
        // Máy con thường xin thì bị từ chối, không thành gì.
        let other = try await Self.run(
            Self.base() + "{\"at\":10,\"op\":\"request-handover\",\"node\":\"A\"}\n{\"at\":20,\"op\":\"end\"}\n")
        #expect(!other.lines.contains { $0.contains("accepted") } && other.violations.isEmpty)
    }

    @Test("20 hạt giống đứt mạng ngẫu nhiên: theo nhiệm kỳ cao nhất, không vẽ cảnh của máy cũ")
    func randomCuts() async throws {
        for seed in UInt64(1)...20 {
            var generator = SeededGenerator(seed: seed)
            var events: [(Double, String)] = []
            // Cách máy chính mất quyền đổi theo hạt giống: chết, mất điện, đứt dây.
            let fault = ["kill-master\"", "kill-master\",\"silent\":true", "split\",\"on\":true"][Int(seed % 3)]
            events.append((12, "{\"at\":12,\"op\":\"\(fault)}"))
            for name in ["A", "C"] {
                var at = 6.0
                while at < 38 {
                    at += Double.random(in: 0.3...6, using: &generator)
                    let up = at + Double.random(in: 0.05...4, using: &generator)
                    events.append((at, "{\"at\":\(at),\"op\":\"link-down\",\"node\":\"\(name)\"}"))
                    events.append((up, "{\"at\":\(up),\"op\":\"link-up\",\"node\":\"\(name)\"}"))
                    at = up
                }
            }
            for index in 0..<35 {
                let at = 6 + Double(index) + Double.random(in: 0...0.9, using: &generator)
                events.append((at, String(Self.publish(at, "Trang \(index)").dropLast())))
            }
            events.append((30, "{\"at\":30,\"op\":\"master-returns\"}"))
            events.sort { $0.0 < $1.0 }
            let text =
                Self.base(auto: 5) + events.map(\.1).joined(separator: "\n") + "\n{\"at\":52,\"op\":\"end\"}\n"
            let result = try await Self.run(text, seed: seed)
            #expect(result.violations.isEmpty, "hạt giống \(seed): \(result.violations)")
            #expect(result.checkedSettled)
            #expect(result.lines.contains { $0.contains("B đang điều khiển, nhiệm kỳ 1") }, "hạt giống \(seed)")
            for node in result.nodes where node.name != "B" {
                #expect(node.phase == .online, "hạt giống \(seed) máy \(node.name)")
            }
        }
    }

    @Test("Bước mới viết sai báo đúng dòng")
    func brokenSteps() {
        for line in [
            "{\"at\":1,\"op\":\"standby\",\"node\":\"Z\"}", "{\"at\":1,\"op\":\"standby\",\"auto\":7}",
            "{\"at\":1,\"op\":\"beat-stall\"}", "{\"at\":1,\"op\":\"split\"}", "{\"at\":1,\"op\":\"takeover\"}",
            "{\"at\":1,\"op\":\"request-handover\"}",
        ] {
            guard case .failure(let error) = NodeScript.parse("\n" + line) else {
                Issue.record("phải hỏng: \(line)")
                continue
            }
            #expect(error.line == 2)
        }
    }
}
