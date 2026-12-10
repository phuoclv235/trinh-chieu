import Foundation
import Importers

/// Tuỳ chọn chia trang lời bài hát.
public struct LyricsComposeOptions: Sendable, Hashable, Codable {
    /// Lấy từ `Theme.lyrics.maxLinesPerSlide` của mẫu đang áp.
    public var maxLinesPerSlide: Int
    /// 0 là không xét độ dài dòng. Ứng dụng tính từ mẫu thật (PR 3); 36 khi chưa đo được.
    public var maxCharactersPerLine: Int
    public var breakLongLines: Bool
    public var removeChords: Bool
    /// Dòng trống trong một đoạn có nhãn là chỗ ngắt trang của bạn.
    public var keepManualPageBreaks: Bool

    public init(
        maxLinesPerSlide: Int = 4, maxCharactersPerLine: Int = 36, breakLongLines: Bool = true,
        removeChords: Bool = true, keepManualPageBreaks: Bool = true
    ) {
        self.maxLinesPerSlide = maxLinesPerSlide
        self.maxCharactersPerLine = maxCharactersPerLine
        self.breakLongLines = breakLongLines
        self.removeChords = removeChords
        self.keepManualPageBreaks = keepManualPageBreaks
    }

    /// Số dòng kẹp về 1...12; số ký tự là 0 (không xét) hoặc kẹp về 12...200.
    public var validated: LyricsComposeOptions {
        var options = self
        options.maxLinesPerSlide = min(max(maxLinesPerSlide, 1), 12)
        options.maxCharactersPerLine = maxCharactersPerLine <= 0 ? 0 : min(max(maxCharactersPerLine, 12), 200)
        return options
    }
}

/// Bản nháp lời bài hát: các trang đã chia, chưa ghi vào thư viện.
public struct LyricsDraft: Sendable, Hashable {
    public enum Confidence: String, Sendable, Codable {
        case good, needsReview
    }

    /// Ai dựng bản nháp: luật trên máy, hay lớp AI (PR 4, `BilingualArranger`).
    public enum Origin: String, Sendable, Codable {
        case rules, ai
    }

    /// Một trang: chỉ số đoạn trong `lyrics.sections` và chỉ số trang trong đoạn.
    public struct PageRef: Sendable, Hashable, Codable, Comparable {
        public var section: Int
        public var page: Int

        public init(section: Int, page: Int) {
            self.section = section
            self.page = page
        }

        public static func < (lhs: PageRef, rhs: PageRef) -> Bool {
            (lhs.section, lhs.page) < (rhs.section, rhs.page)
        }
    }

    public struct Stats: Sendable, Hashable, Codable {
        public var sourceLines = 0
        public var sections = 0
        public var slides = 0
        public var chordLinesRemoved = 0
        public var junkLinesRemoved = 0
        public var longLinesBroken = 0

        public init() {}
    }

    /// Các trang đã chia; trang song ngữ chứa dòng "//".
    public var lyrics: ParsedLyrics
    /// Thứ tự hát gợi ý, là chỉ số vào `lyrics.sections`; `nil` khi không có gì để gợi ý. Không tự áp.
    public var suggestedOrder: [Int]?
    public var isBilingual: Bool
    /// Theo thứ tự dòng.
    public var issues: [ComposeIssue]
    public var stats: Stats
    /// `needsReview` là cổng của lớp AI (PR 4).
    public var confidence: Confidence
    public var origin: Origin
    /// Trang AI đã đổi so với bản theo luật (nhãn "AI đã sửa"), tăng dần; rỗng với bản theo luật.
    public var aiChangedPages: [PageRef]

    public init(
        lyrics: ParsedLyrics = ParsedLyrics(), suggestedOrder: [Int]? = nil, isBilingual: Bool = false,
        issues: [ComposeIssue] = [], stats: Stats = Stats(), confidence: Confidence = .good, origin: Origin = .rules,
        aiChangedPages: [PageRef] = []
    ) {
        self.lyrics = lyrics
        self.suggestedOrder = suggestedOrder
        self.isBilingual = isBilingual
        self.issues = issues
        self.stats = stats
        self.confidence = confidence
        self.origin = origin
        self.aiChangedPages = aiChangedPages
    }

    /// Không có đoạn nào.
    public var isEmpty: Bool { lyrics.sections.isEmpty }
}
