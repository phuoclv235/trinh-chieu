import Foundation

/// Tách danh sách phát theo ngăn (Phuoc 2026-12-29: "mỗi thể loại sẽ có playlist khác nhau. Ví dụ nền sẽ có playlist
/// khác, clip có playlist khác, lớp phủ khác, âm thanh khác").
///
/// Từ đây ``MediaPlaylist/defaultLayer`` là **ngăn của danh sách**: danh sách chỉ hiện ở ngăn đó của khung Media.
/// `nil` chỉ còn ở danh sách rỗng chưa có ngăn (nhóm rỗng cũ): hiện ở mọi ngăn, thêm media đầu tiên thì nhận ngăn.
///
/// Danh sách cũ lẫn nhiều loại được tách, **không mất mục nào, không xoá danh sách nào**:
/// - Danh sách giữ mã, tên, Khi phát hết, và ở lại ngăn "nhà": ngăn đã đặt nếu danh sách còn media của ngăn đó,
///   không thì ngăn có nhiều media nhất (bằng nhau thì ngăn có media đứng trước).
/// - Media của mỗi ngăn khác chuyển sang danh sách **cùng tên** ở ngăn đó, giữ thứ tự cũ. Ngăn đó đã có danh sách
///   cùng tên (không phân biệt hoa thường) thì nối vào cuối; chưa có thì tạo mới với mã tất định
///   `UUID(hashing: "media-playlist-split:<mã cũ>:<ngăn>")`, nên hai máy cùng tách một thư viện đồng bộ ra cùng tệp.
/// - Mục không xác định được ngăn (media đã xoá khỏi thư viện) ở lại danh sách nhà, giữ chỗ như trước.
/// - Danh sách đích đầy (``MediaPlaylist/maxItems``): mục không chuyển được ở lại danh sách cũ.
public enum MediaPlaylistSplit {
    /// Thứ tự ngăn khi cần so (khớp thứ tự ngăn trên khung Media).
    static let order: [PlaylistLayer] = [.background, .clip, .overlay, .audio]

    /// Các danh sách thay đổi sau khi tách (danh sách cũ đã gọn lại và danh sách đích mới hoặc đã nối thêm). Rỗng:
    /// không có gì cần tách.
    ///
    /// - Parameters:
    ///   - playlists: mọi danh sách của thư viện (để tìm danh sách cùng tên ở ngăn đích).
    ///   - only: chỉ xét các danh sách này; `nil` là xét tất cả.
    ///   - layerOf: ngăn của một media; `nil` khi không biết (media không còn trong thư viện).
    public static func split(
        _ playlists: [MediaPlaylist], only: Set<UUID>? = nil, layerOf: (MediaID) -> PlaylistLayer?
    ) -> [MediaPlaylist] {
        var working: [UUID: MediaPlaylist] = Dictionary(playlists.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var changed: Set<UUID> = []
        let sources = playlists.filter { only?.contains($0.id) ?? true }.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id.uuidString < rhs.id.uuidString : order == .orderedAscending
        }
        for original in sources {
            guard var source = working[original.id] else { continue }
            var groups: [PlaylistLayer: [MediaID]] = [:]
            var firstSeen: [PlaylistLayer] = []
            for item in source.items {
                guard let layer = layerOf(item) else { continue }
                if groups[layer] == nil { firstSeen.append(layer) }
                groups[layer, default: []].append(item)
            }
            guard !firstSeen.isEmpty else { continue }
            let home = homeLayer(source.defaultLayer, groups: groups, firstSeen: firstSeen)
            if source.defaultLayer == home && firstSeen == [home] { continue }

            var moved: Set<MediaID> = []
            for layer in firstSeen where layer != home {
                let items = groups[layer] ?? []
                var target = destination(for: source, layer: layer, in: working)
                let present = Set(target.items)
                let before = target.items.count
                target.insert(items)
                // Mục đã có sẵn ở đích cũng tính là đã chuyển; mục bị cắt vì đích đầy thì ở lại danh sách cũ.
                let landed = Set(target.items)
                moved.formUnion(items.filter { landed.contains($0) || present.contains($0) })
                if target.items.count != before || working[target.id] != target {
                    working[target.id] = target
                    changed.insert(target.id)
                }
            }
            source.setItems(source.items.filter { !moved.contains($0) })
            source.defaultLayer = home
            if working[source.id] != source {
                working[source.id] = source
                changed.insert(source.id)
            }
        }
        return changed.compactMap { working[$0] }.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// Ngăn ở lại của danh sách: ngăn đã đặt nếu còn media của ngăn đó; không thì ngăn đông nhất, bằng nhau thì ngăn
    /// có media đứng trước trong danh sách.
    static func homeLayer(
        _ current: PlaylistLayer?, groups: [PlaylistLayer: [MediaID]], firstSeen: [PlaylistLayer]
    ) -> PlaylistLayer {
        if let current, groups[current] != nil { return current }
        var best = firstSeen[0]
        for layer in firstSeen.dropFirst() where (groups[layer]?.count ?? 0) > (groups[best]?.count ?? 0) {
            best = layer
        }
        return best
    }

    /// Danh sách cùng tên ở ngăn `layer`, hoặc danh sách mới mã tất định.
    static func destination(
        for source: MediaPlaylist, layer: PlaylistLayer, in working: [UUID: MediaPlaylist]
    ) -> MediaPlaylist {
        let name = source.name.lowercased()
        let sameName = working.values
            .filter { $0.id != source.id && $0.defaultLayer == layer && $0.name.lowercased() == name }
            .min { $0.id.uuidString < $1.id.uuidString }
        if let sameName { return sameName }
        let id = UUID(hashing: "media-playlist-split:\(source.id.uuidString):\(layer.rawValue)")
        if var existing = working[id] {
            existing.defaultLayer = layer
            return existing
        }
        return MediaPlaylist(id: id, name: source.name, defaultLayer: layer, endBehavior: source.endBehavior)
    }

    /// Danh sách có hiện ở ngăn `layer` không: đúng ngăn, hoặc chưa có ngăn (hiện ở mọi ngăn).
    public static func belongs(_ playlist: MediaPlaylist, to layer: PlaylistLayer) -> Bool {
        playlist.defaultLayer == nil || playlist.defaultLayer == layer
    }

    /// Hai danh sách bị coi là trùng tên khi cùng ngăn, hoặc một trong hai chưa có ngăn (vì nó hiện ở mọi ngăn).
    public static func namesCollide(_ lhs: PlaylistLayer?, _ rhs: PlaylistLayer?) -> Bool {
        lhs == nil || rhs == nil || lhs == rhs
    }
}

extension PlaylistLayer {
    /// Ngăn danh sách của một ngăn media hình.
    public init(role: MediaRole) {
        switch role {
        case .background: self = .background
        case .clip: self = .clip
        case .overlay: self = .overlay
        }
    }

    /// Ngăn danh sách mà một media thuộc về: âm thanh ở Âm thanh, ảnh, video theo ngăn có hiệu lực
    /// (``MediaAssetInfo/effectiveRole(hasAlpha:)``).
    public static func of(_ info: MediaAssetInfo, hasAlpha: Bool?) -> PlaylistLayer? {
        if info.kind == .audio { return .audio }
        return info.effectiveRole(hasAlpha: hasAlpha).map(PlaylistLayer.init(role:))
    }
}
