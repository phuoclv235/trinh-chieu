import Foundation

/// Màu của một hàng trong Cảnh đèn (TL.3 mục 4.1).
///
/// Trong tệp: `{"color": {"red": …, "green": …, "blue": …}}` hoặc `{"white": 0.35}`.
public enum LightTone: Sendable, Hashable, Codable {
    /// Màu cho đèn màu.
    case color(LightColor)
    /// Sắc trắng: 0 ấm, 0,5 trung tính, 1 lạnh.
    case white(balance: Double)

    /// Ba mốc sắc trắng khi đổi ra RGB cho đèn không có kênh trắng ấm, trắng lạnh.
    static let warmRGB = LightColor(red: 1, green: 0.70, blue: 0.40)
    static let neutralRGB = LightColor.white
    static let coolRGB = LightColor(red: 0.75, green: 0.85, blue: 1)

    /// Sắc trắng đổi ra RGB: nội suy thẳng từng đoạn ấm → trung tính → lạnh.
    public static func rgb(forWhiteBalance balance: Double) -> LightColor {
        let t = unitClamp(balance)
        if t <= 0.5 { return mix(warmRGB, neutralRGB, t * 2) }
        return mix(neutralRGB, coolRGB, (t - 0.5) * 2)
    }

    private static func mix(_ from: LightColor, _ to: LightColor, _ f: Double) -> LightColor {
        LightColor(
            red: lerp(from.red, to.red, f), green: lerp(from.green, to.green, f), blue: lerp(from.blue, to.blue, f))
    }

    /// Màu hiển thị (RGB) của tông này.
    public var displayColor: LightColor {
        switch self {
        case .color(let color): return color.sanitized
        case .white(let balance): return Self.rgb(forWhiteBalance: balance)
        }
    }

    private enum CodingKeys: String, CodingKey { case color, white }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let color = try? c.decode(LightColor.self, forKey: .color) {
            self = .color(color.sanitized)
        } else if let balance = try? c.decode(Double.self, forKey: .white), balance.isFinite {
            self = .white(balance: unitClamp(balance))
        } else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "màu không đọc được"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .color(let color): try c.encode(color, forKey: .color)
        case .white(let balance): try c.encode(balance, forKey: .white)
        }
    }
}

/// Một hàng của trình soạn: thứ áp cho một nhóm hoặc một đèn. Trường `nil` là không đụng tới.
public struct LightLook: Sendable, Hashable, Codable {
    /// Độ sáng 0...1.
    public var intensity: Double?
    public var tone: LightTone?

    public init(intensity: Double? = nil, tone: LightTone? = nil) {
        self.intensity = intensity
        self.tone = tone
    }

    public var isEmpty: Bool { intensity == nil && tone == nil }

    private enum CodingKeys: String, CodingKey { case intensity, tone }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        intensity = c.optionalDouble(.intensity, in: 0...1)
        tone = c.optional(.tone)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(intensity, forKey: .intensity)
        try c.encodeIfPresent(tone, forKey: .tone)
    }
}

/// Hàng của một Nhóm đèn trong cảnh; trong tệp ghi phẳng `groupID`, `intensity`, `tone`.
public struct GroupLook: Sendable, Hashable, Codable {
    public var groupID: UUID
    public var look: LightLook

    public init(groupID: UUID, look: LightLook) {
        self.groupID = groupID
        self.look = look
    }

    private enum CodingKeys: String, CodingKey { case groupID }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        groupID = try c.required(UUID.self, .groupID)
        look = try LightLook(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(groupID, forKey: .groupID)
        try look.encode(to: encoder)
    }
}

/// Sửa riêng một đèn (hoặc một đầu) trong cảnh, thắng mọi nhóm; trong tệp ghi phẳng `fixtureID`, `head`, `intensity`,
/// `tone`.
public struct FixtureLook: Sendable, Hashable, Codable {
    public var target: HeadRef
    public var look: LightLook

    public init(target: HeadRef, look: LightLook) {
        self.target = target
        self.look = look
    }

    public init(from decoder: any Decoder) throws {
        target = try HeadRef(from: decoder)
        look = try LightLook(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        try target.encode(to: encoder)
        try look.encode(to: encoder)
    }
}

/// Cảnh đèn (TL.3 mục 4.1): độ sáng và màu cho từng Nhóm đèn, kèm sửa riêng từng đèn. Tệp
/// `lighting/scenes/<uuid>.json`.
public struct LightScene: Sendable, Hashable, Codable, Identifiable {
    public static let currentSchemaVersion = 1
    public static let fadeRange: ClosedRange<Double> = 0...300
    public static let defaultFadeIn = 2.0

    /// Cảnh đèn nền thay cảnh nền trước; Cảnh đèn chồng nằm trên nền, nhả được.
    public enum Stacking: String, Sendable, Codable, CaseIterable {
        case base
        case overlay
    }

    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    /// Giàn lúc soạn; chưa dùng để lọc.
    public var rigID: UUID?
    public var stacking: Stacking
    /// Mỗi nhóm tối đa một dòng; dòng trùng: giữ dòng sau.
    public var groups: [GroupLook]
    /// Sửa riêng một đèn, thắng nhóm.
    public var fixtures: [FixtureLook]
    /// Giây, 0...300.
    public var fadeIn: Double
    /// Giây khi nhả; `nil` là bằng `fadeIn`.
    public var fadeOut: Double?
    /// Thứ tự hiển thị; trùng thì theo tên rồi mã.
    public var position: Int
    /// Trường lạ ở cấp tệp, giữ lại khi ghi.
    public var unknownFields: [String: JSONValue]

    public init(
        id: UUID = UUID(), name: String, rigID: UUID? = nil, stacking: Stacking = .base, groups: [GroupLook] = [],
        fixtures: [FixtureLook] = [], fadeIn: Double = LightScene.defaultFadeIn, fadeOut: Double? = nil,
        position: Int = 0
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.id = id
        self.name = name
        self.rigID = rigID
        self.stacking = stacking
        self.groups = groups
        self.fixtures = fixtures
        self.fadeIn = fadeIn
        self.fadeOut = fadeOut
        self.position = position
        unknownFields = [:]
    }

    /// Thời gian nhả thật (đã kẹp).
    public var effectiveFadeOut: Double { Self.clampFade(fadeOut ?? fadeIn) }

    /// Kẹp thời gian mờ vào 0...300; `NaN`, vô cực thành mặc định.
    public static func clampFade(_ value: Double, default fallback: Double = defaultFadeIn) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, fadeRange.lowerBound), fadeRange.upperBound)
    }

    /// Hàng của một nhóm (dòng sau thắng khi trùng).
    public func look(group id: UUID) -> LightLook? { groups.last { $0.groupID == id }?.look }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case schemaVersion, id, name, rigID, stacking, groups, fixtures, fadeIn, fadeOut, position
    }

    private static let knownKeys = Set(CodingKeys.allCases.map(\.stringValue))

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        schemaVersion = c.int(.schemaVersion, default: 1, in: 1...Int.max)
        id = try c.required(UUID.self, .id)
        name = c.value(.name, default: "")
        rigID = c.optional(.rigID)
        let rawStacking: String = c.value(.stacking, default: Stacking.base.rawValue)
        if let known = Stacking(rawValue: rawStacking) {
            stacking = known
        } else {
            stacking = .base
            decoder.lightingNote(
                .defaultedField, path: decoder.codingPath + [AnyKey("stacking")],
                LightingUIText.s("loại cảnh \"%@\" không biết, coi là cảnh nền", "\(rawStacking)"))
        }
        groups = c.array(.groups)
        fixtures = c.array(.fixtures)
        fadeIn = c.double(.fadeIn, default: Self.defaultFadeIn, in: Self.fadeRange)
        fadeOut = c.optionalDouble(.fadeOut, in: Self.fadeRange)
        position = c.int(.position, default: 0, in: Int(Int32.min)...Int(Int32.max))
        unknownFields = decoder.unknownFields(known: Self.knownKeys)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(rigID, forKey: .rigID)
        try c.encode(stacking, forKey: .stacking)
        try c.encode(groups, forKey: .groups)
        try c.encode(fixtures, forKey: .fixtures)
        try c.encode(fadeIn, forKey: .fadeIn)
        try c.encodeIfPresent(fadeOut, forKey: .fadeOut)
        try c.encode(position, forKey: .position)
        try encoder.encodeUnknownFields(unknownFields, known: Self.knownKeys)
    }
}
