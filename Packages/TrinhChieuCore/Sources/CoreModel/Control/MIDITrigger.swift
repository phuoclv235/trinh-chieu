import Foundation

/// Một nút trên bàn MIDI gán cho một hành động (N11, "Nút MIDI"). Một lần nhấn là nốt bật có lực, CC đi qua 64 từ
/// dưới lên, hoặc đổi chương trình (`ControlLink.MIDIPressDetector`).
public struct MIDITrigger: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        case note
        case controlChange
        case programChange
    }

    public var kind: Kind
    /// Kênh 0...15; `nil` là kênh nào cũng nhận.
    public var channel: UInt8?
    /// Số nốt, số CC hoặc số chương trình, 0...127.
    public var number: UInt8
    /// Tên hiển thị của thiết bị lúc gán; `nil` là thiết bị nào cũng nhận.
    public var device: String?

    public init(_ kind: Kind, number: UInt8, channel: UInt8? = nil, device: String? = nil) {
        self.kind = kind
        self.number = min(number, 127)
        self.channel = channel.map { min($0, 15) }
        let trimmed = device?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.device = (trimmed?.isEmpty ?? true) ? nil : trimmed
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case channel
        case number
        case device
    }

    /// Giá trị ngoài khoảng bị kẹp lại; loại lạ thì ném lỗi để `KeyBindingSet` bỏ riêng mục đó.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)
        let number = try container.decode(Int.self, forKey: .number)
        let channel = try container.decodeIfPresent(Int.self, forKey: .channel)
        let device = try container.decodeIfPresent(String.self, forKey: .device)
        self.init(
            kind, number: UInt8(clamping: max(0, number)), channel: channel.map { UInt8(clamping: max(0, $0)) },
            device: device)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(Int(number), forKey: .number)
        try container.encodeIfPresent(channel.map { Int($0) }, forKey: .channel)
        try container.encodeIfPresent(device, forKey: .device)
    }

    /// Lần nhấn `press` (luôn có kênh và thiết bị cụ thể) có kích hoạt nút gán này không.
    public func matches(_ press: MIDITrigger) -> Bool {
        guard kind == press.kind, number == press.number else { return false }
        if let channel, channel != press.channel { return false }
        if let device, device.caseInsensitiveCompare(press.device ?? "") != .orderedSame { return false }
        return true
    }

    /// Hai nút gán có thể cùng bắt một lần nhấn (dùng để báo trùng).
    public func overlaps(_ other: MIDITrigger) -> Bool {
        guard kind == other.kind, number == other.number else { return false }
        if let a = channel, let b = other.channel, a != b { return false }
        if let a = device, let b = other.device, a.caseInsensitiveCompare(b) != .orderedSame { return false }
        return true
    }

    /// Chữ hiện trên ô nút ở tab Phím tắt: "Nốt 60 · kênh 1", "CC 20", "Chương trình 5"; kèm tên thiết bị nếu có.
    public var displayText: String {
        var text: String
        switch kind {
        case .note: text = UIText.s("Nốt %@", "\(number)")
        case .controlChange: text = "CC \(number)"
        case .programChange: text = UIText.s("Chương trình %@", "\(Int(number) + 1)")
        }
        if let channel { text += UIText.s(" · kênh %@", "\(Int(channel) + 1)") }
        if let device { text = "\(device): \(text)" }
        return text
    }
}
