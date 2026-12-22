import CoreModel
import Foundation
import Testing

@testable import ControlLink

@Suite("TL.13: cần gạt MIDI và đèn nút")
struct MIDIFaderFeedbackTests {
    @Test("Bắt kịp mềm: cần dưới mức không đổi gì, tới gần hay đi qua mức thì bắt")
    func pickup() {
        var pickup = MIDIFaderPickup()
        #expect(pickup.receive(value: 10, current: 0.8) == nil)
        #expect(pickup.receive(value: 60, current: 0.8) == nil)
        #expect(!pickup.isCaught)
        #expect(pickup.receive(value: 100, current: 0.8) != nil)
        #expect(pickup.isCaught)
        #expect(pickup.receive(value: 0, current: 0.8) == 0)
        #expect(pickup.receive(value: 127, current: 0) == 1)
    }

    @Test("Bắt kịp mềm: đi ngang qua mức giữa hai tin cũng bắt; mức đổi từ ngoài thì phải bắt lại")
    func pickupCrossAndExternal() {
        var pickup = MIDIFaderPickup()
        #expect(pickup.receive(value: 20, current: 0.5) == nil)
        #expect(pickup.receive(value: 120, current: 0.5) != nil)
        pickup.externalChange()
        #expect(pickup.receive(value: 120, current: 0.1) == nil)
        #expect(pickup.receive(value: 14, current: 0.1) != nil)
        pickup.reset()
        #expect(pickup.receive(value: 64, current: 0.9) == nil)
        #expect(pickup.receive(value: 112, current: .nan) == nil)
    }

    @Test("Cần gạt: luôn là CC, đọc khoan dung, bỏ trùng CC, trùng nút gán")
    func faderBindings() throws {
        let master = MIDIFaderBinding(
            trigger: MIDITrigger(.note, number: 48), target: .lightingGrandMaster)
        #expect(master.trigger.kind == .controlChange)
        let device = UUID()
        let exec = MIDIFaderBinding(
            trigger: MIDITrigger(.controlChange, number: 49),
            target: .grandMA2Fader(device: device, executor: .init(page: 1, number: 2)))
        let clash = MIDIFaderBinding(trigger: MIDITrigger(.controlChange, number: 48), target: .lightingGrandMaster)
        var data = try JSONEncoder().encode([master, exec, clash])
        #expect(MIDIFaderBinding.decodeList(data) == [master, exec])
        let bad = #"[{"id":"\#(UUID())","trigger":{"kind":"controlChange","number":1},"target":{"type":"x"}}]"#
        data = Data(bad.utf8)
        #expect(MIDIFaderBinding.decodeList(data).isEmpty)
        let outOfRange =
            #"[{"id":"\#(UUID())","trigger":{"kind":"controlChange","number":1},"#
            + #""target":{"type":"grandMA2Fader","device":"\#(device)","number":0}}]"#
        #expect(MIDIFaderBinding.decodeList(Data(outOfRange.utf8)).isEmpty)

        let buttons = [
            ControlBinding(.midi(MIDITrigger(.controlChange, number: 48)), .next),
            ControlBinding(.midi(MIDITrigger(.note, number: 48)), .previous),
        ]
        #expect(master.conflicts(with: buttons).map(\.action) == [.next])
        #expect(matches(master))
    }

    private func matches(_ binding: MIDIFaderBinding) -> Bool {
        binding.matches(MIDITrigger(.controlChange, number: 48, channel: 3, device: "APC mini mk2"))
    }

    @Test("Trạng thái nút Cảnh đèn: chạy, có sẵn, tắt khi mảng Đèn tắt hay ngoài danh sách")
    func lightSceneState() {
        let a = UUID()
        let b = UUID()
        #expect(MIDIPadState.lightScene(index: 0, sceneIDs: [a, b], lit: [a], enabled: true) == .active)
        #expect(MIDIPadState.lightScene(index: 1, sceneIDs: [a, b], lit: [a], enabled: true) == .available)
        #expect(MIDIPadState.lightScene(index: 2, sceneIDs: [a, b], lit: [a], enabled: true) == .off)
        #expect(MIDIPadState.lightScene(index: 0, sceneIDs: [a, b], lit: [a], enabled: false) == .off)
    }

    @Test("Đèn nút: lần đầu gửi đủ, lần sau chỉ phần đổi, nút gỡ gán thì tắt; bảng màu APC")
    func planner() {
        let bindings = [
            ControlBinding(.midi(MIDITrigger(.note, number: 0, channel: 0)), .lightScene(0)),
            ControlBinding(.midi(MIDITrigger(.note, number: 1)), .lightScene(1)),
            ControlBinding(.midi(MIDITrigger(.controlChange, number: 48)), .next),
            ControlBinding(.midi(MIDITrigger(.note, number: 2, device: "Bàn khác")), .lightScene(2)),
        ]
        let pads = MIDIPadFeedbackPlanner.pads(of: bindings, device: "APC mini mk2")
        #expect(pads.map(\.0.note) == [0, 1])
        let p0 = MIDIPadFeedbackPlanner.Pad(note: 0, channel: 0)
        let p1 = MIDIPadFeedbackPlanner.Pad(note: 1, channel: 0)
        let first = MIDIPadFeedbackPlanner.plan(
            states: [p0: .active, p1: .available], previous: nil, profile: .apcMiniMK2)
        #expect(
            first == [
                MIDIOutMessage(.note, channel: 6, number: 0, value: 21), .init(.note, channel: 6, number: 1, value: 3),
            ])
        let second = MIDIPadFeedbackPlanner.plan(
            states: [p0: .available, p1: .available], previous: [p0: .active, p1: .available], profile: .apcMiniMK2)
        #expect(second == [MIDIOutMessage(.note, channel: 6, number: 0, value: 3)])
        let removed = MIDIPadFeedbackPlanner.plan(
            states: [p0: .available], previous: [p0: .available, p1: .active], profile: .generic)
        #expect(removed == [MIDIOutMessage(.note, channel: 0, number: 1, value: 0)])
        #expect(MIDIPadProfile.generic.message(for: .active, note: 5, channel: 2).bytes == [0x92, 5, 127])
    }

    @Test("Cài đặt đèn nút: mặc định tắt, đọc khoan dung")
    func settings() throws {
        #expect(!MIDIPadFeedbackSettings().isEnabled)
        let decoded = try JSONDecoder().decode(
            MIDIPadFeedbackSettings.self, from: Data(#"{"isEnabled":true,"profile":"lạ","device":"  "}"#.utf8))
        #expect(decoded == MIDIPadFeedbackSettings(isEnabled: true, profile: .apcMiniMK2, device: nil))
    }
}
