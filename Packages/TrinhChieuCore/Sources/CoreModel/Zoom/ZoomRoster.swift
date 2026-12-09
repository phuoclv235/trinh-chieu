import Foundation

/// Một người trong phòng Zoom (TZ.6). Mã do Zoom cấp, chỉ có nghĩa trong cuộc họp đang dự: vào lại phòng là mã mới.
public struct ZoomParticipant: Sendable, Hashable, Codable, Identifiable {
    /// Tên hiện dài hơn thì cắt bớt.
    public static let maxNameLength = 80

    public var id: UInt32
    /// Đã làm sạch: bỏ ký tự điều khiển, khoảng trắng đầu cuối, cắt ở ``maxNameLength`` ký tự.
    public var displayName: String
    public var hasVideo: Bool
    public var isTalking: Bool
    public var isHost: Bool
    /// Chính Cầu nối đang nhận danh sách này (người dự "Oneway Studio").
    public var isSelf: Bool

    public init(
        id: UInt32, displayName: String, hasVideo: Bool = true, isTalking: Bool = false, isHost: Bool = false,
        isSelf: Bool = false
    ) {
        self.id = id
        self.displayName = InputSource.cleanName(displayName)
        self.hasVideo = hasVideo
        self.isTalking = isTalking
        self.isHost = isHost
        self.isSelf = isSelf
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case displayName
        case hasVideo
        case isTalking
        case isHost
        case isSelf
    }

    /// Giải mã khoan dung: chỉ `id` bắt buộc; tên qua bước làm sạch như khi tạo.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UInt32.self, forKey: .id),
            displayName: (try? container.decodeIfPresent(String.self, forKey: .displayName)) ?? "",
            hasVideo: (try? container.decodeIfPresent(Bool.self, forKey: .hasVideo)) ?? false,
            isTalking: (try? container.decodeIfPresent(Bool.self, forKey: .isTalking)) ?? false,
            isHost: (try? container.decodeIfPresent(Bool.self, forKey: .isHost)) ?? false,
            isSelf: (try? container.decodeIfPresent(Bool.self, forKey: .isSelf)) ?? false)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(displayName, forKey: .displayName)
        try container.encode(hasVideo, forKey: .hasVideo)
        try container.encode(isTalking, forKey: .isTalking)
        try container.encode(isHost, forKey: .isHost)
        try container.encode(isSelf, forKey: .isSelf)
    }
}

/// Một màn đang được chia sẻ trong phòng.
public struct ZoomShareSource: Sendable, Hashable, Codable {
    public var id: UInt32
    /// Người dự đang chia sẻ màn này.
    public var ownerID: UInt32

    public init(id: UInt32, ownerID: UInt32) {
        self.id = id
        self.ownerID = ownerID
    }
}

/// Danh sách người dự và màn chia sẻ do Cầu nối gửi về. Mã trùng chỉ giữ phần tử đầu; thứ tự giữ như Cầu nối gửi.
public struct ZoomRoster: Sendable, Equatable, Codable {
    public private(set) var participants: [ZoomParticipant]
    /// Theo thứ tự bắt đầu chia sẻ: màn mới nhất ở cuối.
    public private(set) var shares: [ZoomShareSource]

    public init(participants: [ZoomParticipant] = [], shares: [ZoomShareSource] = []) {
        var seenPeople: Set<UInt32> = []
        self.participants = participants.filter { seenPeople.insert($0.id).inserted }
        var seenShares: Set<UInt32> = []
        self.shares = shares.filter { seenShares.insert($0.id).inserted }
    }

    public static let empty = ZoomRoster()

    public subscript(id: UInt32) -> ZoomParticipant? {
        participants.first { $0.id == id }
    }

    public func contains(_ id: UInt32) -> Bool {
        participants.contains { $0.id == id }
    }

    /// Màn chia sẻ mới nhất (``ZoomFeed/share`` lấy màn này khi người trực chưa chọn màn khác).
    public var latestShare: ZoomShareSource? {
        shares.last
    }

    private enum CodingKeys: String, CodingKey {
        case participants
        case shares
    }

    private struct Lossy<Value: Decodable>: Decodable {
        var value: Value?

        init(from decoder: any Decoder) throws {
            value = try? Value(from: decoder)
        }
    }

    /// Phần tử hỏng thì bỏ, phần còn lại vẫn đọc.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let people = (try? container.decodeIfPresent([Lossy<ZoomParticipant>].self, forKey: .participants)) ?? []
        let shares = (try? container.decodeIfPresent([Lossy<ZoomShareSource>].self, forKey: .shares)) ?? []
        self.init(participants: people.compactMap(\.value), shares: shares.compactMap(\.value))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(participants, forKey: .participants)
        try container.encode(shares, forKey: .shares)
    }
}
