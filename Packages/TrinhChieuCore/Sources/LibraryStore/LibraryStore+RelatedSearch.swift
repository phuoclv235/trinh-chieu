import CoreModel
import Foundation
import LibraryIndex
import Scripture

extension LibraryStore {
    /// Nhóm "Gần nghĩa" của một câu hỏi (Tìm rộng, TA.5 PR 1): mở rộng câu hỏi bằng bảng chủ đề rồi tìm kiểu HOẶC trong
    /// bài hát và (khi có bản dịch) câu Kinh Thánh. Bỏ mục đã có trong `exact`. Truy vấn chỉ mục chạy ngoài luồng chính;
    /// lỗi ghi log và trả rỗng, không ảnh hưởng tìm thường.
    public func searchRelated(
        _ query: String, translation: BibleTranslation?, excluding exact: EverythingResult, limit: Int = 12,
        lexicon: TopicLexicon = .bundled
    ) async -> RelatedResult {
        guard limit > 0 else { return .empty }
        let terms = lexicon.expand(query)
        guard !terms.isEmpty else { return .empty }
        let excluded = Set(exact.rowsInKeyboardOrder.map(\.id))
        let words = terms.flatMap { $0.text.split(separator: " ").map(String.init) }
        let index = self.index
        let log = configuration.log

        var songs: [EverythingRow] = []
        do {
            let hits = try await index.searchAny(terms, kinds: [.presentation], limit: limit * 3)
            for hit in hits where songs.count < limit {
                guard let uuid = UUID(uuidString: hit.id), let document = presentations[uuid],
                    document.kind != .generic
                else { continue }
                let number = document.song?.number?.trimmingCharacters(in: .whitespaces)
                let row = EverythingRow(
                    group: .songs, target: .presentation(id: uuid), title: document.title,
                    number: number?.isEmpty == false ? number : nil,
                    subtitle: document.song.map { $0.authors.filter { !$0.isEmpty }.joined(separator: ", ") }
                        .flatMap { $0.isEmpty ? nil : $0 },
                    snippet: EverythingSearch.lyricSnippet(document, terms: words))
                if !excluded.contains(row.id) { songs.append(row) }
            }
        } catch {
            log.log(.error, "Tìm gần nghĩa lỗi (bài hát): \(error)", category: "LibraryStore")
        }

        var verses: [EverythingRow] = []
        if let translation {
            let code = translation.info.code
            let catalog = ReferenceParser().catalog
            do {
                let hits = try await index.searchAny(terms, kinds: [.verse], limit: limit * 3)
                for hit in hits where verses.count < limit {
                    guard let range = EverythingSearch.verseRange(fromIndexID: hit.id, translation: code) else {
                        continue
                    }
                    let reference = ScriptureReference(ranges: [range], catalog: catalog)
                    let row = EverythingRow(
                        group: .scripture, target: .scripture(translation: code, reference: reference.canonical),
                        title: reference.canonical, snippet: EverythingSearch.excerpt(hit.title, terms: words))
                    if !excluded.contains(row.id) { verses.append(row) }
                }
            } catch {
                log.log(.error, "Tìm gần nghĩa lỗi (Kinh Thánh): \(error)", category: "LibraryStore")
            }
        }
        return RelatedResult(songs: songs, verses: verses)
    }
}
