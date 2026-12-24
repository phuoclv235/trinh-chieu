import Foundation

/// Địa chỉ DMX: Đường DMX (1...63999) và kênh đầu (1...512).
public struct DMXAddress: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    public static let universeRange = 1...63_999
    public static let channelRange = 1...512

    public var universe: Int
    public var channel: Int

    public init(universe: Int, channel: Int) {
        self.universe = min(max(universe, Self.universeRange.lowerBound), Self.universeRange.upperBound)
        self.channel = min(max(channel, Self.channelRange.lowerBound), Self.channelRange.upperBound)
    }

    private enum CodingKeys: String, CodingKey { case universe, channel }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        _ = try c.required(Int.self, .channel)
        universe = c.int(.universe, default: 1, in: Self.universeRange)
        channel = c.int(.channel, default: 1, in: Self.channelRange)
    }

    public static func < (lhs: DMXAddress, rhs: DMXAddress) -> Bool {
        (lhs.universe, lhs.channel) < (rhs.universe, rhs.channel)
    }

    /// "1.001": đường DMX, chấm, kênh ba chữ số, như các bàn đèn hay ghi.
    public var description: String {
        let padded = String(repeating: "0", count: max(0, 3 - String(channel).count)) + String(channel)
        return "\(universe).\(padded)"
    }
}

/// Vị trí trên Sơ đồ sân khấu: x, y trong 0...1, góc theo độ.
public struct PlotPosition: Sendable, Hashable, Codable {
    public var x: Double
    public var y: Double
    public var rotation: Double

    public init(x: Double, y: Double, rotation: Double = 0) {
        self.x = min(max(x, 0), 1)
        self.y = min(max(y, 0), 1)
        self.rotation = rotation
    }

    private enum CodingKeys: String, CodingKey { case x, y, rotation }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        x = c.double(.x, default: 0.5, in: 0...1)
        y = c.double(.y, default: 0.5, in: 0...1)
        rotation = c.double(.rotation, default: 0, in: -360...360)
    }
}

/// Một đèn trong Giàn đèn.
public struct Fixture: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    /// Số người dùng thấy và gõ, duy nhất trong giàn (1 trở lên).
    public var number: Int
    public var name: String
    public var profileID: UUID
    public var modeID: UUID
    /// `nil`: chưa gán địa chỉ (soạn được, không ra đèn).
    public var address: DMXAddress?
    public var invertPan: Bool
    public var invertTilt: Bool
    public var swapPanTilt: Bool
    /// Đèn hội trường: Tắt đèn không đụng tới.
    public var keepsOnBlackout: Bool
    public var plot: PlotPosition?

    public init(
        id: UUID = UUID(), number: Int, name: String, profileID: UUID, modeID: UUID, address: DMXAddress? = nil,
        invertPan: Bool = false, invertTilt: Bool = false, swapPanTilt: Bool = false, keepsOnBlackout: Bool = false,
        plot: PlotPosition? = nil
    ) {
        self.id = id
        self.number = number
        self.name = name
        self.profileID = profileID
        self.modeID = modeID
        self.address = address
        self.invertPan = invertPan
        self.invertTilt = invertTilt
        self.swapPanTilt = swapPanTilt
        self.keepsOnBlackout = keepsOnBlackout
        self.plot = plot
    }

    private enum CodingKeys: String, CodingKey {
        case id, number, name, profileID, modeID, address, invertPan, invertTilt, swapPanTilt, keepsOnBlackout, plot
    }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        id = try c.required(UUID.self, .id)
        profileID = try c.required(UUID.self, .profileID)
        modeID = try c.required(UUID.self, .modeID)
        _ = try c.required(Int.self, .number)
        number = c.int(.number, default: 1, in: 1...999_999)
        name = c.value(.name, default: "")
        address = c.optional(.address)
        invertPan = c.value(.invertPan, default: false)
        invertTilt = c.value(.invertTilt, default: false)
        swapPanTilt = c.value(.swapPanTilt, default: false)
        keepsOnBlackout = c.value(.keepsOnBlackout, default: false)
        plot = c.optional(.plot)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(number, forKey: .number)
        try c.encode(name, forKey: .name)
        try c.encode(profileID, forKey: .profileID)
        try c.encode(modeID, forKey: .modeID)
        try c.encodeIfPresent(address, forKey: .address)
        try c.encode(invertPan, forKey: .invertPan)
        try c.encode(invertTilt, forKey: .invertTilt)
        try c.encode(swapPanTilt, forKey: .swapPanTilt)
        try c.encode(keepsOnBlackout, forKey: .keepsOnBlackout)
        try c.encodeIfPresent(plot, forKey: .plot)
    }
}

/// Một đèn, hoặc một đầu của đèn nhiều đầu, trong Nhóm đèn.
public struct HeadRef: Sendable, Hashable, Codable {
    public var fixtureID: UUID
    /// `nil`: cả đèn.
    public var head: Int?

    public init(fixtureID: UUID, head: Int? = nil) {
        self.fixtureID = fixtureID
        self.head = head
    }

    private enum CodingKeys: String, CodingKey { case fixtureID, head }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        fixtureID = try c.required(UUID.self, .fixtureID)
        head = c.optionalInt(.head, in: 0...511)
    }
}

/// Nhóm đèn: danh sách đèn có thứ tự ("RGB", "Hai màu", "Sân khấu trái").
public struct FixtureGroup: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    public var members: [HeadRef]

    public init(id: UUID = UUID(), name: String, members: [HeadRef]) {
        self.id = id
        self.name = name
        self.members = members
    }

    private enum CodingKeys: String, CodingKey { case id, name, members }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        id = try c.required(UUID.self, .id)
        name = c.value(.name, default: "")
        members = c.array(.members)
    }
}

/// Đích gửi một Đường DMX ra khỏi máy.
public enum OutputDestination: Sendable, Hashable, Codable {
    public static let sacnPriorityRange = 0...200
    public static let defaultSACNPriority = 100
    public static let artNetPortAddressRange = 0...32_767
    public static let enttecPortRange = 1...2

    /// sACN (E1.31): multicast theo số đường, hoặc gửi thẳng tới một máy.
    case sacn(universe: Int, unicastHost: String?, priority: Int)
    /// Art-Net: địa chỉ máy (hoặc địa chỉ phát rộng) và Port-Address 15 bit.
    case artNet(host: String, portAddress: Int)
    /// Dây ENTTEC DMX USB Pro theo số sê-ri; cổng 1 hoặc 2 (Pro Mk2).
    case enttecPro(serial: String, port: Int)

    /// Bản đã kẹp mọi số vào khoảng cho phép.
    public var normalized: OutputDestination {
        switch self {
        case .sacn(let universe, let host, let priority):
            return .sacn(
                universe: Self.clamp(universe, DMXAddress.universeRange), unicastHost: host,
                priority: Self.clamp(priority, Self.sacnPriorityRange))
        case .artNet(let host, let portAddress):
            return .artNet(host: host, portAddress: Self.clamp(portAddress, Self.artNetPortAddressRange))
        case .enttecPro(let serial, let port):
            return .enttecPro(serial: serial, port: Self.clamp(port, Self.enttecPortRange))
        }
    }

    private static func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    /// Lời ngắn để hiện: "sACN đường 1", "Art-Net 2.0.0.10 cổng 0", "ENTTEC EN123456".
    public var summary: String {
        switch self {
        case .sacn(let universe, let host, _):
            return host.map { LightingUIText.s("sACN đường %@ tới %@", "\(universe)", "\($0)") }
                ?? LightingUIText.s("sACN đường %@", "\(universe)")
        case .artNet(let host, let portAddress):
            return LightingUIText.s("Art-Net %@ cổng %@", "\(host)", "\(portAddress)")
        case .enttecPro(let serial, let port):
            return port == 1 ? "ENTTEC \(serial)" : LightingUIText.s("ENTTEC %@ cổng %@", "\(serial)", "\(port)")
        }
    }

    private enum CodingKeys: String, CodingKey {
        case kind, universe, unicastHost, priority, host, portAddress, serial, port
    }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        let kind = try c.required(String.self, .kind)
        switch kind {
        case "sacn":
            _ = try c.required(Int.self, .universe)
            self = .sacn(
                universe: c.int(.universe, default: 1, in: DMXAddress.universeRange),
                unicastHost: c.optional(.unicastHost),
                priority: c.int(.priority, default: Self.defaultSACNPriority, in: Self.sacnPriorityRange))
        case "artNet":
            self = .artNet(
                host: try c.required(String.self, .host),
                portAddress: c.int(.portAddress, default: 0, in: Self.artNetPortAddressRange))
        case "enttecPro":
            self = .enttecPro(
                serial: try c.required(String.self, .serial), port: c.int(.port, default: 1, in: Self.enttecPortRange))
        default:
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "loại đích lạ \"\(kind)\""))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .sacn(let universe, let host, let priority):
            try c.encode("sacn", forKey: .kind)
            try c.encode(universe, forKey: .universe)
            try c.encodeIfPresent(host, forKey: .unicastHost)
            try c.encode(priority, forKey: .priority)
        case .artNet(let host, let portAddress):
            try c.encode("artNet", forKey: .kind)
            try c.encode(host, forKey: .host)
            try c.encode(portAddress, forKey: .portAddress)
        case .enttecPro(let serial, let port):
            try c.encode("enttecPro", forKey: .kind)
            try c.encode(serial, forKey: .serial)
            try c.encode(port, forKey: .port)
        }
    }
}

/// Một Đường DMX của Hệ thống đi ra đâu.
public struct OutputRoute: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    /// Đường DMX của Hệ thống.
    public var universe: Int
    public var destination: OutputDestination
    public var isEnabled: Bool

    public init(id: UUID = UUID(), universe: Int, destination: OutputDestination, isEnabled: Bool = true) {
        self.id = id
        self.universe = min(max(universe, DMXAddress.universeRange.lowerBound), DMXAddress.universeRange.upperBound)
        self.destination = destination.normalized
        self.isEnabled = isEnabled
    }

    private enum CodingKeys: String, CodingKey { case id, universe, destination, isEnabled }

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        id = try c.required(UUID.self, .id)
        _ = try c.required(Int.self, .universe)
        universe = c.int(.universe, default: 1, in: DMXAddress.universeRange)
        destination = try c.required(OutputDestination.self, .destination)
        isEnabled = c.value(.isEnabled, default: true)
    }
}

/// Giàn đèn: mọi đèn, nhóm và đường xuất của một nơi (`lighting/rig.json`).
public struct LightRig: Sendable, Hashable, Codable, Identifiable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    public var fixtures: [Fixture]
    public var groups: [FixtureGroup]
    public var routes: [OutputRoute]
    /// Trường lạ ở cấp tệp, giữ lại khi ghi.
    public var unknownFields: [String: JSONValue]

    public init(
        id: UUID = UUID(), name: String, fixtures: [Fixture] = [], groups: [FixtureGroup] = [],
        routes: [OutputRoute] = []
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.id = id
        self.name = name
        self.fixtures = fixtures
        self.groups = groups
        self.routes = routes
        unknownFields = [:]
    }

    public func fixture(_ id: UUID) -> Fixture? { fixtures.first { $0.id == id } }

    public func fixture(number: Int) -> Fixture? { fixtures.first { $0.number == number } }

    /// Các Đường DMX có đèn hoặc có đường xuất, tăng dần.
    public var universes: [Int] {
        Set(fixtures.compactMap(\.address?.universe) + routes.map(\.universe)).sorted()
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case schemaVersion, id, name, fixtures, groups, routes
    }

    private static let knownKeys = Set(CodingKeys.allCases.map(\.stringValue))

    public init(from decoder: any Decoder) throws {
        let c = try LenientContainer(decoder, keyedBy: CodingKeys.self)
        schemaVersion = c.int(.schemaVersion, default: 1, in: 1...Int.max)
        id = try c.required(UUID.self, .id)
        name = c.value(.name, default: "")
        fixtures = c.array(.fixtures)
        groups = c.array(.groups)
        routes = c.array(.routes)
        unknownFields = decoder.unknownFields(known: Self.knownKeys)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(fixtures, forKey: .fixtures)
        try c.encode(groups, forKey: .groups)
        try c.encode(routes, forKey: .routes)
        try encoder.encodeUnknownFields(unknownFields, known: Self.knownKeys)
    }
}
