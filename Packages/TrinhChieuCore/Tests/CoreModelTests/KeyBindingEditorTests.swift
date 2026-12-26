import Foundation
import Testing

@testable import CoreModel

@Suite("Giai đoạn 5 K3: tab Phím tắt, phần không giao diện")
struct KeyBindingEditorTests {
    typealias K = KeyCode

    @Test("Mọi phím mặc định đều có dòng trong danh mục")
    func catalogCoversDefaults() {
        let groups = KeyBindingCatalog.groups(macros: [], bindings: KeyBindingDefaults.table)
        let rows = Set(groups.flatMap(\.rows).map { "\($0.context)|\($0.action)" })
        for binding in KeyBindingDefaults.table {
            #expect(rows.contains("\(binding.context)|\(binding.action)"), "thiếu dòng cho \(binding.action)")
        }
        let ids = groups.flatMap(\.rows).map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test("TM.15: Gửi tiếng chương trình có dòng để gán, phím mặc định ⌃⌘G; mã hoá đi về, remote quyền đầy đủ")
    func programAudio() throws {
        let action = ControlAction.toggleProgramAudio
        let rows = KeyBindingCatalog.groups(macros: [], bindings: KeyBindingDefaults.table).flatMap(\.rows)
        #expect(rows.contains { $0.action == action && $0.title == "Gửi tiếng chương trình: bật / tắt" })
        let binding = ControlBinding.key(K.g, [.control, .command], action)
        #expect(KeyBindingDefaults.table.contains(binding))
        #expect(KeyBindingResolver.label(for: action) == "⌃⌘G")
        #expect(KeyBindingDefaults.table.filter { $0.trigger.chord == binding.trigger.chord }.count == 1)
        let data = try JSONEncoder().encode(action)
        #expect(String(decoding: data, as: UTF8.self) == #"{"type":"toggleProgramAudio"}"#)
        #expect(try JSONDecoder().decode(ControlAction.self, from: data) == action)
        #expect(action.isRemoteSafe && !action.isAdvance && !action.isSafeWhileTyping)
    }

    @Test("Thao tác nhanh có dòng; phím trỏ tới Thao tác nhanh đã xoá thành dòng mờ")
    func macroRows() {
        let kept = UUID()
        let gone = UUID()
        var editor = KeyBindingEditor(nil)
        _ = editor.assign(KeyChord(K.f9), to: .runMacro(gone), context: .live)
        let groups = KeyBindingCatalog.groups(macros: [(kept, "Dâng hiến")], bindings: editor.effective)
        let rows = groups.flatMap(\.rows)
        #expect(rows.contains { $0.action == .runMacro(kept) && $0.title == "Dâng hiến" && !$0.missing })
        #expect(rows.contains { $0.action == .runMacro(gone) && $0.missing })
    }

    @Test("Tìm theo tên không dấu hoặc đúng chữ phím")
    func search() {
        let table = KeyBindingDefaults.table
        let groups = KeyBindingCatalog.groups(macros: [], bindings: table)
        let byName = KeyBindingCatalog.filter(groups, query: "xoa", bindings: table).flatMap(\.rows)
        #expect(byName.contains { $0.action == .clearAll })
        #expect(!byName.contains { $0.action == .next })
        let byKey = KeyBindingCatalog.filter(groups, query: "F3", bindings: table).flatMap(\.rows)
        #expect(byKey.map(\.action) == [.clearLayer(.slide)])
        #expect(KeyBindingCatalog.filter(groups, query: "không có gì", bindings: table).isEmpty)
    }

    @Test("Gán phím đang của việc khác: hỏi chuyển; đồng ý thì việc cũ mất phím")
    func moveChord() {
        var editor = KeyBindingEditor(nil)
        let result = editor.assign(KeyChord(K.f1), to: .clearLayer(.clip), context: .live)
        #expect(result == .confirmMove(from: .clearAll))
        #expect(editor.stored == nil)
        #expect(
            editor.assign(KeyChord(K.f1), to: .clearLayer(.clip), context: .live, confirmed: true)
                == .assigned(notes: []))
        #expect(KeyBindingResolver.action(for: KeyChord(K.f1), in: editor.effective) == .clearLayer(.clip))
        #expect(editor.chords(for: .clearAll, context: .live).isEmpty)
        #expect(editor.isCustomized(.clearLayer(.clip), context: .live))
    }

    @Test("Phím của macOS, của menu: từ chối, không đổi gì")
    func reserved() {
        var editor = KeyBindingEditor(nil)
        #expect(editor.assign(KeyChord(K.q, .command), to: .next, context: .live) == .rejected(.reservedSystem))
        let menuK = KeyChord(KeyCode.characters.first { $0.value == "K" }?.key ?? 0, .command)
        #expect(editor.assign(menuK, to: .next, context: .live) == .rejected(.reservedMenu(title: "Bảng lệnh")))
        #expect(editor.stored == nil)
    }

    @Test("Phím sinh chữ, phím đè Bảng Sân khấu: gán được kèm lời báo")
    func notes() {
        var editor = KeyBindingEditor(nil)
        let macro = UUID()
        let d = KeyCode.characters.first { $0.value == "D" }?.key ?? 0
        #expect(editor.assign(KeyChord(d), to: .runMacro(macro), context: .live) == .assigned(notes: [.typesText]))
        let one = KeyCode.digits[0]
        #expect(
            editor.assign(KeyChord(one), to: .look(4), context: .live)
                == .assigned(notes: [.shadowsStageBoard(.stageLayout(0)), .typesText]))
    }

    @Test("Bấm một phím để đổi: phím cũ của dòng bị thay")
    func replace() {
        var editor = KeyBindingEditor(nil)
        #expect(
            editor.assign(KeyChord(K.f9), to: .clearAll, context: .live, replacing: KeyChord(K.f1))
                == .assigned(notes: []))
        #expect(editor.chords(for: .clearAll, context: .live).map(\.chord) == [KeyChord(K.f9)])
        #expect(KeyBindingResolver.action(for: KeyChord(K.f1), in: editor.effective) == nil)
    }

    @Test("Gỡ phím bấm chuyển trang cuối cùng: hỏi trước")
    func clicker() {
        var editor = KeyBindingEditor(nil)
        #expect(editor.remove(KeyChord(K.pageDown), from: .next, context: .live) == .removed)
        #expect(editor.remove(KeyChord(K.rightArrow), from: .next, context: .live) == .confirmClicker)
        #expect(editor.remove(KeyChord(K.rightArrow), from: .next, context: .live, confirmed: true) == .removed)
        #expect(!editor.chords(for: .next, context: .live).contains { $0.chord == KeyChord(K.rightArrow) })
    }

    @Test("Đổi phím bấm chuyển trang cuối của Trang kế sang phím khác: hỏi trước như khi gỡ (R12)")
    func replacingLastClickerAsks() throws {
        var editor = KeyBindingEditor(nil)
        let clickers = editor.chords(for: .next, context: .live).map(\.chord).filter {
            KeyBindingConflicts.clickerChords.contains($0)
        }
        // Gỡ mọi phím bấm chuyển trang trừ một.
        for chord in clickers.dropFirst() {
            _ = editor.remove(chord, from: .next, context: .live, confirmed: true)
        }
        let last = try #require(clickers.first)
        let replacement = KeyChord(K.u, [.control, .option])
        #expect(editor.assign(replacement, to: .next, context: .live, replacing: last) == .confirmClicker)
        #expect(editor.chords(for: .next, context: .live).contains { $0.chord == last })
        let result = editor.assign(replacement, to: .next, context: .live, replacing: last, clickerConfirmed: true)
        #expect(result == .assigned(notes: []))
        #expect(!editor.chords(for: .next, context: .live).contains { $0.chord == last })
        // Đổi sang phím bấm chuyển trang khác thì không hỏi.
        var other = KeyBindingEditor(nil)
        for chord in clickers.dropFirst() {
            _ = other.remove(chord, from: .next, context: .live, confirmed: true)
        }
        let swap = try #require(KeyBindingConflicts.clickerChords.first { $0 != last })
        #expect(other.assign(swap, to: .next, context: .live, replacing: last) != .confirmClicker)
    }

    @Test("Trả mặc định một dòng, cả bảng rồi hoàn tác")
    func resets() {
        var editor = KeyBindingEditor(nil)
        _ = editor.assign(KeyChord(K.f9), to: .clearAll, context: .live)
        _ = editor.remove(KeyChord(K.f1), from: .clearAll, context: .live)
        editor.reset(.clearAll)
        #expect(editor.stored == nil)
        _ = editor.assign(KeyChord(K.f9), to: .toggleFreeze, context: .live)
        let backup = editor.resetAll()
        #expect(editor.stored == nil)
        editor.restore(backup)
        #expect(KeyBindingResolver.action(for: KeyChord(K.f9), in: editor.effective) == .toggleFreeze)
    }

    @Test("N11.4: gán nút MIDI, địa chỉ OSC cạnh phím; trùng nút thì hỏi chuyển; gỡ nút")
    func buttonsAssign() {
        var editor = KeyBindingEditor(nil)
        let note = ControlTrigger.midi(MIDITrigger(.note, number: 36, channel: 0, device: "Wing"))
        #expect(editor.assign(trigger: note, to: .next, context: .live) == .assigned(notes: []))
        #expect(editor.buttons(for: .next, context: .live) == [note])
        #expect(!editor.chords(for: .next, context: .live).isEmpty)
        // Cùng nút cho việc khác: hỏi chuyển, chưa đổi gì.
        #expect(editor.assign(trigger: note, to: .previous, context: .live) == .confirmMove(from: .next))
        #expect(editor.buttons(for: .previous, context: .live).isEmpty)
        // Nút "kênh nào cũng nhận" chồng lên nút kênh 1.
        let any = ControlTrigger.midi(MIDITrigger(.note, number: 36, device: "Wing"))
        #expect(editor.assign(trigger: any, to: .previous, context: .live) == .confirmMove(from: .next))
        #expect(editor.assign(trigger: note, to: .previous, context: .live, confirmed: true) == .assigned(notes: []))
        #expect(editor.buttons(for: .next, context: .live).isEmpty)
        #expect(editor.buttons(for: .previous, context: .live) == [note])
        // Đổi nút của dòng.
        let cc = ControlTrigger.midi(MIDITrigger(.controlChange, number: 20, channel: 0, device: "nanoPAD"))
        _ = editor.assign(trigger: cc, to: .previous, context: .live, replacing: note)
        #expect(editor.buttons(for: .previous, context: .live) == [cc])
        // OSC: địa chỉ thuộc bảng cố định bị từ chối.
        #expect(
            editor.assign(trigger: .osc("/trinhchieu/next"), to: .clearAll, context: .live)
                == .rejected(.reservedOSCAddress))
        #expect(editor.assign(trigger: .osc("/qlab/go"), to: .clearAll, context: .live) == .assigned(notes: []))
        editor.remove(trigger: cc, from: .previous, context: .live)
        #expect(editor.buttons(for: .previous, context: .live).isEmpty)
        #expect(editor.buttons(for: .clearAll, context: .live) == [.osc("/qlab/go")])
    }
}
