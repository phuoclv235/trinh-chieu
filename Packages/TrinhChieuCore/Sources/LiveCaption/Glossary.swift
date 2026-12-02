import Foundation
import Scripture

/// Một mục của bảng thuật ngữ dịch: cách dịch cố định giữa tiếng Việt và tiếng Anh.
public struct GlossaryEntry: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var vi: String
    public var en: String
    public var note: String?

    public init(id: UUID = UUID(), vi: String, en: String, note: String? = nil) {
        self.id = id
        self.vi = vi
        self.en = en
        self.note = note
    }

    /// Chữ của mục trong một ngôn ngữ (tiếng khác ngoài "vi" lấy tiếng Anh).
    public func text(in language: CaptionLanguage) -> String {
        language == .vietnamese ? vi : en
    }
}

/// Bảng thuật ngữ dịch (`glossary.json` trong thư viện, `schemaVersion` 1; xem `docs/dinh-dang-tep.md`).
public struct Glossary: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var entries: [GlossaryEntry]

    public init(schemaVersion: Int = Glossary.currentSchemaVersion, entries: [GlossaryEntry] = []) {
        self.schemaVersion = schemaVersion
        self.entries = entries
    }

    /// Bảng mặc định đọc từ `glossary-default.json` trong gói: thuật ngữ Tin Lành và danh xưng theo Bản Truyền
    /// Thống 1925. Tên 66 sách không nằm trong bảng; ``hints()`` tự thêm từ ``BookCatalog``.
    public static let standard: Glossary = {
        do {
            guard let url = Bundle.module.url(forResource: "glossary-default", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try JSONDecoder().decode(Glossary.self, from: Data(contentsOf: url))
        } catch {
            // Cô lập lỗi (TR.1): thiếu tài nguyên thì dịch không có bảng thuật ngữ, không làm sập app. Test
            // `GlossaryTests` kiểm bảng đóng gói đọc được.
            return Glossary()
        }
    }()

    /// Các mục xuất hiện trong `text`, theo thứ tự xuất hiện, mỗi mục một lần.
    ///
    /// Tiếng Việt so trên chữ đã gộp dấu (`VietText.foldLoose`) theo ranh giới âm tiết; tiếng Anh không phân biệt
    /// hoa thường, theo ranh giới từ. Mục dài khớp trước mục ngắn ("Đức Chúa Jêsus Christ" trước "Đức Chúa Jêsus"),
    /// và hai lần khớp không chồng lên nhau.
    public func matches(in text: String, language: CaptionLanguage) -> [GlossaryEntry] {
        GlossaryMatcher(self, language: language).matches(in: text)
    }

    /// Danh sách từ riêng gửi cho bộ nhận dạng: mọi mục (hai tiếng) và tên 66 sách (`nameVi`, `nameEn`), không trùng.
    public func hints(catalog: BookCatalog = .standard) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        let words = entries.flatMap { [$0.vi, $0.en] } + catalog.books.flatMap { [$0.nameVi, $0.nameEn] }
        for word in words {
            let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seen.insert(trimmed).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    // MARK: - Nội bộ

    struct Span: Sendable, Hashable {
        var words: Range<Int>
        var entry: GlossaryEntry
    }

    /// Các đoạn từ khớp một mục, không chồng nhau, mục dài trước.
    func spans(in words: [TextWord], language: CaptionLanguage) -> [Span] {
        GlossaryMatcher(self, language: language).spans(in: words)
    }
}

/// Bảng thuật ngữ đã tính sẵn khoá cho một ngôn ngữ, nhóm theo khoá của từ đầu: mỗi từ của câu chỉ so với vài mục
/// thay vì cả bảng. Phiên phụ đề, bộ gom câu và bộ tách dòng giữ sẵn một bộ cho mỗi ngôn ngữ.
struct GlossaryMatcher: Sendable {
    struct Candidate: Sendable {
        var keys: [String]
        var entry: GlossaryEntry
    }

    /// Mục theo khoá từ đầu; trong mỗi nhóm mục nhiều từ trước, cùng số từ thì theo thứ tự trong bảng.
    private let byFirstKey: [String: [Candidate]]

    init(_ glossary: Glossary, language: CaptionLanguage) {
        var keyed: [(offset: Int, candidate: Candidate)] = []
        for (offset, entry) in glossary.entries.enumerated() {
            let keys = TextWords.keys(of: entry.text(in: language))
            if !keys.isEmpty { keyed.append((offset, Candidate(keys: keys, entry: entry))) }
        }
        let ordered = keyed.sorted { ($0.candidate.keys.count, $1.offset) > ($1.candidate.keys.count, $0.offset) }
        byFirstKey = Dictionary(grouping: ordered.map(\.candidate)) { $0.keys[0] }
    }

    /// Các mục xuất hiện trong `text`, theo thứ tự xuất hiện, mỗi mục một lần (như ``Glossary/matches(in:language:)``).
    func matches(in text: String) -> [GlossaryEntry] {
        var seen = Set<UUID>()
        var result: [GlossaryEntry] = []
        for match in spans(in: TextWords.split(text)) where seen.insert(match.entry.id).inserted {
            result.append(match.entry)
        }
        return result
    }

    func spans(in words: [TextWord]) -> [Glossary.Span] {
        guard !byFirstKey.isEmpty else { return [] }
        var result: [Glossary.Span] = []
        var index = 0
        while index < words.count {
            let match = byFirstKey[words[index].key]?.first { candidate in
                let count = candidate.keys.count
                guard index + count <= words.count else { return false }
                for offset in 1..<max(1, count) where words[index + offset].key != candidate.keys[offset] {
                    return false
                }
                return true
            }
            if let match {
                result.append(Glossary.Span(words: index..<(index + match.keys.count), entry: match.entry))
                index += match.keys.count
            } else {
                index += 1
            }
        }
        return result
    }
}
