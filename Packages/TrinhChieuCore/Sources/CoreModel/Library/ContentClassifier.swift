import Foundation
import VietText

/// Loại nội dung và Giữ lâu dài thực dùng của một bộ ở kệ Nội dung (T1.26).
public struct ContentClassification: Sendable, Hashable {
    /// `nil` là "Khác".
    public var category: PresentationCategory?
    /// `true` khi loại là đoán (bộ chưa có trường `category`), không phải người dùng đã chọn.
    public var categoryIsSuggested: Bool
    public var pinned: Bool

    public init(category: PresentationCategory?, categoryIsSuggested: Bool, pinned: Bool) {
        self.category = category
        self.categoryIsSuggested = categoryIsSuggested
        self.pinned = pinned
    }
}

/// Đoán loại cho bộ cũ chưa có trường `category` (T1.26 mục 3.2). Hàm thuần, không ghi đĩa: giao diện hiện loại
/// đoán, người dùng đổi loại thì mới ghi trường.
public enum ContentClassifier {
    private static let announcementWords = ["thong bao"]
    private static let sermonWords = ["bai giang", "giang luan", "su diep"]

    /// Loại đoán theo tên và thẻ. `nil` là "Khác".
    public static func suggest(title: String, tags: [String]) -> PresentationCategory? {
        suggest(folded: VietText.foldLoose(title), tags: tags)
    }

    /// Như ``suggest(title:tags:)`` với tên đã gộp bằng `VietText.foldLoose`.
    static func suggest(folded: String, tags: [String]) -> PresentationCategory? {
        if tags.contains(PreServiceLoop.tag) { return .talk }
        if announcementWords.contains(where: folded.contains) { return .announcement }
        if sermonWords.contains(where: folded.contains) { return .sermon }
        return nil
    }

    /// Bộ mang thẻ Vòng trước giờ nhóm coi như Giữ lâu dài.
    public static func suggestsPinned(tags: [String]) -> Bool {
        tags.contains(PreServiceLoop.tag)
    }

    /// Loại và Giữ lâu dài thực dùng: trường đã ghi thắng, thiếu thì đoán. Bài hát luôn không loại, không ghim.
    public static func classify(_ item: ContentShelfItem) -> ContentClassification {
        classify(item, folded: nil)
    }

    /// `folded` là tên đã gộp sẵn (kệ gộp một lần cho cả đoán loại lẫn xếp tên); `nil` thì gộp khi cần.
    static func classify(_ item: ContentShelfItem, folded: String?) -> ContentClassification {
        guard item.kind == .generic else {
            return ContentClassification(category: nil, categoryIsSuggested: false, pinned: false)
        }
        let pinned = item.pinned || suggestsPinned(tags: item.tags)
        if let category = item.category {
            return ContentClassification(category: category, categoryIsSuggested: false, pinned: pinned)
        }
        let suggested = suggest(folded: folded ?? VietText.foldLoose(item.title), tags: item.tags)
        return ContentClassification(category: suggested, categoryIsSuggested: suggested != nil, pinned: pinned)
    }

    /// Như ``classify(_:)`` cho một bộ đầy đủ.
    public static func classify(_ presentation: Presentation) -> ContentClassification {
        classify(ContentShelfItem(presentation))
    }
}
