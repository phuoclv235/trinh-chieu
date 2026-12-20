import Foundation
import Importers

/// Tuỳ chọn chia trang lời bài hát.
public struct LyricsComposeOptions: Sendable, Hashable, Codable {
    /// Lấy từ `Theme.lyrics.maxLinesPerSlide` của mẫu đang áp.
    public var maxLinesPerSlide: Int
    /// 0 là không xét độ dài dòng. Ứng dụng tính từ mẫu thật (PR 3); 36 khi chưa đo được.
    public var maxCharactersPerLine: Int
    /// Số ký tự mỗi dòng lời dịch (Anh). Chữ Anh không dấu, hẹp hơn nên cho dài hơn lời Việt một chút; 0 là theo
    /// `maxCharactersPerLine`. Cùng luật với kho lời Hội Thánh (Phuoc 20/12): Việt 36, Anh 40.
    public var maxTranslationCharactersPerLine: Int
    public var breakLongLines: Bool
    public var removeChords: Bool
    /// Dòng trống trong một đoạn có nhãn là chỗ ngắt trang của bạn.
    public var keepManualPageBreaks: Bool

    public init(
        maxLinesPerSlide: Int = 4, maxCharactersPerLine: Int = 36, maxTranslationCharactersPerLine: Int = 40,
        breakLongLines: Bool = true, removeChords: Bool = true, keepManualPageBreaks: Bool = true
    ) {
        self.maxLinesPerSlide = maxLinesPerSlide
        self.maxCharactersPerLine = maxCharactersPerLine
        self.maxTranslationCharactersPerLine = maxTranslationCharactersPerLine
        self.breakLongLines = breakLongLines
        self.removeChords = removeChords
        self.keepManualPageBreaks = keepManualPageBreaks
    }

    /// Số dòng mỗi thứ tiếng của trang gọn (Phuoc 20/12: "Chia để slide gọn, 2 dòng thôi"): Trợ lý soạn chia bản
    /// nháp lời bài hát theo số này khi bạn chưa chọn số khác; song ngữ là 2 dòng Việt kèm 2 dòng Anh.
    public static let compactLinesPerLanguage = 2

    /// Số dòng kẹp về 1...12; số ký tự là 0 (không xét) hoặc kẹp về 12...200. Lời dịch: 0 là theo lời chính.
    public var validated: LyricsComposeOptions {
        var options = self
        options.maxLinesPerSlide = min(max(maxLinesPerSlide, 1), 12)
        options.maxCharactersPerLine = maxCharactersPerLine <= 0 ? 0 : min(max(maxCharactersPerLine, 12), 200)
        if options.maxCharactersPerLine == 0 {
            options.maxTranslationCharactersPerLine = 0
        } else if maxTranslationCharactersPerLine <= 0 {
            options.maxTranslationCharactersPerLine = options.maxCharactersPerLine
        } else {
            options.maxTranslationCharactersPerLine = min(max(maxTranslationCharactersPerLine, 12), 200)
        }
        return options
    }

    /// Số ký tự tối đa một dòng của lời chính (`translation == false`) hay lời dịch.
    public func characterLimit(translation: Bool) -> Int {
        guard maxCharactersPerLine > 0 else { return 0 }
        return translation && maxTranslationCharactersPerLine > 0
            ? maxTranslationCharactersPerLine : maxCharactersPerLine
    }

    private enum CodingKeys: String, CodingKey {
        case maxLinesPerSlide, maxCharactersPerLine, maxTranslationCharactersPerLine, breakLongLines, removeChords
        case keepManualPageBreaks
    }

    /// Đọc được cả bản ghi cũ chưa có `maxTranslationCharactersPerLine` (khi đó theo lời chính).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        maxLinesPerSlide = try container.decode(Int.self, forKey: .maxLinesPerSlide)
        maxCharactersPerLine = try container.decode(Int.self, forKey: .maxCharactersPerLine)
        maxTranslationCharactersPerLine =
            try container.decodeIfPresent(Int.self, forKey: .maxTranslationCharactersPerLine) ?? 0
        breakLongLines = try container.decode(Bool.self, forKey: .breakLongLines)
        removeChords = try container.decode(Bool.self, forKey: .removeChords)
        keepManualPageBreaks = try container.decode(Bool.self, forKey: .keepManualPageBreaks)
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
