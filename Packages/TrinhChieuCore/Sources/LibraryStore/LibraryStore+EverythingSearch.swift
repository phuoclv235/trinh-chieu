import CoreModel
import Foundation
import LibraryIndex
import Scripture

extension LibraryStore {
    /// Số câu ghi vào chỉ mục mỗi lần khi lập chỉ mục Kinh Thánh ở nền, để tìm kiếm chen vào giữa.
    static let verseIndexBatchSize = 1_000

    /// Tìm mọi thứ (`⌘F`, T1.25): một truy vấn qua media, bài hát, Kinh Thánh, mẫu, kết quả gom theo nhóm.
    ///
    /// Hai truy vấn chỉ mục chạy ngoài luồng chính (thư viện; câu Kinh Thánh khi có bản dịch). Lỗi chỉ mục ghi log và
    /// coi như không có kết quả ở phần đó, phần còn lại vẫn trả về.
    ///
    /// - Parameters:
    ///   - translation: bản dịch đang chọn; `nil` thì không có nhóm Kinh Thánh.
    ///   - hasAlpha: ảnh có kênh trong suốt không, để đoán ngăn của ảnh chưa xếp tay.
    public func searchEverything(
        _ query: String, translation: BibleTranslation? = nil, hasAlpha: (MediaID) -> Bool? = { _ in nil }
    ) async -> EverythingResult {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .empty }
        let index = self.index
        let log = configuration.log
        let hits: [SearchHit]
        do {
            hits = try await index.search(
                query, kinds: [.presentation, .media, .theme], limit: EverythingSearch.libraryQueryLimit)
        } catch {
            log.log(.error, "Tìm mọi thứ lỗi (thư viện): \(error)", category: "LibraryStore")
            hits = []
        }
        var verseHits: [SearchHit] = []
        if translation != nil, EverythingSearch.searchesVerses(query) {
            do {
                verseHits = try await index.search(query, kinds: [.verse], limit: EverythingSearch.verseQueryLimit)
            } catch {
                log.log(.error, "Tìm mọi thứ lỗi (Kinh Thánh): \(error)", category: "LibraryStore")
            }
        }
        return EverythingSearch().build(
            query: query, hits: hits, verseHits: verseHits, translation: translation,
            presentation: { self.presentations[$0] }, media: { self.media[$0] }, hasAlpha: hasAlpha)
    }

    /// Lập chỉ mục nội dung câu của bản dịch đang chọn, để Tìm mọi thứ tìm được theo lời câu. Chạy ở nền, chen với các
    /// việc chỉ mục khác theo thứ tự gửi.
    ///
    /// Chỉ mục giữ câu của một bản dịch: đổi bản dịch thì xoá câu cũ rồi ghi câu mới; đã đúng bản dịch và đúng lần nhập
    /// (`importedAt`) thì không làm gì. `nil` xoá hết câu. Bản dịch đọc lỗi (dãy câu rỗng) thì chỉ xoá câu cũ.
    public func indexScripture(_ translation: BibleTranslation?) {
        let batchSize = Self.verseIndexBatchSize
        enqueueIndex { index in
            guard let translation else {
                try await index.removeAll(kind: .verse)
                return
            }
            let code = translation.info.code
            let stamp = translation.info.importedAt.map(LibraryIndex.modificationStamp) ?? ""
            let verses = Array(translation.allVerses())
            let stored = try await index.modificationStamps(kind: .verse)
            let prefix = "bible:\(code):"
            let upToDate =
                !verses.isEmpty && stored.count == verses.count
                && stored.allSatisfy { $0.key.hasPrefix(prefix) && $0.value == stamp }
            if upToDate { return }
            try await index.removeAll(kind: .verse)
            let modifiedAt = translation.info.importedAt
            var start = 0
            while start < verses.count {
                let end = min(start + batchSize, verses.count)
                let entries = verses[start..<end].map { verse in
                    IndexEntry(
                        id: EverythingSearch.verseIndexID(translation: code, verse: verse), kind: .verse,
                        title: verse.text, modifiedAt: modifiedAt)
                }
                try await index.upsert(entries)
                start = end
            }
        }
    }
}
