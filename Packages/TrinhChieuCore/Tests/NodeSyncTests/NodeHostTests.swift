import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.5: chính sách và câu chữ phía máy chủ")
struct NodeHostTests {
    private typealias F = NodeFixtures

    let utc = TimeZone(identifier: "UTC") ?? .current

    func paired(
        _ id: NodeID = F.nodeA, displays: [NodeDisplay] = [F.display("D1")], assignment: [String: OutputTarget] = [:]
    ) -> PairedNode {
        PairedNode(
            id: id, name: "Mac mini sảnh", pairedAt: F.t0, lastSeen: F.t0,
            assignment: NodeAssignment(displays: assignment), displays: displays)
    }

    func report(
        version: String = "1.0", missing: [MediaID] = [], media: NodeMediaReport? = nil, fonts: [String] = [],
        inputs: [InputSourceID] = [], incompatible: Int = 0
    ) -> NodeReport {
        NodeReport(
            nodeID: F.nodeA, app: NodeAppInfo(version: version, build: "1"), epoch: F.epochA, applied: [:],
            missingMedia: missing, missingFonts: fonts, unsupportedInputs: inputs, incompatibleScenes: incompatible,
            clock: NodeClockReport(offset: 0, roundTrip: 0.0008, uncertainty: 0.0004, samples: 8),
            media: media)
    }

    func status(health: NodeLinkHealth = .online, lastHeard: Date = F.t0, report: NodeReport? = nil) -> NodeStatus {
        NodeStatus(
            nodeID: F.nodeA, health: health, lastHeard: lastHeard, connected: health != .offline,
            incompatible: report.map { $0.incompatibleScenes > 0 } ?? false,
            missingMediaCount: report.map { $0.media?.missingCount ?? $0.missingMedia.count } ?? 0,
            media: report?.media, missingFonts: report?.missingFonts ?? [],
            unsupportedInputs: report?.unsupportedInputs ?? [], clock: report?.clock, report: report)
    }

    @Test("Bonjour: kiểu dịch vụ, TXT đi về được, TXT hỏng thì nil")
    func bonjour() {
        #expect(NodeBonjour.serviceType == "_trinhchieu-node._tcp")
        let txt = NodeBonjour.txt(masterID: F.masterID, name: "Máy\u{0}chủ")
        let parsed = NodeBonjour.parse(txt)
        #expect(parsed.masterID == F.masterID)
        #expect(parsed.name == "Máychủ")
        #expect(parsed.proto == NodeProtocolVersion.current)
        let broken = NodeBonjour.parse(["masterID": "không phải uuid", "proto": "x"])
        #expect(broken.masterID == nil && broken.proto == nil && broken.name == nil)
    }

    @Test("Ân hạn 15 giây lúc máy chủ mở: không báo mất liên lạc, chậm; máy không gán màn không báo mất liên lạc")
    func warningGrace() {
        let gate = NodeWarningGate(startedAt: F.t0)
        let offline = NodeStatus(nodeID: F.nodeA, health: .offline)
        let unassigned = NodeStatus(nodeID: F.nodeB, health: .offline)
        let fonts = NodeStatus(nodeID: F.nodeB, health: .online, missingFonts: ["Lora"])
        #expect(gate.warnings(statuses: [offline, fonts], assigned: [F.nodeA], now: F.t0 + 14).count == 1)
        #expect(
            gate.warnings(statuses: [offline, fonts], assigned: [F.nodeA], now: F.t0 + 14)
                == [.missingFonts(F.nodeB, ["Lora"])])
        #expect(
            gate.warnings(statuses: [offline, unassigned], assigned: [F.nodeA], now: F.t0 + 16) == [.offline(F.nodeA)])
        #expect(gate.inGrace(now: F.t0 + 1) && !gate.inGrace(now: F.t0 + 15))
    }

    @Test("Lưu Keychain: tên, vai, mã đổi thì lưu ngay; chỉ lần cuối thấy đổi thì 5 phút một lần")
    func archiveSave() {
        let node = paired(assignment: ["D1": .program])
        let saved = NodeRegistryArchive(nodes: [.init(node: node, token: "t")])
        var seen = node
        seen.lastSeen = F.t0 + 30
        let touched = NodeRegistryArchive(nodes: [.init(node: seen, token: "t")])
        #expect(!NodeRegistryArchive.needsSave(saved: saved, current: saved, lastSave: F.t0, now: F.t0 + 999))
        #expect(!NodeRegistryArchive.needsSave(saved: saved, current: touched, lastSave: F.t0, now: F.t0 + 60))
        #expect(NodeRegistryArchive.needsSave(saved: saved, current: touched, lastSave: F.t0, now: F.t0 + 300))
        var renamed = node
        renamed.name = "Máy khác"
        let changed = NodeRegistryArchive(nodes: [.init(node: renamed, token: "t")])
        #expect(NodeRegistryArchive.needsSave(saved: saved, current: changed, lastSave: F.t0, now: F.t0 + 1))
        #expect(NodeRegistryArchive.needsSave(saved: saved, current: NodeRegistryArchive(), lastSave: F.t0, now: F.t0))
    }

    @Test("Ba nhóm media: đang lên màn, mục kế tiếp có media, phần còn lại kèm Bảng bấm nhanh")
    func manifestSources() {
        let a = UUID(hashing: "a")
        let b = UUID(hashing: "b")
        let c = UUID(hashing: "c")
        let d = UUID(hashing: "d")
        let items: [(id: UUID, media: [MediaID])] = [(a, ["m1"]), (b, []), (c, ["m3", "m4"]), (d, ["m5"])]
        let scene = F.scene(1, [F.imageLayer("nen"), F.videoLayer("clip"), F.imageLayer("nen", kind: .overlay)])
        let live = NodeManifestSources.groups(scenes: [scene], planItems: items, liveItemID: a, extra: ["q1"])
        #expect(live.onAir == ["nen", "clip"])
        #expect(live.next == ["m3", "m4"])
        #expect(live.rest == ["m1", "m5", "q1"])
        let idle = NodeManifestSources.groups(scenes: [], planItems: items, liveItemID: nil, extra: [])
        #expect(idle.next == ["m1"])
        #expect(idle.rest == ["m3", "m4", "m5"])
        let unknown = NodeManifestSources.groups(scenes: [], planItems: items, liveItemID: UUID(), extra: [])
        #expect(unknown.next.isEmpty)
        #expect(unknown.rest == ["m1", "m3", "m4", "m5"])
    }

    @Test("Dòng máy con đang nối: vai, độ lệch, bản, đang chép media")
    func onlineRow() {
        let media = NodeMediaReport(
            manifestVersion: 1, bytesRemaining: 1_200_000_000, missingCount: 4, overBudgetCount: 0)
        let manifest = MediaManifest(
            version: 1, items: (0..<42).map { F.item("m\($0)", bytes: 1_000) }, fonts: ["A", "B", "C"])
        let row = NodeRow(
            node: paired(displays: [F.display("D1"), F.display("D2")], assignment: ["D1": .program]),
            status: status(report: report(media: media)), manifest: manifest, masterVersion: "1.0", now: F.t0 + 1,
            timeZone: utc)
        #expect(row.lamp == .ok)
        #expect(row.rolesText == "Màn D1: Đầu ra chính")
        #expect(row.clockText == "lệch 0,4 ms" && !row.clockLate)
        #expect(row.versionText == "bản 1.0" && !row.versionLate)
        #expect(row.seenText == "Đang nối")
        #expect(row.alert == nil)
        #expect(row.displays.map(\.size) == ["1920 × 1080", "1920 × 1080"])
        #expect(row.displays.map(\.target) == [.program, nil])
        #expect(row.media.kind == .progress)
        #expect(row.media.text == "Đã chép 38 / 42 media · còn 1,2 GB")
        #expect(row.fonts.text == "Đủ 3 phông của các mẫu đang dùng")
        #expect(row.copyProgress?.done == 38)
        #expect(NodeHostText.popoverStatus(row).text == "Chép media 38 / 42")
    }

    @Test("Mất liên lạc: lời giữ hình cuối có giờ, màn giữ hình, media lúc báo lần cuối")
    func lostRow() {
        let row = NodeRow(
            node: paired(assignment: ["D1": .program, "D9": .stage]),
            status: status(health: .offline, lastHeard: F.t0, report: report()), manifest: nil, masterVersion: "1.0",
            now: F.t0 + 12, timeZone: utc)
        #expect(row.lamp == .lost)
        #expect(row.seenText == "Mất liên lạc · 12 giây")
        #expect(row.clockText == "lệch —")
        #expect(row.alert == .lost(lead: "Mất liên lạc từ 8:00:00.", text: Self.lostText))
        #expect(row.displays.map(\.size) == ["giữ hình cuối", "đã rút"])
        #expect(row.displays.map(\.gone) == [false, true])
        #expect(row.media.text == "Đủ media lúc báo lần cuối (8:00:00)")
        #expect(NodeHostText.popoverStatus(row) == ("Mất liên lạc 12 giây", .danger))
    }

    static let lostText =
        "Màn của máy này đang giữ hình cuối, không hiện chữ gì lên màn. Máy con tự nối lại khi có mạng."

    @Test("Khác phiên bản, thiếu phông, chưa hiện được nguồn vào, ổ đầy")
    func issueRow() {
        let media = NodeMediaReport(manifestVersion: 1, bytesRemaining: 0, missingCount: 2, overBudgetCount: 2)
        let row = NodeRow(
            node: paired(),
            status: status(
                report: report(
                    version: "0.9", media: media, fonts: ["Lora Italic"], inputs: [.zoomWindow],
                    incompatible: 1)),
            manifest: nil, masterVersion: "1.0", now: F.t0, timeZone: utc)
        #expect(row.versionLate)
        #expect(
            row.alert
                == .version(
                    lead: "Khác phiên bản:",
                    text: "máy con 0.9, máy chủ 1.0. Máy con giữ hình đang chiếu, không nhận cảnh mới tới khi cập nhật."
                ))
        #expect(row.fonts.kind == .warn && row.fonts.lead == "Thiếu phông:")
        #expect(row.inputs?.lead == "Chưa hiện được Zoom, camera.")
        #expect(row.media.lead == "Ổ máy con đầy:")
    }

    @Test("Chưa có báo cáo: không đoán media, phông")
    func noReport() {
        let row = NodeRow(
            node: paired(), status: nil, manifest: nil, masterVersion: "1.0", now: F.t0 + 3, timeZone: utc)
        #expect(row.lamp == .lost)
        #expect(row.media.kind == .none && row.fonts.kind == .none)
        #expect(row.rolesText == "Chưa gán màn nào")
    }

    @Test("Đầu danh sách, cụm thanh công cụ, lời cảnh báo")
    func summaries() {
        let ok = NodeRow(
            node: paired(F.nodeA), status: status(report: report()), manifest: nil, masterVersion: "1.0", now: F.t0)
        let lost = NodeRow(node: paired(F.nodeB), status: nil, manifest: nil, masterVersion: "1.0", now: F.t0)
        #expect(NodeHostText.listMeta(rows: []) == "tối đa 8 máy")
        #expect(NodeHostText.listMeta(rows: [ok, lost]) == "2 / 8 · 1 đang nối · 1 mất liên lạc")
        #expect(NodeHostText.popoverMeta(rows: [ok, lost]) == "1 / 2 đang nối")
        #expect(NodeHostText.indicator(rows: [], warnings: []) == nil)
        let red = NodeHostText.indicator(rows: [ok, lost], warnings: [.offline(F.nodeB)])
        #expect(red?.level == .lost && red?.connected == 1)
        #expect(red?.summary == "Máy con: 1 đang nối, 1 mất liên lạc")
        #expect(NodeHostText.indicator(rows: [ok], warnings: [.missingMedia(F.nodeA, count: 2)])?.level == .late)
        #expect(NodeHostText.indicator(rows: [ok], warnings: [])?.level == .ok)
        let text = NodeHostText.warning(
            .offline(F.nodeA), name: "Mac mini sảnh", status: status(health: .offline), now: F.t0 + 12)
        #expect(text == "Máy con Mac mini sảnh mất liên lạc 12 giây. Màn của nó đang giữ hình cuối.")
        #expect(NodeHostText.warningKey(.missingMedia(F.nodeA, count: 3)) == "media.\(F.nodeA)")
        #expect(NodeHostText.nodeID(of: .noInputs(F.nodeB, [])) == F.nodeB)
    }

    @Test("Ghép: lời sai mã còn lần thử, huỷ, hết hạn; số, giờ, dung lượng")
    func pairingAndNumbers() {
        #expect(
            NodeHostText.approval(.wrongCode(attemptsLeft: 2))
                == ("Mã chưa đúng, còn 2 lần. Sai cả 2 lần thì yêu cầu bị huỷ, máy con hiện mã mới.", true))
        #expect(NodeHostText.approval(.cancelled).isError)
        #expect(!NodeHostText.approval(.approved(paired())).isError)
        #expect(NodeHostText.countdown(228) == "3:48")
        #expect(NodeHostText.countdown(-5) == "0:00")
        #expect(NodeHostText.decimal(0.44) == "0,4")
        #expect(NodeHostText.decimal(.nan) == "—")
        #expect(NodeHostText.bytes(18_600_000_000) == "18,6 GB")
        #expect(NodeHostText.bytes(350_000_000) == "350 MB")
        #expect(NodeHostText.duration(12) == "12 giây")
        #expect(NodeHostText.duration(7_200) == "2 giờ")
        #expect(NodeHostText.duration(.infinity) == "0 giây")
        #expect(NodeHostText.clockTime(F.t0, timeZone: utc) == "8:00:00")
        #expect(
            NodeHostText.roleChoices.map(NodeHostText.roleName) == [
                "Đầu ra chính", "Cửa sổ phát", "Màn hình nhắc", "Không dùng",
            ])
    }

    @Test("Dòng Kiểm tra trước giờ từ tình trạng máy con")
    func preflightNode() {
        let node = PreflightMachineFacts.Node(
            name: "Máy sảnh", status: status(report: report(missing: ["a", "b"], fonts: ["Lora"])))
        #expect(
            node
                == .init(name: "Máy sảnh", offline: false, incompatible: false, missingMedia: 2, missingFonts: ["Lora"])
        )
    }
}
