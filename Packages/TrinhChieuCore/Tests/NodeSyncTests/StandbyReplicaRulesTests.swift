import CoreModel
import Foundation
import Testing

@testable import NodeSync

private let start = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("Máy dự phòng: luật và câu chữ của chính nó (TM.11 PR 4)")
struct StandbyReplicaRulesTests {
    private let zone = TimeZone(secondsFromGMT: 7 * 3_600) ?? .current

    @Test(
        "Vạch nhịp: nhịp lệch không sinh vạch rỗng, im lặng thì mỗi giây một vạch, ngủ dậy và đồng hồ lùi không phình")
    func beatStrip() {
        var strip = StandbyBeatStrip()
        strip.tick(uptime: 0)
        for second in 1...40 {
            let jitter = second.isMultiple(of: 2) ? 0.3 : -0.3
            strip.beat(stalled: false, uptime: Double(second) + jitter, at: start + Double(second))
            strip.tick(uptime: Double(second) + 0.5)
        }
        #expect(strip.marks.count == StandbyBeatStrip.count)
        #expect(!strip.marks.contains(.missed) && strip.missed == 0)
        #expect(strip.lastBeatAt == start + 40)
        for half in 0..<12 { strip.tick(uptime: 40.8 + Double(half) * 0.5) }
        #expect((4...6).contains(strip.missed))
        strip.tick(uptime: 50_000)
        #expect(strip.missed == StandbyBeatStrip.count && strip.marks.count == StandbyBeatStrip.count)
        strip.tick(uptime: 3)
        strip.beat(stalled: true, uptime: 4, at: start)
        strip.tick(uptime: 4.5)
        #expect(strip.marks.last == .stalled && strip.missed == 0)
    }

    @Test("Thư mục bản sao: thư mục đang chứa thứ khác thì dùng thư mục con, không bao giờ dọn đồ của bạn")
    func folder() {
        let documents = URL(fileURLWithPath: "/Users/a/Documents", isDirectory: true)
        #expect(
            StandbyFolder.root(chosen: documents, isEmpty: false, isLibrary: false).path
                == "/Users/a/Documents/TrinhChieu-DuPhong")
        #expect(StandbyFolder.root(chosen: documents, isEmpty: true, isLibrary: false) == documents)
        #expect(StandbyFolder.root(chosen: documents, isEmpty: false, isLibrary: true) == documents)
    }

    @Test("Dấu nhận quyền: khứ hồi; thiếu phần phụ vẫn đọc; hỏng, đường dẫn lạ, nhiệm kỳ lạ thì bỏ")
    func record() throws {
        let record = StandbyTakeoverRecord(
            marker: TakeoverMarker(term: 7, reason: .automatic, failed: [.saveState]), at: start, masterID: UUID(),
            masterName: "Máy A", library: "/tmp/ban-sao", missingFiles: 3, attempts: 1)
        #expect(StandbyTakeoverRecord.load(try #require(record.encoded())) == record)
        let id = UUID().uuidString
        let bare = #"{"marker":{"term":7},"masterID":"\#(id)","library":"/x","attempts":"hai"}"#
        let read = try #require(StandbyTakeoverRecord.load(Data(bare.utf8)))
        #expect(read.marker.reason == .pressed && read.missingFiles == 0 && read.attempts == 0)
        for bad in [
            "", "{", #"{"marker":{"term":0},"masterID":"\#(id)","library":"/x"}"#,
            #"{"marker":{"term":7},"masterID":"\#(id)","library":"x"}"#, #"{"marker":{"term":7},"library":"/x"}"#,
        ] {
            #expect(StandbyTakeoverRecord.load(Data(bad.utf8)) == nil)
        }
        #expect(StandbyTakeoverRecord.load(nil) == nil)
    }

    @Test("Nhiệm kỳ từng thấy: chỉ của đúng máy chủ, lấy số lớn hơn giữa tệp và dấu quay lại")
    func seenTerm() {
        let master = UUID()
        let data = StandbySeenTerm(masterID: master, term: 5).encoded()
        #expect(StandbySeenTerm.term(from: data, marker: nil, masterID: master) == 5)
        #expect(StandbySeenTerm.term(from: data, marker: nil, masterID: UUID()) == 0)
        #expect(StandbySeenTerm.term(from: data, marker: nil, masterID: nil) == 0)
        #expect(StandbySeenTerm.term(from: Data("hỏng".utf8), marker: nil, masterID: master) == 0)
        let marker = StandbyReturnMarker(term: 6, masterID: master, masterName: nil, address: nil, at: start)
        #expect(StandbySeenTerm.term(from: data, marker: marker, masterID: master) == 6)
        #expect(StandbySeenTerm.term(from: nil, marker: marker, masterID: UUID()) == 0)
    }

    @Test("Tìm máy chính cũ trong danh sách máy con nhận được")
    func masterInRegistry() {
        let own = NodeID(UUID())
        let master = NodeID(UUID())
        let bundle = StandbyRegistry.bundle(
            NodeRegistryArchive(), standby: own, master: master, masterName: "Máy A",
            masterToken: StandbyRegistry.newToken(), now: start)
        #expect(StandbyRegistry.master(in: bundle, masterName: "Máy A") == master)
        #expect(StandbyRegistry.master(in: bundle, masterName: "Máy B") == nil)
        #expect(StandbyRegistry.master(in: bundle, masterName: nil) == nil)
        #expect(StandbyRegistry.master(in: NodeRegistryArchive(), masterName: "Máy A") == nil)
    }

    @Test("Câu chữ cửa sổ và bảng lớn")
    func texts() {
        #expect(
            StandbyText.folderDetail(path: "/Users/a/Du phong", home: "/Users/a", bytes: 21_400_000_000, free: nil)
                == "~/Du phong · 21,4 GB")
        #expect(
            StandbyText.folderDetail(path: "/Users/ab/x", home: "/Users/a", bytes: nil, free: 5_000_000)
                == "/Users/ab/x · còn trống 5 MB")
        #expect(StandbyText.lastBeat(nil, timeZone: zone) == "chưa có nhịp nào")
        #expect(StandbyText.lastBeat(start, timeZone: zone).hasPrefix("nhịp cuối "))
        #expect(
            StandbyText.alertBeat(.stalled, seconds: .nan, lastBeat: start, now: start, timeZone: zone)
                .hasPrefix("đứng từ "))
        let facts = StandbyText.alertFacts(
            .lost, missing: [.audio(device: "Wing"), .zoom(bridgeInstalled: true)], deviceSteps: 2)
        #expect(facts.map(\.title) == ["Hội chúng đang thấy", "Khi bạn nhận điều khiển", "Chưa có ngay"])
        #expect(facts[1].detail.hasSuffix("Gửi 2 lệnh thiết bị"))
        #expect(facts[2].detail == "Tiếng Wing, Zoom")
        #expect(StandbyText.alertFacts(.stalled, missing: [], deviceSteps: 0)[2].detail == "Không thiếu gì")
        let cells = StandbyText.windowCells(
            StandbyReplicaFacts(name: "B", isConnected: true, hasAPIKeys: true, hasZoomBridge: false, version: "1"),
            timeZone: zone)
        #expect(cells.map(\.label) == ["Thư viện", "Trạng thái", "Cài đặt", "Phiên bản"])
        #expect(StandbyText.syncProblem(.network) == nil && StandbyText.syncProblem(.disk) != nil)
        #expect(StandbyText.bridgeState(installed: true, signedIn: false) == "Chưa sẵn sàng")
    }
}
