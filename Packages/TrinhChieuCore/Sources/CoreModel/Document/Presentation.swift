import Foundation

/// Loại bộ trình chiếu.
public enum PresentationKind: String, Sendable, Hashable, Codable, CaseIterable {
    case song
    case generic
}

/// Loại nội dung của một bộ ở kệ Nội dung (T1.26). Chỉ có nghĩa khi `kind` là `generic`; thiếu là "Khác".
public enum PresentationCategory: String, Sendable, Hashable, Codable, CaseIterable {
    /// Thông báo.
    case announcement
    /// Bài giảng.
    case sermon
    /// Trình bày.
    case talk
}

/// Loại nhãn đoạn.
public enum GroupLabelKind: String, Sendable, Hashable, Codable, CaseIterable {
    case verse
    case chorus
    case prechorus
    case bridge
    case tag
    case intro
    case ending
    case custom
}

/// Nhãn đoạn, ví dụ "Câu 1", "Điệp khúc".
public struct GroupLabel: Sendable, Hashable, Codable {
    public var kind: GroupLabelKind
    public var number: Int?
    public var custom: String?

    public init(kind: GroupLabelKind, number: Int? = nil, custom: String? = nil) {
        self.kind = kind
        self.number = number
        self.custom = custom
    }
}

/// Đoạn: nhóm trang có nhãn.
public struct SlideGroup: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var label: GroupLabel
    public var color: RGBA?
    public var slides: [Slide]

    public init(id: UUID = UUID(), label: GroupLabel, color: RGBA? = nil, slides: [Slide]) {
        self.id = id
        self.label = label
        self.color = color
        self.slides = slides
    }
}

/// Thứ tự hát: thứ tự trình bày các đoạn. Một đoạn có thể xuất hiện nhiều lần.
public struct Arrangement: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    public var groupIDs: [UUID]

    public init(id: UUID = UUID(), name: String, groupIDs: [UUID]) {
        self.id = id
        self.name = name
        self.groupIDs = groupIDs
    }

    /// Mã đặt sẵn nghĩa là "trang gốc": các đoạn theo thứ tự soạn, mỗi đoạn một lần, không lặp theo thứ tự hát
    /// (Phuoc 2026-12-30: lưới mặc định chỉ có trang căn bản, bật Chiếu theo thứ tự mới nhân bản). Không bao giờ lưu
    /// trong ``Presentation/arrangements``; dùng ở nguồn chiếu (`LiveSource.presentation`) và chuỗi trang.
    public static let originalOrderID = UUID(uuid: (0x0A, 0x1C, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0xBA, 0x5E))
}

/// Thông tin bài hát.
public struct SongInfo: Sendable, Hashable, Codable {
    public var number: String?
    public var hymnal: String?
    public var authors: [String]
    public var copyright: String?
    public var ccli: String?
    public var key: String?
    public var tempo: Int?

    public init(
        number: String? = nil, hymnal: String? = nil, authors: [String] = [], copyright: String? = nil,
        ccli: String? = nil, key: String? = nil, tempo: Int? = nil
    ) {
        self.number = number
        self.hymnal = hymnal
        self.authors = authors
        self.copyright = copyright
        self.ccli = ccli
        self.key = key
        self.tempo = tempo
    }
}

/// Bộ trình chiếu: một bài hát, một bài giảng.
public struct Presentation: Sendable, Hashable, Codable, Identifiable {
    public var schemaVersion: Int
    public var id: UUID
    public var kind: PresentationKind
    public var title: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var tags: [String]
    /// `nil` là mẫu mặc định của thư viện.
    public var themeID: UUID?
    /// `nil` khi `kind` là `generic`.
    public var song: SongInfo?
    public var groups: [SlideGroup]
    public var arrangements: [Arrangement]
    /// `nil` là thứ tự các đoạn như trong `groups`.
    public var activeArrangementID: UUID?
    /// Loại nội dung (T1.26). `nil` là chưa đặt ("Khác", hoặc loại do `ContentClassifier` đoán). Luôn `nil` với
    /// bài hát. Trường cộng thêm của `schemaVersion` 1: chỉ ghi khi khác `nil`.
    public var category: PresentationCategory?
    /// Giữ lâu dài (T1.26): không vào nhóm "Cũ hơn 4 tuần", không bị "Dọn…". Chỉ ghi khi `true`.
    public var pinned: Bool
    /// Tắt song ngữ (Phuoc 2026-12-20: "1 bài, có công tắc on off song ngữ"): trang có dòng `//` chỉ chiếu lời chính,
    /// lời dịch vẫn giữ trong tệp để bật lại. Chỉ có nghĩa với bài hát; chỉ ghi khi `true`.
    public var translationHidden: Bool
    /// Cảnh đi kèm (T1.31): Màn LED đổi sang Cảnh này khi bài lên màn, trả lại khi rời bài. Mục chương trình có Cảnh
    /// riêng thì bỏ qua. `nil`: không có. Trường cộng thêm của `schemaVersion` 1: chỉ ghi khi khác `nil`.
    public var lookID: UUID?

    public init(
        schemaVersion: Int = DocumentMigration.currentSchemaVersion, id: UUID = UUID(), kind: PresentationKind,
        title: String, createdAt: Date, modifiedAt: Date, tags: [String] = [], themeID: UUID? = nil,
        song: SongInfo? = nil, groups: [SlideGroup] = [], arrangements: [Arrangement] = [],
        activeArrangementID: UUID? = nil, category: PresentationCategory? = nil, pinned: Bool = false,
        translationHidden: Bool = false, lookID: UUID? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.kind = kind
        self.title = title
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.tags = tags
        self.themeID = themeID
        self.song = song
        self.groups = groups
        self.arrangements = arrangements
        self.activeArrangementID = activeArrangementID
        self.category = kind == .song ? nil : category
        self.pinned = pinned
        self.translationHidden = kind == .song && translationHidden
        self.lookID = lookID
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, id, kind, title, createdAt, modifiedAt, tags, themeID, song, groups, arrangements
        case activeArrangementID, category, pinned, translationHidden, lookID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(PresentationKind.self, forKey: .kind)
        // `category`, `pinned` (T1.26): thiếu, giá trị lạ hay sai kiểu (bản mới hơn ghi, sửa tay) đọc thành
        // `nil` / `false`, bộ vẫn đọc được.
        let rawCategory = (try? container.decodeIfPresent(String.self, forKey: .category)) ?? nil
        self.init(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion),
            id: try container.decode(UUID.self, forKey: .id),
            kind: kind,
            title: try container.decode(String.self, forKey: .title),
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            modifiedAt: try container.decode(Date.self, forKey: .modifiedAt),
            tags: try container.decode([String].self, forKey: .tags),
            themeID: try container.decodeIfPresent(UUID.self, forKey: .themeID),
            song: try container.decodeIfPresent(SongInfo.self, forKey: .song),
            groups: try container.decode([SlideGroup].self, forKey: .groups),
            arrangements: try container.decode([Arrangement].self, forKey: .arrangements),
            activeArrangementID: try container.decodeIfPresent(UUID.self, forKey: .activeArrangementID),
            category: rawCategory.flatMap(PresentationCategory.init(rawValue:)),
            pinned: ((try? container.decodeIfPresent(Bool.self, forKey: .pinned)) ?? nil) ?? false,
            translationHidden: ((try? container.decodeIfPresent(Bool.self, forKey: .translationHidden)) ?? nil)
                ?? false,
            lookID: (try? container.decodeIfPresent(UUID.self, forKey: .lookID)) ?? nil
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(title, forKey: .title)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(modifiedAt, forKey: .modifiedAt)
        try container.encode(tags, forKey: .tags)
        try container.encodeIfPresent(themeID, forKey: .themeID)
        try container.encodeIfPresent(song, forKey: .song)
        try container.encode(groups, forKey: .groups)
        try container.encode(arrangements, forKey: .arrangements)
        try container.encodeIfPresent(activeArrangementID, forKey: .activeArrangementID)
        if kind != .song {
            try container.encodeIfPresent(category, forKey: .category)
        }
        if pinned {
            try container.encode(pinned, forKey: .pinned)
        }
        if kind == .song, translationHidden {
            try container.encode(translationHidden, forKey: .translationHidden)
        }
        try container.encodeIfPresent(lookID, forKey: .lookID)
    }

    /// Bài hát mới: một đoạn "verse 1" có một trang với một phần tử chữ ở ô `body`, một thứ tự hát "Mặc định".
    public static func newSong(title: String, now: Date = Date()) -> Presentation {
        let text = TextElement(slot: .body, text: "")
        let group = SlideGroup(label: GroupLabel(kind: .verse, number: 1), slides: [Slide(elements: [.text(text)])])
        let arrangement = Arrangement(name: UIText.t("Mặc định"), groupIDs: [group.id])
        return Presentation(
            kind: .song, title: title, createdAt: now, modifiedAt: now, song: SongInfo(), groups: [group],
            arrangements: [arrangement], activeArrangementID: arrangement.id
        )
    }

    /// Các đoạn theo thứ tự hát đang chọn, hoặc thứ tự gốc khi không có. Bỏ qua `groupIDs` không tồn tại.
    public func orderedGroups() -> [SlideGroup] {
        orderedGroups(arrangementID: nil)
    }

    /// Các đoạn theo thứ tự hát `arrangementID`; `nil` hoặc không tìm thấy thì dùng thứ tự hát đang chọn,
    /// rồi tới thứ tự gốc. Bỏ qua `groupIDs` không tồn tại.
    public func orderedGroups(arrangementID: UUID?) -> [SlideGroup] {
        if arrangementID == Arrangement.originalOrderID {
            return groups
        }
        let requested = arrangements.first(where: { $0.id == arrangementID })
        guard let arrangement = requested ?? arrangements.first(where: { $0.id == activeArrangementID }) else {
            return groups
        }
        var byID: [UUID: SlideGroup] = [:]
        for group in groups {
            byID[group.id] = group
        }
        return arrangement.groupIDs.compactMap { byID[$0] }
    }

    /// Thứ tự hát `arrangementID` (như ``orderedGroups(arrangementID:)``) khác trang gốc: có đoạn lặp, bỏ hay đổi chỗ.
    public func hasCustomOrder(arrangementID: UUID?) -> Bool {
        orderedGroups(arrangementID: arrangementID).map(\.id) != groups.map(\.id)
    }

    /// Mã thứ tự hát mà `arrangementID` trỏ tới khi sửa: đúng mã nếu còn, không thì thứ tự đang chọn; `nil` khi bài
    /// chưa có thứ tự nào (sửa sẽ tạo "Mặc định"). Trang gốc (``Arrangement/originalOrderID``) cũng về thứ tự đang chọn.
    public func resolvedArrangementID(_ arrangementID: UUID?) -> UUID? {
        if let arrangementID, arrangements.contains(where: { $0.id == arrangementID }) {
            return arrangementID
        }
        return arrangements.first(where: { $0.id == activeArrangementID })?.id ?? arrangements.first?.id
    }
}
