import CoreModel
import Foundation
import LibraryIndex
import Scripture
import VietText

/// Dựng kết quả Tìm mọi thứ (`⌘F`) từ kết quả chỉ mục. Hàm thuần: không đọc thư viện, không đọc đĩa (trừ chữ câu Kinh
/// Thánh của địa chỉ đầy đủ, đọc từ bản dịch đã mở).
///
/// Quy tắc (đặc tả T1.25 mục 5 điểm 8):
/// 1. Media chia nhóm theo ngăn (Lớp phủ, Clip, Nền; media chưa xếp tay theo ngăn gợi ý), âm thanh riêng một nhóm.
/// 2. Bộ trình chiếu chia Bài hát và bộ khác; tên bài không chứa từ đã gõ thì kèm dòng lời chứa từ đó.
/// 3. Kinh Thánh: địa chỉ đầy đủ đứng đầu (kèm chữ câu đầu), mới có tên sách thì gợi ý sách, rồi các câu có chứa từ đã
///    gõ (chỉ mục câu của bản dịch đang chọn). Truy vấn toàn số không tìm Kinh Thánh (là số thánh ca).
/// 4. Mẫu trình bày theo tên.
/// Trong mỗi nhóm giữ thứ tự điểm của chỉ mục; mỗi nhóm tối đa ``limits`` dòng.
public struct EverythingSearch: Sendable {
    /// Số dòng tối đa của mỗi nhóm.
    public static let limits: [EverythingGroup: Int] = [
        .overlay: 6, .clip: 6, .background: 6, .audio: 6, .songs: 8, .presentations: 4, .scripture: 6, .themes: 4,
    ]
    /// Số mục tối đa lấy từ chỉ mục cho media, bộ trình chiếu, mẫu (một truy vấn chung).
    public static let libraryQueryLimit = 120
    /// Số câu Kinh Thánh tối đa lấy từ chỉ mục.
    public static let verseQueryLimit = 40
    /// Truy vấn gộp dấu ngắn hơn chừng này ký tự thì không tìm trong nội dung câu (một chữ cái khớp gần hết Kinh Thánh).
    public static let minimumVerseQueryLength = 2
    /// Độ dài tối đa của đoạn chữ kèm dòng.
    public static let snippetLength = 72
    /// Số sách gợi ý tối đa khi mới gõ tên sách.
    public static let bookSuggestionLimit = 3

    public let parser: ReferenceParser

    public init(parser: ReferenceParser = ReferenceParser()) {
        self.parser = parser
    }

    /// Có tìm trong nội dung câu Kinh Thánh cho truy vấn này không.
    public static func searchesVerses(_ query: String) -> Bool {
        let folded = VietText.fold(query)
        return folded.count >= minimumVerseQueryLength && !isNumber(folded)
    }

    static func isNumber(_ folded: String) -> Bool {
        !folded.isEmpty && folded.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Dựng kết quả.
    ///
    /// - Parameters:
    ///   - query: chữ trong ô.
    ///   - hits: kết quả chỉ mục cho media, bộ trình chiếu, mẫu, giữ thứ tự điểm.
    ///   - verseHits: kết quả chỉ mục cho câu Kinh Thánh (`kind == .verse`).
    ///   - translation: bản dịch đang chọn; `nil` thì không có nhóm Kinh Thánh.
    ///   - presentation: tra bộ trình chiếu theo mã; `nil` (đã xoá, chỉ mục cũ) thì bỏ dòng.
    ///   - media: tra media theo mã; `nil` thì bỏ dòng.
    ///   - hasAlpha: ảnh có kênh trong suốt không (ứng dụng đọc từ tệp), để đoán ngăn của ảnh chưa xếp tay.
    public func build(
        query: String,
        hits: [SearchHit],
        verseHits: [SearchHit] = [],
        translation: BibleTranslation? = nil,
        presentation: (UUID) -> Presentation?,
        media: (MediaID) -> MediaAssetInfo?,
        hasAlpha: (MediaID) -> Bool? = { _ in nil }
    ) -> EverythingResult {
        let terms = VietText.queryTerms(query)
        guard !terms.isEmpty else { return .empty }
        let folded = terms.joined(separator: " ")
        let numberQuery = Self.isNumber(folded)

        var rows: [EverythingGroup: [EverythingRow]] = [:]
        var seen = Set<String>()
        for hit in hits where seen.insert(hit.kind.rawValue + ":" + hit.id).inserted {
            switch hit.kind {
            case .media:
                let id = MediaID(hit.id)
                guard let info = media(id) else { continue }
                let role =
                    info.kind == .audio
                    ? nil
                    : info.role
                        ?? MediaRole.suggested(
                            kind: info.kind, duration: info.duration, hasAudio: info.hasAudio, hasAlpha: hasAlpha(id))
                let group = EverythingGroup.media(role: role)
                rows[group, default: []].append(
                    EverythingRow(group: group, target: .media(id), title: info.originalName, media: info))
            case .presentation:
                guard let uuid = UUID(uuidString: hit.id), let document = presentation(uuid) else { continue }
                let group: EverythingGroup = document.kind == .generic ? .presentations : .songs
                let number = document.song?.number?.trimmingCharacters(in: .whitespaces)
                let snippet =
                    numberQuery || Self.allTermsMatch(terms, in: [document.title, hit.subtitle ?? ""])
                    ? nil : Self.lyricSnippet(document, terms: terms)
                rows[group, default: []].append(
                    EverythingRow(
                        group: group, target: .presentation(id: uuid), title: document.title,
                        number: number?.isEmpty == false ? number : nil, subtitle: Self.authors(document),
                        snippet: snippet))
            case .theme:
                guard let uuid = UUID(uuidString: hit.id) else { continue }
                rows[.themes, default: []].append(
                    EverythingRow(group: .themes, target: .theme(id: uuid), title: hit.title))
            case .plan, .verse:
                continue
            }
        }

        var scriptureSearched = false
        if let translation, !numberQuery {
            scriptureSearched = true
            rows[.scripture] = scriptureRows(
                query: query, terms: terms, verseHits: verseHits, translation: translation)
        }

        var sections: [EverythingSection] = []
        for group in EverythingGroup.allCases {
            guard let groupRows = rows[group], !groupRows.isEmpty else { continue }
            let limit = Self.limits[group] ?? groupRows.count
            sections.append(
                EverythingSection(group: group, rows: Array(groupRows.prefix(limit)), totalCount: groupRows.count))
        }
        return EverythingResult(
            query: query, terms: terms, sections: sections,
            scriptureSearchedButEmpty: scriptureSearched && (rows[.scripture]?.isEmpty ?? true))
    }

    // MARK: - Kinh Thánh

    private func scriptureRows(
        query: String, terms: [String], verseHits: [SearchHit], translation: BibleTranslation
    ) -> [EverythingRow] {
        let code = translation.info.code
        var result: [EverythingRow] = []
        var searchesText = Self.searchesVerses(query)
        switch parser.parse(query) {
        case .reference(let reference):
            // Gõ địa chỉ thì không tìm chữ trong câu: "gi 3 16" không phải lời câu.
            searchesText = false
            if let verses = try? translation.verses(reference), let first = verses.first {
                result.append(
                    EverythingRow(
                        group: .scripture, target: .scripture(translation: code, reference: reference.canonical),
                        title: reference.canonical, snippet: Self.excerpt(first.text, terms: [])))
            }
        case .incomplete(let book):
            var books = [book]
            for candidate in parser.bookCandidates(query, limit: Self.bookSuggestionLimit) where candidate != book {
                books.append(candidate)
            }
            result += books.prefix(Self.bookSuggestionLimit).map { Self.bookRow($0, rest: "") }
        case .ambiguousBook(let candidates, let rest):
            result += candidates.prefix(Self.bookSuggestionLimit).map { Self.bookRow($0, rest: rest) }
        case .invalid:
            break
        }
        guard searchesText else { return result }
        var seen = Set(result.map(\.id))
        for hit in verseHits where hit.kind == .verse {
            guard let range = Self.verseRange(fromIndexID: hit.id, translation: code) else { continue }
            let reference = ScriptureReference(ranges: [range], catalog: parser.catalog)
            let row = EverythingRow(
                group: .scripture, target: .scripture(translation: code, reference: reference.canonical),
                title: reference.canonical, snippet: Self.excerpt(hit.title, terms: terms))
            if seen.insert(row.id).inserted {
                result.append(row)
            }
        }
        return result
    }

    private static func bookRow(_ book: Book, rest: String) -> EverythingRow {
        let tail = rest.trimmingCharacters(in: .whitespaces)
        let text = tail.isEmpty ? book.nameVi + " " : book.nameVi + " " + tail
        return EverythingRow(group: .scripture, target: .bookCompletion(text: text), title: book.nameVi)
    }

    /// Mã chỉ mục của một câu: "bible:<mã bản dịch>:<sách>.<chương>.<câu>".
    public static func verseIndexID(translation: String, verse: Verse) -> String {
        "bible:\(translation):\(verse.book).\(verse.chapter).\(verse.verse)"
    }

    /// Đọc lại mã chỉ mục của câu; khác bản dịch hoặc sai dạng thì `nil`.
    static func verseRange(fromIndexID id: String, translation: String) -> VerseRange? {
        let prefix = "bible:\(translation):"
        guard id.hasPrefix(prefix) else { return nil }
        let parts = id.dropFirst(prefix.count).split(separator: ".")
        guard parts.count == 3, let chapter = Int(parts[1]), let verse = Int(parts[2]), chapter > 0, verse > 0 else {
            return nil
        }
        return .verse(String(parts[0]), chapter, verse)
    }

    // MARK: - Lời bài hát

    private static func authors(_ document: Presentation) -> String? {
        let authors = document.song?.authors.filter { !$0.isEmpty } ?? []
        return authors.isEmpty ? nil : authors.joined(separator: ", ")
    }

    /// Dòng lời đầu tiên chứa mọi từ đã gõ; không có thì dòng chứa nhiều từ nhất (ít nhất một), cắt quanh chỗ khớp.
    static func lyricSnippet(_ document: Presentation, terms: [String]) -> String? {
        var best: (line: String, count: Int)?
        for group in document.groups {
            for slide in group.slides {
                for element in slide.elements {
                    guard case .text(let text) = element else { continue }
                    for line in text.text.split(whereSeparator: \.isNewline) {
                        let line = String(line)
                        let words = Self.words(line)
                        let count = terms.filter { term in Self.termMatches(term, words: words) }.count
                        if count == terms.count {
                            return excerpt(line, terms: terms)
                        }
                        if count > 0, count > (best?.count ?? 0) {
                            best = (line, count)
                        }
                    }
                }
            }
        }
        return best.flatMap { excerpt($0.line, terms: terms) }
    }

    // MARK: - So khớp, cắt chữ

    static func words(_ text: String) -> [String] {
        VietText.foldLoose(text).split(separator: " ").map(String.init)
    }

    /// Mọi phần của từ truy vấn (bỏ dấu câu) là tiền tố của một từ trong `words`.
    static func termMatches(_ term: String, words: [String]) -> Bool {
        let parts = VietText.foldLoose(term).split(separator: " ")
        guard !parts.isEmpty else { return true }
        return parts.allSatisfy { part in words.contains { $0.hasPrefix(part) } }
    }

    static func allTermsMatch(_ terms: [String], in texts: [String]) -> Bool {
        let words = texts.flatMap(Self.words)
        return terms.allSatisfy { termMatches($0, words: words) }
    }

    /// Cắt `text` còn tối đa ``snippetLength`` ký tự (gộp khoảng trắng). Chỗ khớp đầu tiên nằm quá xa đầu dòng thì bắt
    /// đầu từ vài từ trước nó, thêm "…" ở đầu; bị cắt đuôi thì thêm "…" ở cuối.
    public static func excerpt(_ text: String, terms: [String]) -> String? {
        let collapsed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        let limit = snippetLength
        guard collapsed.count > limit else { return collapsed }
        var start = collapsed.startIndex
        var leading = ""
        if let first = highlightRanges(in: collapsed, terms: terms).first {
            let offset = collapsed.distance(from: collapsed.startIndex, to: first.lowerBound)
            if offset > limit / 3 {
                // Lùi về đầu từ, khoảng một phần năm độ dài trước chỗ khớp.
                var index = collapsed.index(first.lowerBound, offsetBy: -(limit / 5))
                while index > collapsed.startIndex, collapsed[collapsed.index(before: index)] != " " {
                    index = collapsed.index(before: index)
                }
                start = index
                leading = "…"
            }
        }
        let rest = collapsed[start...]
        guard rest.count > limit - leading.count else { return leading + rest }
        var cut = String(rest.prefix(limit - leading.count - 1))
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > limit / 2 {
            cut = String(cut[..<space])
        }
        return leading + cut.trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Chỗ khớp của các từ đã gộp dấu trong chữ gốc, để giao diện tô đậm: mỗi từ khớp ở đầu một từ của chữ, không phân
    /// biệt dấu và hoa thường ("giang" tô "Giáng" trong "Đêm Giáng Sinh"). Các khoảng sắp theo vị trí, không chồng nhau.
    public static func highlightRanges(in text: String, terms: [String]) -> [Range<String.Index>] {
        let needles = terms.map { VietText.fold($0) }.filter { !$0.isEmpty }.map(Array.init)
        guard !needles.isEmpty, !text.isEmpty else { return [] }
        // Mỗi ký tự gốc gộp thành đúng một ký tự (hoặc khoảng trắng); giữ vị trí gốc để đổi ngược.
        var folded: [Character] = []
        var positions: [String.Index] = []
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            let piece = character.isWhitespace ? " " : VietText.fold(String(character))
            folded.append(piece.first ?? " ")
            positions.append(index)
            index = text.index(after: index)
        }
        positions.append(text.endIndex)

        var ranges: [Range<String.Index>] = []
        var cursor = 0
        while cursor < folded.count {
            let atWordStart = cursor == 0 || !(folded[cursor - 1].isLetter || folded[cursor - 1].isNumber)
            var matched = 0
            if atWordStart {
                for needle in needles where needle.count > matched && cursor + needle.count <= folded.count {
                    if Array(folded[cursor..<cursor + needle.count]) == needle {
                        matched = needle.count
                    }
                }
            }
            if matched > 0 {
                ranges.append(positions[cursor]..<positions[cursor + matched])
                cursor += matched
            } else {
                cursor += 1
            }
        }
        return ranges
    }
}
