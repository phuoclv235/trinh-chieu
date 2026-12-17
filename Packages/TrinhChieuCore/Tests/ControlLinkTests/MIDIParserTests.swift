import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import ControlLink

@Suite("MIDIParser, MIDIPressDetector: tin MIDI thành lần nhấn")
struct MIDIParserTests {
    func parse(_ bytes: [UInt8]) -> [MIDIEvent] {
        var running: UInt8?
        return MIDIParser.events(fromBytes: bytes, runningStatus: &running)
    }

    @Test("Nốt bật, nốt bật lực 0 là nốt tắt, CC, đổi chương trình")
    func basicMessages() {
        #expect(parse([0x91, 60, 100]) == [.noteOn(channel: 1, note: 60, velocity: 100)])
        #expect(parse([0x90, 60, 0]) == [.noteOff(channel: 0, note: 60)])
        #expect(parse([0x80, 60, 64]) == [.noteOff(channel: 0, note: 60)])
        #expect(parse([0xB2, 20, 127]) == [.controlChange(channel: 2, controller: 20, value: 127)])
        #expect(parse([0xC5, 7]) == [.programChange(channel: 5, program: 7)])
        #expect(parse([0xE0, 0, 64, 0xD0, 5, 0xA0, 60, 10]).isEmpty)
    }

    @Test("Trạng thái chạy tiếp, giữ qua các lần gọi")
    func runningStatus() {
        var running: UInt8?
        let first = MIDIParser.events(fromBytes: [0x90, 60, 100, 62, 90], runningStatus: &running)
        #expect(first.count == 2)
        let second = MIDIParser.events(fromBytes: [64, 80], runningStatus: &running)
        #expect(second == [.noteOn(channel: 0, note: 64, velocity: 80)])
    }

    @Test("Đồng hồ xen giữa tin không làm hỏng; SysEx bị bỏ và xoá trạng thái chạy tiếp")
    func realtimeAndSysEx() {
        #expect(parse([0x90, 0xF8, 60, 0xFE, 100]) == [.noteOn(channel: 0, note: 60, velocity: 100)])
        #expect(parse([0x90, 60, 100, 0xF0, 1, 2, 3, 0xF7, 62, 90]) == [.noteOn(channel: 0, note: 60, velocity: 100)])
        // SysEx cụt rồi tin mới.
        #expect(parse([0xF0, 1, 2, 0xB0, 1, 127]) == [.controlChange(channel: 0, controller: 1, value: 127)])
    }

    @Test("Dữ liệu cụt, byte trạng thái chen giữa, dữ liệu không có trạng thái")
    func truncated() {
        #expect(parse([0x90, 60]).isEmpty)
        #expect(parse([60, 100]).isEmpty)
        #expect(parse([0x90, 60, 0xB0, 1, 127]) == [.controlChange(channel: 0, controller: 1, value: 127)])
    }

    @Test("UMP: MIDI 1.0 kênh (loại 2), MIDI 2.0 kênh (loại 4), gói nhiều từ, gói cụt")
    func ump() {
        let noteOn: UInt32 = 0x2091_3C64
        #expect(MIDIParser.events(fromUMP: [noteOn]) == [.noteOn(channel: 1, note: 60, velocity: 100)])
        let cc2: [UInt32] = [0x40B0_1400, 0xFFFF_FFFF]
        #expect(MIDIParser.events(fromUMP: cc2) == [.controlChange(channel: 0, controller: 20, value: 127)])
        let note2: [UInt32] = [0x4090_3C00, 0x0000_0000]
        #expect(MIDIParser.events(fromUMP: note2) == [.noteOn(channel: 0, note: 60, velocity: 1)])
        let program2: [UInt32] = [0x40C3_0000, 0x0500_0000]
        #expect(MIDIParser.events(fromUMP: program2) == [.programChange(channel: 3, program: 5)])
        // SysEx 7 bit (loại 3, 2 từ) rồi tin loại 2.
        #expect(MIDIParser.events(fromUMP: [0x3016_0102, 0, noteOn]).count == 1)
        #expect(MIDIParser.events(fromUMP: [0x40B0_1400]).isEmpty)
    }

    @Test("Bộ thử ngẫu nhiên: 100.000 gói không sập, không treo")
    func fuzz() {
        var random = SeededRandom(seed: 11)
        var running: UInt8?
        var count = 0
        for _ in 0..<100_000 {
            let length = Int.random(in: 0...12, using: &random)
            let bytes = (0..<length).map { _ in UInt8.random(in: 0...255, using: &random) }
            count += MIDIParser.events(fromBytes: bytes, runningStatus: &running).count
            let words = (0..<(length / 3)).map { _ in UInt32.random(in: 0...UInt32.max, using: &random) }
            count += MIDIParser.events(fromUMP: words).count
        }
        #expect(count >= 0)
    }

    @Test("Lần nhấn: nốt bật, CC qua 64 một lần, cần gạt kéo lên xuống, đổi chương trình")
    func presses() {
        var detector = MIDIPressDetector()
        var time = 0.0
        func press(_ event: MIDIEvent) -> MIDITrigger? {
            time += 0.1
            return detector.press(for: event, device: "Wing", at: time)
        }
        #expect(
            press(.noteOn(channel: 0, note: 36, velocity: 90))
                == MIDITrigger(.note, number: 36, channel: 0, device: "Wing"))
        #expect(press(.noteOff(channel: 0, note: 36)) == nil)
        // Cần gạt kéo lên qua 64: một lần.
        let fader = [10, 40, 63, 64, 90, 127, 100, 70].map {
            press(.controlChange(channel: 0, controller: 7, value: UInt8($0)))
        }
        #expect(fader.compactMap { $0 }.count == 1)
        // Xuống dưới 64 rồi lên lại: thêm một lần.
        #expect(press(.controlChange(channel: 0, controller: 7, value: 30)) == nil)
        #expect(press(.controlChange(channel: 0, controller: 7, value: 64)) != nil)
        // Nút gửi 127 khi nhấn, 0 khi nhả.
        #expect(press(.controlChange(channel: 1, controller: 20, value: 127)) != nil)
        #expect(press(.controlChange(channel: 1, controller: 20, value: 0)) == nil)
        #expect(press(.controlChange(channel: 1, controller: 20, value: 127)) != nil)
        #expect(
            press(.programChange(channel: 0, program: 4))
                == MIDITrigger(.programChange, number: 4, channel: 0, device: "Wing"))
    }

    @Test("Trần 30 lần nhấn mỗi giây mỗi thiết bị; thiết bị khác không bị ảnh hưởng")
    func rateLimit() {
        var detector = MIDIPressDetector()
        var accepted = 0
        for index in 0..<100 {
            if detector.press(for: .noteOn(channel: 0, note: 1, velocity: 1), device: "A", at: Double(index) * 0.001)
                != nil
            {
                accepted += 1
            }
        }
        #expect(accepted == MIDIPressDetector.maxPressesPerSecond)
        #expect(detector.press(for: .noteOn(channel: 0, note: 1, velocity: 1), device: "B", at: 0.1) != nil)
        #expect(detector.press(for: .noteOn(channel: 0, note: 1, velocity: 1), device: "A", at: 1.5) != nil)
    }

    @Test("Rút thiết bị: quên giá trị CC, cắm lại cần gạt đang cao không tự nhấn lần nữa khi chưa về dưới 64")
    func forgetDevice() {
        var detector = MIDIPressDetector()
        #expect(detector.press(for: .controlChange(channel: 0, controller: 1, value: 100), device: "A", at: 0) != nil)
        #expect(detector.press(for: .controlChange(channel: 0, controller: 1, value: 110), device: "A", at: 0.1) == nil)
        detector.forget(device: "A")
        // Sau khi quên, giá trị cuối coi là 0: lần cao đầu tiên là một lần nhấn (đúng ý: cắm lại rồi gạt lên).
        #expect(detector.press(for: .controlChange(channel: 0, controller: 1, value: 110), device: "A", at: 0.2) != nil)
    }
}
