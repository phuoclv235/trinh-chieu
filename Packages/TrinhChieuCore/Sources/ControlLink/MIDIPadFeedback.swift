import CoreModel
import Foundation

/// Trạng thái đèn của một nút trên bàn MIDI (TL.13 mục 6).
public enum MIDIPadState: Sendable, Hashable {
    case off
    /// Có việc để bấm mà chưa chạy (Cảnh đèn có mà chưa sáng).
    case available
    /// Đang chạy.
    case active

    /// Trạng thái của nút gán `lightScene(index)`: `sceneIDs` theo thứ tự ở ô Đèn, `lit` là cảnh nền và cảnh chồng
    /// đang chạy; mảng Đèn tắt thì mọi nút tắt.
    public static func lightScene(index: Int, sceneIDs: [UUID], lit: Set<UUID>, enabled: Bool) -> MIDIPadState {
        guard enabled, sceneIDs.indices.contains(index) else { return .off }
        return lit.contains(sceneIDs[index]) ? .active : .available
    }
}

/// Bảng màu đèn nút theo loại bàn (TL.13 mục 6).
public enum MIDIPadProfile: String, Sendable, Hashable, Codable, CaseIterable {
    /// Nốt bật cùng kênh của nút: lực 127 đang chạy, 20 có sẵn, 0 tắt.
    case generic
    /// Akai APC mini MK2: kênh 6 là sáng đủ; lực là số màu (21 xanh lá, 3 trắng, 0 tắt). Theo tài liệu giao thức của
    /// Akai, chưa kiểm trên bàn thật.
    case apcMiniMK2

    public func message(for state: MIDIPadState, note: UInt8, channel: UInt8) -> MIDIOutMessage {
        switch self {
        case .generic:
            let value: UInt8 =
                switch state {
                case .off: 0
                case .available: 20
                case .active: 127
                }
            return MIDIOutMessage(.note, channel: channel, number: note, value: value)
        case .apcMiniMK2:
            let color: UInt8 =
                switch state {
                case .off: 0
                case .available: 3
                case .active: 21
                }
            return MIDIOutMessage(.note, channel: 6, number: note, value: color)
        }
    }
}

/// Cài đặt đèn nút (TL.13 mục 6), mặc định tắt. Giải mã khoan dung.
public struct MIDIPadFeedbackSettings: Sendable, Hashable, Codable {
    public var isEnabled: Bool
    public var profile: MIDIPadProfile
    /// Tên bàn nhận đèn; `nil` là mọi bàn đang cắm.
    public var device: String?

    public init(isEnabled: Bool = false, profile: MIDIPadProfile = .apcMiniMK2, device: String? = nil) {
        self.isEnabled = isEnabled
        self.profile = profile
        let trimmed = device?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.device = (trimmed?.isEmpty ?? true) ? nil : trimmed
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled, profile, device
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isEnabled: (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false,
            profile: (try? container.decodeIfPresent(MIDIPadProfile.self, forKey: .profile)) ?? .apcMiniMK2,
            device: (try? container.decodeIfPresent(String.self, forKey: .device)) ?? nil)
    }
}

/// Dựng tin MIDI cho đèn nút (TL.13 mục 6): chỉ nút gán bằng nốt có đèn; chỉ gửi nút đổi trạng thái so với lần trước.
public enum MIDIPadFeedbackPlanner {
    /// Một nút có đèn: nốt, kênh (nút gán "kênh nào cũng nhận" dùng kênh 1).
    public struct Pad: Sendable, Hashable {
        public var note: UInt8
        public var channel: UInt8

        public init(note: UInt8, channel: UInt8) {
            self.note = note
            self.channel = channel
        }
    }

    /// Các nút có đèn của bảng gán, kèm hành động; nút gán cho thiết bị khác `device` bị bỏ.
    public static func pads(of bindings: [ControlBinding], device: String?) -> [(Pad, ControlAction)] {
        var seen = Set<Pad>()
        var result: [(Pad, ControlAction)] = []
        for binding in bindings {
            guard let midi = binding.trigger.midi, midi.kind == .note else { continue }
            if let device, let bound = midi.device, bound.caseInsensitiveCompare(device) != .orderedSame { continue }
            let pad = Pad(note: midi.number, channel: midi.channel ?? 0)
            guard seen.insert(pad).inserted else { continue }
            result.append((pad, binding.action))
        }
        return result
    }

    /// Tin cần gửi: `previous` là trạng thái đã gửi lần trước (`nil` là lần đầu hay bàn vừa cắm lại: gửi đủ). Nút
    /// lần trước có mà nay không còn gán thì tắt.
    public static func plan(
        states: [Pad: MIDIPadState], previous: [Pad: MIDIPadState]?, profile: MIDIPadProfile
    ) -> [MIDIOutMessage] {
        var states = states
        for (pad, state) in previous ?? [:] where states[pad] == nil && state != .off { states[pad] = .off }
        return states.sorted { ($0.key.channel, $0.key.note) < ($1.key.channel, $1.key.note) }.compactMap {
            pad, state in
            if let previous, previous[pad] == state { return nil }
            return profile.message(for: state, note: pad.note, channel: pad.channel)
        }
    }
}
