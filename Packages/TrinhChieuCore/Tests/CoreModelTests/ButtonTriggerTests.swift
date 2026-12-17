import Foundation
import Testing

@testable import CoreModel

@Suite("Nút MIDI, địa chỉ OSC trong bảng gán (N11.1)")
struct ButtonTriggerTests {
    let wingNote = MIDITrigger(.note, number: 36, channel: 0, device: "Wing")

    @Test("KeyBindingSet khứ hồi với ba loại trigger")
    func roundTrip() throws {
        var set = KeyBindingSet()
        set.assign(.key(KeyCode.f9, [], .next))
        set.assign(ControlBinding(.midi(wingNote), .previous))
        set.assign(ControlBinding(.midi(MIDITrigger(.controlChange, number: 20)), .clearAll))
        set.assign(ControlBinding(.osc("/wing/user/1"), .toggleFreeze))
        let data = try JSONEncoder().encode(set)
        #expect(try JSONDecoder().decode(KeyBindingSet.self, from: data) == set)
    }

    @Test("Bản cũ gặp loại trigger lạ: bỏ riêng mục đó, giữ mục phím")
    func olderVersionKeepsKeys() throws {
        let json = #"""
            {"schemaVersion":1,"added":[
              {"trigger":{"type":"key","chord":{"keyCode":101,"modifiers":[]}},"action":{"type":"next"},"context":"live"},
              {"trigger":{"type":"streamDeck","key":3},"action":{"type":"previous"},"context":"live"},
              {"trigger":{"type":"midi","midi":{"kind":"sysex","number":1}},"action":{"type":"previous"},"context":"live"},
              {"trigger":{"type":"osc","address":"no slash"},"action":{"type":"previous"},"context":"live"}
            ],"removed":[]}
            """#
        let set = try JSONDecoder().decode(KeyBindingSet.self, from: Data(json.utf8))
        #expect(set.added.count == 1)
        #expect(set.added.first?.trigger.chord != nil)
    }

    @Test("Nút gán khớp lần nhấn: kênh và thiết bị để trống là nhận mọi")
    func matching() {
        let any = MIDITrigger(.note, number: 36)
        #expect(any.matches(wingNote))
        #expect(wingNote.matches(MIDITrigger(.note, number: 36, channel: 0, device: "wing")))
        #expect(!wingNote.matches(MIDITrigger(.note, number: 36, channel: 1, device: "Wing")))
        #expect(!wingNote.matches(MIDITrigger(.note, number: 36, channel: 0, device: "nanoKEY")))
        #expect(!wingNote.matches(MIDITrigger(.controlChange, number: 36, channel: 0, device: "Wing")))
        #expect(any.overlaps(wingNote))
        #expect(!wingNote.overlaps(MIDITrigger(.note, number: 36, channel: 2)))
        #expect(MIDITrigger(.note, number: 200, channel: 40).number == 127)
    }

    @Test("Tra hành động theo nút MIDI, địa chỉ OSC; Bảng Sân khấu thắng khi mở")
    func resolver() {
        let bindings =
            KeyBindingDefaults.table + [
                ControlBinding(.midi(MIDITrigger(.note, number: 36)), .next),
                ControlBinding(.midi(MIDITrigger(.note, number: 36)), .stagePage(1), context: .stageBoard),
                ControlBinding(.osc("/qlab/go"), .clearAll),
            ]
        #expect(KeyBindingResolver.action(forMIDI: wingNote, in: bindings) == .next)
        #expect(KeyBindingResolver.action(forMIDI: wingNote, stageBoardOpen: true, in: bindings) == .stagePage(1))
        #expect(KeyBindingResolver.action(forMIDI: MIDITrigger(.note, number: 37, channel: 0), in: bindings) == nil)
        #expect(KeyBindingResolver.action(forOSCAddress: "/QLab/Go/", in: bindings) == .clearAll)
        #expect(KeyBindingResolver.buttons(for: .next, in: bindings).count == 1)
        // Chữ phím trên nút vẫn là phím, không phải nút MIDI.
        #expect(KeyBindingResolver.label(for: .next, in: bindings) == KeyBindingResolver.label(for: .next))
        #expect(KeyBindingResolver.chords(for: .next, in: bindings) == KeyBindingResolver.chords(for: .next))
    }

    @Test("Kiểm trùng nút: một nút một việc, kênh bất kỳ trùng mọi kênh, địa chỉ /trinhchieu bị giữ")
    func conflicts() {
        var editorSet = KeyBindingSet()
        editorSet.assign(ControlBinding(.midi(MIDITrigger(.note, number: 36)), .next))
        let effective = editorSet.effective()
        let candidate = ControlBinding(.midi(wingNote), .previous)
        #expect(KeyBindingConflicts.check(candidate, in: effective) == [.duplicate(with: .next)])
        let other = ControlBinding(.midi(MIDITrigger(.note, number: 37)), .previous)
        #expect(KeyBindingConflicts.check(other, in: effective).isEmpty)
        let reserved = ControlBinding(.osc("/trinhchieu/next"), .clearAll)
        #expect(KeyBindingConflicts.check(reserved, in: effective) == [.reservedOSCAddress])
        #expect(KeyBindingIssue.reservedOSCAddress.blocks)
        // Gán nút cụ thể thay nút "kênh nào cũng nhận" chồng lên: chỉ còn một.
        editorSet.assign(candidate)
        #expect(editorSet.effective().filter { $0.trigger.midi != nil }.count == 1)
    }

    @Test("Địa chỉ OSC: chuẩn hoá, từ chối địa chỉ lạ")
    func oscAddress() {
        #expect(ControlTrigger.normalizedOSCAddress(" /Wing/User/1/ ") == "/wing/user/1")
        #expect(ControlTrigger.normalizedOSCAddress("wing") == nil)
        #expect(ControlTrigger.normalizedOSCAddress("/") == nil)
        #expect(ControlTrigger.normalizedOSCAddress("/a b") == nil)
        #expect(ControlTrigger.normalizedOSCAddress("/a/*") == nil)
        #expect(ControlTrigger.normalizedOSCAddress("/a//b") == nil)
        #expect(ControlTrigger.normalizedOSCAddress("/ä") == nil)
        #expect(ControlTrigger.osc("/x").displayText == "OSC /x")
        #expect(ControlTrigger.midi(wingNote).displayText == "Wing: Nốt 36 · kênh 1")
    }
}
