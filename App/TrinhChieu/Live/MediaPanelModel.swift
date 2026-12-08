import CoreGraphics
import CoreModel
import Foundation

/// Lớp đích của khung Media: công tắc "Nền | Lớp phủ" (T1.17 mục 1a).
enum MediaTarget: String, Sendable, CaseIterable {
    case background
    /// Lớp Clip: trên chữ, dưới lớp phủ (chiếu clip mà chữ không đè lên).
    case clip
    case overlay

    var layer: LayerKind {
        switch self {
        case .background: return .background
        case .clip: return .clip
        case .overlay: return .overlay
        }
    }

    /// Lớp của `⇧` bấm: Nền và Lớp phủ đổi cho nhau; Clip thì lên Nền.
    var other: MediaTarget {
        self == .background ? .overlay : .background
    }
}

/// Bộ lọc của khung Media.
enum MediaFilter: String, Sendable, CaseIterable {
    case all
    case images
    case videos
    case audio
    case inputs

    func includes(_ kind: MediaKind) -> Bool {
        switch self {
        case .all: return kind != .audio
        case .images: return kind == .image
        case .videos: return kind == .video
        case .audio: return kind == .audio
        case .inputs: return false
        }
    }
}

/// Quy tắc thuần của khung Media, test được.
enum MediaPanelRules {
    /// Lớp một lần bấm đưa media lên.
    ///
    /// - Công tắc quyết lớp; `⇧` bấm là lớp còn lại.
    /// - Ảnh có kênh trong suốt (PNG khung tên, biểu trưng) mặc định lên Lớp phủ khi công tắc ở Nền (đề xuất 1 của
    ///   mẫu T1.17, Phuoc không phản đối); `⇧` để lên Nền.
    static func target(switch current: MediaTarget, shift: Bool, hasAlpha: Bool) -> MediaTarget {
        let base: MediaTarget = hasAlpha && current == .background ? .overlay : current
        return shift ? base.other : base
    }

    /// Công tắc sau một lần đưa lên: tự về Nền sau khi lên Lớp phủ (tránh lỡ tay phủ hình lên chữ ở lần bấm sau).
    static func switchAfterSend(_ current: MediaTarget, sent: MediaTarget, keepOverlay: Bool) -> MediaTarget {
        guard !keepOverlay, sent == .overlay else { return current }
        return .background
    }

    /// Lọc theo bộ lọc và chữ tìm không dấu, sắp theo tên.
    static func filter(_ media: [MediaAssetInfo], filter: MediaFilter, query: String) -> [MediaAssetInfo] {
        let needle = SearchFold.fold(query)
        return
            media
            .filter { filter.includes($0.kind) }
            .filter { needle.isEmpty || SearchFold.fold($0.originalName).contains(needle) }
            .sorted { $0.originalName.localizedStandardCompare($1.originalName) == .orderedAscending }
    }
}

/// Bề rộng các khung ở chế độ Trực tiếp (T1.17 mục 3b): ba vạch co giãn, nhớ theo cỡ cửa sổ.
enum LivePaneSizes {
    static let railLeftRange: ClosedRange<CGFloat> = 260...420
    static let railLeftDefault: CGFloat = 328
    /// Chiều cao dải màn hình (T1.20): kéo mép dưới trong khoảng này. Thấp nhất 270 để ô Cảnh đủ ba hàng và ô Lớp đủ
    /// năm hàng cùng nút "Xoá tất cả" ở cửa sổ 1280 (thử trên Mac 2026-12-03: 250 cắt mất hàng 3 và hàng Âm thanh).
    static let bandRange: ClosedRange<CGFloat> = 270...420
    /// Cửa sổ từ bề rộng này: dải đủ sáu ô, không thẻ.
    static let bandWideWidth: CGFloat = 1700

    /// Chiều cao dải mặc định: 315 ở cửa sổ rộng (khung LED 440 × 248), 280 khi hẹp hơn.
    static func bandDefault(windowWidth: CGFloat) -> CGFloat {
        windowWidth >= bandWideWidth ? 315 : 280
    }
    /// Bề rộng tối thiểu của khung Trang chiếu và khung Media.
    static let paneMinimum: CGFloat = 340
    /// Kéo vạch giữa tới gần 50% trong khoảng này thì hút về 50%.
    static let snapDistance: CGFloat = 12
    /// Tỉ lệ mặc định của khung Trang chiếu trong vùng giữa.
    static let splitDefault: CGFloat = 0.5

    /// Nhóm cỡ cửa sổ để nhớ riêng: nhỏ hơn 1500, 1500 đến 1800, từ 1800.
    static func bucket(windowWidth: CGFloat) -> String {
        switch windowWidth {
        case ..<1500: return "s"
        case ..<1800: return "m"
        default: return "l"
        }
    }

    static func clamp(_ value: CGFloat, to range: ClosedRange<CGFloat>) -> CGFloat {
        min(max(value, range.lowerBound), range.upperBound)
    }

    /// Tỉ lệ khung Trang chiếu sau khi kéo vạch giữa tới `x` (tính từ mép trái vùng giữa, bề rộng `width`): giữ mỗi
    /// khung tối thiểu ``paneMinimum`` (vùng hẹp hơn hai lần thì chia đôi), hút về 50% khi gần.
    static func split(dragX x: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return splitDefault }
        guard width >= paneMinimum * 2 else { return splitDefault }
        let clamped = min(max(x, paneMinimum), width - paneMinimum)
        if abs(clamped - width / 2) < snapDistance {
            return 0.5
        }
        return clamped / width
    }

    /// Bề rộng khung Trang chiếu từ tỉ lệ đã nhớ, giữ tối thiểu hai bên.
    static func slidesWidth(split: CGFloat, width: CGFloat) -> CGFloat {
        guard width >= paneMinimum * 2 else { return (width / 2).rounded() }
        return min(max((width * split).rounded(), paneMinimum), width - paneMinimum)
    }
}

/// Gấp chữ để tìm không dấu: bỏ dấu, chữ thường, "đ" thành "d".
enum SearchFold {
    static func fold(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
            .lowercased()
    }
}

/// Phần đang chọn ở cột Danh sách phát của khung Media (T1.21): Tất cả, Bảng bấm nhanh, hay một danh sách phát.
enum MediaListSelection: Hashable, Sendable {
    case all
    case quick
    case playlist(UUID)

    /// Giá trị lưu trong `@AppStorage`: rỗng, `quick`, hay mã danh sách.
    init(raw: String) {
        if raw == "quick" {
            self = .quick
        } else if let id = UUID(uuidString: raw) {
            self = .playlist(id)
        } else {
            self = .all
        }
    }

    var raw: String {
        switch self {
        case .all: return ""
        case .quick: return "quick"
        case .playlist(let id): return id.uuidString
        }
    }

    var playlistID: UUID? {
        if case .playlist(let id) = self { return id }
        return nil
    }
}

extension MediaTarget {
    /// Lớp đích theo lớp mặc định của danh sách phát; Âm thanh và "Theo công tắc" thì `nil`.
    init?(playlistLayer: PlaylistLayer?) {
        switch playlistLayer {
        case .background: self = .background
        case .clip: self = .clip
        case .overlay: self = .overlay
        case .audio, nil: return nil
        }
    }
}

/// Quy tắc thuần của cột Danh sách phát (T1.21), test được.
enum MediaPlaylistRules {
    /// Lọc các mục của danh sách theo bộ lọc loại và chữ tìm, **giữ thứ tự của danh sách** (khác "Tất cả" sắp theo
    /// tên). Mục không còn trong thư viện chỉ hiện khi không tìm chữ và bộ lọc là Tất cả, để bạn bỏ nó khỏi danh sách.
    static func filter(
        _ items: [MediaID], media: [MediaID: MediaAssetInfo], filter: MediaFilter, query: String
    ) -> [MediaPlaylistRow] {
        let needle = SearchFold.fold(query)
        return items.compactMap { id in
            guard let info = media[id] else {
                return needle.isEmpty && filter == .all ? .removed(id) : nil
            }
            guard filter.includes(info.kind) else { return nil }
            guard needle.isEmpty || SearchFold.fold(info.originalName).contains(needle) else { return nil }
            return .media(info)
        }
    }

    /// Hàng chờ âm thanh khi bấm `start` trong một danh sách phát (T1.21 PR 3, dùng lại hàng chờ của T1.18):
    ///
    /// - Theo từng media: `nil` (phát một bản như bấm ngoài danh sách).
    /// - Phát tiếp mục kế: các bản phát được sau `start`, không lặp.
    /// - Lặp cả danh sách: các bản sau `start` rồi các bản trước nó, bật lặp; hết bản nào thì bản đó xuống cuối hàng
    ///   chờ (`advanceAudio`), nên cả danh sách quay vòng.
    ///
    /// Bản không phát được (thiếu tệp, đã xoá, không phải âm thanh) bị bỏ qua, không dừng cả danh sách. `start`
    /// không có trong danh sách: `nil`.
    static func audioQueue(
        _ playlist: MediaPlaylist, start: MediaID, isPlayable: (MediaID) -> Bool
    ) -> (loop: Bool, queue: [MediaID])? {
        guard playlist.endBehavior != .perMedia, let index = playlist.items.firstIndex(of: start) else { return nil }
        let after = playlist.items[(index + 1)...].filter(isPlayable)
        switch playlist.endBehavior {
        case .perMedia:
            return nil
        case .playNext:
            return (false, Array(after.prefix(ShowState.maxAudioQueue)))
        case .loopAll:
            let before = playlist.items[..<index].filter(isPlayable)
            return (true, Array((after + before).prefix(ShowState.maxAudioQueue)))
        }
    }

    /// Vị trí chèn khi thả các mục `dragged` lên mục `target` của danh sách: trước `target` nếu kéo từ dưới lên, sau
    /// `target` nếu kéo từ trên xuống (như Finder). `target` không có trong danh sách: cuối danh sách.
    static func dropIndex(of dragged: [MediaID], onto target: MediaID, in items: [MediaID]) -> Int {
        guard let targetIndex = items.firstIndex(of: target) else { return items.count }
        let from = dragged.compactMap { items.firstIndex(of: $0) }.min()
        if let from, from < targetIndex {
            return targetIndex + 1
        }
        return targetIndex
    }

    /// Tên các nhóm rỗng cũ (T1.17, lưu trong cài đặt máy) cần tạo thành danh sách phát: tên gọn, bỏ trùng (không
    /// phân biệt hoa thường), bỏ tên đã có danh sách. Giữ thứ tự cũ.
    static func legacyGroupsToCreate(_ names: [String], existing: Set<String>) -> [String] {
        var seen = existing
        return names.compactMap { MediaPlaylist.normalizedName($0) }.filter { seen.insert($0.lowercased()).inserted }
    }

    /// Nhãn lớp mặc định ngắn ở dòng danh sách.
    static func layerLabel(_ layer: PlaylistLayer?) -> String? {
        switch layer {
        case .background: return "Nền"
        case .clip: return "Clip"
        case .overlay: return "Lớp phủ"
        case .audio: return "Âm thanh"
        case nil: return nil
        }
    }

    /// Bề rộng cột Danh sách phát: 176, khung Media hẹp (cửa sổ dưới 1500) thì 132; thu gọn thì 30.
    static func columnWidth(panelWidth: CGFloat, folded: Bool) -> CGFloat {
        if folded { return 30 }
        return panelWidth >= 640 ? 176 : 132
    }
}

/// Một ô trong lưới của danh sách phát.
enum MediaPlaylistRow: Hashable, Identifiable {
    case media(MediaAssetInfo)
    /// Media đã xoá khỏi thư viện: giữ chỗ (khôi phục media thì hiện lại).
    case removed(MediaID)

    var id: MediaID {
        switch self {
        case .media(let info): return info.id
        case .removed(let id): return id
        }
    }

    var info: MediaAssetInfo? {
        if case .media(let info) = self { return info }
        return nil
    }
}
