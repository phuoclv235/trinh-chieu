import Foundation

/// Bố cục sân khấu đã lưu có tên (TZ.10): gọi lại một chạm, gắn được vào mục chương trình như "Cảnh khi vào mục".
///
/// Người dự được nhớ theo **tên hiện** (vào lại phòng là mã mới), nên một bố cục lưu hôm nay vẫn dùng được cho
/// buổi nhóm sau với cùng những người đó. Người có tên trong bố cục mà chưa vào phòng thì chỗ của họ được giữ: vào
/// sau vẫn về đúng chỗ, đúng ẩn hiện.
public struct StagePreset: Sendable, Hashable, Codable, Identifiable {
    public static let maxNameLength = 80
    /// Số tên tối đa mỗi danh sách (thứ tự, ẩn); thừa thì cắt.
    public static let maxNames = 200

    public var id: UUID
    public var name: String
    public var layout: StageLayoutKind
    public var stripEdge: StageStripEdge
    /// Tên hiện theo thứ tự người trực đã sắp.
    public var order: [String]
    public var hidden: [String]
    /// Người được tiêu điểm, theo thứ tự chọn (tối đa ``StageState/maxSideBySide``).
    public var spotlit: [String]
    public var hidesNoVideo: Bool
    /// Hàng thẻ tên người tắt camera ở Lưới (``StageState/rowsNoVideo``). Thiếu trong tệp là bật (mặc định); chỉ ghi
    /// khi tắt ("Trong lưới").
    public var rowsNoVideo: Bool
    public var followsSpeaker: Bool
    /// Tên hiện người trực đặt, theo tên Zoom (``StageState/displayNames``).
    public var displayNames: [String: String]
    /// Chuyển động và dáng ô lúc lưu; `nil` (bố cục lưu từ bản cũ) thì gọi lại không đổi chuyển động đang dùng.
    public var motion: StageMotion?

    public init(
        id: UUID = UUID(), name: String, layout: StageLayoutKind = .grid, stripEdge: StageStripEdge = .bottom,
        order: [String] = [], hidden: [String] = [], spotlit: [String] = [], hidesNoVideo: Bool = false,
        followsSpeaker: Bool = false, displayNames: [String: String] = [:], motion: StageMotion? = nil,
        rowsNoVideo: Bool = true
    ) {
        self.id = id
        self.name = Self.normalizedName(name) ?? UIText.t("Bố cục sân khấu")
        self.layout = layout
        self.stripEdge = stripEdge
        self.order = Self.cleaned(order, limit: Self.maxNames)
        self.hidden = Self.cleaned(hidden, limit: Self.maxNames)
        self.spotlit = Self.cleaned(spotlit, limit: StageState.maxSideBySide)
        self.hidesNoVideo = hidesNoVideo
        self.rowsNoVideo = rowsNoVideo
        self.followsSpeaker = followsSpeaker
        self.displayNames = Self.cleaned(displayNames)
        self.motion = motion
    }

    /// Tên đã làm sạch; rỗng thì `nil`.
    public static func normalizedName(_ name: String) -> String? {
        let cleaned = InputSource.cleanName(name)
        guard !cleaned.isEmpty else {
            return nil
        }
        return String(cleaned.prefix(maxNameLength))
    }

    /// Tên hiện: bỏ cặp rỗng hoặc trùng tên Zoom, tối đa ``maxNames`` cặp (giữ theo thứ tự tên Zoom).
    static func cleaned(_ names: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (zoomName, shown) in names.sorted(by: { $0.key < $1.key }) {
            let key = String(InputSource.cleanName(zoomName).prefix(ZoomParticipant.maxNameLength))
            let value = String(InputSource.cleanName(shown).prefix(ZoomParticipant.maxNameLength))
            guard !key.isEmpty, !value.isEmpty, key != value else {
                continue
            }
            result[key] = value
            if result.count == maxNames {
                break
            }
        }
        return result
    }

    /// Bỏ tên rỗng, tên trùng (giữ tên đầu), cắt còn `limit`.
    static func cleaned(_ names: [String], limit: Int) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for name in names {
            let cleaned = String(InputSource.cleanName(name).prefix(ZoomParticipant.maxNameLength))
            guard !cleaned.isEmpty, seen.insert(cleaned).inserted else {
                continue
            }
            result.append(cleaned)
            if result.count == limit {
                break
            }
        }
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case layout
        case stripEdge
        case order
        case hidden
        case spotlit
        case hidesNoVideo
        case rowsNoVideo
        case followsSpeaker
        case displayNames
        case motion
    }

    /// Giải mã khoan dung: chỉ `id` bắt buộc; bố cục lạ (do bản mới hơn thêm) về Lưới, danh sách hỏng thành rỗng.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: (try? container.decodeIfPresent(String.self, forKey: .name)) ?? "",
            layout: (try? container.decodeIfPresent(StageLayoutKind.self, forKey: .layout)) ?? .grid,
            stripEdge: (try? container.decodeIfPresent(StageStripEdge.self, forKey: .stripEdge)) ?? .bottom,
            order: (try? container.decodeIfPresent([String].self, forKey: .order)) ?? [],
            hidden: (try? container.decodeIfPresent([String].self, forKey: .hidden)) ?? [],
            spotlit: (try? container.decodeIfPresent([String].self, forKey: .spotlit)) ?? [],
            hidesNoVideo: (try? container.decodeIfPresent(Bool.self, forKey: .hidesNoVideo)) ?? false,
            followsSpeaker: (try? container.decodeIfPresent(Bool.self, forKey: .followsSpeaker)) ?? false,
            displayNames: (try? container.decodeIfPresent([String: String].self, forKey: .displayNames)) ?? [:],
            motion: (try? container.decodeIfPresent(StageMotion.self, forKey: .motion)) ?? nil,
            rowsNoVideo: (try? container.decodeIfPresent(Bool.self, forKey: .rowsNoVideo)) ?? true)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(layout, forKey: .layout)
        try container.encode(stripEdge, forKey: .stripEdge)
        try container.encode(order, forKey: .order)
        try container.encode(hidden, forKey: .hidden)
        try container.encode(spotlit, forKey: .spotlit)
        try container.encode(hidesNoVideo, forKey: .hidesNoVideo)
        if !rowsNoVideo {
            try container.encode(rowsNoVideo, forKey: .rowsNoVideo)
        }
        try container.encode(followsSpeaker, forKey: .followsSpeaker)
        if !displayNames.isEmpty {
            try container.encode(displayNames, forKey: .displayNames)
        }
        try container.encodeIfPresent(motion, forKey: .motion)
    }
}

/// Mọi Bố cục sân khấu của thư viện, một tệp `stage-presets.json` ở gốc thư viện (`docs/dinh-dang-tep.md` mục 19).
/// Mã trùng giữ bố cục đầu; tên trùng thì thêm số; tối đa ``maxPresets``.
public struct StagePresetBook: Sendable, Hashable, Codable {
    public static let maxPresets = 50

    public var schemaVersion: Int
    public private(set) var presets: [StagePreset]

    public init(schemaVersion: Int = DocumentMigration.currentSchemaVersion, presets: [StagePreset] = []) {
        self.schemaVersion = schemaVersion
        self.presets = Self.normalized(presets)
    }

    public subscript(id: UUID) -> StagePreset? {
        presets.first { $0.id == id }
    }

    /// Thêm mới hoặc thay bố cục cùng mã. Đủ ``maxPresets`` thì không thêm mới và trả `false`. Tên trùng bố cục khác
    /// thì thêm số ("Phỏng vấn 2").
    @discardableResult
    public mutating func save(_ preset: StagePreset) -> Bool {
        var preset = preset
        preset.name = uniqueName(preset.name, excluding: preset.id)
        if let index = presets.firstIndex(where: { $0.id == preset.id }) {
            presets[index] = preset
            return true
        }
        guard presets.count < Self.maxPresets else {
            return false
        }
        presets.append(preset)
        return true
    }

    public mutating func remove(_ id: UUID) {
        presets.removeAll { $0.id == id }
    }

    /// Đưa bố cục tới vị trí `index` (kẹp vào khoảng hợp lệ).
    public mutating func move(_ id: UUID, to index: Int) {
        guard let from = presets.firstIndex(where: { $0.id == id }) else {
            return
        }
        let preset = presets.remove(at: from)
        presets.insert(preset, at: min(max(index, 0), presets.count))
    }

    func uniqueName(_ name: String, excluding id: UUID?) -> String {
        let taken = Set(presets.filter { $0.id != id }.map(\.name))
        guard taken.contains(name) else {
            return name
        }
        var number = 2
        while true {
            let suffix = " \(number)"
            let candidate = String(name.prefix(StagePreset.maxNameLength - suffix.count)) + suffix
            if !taken.contains(candidate) {
                return candidate
            }
            number += 1
        }
    }

    static func normalized(_ presets: [StagePreset]) -> [StagePreset] {
        var book: [StagePreset] = []
        var ids: Set<UUID> = []
        for preset in presets where ids.insert(preset.id).inserted && book.count < maxPresets {
            var preset = preset
            let taken = Set(book.map(\.name))
            if taken.contains(preset.name) {
                preset.name = StagePresetBook(presets: book).uniqueName(preset.name, excluding: nil)
            }
            book.append(preset)
        }
        return book
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case presets
    }

    /// Bố cục hỏng thì bỏ riêng bố cục đó, phần còn lại vẫn đọc.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? container.decodeIfPresent([Lossy].self, forKey: .presets)) ?? []
        self.init(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion), presets: raw.compactMap(\.value))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(presets, forKey: .presets)
    }

    private struct Lossy: Decodable {
        var value: StagePreset?

        init(from decoder: any Decoder) throws {
            value = try? StagePreset(from: decoder)
        }
    }
}

extension StageState {
    /// Chụp cách xếp hiện tại thành một Bố cục sân khấu (theo tên hiện; người không có tên thì không nhớ được).
    public func preset(id: UUID = UUID(), name: String) -> StagePreset {
        func names(_ ids: [StageTileID]) -> [String] {
            ids.compactMap { members[$0]?.name }
        }
        return StagePreset(
            id: id, name: name, layout: layout, stripEdge: stripEdge, order: names(order),
            hidden: names(order.filter(hidden.contains)), spotlit: names(spotlit), hidesNoVideo: hidesNoVideo,
            followsSpeaker: followsSpeaker, displayNames: displayNames, rowsNoVideo: rowsNoVideo)
    }
}
