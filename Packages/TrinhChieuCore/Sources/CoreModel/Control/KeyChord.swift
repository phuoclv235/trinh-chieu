/// Phím bổ trợ của một tổ hợp phím. Bỏ `fn` và bàn phím số: `F2` gõ thẳng hay giữ `fn` đều là `F2`.
public struct KeyModifiers: OptionSet, Sendable, Hashable, Codable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let command = KeyModifiers(rawValue: 1 << 0)
    public static let option = KeyModifiers(rawValue: 1 << 1)
    public static let control = KeyModifiers(rawValue: 1 << 2)
    public static let shift = KeyModifiers(rawValue: 1 << 3)

    /// Tên trong JSON, theo thứ tự ký hiệu của macOS (`⌃⌥⇧⌘`).
    static let names: [(KeyModifiers, String, String)] = [
        (.control, "control", "⌃"), (.option, "option", "⌥"), (.shift, "shift", "⇧"), (.command, "command", "⌘"),
    ]

    /// Mã hoá thành mảng tên (`["command", "shift"]`) để tệp cài đặt đọc được bằng mắt. Tên lạ bị bỏ qua.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let list = try container.decode([String].self)
        var result: KeyModifiers = []
        for (flag, name, _) in Self.names where list.contains(name) {
            result.insert(flag)
        }
        self = result
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Self.names.filter { contains($0.0) }.map(\.1))
    }

    /// Ký hiệu, như `⌃⌥`.
    public var symbols: String {
        Self.names.filter { contains($0.0) }.map(\.2).joined()
    }
}

/// Một tổ hợp phím: mã phím vật lý (Carbon `kVK_*`) cộng phím bổ trợ. Dùng mã phím, không dùng ký tự, nên bộ gõ
/// tiếng Việt Telex, VNI không làm đổi phím (giống `LiveKeyMap` của App).
public struct KeyChord: Sendable, Hashable, Codable {
    public var keyCode: UInt16
    public var modifiers: KeyModifiers

    public init(_ keyCode: UInt16, _ modifiers: KeyModifiers = []) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Chữ hiện cho người dùng: `⇧F7`, `⌃⌥3`, `Space`.
    public var displayText: String {
        modifiers.symbols + KeyCode.name(keyCode)
    }

    /// Tổ hợp này gõ ra ký tự khi con trỏ đang ở ô chữ: phím chữ, số, dấu, Space không kèm `⌘` hay `⌃`.
    public var typesText: Bool {
        modifiers.isDisjoint(with: [.command, .control]) && KeyCode.typesCharacter(keyCode)
    }
}

/// Mã phím vật lý của bàn phím Mac (Carbon `kVK_*`, bố cục ANSI) và tên hiện của chúng.
public enum KeyCode {
    public static let a: UInt16 = 0
    public static let b: UInt16 = 11
    public static let c: UInt16 = 8
    public static let e: UInt16 = 14
    public static let i: UInt16 = 34
    public static let p: UInt16 = 35
    public static let v: UInt16 = 9
    public static let s: UInt16 = 1
    public static let d: UInt16 = 2
    public static let z: UInt16 = 6
    public static let u: UInt16 = 32
    public static let g: UInt16 = 5
    public static let j: UInt16 = 38
    public static let k: UInt16 = 40
    public static let l: UInt16 = 37
    public static let m: UInt16 = 46
    public static let q: UInt16 = 12
    public static let w: UInt16 = 13
    public static let h: UInt16 = 4
    public static let comma: UInt16 = 43
    public static let slash: UInt16 = 44
    public static let returnKey: UInt16 = 36
    public static let tab: UInt16 = 48
    public static let space: UInt16 = 49
    public static let backspace: UInt16 = 51
    public static let escape: UInt16 = 53
    public static let home: UInt16 = 115
    public static let end: UInt16 = 119
    public static let pageUp: UInt16 = 116
    public static let pageDown: UInt16 = 121
    public static let forwardDelete: UInt16 = 117
    public static let leftArrow: UInt16 = 123
    public static let rightArrow: UInt16 = 124
    public static let downArrow: UInt16 = 125
    public static let upArrow: UInt16 = 126
    public static let f1: UInt16 = 122
    public static let f2: UInt16 = 120
    public static let f3: UInt16 = 99
    public static let f4: UInt16 = 118
    public static let f5: UInt16 = 96
    public static let f6: UInt16 = 97
    public static let f7: UInt16 = 98
    public static let f8: UInt16 = 100
    public static let f9: UInt16 = 101
    public static let f10: UInt16 = 109
    public static let f11: UInt16 = 103
    public static let f12: UInt16 = 111
    /// Phím số 1 đến 9 ở hàng trên (không phải bàn phím số).
    public static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    public static let zero: UInt16 = 29

    /// Phím có ký tự in được: chữ, số, dấu.
    static let characters: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q", 13: "W",
        14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9",
        26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 37: "L", 38: "J",
        39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 50: "`",
    ]

    /// Phím đặc biệt.
    static let specials: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "Esc", 115: "Home", 119: "End", 116: "PageUp", 121: "PageDown",
        117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5",
        97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    /// Tên hiện của phím; mã lạ thì `Phím <mã>`.
    public static func name(_ keyCode: UInt16) -> String {
        characters[keyCode] ?? specials[keyCode] ?? UIText.s("Phím %@", "\(keyCode)")
    }

    /// Phím sinh ký tự khi không kèm `⌘`, `⌃`: chữ, số, dấu và Space.
    public static func typesCharacter(_ keyCode: UInt16) -> Bool {
        characters[keyCode] != nil || keyCode == space
    }

    /// Phím F1 đến F12.
    public static func isFunctionKey(_ keyCode: UInt16) -> Bool {
        [f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12].contains(keyCode)
    }
}
