import CoreModel
import Foundation

/// Lời đáp của camera VISCA (TV.4 mục 2). Hệ thống **không chờ "xong"**: PTZOptics báo xong khi tới vị trí, OBSBOT báo
/// ngay; chỉ "đã nhận" trong hạn 2 giây để biết camera còn sống.
public enum VISCAReply: Sendable, Hashable {
    /// `z0 4y FF`: đã nhận, ở ổ `y`.
    case ack(socket: UInt8)
    /// `z0 5y FF`: đã làm xong.
    case completion(socket: UInt8)
    /// `z0 6y ee FF`: lỗi `ee` (02 sai cú pháp, 03 đầy bộ đệm, 04 đã huỷ, 05 không có ổ, 41 không làm được lúc này).
    case error(code: UInt8)
    /// Lời đáp lệnh điều khiển kiểu Sony (đặt lại số thứ tự đã nhận).
    case controlAck
    /// Lời đáp điều khiển kiểu Sony báo sai số thứ tự (`0F 01`): gửi lệnh đặt lại rồi gửi lại một lần.
    case sequenceError
    /// Lời đáp điều khiển kiểu Sony báo khung tin hỏng (`0F 02`).
    case messageError
    case unknown
}

/// Số thứ tự của khung có đầu 8 byte, tăng theo từng thiết bị (TV.4 mục 5).
public struct VISCASequence: Sendable, Hashable {
    public private(set) var value: UInt32

    public init(start: UInt32 = 0) { value = start }

    /// Số cho khung kế tiếp.
    public mutating func next() -> UInt32 {
        value = value &+ 1
        return value
    }

    /// Sau lệnh đặt lại (camera về 0, khung kế là 1).
    public mutating func reset() { value = 0 }
}

/// Bộ mã VISCA qua mạng (TV.4): dựng lệnh, đóng khung, đọc lời đáp. Thuần, không ném lỗi: khung cụt, thiếu `FF`, độ dài
/// sai đều thành ``VISCAReply/unknown`` hoặc bị bỏ.
public enum VISCACodec {
    /// Địa chỉ camera 1 (qua mạng luôn là 1).
    public static let address: UInt8 = 0x81
    /// Lời đáp dài nhất đọc từ camera trước khi bỏ (lời đáp chuẩn tối đa 16 byte).
    public static let maxReplyLength = 64

    /// Các lệnh VISCA thô (kết thúc `FF`) của một lệnh; ``VISCACommand/stop`` là hai lệnh (dừng quay ngẩng, dừng phóng).
    public static func payloads(_ command: VISCACommand) -> [[UInt8]] {
        switch command.validated {
        case .recallPreset(let number):
            return [[address, 0x01, 0x04, 0x3F, 0x02, UInt8(number), 0xFF]]
        case .savePreset(let number):
            return [[address, 0x01, 0x04, 0x3F, 0x01, UInt8(number), 0xFF]]
        case .home:
            return [[address, 0x01, 0x06, 0x04, 0xFF]]
        case .move(let pan, let tilt):
            return [panTilt(pan: pan, tilt: tilt)]
        case .zoom(let speed):
            return [zoom(speed)]
        case .stop:
            return [panTilt(pan: 0, tilt: 0), zoom(0)]
        }
    }

    static func panTilt(pan: Int, tilt: Int) -> [UInt8] {
        // Trục dừng vẫn phải có byte tốc độ hợp lệ: dùng 1.
        let panSpeed = UInt8(pan == 0 ? 1 : abs(pan))
        let tiltSpeed = UInt8(tilt == 0 ? 1 : abs(tilt))
        let panDirection: UInt8 = pan < 0 ? 0x01 : pan > 0 ? 0x02 : 0x03
        let tiltDirection: UInt8 = tilt > 0 ? 0x01 : tilt < 0 ? 0x02 : 0x03
        return [address, 0x01, 0x06, 0x01, panSpeed, tiltSpeed, panDirection, tiltDirection, 0xFF]
    }

    static func zoom(_ speed: Int) -> [UInt8] {
        let value: UInt8
        if speed > 0 {
            value = 0x20 | UInt8(speed - 1)
        } else if speed < 0 {
            value = 0x30 | UInt8(-speed - 1)
        } else {
            value = 0x00
        }
        return [address, 0x01, 0x04, 0x07, value, 0xFF]
    }

    /// Đóng khung một lệnh thô. Kiểu Sony: `01 00` (lệnh VISCA), độ dài 2 byte, số thứ tự 4 byte, rồi lệnh.
    public static func frame(_ payload: [UInt8], framing: VISCAFraming, sequence: UInt32) -> [UInt8] {
        switch framing {
        case .raw:
            return payload
        case .sonyHeader:
            return header(type: (0x01, 0x00), length: payload.count, sequence: sequence) + payload
        }
    }

    /// Khung đặt lại số thứ tự kiểu Sony (`02 00`, nội dung `01`). Khung thô không có lệnh này: trả `nil`.
    public static func resetSequence(framing: VISCAFraming) -> [UInt8]? {
        guard framing == .sonyHeader else { return nil }
        return header(type: (0x02, 0x00), length: 1, sequence: 0) + [0x01]
    }

    /// Đóng khung mọi lệnh thô của `command`, mỗi lệnh lấy một số thứ tự mới.
    public static func encode(_ command: VISCACommand, framing: VISCAFraming, sequence: inout VISCASequence)
        -> [[UInt8]]
    {
        payloads(command).map { frame($0, framing: framing, sequence: sequence.next()) }
    }

    static func header(type: (UInt8, UInt8), length: Int, sequence: UInt32) -> [UInt8] {
        [
            type.0, type.1, UInt8((length >> 8) & 0xFF), UInt8(length & 0xFF),
            UInt8((sequence >> 24) & 0xFF), UInt8((sequence >> 16) & 0xFF), UInt8((sequence >> 8) & 0xFF),
            UInt8(sequence & 0xFF),
        ]
    }

    /// Đọc một lời đáp (một gói UDP hay một lời đã tách).
    public static func decodeReply(_ bytes: [UInt8], framing: VISCAFraming) -> VISCAReply {
        guard !bytes.isEmpty, bytes.count <= maxReplyLength else { return .unknown }
        switch framing {
        case .raw:
            return rawReply(bytes)
        case .sonyHeader:
            guard bytes.count >= 9 else { return .unknown }
            let length = Int(bytes[2]) << 8 | Int(bytes[3])
            guard length > 0, bytes.count >= 8 + length else { return .unknown }
            let body = Array(bytes[8..<(8 + length)])
            switch (bytes[0], bytes[1]) {
            case (0x01, 0x11): return rawReply(body)
            // P6: lời đáp điều khiển có máy ghi kiểu gói 02 00 (theo tài liệu Sony), có máy ghi 02 01.
            case (0x02, 0x00), (0x02, 0x01):
                if body == [0x01] { return .controlAck }
                if body == [0x0F, 0x01] { return .sequenceError }
                if body == [0x0F, 0x02] { return .messageError }
                return .unknown
            default: return .unknown
            }
        }
    }

    static func rawReply(_ bytes: [UInt8]) -> VISCAReply {
        guard bytes.count >= 3, bytes.last == 0xFF, bytes[0] & 0xF0 == 0x90 else { return .unknown }
        let kind = bytes[1] & 0xF0
        let socket = bytes[1] & 0x0F
        switch (kind, bytes.count) {
        case (0x40, 3): return .ack(socket: socket)
        case (0x50, 3): return .completion(socket: socket)
        case (0x60, 4): return .error(code: bytes[2])
        default: return .unknown
        }
    }

    /// Tách luồng byte (TCP có thể gộp hay cắt lời đáp) thành các lời đáp trọn; phần dở trả lại trong `rest` để nối
    /// với lần đọc sau. Phần dở quá ``maxReplyLength`` bị bỏ.
    public static func splitReplies(_ bytes: [UInt8], framing: VISCAFraming) -> (replies: [VISCAReply], rest: [UInt8]) {
        var replies: [VISCAReply] = []
        var index = 0
        switch framing {
        case .raw:
            var start = 0
            while index < bytes.count {
                if bytes[index] == 0xFF {
                    replies.append(rawReply(Array(bytes[start...index])))
                    start = index + 1
                }
                index += 1
            }
            let rest = Array(bytes[start...])
            return (replies, rest.count > maxReplyLength ? [] : rest)
        case .sonyHeader:
            while bytes.count - index >= 8 {
                let length = Int(bytes[index + 2]) << 8 | Int(bytes[index + 3])
                guard length > 0, length <= maxReplyLength else { return (replies, []) }
                guard bytes.count - index >= 8 + length else { break }
                replies.append(decodeReply(Array(bytes[index..<(index + 8 + length)]), framing: .sonyHeader))
                index += 8 + length
            }
            return (replies, Array(bytes[index...]))
        }
    }

    /// Đọc ngược một lệnh thô thành ``VISCACommand`` (bộ giả lập in lệnh nhận được, test khứ hồi). Lệnh lạ trả `nil`.
    public static func command(fromPayload payload: [UInt8]) -> VISCACommand? {
        guard payload.count >= 5, payload.first == address, payload.last == 0xFF, payload[1] == 0x01 else {
            return nil
        }
        switch Array(payload[2...]) {
        case let p where p.count == 5 && p[0] == 0x04 && p[1] == 0x3F && p[2] == 0x02:
            return .recallPreset(Int(p[3]))
        case let p where p.count == 5 && p[0] == 0x04 && p[1] == 0x3F && p[2] == 0x01:
            return .savePreset(Int(p[3]))
        case [0x06, 0x04, 0xFF]:
            return .home
        case let p where p.count == 7 && p[0] == 0x06 && p[1] == 0x01:
            let pan = p[4] == 0x01 ? -Int(p[2]) : p[4] == 0x02 ? Int(p[2]) : 0
            let tilt = p[5] == 0x01 ? Int(p[3]) : p[5] == 0x02 ? -Int(p[3]) : 0
            return .move(pan: pan, tilt: tilt)
        case let p where p.count == 4 && p[0] == 0x04 && p[1] == 0x07:
            switch p[2] & 0xF0 {
            case 0x20: return .zoom(speed: Int(p[2] & 0x0F) + 1)
            case 0x30: return .zoom(speed: -(Int(p[2] & 0x0F) + 1))
            default: return p[2] == 0 ? .zoom(speed: 0) : nil
            }
        default:
            return nil
        }
    }
}
