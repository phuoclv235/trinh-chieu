import Foundation

// Tệp nguy hiểm: định dạng tệp (`media-playlists/<uuid>.json`; docs/dinh-dang-tep.md mục 17).

/// Ngăn của một danh sách phát (từ 2026-12-29, ``MediaPlaylistSplit``; trước đó là lớp mặc định của công tắc "Bấm để
/// lên" T1.21). `nil` trong ``MediaPlaylist/defaultLayer`` là danh sách rỗng chưa có ngăn.
public enum PlaylistLayer: String, Sendable, Hashable, Codable, CaseIterable {
    case background
    case clip
    case overlay
    case audio
}

/// Khi phát hết theo danh sách (T1.21): việc làm khi một media của danh sách chạy tới cuối.
public enum PlaylistEndBehavior: String, Sendable, Hashable, Codable, CaseIterable {
    /// Theo từng media (``MediaAssetInfo/effectiveEndAction``, T1.19).
    case perMedia
    /// Phát tiếp mục kế trong danh sách; hết danh sách thì dừng theo media cuối.
    case playNext
    /// Lặp cả danh sách: hết mục cuối quay lại mục đầu.
    case loopAll

    /// Mặc định theo lớp: danh sách Âm thanh phát tiếp mục kế (danh sách phát có tên mà T1.18 để lại), còn lại theo
    /// từng media.
    public static func suggested(for layer: PlaylistLayer?) -> PlaylistEndBehavior {
        layer == .audio ? .playNext : .perMedia
    }
}

/// Danh sách phát của khung Media (T1.21): tên, thứ tự và các media của một ngăn (``defaultLayer``, 2026-12-29). Một media nằm trong nhiều danh sách
/// được; xoá danh sách không xoá media. Mục trỏ tới media đã xoá vẫn giữ chỗ (khôi phục media thì hiện lại), khung
/// Media hiện "Thiếu tệp" và phát tiếp thì bỏ qua.
///
/// Giải mã khoan dung: lớp hay Khi phát hết lạ (bản Hệ thống mới hơn ghi) thành mặc định; mục hỏng, trùng hay quá
/// ``maxItems`` bị bỏ từng mục.
public struct MediaPlaylist: Sendable, Hashable, Codable, Identifiable {
    /// Tối đa mục mỗi danh sách.
    public static let maxItems = 500
    /// Tên dài tối đa (ký tự).
    public static let maxNameLength = 60

    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    /// Ngăn của danh sách; `nil`: chưa có ngăn (hiện ở mọi ngăn, ``MediaPlaylistSplit/belongs(_:to:)``).
    public var defaultLayer: PlaylistLayer?
    public var endBehavior: PlaylistEndBehavior
    public private(set) var items: [MediaID]

    public init(
        schemaVersion: Int = DocumentMigration.currentSchemaVersion, id: UUID = UUID(), name: String,
        defaultLayer: PlaylistLayer? = nil, endBehavior: PlaylistEndBehavior? = nil, items: [MediaID] = []
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = Self.normalizedName(name) ?? UIText.t("Danh sách phát")
        self.defaultLayer = defaultLayer
        self.endBehavior = endBehavior ?? PlaylistEndBehavior.suggested(for: defaultLayer)
        self.items = Self.normalized(items).items
    }

    // MARK: - Tên

    /// Tên gọn: bỏ khoảng trắng thừa, tối đa ``maxNameLength`` ký tự. Rỗng: `nil`.
    public static func normalizedName(_ name: String) -> String? {
        let collapsed = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed.isEmpty ? nil : String(collapsed.prefix(maxNameLength))
    }

    // MARK: - Mục

    /// Bỏ mã rỗng, mục trùng (giữ mục đầu), cắt còn ``maxItems``.
    public static func normalized(_ items: [MediaID]) -> (items: [MediaID], dropped: Int) {
        var seen: Set<MediaID> = []
        let unique = items.filter { !$0.rawValue.isEmpty && seen.insert($0).inserted }
        let capped = Array(unique.prefix(maxItems))
        return (capped, items.count - capped.count)
    }

    /// Đặt lại các mục. Trả số mục bị bỏ (trùng, rỗng, quá ``maxItems``).
    @discardableResult
    public mutating func setItems(_ items: [MediaID]) -> Int {
        let result = Self.normalized(items)
        self.items = result.items
        return result.dropped
    }

    /// Thêm media tại `index` (`nil`: cuối danh sách). Media đã có trong danh sách giữ chỗ cũ. Trả số mục thật sự
    /// thêm được.
    @discardableResult
    public mutating func insert(_ media: [MediaID], at index: Int? = nil) -> Int {
        let present = Set(items)
        var seen: Set<MediaID> = []
        let fresh = media.filter { !$0.rawValue.isEmpty && !present.contains($0) && seen.insert($0).inserted }
        let room = max(0, Self.maxItems - items.count)
        let added = Array(fresh.prefix(room))
        guard !added.isEmpty else { return 0 }
        let position = min(max(0, index ?? items.count), items.count)
        items.insert(contentsOf: added, at: position)
        return added.count
    }

    /// Bỏ media khỏi danh sách (media trong thư viện không bị đụng tới). Trả số mục đã bỏ.
    @discardableResult
    public mutating func remove(_ media: [MediaID]) -> Int {
        let targets = Set(media)
        let before = items.count
        items.removeAll { targets.contains($0) }
        return before - items.count
    }

    /// Chuyển các mục `media` (giữ thứ tự tương đối của chúng) tới trước vị trí `index` của danh sách hiện tại, như
    /// kéo thả trong lưới: `index` bằng số mục là cuối danh sách. Mục không có trong danh sách bị bỏ qua.
    public mutating func move(_ media: [MediaID], to index: Int) {
        let targets = Set(media)
        let moving = items.filter { targets.contains($0) }
        guard !moving.isEmpty else { return }
        let clamped = min(max(0, index), items.count)
        let before = items[..<clamped].filter { targets.contains($0) }.count
        var rest = items.filter { !targets.contains($0) }
        rest.insert(contentsOf: moving, at: clamped - before)
        items = rest
    }

    // MARK: - Phát tiếp

    /// Media phát tiếp sau `current` theo ``endBehavior``; `nil` là không phát tiếp (theo từng media).
    ///
    /// - Theo từng media: luôn `nil`.
    /// - Phát tiếp mục kế: mục phát được đầu tiên sau `current`; hết danh sách thì `nil`.
    /// - Lặp cả danh sách: như trên nhưng quay vòng; chỉ còn `current` phát được thì trả `current`.
    ///
    /// Mục `isPlayable` trả `false` (thiếu tệp, đã xoá, lỗi giải mã) bị bỏ qua, không dừng cả danh sách. `current`
    /// không có trong danh sách thì `nil`: danh sách không giành lớp của media lên từ chỗ khác.
    public func nextItem(after current: MediaID, isPlayable: (MediaID) -> Bool) -> MediaID? {
        guard endBehavior != .perMedia, let start = items.firstIndex(of: current) else { return nil }
        let count = items.count
        let wraps = endBehavior == .loopAll
        let span = wraps ? count : count - start - 1
        guard span > 0 else { return nil }
        for step in 1...span {
            let candidate = items[(start + step) % count]
            if isPlayable(candidate) {
                return candidate
            }
        }
        return nil
    }

    // MARK: - Chuyển nhóm cũ

    /// Danh sách phát từ "Nhóm" cũ của khung Media (thẻ `MediaAssetInfo.tags`, T1.17): mỗi tên thẻ một danh sách cùng
    /// tên, thứ tự theo tên tệp gốc. Mã danh sách tất định theo `libraryID` và tên nhóm, nên hai máy cùng chuyển
    /// một thư viện đồng bộ ra cùng tệp. Danh sách chỉ có âm thanh: lớp mặc định Âm thanh, phát tiếp mục kế. Thẻ
    /// trong `media/<mã>.json` giữ nguyên.
    public static func migratingGroups(_ media: some Sequence<MediaAssetInfo>, libraryID: UUID) -> [MediaPlaylist] {
        var groups: [String: [MediaAssetInfo]] = [:]
        for info in media {
            var seen: Set<String> = []
            for tag in info.tags {
                guard let name = normalizedName(tag), seen.insert(name).inserted else { continue }
                groups[name, default: []].append(info)
            }
        }
        return groups.keys.sorted().map { name in
            let members = (groups[name] ?? []).sorted { lhs, rhs in
                let order = lhs.originalName.localizedStandardCompare(rhs.originalName)
                return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
            }
            let audioOnly = !members.isEmpty && members.allSatisfy { $0.kind == .audio }
            return MediaPlaylist(
                id: UUID(hashing: "media-playlist:\(libraryID.uuidString):\(name)"), name: name,
                defaultLayer: audioOnly ? .audio : nil, items: members.map(\.id))
        }
    }

    // MARK: - Mã hoá

    /// Số mục ghi trong tệp trước khi lọc, để báo số mục bị bỏ khi đọc. Tệp không đọc được: 0.
    public static func storedItemCount(in data: Data) -> Int {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return (object?["items"] as? [Any])?.count ?? 0
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case name
        case defaultLayer
        case endBehavior
        case items
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let layer = try? container.decodeIfPresent(PlaylistLayer.self, forKey: .defaultLayer)
        let behavior = try? container.decodeIfPresent(PlaylistEndBehavior.self, forKey: .endBehavior)
        let raw = (try? container.decodeIfPresent([Lossy].self, forKey: .items)) ?? []
        self.init(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion),
            id: try container.decode(UUID.self, forKey: .id), name: try container.decode(String.self, forKey: .name),
            defaultLayer: layer, endBehavior: behavior, items: raw.compactMap(\.value))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(defaultLayer, forKey: .defaultLayer)
        try container.encode(endBehavior, forKey: .endBehavior)
        try container.encode(items, forKey: .items)
    }

    private struct Lossy: Decodable {
        var value: MediaID?

        init(from decoder: any Decoder) throws {
            value = try? MediaID(from: decoder)
        }
    }
}
