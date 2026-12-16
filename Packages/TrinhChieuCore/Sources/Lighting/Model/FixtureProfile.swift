import Foundation

/// Một khoảng có tên của một kênh: "Mở", "Chớp chậm → nhanh", "Gobo 3".
public struct ChannelRange: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable {
        /// Một giá trị cố định (chọn gobo, bánh màu).
        case fixed
        /// Trượt trong khoảng (tốc độ chớp).
        case continuous
    }

    public var from: UInt8
    public var to: UInt8
    public var name: String
    public var kind: Kind

    public init(from: UInt8, to: UInt8, name: String, kind: Kind = .continuous) {
        self.from = min(from, to)
        self.to = max(from, to)
        self.name = name
        self.kind = kind
    }

    private enum CodingKeys: String, CodingKey { case from, to, name, kind }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        let low = c.int(.from, default: 0, in: 0...255)
        let high = c.int(.to, default: 255, in: 0...255)
        from = UInt8(min(low, high))
        to = UInt8(max(low, high))
        name = c.value(.name, default: "")
        kind = c.value(.kind, default: .continuous)
    }
}

/// Một kênh trong một chế độ của loại đèn.
public struct ChannelDefinition: Sendable, Hashable, Codable {
    public var attribute: LightAttribute
    /// `nil`: của cả đèn; 0, 1…: của đầu thứ mấy (đèn nhiều đầu như thanh LED).
    public var head: Int?
    /// Vị trí trong chế độ, 0 là kênh đầu.
    public var offset: Int
    /// Kênh mịn (16 bit); `nil` là 8 bit.
    public var fineOffset: Int?
    /// 0...1; gửi khi không ai điều khiển.
    public var defaultValue: Double
    /// Giá trị khi "làm nổi" đèn để tìm; `nil` là không đổi.
    public var highlightValue: Double?
    /// `true`: nhảy, không mờ (gobo, bánh màu, kênh điều khiển).
    public var snaps: Bool
    public var inverted: Bool
    /// Rỗng: cả kênh là một dải liên tục.
    public var ranges: [ChannelRange]

    public init(
        attribute: LightAttribute, head: Int? = nil, offset: Int, fineOffset: Int? = nil, defaultValue: Double = 0,
        highlightValue: Double? = nil, snaps: Bool = false, inverted: Bool = false, ranges: [ChannelRange] = []
    ) {
        self.attribute = attribute
        self.head = head
        self.offset = offset
        self.fineOffset = fineOffset
        self.defaultValue = min(max(defaultValue, 0), 1)
        self.highlightValue = highlightValue.map { min(max($0, 0), 1) }
        self.snaps = snaps
        self.inverted = inverted
        self.ranges = ranges
    }

    /// Số kênh DMX kênh này chiếm (1 hoặc 2).
    public var width: Int { fineOffset == nil ? 1 : 2 }

    private enum CodingKeys: String, CodingKey {
        case attribute, head, offset, fineOffset, defaultValue, highlightValue, snaps, inverted, ranges
    }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        attribute = try c.required(LightAttribute.self, .attribute)
        head = c.optionalInt(.head, in: 0...511)
        offset = try c.required(Int.self, .offset)
        fineOffset = c.optionalInt(.fineOffset, in: 0...511)
        defaultValue = c.double(.defaultValue, default: 0, in: 0...1)
        highlightValue = c.optionalDouble(.highlightValue, in: 0...1)
        snaps = c.value(.snaps, default: false)
        inverted = c.value(.inverted, default: false)
        ranges = c.array(.ranges)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(attribute, forKey: .attribute)
        try c.encodeIfPresent(head, forKey: .head)
        try c.encode(offset, forKey: .offset)
        try c.encodeIfPresent(fineOffset, forKey: .fineOffset)
        try c.encode(defaultValue, forKey: .defaultValue)
        try c.encodeIfPresent(highlightValue, forKey: .highlightValue)
        try c.encode(snaps, forKey: .snaps)
        try c.encode(inverted, forKey: .inverted)
        if !ranges.isEmpty { try c.encode(ranges, forKey: .ranges) }
    }
}

/// Một chế độ kênh của loại đèn ("7 kênh", "Extended 14ch").
public struct FixtureMode: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    /// 1...512.
    public var channelCount: Int
    /// 1 trở lên.
    public var headCount: Int
    public var channels: [ChannelDefinition]

    public init(id: UUID, name: String, channelCount: Int, headCount: Int = 1, channels: [ChannelDefinition]) {
        self.id = id
        self.name = name
        self.channelCount = min(max(channelCount, 1), 512)
        self.headCount = min(max(headCount, 1), 512)
        self.channels = channels
    }

    private enum CodingKeys: String, CodingKey { case id, name, channelCount, headCount, channels }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        id = try c.required(UUID.self, .id)
        name = c.value(.name, default: "")
        // Bắt buộc có (chế độ không rõ số kênh thì không xếp địa chỉ được), rồi kẹp vào 1...512.
        _ = try c.required(Int.self, .channelCount)
        channelCount = c.int(.channelCount, default: 1, in: 1...512)
        headCount = c.int(.headCount, default: 1, in: 1...512)
        channels = c.array(.channels)
    }
}

/// Nguồn của một loại đèn.
public enum ProfileSource: Sendable, Hashable, Codable {
    /// Dựng sẵn trong Hệ thống (``BuiltInProfiles``), không ghi ra tệp.
    case builtIn
    /// Người dùng tự tạo.
    case user
    /// Nhập từ Open Fixture Library, kèm khoá `hãng/loại`.
    case openFixtureLibrary(key: String)
    /// Nhập từ tệp GDTF, kèm `FixtureTypeID`.
    case gdtf(fixtureTypeID: String)

    private enum CodingKeys: String, CodingKey { case kind, key, fixtureTypeID }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        switch c.value(.kind, default: "user") {
        case "builtIn":
            self = .builtIn
        case "openFixtureLibrary":
            self = .openFixtureLibrary(key: c.value(.key, default: ""))
        case "gdtf":
            self = .gdtf(fixtureTypeID: c.value(.fixtureTypeID, default: ""))
        default:
            // Nguồn lạ của bản mới hơn: coi là người dùng tạo, vẫn dùng được.
            self = .user
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .builtIn:
            try c.encode("builtIn", forKey: .kind)
        case .user:
            try c.encode("user", forKey: .kind)
        case .openFixtureLibrary(let key):
            try c.encode("openFixtureLibrary", forKey: .kind)
            try c.encode(key, forKey: .key)
        case .gdtf(let id):
            try c.encode("gdtf", forKey: .kind)
            try c.encode(id, forKey: .fixtureTypeID)
        }
    }
}

/// Loại đèn: hãng, tên, các chế độ kênh (`lighting/profiles/<uuid>.json`).
public struct FixtureProfile: Sendable, Hashable, Codable, Identifiable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var manufacturer: String
    public var name: String
    /// Ít nhất một.
    public var modes: [FixtureMode]
    public var source: ProfileSource
    public var notes: String
    /// Trường lạ ở cấp tệp, giữ lại khi ghi.
    public var unknownFields: [String: JSONValue]

    public init(
        id: UUID, manufacturer: String, name: String, modes: [FixtureMode], source: ProfileSource = .user,
        notes: String = ""
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.id = id
        self.manufacturer = manufacturer
        self.name = name
        self.modes = modes
        self.source = source
        self.notes = notes
        unknownFields = [:]
    }

    /// Chế độ theo mã.
    public func mode(_ id: UUID) -> FixtureMode? { modes.first { $0.id == id } }

    /// Tên đầy đủ để hiện: "Hãng Tên" hoặc chỉ tên.
    public var displayName: String {
        manufacturer.isEmpty ? name : "\(manufacturer) \(name)"
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case schemaVersion, id, manufacturer, name, modes, source, notes
    }

    private static let knownKeys = Set(CodingKeys.allCases.map(\.stringValue))

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        schemaVersion = c.int(.schemaVersion, default: 1, in: 1...Int.max)
        id = try c.required(UUID.self, .id)
        manufacturer = c.value(.manufacturer, default: "")
        name = c.value(.name, default: "")
        modes = c.array(.modes)
        source = c.value(.source, default: .user)
        notes = c.value(.notes, default: "")
        unknownFields = decoder.unknownFields(known: Self.knownKeys)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(id, forKey: .id)
        try c.encode(manufacturer, forKey: .manufacturer)
        try c.encode(name, forKey: .name)
        try c.encode(modes, forKey: .modes)
        try c.encode(source, forKey: .source)
        try c.encode(notes, forKey: .notes)
        try encoder.encodeUnknownFields(unknownFields, known: Self.knownKeys)
    }
}
