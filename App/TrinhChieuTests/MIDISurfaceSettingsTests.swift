import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

/// TL.13 PR 3: chữ của Cần gạt MIDI, hộp lệnh grandMA2, ô thêm thiết bị grandMA2.
@Suite("Giao diện grandMA2 và cần gạt MIDI")
@MainActor
struct MIDISurfaceSettingsTests {
    @Test("Thước cần: đang giữ, hay chưa bắt kịp thì chỉ chỗ phải kéo qua")
    func gauge() {
        #expect(MIDISurfaceText.gauge(level: 0.8, hand: 0.8, caught: true) == ("Mức 80%", "Cần đang giữ"))
        #expect(MIDISurfaceText.gauge(level: 0.8, hand: 0.22, caught: false) == ("Mức 80%", "Cần 22% · kéo qua 80%"))
        #expect(MIDISurfaceText.gauge(level: nil, hand: nil, caught: true) == ("Mức —", "Cần đang giữ"))
        #expect(MIDISurfaceText.percent(1.4) == 100)
        #expect(MIDISurfaceText.percent(-1) == 0)
    }

    @Test("Cột CC và tên đích")
    func names() {
        let trigger = MIDITrigger(.controlChange, number: 48, device: "APC mini mk2")
        #expect(MIDISurfaceText.control(trigger) == "CC 48 · APC")
        let any = MIDITrigger(.controlChange, number: 7)
        #expect(MIDISurfaceText.control(any) == "CC 7")
        #expect(MIDISurfaceText.target(.lightingGrandMaster, devices: []).0 == "Cần tổng đèn")
        let gone = MIDISurfaceText.target(
            .grandMA2Fader(device: UUID(), executor: .init(page: 1, number: 5)), devices: [])
        #expect(gone == ("grandMA2 · Executor 1.5", "thiết bị đã gỡ"))
    }

    @Test("Hộp lệnh grandMA2 dựng đúng dòng lệnh, ô sai thì không thêm được")
    func ma2Commands() {
        #expect(DeviceCommandSheet.ma2Command(.go, executor: "1.5", value: "", line: "")?.text == "Go Executor 1.5")
        #expect(
            DeviceCommandSheet.ma2Command(.gotoCue, executor: "1.5", value: "3", line: "")?.text
                == "Goto Cue 3 Executor 1.5")
        #expect(
            DeviceCommandSheet.ma2Command(.fader, executor: "1.5", value: "60", line: "")?.text
                == "Executor 1.5 At 60")
        #expect(DeviceCommandSheet.ma2Command(.macro, executor: "", value: "3", line: "")?.text == "Go Macro 3")
        #expect(DeviceCommandSheet.ma2Command(.macro, executor: "", value: "2.5", line: "") == nil)
        #expect(DeviceCommandSheet.ma2Command(.go, executor: "abc", value: "", line: "") == nil)
        #expect(DeviceCommandSheet.ma2Command(.raw, executor: "", value: "", line: "") == nil)
    }

    @Test("Ô thêm grandMA2: cần địa chỉ, cổng, tên người dùng gửi được")
    func ma2Link() {
        #expect(
            ExternalDeviceText.link(
                kind: .grandMA2, host: "192.168.1.50", port: "30000", midiDevice: "", user: "telnet")
                == .grandMA2(host: "192.168.1.50", port: 30000, user: "telnet"))
        #expect(
            ExternalDeviceText.link(kind: .grandMA2, host: "192.168.1.50", port: "30000", midiDevice: "", user: "")
                == nil)
        #expect(
            ExternalDeviceText.link(kind: .grandMA2, host: "192.168.1.50", port: "30000", midiDevice: "", user: "a\"b")
                == nil)
    }
}
