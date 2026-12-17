import CoreModel
import Testing

@testable import TrinhChieu

@Suite("Khi phát hết: câu chữ, dòng báo trước (T1.19 PR 3)")
@MainActor
struct EndActionViewsTests {
    @Test("Bốn chế độ có biểu tượng, câu báo trước; Phát tiếp ghi tên đích hoặc báo mất")
    func texts() {
        let cue = EndAction.cue(MediaID("abc"))
        for action in [EndAction.loop, .hold, .clear, cue] {
            #expect(!EndActionText.icon(action).isEmpty)
            #expect(!EndActionText.detail(action).isEmpty)
        }
        #expect(EndActionText.then(.hold, cueName: nil) == "rồi giữ khung cuối")
        #expect(EndActionText.then(cue, cueName: "Nền chào mừng") == "rồi → Nền chào mừng")
        #expect(EndActionText.then(cue, cueName: nil) == "rồi → media đã mất")
        #expect(EndActionText.sameMode(cue, .cue(MediaID("khac"))))
        #expect(!EndActionText.sameMode(.loop, .hold))
        #expect(EndActionText.choices(current: cue).last == cue)
    }

    @Test("Ô chọn Phát tiếp tìm không dấu")
    func fold() {
        #expect(CuePickerSheet.fold("Nền Chào Mừng Đỏ") == "nen chao mung do")
    }
}
