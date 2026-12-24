import CoreModel
import Foundation

/// Camera VISCA giả (TV.4 mục 4), phần thuần của công cụ `visca-sim`: nhận một khung, trả các lời đáp kèm độ trễ, theo
/// kiểu từng hãng. Dùng cho test tự động và cho Mac thử tay khi chưa có camera thật.
public struct VISCASimulator: Sendable {
    public enum Profile: String, Sendable, CaseIterable {
        /// Khung có đầu 8 byte, báo "đã nhận" rồi "xong" ngay; kiểm số thứ tự.
        case sony
        /// Khung có đầu 8 byte, chỉ báo "xong" ngay (không "đã nhận").
        case obsbot
        /// Khung thô, "đã nhận" ngay, "xong" khi tới vị trí nhớ (``travelTime``).
        case ptzOptics

        public var framing: VISCAFraming { self == .ptzOptics ? .raw : .sonyHeader }
    }

    /// Một lời đáp cần gửi sau `delay` giây kể từ lúc nhận.
    public struct Reply: Sendable, Hashable {
        public var delay: Double
        public var bytes: [UInt8]
    }

    public let profile: Profile
    /// Thời gian PTZOptics quay tới vị trí nhớ trước khi báo "xong".
    public var travelTime: Double
    /// Các lệnh đã nhận, đọc ra chữ (để in và để test).
    public private(set) var received: [VISCACommand] = []
    private var lastSequence: UInt32 = 0

    public init(profile: Profile, travelTime: Double = 1.5) {
        self.profile = profile
        self.travelTime = travelTime
    }

    /// Nhận một khung (gói UDP hay một lệnh đã tách từ luồng TCP).
    public mutating func receive(_ bytes: [UInt8]) -> [Reply] {
        switch profile.framing {
        case .raw:
            return replies(toPayload: bytes, sequence: 0)
        case .sonyHeader:
            guard bytes.count >= 9 else { return [control([0x0F, 0x02], sequence: 0)] }
            let length = Int(bytes[2]) << 8 | Int(bytes[3])
            let sequence = UInt32(bytes[4]) << 24 | UInt32(bytes[5]) << 16 | UInt32(bytes[6]) << 8 | UInt32(bytes[7])
            guard length > 0, bytes.count == 8 + length else { return [control([0x0F, 0x02], sequence: sequence)] }
            let body = Array(bytes[8...])
            switch (bytes[0], bytes[1]) {
            case (0x02, 0x00) where body == [0x01]:
                lastSequence = 0
                return [control([0x01], sequence: sequence)]
            case (0x01, 0x00):
                // Sony bỏ khung có số thứ tự không tăng (gửi lại, khung lạc): báo sai số thứ tự.
                if profile == .sony, sequence <= lastSequence {
                    return [control([0x0F, 0x01], sequence: sequence)]
                }
                lastSequence = sequence
                return replies(toPayload: body, sequence: sequence)
            default:
                return [control([0x0F, 0x02], sequence: sequence)]
            }
        }
    }

    private mutating func replies(toPayload payload: [UInt8], sequence: UInt32) -> [Reply] {
        guard let command = VISCACodec.command(fromPayload: payload) else {
            return [Self.wrap([0x90, 0x60, 0x02, 0xFF], framing: profile.framing, sequence: sequence, delay: 0)]
        }
        received.append(command)
        let ack = Self.wrap([0x90, 0x41, 0xFF], framing: profile.framing, sequence: sequence, delay: 0)
        let profile = profile
        func done(_ delay: Double) -> Reply {
            Self.wrap([0x90, 0x51, 0xFF], framing: profile.framing, sequence: sequence, delay: delay)
        }
        switch profile {
        case .sony: return [ack, done(0.01)]
        case .obsbot: return [done(0)]
        case .ptzOptics:
            if case .recallPreset = command { return [ack, done(travelTime)] }
            return [ack, done(0.01)]
        }
    }

    private static func wrap(_ body: [UInt8], framing: VISCAFraming, sequence: UInt32, delay: Double) -> Reply {
        switch framing {
        case .raw: return Reply(delay: delay, bytes: body)
        case .sonyHeader:
            return Reply(
                delay: delay,
                bytes: VISCACodec.header(type: (0x01, 0x11), length: body.count, sequence: sequence) + body)
        }
    }

    private func control(_ body: [UInt8], sequence: UInt32) -> Reply {
        Reply(delay: 0, bytes: VISCACodec.header(type: (0x02, 0x01), length: body.count, sequence: sequence) + body)
    }
}
