import CoreModel
import Foundation
import Testing

@testable import NodeSync

private let start = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("Máy dự phòng nhìn từ máy chính (TM.11 PR 3)")
struct StandbyMainMachineTests {
    private let zone = TimeZone(secondsFromGMT: 7 * 3_600) ?? .current

    @Test("ack thêm bốn trường tuỳ chọn: vắng thì không ghi, hỏng thì bỏ riêng, chữ lạ bị cắt")
    func ackExtras() throws {
        let plain = try #require(NodeCoding.encodeLine(StandbyAck(term: 7, seq: 42, ready: true)))
        #expect(plain == #"{"library":{"bytesLeft":0,"have":0,"need":0},"ready":true,"seq":42,"term":7}"#)
        let full = StandbyAck(
            term: 7, seq: 42, ready: true, hasAPIKeys: true, hasZoomBridge: false, isStateUnreadable: true,
            version: "0.9.17")
        let line = try #require(NodeCoding.encodeLine(full))
        #expect(line.contains(#""app":"0.9.17""#) && line.contains(#""zoomBridge":false"#))
        #expect(NodeCoding.decode(StandbyAck.self, from: line) == full)
        let odd = try #require(
            NodeCoding.decode(
                StandbyAck.self,
                from: #"{"term":7,"apiKeys":"có","zoomBridge":3,"stateUnreadable":[],"app":"\u0007 "}"#))
        #expect(odd.hasAPIKeys == nil && odd.hasZoomBridge == nil && odd.isStateUnreadable == nil)
        #expect(odd.version == nil && !odd.ready)
        let long = StandbyAck(term: 1, seq: 0, ready: false, version: String(repeating: "9", count: 500))
        #expect(long.version?.count == StandbyAck.maxVersionLength)
    }

    @Test("Độ trễ: gửi rồi báo giữ, chưa báo thì tăng dần, nối lại không tính lúc vắng mặt, im lặng không phình")
    func lag() {
        var lag = StandbyStateLag()
        #expect(lag.value(now: start) == nil)
        lag.sent(seq: 10, at: start)
        lag.acknowledged(StandbyAckMark(seq: 9, at: start))
        #expect(lag.value(now: start + 5) == nil)
        lag.acknowledged(StandbyAckMark(seq: 10, at: start + 0.3))
        #expect(lag.value(now: start + 60).map { abs($0 - 0.3) < 1e-6 } == true && lag.heldAt == start)
        lag.sent(seq: 11, at: start + 60)
        lag.sent(seq: 11, at: start + 61)
        #expect(lag.value(now: start + 64) == 4)
        lag.connected(at: start + 100)
        #expect(lag.value(now: start + 100) == nil)
        lag.acknowledged(StandbyAckMark(seq: 11, at: start + 100.5))
        #expect(lag.value(now: start + 200) == 0.5)
        for index in 12..<1_000 {
            lag.sent(seq: UInt64(index), at: start + Double(index))
        }
        lag.acknowledged(StandbyAckMark(seq: 999, at: start + 1_000))
        #expect(lag.value(now: start + 1_000) == 1)
        lag.reset()
        #expect(lag.value(now: start) == nil && lag.heldAt == nil)
    }

    @Test("Số bắt đầu theo giờ: mở lại máy chính vẫn lớn hơn số cũ, giờ lạ không sập")
    func sequence() {
        #expect(StandbySequence.start(now: start + 1) > StandbySequence.start(now: start) + 900)
        #expect(StandbySequence.start(now: Date(timeIntervalSince1970: .nan)) == 1)
        #expect(StandbySequence.start(now: Date(timeIntervalSince1970: -5)) == 1)
    }

    @Test(
        "Danh sách gửi máy dự phòng: bỏ chính nó, thêm máy chính, nạp vào NodeRegistry được, không đổi vì lần cuối thấy"
    )
    func registry() async {
        func entry(_ value: UInt8, _ name: String) -> NodeRegistryArchive.Node {
            NodeRegistryArchive.Node(
                node: PairedNode(id: NodeID(UUID()), name: name, pairedAt: start, lastSeen: start),
                token: NodeRegistry.base64URL(Array(repeating: value, count: 32)))
        }
        let standby = entry(1, "Dự phòng")
        let lobby = entry(2, "Sảnh")
        let archive = NodeRegistryArchive(nodes: [standby, lobby])
        let me = NodeID(UUID())
        let token = StandbyRegistry.newToken()
        #expect(NodeRegistry.isWellFormedToken(token) && token != StandbyRegistry.newToken())
        let bundle = StandbyRegistry.bundle(
            archive, standby: standby.id, master: me, masterName: "Máy chính", masterToken: token, now: start)
        #expect(bundle.nodes.map(\.id) == [lobby.id, me])
        let registry = NodeRegistry(masterID: UUID(), masterName: "Máy dự phòng")
        #expect(await registry.load(bundle) == 0)
        #expect(await registry.authenticate(token: token) == me)
        #expect(await registry.authenticate(token: standby.token) == nil)
        let later = StandbyRegistry.bundle(
            archive, standby: standby.id, master: me, masterName: "Máy chính", masterToken: token, now: start + 60)
        #expect(StandbyRegistry.isSame(bundle, later) && bundle != later)
        let bad = StandbyRegistry.bundle(
            archive, standby: standby.id, master: me, masterName: "Máy chính", masterToken: "ngắn", now: start)
        #expect(bad.nodes.map(\.id) == [lobby.id] && !StandbyRegistry.isSame(bundle, bad))
        // Vai các màn của máy chính đi kèm mục của nó; đổi vai là đổi danh sách.
        let screens = NodeAssignment(displays: ["LED": .program])
        let withScreens = StandbyRegistry.bundle(
            archive, standby: standby.id, master: me, masterName: "Máy chính", masterToken: token, assignment: screens,
            now: start)
        #expect(withScreens.nodes.last?.node.assignment == screens && !StandbyRegistry.isSame(bundle, withScreens))
    }

    @Test("Hub nhớ lúc máy dự phòng báo giữ một ảnh chụp lần đầu; đổi máy thì quên")
    func ackMark() async {
        let hub = NodeHub(masterID: UUID(), masterName: "Máy chính", epoch: UUID(), term: 1)
        let node = NodeID(UUID())
        await hub.register(nodeID: node, assignment: NodeAssignment())
        await hub.setStandby(node)
        _ = await hub.record(standbyAck: StandbyAck(term: 1, seq: 4, ready: false), now: start)
        _ = await hub.record(standbyAck: StandbyAck(term: 1, seq: 4, ready: true), now: start + 9)
        #expect(await hub.currentStandbyAckMark == StandbyAckMark(seq: 4, at: start))
        await hub.setStandby(nil)
        #expect(await hub.currentStandbyAckMark == nil)
    }

    @Test("Chuyển quyền: máy con đặt Về đen nhận lời giữ hình thay cho bye; thoát thường vẫn nhận bye")
    func shutdownKeepsPicture() async {
        for keeps in [true, false] {
            let hub = NodeHub(masterID: UUID(), masterName: "Máy chính", epoch: UUID())
            let node = NodeID(UUID())
            await hub.register(nodeID: node, assignment: NodeAssignment())
            await hub.setOptions(NodeOptions(audioSource: .off, onMasterExit: .black))
            guard
                let subscription = await hub.subscribe(
                    nodeID: node, assignment: NodeAssignment(), lastEventID: nil, resumeEpoch: nil, now: start)
            else {
                Issue.record("Không mở được luồng")
                return
            }
            _ = await hub.takePending(subscription)
            await hub.shutdown(keepsPicture: keeps)
            var last: [String] = []
            for await message in await hub.messages(subscription) {
                last.append(message.event + (message.data.contains(#""hold""#) ? " hold" : ""))
            }
            #expect(last == [keeps ? NodeEventName.config + " hold" : NodeEventName.bye])
        }
    }

    @Test("Dữ kiện từ tình trạng máy con: chưa có ack (máy con thường) là chưa báo thư viện, không nói đã nhận cài đặt")
    func facts() {
        var lag = StandbyStateLag()
        lag.sent(seq: 1, at: start)
        let quiet = StandbyReplicaFacts(
            name: "A", status: nil, ack: nil, lag: lag, hasSentSettings: true, masterVersion: "1", lastRehearsal: nil,
            now: start)
        #expect(!quiet.isConnected && !quiet.hasSettings && quiet.library == nil)
        #expect(StandbyText.cardAlert(quiet)?.lead == "Chưa sẵn sàng: chưa nối.")
        lag.acknowledged(StandbyAckMark(seq: 1, at: start + 0.2))
        var ready = StandbyReplicaFacts(
            name: "A", status: nil,
            ack: StandbyAck(term: 1, seq: 1, library: .init(have: 3, need: 3), ready: true, version: "1"), lag: lag,
            hasSentSettings: true, masterVersion: "1", lastRehearsal: start, now: start)
        ready.isConnected = true
        #expect(StandbyReadiness(ready) == .ready && ready.hasSettings)
        #expect(StandbyText.popoverStatus(ready) == "Sẵn sàng · trễ 0,2 giây")
        #expect(StandbyText.handoverFootnote(ready, timeZone: zone).hasPrefix("Diễn tập chuyển máy lần cuối: 15/01."))
        #expect(StandbyText.cardAlert(ready) == nil)
        ready.version = "0.9"
        #expect(StandbyText.popoverStatus(ready) == "Khác phiên bản")
        for text in [
            StandbyText.handoverRecording, StandbyText.handoverNoStandby.title, StandbyText.handoverNoStandby.detail,
            StandbyText.handoverRefused, StandbyText.postpone, StandbyText.preflightChecked,
        ] {
            #expect(!text.isEmpty && !text.contains("\u{2014}"))
        }
        #expect(StandbyText.cardAlert(ready)?.text.hasPrefix("Máy dự phòng 0.9, máy chính 1. ") == true)
        #expect(StandbyText.handoverFootnote(ready, timeZone: zone).hasPrefix("Cập nhật máy dự phòng"))
    }

    @Test("Điểm cần xem của Kiểm tra: loại, mức và hai câu ngăn bằng U+001F")
    func preflight() {
        let facts = StandbyReplicaFacts(
            name: "A", isConnected: true, library: .init(have: 1, need: 3, bytesLeft: 2_000), stateLag: 0,
            hasSettings: true, hasAPIKeys: false, version: "1", masterVersion: "1")
        let found = StandbyText.preflightFindings(facts, now: start, timeZone: zone)
        #expect(found.map(\.kind) == [.standbyMissingFiles, .standbyNoAPIKey, .standbyRehearsalDue])
        #expect(found.map(\.severity) == [.shouldFix, .info, .info])
        #expect(found[0].subject.split(separator: "\u{1F}").count == 2)
        #expect(found[0].subject.hasPrefix("Máy dự phòng thiếu 2 tệp"))
    }

    @Test("Tóm tắt lệnh thiết bị, lựa chọn Tự nhận sau")
    func small() {
        #expect(
            StandbyText.deviceCommandSummary(count: 3, devices: ["Bộ chuyển HDMI", "WING", "WING"])
                == "3 lệnh · Bộ chuyển HDMI, WING")
        #expect(StandbyText.deviceCommandSummary(count: 0, devices: []) == "Chưa có lệnh nào")
        #expect(StandbyText.autoTakeoverOption(nil) == "Tắt" && StandbyText.autoTakeoverOption(5) == "5 giây")
    }
}
