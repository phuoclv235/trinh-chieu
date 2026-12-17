import Foundation
import GRDB
import VietText

extension LibraryIndex {
    /// Tổng điểm tối đa mà các từ mở rộng góp cho một mục: nhỏ hơn một từ gốc, để mục khớp thêm một từ gốc luôn đứng
    /// trên mục chỉ khớp nhiều từ mở rộng.
    static let expandedScoreCap = 0.9
    /// Hệ số cho mục chỉ khớp từ mở rộng, không khớp từ gốc nào.
    static let expandedOnlyFactor = 0.5
    /// Phần điểm `bm25` (đã chuẩn hoá về 0...1) cộng thêm để phân thứ hạng các mục cùng số từ khớp.
    static let bm25Share = 0.05
    /// Từ một chữ dài từ chừng này ký tự trở lên thì so theo tiền tố ("forgive" khớp "forgiveness"); ngắn hơn thì so đúng
    /// cả từ, vì âm tiết tiếng Việt ngắn ("an" không được khớp "anh").
    static let prefixMinimumLength = 5

    /// Tìm kiểu HOẶC (Tìm rộng, TA.5): mục chứa ít nhất `minimumMatch` từ trong `terms`.
    ///
    /// Điểm = tổng trọng số từ gốc khớp + tổng trọng số từ mở rộng khớp (chặn ở ``expandedScoreCap``) + một phần nhỏ
    /// `bm25` (tên nặng 10, phụ đề 5, nội dung 1); mục không khớp từ gốc nào bị nhân ``expandedOnlyFactor``. Mỗi từ khớp
    /// theo ranh giới từ trên chữ đã gộp dấu. Trả rỗng khi `terms`, `kinds` rỗng hoặc `limit` không dương; ký tự đặc biệt
    /// của FTS5 được bọc nháy nên không gây lỗi cú pháp.
    public func searchAny(
        _ terms: [TopicLexicon.Term], kinds: Set<IndexKind>, minimumMatch: Int = 1, limit: Int = 50
    ) throws -> [SearchHit] {
        let terms = Self.usableTerms(terms)
        guard limit > 0, !kinds.isEmpty, !terms.isEmpty else { return [] }
        let candidateLimit = limit * 4
        let originals = terms.filter(\.isOriginal)
        let minimumMatch = max(1, minimumMatch)

        return try dbQueue.read { db in
            var candidates: [String: Candidate] = [:]
            var order: [String] = []
            // Hai lượt: theo từ gốc (để mục khớp từ gốc không bị các từ mở rộng phổ biến đẩy ra ngoài), rồi theo mọi từ.
            for group in [originals, terms] where !group.isEmpty {
                guard let match = Self.anyMatchExpression(group) else { continue }
                for candidate in try Self.anyCandidates(db, match: match, kinds: kinds, limit: candidateLimit)
                where candidates[candidate.hit.id] == nil {
                    candidates[candidate.hit.id] = candidate
                    order.append(candidate.hit.id)
                }
                if originals.count == terms.count { break }
            }
            let bestRank = candidates.values.map(\.relevance).max() ?? 0
            var scored: [(hit: SearchHit, folded: String)] = []
            for id in order {
                guard let candidate = candidates[id] else { continue }
                let padded = " " + VietText.foldLoose(candidate.text) + " "
                var originalScore = 0.0
                var expandedScore = 0.0
                var matched = 0
                for term in terms where Self.matches(term.text, in: padded) {
                    matched += 1
                    if term.isOriginal {
                        originalScore += term.weight
                    } else {
                        expandedScore += term.weight
                    }
                }
                guard matched >= minimumMatch else { continue }
                var score = originalScore + min(expandedScore, Self.expandedScoreCap)
                if bestRank > 0 { score += Self.bm25Share * candidate.relevance / bestRank }
                if originalScore == 0 { score *= Self.expandedOnlyFactor }
                var hit = candidate.hit
                hit.score = score
                scored.append((hit, VietText.fold(hit.title)))
            }
            scored.sort { a, b in
                if a.hit.score != b.hit.score { return a.hit.score > b.hit.score }
                if a.folded != b.folded { return a.folded < b.folded }
                return a.hit.id < b.hit.id
            }
            return scored.prefix(limit).map(\.hit)
        }
    }

    // MARK: - Nội bộ

    struct Candidate {
        var hit: SearchHit
        /// Chữ đã gộp của tên, phụ đề, nội dung.
        var text: String
        /// `-bm25`, càng lớn càng khớp.
        var relevance: Double
    }

    /// Bỏ từ rỗng sau khi gộp, gộp từ trùng (giữ trọng số lớn hơn, ưu tiên từ gốc).
    static func usableTerms(_ terms: [TopicLexicon.Term]) -> [TopicLexicon.Term] {
        var result: [TopicLexicon.Term] = []
        var index: [String: Int] = [:]
        for term in terms {
            let text = VietText.foldLoose(term.text)
            guard !text.isEmpty, term.weight > 0, term.weight.isFinite else { continue }
            let cleaned = TopicLexicon.Term(text: text, weight: term.weight, isOriginal: term.isOriginal)
            if let existing = index[text] {
                if term.isOriginal && !result[existing].isOriginal || term.weight > result[existing].weight {
                    result[existing] = cleaned
                }
            } else {
                index[text] = result.count
                result.append(cleaned)
            }
        }
        return result
    }

    /// Từ có được so theo tiền tố không.
    static func usesPrefix(_ text: String) -> Bool {
        !text.contains(" ") && text.count >= prefixMinimumLength
    }

    /// Mỗi từ thành một cụm trong nháy kép (thêm `*` nếu so tiền tố), nối bằng `OR`.
    static func anyMatchExpression(_ terms: [TopicLexicon.Term]) -> String? {
        let parts = terms.map { term in
            "\"" + term.text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" + (usesPrefix(term.text) ? "*" : "")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " OR ")
    }

    /// Từ có nằm trong chữ (đã gộp, có khoảng trắng hai đầu) theo ranh giới từ không.
    static func matches(_ text: String, in padded: String) -> Bool {
        usesPrefix(text) ? padded.contains(" " + text) : padded.contains(" " + text + " ")
    }

    private static func anyCandidates(_ db: Database, match: String, kinds: Set<IndexKind>, limit: Int) throws
        -> [Candidate]
    {
        let filter = kindFilter(kinds, rowidColumn: "items_fts.rowid")
        let sql = """
            SELECT i.id, i.kind, i.title, i.subtitle, items_fts.title_f, items_fts.subtitle_f, items_fts.body_f,
                   bm25(items_fts, 0.0, 0.0, 10.0, 5.0, 1.0) AS rank
            FROM items_fts JOIN items i ON i.rowid = items_fts.rowid
            WHERE items_fts MATCH ?\(filter.sql)
            ORDER BY rank, i.id
            LIMIT \(limit)
            """
        var arguments: StatementArguments = [match]
        arguments += StatementArguments(filter.args)
        return try Row.fetchAll(db, sql: sql, arguments: arguments).compactMap { row in
            guard let kind = row.lenient("kind", as: String.self).flatMap(IndexKind.init(rawValue:)),
                let id = row.lenient("id", as: String.self), let title = row.lenient("title", as: String.self)
            else { return nil }
            let text = [
                row.lenient("title_f", as: String.self), row.lenient("subtitle_f", as: String.self),
                row.lenient("body_f", as: String.self),
            ].compactMap { $0 }.joined(separator: " ")
            let rank = row.lenient("rank", as: Double.self) ?? 0
            return Candidate(
                hit: SearchHit(
                    id: id, kind: kind, title: title, subtitle: row.lenient("subtitle", as: String.self), score: 0),
                text: text, relevance: max(0, -rank))
        }
    }
}
