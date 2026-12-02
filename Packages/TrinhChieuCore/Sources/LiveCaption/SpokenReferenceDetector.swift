import Foundation
import Scripture
import VietText

/// Một địa chỉ câu Kinh Thánh tìm thấy trong lời nói.
public struct SpokenReference: Sendable, Hashable {
    /// Vị trí của địa chỉ trong chuỗi đã đưa vào ``SpokenReferenceDetector/detect(in:language:)``.
    public var range: Range<String.Index>
    public var reference: ScriptureReference

    public init(range: Range<String.Index>, reference: ScriptureReference) {
        self.range = range
        self.reference = reference
    }
}

/// Tìm địa chỉ câu Kinh Thánh trong lời nói đã chép thành chữ: "Giăng đoạn ba câu mười sáu", "John chapter three
/// verse sixteen", "Thi Thiên 23", "Romans 8:28".
///
/// Thận trọng: chỉ nhận khi ``ReferenceParser`` trả ``ParseResult/reference(_:)``. Tên sách trùng từ thường hoặc
/// tên người ("Giăng", "Mác", "John", "Mark", "Acts", "Job", "Numbers"…) chỉ nhận khi sau nó có từ khoá chương,
/// câu, dạng `số:số` hoặc hai số liền nhau. Không kiểm chương, câu có tồn tại (việc của `BibleTranslation`).
public struct SpokenReferenceDetector: Sendable {
    public let parser: ReferenceParser
    private let names: [CaptionLanguage: [BookName]]
    /// Cùng các cách gọi đó, nhóm theo khoá từ đầu (giữ thứ tự tên dài trước): mỗi mẩu chỉ so với vài tên.
    private let namesByFirstKey: [CaptionLanguage: [String: [BookName]]]

    public init(parser: ReferenceParser = ReferenceParser()) {
        self.parser = parser
        let names: [CaptionLanguage: [BookName]] = [
            .vietnamese: Self.bookNames(parser.catalog, language: .vietnamese),
            .english: Self.bookNames(parser.catalog, language: .english),
        ]
        self.names = names
        self.namesByFirstKey = names.mapValues { list in Dictionary(grouping: list) { $0.keys[0] } }
    }

    public func detect(in text: String, language: CaptionLanguage) -> [SpokenReference] {
        let words = Vocabulary(language)
        let tokens = SpokenTokenizer.tokenize(text, language: language)
        let nameLanguage: CaptionLanguage = language == .english ? .english : .vietnamese
        let names = self.names[nameLanguage] ?? []
        let byFirstKey = namesByFirstKey[nameLanguage] ?? [:]
        var result: [SpokenReference] = []
        var index = 0
        while index < tokens.count {
            if let found = match(at: index, tokens: tokens, names: names, byFirstKey: byFirstKey, words: words) {
                let range = tokens[found.first].range.lowerBound..<tokens[found.last].range.upperBound
                result.append(SpokenReference(range: range, reference: found.reference))
                index = found.last + 1
            } else {
                index += 1
            }
        }
        return result
    }

    // MARK: - Tên sách

    /// Một cách gọi tên sách: các từ đã gộp dấu ("co rinh to"), sách, và cách gọi này có phải phần tên sau số thứ
    /// tự hay không ("Cô-rinh-tô" của "I Cô-rinh-tô").
    struct BookName: Sendable {
        var keys: [String]
        var book: Book
        var needsOrdinal: Bool
    }

    static func nameKeys(_ name: String) -> [String] {
        SpokenTokenizer.scan(name).compactMap(\.folded)
    }

    static func bookNames(_ catalog: BookCatalog, language: CaptionLanguage) -> [BookName] {
        var result: [BookName] = []
        for book in catalog.books {
            let full = language == .english ? book.nameEn : book.nameVi
            let aliases = (language == .english ? book.aliasesEn : book.aliases).filter { $0.contains(" ") }
            let extra = language == .english && book.osis == "Ps" ? ["Psalm"] : []
            for name in [full] + aliases + extra {
                var keys = nameKeys(name)
                var needsOrdinal = false
                if book.numberPrefix != nil, let first = keys.first, ordinalKeys.contains(first) {
                    keys.removeFirst()
                    needsOrdinal = true
                } else if book.numberPrefix != nil, name.first.map(SpokenTokenizer.isDigit) == true {
                    // "1 Corinthians": số thứ tự là chữ số nên `scan` không trả từ; phần còn lại là tên.
                    needsOrdinal = true
                }
                if !keys.isEmpty {
                    result.append(BookName(keys: keys, book: book, needsOrdinal: needsOrdinal))
                }
            }
        }
        // Tên dài trước để "Song of Songs" thắng các tên ngắn hơn bắt đầu giống vậy.
        return result.sorted { $0.keys.count > $1.keys.count }
    }

    /// Sách mà tên trùng từ thường hoặc tên người: cần từ khoá chương, câu hoặc hai số mới nhận.
    static let ambiguousVietnamese: Set<String> = [
        "John", "Mark", "Job", "Prov", "Eccl", "Phil", "Rom", "Acts", "Lam", "Exod", "Judg",
    ]
    /// Tiếng Anh: chỉ các sách sau được nêu chương mà không cần từ khoá; sách có số thứ tự cũng vậy.
    static let unambiguousEnglish: Set<String> = [
        "Gen", "Exod", "Lev", "Deut", "Ps", "Isa", "Jer", "Ezek", "Rom", "Gal", "Eph", "Phil", "Col", "Heb",
    ]

    static func isAmbiguous(_ book: Book, language: CaptionLanguage, hasOrdinal: Bool) -> Bool {
        if hasOrdinal { return false }
        if language == .english { return !unambiguousEnglish.contains(book.osis) }
        return ambiguousVietnamese.contains(book.osis)
    }

    // MARK: - So mẫu

    struct Vocabulary {
        var chapter: Set<String>
        var verse: Set<String>
        var through: Set<String>
        var ordinalWords: [String: Int]
        var language: CaptionLanguage

        init(_ language: CaptionLanguage) {
            self.language = language
            if language == .english {
                chapter = ["chapter"]
                verse = ["verse", "verses"]
                through = ["through", "thru", "to"]
                ordinalWords = ["first": 1, "second": 2, "third": 3]
            } else {
                chapter = ["đoạn", "chương"]
                verse = ["câu"]
                through = ["đến", "tới"]
                ordinalWords = ["i": 1, "ii": 2, "iii": 3]
            }
        }
    }

    struct Found {
        var first: Int
        var last: Int
        var reference: ScriptureReference
    }

    private func match(
        at index: Int, tokens: [SpokenToken], names: [BookName], byFirstKey: [String: [BookName]], words: Vocabulary
    ) -> Found? {
        guard let folded = tokens[index].folded, let candidates = byFirstKey[folded] else { return nil }
        for name in candidates {
            let end = index + name.keys.count
            guard end <= tokens.count,
                zip(tokens[index..<end], name.keys).allSatisfy({ $0.folded == $1 })
            else { continue }

            var first = index
            var after = end
            var book = name.book
            if name.needsOrdinal {
                guard let ordinal = ordinal(before: index, after: end, tokens: tokens, words: words),
                    let numbered = numberedBook(name, ordinal: ordinal.value)
                else { continue }
                book = numbered
                first = ordinal.first
                after = max(after, ordinal.afterName)
            } else if names.contains(where: { $0.needsOrdinal && $0.keys == name.keys }),
                let ordinal = ordinal(before: index, after: end, tokens: tokens, words: words),
                ordinal.value <= 3,
                let numbered = names.first(where: { $0.needsOrdinal && $0.keys == name.keys })
                    .flatMap({ numberedBook($0, ordinal: ordinal.value) })
            {
                // "I Giăng", "First John": cùng phần tên với sách không số, có số thứ tự thì là sách có số.
                book = numbered
                first = ordinal.first
                after = max(after, ordinal.afterName)
            }
            let hasOrdinal = book.numberPrefix != nil
            guard let tail = chapterVerse(from: after, tokens: tokens, words: words) else { return nil }
            if !tail.isExplicit && Self.isAmbiguous(book, language: words.language, hasOrdinal: hasOrdinal) {
                return nil
            }
            var input = "\(book.nameVi) \(tail.chapter)"
            if let verse = tail.verse { input += ":\(verse)" }
            if let endVerse = tail.endVerse { input += "-\(endVerse)" }
            guard case .reference(let reference) = parser.parse(input) else { return nil }
            return Found(first: first, last: tail.last, reference: reference)
        }
        return nil
    }

    /// Sách có số thứ tự `ordinal` mà phần tên (tiếng Việt hoặc tiếng Anh, bỏ số thứ tự) trùng `name.keys`.
    private func numberedBook(_ name: BookName, ordinal: Int) -> Book? {
        parser.catalog.books.first { candidate in
            guard candidate.numberPrefix == ordinal else { return false }
            let base = [candidate.nameVi, candidate.nameEn].map {
                Self.nameKeys($0).filter { !Self.ordinalKeys.contains($0) }
            }
            return base.contains(name.keys)
        }
    }

    static let ordinalKeys: Set<String> = ["1", "2", "3", "i", "ii", "iii"]

    struct Ordinal {
        var value: Int
        /// Mẩu đầu tiên của địa chỉ (số thứ tự đứng trước tên), hoặc chính tên.
        var first: Int
        /// Mẩu ngay sau phần đã dùng (tên, hoặc "thứ nhất" đứng sau tên).
        var afterName: Int
    }

    /// Số thứ tự của sách: đứng trước tên ("1", "I", "First") hoặc, tiếng Việt, đứng sau ("Cô-rinh-tô thứ nhất").
    private func ordinal(before index: Int, after end: Int, tokens: [SpokenToken], words: Vocabulary) -> Ordinal? {
        if index > 0 {
            let previous = tokens[index - 1]
            if previous.isDigitNumber, let value = previous.number, (1...3).contains(value) {
                return Ordinal(value: value, first: index - 1, afterName: end)
            }
            if let lower = previous.lower, let value = words.ordinalWords[lower] {
                return Ordinal(value: value, first: index - 1, afterName: end)
            }
        }
        if words.language != .english, end + 1 < tokens.count, tokens[end].lower == "thứ" {
            let next = tokens[end + 1]
            let value: Int? =
                switch next.lower ?? "" {
                case "nhất": 1
                case "nhì": 2
                default: next.number.flatMap { (2...3).contains($0) ? $0 : nil }
                }
            if let value { return Ordinal(value: value, first: index, afterName: end + 2) }
        }
        return nil
    }

    struct ChapterVerse {
        var chapter: Int
        var verse: Int?
        var endVerse: Int?
        /// Có từ khoá chương, câu, dấu ":" hoặc hai số liền nhau.
        var isExplicit: Bool
        var last: Int
    }

    /// `[chương|đoạn|chapter] <số> [câu|verse|:] <số> [đến|tới|through|to|-] [câu|verse] <số>`.
    private func chapterVerse(from start: Int, tokens: [SpokenToken], words: Vocabulary) -> ChapterVerse? {
        var index = start
        var explicit = false
        func lower(_ i: Int) -> String? { i < tokens.count ? tokens[i].lower : nil }
        func number(_ i: Int) -> Int? { i < tokens.count ? tokens[i].number : nil }

        if let word = lower(index), words.chapter.contains(word) {
            explicit = true
            index += 1
        }
        guard let chapter = number(index) else { return nil }
        var result = ChapterVerse(chapter: chapter, isExplicit: explicit, last: index)
        index += 1

        var verse: Int?
        if index < tokens.count, tokens[index].kind == .colon, let value = number(index + 1) {
            verse = value
            index += 2
        } else if let word = lower(index), words.verse.contains(word), let value = number(index + 1) {
            verse = value
            index += 2
        } else if let value = number(index), !Self.isUnitWord(tokens[index], words: words) {
            verse = value
            index += 1
        }
        guard let verse else { return result }
        result.verse = verse
        result.isExplicit = true
        result.last = index - 1

        var rangeIndex = index
        if rangeIndex < tokens.count, tokens[rangeIndex].kind == .dash {
            rangeIndex += 1
        } else if let word = lower(rangeIndex), words.through.contains(word) {
            rangeIndex += 1
        } else {
            return result
        }
        if let word = lower(rangeIndex), words.verse.contains(word) { rangeIndex += 1 }
        if let endVerse = number(rangeIndex) {
            result.endVerse = endVerse
            result.last = rangeIndex
        }
        return result
    }

    /// "Rô-ma hai năm": chữ "năm" đứng ngay sau một số đọc bằng chữ thường là "năm" (thời gian), không phải số câu.
    private static func isUnitWord(_ token: SpokenToken, words: Vocabulary) -> Bool {
        guard words.language != .english, case .number(_, true, let last) = token.kind else { return false }
        return last == "năm"
    }
}

// MARK: - Địa chỉ đang đọc dở (TP.3b)

extension SpokenReferenceDetector {
    /// Chữ số đọc bằng chữ mà nói tiếp còn thành số khác: "mười" → "mười sáu", "hai mươi" → "hai mươi ba".
    static let openNumberWords: Set<String> = [
        "mười", "mươi", "hăm", "trăm", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
        "hundred",
    ]
    /// Từ được phép đứng giữa tên sách và số trong một địa chỉ, ngoài từ khoá chương, câu, "đến".
    static let ordinalTailWords: Set<String> = ["thứ", "nhất", "nhì"]
    /// Chỉ xét chừng này mẩu cuối: tên sách dài nhất cộng phần chương, câu.
    static let openReferenceWindow = 12

    /// `text` dừng giữa chừng một địa chỉ đang đọc: tên sách chưa có chương ("… sách Giăng"), một phần của tên nhiều
    /// từ ("Sáng thế"), từ khoá chương hay câu chưa có số ("Giăng đoạn", "Giăng ba câu"), mới có chương ("Giăng
    /// ba"), hoặc số đang đọc dở ("Giăng ba câu mười"). Dùng để không chốt một cụm phụ đề ở giữa địa chỉ (TP.3b).
    ///
    /// Thận trọng theo hướng chờ: nhận nhầm chỉ làm cụm chờ thêm, không làm mất chữ.
    public func endsInsideReference(_ text: String, language: CaptionLanguage) -> Bool {
        let words = Vocabulary(language)
        let tokens = SpokenTokenizer.tokenize(text, language: language)
        guard !tokens.isEmpty else { return false }
        let nameLanguage: CaptionLanguage = language == .english ? .english : .vietnamese
        let byFirstKey = namesByFirstKey[nameLanguage] ?? [:]
        let lowest = max(0, tokens.count - Self.openReferenceWindow)
        for start in stride(from: tokens.count - 1, through: lowest, by: -1) {
            guard let folded = tokens[start].folded, let candidates = byFirstKey[folded] else { continue }
            for name in candidates {
                let available = tokens.count - start
                let compared = min(available, name.keys.count)
                guard zip(tokens[start..<(start + compared)], name.keys).allSatisfy({ $0.folded == $1 }) else {
                    continue
                }
                if available < name.keys.count {
                    // Một phần tên nhiều từ ở cuối ("Sáng thế"); một từ thì quá dễ trùng từ thường.
                    if available >= 2 { return true }
                    continue
                }
                return Self.isOpenTail(tokens[(start + name.keys.count)...], words: words)
            }
        }
        return false
    }

    /// Phần sau tên sách còn đang đọc dở: chỉ gồm từ khoá, số, dấu và còn thiếu câu hoặc dừng ở chỗ chưa xong.
    private static func isOpenTail(_ tail: ArraySlice<SpokenToken>, words: Vocabulary) -> Bool {
        var numbers = 0
        for token in tail {
            switch token.kind {
            case .number:
                numbers += 1
            case .colon, .dash:
                continue
            case .word(let lower, _):
                let known =
                    words.chapter.contains(lower) || words.verse.contains(lower) || words.through.contains(lower)
                    || ordinalTailWords.contains(lower) || words.ordinalWords[lower] != nil
                // Từ khác: địa chỉ (nếu có) đã xong trước đó.
                if !known { return false }
            }
        }
        guard let last = tail.last else { return true }
        switch last.kind {
        case .word, .colon, .dash:
            return true
        case .number(_, _, let lastWord):
            if numbers < 2 { return true }
            return lastWord.map { openNumberWords.contains($0) } ?? false
        }
    }
}
