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
            preconditionFailure("Không đọc được bảng thuật ngữ dịch mặc định glossary-default.json: \(error)")
        }
    }()

    /// Các mục xuất hiện trong `text`, theo thứ tự xuất hiện, mỗi mục một lần.
    ///
    /// Tiếng Việt so trên chữ đã gộp dấu (`VietText.foldLoose`) theo ranh giới âm tiết; tiếng Anh không phân biệt
    /// hoa thường, theo ranh giới từ. Mục dài khớp trước mục ngắn ("Đức Chúa Jêsus Christ" trước "Đức Chúa Jêsus"),
    /// và hai lần khớp không chồng lên nhau.
    public func matches(in text: String, language: CaptionLanguage) -> [GlossaryEntry] {
        var seen = Set<UUID>()
        var result: [GlossaryEntry] = []
        for match in spans(in: TextWords.split(text), language: language) where seen.insert(match.entry.id).inserted {
            result.append(match.entry)
        }
        return result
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
        let candidates = entries
            .map { (keys: TextWords.keys(of: $0.text(in: language)), entry: $0) }
            .filter { !$0.keys.isEmpty }
            .sorted { $0.keys.count > $1.keys.count }
        guard !candidates.isEmpty else { return [] }
        var result: [Span] = []
        var index = 0
        while index < words.count {
            let match = candidates.first { candidate in
                let end = index + candidate.keys.count
                guard end <= words.count else { return false }
                return zip(words[index..<end], candidate.keys).allSatisfy { $0.key == $1 }
            }
            if let match {
                result.append(Span(words: index..<(index + match.keys.count), entry: match.entry))
                index += match.keys.count
            } else {
                index += 1
            }
        }
        return result
    }
}
