import Foundation

// Tệp nguy hiểm: định dạng tệp chương trình (docs/dinh-dang-tep.md). Trường thêm sau phải tuỳ chọn, tệp cũ đọc và ghi
// lại y nguyên.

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
    /// Hành động khi vào mục (TD.9). Thiếu là rỗng; tệp không có trường này đọc và ghi lại y nguyên.
    public var entryActions: [SlideAction] {
        didSet { entryActions = SlideAction.normalizedForItem(entryActions).actions }
    }
    /// Rời mục thì trả lại những gì mục đã đổi (TD.9). `nil`: trả lại khi mục có ``entryActions``.
    public var restoreOnLeave: Bool?
    /// Chiếu theo thứ tự hát (Phuoc 2026-12-30): `false` là lưới và trang kế chỉ đi qua trang gốc, mỗi đoạn một lần;
    /// `true` là nhân bản đoạn theo thứ tự hát. `nil` (tệp cũ, chưa có trường này): bật khi thứ tự của mục khác trang
    /// gốc, để chương trình đã soạn chiếu y như trước. Mục mới tạo: bật khi tạo kèm mã thứ tự hát (bài đang xem theo thứ
    /// tự ở Thư viện thả vào chương trình), không thì `false`. Đọc qua ``followsArrangement(in:)``.
    public var followsArrangement: Bool?

    public init(
        id: UUID = UUID(), presentationID: UUID, arrangementID: UUID? = nil, themeID: UUID? = nil,
        plannedDuration: Double? = nil, audio: PlanItemAudio? = nil, atPlannedStart: PlannedStartBehavior? = nil,
        lookID: UUID? = nil, entryActions: [SlideAction] = [], restoreOnLeave: Bool? = nil,
        followsArrangement: Bool? = nil
    ) {
        self.id = id
        self.presentationID = presentationID
        self.followsArrangement = followsArrangement ?? (arrangementID != nil)
        // Nguồn xem trang gốc từ thư viện thả vào chương trình: mục không trỏ thứ tự nào, tắt chiếu theo thứ tự.
        if arrangementID == Arrangement.originalOrderID {
            self.arrangementID = nil
            self.followsArrangement = false
        } else {
            self.arrangementID = arrangementID
        }
        self.themeID = themeID
        self.plannedDuration = plannedDuration
        self.audio = audio
        self.atPlannedStart = atPlannedStart
        self.lookID = lookID
        self.entryActions = SlideAction.normalizedForItem(entryActions).actions
        self.restoreOnLeave = restoreOnLeave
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
        case entryActions
        case restoreOnLeave
        case followsArrangement
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        followsArrangement = (try? container.decodeIfPresent(Bool.self, forKey: .followsArrangement)) ?? nil
        id = try container.decode(UUID.self, forKey: .id)
        presentationID = try container.decode(UUID.self, forKey: .presentationID)
        arrangementID = try container.decodeIfPresent(UUID.self, forKey: .arrangementID)
        themeID = try container.decodeIfPresent(UUID.self, forKey: .themeID)
        plannedDuration = try container.decodeIfPresent(Double.self, forKey: .plannedDuration)
        audio = try container.decodeIfPresent(PlanItemAudio.self, forKey: .audio)
        atPlannedStart = (try? container.decodeIfPresent(PlannedStartBehavior.self, forKey: .atPlannedStart)) ?? nil
        lookID = (try? container.decodeIfPresent(UUID.self, forKey: .lookID)) ?? nil
        entryActions = PlanItemActionsCoding.decode(container, forKey: .entryActions)
        restoreOnLeave = (try? container.decodeIfPresent(Bool.self, forKey: .restoreOnLeave)) ?? nil
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(presentationID, forKey: .presentationID)
        try container.encodeIfPresent(arrangementID, forKey: .arrangementID)
        try container.encodeIfPresent(themeID, forKey: .themeID)
        try container.encodeIfPresent(plannedDuration, forKey: .plannedDuration)
        try container.encodeIfPresent(audio, forKey: .audio)
        try container.encodeIfPresent(atPlannedStart, forKey: .atPlannedStart)
        try container.encodeIfPresent(lookID, forKey: .lookID)
        try PlanItemActionsCoding.encode(entryActions, restoreOnLeave, into: &container, .entryActions, .restoreOnLeave)
        try container.encodeIfPresent(followsArrangement, forKey: .followsArrangement)
    }

    /// Mục có chiếu theo thứ tự hát không: theo ``followsArrangement``; tệp cũ chưa có trường thì bật khi thứ tự của
    /// mục khác trang gốc.
    public func followsArrangement(in presentation: Presentation) -> Bool {
        followsArrangement ?? presentation.hasCustomOrder(arrangementID: arrangementID)
    }

    /// Thứ tự dùng để dựng chuỗi trang của mục: thứ tự hát của mục khi bật, trang gốc khi tắt.
    public func sequenceArrangementID(in presentation: Presentation) -> UUID? {
        followsArrangement(in: presentation) ? arrangementID : Arrangement.originalOrderID
    }
}

/// Đọc, ghi ``PlanPresentationItem/entryActions`` và `restoreOnLeave` chung cho ba kiểu mục (TD.9).
enum PlanItemActionsCoding {
    /// Phần tử hỏng hoặc kiểu lạ (bản mới hơn ghi) bị bỏ từng cái; trường sai kiểu thì rỗng, mục vẫn đọc được.
    static func decode<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, forKey key: Key) -> [SlideAction] {
        let raw = (try? container.decodeIfPresent([LossyAction].self, forKey: key)) ?? nil
        return SlideAction.normalizedForItem((raw ?? []).compactMap(\.value)).actions
    }

    /// Chỉ ghi khi có: tệp cũ ghi lại y nguyên.
    static func encode<Key: CodingKey>(
        _ actions: [SlideAction], _ restore: Bool?, into container: inout KeyedEncodingContainer<Key>,
        _ actionsKey: Key, _ restoreKey: Key
    ) throws {
        if !actions.isEmpty {
            try container.encode(actions, forKey: actionsKey)
        }
        try container.encodeIfPresent(restore, forKey: restoreKey)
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
    /// Hành động khi vào mục (TD.9), như ``PlanPresentationItem/entryActions``.
    public var entryActions: [SlideAction] {
        didSet { entryActions = SlideAction.normalizedForItem(entryActions).actions }
    }
    /// Như ``PlanPresentationItem/restoreOnLeave``.
    public var restoreOnLeave: Bool?

    public init(
        id: UUID = UUID(), reference: String, translation: String, themeID: UUID? = nil,
        plannedDuration: Double? = nil, audio: PlanItemAudio? = nil, lookID: UUID? = nil,
        entryActions: [SlideAction] = [], restoreOnLeave: Bool? = nil
    ) {
        self.id = id
        self.reference = reference
        self.translation = translation
        self.themeID = themeID
        self.plannedDuration = plannedDuration
        self.audio = audio
        self.lookID = lookID
        self.entryActions = SlideAction.normalizedForItem(entryActions).actions
        self.restoreOnLeave = restoreOnLeave
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case reference
        case translation
        case themeID
        case plannedDuration
        case audio
        case lookID
        case entryActions
        case restoreOnLeave
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        reference = try container.decode(String.self, forKey: .reference)
        translation = try container.decode(String.self, forKey: .translation)
        themeID = try container.decodeIfPresent(UUID.self, forKey: .themeID)
        plannedDuration = try container.decodeIfPresent(Double.self, forKey: .plannedDuration)
        audio = try container.decodeIfPresent(PlanItemAudio.self, forKey: .audio)
        lookID = try container.decodeIfPresent(UUID.self, forKey: .lookID)
        entryActions = PlanItemActionsCoding.decode(container, forKey: .entryActions)
        restoreOnLeave = (try? container.decodeIfPresent(Bool.self, forKey: .restoreOnLeave)) ?? nil
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(reference, forKey: .reference)
        try container.encode(translation, forKey: .translation)
        try container.encodeIfPresent(themeID, forKey: .themeID)
        try container.encodeIfPresent(plannedDuration, forKey: .plannedDuration)
        try container.encodeIfPresent(audio, forKey: .audio)
        try container.encodeIfPresent(lookID, forKey: .lookID)
        try PlanItemActionsCoding.encode(entryActions, restoreOnLeave, into: &container, .entryActions, .restoreOnLeave)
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
    /// Hành động khi vào mục (TD.9), như ``PlanPresentationItem/entryActions``.
    public var entryActions: [SlideAction] {
        didSet { entryActions = SlideAction.normalizedForItem(entryActions).actions }
    }
    /// Như ``PlanPresentationItem/restoreOnLeave``. Mục có lớp chiếu riêng (``layer``) không thay trang đang chiếu nên
    /// không có lúc rời mục: không trả lại.
    public var restoreOnLeave: Bool?
    /// Khi phát hết (T1.19 PR 3b): `true` là "Sang mục kế" khi video của mục chạy tới cuối; thiếu hay `false` là "Dừng
    /// ở khung cuối" như trước. Chỉ áp cho mục chiếu thay trang (không có ``layer``) và media là video. Chỉ ghi ra JSON
    /// khi là `true`: tệp cũ đọc và ghi lại y nguyên.
    public var advanceOnEnd: Bool?
    /// Tên riêng của mục trong chương trình (Phuoc 2026-12-20 "Cho phép đổi tên để dễ theo dõi rundown"). Thiếu hay rỗng
    /// là dùng tên tệp media. Chỉ đổi tên trong chương trình này, tệp media giữ nguyên. Trường thêm sau, tuỳ chọn: tệp
    /// cũ đọc và ghi lại y nguyên.
    public var title: String?

    public init(
        id: UUID = UUID(), mediaID: MediaID, plannedDuration: Double? = nil, audio: PlanItemAudio? = nil,
        lookID: UUID? = nil, layer: LayerKind? = nil, entryActions: [SlideAction] = [], restoreOnLeave: Bool? = nil,
        advanceOnEnd: Bool? = nil, title: String? = nil
    ) {
        self.id = id
        self.mediaID = mediaID
        self.title = title
        self.plannedDuration = plannedDuration
        self.audio = audio
        self.lookID = lookID
        self.layer = layer
        self.entryActions = SlideAction.normalizedForItem(entryActions).actions
        self.restoreOnLeave = restoreOnLeave
        self.advanceOnEnd = advanceOnEnd
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case mediaID
        case plannedDuration
        case audio
        case lookID
        case layer
        case entryActions
        case restoreOnLeave
        case advanceOnEnd
        case title
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        mediaID = try container.decode(MediaID.self, forKey: .mediaID)
        title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? nil
        plannedDuration = try container.decodeIfPresent(Double.self, forKey: .plannedDuration)
        audio = try container.decodeIfPresent(PlanItemAudio.self, forKey: .audio)
        lookID = try container.decodeIfPresent(UUID.self, forKey: .lookID)
        layer = try container.decodeIfPresent(LayerKind.self, forKey: .layer)
        entryActions = PlanItemActionsCoding.decode(container, forKey: .entryActions)
        restoreOnLeave = (try? container.decodeIfPresent(Bool.self, forKey: .restoreOnLeave)) ?? nil
        advanceOnEnd = (try? container.decodeIfPresent(Bool.self, forKey: .advanceOnEnd)) ?? nil
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(mediaID, forKey: .mediaID)
        try container.encodeIfPresent(plannedDuration, forKey: .plannedDuration)
        try container.encodeIfPresent(audio, forKey: .audio)
        try container.encodeIfPresent(lookID, forKey: .lookID)
        try container.encodeIfPresent(layer, forKey: .layer)
        try PlanItemActionsCoding.encode(entryActions, restoreOnLeave, into: &container, .entryActions, .restoreOnLeave)
        if advanceOnEnd == true {
            try container.encode(true, forKey: .advanceOnEnd)
        }
        if let title, !title.isEmpty {
            try container.encode(title, forKey: .title)
        }
    }

    /// Tên hiển thị: tên riêng nếu có, không thì `fallback` (tên tệp).
    public func displayTitle(fallback: String) -> String {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? fallback : trimmed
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

    /// Nhạc của mục. `header` và `note` không mang nhạc; gán cho chúng thì bỏ qua.
    public var audio: PlanItemAudio? {
        get {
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
        set {
            switch self {
            case .presentation(var item):
                item.audio = newValue
                self = .presentation(item)
            case .scripture(var item):
                item.audio = newValue
                self = .scripture(item)
            case .media(var item):
                item.audio = newValue
                self = .media(item)
            case .header, .note:
                break
            }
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

    /// Hành động khi vào mục (TD.9). `header` và `note` không mang hành động; gán cho chúng thì bỏ qua.
    public var entryActions: [SlideAction] {
        get {
            switch self {
            case .presentation(let item):
                return item.entryActions
            case .scripture(let item):
                return item.entryActions
            case .media(let item):
                return item.entryActions
            case .header, .note:
                return []
            }
        }
        set {
            switch self {
            case .presentation(var item):
                item.entryActions = newValue
                self = .presentation(item)
            case .scripture(var item):
                item.entryActions = newValue
                self = .scripture(item)
            case .media(var item):
                item.entryActions = newValue
                self = .media(item)
            case .header, .note:
                break
            }
        }
    }

    /// Giá trị lưu trong tệp của "Trả lại như trước khi rời mục" (TD.9). Dùng ``restoresOnLeave`` để biết có trả
    /// lại không.
    public var restoreOnLeave: Bool? {
        get {
            switch self {
            case .presentation(let item):
                return item.restoreOnLeave
            case .scripture(let item):
                return item.restoreOnLeave
            case .media(let item):
                return item.restoreOnLeave
            case .header, .note:
                return nil
            }
        }
        set {
            switch self {
            case .presentation(var item):
                item.restoreOnLeave = newValue
                self = .presentation(item)
            case .scripture(var item):
                item.restoreOnLeave = newValue
                self = .scripture(item)
            case .media(var item):
                item.restoreOnLeave = newValue
                self = .media(item)
            case .header, .note:
                break
            }
        }
    }

    /// Rời mục thì trả lại những gì mục đã đổi (TD.9): giá trị trong tệp; thiếu thì trả lại khi mục có hành động.
    /// Mục cũ chỉ có ``lookID`` giữ cách chạy trước TD.9 (không trả).
    public var restoresOnLeave: Bool {
        restoreOnLeave ?? !entryActions.isEmpty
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
