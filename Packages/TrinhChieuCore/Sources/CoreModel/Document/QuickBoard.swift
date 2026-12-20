import Foundation

/// Bảng bấm nhanh (TD.7): các ô ghim của thư viện, tệp `quick-board.json` ở gốc thư viện. Ô ghim có thứ tự cố định;
/// các ô còn trống được lấp bằng media của chương trình đang chạy (``QuickBoardResolver``). Giải mã khoan dung: ô có
/// đích lạ bị bỏ từng ô, quá ``maxPinned`` ô thì phần thừa bị bỏ.
public struct QuickBoard: Sendable, Hashable, Codable {
    /// Tối đa số ô ghim (ba hàng chín ô).
    public static let maxPinned = 27

    public var schemaVersion: Int
    public private(set) var pinned: [QuickItem]

    public init(schemaVersion: Int = DocumentMigration.currentSchemaVersion, pinned: [QuickItem] = []) {
        self.schemaVersion = schemaVersion
        self.pinned = Self.normalized(pinned).items
    }

    /// Đặt lại các ô ghim: bỏ ô trùng mã, cắt còn ``maxPinned``. Trả số ô bị bỏ.
    @discardableResult
    public mutating func setPinned(_ items: [QuickItem]) -> Int {
        let result = Self.normalized(items)
        pinned = result.items
        return result.dropped
    }

    /// Bỏ ô trùng mã (giữ ô đầu), cắt còn ``maxPinned``.
    public static func normalized(_ items: [QuickItem]) -> (items: [QuickItem], dropped: Int) {
        var seen: Set<UUID> = []
        let unique = items.filter { seen.insert($0.id).inserted }
        let capped = Array(unique.prefix(maxPinned))
        return (capped, items.count - capped.count)
    }

    /// Bảng từ danh sách media gắn sao cũ của hàng "Hay dùng" (T1.17): mỗi media một ô ghim lên lớp nền, đúng thứ
    /// tự, bỏ trùng. Bước chuyển một lần khi thư viện chưa có `quick-board.json`; ứng dụng giữ bản cũ của thiết lập.
    public static func migrating(starred: [MediaID], makeID: () -> UUID = { UUID() }) -> QuickBoard {
        var seen: Set<MediaID> = []
        let items = starred.filter { seen.insert($0).inserted }.map {
            QuickItem(id: makeID(), target: .media($0, layer: .background))
        }
        return QuickBoard(pinned: items)
    }

    /// Số ô ghi trong tệp trước khi lọc (kể cả ô lạ, trùng, thừa), để báo số ô bị bỏ khi đọc. Tệp không đọc được:
    /// 0.
    public static func storedItemCount(in data: Data) -> Int {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return (object?["pinned"] as? [Any])?.count ?? 0
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case pinned
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? container.decodeIfPresent([Lossy].self, forKey: .pinned)) ?? []
        self.init(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion), pinned: raw.compactMap(\.value))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(pinned, forKey: .pinned)
    }

    private struct Lossy: Decodable {
        var value: QuickItem?

        init(from decoder: any Decoder) throws {
            value = try? QuickItem(from: decoder)
        }
    }
}

/// Một ô ghim của Bảng bấm nhanh.
public struct QuickItem: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    /// `nil`: lấy tên của đích.
    public var title: String?
    public var target: QuickTarget

    public init(id: UUID = UUID(), title: String? = nil, target: QuickTarget) {
        self.id = id
        self.title = title
        self.target = target
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case target
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try? container.decodeIfPresent(String.self, forKey: .title)
        target = try container.decode(QuickTarget.self, forKey: .target)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encode(target, forKey: .target)
    }
}

/// Lớp đích của ô media: nền, lớp phủ, hoặc lớp Âm thanh.
public enum QuickMediaLayer: String, Sendable, Hashable, Codable, CaseIterable {
    case background
    case overlay
    case audio
}

/// Đích của một ô.
public enum QuickTarget: Sendable, Hashable, Codable {
    /// Media lên một lớp cố định.
    case media(MediaID, layer: QuickMediaLayer)
    /// Một trang của bộ trình chiếu hoặc bài hát.
    case slide(document: UUID, slideID: UUID)
    /// Bài hát hoặc bộ trình chiếu: lên trang đầu.
    case document(UUID)
    /// Thao tác nhanh (TD.4).
    case macro(UUID)
    /// Khối đếm ngược trên LED (TB.5) theo khe Đồng hồ 1...4: bấm là lên, bấm lại là gỡ. Bản cũ không biết kiểu ô
    /// này thì bỏ riêng ô đó khi đọc (giải mã khoan dung).
    case ledCountdown(slot: Int)
    /// Dải Zoom dưới LED (TB.6): bấm là lên, bấm lại là gỡ. Bản cũ bỏ riêng ô này khi đọc như ô đếm ngược.
    case zoomRibbon

    private enum CodingKeys: String, CodingKey {
        case type
        case media
        case layer
        case document
        case slide
        case macro
        case slot
    }

    private enum Kind: String, Codable {
        case media
        case slide
        case document
        case macro
        case ledCountdown
        case zoomRibbon
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .media:
            let media = try container.decode(MediaID.self, forKey: .media)
            self = .media(media, layer: try container.decode(QuickMediaLayer.self, forKey: .layer))
        case .slide:
            let document = try container.decode(UUID.self, forKey: .document)
            self = .slide(document: document, slideID: try container.decode(UUID.self, forKey: .slide))
        case .document:
            self = .document(try container.decode(UUID.self, forKey: .document))
        case .macro:
            self = .macro(try container.decode(UUID.self, forKey: .macro))
        case .ledCountdown:
            let slot = try container.decode(Int.self, forKey: .slot)
            guard TimerState.slots.contains(slot) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .slot, in: container, debugDescription: "Khe Đồng hồ ngoài 1...4")
            }
            self = .ledCountdown(slot: slot)
        case .zoomRibbon:
            self = .zoomRibbon
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .media(let media, let layer):
            try container.encode(Kind.media, forKey: .type)
            try container.encode(media, forKey: .media)
            try container.encode(layer, forKey: .layer)
        case .slide(let document, let slideID):
            try container.encode(Kind.slide, forKey: .type)
            try container.encode(document, forKey: .document)
            try container.encode(slideID, forKey: .slide)
        case .document(let document):
            try container.encode(Kind.document, forKey: .type)
            try container.encode(document, forKey: .document)
        case .macro(let macro):
            try container.encode(Kind.macro, forKey: .type)
            try container.encode(macro, forKey: .macro)
        case .ledCountdown(let slot):
            try container.encode(Kind.ledCountdown, forKey: .type)
            try container.encode(slot, forKey: .slot)
        case .zoomRibbon:
            try container.encode(Kind.zoomRibbon, forKey: .type)
        }
    }
}
