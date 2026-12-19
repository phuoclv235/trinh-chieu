import CoreModel
import Foundation
import Testing

@testable import NodeSync

/// TM.9 phần giao diện: công tắc "Zoom và camera trên máy con", dòng "Nguồn vào" của từng máy con và cảnh báo quá 4
/// nguồn (mẫu `settings-inputs`, `settings-inputs-over`). Tên nguồn là mẫu trung tính.
@Suite("TM.9: dòng Nguồn vào trên Cài đặt › Máy con")
struct NodeInputsUITests {
    private typealias F = NodeFixtures

    static func layer(_ id: String, width: Double) -> RenderLayer {
        NodeInputsTests.inputLayer(InputSourceID(id), PixelRect(x: 0, y: 0, width: width, height: 10))
    }

    @Test("Chữ: dòng Nguồn vào bình thường, quá ngân sách, rỗng; cảnh báo trong nhóm; danh sách dài gọn lại")
    func texts() throws {
        let ok = try #require(NodeHostText.inputsFact(received: ["Sân khấu", "Camera A"], held: []))
        #expect(ok.kind == .ok)
        #expect(ok.lead.isEmpty)
        #expect(ok.text == "Đang nhận 2 nguồn hình · Sân khấu, Camera A")
        let over = try #require(
            NodeHostText.inputsFact(received: ["A", "B", "C", "D"], held: ["Camera B"]))
        #expect(over.kind == .warn)
        #expect(over.lead == "Đang nhận 4 nguồn hình.")
        #expect(over.text == "Camera B giữ hình cũ vì quá 4 nguồn")
        #expect(NodeHostText.inputsFact(received: [], held: []) == nil)

        #expect(NodeHostText.inputBudgetNotice(held: []) == nil)
        let notice = try #require(NodeHostText.inputBudgetNotice(held: ["Camera B"]))
        #expect(notice.lead == "Quá 4 nguồn hình,")
        #expect(notice.text == "nguồn nhỏ nhất giữ hình cũ trên máy con: Camera B.")
        let many = try #require(NodeHostText.inputBudgetNotice(held: ["1", "2", "3", "4", "5", "6"]))
        #expect(many.text.hasSuffix("1, 2, 3, 4 và 2 nguồn khác."))
        #expect(NodeHostText.relayInputsHint == "Tối đa 4 nguồn hình cùng lúc; nguồn nhỏ nhất giữ hình cũ khi quá.")
    }

    @Test("Kế hoạch tách theo máy con: chỉ nguồn trên cảnh của nó, giữ thứ tự kế hoạch")
    func split() {
        let all = F.scene(
            1, [("a", 500.0), ("b", 400), ("c", 300), ("d", 200), ("e", 100)].map { Self.layer($0.0, width: $0.1) })
        let plan = NodeInputPlanner.plan(scenes: [all])
        #expect(plan.dropped.map(\.rawValue) == ["e"])
        let mine = F.scene(1, [Self.layer("e", width: 100), Self.layer("b", width: 400)])
        let part = plan.split(for: [mine])
        #expect(part.received.map(\.rawValue) == ["b"])
        #expect(part.held.map(\.rawValue) == ["e"])
        #expect(plan.split(for: []).received.isEmpty)
    }

    @Test("Hub: cảnh của một máy con chỉ có khi máy đó đang nối; NodeRow gắn dòng Nguồn vào, không đè cảnh báo cũ")
    func hubAndRow() async throws {
        let clock = FakeNodeClock()
        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
        let program = F.scene(2, [Self.layer("a", width: 100)])
        await hub.publish(ScenePublication(program: program, stage: F.scene(2, [])), now: F.t0)
        #expect(await hub.publishedScenes(forNode: F.nodeA).isEmpty)
        let session = try #require(
            await hub.subscribe(
                nodeID: F.nodeA, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: nil,
                resumeEpoch: nil, now: F.t0))
        _ = await hub.takePending(session)
        #expect(await hub.publishedScenes(forNode: F.nodeA) == [program])
        #expect(await hub.publishedScenes(forNode: F.nodeB).isEmpty)

        let node = PairedNode(
            id: F.nodeA, name: "Mac mini sảnh", pairedAt: F.t0, lastSeen: F.t0,
            assignment: NodeAssignment(displays: ["D1": .program]), displays: [F.display("D1")])
        var row = NodeRow(node: node, status: nil, manifest: nil, masterVersion: "1.0", now: F.t0)
        // Chưa có tình trạng: đèn mất liên lạc, không gắn.
        row.attachInputs(received: ["Sân khấu"], held: [])
        #expect(row.inputs == nil)
        row.lamp = .ok
        row.attachInputs(received: [], held: [])
        #expect(row.inputs == nil)
        row.attachInputs(received: ["Sân khấu"], held: [])
        #expect(row.inputs?.text == "Đang nhận 1 nguồn hình · Sân khấu")
        // Đã có cảnh báo (máy bản cũ chưa hiện được Nguồn vào): giữ nguyên.
        row.inputs = NodeRow.Fact(kind: .warn, lead: "x", text: "y", fraction: nil)
        row.attachInputs(received: ["Sân khấu"], held: [])
        #expect(row.inputs?.lead == "x")
    }
}
