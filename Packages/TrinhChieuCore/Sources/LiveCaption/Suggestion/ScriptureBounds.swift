import Foundation
import Scripture

/// Số chương của mỗi sách và số câu của mỗi chương, nạp một lần từ bản dịch. Thuần, tra đồng bộ.
///
/// Dùng để bỏ địa chỉ không có thật ("Giăng 99:1") và hiểu địa chỉ nối tiếp ("câu kế" ở câu cuối chương).
public struct ScriptureBounds: Sendable, Hashable {
    /// Mã OSIS tới số câu của chương 1, 2, …; 0 là chương không có trong bản dịch.
    private let counts: [String: [Int]]

    /// Một sách có nhiều chương hơn mức này là dữ liệu hỏng (Thi Thiên có 150 chương).
    static let maxChapters = 200
    /// Một chương có nhiều câu hơn mức này là dữ liệu hỏng (Thi Thiên 119 có 176 câu).
    static let maxVerses = 999

    public init(verseCounts: [String: [Int]]) {
        var clean: [String: [Int]] = [:]
        for (book, list) in verseCounts where !book.isEmpty && !list.isEmpty {
            clean[book] = list.prefix(Self.maxChapters).map { min(max($0, 0), Self.maxVerses) }
        }
        counts = clean
    }

    /// Đọc từ bản dịch: `books()` và `verseCount(book:chapter:)`, không đọc chữ.
    public init(translation: BibleTranslation) {
        var list: [String: [Int]] = [:]
        for book in translation.books() where book.chapters > 0 {
            let chapters = min(book.chapters, Self.maxChapters)
            list[book.osis] = (1...chapters).map { translation.verseCount(book: book.osis, chapter: $0) }
        }
        self.init(verseCounts: list)
    }

    /// Bản dịch chưa nhập hoặc không có sách nào: không kiểm được.
    public var isEmpty: Bool { counts.isEmpty }

    /// Số chương của sách; 0 nếu không có sách.
    public func chapterCount(_ book: String) -> Int {
        counts[book]?.count ?? 0
    }

    /// Số câu của chương; 0 nếu không có chương.
    public func verseCount(_ book: String, chapter: Int) -> Int {
        guard chapter >= 1, let list = counts[book], chapter <= list.count else { return 0 }
        return list[chapter - 1]
    }

    /// Địa chỉ nằm trọn trong bản dịch. Dải có câu cuối vượt chương thì cắt về câu cuối của chương; còn lại (sách
    /// lạ, chương hay câu đầu không có, chương cuối vượt sách, đoạn ngược) trả nil.
    public func validated(_ reference: ScriptureReference) -> ScriptureReference? {
        guard !reference.ranges.isEmpty else { return nil }
        var changed = false
        var ranges: [VerseRange] = []
        for range in reference.ranges {
            guard let checked = validated(range) else { return nil }
            if checked != range { changed = true }
            ranges.append(checked)
        }
        return changed ? ScriptureReference(ranges: ranges) : reference
    }

    func validated(_ range: VerseRange) -> VerseRange? {
        let chapters = chapterCount(range.book)
        guard range.startChapter >= 1, range.startChapter <= chapters, range.endChapter >= range.startChapter,
            range.endChapter <= chapters
        else { return nil }
        switch (range.startVerse, range.endVerse) {
        case (nil, nil):
            for chapter in range.startChapter...range.endChapter where verseCount(range.book, chapter: chapter) == 0 {
                return nil
            }
            return range
        case (let start?, let end?):
            let firstCount = verseCount(range.book, chapter: range.startChapter)
            let lastCount = verseCount(range.book, chapter: range.endChapter)
            guard start >= 1, start <= firstCount, lastCount > 0, end >= 1 else { return nil }
            if range.startChapter == range.endChapter, end < start { return nil }
            var checked = range
            checked.endVerse = min(end, lastCount)
            return checked
        default:
            return nil
        }
    }
}
