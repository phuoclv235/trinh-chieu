import AppKit
import Testing

@testable import TrinhChieu

/// G6: khung nhận phím ở màn Trực tiếp (T1.17 mục 3 điểm 9, T1.23 phím đổi ngăn).
@Suite("Khung nhận phím: Tab, B C O A, mũi tên trong khung Media")
@MainActor
struct LivePaneKeyTests {
    @Test("Tab luôn đổi khung; phím chữ chỉ khi khung Media nhận phím; có phím bổ trợ thì đi tiếp")
    func mapping() {
        #expect(LivePaneKey.key(keyCode: 48, modifiers: [], mediaHasKeys: false) == .switchPane)
        #expect(LivePaneKey.key(keyCode: 11, modifiers: [], mediaHasKeys: false) == nil)
        #expect(LivePaneKey.key(keyCode: 11, modifiers: [], mediaHasKeys: true) == .role(.background))
        #expect(LivePaneKey.key(keyCode: 8, modifiers: [], mediaHasKeys: true) == .role(.clip))
        #expect(LivePaneKey.key(keyCode: 31, modifiers: [], mediaHasKeys: true) == .role(.overlay))
        #expect(LivePaneKey.key(keyCode: 0, modifiers: [], mediaHasKeys: true) == .role(.audio))
        #expect(LivePaneKey.key(keyCode: 125, modifiers: [], mediaHasKeys: true) == .move(dx: 0, dy: 1))
        #expect(LivePaneKey.key(keyCode: 124, modifiers: [], mediaHasKeys: false) == nil)
        #expect(LivePaneKey.key(keyCode: 36, modifiers: [], mediaHasKeys: true) == .activate)
        #expect(LivePaneKey.key(keyCode: 53, modifiers: [], mediaHasKeys: true) == .leave)
        // T1.28: ⌥↩ là Xem thử ô đang chọn, chỉ khi khung Media nhận phím.
        #expect(LivePaneKey.key(keyCode: 36, modifiers: .option, mediaHasKeys: true) == .preview)
        #expect(LivePaneKey.key(keyCode: 36, modifiers: .option, mediaHasKeys: false) == nil)
        #expect(LivePaneKey.key(keyCode: 11, modifiers: .option, mediaHasKeys: true) == nil)
        // Space vẫn là sang trang dù khung Media nhận phím.
        #expect(LivePaneKey.key(keyCode: 49, modifiers: [], mediaHasKeys: true) == nil)
        #expect(LivePaneKey.key(keyCode: 11, modifiers: .command, mediaHasKeys: true) == nil)
        #expect(LivePaneKey.key(keyCode: 48, modifiers: .shift, mediaHasKeys: true) == nil)
        // Cờ fn của phím mũi tên không làm mất phím.
        #expect(LivePaneKey.key(keyCode: 123, modifiers: .function, mediaHasKeys: true) == .move(dx: -1, dy: 0))
    }

    @Test("Dời ô chọn trong lưới: chưa chọn thì ô đầu, không quấn vòng, dòng cuối thiếu ô thì về ô cuối")
    func selection() {
        #expect(MediaKeySelection.moved(from: nil, count: 7, columns: 3, dx: 1, dy: 0) == 0)
        #expect(MediaKeySelection.moved(from: 0, count: 7, columns: 3, dx: -1, dy: 0) == 0)
        #expect(MediaKeySelection.moved(from: 2, count: 7, columns: 3, dx: 1, dy: 0) == 3)
        #expect(MediaKeySelection.moved(from: 1, count: 7, columns: 3, dx: 0, dy: 1) == 4)
        #expect(MediaKeySelection.moved(from: 5, count: 7, columns: 3, dx: 0, dy: 1) == 6)
        #expect(MediaKeySelection.moved(from: 4, count: 7, columns: 3, dx: 0, dy: -1) == 1)
        #expect(MediaKeySelection.moved(from: 1, count: 7, columns: 3, dx: 0, dy: -1) == 1)
        #expect(MediaKeySelection.moved(from: 9, count: 7, columns: 3, dx: 1, dy: 0) == 0)
        #expect(MediaKeySelection.moved(from: 0, count: 0, columns: 3, dx: 1, dy: 0) == nil)
        #expect(MediaKeySelection.moved(from: 2, count: 4, columns: 0, dx: 0, dy: 1) == 3)
        // G29: hàng cuối bấm ↓ thì đứng yên.
        #expect(MediaKeySelection.moved(from: 6, count: 7, columns: 3, dx: 0, dy: 1) == 6)
        #expect(MediaKeySelection.moved(from: 3, count: 6, columns: 3, dx: 0, dy: 1) == 3)
        #expect(MediaKeySelection.moved(from: 4, count: 7, columns: 3, dx: 0, dy: 1) == 6)
        #expect(MediaKeySelection.columns(width: 600, cardWidth: 180) == 3)
        #expect(MediaKeySelection.columns(width: 100, cardWidth: 180) == 1)
        #expect(MediaKeySelection.columns(width: 0, cardWidth: 180) == 1)
    }
}
