import Foundation

/// Mục tiêu đề trong chương trình (không lên màn được).
public struct PlanHeaderItem: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var title: String
    public var plannedDuration: Double?

    public init(id: UUID = UUID(), title: String, plannedDuration: Double? = nil) {
        self.id = id
        self.title = title
        self.plannedDuration = plannedDuration
    }
}

/// Nhạc gắn với một mục chương trình (T1.18): nhạc đệm hoặc bài thu sẵn.
public struct PlanItemAudio: Sendable, Hashable, Codable {
    public var mediaID: MediaID
    /// Tự phát khi mục lên màn, mờ dần khi rời mục. Mặc định tắt: tiếng bật bất ngờ giữa buổi nhóm tệ hơn phải bấm.
    public var autoPlay: Bool
    public var loop: Bool

    public init(mediaID: MediaID, autoPlay: Bool = false, loop: Bool = false) {
        self.mediaID = mediaID
        self.autoPlay = autoPlay
        self.loop = loop
    }
}

/// Mục đang chiếu làm gì khi tới giờ bắt đầu của chương trình (TD.6, Vòng trước giờ nhóm).
public enum PlannedStartBehavior: String, Sendable, Hashable, Codable, CaseIterable {
    /// Vòng chạy tiếp, màn điều khiển báo "Đã tới giờ nhóm". Không gì tự đổi trên đầu ra.
    case wait
    /// Huỷ tự sang trang, nhạc mờ dần, hình giữ nguyên.
    case stop
    /// Sang mục kế tiếp của chương trình, như bấm tay.
    case goNext
}

/// Mục bộ trình chiếu. `themeID` đè mẫu của bộ chỉ trong chương trình này.
public struct PlanPresentationItem: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var presentationID: UUID
    public var arrangementID: UUID?
    public var themeID: UUID?
    public var plannedDuration: Double?
    /// Nhạc của mục (T1.18). Thiếu là không có nhạc.
    public var audio: PlanItemAudio?
    /// Khi tới giờ bắt đầu của chương trình mà mục này đang chiếu (TD.6). Thiếu là mục thường. Trường tuỳ chọn:
    /// tệp cũ đọc và ghi lại y nguyên; giá trị lạ (bản Hệ thống mới hơn ghi) đọc thành `nil`.
    public var atPlannedStart: PlannedStartBehavior?
    /// Cảnh đầu ra chính khi vào mục (Phuoc 2026-12-02). Thiếu là giữ cảnh đang chiếu. Trường tuỳ chọn: tệp cũ
    /// đọc và ghi lại y nguyên.
    public var lookID: UUID?

    public init(
        id: UUID = UUID(), presentationID: UUID, arrangementID: UUID? = nil, themeID: UUID? = nil,
        plannedDuration: Double? = nil, audio: PlanItemAudio? = nil, atPlannedStart: PlannedStartBehavior? = nil,
        lookID: UUID? = nil
    ) {
        self.id = id
        self.presentationID = presentationID
        self.arrangementID = arrangementID
        self.themeID = themeID
        self.plannedDuration = plannedDuration
        self.audio = audio
        self.atPlannedStart = atPlannedStart
        self.lookID = lookID
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case presentationID
        case arrangementID
        case themeID
        case plannedDuration
        case audio
        case atPlannedStart
        case lookID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        presentationID = try container.decode(UUID.self, forKey: .presentationID)
        arrangementID = try container.decodeIfPresent(UUID.self, forKey: .arrangementID)
        themeID = try container.decodeIfPresent(UUID.self, forKey: .themeID)
        plannedDuration = try container.decodeIfPresent(Double.self, forKey: .plannedDuration)
        audio = try container.decodeIfPresent(PlanItemAudio.self, forKey: .audio)
        atPlannedStart = (try? container.decodeIfPresent(PlannedStartBehavior.self, forKey: .atPlannedStart)) ?? nil
        lookID = (try? container.decodeIfPresent(UUID.self, forKey: .lookID)) ?? nil
    }
}

/// Mục Kinh Thánh.
public struct PlanScriptureItem: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    /// Địa chỉ câu, ví dụ "Giăng 3:16-18".
    public var reference: String
    /// Mã bản dịch, ví dụ "vi1925".
    public var translation: String
    public var themeID: UUID?
    public var plannedDuration: Double?
    /// Nhạc của mục (T1.18). Thiếu là không có nhạc.
    public var audio: PlanItemAudio?
    /// Cảnh đầu ra chính khi vào mục. Thiếu là giữ cảnh đang chiếu.
    public var lookID: UUID?

    public init(
        id: UUID = UUID(), reference: String, translation: String, themeID: UUID? = nil,
        plannedDuration: Double? = nil, audio: PlanItemAudio? = nil, lookID: UUID? = nil
    ) {
        self.id = id
        self.reference = reference
        self.translation = translation
        self.themeID = themeID
        self.plannedDuration = plannedDuration
        self.audio = audio
        self.lookID = lookID
    }
}

/// Mục media.
public struct PlanMediaItem: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var mediaID: MediaID
    public var plannedDuration: Double?
    /// Nhạc của mục (T1.18). Thiếu là không có nhạc.
    public var audio: PlanItemAudio?
    /// Cảnh đầu ra chính khi vào mục. Thiếu là giữ cảnh đang chiếu.
    public var lookID: UUID?
    /// Lớp chiếu media khi bấm mục (Nền, Clip, Lớp phủ; Phuoc 2026-12-03): media ghim vào lớp đó, trang chữ đang chiếu
    /// giữ nguyên. Thiếu là chiếu thay trang (toàn màn) như trước. Trường thêm sau: tệp cũ không có vẫn đọc được.
    public var layer: LayerKind?

    public init(
        id: UUID = UUID(), mediaID: MediaID, plannedDuration: Double? = nil, audio: PlanItemAudio? = nil,
        lookID: UUID? = nil, layer: LayerKind? = nil
    ) {
        self.id = id
        self.mediaID = mediaID
        self.plannedDuration = plannedDuration
        self.audio = audio
        self.lookID = lookID
        self.layer = layer
    }
}

/// Mục ghi chú cho người điều khiển (không lên màn được).
public struct PlanNoteItem: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var text: String
    public var plannedDuration: Double?

    public init(id: UUID = UUID(), text: String, plannedDuration: Double? = nil) {
        self.id = id
        self.text = text
        self.plannedDuration = plannedDuration
    }
}

/// Một mục trong chương trình buổi nhóm. Mã hoá JSON với khoá phân biệt `"type"`.
public enum ServicePlanItem: Sendable, Hashable, Codable, Identifiable {
    case header(PlanHeaderItem)
    case presentation(PlanPresentationItem)
    case scripture(PlanScriptureItem)
    case media(PlanMediaItem)
    case note(PlanNoteItem)

    public var id: UUID {
        switch self {
        case .header(let item):
            return item.id
        case .presentation(let item):
            return item.id
        case .scripture(let item):
            return item.id
        case .media(let item):
            return item.id
        case .note(let item):
            return item.id
        }
    }

    /// Thời lượng dự kiến, tính bằng giây.
    public var plannedDuration: Double? {
        switch self {
        case .header(let item):
            return item.plannedDuration
        case .presentation(let item):
            return item.plannedDuration
        case .scripture(let item):
            return item.plannedDuration
        case .media(let item):
            return item.plannedDuration
        case .note(let item):
            return item.plannedDuration
        }
    }

    /// Nhạc của mục. `header` và `note` không mang nhạc.
    public var audio: PlanItemAudio? {
        switch self {
        case .presentation(let item):
            return item.audio
        case .scripture(let item):
            return item.audio
        case .media(let item):
            return item.audio
        case .header, .note:
            return nil
        }
    }

    /// Cảnh đầu ra chính khi vào mục; `nil` là giữ cảnh đang chiếu. `header` và `note` không mang cảnh.
    public var lookID: UUID? {
        get {
            switch self {
            case .presentation(let item):
                return item.lookID
            case .scripture(let item):
                return item.lookID
            case .media(let item):
                return item.lookID
            case .header, .note:
                return nil
            }
        }
        set {
            switch self {
            case .presentation(var item):
                item.lookID = newValue
                self = .presentation(item)
            case .scripture(var item):
                item.lookID = newValue
                self = .scripture(item)
            case .media(var item):
                item.lookID = newValue
                self = .media(item)
            case .header, .note:
                break
            }
        }
    }

    /// `header` và `note` không lên màn được.
    public var isLiveable: Bool {
        switch self {
        case .header, .note:
            return false
        case .presentation, .scripture, .media:
            return true
        }
    }

    private enum TypeKey: String, CodingKey {
        case type
    }

    private enum Kind: String, Codable {
        case header
        case presentation
        case scripture
        case media
        case note
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: TypeKey.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .header:
            self = .header(try PlanHeaderItem(from: decoder))
        case .presentation:
            self = .presentation(try PlanPresentationItem(from: decoder))
        case .scripture:
            self = .scripture(try PlanScriptureItem(from: decoder))
        case .media:
            self = .media(try PlanMediaItem(from: decoder))
        case .note:
            self = .note(try PlanNoteItem(from: decoder))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: TypeKey.self)
        switch self {
        case .header(let item):
            try container.encode(Kind.header, forKey: .type)
            try item.encode(to: encoder)
        case .presentation(let item):
            try container.encode(Kind.presentation, forKey: .type)
            try item.encode(to: encoder)
        case .scripture(let item):
            try container.encode(Kind.scripture, forKey: .type)
            try item.encode(to: encoder)
        case .media(let item):
            try container.encode(Kind.media, forKey: .type)
            try item.encode(to: encoder)
        case .note(let item):
            try container.encode(Kind.note, forKey: .type)
            try item.encode(to: encoder)
        }
    }
}

/// Chương trình buổi nhóm.
public struct ServicePlan: Sendable, Hashable, Codable, Identifiable {
    public var schemaVersion: Int
    public var id: UUID
    public var title: String
    /// Ngày nhóm dạng `yyyy-MM-dd`.
    public var date: String
    /// Giờ bắt đầu dự kiến dạng `HH:mm`.
    public var plannedStart: String?
    public var items: [ServicePlanItem]

    public init(
        schemaVersion: Int = DocumentMigration.currentSchemaVersion, id: UUID = UUID(), title: String, date: String,
        plannedStart: String? = nil, items: [ServicePlanItem] = []
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.title = title
        self.date = date
        self.plannedStart = plannedStart
        self.items = items
    }
}
