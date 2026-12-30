import AppKit
import CoreModel
import Foundation
import LibraryStore
import Testing

@testable import TrinhChieu

@Suite("Chọn nhiều thẻ ở khung Media (2026-12-30)")
@MainActor
struct MediaSelectionTests {
    private let order: [MediaID] = ["a", "b", "c", "d", "e"]

    @Test("⇧ bấm chọn dãy theo thứ tự đang hiện, hai chiều; không gốc thì chỉ thẻ đó")
    func range() {
        #expect(MediaSelectionRules.range(from: "b", to: "d", in: order) == ["b", "c", "d"])
        #expect(MediaSelectionRules.range(from: "d", to: "b", in: order) == ["b", "c", "d"])
        #expect(MediaSelectionRules.range(from: nil, to: "c", in: order) == ["c"])
        #expect(MediaSelectionRules.range(from: "zz", to: "c", in: order) == ["c"])
        #expect(MediaSelectionRules.range(from: "a", to: "zz", in: order).isEmpty)
    }

    @Test("Bấm thẻ đánh dấu, bấm lại bỏ; thẻ khoá không chọn được; dãy và chọn hết bỏ thẻ khoá")
    func toggleExtendSelectAll() {
        let picks = MediaSelection()
        picks.toggle("b", locked: false)
        #expect(picks.isActive && picks.ids == ["b"])
        picks.toggle("c", locked: true)
        #expect(picks.ids == ["b"])
        picks.extend(to: "e", order: order, locked: ["d"])
        #expect(picks.ids == ["b", "c", "e"])
        picks.toggle("b", locked: false)
        #expect(picks.ids == ["c", "e"])
        picks.selectAll(order, locked: ["a"])
        #expect(picks.ids == ["b", "c", "d", "e"])
        #expect(picks.ordered(["e", "a", "b"]) == ["e", "b"])
        picks.keep(only: ["b", "c"], locked: ["c"])
        #expect(picks.ids == ["b"])
        picks.end()
        #expect(!picks.isActive && picks.ids.isEmpty)
    }

    @Test("Phím của chế độ chọn: Esc, ⌫, ⌦, ⌘A; phím khác và tổ hợp khác bỏ qua")
    func keys() {
        #expect(MediaSelectionKeys.key(keyCode: 53, modifiers: []) == .leave)
        #expect(MediaSelectionKeys.key(keyCode: 51, modifiers: []) == .delete)
        #expect(MediaSelectionKeys.key(keyCode: 117, modifiers: []) == .delete)
        #expect(MediaSelectionKeys.key(keyCode: 0, modifiers: .command) == .selectAll)
        #expect(MediaSelectionKeys.key(keyCode: 0, modifiers: []) == nil)
        #expect(MediaSelectionKeys.key(keyCode: 51, modifiers: .command) == nil)
        #expect(MediaSelectionKeys.key(keyCode: 49, modifiers: []) == nil)
    }

    @Test("Hộp xoá nhiều: tối đa 6 tên, đếm phần còn lại, báo số tệp đang dùng; thông báo một và nhiều tệp")
    func deleteText() {
        let names = (1...8).map { "Tệp \($0)" }
        let text = MediaDeleteText.message(names: names, usedCount: 2)
        #expect(text.contains("Tệp 6"))
        #expect(!text.contains("Tệp 7"))
        #expect(text.contains("2"))
        #expect(MediaDeleteText.message(names: ["A"], usedCount: 0).contains("A"))
        #expect(MediaDeleteText.deleted(count: 1, name: "Phim.mp4").contains("Phim.mp4"))
        #expect(MediaDeleteText.deleted(count: 3, name: "Phim.mp4").contains("3"))
    }
}

/// Câu báo tìm lại tệp thiếu (Phuoc 2026-12-30).
@Suite("Khung Media: tìm lại tệp thiếu")
struct MediaRelinkTextTests {
    @Test("Thấy một phần, còn thiếu, đã dừng")
    func reportParts() {
        let report = MediaRelinkReport(
            relinked: [MediaID("aaaaaaaaaaaa"): URL(fileURLWithPath: "/tmp/a.png")],
            notFound: [MediaID("bbbbbbbbbbbb")], scannedFiles: 40, stopped: true)
        let text = MediaRelinkText.report(report, cancelled: false)
        #expect(text.contains("1"))
        #expect(text.contains("40"))
    }

    @Test("Không thấy gì: câu riêng, không báo dừng")
    func reportNone() {
        let text = MediaRelinkText.report(MediaRelinkReport(notFound: [MediaID("bbbbbbbbbbbb")]), cancelled: false)
        #expect(!text.contains("40"))
        #expect(!text.isEmpty)
    }
}
