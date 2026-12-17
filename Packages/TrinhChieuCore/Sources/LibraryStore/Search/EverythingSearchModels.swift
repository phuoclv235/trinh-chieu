import CoreModel
import Foundation

/// Nhóm kết quả của Tìm mọi thứ (`⌘F`, đặc tả T1.25 mục 5 điểm 8). Thứ tự khai báo là thứ tự hiện.
///
/// Media chia theo lớp (từ trên xuống: Lớp phủ, Clip, Nền, rồi Âm thanh) ở cột trái; bài hát, bộ trình chiếu khác,
/// Kinh Thánh, Mẫu trình bày ở cột phải.
public enum EverythingGroup: String, Sendable, Hashable, CaseIterable {
    case overlay
    case clip
    case background
    case audio
    case songs
    /// Bộ trình chiếu không phải bài hát.
    case presentations
    case scripture
    case themes

    /// Cột hiện nhóm trong giao diện hai cột.
    public var column: EverythingColumn {
        switch self {
        case .overlay, .clip, .background, .audio: return .media
        case .songs, .presentations, .scripture, .themes: return .content
        }
    }

    /// Lớp của nhóm media (để vẽ nhãn lớp); `nil` với Âm thanh và các nhóm không phải media.
    public var layer: LayerKind? {
        switch self {
        case .overlay: return .overlay
        case .clip: return .clip
        case .background: return .background
        case .audio, .songs, .presentations, .scripture, .themes: return nil
        }
    }

    /// Nhóm media của một ngăn; `nil` (âm thanh) là nhóm Âm thanh.
    public static func media(role: MediaRole?) -> EverythingGroup {
        switch role {
        case .overlay?: return .overlay
        case .clip?: return .clip
        case .background?: return .background
        case nil: return .audio
        }
    }
}

/// Cột của giao diện kết quả.
public enum EverythingColumn: String, Sendable, Hashable, CaseIterable {
    /// Cột trái: media theo lớp.
    case media
    /// Cột phải: bài hát, Kinh Thánh, mẫu.
    case content
}

/// Bấm một dòng thì làm gì. Ứng dụng làm như ở chỗ gốc (tab Media, Thư viện, Kinh Thánh).
public enum EverythingTarget: Sendable, Hashable {
    case media(MediaID)
    case presentation(id: UUID)
    /// Địa chỉ đầy đủ của một câu hay đoạn (`reference` là dạng chuẩn, ví dụ "Giăng 3:16").
    case scripture(translation: String, reference: String)
    /// Mới có tên sách: chọn thì điền `text` vào ô và chờ gõ tiếp.
    case bookCompletion(text: String)
    case theme(id: UUID)

    /// Khoá ổn định để làm `id` của dòng.
    public var key: String {
        switch self {
        case .media(let id): return "media:\(id.rawValue)"
        case .presentation(let id): return "presentation:\(id.uuidString)"
        case .scripture(let translation, let reference): return "scripture:\(translation):\(reference)"
        case .bookCompletion(let text): return "book:\(text)"
        case .theme(let id): return "theme:\(id.uuidString)"
        }
    }
}

/// Một dòng kết quả.
public struct EverythingRow: Sendable, Hashable, Identifiable {
    public var group: EverythingGroup
    public var target: EverythingTarget
    /// Tên media, tên bài, địa chỉ câu, tên mẫu.
    public var title: String
    /// Số thánh ca (cột số đầu dòng của bài hát).
    public var number: String?
    /// Chữ phụ của chỉ mục: tác giả bài hát, ngày chương trình.
    public var subtitle: String?
    /// Đoạn chữ chứa từ đã gõ: dòng lời bài hát khi tên bài không khớp, nội dung câu Kinh Thánh. Có "…" khi bị cắt.
    public var snippet: String?
    /// Thông tin media (hình nhỏ, loại, thời lượng); `nil` với dòng không phải media.
    public var media: MediaAssetInfo?

    public var id: String { target.key }

    public init(
        group: EverythingGroup, target: EverythingTarget, title: String, number: String? = nil,
        subtitle: String? = nil, snippet: String? = nil, media: MediaAssetInfo? = nil
    ) {
        self.group = group
        self.target = target
        self.title = title
        self.number = number
        self.subtitle = subtitle
        self.snippet = snippet
        self.media = media
    }
}

/// Một nhóm kết quả có nhãn.
public struct EverythingSection: Sendable, Hashable, Identifiable {
    public var group: EverythingGroup
    public var rows: [EverythingRow]
    /// Số kết quả tìm được của nhóm trước khi cắt còn ``EverythingSearch/limits`` dòng (hiện cạnh nhãn nhóm). Bị chặn
    /// bởi giới hạn truy vấn chỉ mục, nên là số tối thiểu khi rất nhiều mục khớp.
    public var totalCount: Int

    public var id: String { group.rawValue }

    public init(group: EverythingGroup, rows: [EverythingRow], totalCount: Int) {
        self.group = group
        self.rows = rows
        self.totalCount = totalCount
    }
}

/// Kết quả của một lần tìm.
public struct EverythingResult: Sendable, Hashable {
    /// Chữ đã gõ.
    public var query: String
    /// Các từ đã gộp dấu, để tô đậm chỗ khớp (``EverythingSearch/highlightRanges(in:terms:)``).
    public var terms: [String]
    /// Các nhóm có kết quả, theo thứ tự của ``EverythingGroup``.
    public var sections: [EverythingSection]
    /// Đã tìm trong Kinh Thánh (có bản dịch, truy vấn không phải toàn số) mà không thấy gì: giao diện hiện nhóm Kinh
    /// Thánh trống kèm gợi ý gõ địa chỉ.
    public var scriptureSearchedButEmpty: Bool

    public init(query: String, terms: [String], sections: [EverythingSection], scriptureSearchedButEmpty: Bool) {
        self.query = query
        self.terms = terms
        self.sections = sections
        self.scriptureSearchedButEmpty = scriptureSearchedButEmpty
    }

    public static let empty = EverythingResult(query: "", terms: [], sections: [], scriptureSearchedButEmpty: false)

    public var isEmpty: Bool { sections.isEmpty }

    /// Các nhóm của một cột, giữ thứ tự.
    public func sections(in column: EverythingColumn) -> [EverythingSection] {
        sections.filter { $0.group.column == column }
    }

    /// Mọi dòng theo thứ tự đi bằng phím mũi tên: hết cột trái rồi tới cột phải.
    public var rowsInKeyboardOrder: [EverythingRow] {
        sections(in: .media).flatMap(\.rows) + sections(in: .content).flatMap(\.rows)
    }
}

/// Nhóm "Gần nghĩa" của Tìm mọi thứ (Tìm rộng, TA.5): bài hát và câu Kinh Thánh liên quan tới ý đã gõ nhưng không khớp
/// đủ chữ. Không chứa mục đã có trong kết quả khớp chữ.
public struct RelatedResult: Sendable, Hashable {
    public var songs: [EverythingRow]
    public var verses: [EverythingRow]

    public init(songs: [EverythingRow], verses: [EverythingRow]) {
        self.songs = songs
        self.verses = verses
    }

    public static let empty = RelatedResult(songs: [], verses: [])

    public var isEmpty: Bool { songs.isEmpty && verses.isEmpty }
}
