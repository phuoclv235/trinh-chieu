import CoreModel
import Foundation

/// Tuỳ chọn chia câu thành trang.
public struct ScriptureLayoutOptions: Sendable, Hashable {
    /// Số ký tự tối đa của phần thân một trang, kể cả số câu.
    public var maxCharactersPerSlide: Int
    /// Có phần tử chữ ghi địa chỉ câu (`slot = reference`) hay không.
    public var showReference: Bool
    public var verseNumbers: VerseNumberStyle

    public init(
        maxCharactersPerSlide: Int = 220, showReference: Bool = true, verseNumbers: VerseNumberStyle = .superscript
    ) {
        self.maxCharactersPerSlide = maxCharactersPerSlide
        self.showReference = showReference
        self.verseNumbers = verseNumbers
    }

    /// Lấy từ thiết lập Kinh Thánh của mẫu trình bày.
    public init(settings: ScriptureSettings) {
        self.init(
            maxCharactersPerSlide: settings.maxCharactersPerSlide, showReference: settings.showReference,
            verseNumbers: settings.verseNumbers
        )
    }
}

/// Chia các câu Kinh Thánh thành trang chiếu.
///
/// Quy tắc:
/// 1. Gom câu liên tiếp vào một trang khi tổng ký tự (kể cả số câu) không vượt `maxCharactersPerSlide`. Sang sách
///    khác, hoặc nhảy sang chương không liền kề, thì sang trang mới.
/// 2. Câu dài hơn giới hạn được tách tại ranh giới câu văn (". ", "? ", "! ", "; ", ": ", ", ") gần điểm chia đều
///    nhất mà mỗi phần không vượt giới hạn; không có thì tách tại khoảng trắng gần nhất. Không cắt giữa một từ (trừ
///    khi một từ dài hơn cả giới hạn).
/// 3. Trang có phần tử chữ `slot = body` và, nếu `showReference`, phần tử chữ `slot = reference` ghi địa chỉ các câu
///    trên trang cùng tên viết tắt bản dịch: "Giăng 3:16–17 (TT1925)".
/// 4. `id` của trang (và của phần tử) sinh tất định từ mã bản dịch, sách, chương, câu đầu và phần tách.
public struct ScriptureSlideBuilder: Sendable {
    public let catalog: BookCatalog

    /// Khoảng cách giữa số câu chỉ số trên và chữ: khoảng trắng hẹp không ngắt dòng (U+202F).
    static let verseNumberSeparator = "\u{202F}"

    public init(catalog: BookCatalog = .standard) {
        self.catalog = catalog
    }

    /// Chia trang cho một bản dịch đã mở: lấy mã và tên viết tắt từ `translation`. `secondary`: câu của bản dịch
    /// thứ hai (song ngữ), xem ``slides(for:verses:translationCode:translationName:options:secondary:)``.
    public func slides(
        for ref: ScriptureReference, verses: [Verse], translation: TranslationInfo, options: ScriptureLayoutOptions,
        secondary: [Verse] = []
    ) -> [Slide] {
        slides(
            for: ref, verses: verses, translationCode: translation.code,
            translationName: translation.displayAbbreviation, options: options, secondary: secondary
        )
    }

    /// Phần trang dành cho bản dịch chính khi chiếu song ngữ (bản thứ hai cần chỗ gần bằng).
    static let bilingualShare = 0.55

    /// Chia trang.
    ///
    /// - Parameters:
    ///   - ref: địa chỉ đã phân tích; `verses` là kết quả tra địa chỉ này, theo đúng thứ tự.
    ///   - translationCode: mã bản dịch, dùng sinh `id` tất định.
    ///   - translationName: tên viết tắt ghi trong ngoặc sau địa chỉ ("TT1925"); rỗng thì không ghi ngoặc.
    ///   - secondary: câu của bản dịch thứ hai cho cùng địa chỉ (song ngữ, ví dụ KJV). Có thì mỗi trang chứa ít câu
    ///     hơn, và dưới chữ bản chính có dòng `//` rồi các câu tương ứng của bản thứ hai (cách chia lời song ngữ
    ///     của bài hát, ``BilingualLyrics``). Câu bản chính bị tách nhiều phần thì câu bản thứ hai cũng chia bấy nhiêu
    ///     phần theo tỉ lệ độ dài, mỗi trang mang đúng phần tương ứng (Phuoc thử #122: trang 1 đã hiện trọn câu KJV).
    public func slides(
        for ref: ScriptureReference, verses: [Verse], translationCode: String, translationName: String,
        options: ScriptureLayoutOptions, secondary: [Verse] = []
    ) -> [Slide] {
        let full = max(1, options.maxCharactersPerSlide)
        let limit = secondary.isEmpty ? full : max(1, Int(Double(full) * Self.bilingualShare))
        var parallel: [String: Verse] = [:]
        for verse in secondary {
            parallel[Self.place(verse)] = verse
        }
        var pages: [[Piece]] = []
        var current: [Piece] = []
        var currentLength = 0
        var previous: Verse?
        var partCounts: [String: Int] = [:]

        for verse in verses {
            if let previous, !Self.continues(previous, with: verse), !current.isEmpty {
                pages.append(current)
                current = []
                currentLength = 0
            }
            previous = verse
            let text = Self.numberPrefix(verse.verse, style: options.verseNumbers) + Self.clean(verse.text)
            let parts = TextSplitter.split(text, limit: limit)
            partCounts[Self.place(verse)] = parts.count
            for (index, part) in parts.enumerated() {
                let piece = Piece(verse: verse, part: index, text: part)
                let added = current.isEmpty ? part.count : part.count + 1
                if !current.isEmpty, currentLength + added > limit {
                    pages.append(current)
                    current = []
                    currentLength = 0
                }
                currentLength += current.isEmpty ? part.count : part.count + 1
                current.append(piece)
            }
        }
        if !current.isEmpty { pages.append(current) }

        return pages.map { page in
            makeSlide(
                page, translationCode: translationCode, translationName: translationName, options,
                parallel: Self.parallelText(page, in: parallel, partCounts: partCounts, options))
        }
    }

    static func place(_ verse: Verse) -> String {
        "\(verse.book).\(verse.chapter).\(verse.verse)"
    }

    /// Chữ bản thứ hai cho các phần câu trên trang: câu bản chính chia `partCounts[câu]` phần thì câu bản thứ hai
    /// chia bấy nhiêu phần theo độ dài (``TextSplitter/proportional(_:parts:)``), trang lấy đúng phần của nó. `nil`
    /// khi không có chữ nào.
    static func parallelText(
        _ pieces: [Piece], in parallel: [String: Verse], partCounts: [String: Int] = [:],
        _ options: ScriptureLayoutOptions
    ) -> String? {
        guard !parallel.isEmpty else { return nil }
        let texts = pieces.compactMap { piece -> String? in
            let key = place(piece.verse)
            guard let verse = parallel[key] else { return nil }
            let text = clean(verse.text)
            guard !text.isEmpty else { return nil }
            let parts = TextSplitter.proportional(text, parts: max(1, partCounts[key] ?? 1))
            guard parts.indices.contains(piece.part), !parts[piece.part].isEmpty else { return nil }
            let prefix = piece.part == 0 ? numberPrefix(verse.verse, style: options.verseNumbers) : ""
            return prefix + parts[piece.part]
        }
        return texts.isEmpty ? nil : texts.joined(separator: " ")
    }

    // MARK: - Nội bộ

    /// Một câu, hoặc một phần của câu dài đã tách.
    struct Piece {
        var verse: Verse
        var part: Int
        var text: String
    }

    private func makeSlide(
        _ pieces: [Piece], translationCode: String, translationName: String, _ options: ScriptureLayoutOptions,
        parallel: String? = nil
    ) -> Slide {
        let first = pieces[0]
        let place = "\(first.verse.book).\(first.verse.chapter).\(first.verse.verse)"
        let key = "scripture:\(translationCode):\(place):\(first.part)"
        let reference = ReferenceFormatter.format(Self.ranges(of: pieces.map(\.verse)), catalog: catalog, dash: "–")
        let main = pieces.map(\.text).joined(separator: " ")
        let body = parallel.map { main + "\n//\n" + $0 } ?? main
        var elements: [Element] = [.text(TextElement(id: UUID(hashing: key + ":body"), slot: .body, text: body))]
        if options.showReference {
            let label = translationName.isEmpty ? reference : "\(reference) (\(translationName))"
            elements.append(.text(TextElement(id: UUID(hashing: key + ":reference"), slot: .reference, text: label)))
        }
        return Slide(id: UUID(hashing: key), label: reference, elements: elements)
    }

    /// Câu `next` có nối tiếp được trên cùng trang với `previous` không: cùng sách, và cùng chương hoặc sang đầu
    /// chương kế.
    static func continues(_ previous: Verse, with next: Verse) -> Bool {
        guard previous.book == next.book else { return false }
        if previous.chapter == next.chapter { return true }
        return next.chapter == previous.chapter + 1 && next.verse == 1
    }

    /// Gom các câu (đã bỏ trùng phần tách) thành đoạn để ghi địa chỉ: câu liền nhau thành một đoạn.
    static func ranges(of verses: [Verse]) -> [VerseRange] {
        var ranges: [VerseRange] = []
        for verse in verses {
            if var last = ranges.last, last.book == verse.book, let endVerse = last.endVerse {
                if last.endChapter == verse.chapter && endVerse == verse.verse {
                    continue
                }
                let sameChapterNext = last.endChapter == verse.chapter && verse.verse == endVerse + 1
                let nextChapterStart = verse.chapter == last.endChapter + 1 && verse.verse == 1
                if sameChapterNext || nextChapterStart {
                    last.endChapter = verse.chapter
                    last.endVerse = verse.verse
                    ranges[ranges.count - 1] = last
                    continue
                }
            }
            ranges.append(.verse(verse.book, verse.chapter, verse.verse))
        }
        return ranges
    }

    /// Bỏ khoảng trắng thừa: xuống dòng và khoảng trắng liên tiếp thành một khoảng trắng.
    static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func numberPrefix(_ verse: Int, style: VerseNumberStyle) -> String {
        switch style {
        case .none:
            return ""
        case .superscript:
            return superscript(verse) + verseNumberSeparator
        }
    }

    /// 16 → "¹⁶".
    static func superscript(_ number: Int) -> String {
        let digits: [Character] = ["⁰", "¹", "²", "³", "⁴", "⁵", "⁶", "⁷", "⁸", "⁹"]
        return String(String(number).compactMap { $0.wholeNumberValue.map { digits[$0] } })
    }
}

/// Tách chữ dài thành các phần không vượt giới hạn ký tự.
enum TextSplitter {
    /// Dấu kết thúc vế câu, tách ngay sau dấu (và sau ngoặc kép, ngoặc đơn đóng nếu có).
    static let clauseMarks: Set<Character> = [".", "?", "!", ";", ":", ","]
    static let closingMarks: Set<Character> = ["”", "’", "\"", "'", ")", "»"]

    /// Chia `text` thành ít phần nhất có thể; mỗi lần cắt chọn điểm gần chỗ chia đều nhất, ưu tiên ranh giới vế câu
    /// rồi mới tới khoảng trắng.
    static func split(_ text: String, limit: Int) -> [String] {
        var remaining = Array(text)
        guard remaining.count > limit else { return [text] }
        var parts: [String] = []
        var partsLeft = Int((Double(remaining.count) / Double(limit)).rounded(.up))
        while remaining.count > limit {
            partsLeft = max(partsLeft, Int((Double(remaining.count) / Double(limit)).rounded(.up)))
            guard let cut = bestCut(remaining, limit: limit, partsLeft: partsLeft) else {
                partsLeft += 1
                if partsLeft > remaining.count {
                    // Một từ dài hơn cả giới hạn: đành cắt cứng.
                    parts.append(String(remaining[..<limit]))
                    remaining = Array(remaining[limit...])
                    partsLeft = 1
                }
                continue
            }
            parts.append(String(remaining[..<cut.end]).trimmingCharacters(in: .whitespaces))
            remaining = Array(remaining[cut.next...])
            partsLeft -= 1
        }
        let tail = String(remaining).trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { parts.append(tail) }
        return parts
    }

    /// Chia `text` đúng `parts` phần theo số ký tự, cắt ở khoảng trắng gần mốc chia đều nhất. Ít từ hơn số phần thì
    /// các phần cuối rỗng. Dùng cho bản thứ hai khi chiếu song ngữ: đi cùng nhịp trang với bản chính.
    static func proportional(_ text: String, parts: Int) -> [String] {
        guard parts > 1 else { return [text] }
        let words = text.split(separator: " ").map(String.init)
        let total = max(1, words.reduce(0) { $0 + $1.count + 1 })
        var result = Array(repeating: [String](), count: parts)
        var consumed = 0
        for word in words {
            // Phần của từ: theo vị trí giữa từ trên tổng độ dài.
            let middle = Double(consumed) + Double(word.count) / 2
            let index = min(parts - 1, Int(middle / Double(total) * Double(parts)))
            result[index].append(word)
            consumed += word.count + 1
        }
        return result.map { $0.joined(separator: " ") }
    }

    /// Điểm cắt: phần đầu là `[0, end)`, phần sau bắt đầu từ `next` (bỏ khoảng trắng ở giữa).
    struct Cut {
        var end: Int
        var next: Int
    }

    /// Chọn điểm cắt sao cho phần đầu không vượt `limit` và phần còn lại vừa `partsLeft - 1` trang.
    static func bestCut(_ characters: [Character], limit: Int, partsLeft: Int) -> Cut? {
        guard partsLeft >= 2 else { return nil }
        let total = characters.count
        let ideal = Double(total) / Double(partsLeft)
        let restCapacity = limit * (partsLeft - 1)
        var bestClause: (cut: Cut, distance: Double)?
        var bestSpace: (cut: Cut, distance: Double)?

        for index in characters.indices where characters[index] == " " {
            var next = index
            while next < total && characters[next] == " " { next += 1 }
            let end = index
            guard end > 0, end <= limit, total - next <= restCapacity, next < total else { continue }
            let distance = abs(Double(end) - ideal)
            let cut = Cut(end: end, next: next)
            var last = end - 1
            while last > 0 && closingMarks.contains(characters[last]) { last -= 1 }
            if clauseMarks.contains(characters[last]), bestClause.map({ distance < $0.distance }) ?? true {
                bestClause = (cut, distance)
            }
            if bestSpace.map({ distance < $0.distance }) ?? true {
                bestSpace = (cut, distance)
            }
        }
        return bestClause?.cut ?? bestSpace?.cut
    }
}
