import CoreModel
import Foundation
import Testing

@testable import NodeSync

/// Câu chữ và số của mẫu TM.14m (TM.14, TM.15, TM.16 PR 3).
@Suite("TM.14m: tiếng chương trình và máy con đường xa trên giao diện")
struct NodeAudioRemoteTextTests {
    typealias F = NodeFixtures

    private func row(
        link: NodeLink, grade: NodeLinkGrade? = nil, stats: NodeLinkStats? = nil, bits: Double? = nil,
        health: NodeLinkHealth = .online
    ) -> (NodeRow, NodeStatus) {
        let node = PairedNode(
            id: F.nodeA, name: "Phòng phụ", pairedAt: F.t0, lastSeen: F.t0,
            assignment: NodeAssignment(displays: ["D1": .program]), displays: [F.display("D1")], link: link)
        var status = NodeStatus(nodeID: F.nodeA, health: health, lastHeard: F.t0, connected: health != .offline)
        status.link = link
        status.linkGrade = grade
        status.linkStats = stats
        status.sendBitsPerSecond = bits
        status.clock = NodeClockReport(offset: 0, roundTrip: 0.038, uncertainty: 0.019, samples: 8)
        let row = NodeRow(
            node: node, status: status, manifest: nil, masterVersion: "1.0", now: F.t0 + 1,
            timeZone: TimeZone(secondsFromGMT: 0) ?? .current)
        return (row, status)
    }

    @Test("Đường xa tốt: dòng Mạng, Độ trễ phát, tiếng, bảng nhỏ đúng chữ của mẫu")
    func farGood() {
        let stats = NodeLinkStats(roundTrip: 0.038, lossPercent: 0.1)
        var (row, status) = row(link: .far, grade: .good, stats: stats, bits: 9_200_000)
        row.attachRemote(status: status, setting: NodePlayoutSetting(mode: .auto, delayMs: 1000))
        row.attachAudio(
            source: .program, host: .sending(nodes: 2),
            report: NodeProgramAudioReport(state: .playing, bufferMs: 900, underruns: 0))
        #expect(row.isFar && !row.isWeak && row.lamp == .ok && !row.clockLate)
        #expect(row.network?.kind == .ok)
        #expect(row.network?.text == "Khứ hồi 38 ms · mất gói 0,1% · đang gửi 9,2 Mb/s")
        #expect(row.playout == NodeRow.Playout(delayMs: 1000, isAuto: true, note: "hình, tiếng, chữ khớp nhau"))
        #expect(row.audio.note == "Đang phát · đệm 0,9 giây · 0 lần hụt" && !row.audio.isWaiting)
        #expect(NodeHostText.popoverDetail(row) == "Đường xa · tiếng chương trình")
        #expect(NodeHostText.popoverStatus(row) == ("trễ 1,0 giây", .normal))
        #expect(
            NodeHostText.popoverMeta(rows: [row], audio: .sending(nodes: 2))
                == "1 / 1 đang nối · đang gửi tiếng tới 2 máy")
        #expect(NodeHostText.popoverMeta(rows: [row], audio: .noDevice) == "1 / 1 đang nối")
    }

    @Test("Đường xa yếu: đèn vàng chanh, 'Đường yếu', số in đậm, lời tự tăng")
    func farWeak() {
        let stats = NodeLinkStats(roundTrip: 0.096, lossPercent: 1.8)
        var (row, status) = row(link: .far, grade: .weak, stats: stats, bits: 3_400_000)
        row.attachRemote(status: status, setting: NodePlayoutSetting(delayMs: 1600), raisedFrom: 1000)
        #expect(row.lamp == .late && row.seenText == "Đường yếu" && row.seenTone == .late && row.clockLate)
        #expect(row.network?.kind == .warn && row.network?.lead == "Khứ hồi 96 ms · mất gói 1,8%")
        #expect(row.network?.text == "· đang gửi 3,4 Mb/s")
        #expect(row.playout?.note == "tự tăng từ 1,0 vì đường rung")
        // Chỉnh tay thì không nói "tự tăng".
        row.attachRemote(status: status, setting: NodePlayoutSetting(mode: .manual, delayMs: 1600), raisedFrom: 1000)
        #expect(row.playout?.isAuto == false && row.playout?.note == "hình, tiếng, chữ khớp nhau")
    }

    @Test("Chưa đo, mất liên lạc, máy nội bộ: không bịa số")
    func missingNumbers() {
        var (far, farStatus) = row(link: .far)
        far.attachRemote(status: farStatus, setting: nil)
        #expect(far.network?.text == "Chưa đo" && far.playout?.delayMs == NodePlayoutAdvisor.defaultDelayMs)
        var (lost, lostStatus) = row(link: .far, health: .offline)
        lost.attachRemote(status: lostStatus, setting: nil)
        lost.attachAudio(source: .program, host: .off, report: nil)
        #expect(lost.lamp == .lost && lost.network == nil && lost.audio.note == nil)
        var (near, nearStatus) = row(link: .lan)
        near.attachRemote(status: nearStatus, setting: NodePlayoutSetting(delayMs: 1500))
        #expect(!near.isFar && near.network == nil && near.playout == nil && near.clockLate)
    }

    @Test("Dòng Tiếng của máy nội bộ theo lựa chọn, công tắc máy chủ, thiết bị, báo cáo")
    func audioLine() {
        var (row, _) = row(link: .lan)
        let playing = NodeProgramAudioReport(state: .playing, bufferMs: 200, underruns: 3)
        row.attachAudio(source: .program, host: .sending(nodes: 1), report: playing)
        #expect(row.audio.note == "Đang phát · đệm 200 ms")
        #expect(NodeHostText.popoverStatus(row) == ("đệm 200 ms", .normal))
        row.attachAudio(source: .local, host: .off, report: nil)
        #expect(row.audio.note == "Tiếng clip và nhạc nền phát từ tệp đã chép" && !row.audio.isWaiting)
        #expect(NodeHostText.popoverDetail(row).hasSuffix(" · tự phát"))
        row.attachAudio(source: .off, host: .sending(nodes: 1), report: nil)
        #expect(row.audio.note == nil && NodeHostText.popoverDetail(row) == row.rolesText)
        row.attachAudio(source: .program, host: .off, report: playing)
        #expect(row.audio.note == "Máy chủ đang tắt gửi" && row.audio.isWaiting && row.audio.bufferMs == nil)
        row.attachAudio(source: .program, host: .noDevice, report: playing)
        #expect(row.audio.note == "Chờ thiết bị tiếng ở máy chủ" && row.audio.isWaiting)
        row.attachAudio(source: .program, host: .sending(nodes: 1), report: NodeProgramAudioReport(state: .noDevice))
        #expect(row.audio.note == "Máy con không thấy thiết bị phát")
        row.attachAudio(source: .program, host: .sending(nodes: 1), report: nil)
        #expect(row.audio.note == "Đang chờ tiếng")
    }

    @Test("So dòng: phần đường xa, tiếng đổi thì dòng đổi (giao diện vẽ lại)")
    func rowEquality() {
        let (plain, _) = row(link: .lan)
        var changed = plain
        #expect(plain == changed)
        changed.attachAudio(source: .local, host: .off, report: nil)
        #expect(plain != changed)
    }

    @Test("Nút Gửi tiếng, danh sách nguồn, công tắc")
    func toolbarAndSource() {
        #expect(
            NodeHostText.sendAudioHelp(.sending(nodes: 2))
                == "Đang gửi tiếng bàn trộn tới 2 máy con. Bấm để ngừng gửi")
        #expect(NodeHostText.sendAudioHelp(.noDevice) == "Không thấy thiết bị tiếng. Bấm để ngừng gửi")
        #expect(NodeHostText.programAudioSwitchText(.off) == "Đang tắt")
        let pair = ChannelPair(first: 24)
        #expect(
            NodeHostText.programAudioSourceOption(device: "WING", pair: pair, likeZoom: true)
                == "WING · USB 25–26 (như gửi Zoom)")
        #expect(
            NodeHostText.programAudioSourceOption(device: "USB Audio", pair: .firstTwo, likeZoom: false)
                == "USB Audio · kênh 1–2")
        #expect(NodeHostText.programAudioMissing(device: "WING").hasPrefix("WING chưa cắm hoặc đã tắt."))
    }

    @Test("Cửa sổ máy con: tên máy chủ qua VPN, dòng đường xa, tình trạng tiếng")
    func nodeWindow() {
        let input = NodeWindowInput(
            nodeName: "Phòng phụ", phase: .online, hasCredentials: true, masterName: "Hội trường",
            masterHost: "10.8.0.1", appVersion: "1.0", isFar: true)
        #expect(NodeModeText.window(input).subtitle == ["Đang nối với máy chủ ", "Hội trường", " qua VPN · 10.8.0.1"])
        let stats = NodeLinkStats(roundTrip: 0.038, lossPercent: 0.1)
        #expect(
            NodeModeText.farLine(link: .far, stats: stats, playoutMs: 1000)
                == "Đường xa · khứ hồi 38 ms · mất gói 0,1% · trễ phát 1,0 giây")
        #expect(NodeModeText.farLine(link: .far, stats: nil, playoutMs: 0) == "Đường xa · chưa đo")
        #expect(NodeModeText.farLine(link: .lan, stats: stats, playoutMs: 1000) == nil)
        let playing = NodeModeText.audioStatus(
            NodeProgramAudioReport(state: .playing, bufferMs: 900), misses: (count: 0, minutes: 30))
        #expect(playing == ("Đang phát · đệm 0,9 giây · 0 lần hụt trong 30 phút", "Đang phát", true))
        let waiting = NodeModeText.audioStatus(NodeProgramAudioReport(state: .off), misses: (count: 0, minutes: 30))
        #expect(waiting.pill == "Đang chờ" && !waiting.isPlaying)
        #expect(waiting.text.hasPrefix("Máy chủ đang tắt gửi tiếng."))
    }

    @Test("Thanh mức: giữ đỉnh tới lần đọc, tụt dần, số hỏng không vào, đóng thiết bị về 0")
    func meter() {
        let meter = NodeAudioLevelMeter()
        #expect(meter.read() == .silent)
        meter.note(left: 0.5, right: 0.2)
        meter.note(left: 0.1, right: .nan)
        meter.note(left: -1, right: .infinity)
        let first = meter.read()
        #expect(first == NodeAudioLevelMeter.Levels(left: 0.5, right: 0.2))
        let second = meter.read()
        #expect(second.left < first.left && second.left > 0)
        for _ in 0..<40 { _ = meter.read() }
        let quiet = meter.read()
        #expect(quiet == .silent)
        let samples: [Float] = [0.1, -0.9, 0.3]
        let other: [Float] = [0, 0.25, -0.1]
        samples.withUnsafeBufferPointer { left in
            other.withUnsafeBufferPointer { right in
                guard let left = left.baseAddress, let right = right.baseAddress else { return }
                meter.note(left: left, right: right, frames: 3)
            }
        }
        let block = meter.read()
        #expect(block == NodeAudioLevelMeter.Levels(left: 0.9, right: 0.25))
        meter.note(left: 1, right: 1)
        meter.reset()
        let closed = meter.read()
        #expect(closed == .silent)
        #expect(NodeAudioLevelMeter.bar(0) == (0, false) && NodeAudioLevelMeter.bar(1) == (1, true))
        let half = NodeAudioLevelMeter.bar(0.5)
        #expect(half.fraction > 0.8 && half.fraction < 0.9 && !half.isHot)
    }

    @Test("Số lần hụt trong 30 phút: gộp theo phút, quên phần cũ, bộ phát dựng lại không ra số âm")
    func underruns() {
        var history = NodeUnderrunHistory()
        #expect(history.summary(now: 0) == nil)
        history.sample(total: 5, now: 100)
        let start = history.summary(now: 100)
        #expect(start?.count == 0 && start?.minutes == 1)
        history.sample(total: 7, now: 160)
        history.sample(total: 8, now: 170)
        history.sample(total: 1, now: 400)
        let later = history.summary(now: 700)
        #expect(later?.count == 4 && later?.minutes == 10)
        history.sample(total: 1, now: 2_100)
        let old = history.summary(now: 2_100)
        #expect(old?.count == 1 && old?.minutes == 30)
    }

    @Test("Tiếng bíp thử loa: ngắn, đầu cuối êm, số lạ thì không phát")
    func beep() {
        let samples = NodeTestTone.beep(sampleRate: 48_000)
        #expect(samples.count == 28_800)
        #expect(samples.allSatisfy { abs($0) <= Float(NodeTestTone.level) + 0.0001 })
        #expect(abs(samples.first ?? 1) < 0.001 && abs(samples.last ?? 1) < 0.001)
        #expect(NodeTestTone.beep(sampleRate: 0).isEmpty && NodeTestTone.beep(sampleRate: .nan).isEmpty)
    }
}
