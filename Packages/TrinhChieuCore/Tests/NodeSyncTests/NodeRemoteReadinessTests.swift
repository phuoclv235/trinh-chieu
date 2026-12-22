import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.18: phòng phụ đã sẵn sàng chưa")
struct NodeRemoteReadinessTests {
    private typealias F = NodeFixtures
    private typealias Check = NodeReadinessFinding.Check
    private typealias Level = NodeReadinessFinding.Level

    /// Phòng phụ ổn mọi mặt.
    private static func good() -> NodeRemoteReadinessInput {
        var input = NodeRemoteReadinessInput()
        input.clock = NodeClockReport(offset: 0, roundTrip: 0.04, uncertainty: 0.02, samples: 8)
        input.link = NodeLinkStats(roundTrip: 0.04, jitter: 0.005)
        input.media = NodeMediaReport(manifestVersion: 1, bytesRemaining: 0, missingCount: 0, overBudgetCount: 0)
        input.programAudioOn = true
        input.audioSource = .program
        input.programAudio = NodeProgramAudioReport(state: .playing, bufferMs: 900)
        input.lowestVideoHeight = 1080
        input.playout = NodePlayout(delayMs: 1000)
        input.advisedDelayMs = 1000
        input.displays = 1
        input.assignedDisplays = 1
        input.minRefreshHz = 60
        input.keepsAwake = true
        return input
    }

    private static func row(
        _ check: Check, _ change: (inout NodeRemoteReadinessInput) -> Void
    ) -> (Level, String)? {
        var input = good()
        change(&input)
        return NodeRemoteReadiness.findings(input).first { $0.check == check }.map { ($0.level, $0.detailKey) }
    }

    @Test("Ổn mọi mặt: mười một dòng Đạt, đúng thứ tự bảng")
    func allGood() {
        let findings = NodeRemoteReadiness.findings(Self.good())
        #expect(findings.map(\.check) == Check.allCases)
        #expect(findings.allSatisfy { $0.level == .ok })
        #expect(NodeRemoteReadiness.worst(findings) == .ok)
        #expect(NodeRemoteReadiness.findings(NodeRemoteReadinessInput()).map(\.check) == Check.allCases)
    }

    @Test("Không nối: chỉ một dòng Lỗi, bỏ báo cáo cũ")
    func offline() {
        var input = Self.good()
        input.connected = false
        input.missingFonts = ["A"]
        let findings = NodeRemoteReadiness.findings(input)
        #expect(findings == [NodeReadinessFinding(check: .connection, level: .error, detailKey: "offline")])
    }

    @Test("Từng dòng của bảng ở mức Lưu ý và Lỗi")
    func table() {
        let cases: [(Check, Level, String, (inout NodeRemoteReadinessInput) -> Void)] = [
            (.version, .note, "app", { $0.appVersionMatches = false }),
            (.version, .error, "protocol", { $0.protocolMatches = false }),
            (
                .clock, .note, "settling",
                {
                    $0.clock?.samples = 3
                    $0.connectedFor = 10
                }
            ),
            (.clock, .error, "samples", { $0.clock?.samples = 3 }),
            (.clock, .note, "uncertain", { $0.clock?.uncertainty = 0.061 }),
            (.clock, .ok, "ok", { $0.clock?.uncertainty = 0.06 }),
            (.link, .error, "lost", { $0.probeLostContact = true }),
            (.link, .note, "roundTrip", { $0.link?.roundTrip = 0.251 }),
            (.link, .note, "jitter", { $0.link?.jitter = 0.061 }),
            (.link, .note, "loss", { $0.link?.lostRecent = 1 }),
            (.link, .ok, "ok", { $0.link?.roundTrip = 0.25 }),
            (
                .media, .error, "missing",
                {
                    $0.media?.missingCount = 2
                    $0.missingProgramMedia = 2
                }
            ),
            (
                .media, .note, "copying",
                {
                    $0.media?.missingCount = 2
                    $0.media?.bytesRemaining = 1000
                    $0.missingProgramMedia = 1
                }
            ),
            (
                .media, .note, "stuck",
                {
                    $0.media?.missingCount = 1
                    $0.media?.overBudgetCount = 1
                }
            ),
            (.fonts, .error, "missing", { $0.missingFonts = ["Phông mẫu"] }),
            (.programAudio, .error, "switchOffSelected", { $0.programAudioOn = false }),
            (
                .programAudio, .note, "switchOff",
                {
                    $0.programAudioOn = false
                    $0.audioSource = .local
                }
            ),
            (.programAudio, .error, "hostDevice", { $0.hostAudioDevicePresent = false }),
            (.programAudio, .note, "notSelected", { $0.audioSource = .local }),
            (.programAudio, .error, "noStream", { $0.programAudio?.state = .silent }),
            (.programAudio, .error, "nodeDevice", { $0.programAudio?.state = .noDevice }),
            (.programAudio, .note, "hostSilent", { $0.hostLevelSilent = true }),
            (.programAudio, .note, "underruns", { $0.programAudio?.underruns = 2 }),
            (.picture, .error, "undecodable", { $0.undecodableInputs = [InputSourceID("camera-1")] }),
            (.picture, .note, "low", { $0.lowestVideoHeight = 540 }),
            (.picture, .ok, "noVideo", { $0.lowestVideoHeight = nil }),
            (
                .playout, .note, "low",
                {
                    $0.playoutManual = true
                    $0.advisedDelayMs = 1300
                }
            ),
            (.playout, .ok, "ok", { $0.advisedDelayMs = 1300 }),
            (
                .playout, .ok, "ok",
                {
                    $0.playoutManual = true
                    $0.advisedDelayMs = 1299
                }
            ),
            (.displays, .error, "missing", { $0.assignedDisplays = 2 }),
            (.displays, .note, "unassigned", { $0.assignedDisplays = 0 }),
            (.displays, .note, "slow", { $0.minRefreshHz = 30 }),
            (.awake, .error, "sleeps", { $0.keepsAwake = false }),
        ]
        for (check, level, key, change) in cases {
            let row = Self.row(check, change)
            #expect(row?.0 == level, "\(check) \(key)")
            #expect(row?.1 == key, "\(check) \(key)")
        }
    }

    @Test("Máy con bản cũ thiếu trường: Chưa có số liệu, mức Lưu ý, không dòng nào Lỗi")
    func oldNode() {
        let report = NodeReport(nodeID: F.nodeA, app: F.app, displays: [F.display("D1")])
        let status = NodeStatus(
            nodeID: F.nodeA, health: .online, connected: true, report: report, link: .far)
        let input = NodeRemoteReadinessInput(
            status: status, masterVersion: "1.0", assigned: NodeAssignment(displays: ["D1": .program]),
            manifestCount: 10, programCount: 4)
        let findings = NodeRemoteReadiness.findings(input)
        #expect(NodeRemoteReadiness.worst(findings) == .note)
        let missing = findings.filter { $0.detailKey == NodeRemoteReadiness.noDataKey }
        #expect(missing.map(\.check) == [.clock, .link, .media, .picture, .awake])
        for finding in missing {
            #expect(NodeHostText.readinessDetail(finding).hasPrefix("Chưa có số liệu"))
        }
    }

    @Test("Từ NodeStatus: tệp của chương trình thiếu, màn đã gán, số đo")
    func fromStatus() {
        var report = NodeReport(
            nodeID: F.nodeA, app: NodeAppInfo(version: "0.9", build: "1"),
            displays: [
                F.display("D1"), NodeDisplay(id: "D2", name: "Màn 2", pixelSize: .fullHD, refreshRate: 30),
            ])
        report.awake = true
        report.presenting = NodePresentingReport(video: 720, lateFrames: 1, audio: .playing)
        var status = NodeStatus(
            nodeID: F.nodeA, health: .online, connected: true,
            media: NodeMediaReport(manifestVersion: 1, bytesRemaining: 10, missingCount: 7, overBudgetCount: 0),
            report: report, link: .far, linkStats: NodeLinkStats(roundTrip: 0.04, jitter: 0.005))
        var input = NodeRemoteReadinessInput(
            status: status, masterVersion: "1.0", assigned: NodeAssignment(displays: ["D1": .program]),
            manifestCount: 10, programCount: 4)
        #expect(input.missingProgramMedia == 1)
        #expect(!input.appVersionMatches)
        #expect(input.minRefreshHz == 60)
        #expect(input.lowestVideoHeight == 720)
        #expect(input.keepsAwake == true)
        #expect(input.advisedDelayMs == NodePlayoutAdvisor.defaultDelayMs)
        status.connected = false
        input = NodeRemoteReadinessInput(
            status: status, masterVersion: "1.0", assigned: NodeAssignment(), manifestCount: 0, programCount: 0)
        #expect(!input.connected)
    }

    @Test("Câu chữ: khoá nào cũng có lời riêng, đang chép có dung lượng và thời gian còn lại")
    func text() {
        var copying = Self.good()
        copying.media = NodeMediaReport(
            manifestVersion: 1, bytesRemaining: 350_000_000, missingCount: 2, overBudgetCount: 0)
        copying.copyBitsPerSecond = 20_000_000
        let row = NodeRemoteReadiness.findings(copying).first { $0.check == .media }
        #expect(
            row.map(NodeHostText.readinessDetail)
                == "Còn đang chép 2 tệp · khoảng 3 phút")
        copying.copyBitsPerSecond = nil
        let unknown = NodeRemoteReadiness.findings(copying).first { $0.check == .media }
        #expect(unknown.map(NodeHostText.readinessDetail) == "Còn đang chép 2 tệp · còn 350 MB")
        let odd = NodeReadinessFinding(check: .link, level: .note, detailKey: "loss")
        #expect(NodeHostText.readinessDetail(odd).contains("—"))
    }

    // MARK: - Báo cáo

    @Test("Báo cáo: ba trường mới tuỳ chọn, không có thì không ghi; hỏng chỉ mất trường đó")
    func reportFields() throws {
        let plain = NodeReport(nodeID: F.nodeA, app: F.app)
        let before = try #require(NodeCoding.encodeLine(plain))
        #expect(!before.contains("awake") && !before.contains("holding") && !before.contains("presenting"))
        var full = plain
        full.awake = true
        full.holding = false
        full.presenting = NodePresentingReport(video: 1080, lateFrames: 3, audio: .waiting)
        let line = try #require(NodeCoding.encodeLine(full))
        #expect(line.contains(#""presenting":{"audio":"waiting","lateFrames":3,"video":1080}"#))
        #expect(NodeCoding.decode(NodeReport.self, from: line) == full)
        let odd =
            line.replacingOccurrences(of: #""awake":true"#, with: #""awake":"x""#)
            .replacingOccurrences(of: #""audio":"waiting""#, with: #""audio":7"#)
        let read = try #require(NodeCoding.decode(NodeReport.self, from: odd))
        #expect(read.awake == nil)
        #expect(read.presenting == NodePresentingReport(video: 1080, lateFrames: 3, audio: .off))
        #expect(NodePresentingReport.audio(nil) == .off)
        #expect(NodePresentingReport.audio(NodeProgramAudioReport(state: .noDevice)) == .waiting)
    }

    // MARK: - Cảnh báo

    @Test("Cảnh báo phòng phụ: có số giây, quá 60 giây nhắc Zoom dự phòng; không bật thì như cũ; ân hạn giữ nguyên")
    func warnings() {
        let gate = NodeWarningGate(startedAt: F.t0 - 100)
        let lost = NodeStatus(nodeID: F.nodeA, health: .offline, lastHeard: F.t0 - 20, link: .far)
        let lan = NodeStatus(nodeID: F.nodeB, health: .offline, lastHeard: F.t0 - 20)
        let all: Set<NodeID> = [F.nodeA, F.nodeB]
        #expect(
            gate.warnings(statuses: [lost, lan], assigned: all, now: F.t0) == [.offline(F.nodeA), .offline(F.nodeB)])
        #expect(
            gate.warnings(statuses: [lost, lan], assigned: all, now: F.t0, farRoom: true)
                == [.remoteLost(F.nodeA, seconds: 20), .offline(F.nodeB)])
        #expect(gate.warnings(statuses: [lost], assigned: [], now: F.t0, farRoom: true).isEmpty)
        let fresh = NodeWarningGate(startedAt: F.t0 - 5)
        #expect(fresh.warnings(statuses: [lost], assigned: all, now: F.t0, farRoom: true).isEmpty)

        var report = NodeReport(nodeID: F.nodeA, app: F.app)
        report.holding = true
        let back = NodeStatus(nodeID: F.nodeA, health: .online, connected: true, report: report, link: .far)
        #expect(
            gate.warnings(statuses: [back], assigned: all, now: F.t0, farRoom: true) == [.holdingShown(F.nodeA)])
        #expect(gate.warnings(statuses: [back], assigned: all, now: F.t0).isEmpty)

        func text(_ warning: NodeWarning) -> String {
            NodeHostText.warning(warning, name: "Mẫu", status: nil, now: F.t0)
        }
        #expect(
            text(.remoteLost(F.nodeA, seconds: 12)) == "Phòng phụ Mẫu mất liên lạc 12 giây, đang tự nối lại.")
        #expect(!text(.remoteLost(F.nodeA, seconds: 60)).contains("Zoom"))
        #expect(
            text(.remoteLost(F.nodeA, seconds: 65))
                == "Phòng phụ Mẫu mất liên lạc 1 phút 5 giây, đang tự nối lại. Nhắn người phụ trách chuyển sang Zoom dự phòng."
        )
        // Khoá không đổi theo số giây: người dùng đã ẩn thì không hiện lại mỗi giây.
        #expect(
            NodeHostText.warningKey(.remoteLost(F.nodeA, seconds: 1))
                == NodeHostText.warningKey(.remoteLost(F.nodeA, seconds: 2)))
        #expect(NodeHostText.nodeID(of: .holdingShown(F.nodeB)) == F.nodeB)
    }

    @Test("Máy dự phòng đường xa mất liên lạc: dải riêng của nó thay cảnh báo máy con, các cảnh báo khác giữ nguyên")
    func standbyBannerCovers() {
        let gate = NodeWarningGate(startedAt: F.t0 - 100)
        for link in [NodeLink.lan, .far] {
            let lost = NodeStatus(nodeID: F.nodeA, health: .offline, lastHeard: F.t0 - 20, link: link)
            let shown = gate.warnings(statuses: [lost], assigned: [F.nodeA], now: F.t0, farRoom: true)
            #expect(shown.count == 1 && shown.allSatisfy(\.isCoveredByStandbyBanner), "\(link)")
        }
        #expect(NodeWarning.versionMismatch(F.nodeA).isCoveredByStandbyBanner)
        let kept: [NodeWarning] = [
            .lagging(F.nodeA), .missingMedia(F.nodeA, count: 2), .missingFonts(F.nodeA, ["A"]), .noInputs(F.nodeA, []),
            .noProgramAudio(F.nodeA), .linkWeak(F.nodeA), .holdingShown(F.nodeA),
        ]
        #expect(kept.allSatisfy { !$0.isCoveredByStandbyBanner })
    }
}
