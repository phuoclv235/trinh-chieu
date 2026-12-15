import Foundation
import Testing

@testable import CoreModel

/// Quy tắc bản nháp dùng chung cho trình soạn bài và trình soạn Cảnh đầu ra (TB.2, T1.14).
@Suite("DraftPolicy: khi nào vào bản nháp")
struct DraftPolicyTests {
    @Test(
        "Bảng chân trị",
        arguments: [
            (LiveEditMode.manualApply, false, false, DraftRoute.saveToLibrary),
            (LiveEditMode.manualApply, true, false, DraftRoute.holdAsDraft),
            (LiveEditMode.immediate, true, false, DraftRoute.saveToLibrary),
            (LiveEditMode.immediate, false, false, DraftRoute.saveToLibrary),
            (LiveEditMode.manualApply, false, true, DraftRoute.holdAsDraft),
            (LiveEditMode.immediate, false, true, DraftRoute.holdAsDraft),
        ])
    func route(mode: LiveEditMode, onAir: Bool, draft: Bool, expected: DraftRoute) {
        #expect(DraftPolicy.route(mode: mode, isOnAir: onAir, hasDraft: draft) == expected)
    }

    @Test("Số thay đổi hiện trên dải nháp")
    func displayedCount() {
        #expect(DraftPolicy.displayedChangeCount(steps: 3, differsFromSaved: true) == 3)
        #expect(DraftPolicy.displayedChangeCount(steps: 0, differsFromSaved: true) == 1)
        #expect(DraftPolicy.displayedChangeCount(steps: 2, differsFromSaved: false) == 0)
    }

    @Test("Đầu ra đang dùng một cảnh")
    func targetsShowingLook() {
        let custom = UUID()
        let state = ShowState(looks: [.program: custom, .stage: custom])
        #expect(state.targets(showingLook: custom) == [.program, .stage])
        #expect(state.targets(showingLook: OutputLook.fullScreenID) == [.broadcast])
        let empty = ShowState()
        #expect(empty.targets(showingLook: OutputLook.fullScreenID) == [.program, .broadcast])
        #expect(empty.targets(showingLook: custom).isEmpty)
    }
}

/// Đồng hồ giả: mỗi bước cách nhau đủ xa để không gộp.
@MainActor private final class DraftClock {
    var now = Date(timeIntervalSince1970: 0)
}

@MainActor @Suite("DocumentEditor: đếm thay đổi của bản nháp")
struct DocumentEditorDraftCountTests {
    @Test("Đếm bước kể từ mốc lưu")
    func countSinceDepth() {
        let clock = DraftClock()
        let editor = DocumentEditor(document: 0, now: { clock.now })
        let saved = editor.undoDepth
        for step in 1...3 {
            clock.now = clock.now.addingTimeInterval(5)
            editor.apply({ $0 = step }, actionName: "Đổi")
        }
        #expect(editor.changeCount(sinceDepth: saved) == 3)
        editor.undo()
        #expect(editor.changeCount(sinceDepth: saved) == 2)
        editor.undo()
        editor.undo()
        #expect(editor.changeCount(sinceDepth: 2) == 0)
    }

    @Test("Đặt lại bỏ lịch sử, không gọi onChange")
    func reset() {
        let editor = DocumentEditor(document: "a")
        var calls = 0
        editor.onChange = { _ in calls += 1 }
        editor.apply({ $0 = "b" }, actionName: "Đổi")
        editor.reset(to: "z")
        #expect(editor.document == "z")
        #expect(!editor.canUndo)
        #expect(!editor.canRedo)
        #expect(editor.undoDepth == 0)
        #expect(calls == 1)
    }
}
