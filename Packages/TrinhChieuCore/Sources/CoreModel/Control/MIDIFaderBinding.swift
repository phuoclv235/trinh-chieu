import Foundation

/// Một cần gạt (CC) trên bàn MIDI gán cho một mức (TL.13 mục 5): cần tổng của mảng Đèn hay fader một executor của
/// grandMA2. Lưu riêng khỏi `KeyBindingSet` vì cần gạt mang giá trị, không phải lần nhấn.
public struct MIDIFaderBinding: Sendable, Hashable, Codable, Identifiable {
    public static let maxFaders = 16

    public enum Target: Sendable, Hashable, Codable {
        /// Cần tổng của mảng Đèn (`LightingCommand.setGrandMaster`).
        case lightingGrandMaster
        /// Fader một executor trên grandMA2 (thiết bị ngoài `device`).
        case grandMA2Fader(device: UUID, executor: GrandMA2Command.Executor)

        private enum CodingKeys: String, CodingKey {
            case type, device, page, number
        }

        private enum Kind: String, Codable {
            case lightingGrandMaster, grandMA2Fader
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            switch try container.decode(Kind.self, forKey: .type) {
            case .lightingGrandMaster: self = .lightingGrandMaster
            case .grandMA2Fader:
                let executor = GrandMA2Command.Executor(
                    page: try container.decodeIfPresent(Int.self, forKey: .page) ?? 1,
                    number: try container.decode(Int.self, forKey: .number))
                guard executor.isValid else {
                    throw DecodingError.dataCorruptedError(
                        forKey: .number, in: container, debugDescription: "Executor ngoài khoảng")
                }
                self = .grandMA2Fader(device: try container.decode(UUID.self, forKey: .device), executor: executor)
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .lightingGrandMaster:
                try container.encode(Kind.lightingGrandMaster, forKey: .type)
            case .grandMA2Fader(let device, let executor):
                try container.encode(Kind.grandMA2Fader, forKey: .type)
                try container.encode(device, forKey: .device)
                try container.encode(executor.page, forKey: .page)
                try container.encode(executor.number, forKey: .number)
            }
        }
    }

    public var id: UUID
    /// Luôn là CC (`MIDITrigger.Kind.controlChange`); loại khác bị đổi thành CC cùng số.
    public var trigger: MIDITrigger
    public var target: Target

    public init(id: UUID = UUID(), trigger: MIDITrigger, target: Target) {
        self.id = id
        self.trigger = MIDITrigger(
            .controlChange, number: trigger.number, channel: trigger.channel, device: trigger.device)
        self.target = target
    }

    /// Cần này có nhận tin CC `press` không (cùng số, kênh và thiết bị theo luật của `MIDITrigger`).
    public func matches(_ message: MIDITrigger) -> Bool { trigger.matches(message) }

    /// Nút gán (trong bảng phím) bắt trùng CC của cần này: một CC chỉ làm một việc.
    public func conflicts(with bindings: [ControlBinding]) -> [ControlBinding] {
        bindings.filter { binding in
            guard let midi = binding.trigger.midi else { return false }
            return midi.overlaps(trigger)
        }
    }

    /// Đọc danh sách khoan dung: mục hỏng, loại lạ bị bỏ riêng; trùng mã giữ mục đầu; hai cần cùng CC giữ cần đầu;
    /// cắt còn ``maxFaders``.
    public static func decodeList(_ data: Data) -> [MIDIFaderBinding] {
        struct Lossy: Decodable {
            var value: MIDIFaderBinding?
            init(from decoder: any Decoder) throws { value = try? MIDIFaderBinding(from: decoder) }
        }
        let raw = (try? JSONDecoder().decode([Lossy].self, from: data)) ?? []
        return normalized(raw.compactMap(\.value))
    }

    /// Bỏ trùng mã, trùng CC, cắt còn ``maxFaders``.
    public static func normalized(_ list: [MIDIFaderBinding]) -> [MIDIFaderBinding] {
        var ids = Set<UUID>()
        var result: [MIDIFaderBinding] = []
        for binding in list where ids.insert(binding.id).inserted {
            guard !result.contains(where: { $0.trigger.overlaps(binding.trigger) }) else { continue }
            result.append(binding)
            if result.count == maxFaders { break }
        }
        return result
    }
}
