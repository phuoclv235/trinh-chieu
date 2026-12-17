import Foundation

/// Cái kích hoạt một hành động: phím, nút MIDI (N11) hoặc một địa chỉ OSC ngoài bảng cố định (cho thiết bị chỉ gửi
/// được địa chỉ của nó). Mã hoá có khoá `type`, nên thêm loại là cộng thêm; bản cũ gặp loại lạ thì bỏ riêng mục đó.
public enum ControlTrigger: Sendable, Hashable, Codable {
    case key(KeyChord)
    case midi(MIDITrigger)
    case osc(String)

    private enum CodingKeys: String, CodingKey {
        case type
        case chord
        case midi
        case address
    }

    private enum Kind: String, Codable {
        case key
        case midi
        case osc
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .key: self = .key(try container.decode(KeyChord.self, forKey: .chord))
        case .midi: self = .midi(try container.decode(MIDITrigger.self, forKey: .midi))
        case .osc:
            let address = try container.decode(String.self, forKey: .address)
            guard let normalized = Self.normalizedOSCAddress(address) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .address, in: container, debugDescription: "Địa chỉ OSC không hợp lệ")
            }
            self = .osc(normalized)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .key(let chord):
            try container.encode(Kind.key, forKey: .type)
            try container.encode(chord, forKey: .chord)
        case .midi(let midi):
            try container.encode(Kind.midi, forKey: .type)
            try container.encode(midi, forKey: .midi)
        case .osc(let address):
            try container.encode(Kind.osc, forKey: .type)
            try container.encode(address, forKey: .address)
        }
    }

    /// Tổ hợp phím của cái kích hoạt; `nil` với nút MIDI, địa chỉ OSC.
    public var chord: KeyChord? {
        if case .key(let chord) = self { return chord }
        return nil
    }

    /// Nút MIDI của cái kích hoạt.
    public var midi: MIDITrigger? {
        if case .midi(let midi) = self { return midi }
        return nil
    }

    /// Địa chỉ OSC của cái kích hoạt.
    public var oscAddress: String? {
        if case .osc(let address) = self { return address }
        return nil
    }

    /// Chữ hiện trên ô ở tab Phím tắt.
    public var displayText: String {
        switch self {
        case .key(let chord): return chord.displayText
        case .midi(let midi): return midi.displayText
        case .osc(let address): return "OSC \(address)"
        }
    }

    /// Địa chỉ OSC hợp lệ để gán: bắt đầu bằng `/`, tối đa 128 ký tự ASCII in được, không khoảng trắng, không ký tự
    /// mẫu (`*?[]{}#,`). Bỏ `/` thừa ở cuối, so không phân biệt hoa thường (trả chữ thường).
    public static func normalizedOSCAddress(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while text.count > 1, text.hasSuffix("/") { text.removeLast() }
        guard text.hasPrefix("/"), text.count >= 2, text.count <= 128 else { return nil }
        let banned = Set("*?[]{}#, ")
        guard text.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 127 }),
            !text.contains(where: { banned.contains($0) }), !text.contains("//")
        else { return nil }
        return text
    }
}

/// Lúc nào một phím có hiệu lực.
public enum ControlContext: String, Sendable, Hashable, Codable, CaseIterable {
    /// Chế độ Trực tiếp.
    case live
    /// Chỉ khi Bảng Sân khấu Zoom đang mở; thắng phím cùng tổ hợp của `live`.
    case stageBoard
}

/// Một phím gán cho một hành động trong một ngữ cảnh.
public struct ControlBinding: Sendable, Hashable, Codable {
    public var trigger: ControlTrigger
    public var action: ControlAction
    public var context: ControlContext

    public init(_ trigger: ControlTrigger, _ action: ControlAction, context: ControlContext = .live) {
        self.trigger = trigger
        self.action = action
        self.context = context
    }

    /// Cùng ngữ cảnh và có thể bắt cùng một lần bấm: cùng phím, cùng địa chỉ OSC, hoặc hai nút MIDI chồng nhau (một
    /// bên "kênh nào cũng nhận").
    public func sharesTrigger(with other: ControlBinding) -> Bool {
        guard context == other.context else { return false }
        if let a = trigger.midi, let b = other.trigger.midi { return a.overlaps(b) }
        return trigger == other.trigger
    }

    /// Phím `chord` cho `action`.
    public static func key(
        _ keyCode: UInt16, _ modifiers: KeyModifiers = [], _ action: ControlAction, context: ControlContext = .live
    ) -> ControlBinding {
        ControlBinding(.key(KeyChord(keyCode, modifiers)), action, context: context)
    }
}

/// Bảng phím tắt của máy: chỉ lưu phần khác mặc định, nên bản sau thêm phím mặc định mới thì máy đã tuỳ biến vẫn
/// nhận (trừ tổ hợp bạn đã gán cho việc khác: phím của bạn thắng).
public struct KeyBindingSet: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    /// Phím bạn gán thêm.
    public var added: [ControlBinding]
    /// Phím mặc định bạn gỡ.
    public var removed: [ControlBinding]

    public init(
        schemaVersion: Int = currentSchemaVersion, added: [ControlBinding] = [], removed: [ControlBinding] = []
    ) {
        self.schemaVersion = schemaVersion
        self.added = added
        self.removed = removed
    }

    public var isEmpty: Bool { added.isEmpty && removed.isEmpty }

    /// Bảng hiệu lực: mặc định bỏ phần đã gỡ và phần trùng tổ hợp với phím bạn gán, rồi thêm phím bạn gán. Một tổ
    /// hợp trong một ngữ cảnh chỉ chạy một việc: phím gán sau cùng thắng.
    public func effective(defaults: [ControlBinding] = KeyBindingDefaults.table) -> [ControlBinding] {
        var result: [ControlBinding] = []
        var taken = Set<TriggerSlot>()
        for binding in added.reversed() where taken.insert(TriggerSlot(binding)).inserted {
            result.append(binding)
        }
        result.reverse()
        let removedSet = Set(removed)
        let kept = defaults.filter { !removedSet.contains($0) && !taken.contains(TriggerSlot($0)) }
        return kept + result
    }

    /// Gán `binding`: bỏ phím cùng tổ hợp, cùng ngữ cảnh đang có (một phím một việc).
    public mutating func assign(_ binding: ControlBinding, defaults: [ControlBinding] = KeyBindingDefaults.table) {
        let slot = TriggerSlot(binding)
        added.removeAll { TriggerSlot($0) == slot || $0.sharesTrigger(with: binding) }
        removed.removeAll { $0 == binding }
        if defaults.contains(binding) { return }
        for old in defaults where TriggerSlot(old) == slot && !removed.contains(old) {
            removed.append(old)
        }
        added.append(binding)
    }

    /// Gỡ một phím đang hiệu lực.
    public mutating func unassign(_ binding: ControlBinding, defaults: [ControlBinding] = KeyBindingDefaults.table) {
        added.removeAll { $0 == binding }
        if defaults.contains(binding), !removed.contains(binding) {
            removed.append(binding)
        }
    }

    /// Trả một hành động về phím mặc định của nó.
    public mutating func reset(_ action: ControlAction) {
        added.removeAll { $0.action == action }
        removed.removeAll { $0.action == action }
    }

    // MARK: - Mã hoá khoan dung

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case added
        case removed
    }

    /// Mục lạ (loại hành động hay loại phím của bản mới hơn) chỉ bỏ riêng mục đó.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = (try? container.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? Self.currentSchemaVersion
        let added = (try? container.decodeIfPresent([Lossy].self, forKey: .added)) ?? []
        let removed = (try? container.decodeIfPresent([Lossy].self, forKey: .removed)) ?? []
        self.init(schemaVersion: version, added: added.compactMap(\.value), removed: removed.compactMap(\.value))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(added, forKey: .added)
        try container.encode(removed, forKey: .removed)
    }

    private struct Lossy: Decodable {
        var value: ControlBinding?

        init(from decoder: any Decoder) throws {
            value = try? ControlBinding(from: decoder)
        }
    }
}

/// Chỗ của một cái kích hoạt: phím, nút MIDI hay địa chỉ OSC cộng ngữ cảnh.
struct TriggerSlot: Hashable {
    let trigger: ControlTrigger
    let context: ControlContext

    init(_ binding: ControlBinding) {
        trigger = binding.trigger
        context = binding.context
    }
}
