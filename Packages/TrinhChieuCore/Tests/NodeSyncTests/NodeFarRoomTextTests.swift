import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.18m: chữ của phòng phụ trên giao diện")
struct NodeFarRoomTextTests {
    private typealias F = NodeFixtures
    private typealias Kind = NodeJournalEntry.Kind

    // MARK: - Nhật ký

    private static func snapshot(
        live: Bool = true, online: Bool = true, heard: Date? = nil, nodes: [NodeID] = [F.nodeA],
        _ change: (inout NodeStatusSnapshot.Node) -> Void = { _ in }
    ) -> NodeStatusSnapshot {
        var node = NodeStatusSnapshot.Node(online: online, lastHeard: heard)
        node.videoHeight = 1080
        node.playoutMs = 1000
        change(&node)
        return NodeStatusSnapshot(live: live, nodes: Dictionary(uniqueKeysWithValues: nodes.map { ($0, node) }))
    }

    private static func run(_ steps: [(TimeInterval, NodeStatusSnapshot)]) throws -> NodeServiceJournal {
        var book = NodeServiceJournalBook()
        for (at, snapshot) in steps {
            book.observe(snapshot, now: F.t0 + at)
        }
        return try #require(book.services.last)
    }

    /// Buổi của mẫu `settings-remote-journal`.
    private static func service() throws -> NodeServiceJournal {
        try run([
            (0, snapshot { $0.missingMedia = 2 }),
            (60, snapshot()),
            (100, snapshot { $0.playoutMs = 1500 }),
            (
                200,
                snapshot {
                    $0.playoutMs = 1500
                    $0.weak = true
                }
            ),
            (
                203,
                snapshot {
                    $0.playoutMs = 1500
                    $0.weak = true
                    $0.videoHeight = 720
                }
            ),
            (
                218,
                snapshot {
                    $0.playoutMs = 1500
                    $0.videoHeight = 720
                }
            ),
            (230, snapshot { $0.playoutMs = 1500 }),
            (315, snapshot(online: false, heard: F.t0 + 300)),
            (
                372,
                snapshot(heard: F.t0 + 372) {
                    $0.playoutMs = 1500
                    $0.holding = true
                    $0.holdingAfter = 30
                }
            ),
            (400, snapshot(live: false) { $0.playoutMs = 1500 }),
            (1100, snapshot(live: false) { $0.playoutMs = 1500 }),
        ])
    }

    @Test("Khối Nhật ký phòng phụ: đúng lời và thứ tự của mẫu, dòng cuối là tóm tắt")
    func serviceLines() throws {
        let service = try Self.service()
        let lines = service.lines(names: [F.nodeA: "Máy mẫu"], timeZone: .gmt)
        #expect(
            lines.map(\.text) == [
                "Máy mẫu đã nối, đường xa", "Còn thiếu 2 media", "Đã chép đủ media", "Tăng độ trễ phát lên 1,5 giây",
                "Đường yếu 18 giây, hạ hình 720p", "Lên lại hình 1080p", "Mất liên lạc 1 phút 12 giây",
                "Hiện Trang chờ 42 giây", "Đã nối lại",
                "Hết buổi · 1 lần mất liên lạc, 1 lần đường yếu, tiếng hụt 0 lần ngoài lúc mất liên lạc",
            ])
        #expect(lines[0].parts.map(\.isStrong) == [false, true, false])
        #expect(lines[4].parts.first == NodeJournalLine.Part("Đường yếu 18 giây", strong: true))
        #expect(lines[6].time == NodeHostText.clockTime(F.t0 + 300, timeZone: .gmt))
        #expect(Set(lines.map(\.id)).count == lines.count)
        // Bản chép đi có đúng các dòng đang thấy.
        let copied = service.text(names: [F.nodeA: "Máy mẫu"], timeZone: .gmt).split(separator: "\n").dropFirst()
        #expect(copied.map(String.init) == lines.map { "\($0.time) \($0.text)" })
    }

    @Test("Hai máy con: mỗi dòng có tên máy, địa chỉ trong tên bị bỏ")
    func twoNodes() throws {
        let service = try Self.run([
            (0, Self.snapshot(nodes: [F.nodeA, F.nodeB])),
            (5, Self.snapshot(nodes: [F.nodeA, F.nodeB]) { $0.videoHeight = 720 }),
        ])
        let text = service.text(names: [F.nodeA: "Sảnh", F.nodeB: "Máy 192.0.2.7"], timeZone: .gmt)
        #expect(text.contains(" Sảnh: Hạ hình 720p\n") && text.contains(" Máy …: Hạ hình 720p\n"))
        #expect(!text.contains("192.0"))
        #expect(service.lines(names: [:], timeZone: .gmt).last?.time.isEmpty == true)
        #expect(service.summary.hasPrefix("Đang ghi · 0 lần"))
    }

    @Test("Tên buổi: thứ, ngày, giờ bắt đầu và kết thúc")
    func title() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 8, minute: 40)))
        var book = NodeServiceJournalBook()
        book.observe(Self.snapshot(), now: start)
        #expect(book.current?.title(timeZone: .gmt) == "Chúa Nhật 20/12 · từ 8:40, đang ghi")
        for minute in 1...145 {
            book.observe(Self.snapshot(), now: start + Double(minute) * 60)
        }
        book.observe(Self.snapshot(live: false), now: start + 145 * 60 + 700)
        #expect(book.services.first?.title(timeZone: .gmt) == "Chúa Nhật 20/12 · 8:40 đến 11:05")
    }

    @Test("Gần đây: năm việc mới nhất, mới trước, không số giây mất liên lạc; đang mất thì suy ra Trang chờ")
    func recent() throws {
        let service = try Self.service()
        func recent(_ service: NodeServiceJournal, after: Int? = 30, _ seconds: TimeInterval) -> [String] {
            service.recent(for: F.nodeA, playoutMs: 1000, holdingAfter: after, now: F.t0 + seconds, timeZone: .gmt)
                .map(\.text)
        }
        #expect(
            recent(service, 1100) == [
                "Đã nối lại", "Hiện Trang chờ", "Mất liên lạc", "Lên lại hình 1080p", "Đường yếu 18 giây, hạ hình 720p",
            ])
        #expect(recent(service, 100_000).isEmpty)
        let lost = try Self.run([
            (0, Self.snapshot(heard: F.t0)), (20, Self.snapshot(online: false, heard: F.t0 + 5)),
        ])
        #expect(recent(lost, 5.5) == ["Mất liên lạc", "Đã nối"])
        #expect(recent(lost, 20) == ["Giữ hình cuối, tiếng tắt dần", "Mất liên lạc", "Đã nối"])
        #expect(recent(lost, 35).first == "Đang hiện Trang chờ")
        #expect(recent(lost, after: nil, 500).first == "Giữ hình cuối, tiếng tắt dần")
    }

    // MARK: - Thẻ máy con

    private static func row(
        lostFor: TimeInterval?, page: NodeHoldingPage = .builtIn, link: NodeLink = .far,
        _ change: (inout NodeReport) -> Void = { _ in }
    ) -> NodeRow {
        var report = NodeReport(nodeID: F.nodeA, app: F.app, displays: [F.display("D1")])
        report.holding = false
        report.presenting = NodePresentingReport(video: 1080, audio: .playing)
        change(&report)
        let heard = F.t0 - (lostFor ?? 0)
        let status = NodeStatus(
            nodeID: F.nodeA, health: lostFor == nil ? .online : .offline, lastHeard: heard, connected: lostFor == nil,
            report: report, link: link, linkStats: NodeLinkStats(roundTrip: 0.038))
        let node = PairedNode(
            id: F.nodeA, name: "Máy mẫu", pairedAt: F.t0, lastSeen: heard,
            assignment: NodeAssignment(displays: ["D1": .program]), displays: [F.display("D1")])
        var row = NodeRow(
            node: node, status: status, manifest: nil, masterVersion: "1.0", now: F.t0, timeZone: .gmt)
        row.attachRemote(status: status, setting: nil)
        row.attachAudio(source: .program, host: .sending(nodes: 1), report: nil)
        row.attachFarRoom(status: status, holding: .init(page: page), recent: [], now: F.t0, timeZone: .gmt)
        return row
    }

    @Test("Đang phát: hình, tiếng, chữ; máy nội bộ và máy con bản cũ thì không có")
    func playing() {
        #expect(Self.row(lostFor: nil).farRoom?.playing?.text == "Hình 1080p · Tiếng đang phát · Chữ khớp")
        #expect(Self.row(lostFor: nil).farRoom?.playing?.kind == .ok)
        let waiting = Self.row(lostFor: nil) { $0.presenting = NodePresentingReport(audio: .waiting) }
        #expect(
            waiting.farRoom?.playing?.text == "Không có camera hay Zoom · Tiếng đang chờ · Chữ khớp"
                && waiting.farRoom?.playing?.kind == .warn)
        #expect(Self.row(lostFor: nil) { $0.presenting = nil }.farRoom?.playing == nil)
        #expect(Self.row(lostFor: nil, link: .lan).farRoom == nil)
    }

    @Test("Mất liên lạc: đúng lời của mẫu, giữ hình cuối trước rồi Trang chờ, quá 60 giây thì nhắn")
    func lost() {
        let row = Self.row(lostFor: 42)
        #expect(
            row.alert
                == .lost(
                    lead: "Phòng phụ mất liên lạc 42 giây, đang tự nối lại.",
                    text: "Màn phòng phụ đang hiện Trang chờ, loa im. Quá 60 giây: nhắn người phụ trách chuyển sang "
                        + "Zoom dự phòng."))
        #expect(row.seenText == "Mất liên lạc · 42 giây")
        #expect(row.farRoom?.isHolding == true && row.farRoom?.showsBackupGuide == true)
        #expect(row.displays.first?.size == "Trang chờ")
        #expect(row.audio.note == "Phòng phụ đang im")
        #expect(row.network?.lead.hasPrefix("Không có trả lời từ ") == true)
        #expect(row.network?.text == "Đang thử nối lại mỗi 5 giây")
        #expect(Self.row(lostFor: 20).farRoom?.isHolding == false)
        #expect(Self.row(lostFor: 500, page: .none).farRoom?.isHolding == false)
        #expect(Self.row(lostFor: 500) { $0.holding = nil }.farRoom?.isHolding == false)
        guard case .lost(let lead, let text)? = Self.row(lostFor: 72).alert else {
            Issue.record("phải là mất liên lạc")
            return
        }
        #expect(lead.contains("1 phút 12 giây"))
        #expect(text.hasSuffix("loa im. Nhắn người phụ trách chuyển sang Zoom dự phòng."))
    }

    @Test("Ô chọn thời gian chờ")
    func choices() {
        #expect(NodeHostText.holdingChoices.map(NodeHostText.holdingChoice).last == "Không bao giờ, giữ hình cuối")
        #expect(NodeHostText.holdingChoices(including: 30) == [10, 30, 60, 120, 0])
        #expect(NodeHostText.holdingChoices(including: 45) == [10, 30, 45, 60, 120, 0])
    }

    // MARK: - Kiểm tra trước buổi nhóm

    @Test("Mục Phòng phụ: lời của mẫu, nút sửa, tóm tắt")
    func readiness() {
        var input = NodeRemoteReadinessInput()
        input.name = "Máy mẫu"
        input.appVersion = "0.9.17"
        input.clock = NodeClockReport(offset: 0, roundTrip: 0.038, uncertainty: 0.019, samples: 16)
        input.link = NodeLinkStats(roundTrip: 0.038, jitter: 0.006, lostRecent: 1)
        input.linkProbed = true
        input.media = NodeMediaReport(
            manifestVersion: 1, bytesRemaining: 88_000_000, missingCount: 2, overBudgetCount: 0)
        input.copyBitsPerSecond = 2_000_000
        input.fontCount = 3
        input.audioSource = .program
        input.lowestVideoHeight = 1080
        input.pictureNames = ["Camera sân khấu"]
        input.playout = NodePlayout(delayMs: 1000)
        input.displays = 1
        input.assignedDisplays = 1
        input.minRefreshHz = 60
        input.keepsAwake = true
        let findings = NodeRemoteReadiness.findings(input)
        #expect(
            findings.map(NodeHostText.readinessDetail) == [
                "Máy mẫu · đường xa", "Cùng bản 0.9.17", "16 mẫu · sai số 19 ms",
                "Thử 30 giây: khứ hồi 38 ms, dao động 6 ms, mất 1 lượt. Vẫn dùng được; Hệ thống tự tăng độ trễ phát "
                    + "nếu cần",
                "Còn đang chép 2 tệp · khoảng 6 phút", "Đủ 3 phông",
                "Máy con đặt Tiếng chương trình nhưng công tắc Gửi tiếng chương trình đang tắt",
                "Camera sân khấu 1080p", "Tự chỉnh · 1,0 giây", "1 màn đã gán, 60 Hz", "Máy con đang giữ máy thức",
            ])
        #expect(findings.compactMap(\.fix) == [.turnOnProgramAudio])
        let summary = NodeHostText.readinessSummary(findings, probedAt: F.t0, timeZone: .gmt)
        #expect(summary.lead == "1 lỗi")
        #expect(summary.text == " · 2 lưu ý · thử lúc \(NodeHostText.shortTime(F.t0, timeZone: .gmt))")
        #expect(NodeHostText.readinessSummary([findings[0]], probedAt: nil).text == "Đạt cả 1 dòng · chưa thử")
        #expect(NodeHostText.roughly(59) == "dưới 1 phút" && NodeHostText.roughly(61) == "khoảng 2 phút")
    }

    // MARK: - Cửa sổ máy con

    @Test("Khối tình trạng lớn: ba trạng thái; máy nội bộ và lúc ghép thì không có")
    func statusBlock() {
        var input = NodeStatusBlockInput(isFar: true, phase: .online)
        input.videoHeight = 1080
        input.programAudio = NodeProgramAudioReport(state: .playing)
        input.playoutMs = 1000
        #expect(
            NodeModeText.statusBlock(input)
                == NodeStatusBlock(
                    tone: .ok, title: "Đang nhận từ hội trường chính",
                    detail: "Hình 1080p · tiếng đang phát · phát chậm 1,0 giây so với hội trường chính"))
        input.isWeak = true
        #expect(NodeModeText.statusBlock(input)?.title == "Đường yếu, Hệ thống đang tự chỉnh")
        input.phase = .reconnecting(attempt: 9)
        input.lostFor = 72.4
        input.isHolding = true
        #expect(
            NodeModeText.statusBlock(input)
                == NodeStatusBlock(
                    tone: .lost, title: "Mất liên lạc 01:12, đang tự nối lại",
                    detail: "Không cần bấm gì. Màn đang hiện Trang chờ. Nếu cần, mở Zoom theo hướng dẫn dự phòng."))
        input.lostFor = 12
        input.isHolding = false
        #expect(NodeModeText.statusBlock(input)?.detail == "Không cần bấm gì. Màn đang giữ hình cuối.")
        input.phase = .revoked
        #expect(NodeModeText.statusBlock(input) == nil)
        #expect(NodeModeText.statusBlock(NodeStatusBlockInput(isFar: false, phase: .online)) == nil)
        #expect(NodeModeText.holdingDetail(index: 0) == "Màn 1 · đang hiện Trang chờ")
    }

    @Test("Cửa sổ máy con đường xa: đèn đường yếu, lời mất liên lạc có giờ và lần thử kế")
    func window() {
        var input = NodeWindowInput(
            nodeName: "A", phase: .online, hasCredentials: true, masterName: "Máy chủ", appVersion: "1", isFar: true)
        input.isWeak = true
        #expect(NodeModeText.window(input).pill == "Đường yếu" && NodeModeText.window(input).tone == .late)
        input.phase = .reconnecting(attempt: 1)
        input.lostSince = "10:41:25"
        input.retryIn = 5
        #expect(
            NodeModeText.window(input).notice
                == "Mất liên lạc với hội trường chính từ 10:41:25. Thử lại sau 5 giây.")
    }
}
