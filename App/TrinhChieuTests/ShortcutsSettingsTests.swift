import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

/// Giai đoạn 5 K3: tab Phím tắt, ô ghi phím, phím gán cho hành động không có phím riêng.
@Suite("Cài đặt > Phím tắt")
@MainActor
struct ShortcutsSettingsTests {
    @Test("Ô ghi phím: Esc trơn huỷ, ⌫ trơn gỡ, còn lại là tổ hợp")
    func recorderOutcome() {
        #expect(KeyRecorder.outcome(keyCode: KeyCode.escape, modifiers: []) == .cancel)
        #expect(KeyRecorder.outcome(keyCode: KeyCode.backspace, modifiers: []) == .remove)
        #expect(
            KeyRecorder.outcome(keyCode: KeyCode.backspace, modifiers: .shift)
                == .chord(KeyChord(KeyCode.backspace, .shift)))
        #expect(KeyRecorder.outcome(keyCode: KeyCode.f9, modifiers: []) == .chord(KeyChord(KeyCode.f9)))
    }

    @Test("Đang ghi phím thì phím Trực tiếp tạm ngưng; dừng ghi thì chạy lại")
    func recordingSuspendsLiveKeys() {
        let recorder = KeyRecorder()
        #expect(!KeyRecorder.isRecording)
        recorder.start(.init(rowID: "x", action: .clearAll, context: .live, replacing: nil)) { _, _ in }
        #expect(KeyRecorder.isRecording)
        recorder.cancel()
        #expect(!KeyRecorder.isRecording)
    }

    @Test("Phím gán cho Thao tác nhanh, Đóng băng chạy qua hành động; phím cũ giữ đường cũ")
    func liveKeyForAction() {
        let macro = UUID()
        #expect(LiveKey(.runMacro(macro)) == .action(.runMacro(macro)))
        #expect(LiveKey(.toggleFreeze) == .action(.toggleFreeze))
        #expect(LiveKey(.clearAll) == .clearAll)
        #expect(LiveKey(.palette("openSettings")) == nil)
        #expect(LiveKey.action(.clearLayer(.slide)).clearsLayer)
        #expect(!LiveKey.action(.toggleFreeze).worksWhileTyping)
        var bindings = KeyBindingDefaults.table
        bindings.append(.key(KeyCode.f9, [], .runMacro(macro)))
        #expect(LiveKeyMap.key(keyCode: KeyCode.f9, modifiers: [], bindings: bindings) == .action(.runMacro(macro)))
    }

    @Test("Lời từ chối nêu tên lệnh menu đang giữ phím")
    func rejectText() {
        let chord = KeyChord(KeyCode.q, .command)
        #expect(ShortcutsSettingsTab.rejectText(.reservedSystem, chord).contains("macOS"))
        #expect(ShortcutsSettingsTab.rejectText(.reservedMenu(title: "Bảng lệnh"), chord).contains("Bảng lệnh"))
    }
}
