import CoreModel
import Foundation
import Testing

@testable import NodeSync

private typealias F = NodeFixtures

@Suite("Câu chữ hình đường xa (TM.17)")
struct NodeFarPictureTextTests {
    private func item(_ id: String, height: Int = 720, far: (height: Int, bitrate: Int, paused: Bool)? = nil)
        -> NodeInputItem
    {
        var item = NodeInputItem(id: InputSourceID(rawValue: id), width: height * 16 / 9, height: height, fps: 30)
        item.far = far.map {
            NodeInputFar(width: $0.height * 16 / 9, height: $0.height, fps: 30, bitrate: $0.bitrate, paused: $0.paused)
        }
        return item
    }

    private func row(isFar: Bool = true, isWeak: Bool = false) -> NodeRow {
        let node = PairedNode(
            id: F.nodeA, name: "Phòng phụ", pairedAt: F.t0, lastSeen: F.t0,
            assignment: NodeAssignment(displays: ["D1": .program]), displays: [F.display("D1")])
        var row = NodeRow(node: node, status: nil, manifest: nil, masterVersion: "1.0", now: F.t0)
        row.lamp = .ok
        row.isFar = isFar
        row.isWeak = isWeak
        return row
    }

    private var good: [NodeHostText.PictureEntry] {
        [
            .init(name: "Camera sân khấu", item: item("a", far: (1080, 6_000_000, false))),
            .init(name: "Zoom", item: item("b", far: (720, 1_500_000, false))),
        ]
    }

    private var lowered: [NodeHostText.PictureEntry] {
        [
            .init(name: "Camera sân khấu", item: item("a", far: (720, 3_000_000, false))),
            .init(name: "Camera toàn cảnh", item: item("b", far: (540, 0, true))),
        ]
    }

    @Test("Ô chọn đúng sáu mục của mẫu")
    func options() {
        #expect(
            NodeFarRateSetting.allCases.map(NodeHostText.pictureOption) == [
                "Tự động (khuyến nghị)", "Tối đa 8 Mb/s", "Tối đa 6 Mb/s", "Tối đa 4 Mb/s", "Tối đa 2,5 Mb/s",
                "Tối đa 1,5 Mb/s",
            ])
        #expect(NodeHostText.pictureLabel("Phòng phụ") == "Tốc độ hình gửi tới Phòng phụ")
    }

    @Test("Dòng Hình gửi đi: từng nguồn, tạm dừng, mất liên lạc, chưa có hồ sơ đường xa, máy nội bộ")
    func note() {
        var row = row()
        let before = row
        row.attachPicture(setting: nil, sources: good)
        #expect(row != before)
        #expect(row.picture?.setting == .automatic)
        #expect(row.picture?.note == "Camera sân khấu 1080p · 6 Mb/s; Zoom 720p · 1,5 Mb/s")
        row.attachPicture(setting: .max4, sources: lowered)
        #expect(row.picture?.setting == .max4)
        #expect(row.picture?.note == "Camera sân khấu 720p · 3 Mb/s; Camera toàn cảnh tạm dừng")
        row.attachPicture(setting: nil, sources: [.init(name: "Camera", item: item("a"))])
        #expect(row.picture?.note == "Camera 720p · 4 Mb/s")
        row.attachPicture(setting: nil, sources: [])
        #expect(row.picture?.note == "Không có camera hay Zoom")
        row.lamp = .lost
        row.attachPicture(setting: nil, sources: good)
        #expect(row.picture?.note == "Tạm ngừng gửi")
        row.isFar = false
        row.attachPicture(setting: nil, sources: good)
        #expect(row.picture == nil)
    }

    @Test("Đường yếu: Nguồn vào ghi hình hạ còn bao nhiêu, bỏ nguồn nào; đường tốt thì như cũ")
    func loweredFact() {
        var weak = row(isWeak: true)
        weak.attachLoweredPicture(sources: lowered, isReduced: true)
        weak.attachInputs(received: ["Camera sân khấu"], held: [])
        #expect(weak.inputs?.kind == .warn)
        #expect(weak.inputs?.lead == "Hình hạ còn 3 Mb/s,")
        #expect(weak.inputs?.text == "đã tạm bỏ Camera toàn cảnh. Chữ và tiếng không đổi")

        var plain = row(isWeak: true)
        plain.attachLoweredPicture(sources: good, isReduced: true)
        #expect(plain.inputs?.lead == "Hình hạ còn 7,5 Mb/s.")
        #expect(plain.inputs?.text == "Chữ và tiếng không đổi")

        for (isWeak, isReduced) in [(false, true), (true, false)] {
            var fine = row(isWeak: isWeak)
            fine.attachLoweredPicture(sources: good, isReduced: isReduced)
            #expect(fine.inputs == nil)
        }
        var lan = row(isFar: false, isWeak: true)
        lan.attachLoweredPicture(sources: lowered, isReduced: true)
        #expect(lan.inputs == nil)
        #expect(NodeHostText.loweredFact([]) == nil)
    }

    @Test("Cảnh báo bộ nén đường xa và khoá thử")
    func warningAndKey() {
        #expect(
            NodeHostText.farEncoderWarning(["Camera chính"]).hasPrefix(
                "Hình đường xa của Camera chính đang dùng bản 720p."))
        #expect(NodeFarRateSetting.testCeiling(4) == 4_000_000)
        #expect(NodeFarRateSetting.testCeiling(2.5) == 2_500_000)
        #expect(NodeFarRateSetting.testCeiling(" 2,5 ") == 2_500_000)
        for raw in [nil, "x", "0", "nan", -1, 101] as [Any?] {
            #expect(NodeFarRateSetting.testCeiling(raw) == nil)
        }
    }

    @Test("Máy con: hình hạ so với mức tốt nhất từng nhận; nối mới, nguồn mất thì quên")
    func tracker() {
        var tracker = NodeFarPictureTracker()
        func note(_ bitrate: Int, paused: Bool = false) -> Bool {
            tracker.update(NodeInputs(items: [item("a", far: (1080, bitrate, paused))]))
            return tracker.isLowered
        }
        #expect(!note(6_000_000))
        #expect(note(2_500_000))
        #expect(!note(6_000_000))
        #expect(!note(8_000_000))
        #expect(note(6_000_000))
        #expect(note(0, paused: true))
        tracker.update(NodeInputs(items: [item("a")]))
        #expect(!tracker.isLowered)
        #expect(!note(1_500_000))
    }

    @Test("Khối máy con: câu Hình tạm hạ độ nét chỉ khi hình bị hạ")
    func statusBlock() {
        var input = NodeStatusBlockInput(isFar: true, phase: .online)
        input.isWeak = true
        #expect(NodeModeText.statusBlock(input)?.detail == "Chữ và tiếng không đổi. Không cần bấm gì.")
        input.isPictureLowered = true
        #expect(
            NodeModeText.statusBlock(input)?.detail
                == "Hình tạm hạ độ nét. Chữ và tiếng không đổi. Không cần bấm gì.")
    }

    @Test("Nguồn tạm dừng lâu mờ 40%, giữ các chỉnh khác")
    func dim() {
        #expect(abs(SourceAdjust.none.dimmedForPause.brightness + 0.4) < 1e-9)
        let dark = SourceAdjust(rotate180: true, brightness: -0.5, contrast: 1.2).dimmedForPause
        #expect(abs(dark.brightness + 0.7) < 1e-9 && dark.rotate180 && dark.contrast == 1.2)
        #expect(abs(SourceAdjust(brightness: 0.3).dimmedForPause.brightness + 0.1) < 1e-9)
    }
}
