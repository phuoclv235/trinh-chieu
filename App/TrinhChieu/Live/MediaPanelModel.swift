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
