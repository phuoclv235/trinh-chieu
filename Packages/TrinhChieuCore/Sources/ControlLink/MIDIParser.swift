import CoreModel
import Foundation

/// Một tin MIDI kênh đã tách khỏi luồng byte hay gói UMP. Chỉ giữ loại có thể thành một lần nhấn; nốt bật lực 0 đã
/// đổi thành nốt tắt.
public enum MIDIEvent: Sendable, Hashable {
    case noteOn(channel: UInt8, note: UInt8, velocity: UInt8)
    case noteOff(channel: UInt8, note: UInt8)
    case controlChange(channel: UInt8, controller: UInt8, value: UInt8)
    case programChange(channel: UInt8, program: UInt8)
}

/// Tách tin MIDI 1.0 (N11.1). Thuần, không ném lỗi: byte lạ, SysEx, đồng hồ, tin cụt đều bị bỏ.
public enum MIDIParser {
    /// Số byte dữ liệu của tin kênh theo nửa cao của byte trạng thái.
    static func dataLength(status: UInt8) -> Int {
        switch status & 0xF0 {
        case 0xC0, 0xD0: return 1
        default: return 2
        }
    }

    /// Luồng byte MIDI 1.0 (cổng cũ, tệp ghi). `runningStatus` giữ trạng thái chạy tiếp giữa các lần gọi; tin hệ
    /// thống chung (`F0` đến `F7`) xoá nó, tin thời gian thực (`F8` đến `FF`) xen giữa không ảnh hưởng.
    public static func events(fromBytes bytes: [UInt8], runningStatus: inout UInt8?) -> [MIDIEvent] {
        var events: [MIDIEvent] = []
        var index = 0
        var inSysEx = false
        while index < bytes.count {
            let byte = bytes[index]
            if byte >= 0xF8 {  // thời gian thực: một byte, xen được giữa mọi tin
                index += 1
                continue
            }
            if inSysEx {
                if byte == 0xF7 {
                    inSysEx = false
                    index += 1
                    continue
                }
                if byte & 0x80 == 0 {
                    index += 1
                    continue
                }
                inSysEx = false  // byte trạng thái mới kết thúc SysEx cụt
            }
            if byte >= 0xF0 {
                runningStatus = nil
                switch byte {
                case 0xF0:
                    inSysEx = true
                    index += 1
                case 0xF1, 0xF3: index += 2
                case 0xF2: index += 3
                default: index += 1
                }
                continue
            }
            var status: UInt8
            if byte & 0x80 != 0 {
                status = byte
                runningStatus = byte
                index += 1
            } else if let running = runningStatus {
                status = running
            } else {
                index += 1  // dữ liệu không có trạng thái: bỏ
                continue
            }
            let length = dataLength(status: status)
            // Gom byte dữ liệu, bỏ qua byte thời gian thực xen giữa.
            var data: [UInt8] = []
            var cursor = index
            var interrupted = false
            while data.count < length, cursor < bytes.count {
                let next = bytes[cursor]
                if next >= 0xF8 {
                    cursor += 1
                    continue
                }
                if next & 0x80 != 0 {
                    interrupted = true  // byte trạng thái chen giữa: bỏ tin dở, đọc lại từ đó
                    break
                }
                data.append(next)
                cursor += 1
            }
            index = cursor
            if interrupted { continue }
            guard data.count == length else { break }  // cụt ở cuối gói
            if let event = event(status: status, data1: data[0], data2: length == 2 ? data[1] : 0) {
                events.append(event)
            }
        }
        return events
    }

    static func event(status: UInt8, data1: UInt8, data2: UInt8) -> MIDIEvent? {
        let channel = status & 0x0F
        switch status & 0xF0 {
        case 0x90 where data2 > 0: return .noteOn(channel: channel, note: data1, velocity: data2)
        case 0x80, 0x90: return .noteOff(channel: channel, note: data1)
        case 0xB0: return .controlChange(channel: channel, controller: data1, value: data2)
        case 0xC0: return .programChange(channel: channel, program: data1)
        default: return nil
        }
    }

    /// Số từ 32 bit của một gói UMP theo loại tin (bốn bit cao của từ đầu).
    static func wordCount(messageType: UInt32) -> Int {
        switch messageType {
        case 0x0, 0x1, 0x2, 0x6, 0x7: return 1
        case 0x3, 0x4, 0x8, 0x9, 0xA: return 2
        case 0xB, 0xC: return 3
        default: return 4
        }
    }

    /// Gói UMP của CoreMIDI (`MIDIEventList`): loại 2 (MIDI 1.0 kênh) và loại 4 (MIDI 2.0 kênh, đổi về 7 bit). Gói
    /// cụt ở cuối bị bỏ.
    public static func events(fromUMP words: [UInt32]) -> [MIDIEvent] {
        var events: [MIDIEvent] = []
        var index = 0
        while index < words.count {
            let first = words[index]
            let type = first >> 28
            let count = wordCount(messageType: type)
            guard index + count <= words.count else { break }
            let status = UInt8((first >> 16) & 0xFF)
            let byte2 = UInt8((first >> 8) & 0xFF)
            let byte3 = UInt8(first & 0xFF)
            switch type {
            case 0x2 where status >= 0x80 && status < 0xF0:
                if let event = event(status: status, data1: byte2 & 0x7F, data2: byte3 & 0x7F) {
                    events.append(event)
                }
            case 0x4 where status >= 0x80 && status < 0xF0:
                let second = words[index + 1]
                let channel = status & 0x0F
                switch status & 0xF0 {
                case 0x90:
                    let velocity = UInt8(second >> 25)  // 16 bit cao về 7 bit
                    // MIDI 2.0: lực 0 vẫn là nốt bật; coi như lực nhỏ nhất để không mất lần nhấn.
                    events.append(.noteOn(channel: channel, note: byte2 & 0x7F, velocity: max(velocity, 1)))
                case 0x80:
                    events.append(.noteOff(channel: channel, note: byte2 & 0x7F))
                case 0xB0:
                    events.append(
                        .controlChange(channel: channel, controller: byte2 & 0x7F, value: UInt8(second >> 25)))
                case 0xC0:
                    events.append(.programChange(channel: channel, program: UInt8((second >> 24) & 0x7F)))
                default:
                    break
                }
            default:
                break
            }
            index += count
        }
        return events
    }
}

/// Đổi tin MIDI thành lần nhấn (N11.1). Nốt bật có lực, CC đi từ dưới 64 lên từ 64 trở lên (nhớ giá trị cuối theo
/// thiết bị, kênh, số để cần gạt kéo qua 64 chỉ tính một lần), đổi chương trình. Kèm trần tốc độ mỗi thiết bị.
public struct MIDIPressDetector: Sendable {
    /// Lần nhấn tối đa mỗi giây từ một thiết bị; vượt thì bỏ (chống lũ khi cần gạt rung, thiết bị dội).
    public static let maxPressesPerSecond = 30
    /// Số thiết bị nhớ giá trị CC tối đa; vượt thì quên hết (không bao giờ phình bộ nhớ).
    static let maxTrackedDevices = 32

    struct ControllerKey: Hashable {
        let device: String
        let channel: UInt8
        let controller: UInt8
    }

    private var lastValue: [ControllerKey: UInt8] = [:]
    private var recentPresses: [String: [Double]] = [:]

    public init() {}

    /// Lần nhấn của `event` từ thiết bị `device` lúc `time` (giây, đồng hồ đơn điệu), hoặc `nil`.
    public mutating func press(for event: MIDIEvent, device: String, at time: Double) -> MIDITrigger? {
        let trigger: MIDITrigger?
        switch event {
        case .noteOn(let channel, let note, _):
            trigger = MIDITrigger(.note, number: note, channel: channel, device: device)
        case .noteOff:
            trigger = nil
        case .controlChange(let channel, let controller, let value):
            let key = ControllerKey(device: device, channel: channel, controller: controller)
            let previous = lastValue[key] ?? 0
            remember(key, value)
            trigger =
                previous < 64 && value >= 64
                ? MIDITrigger(.controlChange, number: controller, channel: channel, device: device) : nil
        case .programChange(let channel, let program):
            trigger = MIDITrigger(.programChange, number: program, channel: channel, device: device)
        }
        guard let trigger else { return nil }
        return admit(device: device, at: time) ? trigger : nil
    }

    /// Quên trạng thái của một thiết bị (rút ra): cắm lại thì cần gạt đang ở trên 64 không tự tính là một lần nhấn.
    public mutating func forget(device: String) {
        lastValue = lastValue.filter { $0.key.device != device }
        recentPresses[device] = nil
    }

    private mutating func remember(_ key: ControllerKey, _ value: UInt8) {
        if lastValue[key] == nil, Set(lastValue.keys.map(\.device)).count >= Self.maxTrackedDevices,
            !lastValue.keys.contains(where: { $0.device == key.device })
        {
            lastValue.removeAll()
        }
        lastValue[key] = value
    }

    private mutating func admit(device: String, at time: Double) -> Bool {
        var list = (recentPresses[device] ?? []).filter { time - $0 < 1 && time >= $0 }
        guard list.count < Self.maxPressesPerSecond else {
            recentPresses[device] = list
            return false
        }
        list.append(time)
        if recentPresses[device] == nil, recentPresses.count >= Self.maxTrackedDevices {
            recentPresses.removeAll()
        }
        recentPresses[device] = list
        return true
    }
}
