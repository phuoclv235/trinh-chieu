import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.18 PR 2: thử phòng phụ, tiếng bíp, khoá thử Trang chờ")
struct NodeFarRoomProbeTests {
    private typealias F = NodeFixtures
    private typealias Block = NodeProgramAudioCaptureRing.Block

    private func run(
        nodes: Set<NodeID>, online: (Int) -> Set<NodeID>, audio: (Int) -> NodeProgramAudioHostStatus
    ) -> (tones: [Int], result: [NodeID: NodeFarRoomProbe.Result]?) {
        var probe = NodeFarRoomProbe(nodes: nodes, now: F.t0)
        var tones: [Int] = []
        for second in 0...40 {
            switch probe.observe(online: online(second), audio: audio(second), now: F.t0 + Double(second)) {
            case .wait: break
            case .tone: tones.append(second)
            case .finished(let result):
                #expect(second == 30)
                return (tones, result)
            }
        }
        return (tones, nil)
    }

    @Test("30 giây, bíp đúng một lần sau 3 giây; mọi thứ ổn thì kết quả sạch")
    func clean() {
        let both: Set<NodeID> = [F.nodeA, F.nodeB]
        let outcome = run(nodes: both, online: { _ in both }, audio: { _ in .sending(nodes: 2) })
        #expect(outcome.tones == [3])
        #expect(outcome.result == [F.nodeA: .init(), F.nodeB: .init()])
    }

    @Test("Mất liên lạc giữa chừng chỉ tính cho đúng máy, kể cả khi đã nối lại")
    func lostContact() {
        let both: Set<NodeID> = [F.nodeA, F.nodeB]
        let outcome = run(
            nodes: both, online: { $0 == 12 ? [F.nodeB] : both }, audio: { _ in .sending(nodes: 2) })
        #expect(outcome.result?[F.nodeA]?.lostContact == true)
        #expect(outcome.result?[F.nodeB]?.lostContact == false)
    }

    @Test("Nguồn im: thiết bị vừa mở báo đang gửi rồi im vẫn là im; có tiếng ở giữa thì không")
    func silence() {
        let one: Set<NodeID> = [F.nodeA]
        let silent = run(
            nodes: one, online: { _ in one }, audio: { $0 <= 10 ? .sending(nodes: 1) : .noSignal(nodes: 1) })
        #expect(silent.result?[F.nodeA]?.hostSilent == true)
        let heard = run(
            nodes: one, online: { _ in one },
            audio: { (15...18).contains($0) ? .sending(nodes: 1) : .noSignal(nodes: 1) })
        #expect(heard.result?[F.nodeA]?.hostSilent == false)
        let off = run(nodes: one, online: { _ in one }, audio: { _ in .off })
        #expect(off.result?[F.nodeA]?.hostSilent == false)
    }

    @Test("Đồng hồ máy bị chỉnh lùi: kết thúc, không thử mãi")
    func clockGoesBack() {
        var probe = NodeFarRoomProbe(nodes: [F.nodeA], now: F.t0)
        let step = probe.observe(online: [F.nodeA], audio: .off, now: F.t0 - 60)
        #expect(step == .finished([F.nodeA: .init()]))
    }

    @Test("Bíp 1 kHz dài 2 giây, vào ra êm, liền mạch qua các khối, không vượt thang")
    func tone() {
        var tone = NodeTestTone()
        var samples: [Float] = []
        var alive = true
        while alive, samples.count < 200_000 {
            var block = Block(
                left: [Float](repeating: 0, count: 480), right: [Float](repeating: 0, count: 480), hostTicks: 0)
            alive = tone.mix(into: &block, sampleRate: 48_000)
            #expect(block.left == block.right)
            samples += block.left
        }
        #expect(abs(samples.count - 96_000) <= 480)
        #expect(samples.first == 0)
        #expect(abs((samples.map { abs($0) }.max() ?? 0) - 0.1) < 0.001)
        let crossings = zip(samples, samples.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count
        #expect(abs(crossings - 2_000) <= 2)
        let step = zip(samples, samples.dropFirst()).map { abs($1 - $0) }.max() ?? 1
        #expect(step < 0.0135)
        var after = Block(left: [0.5], right: [0.5], hostTicks: 0)
        let more = tone.mix(into: &after, sampleRate: 48_000)
        #expect(!more)
        #expect(after.left == [0.5])
    }

    @Test("Bíp trộn lên nguồn to không vượt thang; tần số hỏng, hai kênh lệch số mẫu không sập")
    func toneEdges() {
        var tone = NodeTestTone()
        var loud = Block(
            left: [Float](repeating: 1, count: 4_800), right: [Float](repeating: -1, count: 4_000), hostTicks: 0)
        let playing = tone.mix(into: &loud, sampleRate: 48_000)
        #expect(playing)
        #expect((loud.left + loud.right).allSatisfy { abs($0) <= 1 })
        for rate in [0, -1, Double.nan, .infinity] {
            var other = NodeTestTone()
            let mixed = other.mix(into: &loud, sampleRate: rate)
            #expect(!mixed)
        }
    }

    @Test("Kiểm tra trước buổi nhóm: bỏ dòng Đạt, giữ thứ tự, mức theo loại")
    func preflight() {
        let offline = NodeRemoteReadiness.preflight(
            name: "Mẫu", findings: [NodeReadinessFinding(check: .connection, level: .error, detailKey: "offline")])
        #expect(offline.map(\.severity) == [.blocking])
        let rows = NodeRemoteReadiness.preflight(
            name: "Mẫu",
            findings: [
                NodeReadinessFinding(check: .connection, level: .ok, detailKey: "ok"),
                NodeReadinessFinding(check: .media, level: .error, detailKey: "missing", values: ["2"]),
                NodeReadinessFinding(check: .programAudio, level: .note, detailKey: "switchOff"),
            ])
        #expect(rows.map(\.title) == ["Media hôm nay", "Tiếng chương trình"])
        #expect(rows.map(\.severity) == [.shouldFix, .info])
        #expect(rows.map(\.order) == [1, 2])
    }

    @Test("Khoá thử Trang chờ: theo mã hay tên tệp; nhạc, tên lạ, rỗng là ảnh cấp sẵn; không khoá nào là nil")
    func testValue() {
        func asset(_ id: MediaID, _ kind: MediaKind, _ name: String) -> MediaAssetInfo {
            MediaAssetInfo(id: id, kind: kind, originalName: name, fileExtension: "x", importedAt: F.t0)
        }
        let library = [
            asset("bbbb", .image, "cho.png"), asset("aaaa", .image, "cho.png"), asset("cccc", .video, "lap.mp4"),
            asset("dddd", .audio, "nhac.m4a"),
        ]
        #expect(NodeHoldingPage.testValue("cccc", seconds: nil, library: library) == NodeHoldingPage(mediaID: "cccc"))
        #expect(NodeHoldingPage.testValue(" cho.png ", seconds: 15, library: library)?.mediaID == "aaaa")
        #expect(NodeHoldingPage.testValue("cho.png", seconds: 15, library: library)?.afterSeconds == 15)
        #expect(NodeHoldingPage.testValue("cho.png", seconds: 0, library: library)?.isActive == false)
        for text in ["nhac.m4a", "dddd", "khong-co", "", nil] {
            #expect(NodeHoldingPage.testValue(text, seconds: 30, library: library) == .builtIn)
        }
        #expect(NodeHoldingPage.testValue("", seconds: nil, library: library) == nil)
    }
}
