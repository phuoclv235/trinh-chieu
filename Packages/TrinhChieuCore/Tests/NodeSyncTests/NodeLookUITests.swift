import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

/// TM.8 PR 2: tên Cảnh riêng trong `assign`, vai dựng hình của kênh trên máy con, chữ của ô "Cảnh đầu ra" (mẫu
/// `settings-look*`, `node-window-look`). Tên Cảnh, tên màn là mẫu trung tính.
@Suite("TM.8 PR 2: Cảnh riêng trên giao diện máy chủ và máy con")
struct NodeLookUITests {
    private typealias F = NodeFixtures

    static let lookA = UUID(uuidString: "5A000000-0000-0000-0000-00000000000A")!
    static let lookB = UUID(uuidString: "5B000000-0000-0000-0000-00000000000B")!
    static let privateA = NodeChannel(target: .program, look: lookA)
    static let privateB = NodeChannel(target: .program, look: lookB)

    let clock = FakeNodeClock()

    func makeHub() -> NodeHub {
        let clock = clock
        return NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
    }

    func assigns(_ messages: [SSEMessage]) -> [NodeAssignment] {
        messages.filter { $0.event == NodeEventName.assign }.compactMap {
            NodeCoding.decode(NodeAssignment.self, from: $0.data)
        }
    }

    // MARK: - Tên Cảnh trong `assign`

    @Test("lookNames: chỉ ghi khi có, bỏ tên của Cảnh không dùng, cắt tên dài, đọc khoan dung")
    func lookNamesCoding() throws {
        let plain = NodeAssignment(displays: ["D1": .program], looks: ["D1": Self.lookA])
        #expect(!(NodeCoding.encodeLine(plain) ?? "").contains("lookNames"))
        let named = plain.named([Self.lookA: "Chỉ lời", Self.lookB: "Không dùng tới"])
        #expect(named.lookNames == [Self.lookA: "Chỉ lời"])
        #expect(named.lookName(for: "D1") == "Chỉ lời")
        #expect(named.lookName(for: "D2") == nil)
        let line = try #require(NodeCoding.encodeLine(named))
        #expect(line.contains("\"lookNames\":{\"\(Self.lookA.uuidString)\":\"Chỉ lời\"}"))
        #expect(NodeCoding.decode(NodeAssignment.self, from: line) == named)

        let long = plain.named([Self.lookA: String(repeating: "a", count: 500)])
        #expect(long.lookNames[Self.lookA]?.count == NodeAssignment.maxLookNameLength)

        // Khoá hỏng, mã lạ, Cảnh không dùng: bỏ riêng phần đó, phần còn lại đọc được.
        let lenient = try #require(
            NodeCoding.decode(
                NodeAssignment.self,
                from: "{\"displays\":{\"D1\":\"program\"},\"looks\":{\"D1\":\"\(Self.lookA.uuidString)\"},"
                    + "\"lookNames\":{\"x\":\"a\",\"\(Self.lookB.uuidString)\":\"b\",\"\(Self.lookA.uuidString)\":7}}"))
        #expect(lenient == plain)
        #expect(
            NodeCoding.decode(NodeAssignment.self, from: "{\"displays\":{\"D1\":\"program\"},\"lookNames\":3}")
                == NodeAssignment(displays: ["D1": .program]))
        // Máy con bản cũ chưa biết khoá: JSON không có Cảnh riêng giữ đúng byte cũ.
        #expect(
            NodeCoding.encodeLine(NodeAssignment(displays: ["D1": .program]).named([Self.lookA: "x"]))
                == "{\"displays\":{\"D1\":\"program\"}}")
    }

    @Test("Hub gửi tên Cảnh cho máy con hiểu kênh riêng; máy bản cũ nhận đúng byte cũ; đổi tên thì gửi lại assign")
    func hubSendsLookNames() async throws {
        let hub = makeHub()
        await hub.setLookNames([Self.lookA: "Chỉ lời"])
        let assignment = NodeAssignment(displays: ["D1": .program], looks: ["D1": Self.lookA])
        let aware = try #require(
            await hub.subscribe(
                nodeID: F.nodeA, assignment: assignment, lastEventID: nil, resumeEpoch: nil, acceptsLooks: true,
                now: F.t0))
        let legacy = try #require(
            await hub.subscribe(
                nodeID: F.nodeB, assignment: assignment, lastEventID: nil, resumeEpoch: nil, acceptsLooks: false,
                now: F.t0))
        #expect(assigns(await hub.takePending(aware)).map { $0.lookName(for: "D1") } == ["Chỉ lời"])
        let legacyLines = await hub.takePending(legacy).filter { $0.event == NodeEventName.assign }.map(\.data)
        #expect(legacyLines == [NodeCoding.encodeLine(assignment)].compactMap { $0 })

        // Đổi tên Cảnh đang dùng: máy hiểu kênh riêng nhận lại assign; máy bản cũ không nhận gì.
        await hub.setLookNames([Self.lookA: "Lời to"])
        #expect(assigns(await hub.takePending(aware)).map { $0.lookName(for: "D1") } == ["Lời to"])
        #expect(await hub.takePending(legacy).isEmpty)
        // Đổi tên Cảnh không ai dùng, hay đặt lại y như cũ: không gửi gì.
        await hub.setLookNames([Self.lookA: "Lời to", Self.lookB: "Khác"])
        await hub.setLookNames([Self.lookA: "Lời to", Self.lookB: "Khác"])
        #expect(await hub.takePending(aware).isEmpty)

        // Đổi vai giữa chừng: assign mới vẫn kèm tên.
        let next = NodeAssignment(displays: ["D1": .program, "D2": .stage], looks: ["D1": Self.lookA])
        _ = await hub.assignmentChanged(nodeID: F.nodeA, assignment: next, now: F.t0)
        #expect(assigns(await hub.takePending(aware)).last?.lookName(for: "D1") == "Lời to")
    }

    // MARK: - Vai dựng hình của kênh trên máy con

    @Test("Kênh chung giữ vai của nó; kênh riêng mượn vai trống, ưu tiên vai gốc, giữ vai cũ khi còn trống")
    func channelRoles() {
        // Chỉ một kênh riêng: dùng luôn vai gốc.
        #expect(NodeChannelRoles.roles(for: [Self.privateA]) == [Self.privateA: .program])
        // Màn LED và màn có Cảnh riêng cùng vai gốc: kênh riêng sang vai trống đầu tiên.
        let both = NodeChannelRoles.roles(for: [.shared(.program), Self.privateA])
        #expect(both == [.shared(.program): .program, Self.privateA: .broadcast])
        // Ba kênh: đủ ba vai, không trùng.
        let three = NodeChannelRoles.roles(for: [.shared(.program), Self.privateA, Self.privateB])
        #expect(Set(three.values).count == 3)
        #expect(three[.shared(.program)] == .program)
        // Kênh chung vừa xuất hiện chiếm lại vai của nó; kênh riêng giữ vai cũ nếu còn trống.
        let previous: [NodeChannel: OutputTarget] = [Self.privateA: .stage]
        #expect(
            NodeChannelRoles.roles(for: [.shared(.program), Self.privateA], previous: previous) == [
                .shared(.program): .program, Self.privateA: .stage,
            ])
        let kicked = NodeChannelRoles.roles(
            for: [.shared(.stage), Self.privateA], previous: [Self.privateA: .stage])
        #expect(kicked == [.shared(.stage): .stage, Self.privateA: .program])
        // Quá ba kênh: kênh riêng thừa không có vai.
        let lookC = NodeChannel(target: .stage, look: UUID(uuidString: "5C000000-0000-0000-0000-00000000000C"))
        let four = NodeChannelRoles.roles(for: [.shared(.program), .shared(.stage), Self.privateA, lookC])
        #expect(four.count == 3)
        #expect(four[.shared(.program)] == .program && four[.shared(.stage)] == .stage)
    }

    // MARK: - Chữ

    @Test("Ô Cảnh đầu ra: Theo máy chủ, tên, đã xoá; chân danh sách; tỉ lệ khung")
    func lookTexts() {
        #expect(NodeHostText.lookLabel(look: nil, name: nil, missing: false) == "Theo máy chủ")
        #expect(NodeHostText.lookLabel(look: Self.lookA, name: "Chỉ lời", missing: false) == "Chỉ lời")
        #expect(NodeHostText.lookLabel(look: Self.lookA, name: "Chỉ lời", missing: true) == "Chỉ lời (đã xoá)")
        #expect(NodeHostText.lookLabel(look: Self.lookA, name: nil, missing: true) == "Cảnh đã xoá")
        #expect(
            NodeHostText.lookTip(look: Self.lookA, name: "Chỉ lời", missing: true)
                == "Cảnh “Chỉ lời” đã bị xoá; màn này đang chiếu theo máy chủ")
        #expect(NodeHostText.lookUsage(used: 1) == "Đang dùng 1 / 4 Cảnh riêng trên mọi máy con")
        #expect(NodeHostText.lookUsage(used: 9) == "Đang dùng 4 / 4 Cảnh riêng trên mọi máy con")
        #expect(NodeHostText.aspect(PixelSize(width: 1920, height: 1080)) == "16:9")
        #expect(NodeHostText.aspect(PixelSize(width: 3840, height: 1080)) == "32:9")
        #expect(NodeHostText.aspect(PixelSize(width: 1366, height: 768)) == "1366 × 768")
        #expect(NodeHostText.aspect(PixelSize(width: 0, height: 1080)) == "—")
        #expect(NodeModeText.lookLine(look: Self.lookA, name: "Chỉ lời") == "Cảnh: Chỉ lời")
        #expect(NodeModeText.lookLine(look: Self.lookA, name: nil) == "Cảnh riêng")
        #expect(NodeModeText.lookLine(look: nil, name: "x") == nil)
        #expect(NodeModeText.inputsLine(count: 2) == "Đang nhận 2 nguồn hình")
        #expect(NodeModeText.inputsLine(count: 0) == nil)
    }

    @Test("NodeRow: dòng vai kèm tên Cảnh; Cảnh đã xoá báo missing và không ghi tên; chưa biết thư viện thì không báo")
    func rowLooks() {
        let node = PairedNode(
            id: F.nodeA, name: "Mac mini sảnh", pairedAt: F.t0, lastSeen: F.t0,
            assignment: NodeAssignment(
                displays: ["D1": .program, "D2": .program], looks: ["D2": Self.lookA]),
            displays: [F.display("D1"), F.display("D2")])
        let row = NodeRow(
            node: node, status: nil, manifest: nil, masterVersion: "1.0", now: F.t0,
            lookNames: [Self.lookA: "Chỉ lời"])
        #expect(row.displays.map(\.look) == [nil, Self.lookA])
        #expect(row.displays[1].lookName == "Chỉ lời")
        #expect(!row.displays[1].lookMissing)
        #expect(row.displays[1].channel == Self.privateA)
        #expect(row.rolesText.hasSuffix(": Đầu ra chính, Chỉ lời"))

        let gone = NodeRow(node: node, status: nil, manifest: nil, masterVersion: "1.0", now: F.t0, lookNames: [:])
        #expect(gone.displays[1].lookMissing)
        #expect(!gone.rolesText.contains("Chỉ lời"))
        let unknown = NodeRow(node: node, status: nil, manifest: nil, masterVersion: "1.0", now: F.t0)
        #expect(!unknown.displays[1].lookMissing)
    }
}
