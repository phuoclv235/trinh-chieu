import Foundation

/// Cái kích hoạt một hành động. Đợt này chỉ có phím; sau này thêm MIDI, Stream Deck, OSC.
public enum ControlTrigger: Sendable, Hashable, Codable {
    case key(KeyChord)

    private enum CodingKeys: String, CodingKey {
        case type
        case chord
    }

    private enum Kind: String, Codable {
        case key
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .key: self = .key(try container.decode(KeyChord.self, forKey: .chord))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .key(let chord):
            try container.encode(Kind.key, forKey: .type)
            try container.encode(chord, forKey: .chord)
        }
    }

    /// Tổ hợp phím của cái kích hoạt.
    public var chord: KeyChord {
        switch self {
        case .key(let chord): return chord
        }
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
        var taken = Set<ChordSlot>()
        for binding in added.reversed() where taken.insert(ChordSlot(binding)).inserted {
            result.append(binding)
        }
        result.reverse()
        let removedSet = Set(removed)
        let kept = defaults.filter { !removedSet.contains($0) && !taken.contains(ChordSlot($0)) }
        return kept + result
    }

    /// Gán `binding`: bỏ phím cùng tổ hợp, cùng ngữ cảnh đang có (một phím một việc).
    public mutating func assign(_ binding: ControlBinding, defaults: [ControlBinding] = KeyBindingDefaults.table) {
        let slot = ChordSlot(binding)
        added.removeAll { ChordSlot($0) == slot }
        removed.removeAll { $0 == binding }
        if defaults.contains(binding) { return }
        for old in defaults where ChordSlot(old) == slot && !removed.contains(old) {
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

/// Chỗ của một phím: tổ hợp cộng ngữ cảnh.
struct ChordSlot: Hashable {
    let chord: KeyChord
    let context: ControlContext

    init(_ binding: ControlBinding) {
        chord = binding.trigger.chord
        context = binding.context
    }
}
