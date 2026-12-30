import CoreGraphics
import CoreModel
import Foundation

/// Lớp hình mà khung Media đưa media lên (Nền, Clip, Lớp phủ). Từ T1.23 do ngăn của media quyết.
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

/// Ngăn đang mở ở đầu khung Media (T1.23, mẫu `design/media-roles.html`): ba ngăn hình theo ``MediaRole`` và ngăn
/// Âm thanh. Bấm thẻ là lên đúng lớp của ngăn; không còn công tắc đích hay bộ lọc loại tệp.
enum MediaRoleTab: String, Sendable, CaseIterable, Identifiable {
    case background
    case clip
    case overlay
    case audio

    var id: String { rawValue }

    /// Nhãn lớp của ngăn (T1.25).
    var layerTag: LayerTagKind {
        switch self {
        case .background: .background
        case .clip: .clip
        case .overlay: .overlay
        case .audio: .audio
        }
    }

    init(role: MediaRole) {
        switch role {
        case .background: self = .background
        case .clip: self = .clip
        case .overlay: self = .overlay
        }
    }

    /// Ngăn hình; Âm thanh là `nil`.
    var role: MediaRole? {
        switch self {
        case .background: return .background
        case .clip: return .clip
        case .overlay: return .overlay
        case .audio: return nil
        }
    }

    var title: String {
        switch self {
        case .background: return String(localized: "Nền")
        case .clip: return String(localized: "Clip")
        case .overlay: return String(localized: "Lớp phủ")
        case .audio: return String(localized: "Âm thanh")
        }
    }

    /// Phím đổi ngăn khi khung Media nhận phím (trùng phím lớp quen thuộc B, C, O).
    var key: String {
        switch self {
        case .background: return "B"
        case .clip: return "C"
        case .overlay: return "O"
        case .audio: return "A"
        }
    }

    /// Tác dụng của bấm thẻ, ghi ở tiêu đề lưới.
    var hint: String {
        switch self {
        case .background: return String(localized: "Bấm là lên Nền, dưới chữ, ghim qua các trang")
        case .clip: return String(localized: "Bấm là lên Clip, phủ kín trên chữ, dưới Lớp phủ")
        case .overlay: return String(localized: "Bấm là lên Lớp phủ, trên cùng; bấm lại để gỡ")
        case .audio: return String(localized: "Bấm là phát ở lớp Âm thanh; ⌥ bấm để xếp hàng")
        }
    }

    /// Media thuộc ngăn này. `hasAlpha`: ảnh có kênh trong suốt (chỉ biết khi đã đọc ảnh); `nil` coi như không.
    func includes(_ info: MediaAssetInfo, hasAlpha: Bool?) -> Bool {
        if self == .audio {
            return info.kind == .audio
        }
        return info.effectiveRole(hasAlpha: hasAlpha) == role
    }
}

extension MediaTarget {
    /// Lớp đích của một ngăn.
    init(role: MediaRole) {
        switch role {
        case .background: self = .background
        case .clip: self = .clip
        case .overlay: self = .overlay
        }
    }
}

/// Quy tắc thuần của khung Media, test được.
enum MediaPanelRules {
    /// Lọc theo ngăn và chữ tìm không dấu, sắp theo tên.
    static func filter(
        _ media: [MediaAssetInfo], tab: MediaRoleTab, hasAlpha: (MediaID) -> Bool?, query: String
    ) -> [MediaAssetInfo] {
        let needle = SearchFold.fold(query)
        return
            media
            .filter { tab.includes($0, hasAlpha: hasAlpha($0.id)) }
            .filter { needle.isEmpty || SearchFold.fold($0.originalName).contains(needle) }
            .sorted { $0.originalName.localizedStandardCompare($1.originalName) == .orderedAscending }
    }

    /// Số media mỗi ngăn (khớp chữ tìm nếu có), để hiện trên tên ngăn và dòng "Cũng có ở ngăn khác".
    static func counts(
        _ media: [MediaAssetInfo], hasAlpha: (MediaID) -> Bool?, query: String
    ) -> [MediaRoleTab: Int] {
        let needle = SearchFold.fold(query)
        var result: [MediaRoleTab: Int] = [:]
        for info in media where needle.isEmpty || SearchFold.fold(info.originalName).contains(needle) {
            let tab: MediaRoleTab
            if info.kind == .audio {
                tab = .audio
            } else if let role = info.effectiveRole(hasAlpha: hasAlpha(info.id)) {
                tab = MediaRoleTab(role: role)
            } else {
                continue
            }
            result[tab, default: 0] += 1
        }
        return result
    }

    /// Ảnh chưa xếp tay mà có thể có kênh trong suốt (chưa đọc ảnh): cần đọc ảnh để biết nên ở Nền hay Lớp phủ.
    /// JPEG không có kênh trong suốt nên không cần đọc.
    static func needsAlphaProbe(_ info: MediaAssetInfo, hasAlpha: Bool?) -> Bool {
        guard info.kind == .image, info.role == nil, hasAlpha == nil else { return false }
        return !["jpg", "jpeg"].contains(info.fileExtension.lowercased())
    }

    /// Ảnh chưa xếp tay mà đã biết có kênh trong suốt: ghi ngăn Lớp phủ vào thư viện, để lần mở sau không phải đọc
    /// lại ảnh mới xếp đúng.
    static func detectedOverlays(_ media: [MediaAssetInfo], hasAlpha: (MediaID) -> Bool?) -> [MediaID] {
        media.filter { $0.kind == .image && $0.role == nil && hasAlpha($0.id) == true }.map(\.id)
    }
}

/// Bề rộng các khung ở chế độ Trực tiếp (T1.17 mục 3b): ba vạch co giãn, nhớ theo cỡ cửa sổ.
enum LivePaneSizes {
    static let railLeftRange: ClosedRange<CGFloat> = 260...420
    /// Bề rộng cột trái mặc định theo nhóm cỡ cửa sổ (T1.25 mục 0 điểm 11): 348 ở 1920, 312 ở 1512, 280 ở 1280.
    static func railLeftDefault(bucket: String) -> CGFloat {
        switch bucket {
        case "s": return 280
        case "m": return 312
        default: return 348
        }
    }
    /// Phần của khung Chương trình trong chiều cao cột trái: mặc định 60%, kéo trong khoảng 25% đến 85%.
    static let planSplitDefault: Double = 0.6
    static let planSplitRange: ClosedRange<CGFloat> = 0.25...0.85
    static func clampPlanSplit(_ value: CGFloat) -> CGFloat {
        clamp(value, to: planSplitRange)
    }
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

/// Danh sách đang chọn ở cột Danh sách phát, nhớ riêng từng ngăn (Phuoc 2026-12-29: mỗi ngăn danh sách riêng): đổi
/// ngăn rồi quay lại thì vẫn đứng ở danh sách cũ của ngăn đó. Lưu một chuỗi `ngăn=giá trị` cách nhau bằng `;` trong
/// cài đặt máy; ngăn chưa có thì dùng giá trị chung cũ (`live.media.list`, trước bản này).
enum MediaListMemory {
    static func value(_ stored: String, tab: MediaRoleTab, legacy: String) -> String {
        entries(stored)[tab.rawValue] ?? legacy
    }

    static func setting(_ stored: String, tab: MediaRoleTab, to value: String) -> String {
        var map = entries(stored)
        map[tab.rawValue] = value
        return MediaRoleTab.allCases.compactMap { tab in map[tab.rawValue].map { "\(tab.rawValue)=\($0)" } }
            .joined(separator: ";")
    }

    static func entries(_ stored: String) -> [String: String] {
        var map: [String: String] = [:]
        for part in stored.split(separator: ";") {
            let pieces = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pieces.count == 2, MediaRoleTab(rawValue: String(pieces[0])) != nil else { continue }
            map[String(pieces[0])] = String(pieces[1])
        }
        return map
    }
}

extension MediaRoleTab {
    /// Ngăn danh sách phát của ngăn media.
    var playlistLayer: PlaylistLayer {
        switch self {
        case .background: .background
        case .clip: .clip
        case .overlay: .overlay
        case .audio: .audio
        }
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
    /// Lọc các mục của danh sách theo ngăn và chữ tìm, **giữ thứ tự của danh sách** (khác "Tất cả" sắp theo tên).
    /// Mục không còn trong thư viện chỉ hiện khi không tìm chữ (ở mọi ngăn), để bạn bỏ nó khỏi danh sách.
    static func filter(
        _ items: [MediaID], media: [MediaID: MediaAssetInfo], tab: MediaRoleTab, hasAlpha: (MediaID) -> Bool?,
        query: String
    ) -> [MediaPlaylistRow] {
        let needle = SearchFold.fold(query)
        return items.compactMap { id in
            guard let info = media[id] else {
                return needle.isEmpty ? .removed(id) : nil
            }
            guard tab.includes(info, hasAlpha: hasAlpha(id)) else { return nil }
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
        case .background: return String(localized: "Nền")
        case .clip: return String(localized: "Clip")
        case .overlay: return String(localized: "Lớp phủ")
        case .audio: return String(localized: "Âm thanh")
        case nil: return nil
        }
    }

    /// Bề rộng cột Danh sách phát: 150 (T1.25, Phuoc 2026-12-15 "giữ một cột nhỏ"), khung Media hẹp (cửa sổ dưới
    /// 1500) thì 124; thu gọn thì 30.
    static func columnWidth(panelWidth: CGFloat, folded: Bool) -> CGFloat {
        if folded { return 30 }
        return panelWidth >= 640 ? 150 : 124
    }

    /// Danh sách tự tạo thụt thêm so với "Tất cả" (Phuoc 2026-12-30 "phân level dễ nhìn").
    static let childIndent: CGFloat = 12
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

/// Phóng to, thu nhỏ thẻ Media (T1.25, Phuoc 2026-12-15 "Thumbnail của Media library có thể phóng to thu nhỏ"): bề rộng
/// thẻ 96 đến 260, mặc định 132, nhớ riêng từng ngăn trong cài đặt máy.
enum MediaCardZoom {
    static let range: ClosedRange<Double> = 96...260
    static let defaultWidth: Double = 132

    static func key(_ tab: MediaRoleTab) -> String {
        "live.media.cardWidth.\(tab.rawValue)"
    }

    /// Giá trị đã lưu; chưa lưu, hỏng hay ngoài khoảng thì kẹp về khoảng, 0 là mặc định.
    static func width(_ tab: MediaRoleTab, defaults: UserDefaults = .standard) -> Double {
        clamp(defaults.double(forKey: key(tab)))
    }

    static func clamp(_ value: Double) -> Double {
        guard value.isFinite, value > 0 else { return defaultWidth }
        return min(range.upperBound, max(range.lowerBound, value))
    }
}

/// Ô chọn bằng phím của khung Media (``LivePaneKey``): dời theo lưới, không quấn vòng.
enum MediaKeySelection {
    /// Chỉ số mới sau khi dời `dx` theo hàng, `dy` theo cột trong lưới `columns` cột có `count` ô. Chưa chọn gì thì
    /// phím nào cũng chọn ô đầu. Ra ngoài lưới thì đứng ở ô gần nhất; dòng cuối thiếu ô thì xuống ô cuối; đã ở dòng cuối
    /// thì ↓ đứng yên.
    static func moved(from current: Int?, count: Int, columns: Int, dx: Int, dy: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current, (0..<count).contains(current) else { return 0 }
        let width = max(1, columns)
        if dy == 0 {
            return min(max(current + dx, 0), count - 1)
        }
        let target = current + dy * width
        if target < 0 { return current % width }
        // G29: đã ở hàng cuối thì ↓ đứng yên, không nhảy ngang sang thẻ cuối.
        if dy > 0, current / width == (count - 1) / width { return current }
        return min(target, count - 1)
    }

    /// Số cột của lưới thẻ (`GridItem.adaptive` với khoảng cách 12) trong bề rộng `width`.
    static func columns(width: CGFloat, cardWidth: Double, spacing: CGFloat = 12) -> Int {
        guard width > 0, cardWidth > 0 else { return 1 }
        return max(1, Int((width + spacing) / (CGFloat(cardWidth) + spacing)))
    }
}
