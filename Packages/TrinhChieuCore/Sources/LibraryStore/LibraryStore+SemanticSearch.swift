import CoreModel
import Foundation
import LibraryIndex
import Scripture
import SemanticSearch

/// Kết quả một lần dựng kho vectơ.
public struct EmbeddingRebuildReport: Sendable, Hashable {
    /// Số mục đã nhúng và ghi.
    public var embedded: Int
    /// Số mục đã xoá (bài đã xoá, câu của bản dịch cũ).
    public var removed: Int
    /// Số mục còn chờ (dừng vì đang nhóm, bị huỷ hay bộ nhúng lỗi); lần sau làm tiếp.
    public var remaining: Int
    /// Dừng giữa chừng vì `isBusy` hay huỷ.
    public var interrupted: Bool
    /// Bộ nhúng ném lỗi ở một mẻ.
    public var failed: Bool

    public init(
        embedded: Int = 0, removed: Int = 0, remaining: Int = 0, interrupted: Bool = false, failed: Bool = false
    ) {
        self.embedded = embedded
        self.removed = removed
        self.remaining = remaining
        self.interrupted = interrupted
        self.failed = failed
    }
}

extension LibraryStore {
    /// Loại mục trong kho vectơ.
    public static let embeddingSongKind = "song"
    public static let embeddingVerseKind = "verse"
    /// Số chữ mỗi mẻ nhúng.
    static let embeddingBatchSize = 64
    /// Khoảng tối thiểu giữa hai lần ghi kho vectơ khi dựng (T32).
    static let embeddingSaveInterval: Duration = .seconds(5)
    /// Số chữ mỗi bài đưa vào bộ nhúng (tên + lời đầu bài).
    static let embeddingSongCharacters = 2_000

    /// Đường tệp kho vectơ của một mô hình: `.cache/embeddings/<modelID>.tcvec` (tên làm sạch).
    public func embeddingStoreURL(modelID: String) -> URL {
        let safe = String(
            modelID.unicodeScalars.map { scalar -> Character in
                CharacterSet.alphanumerics.contains(scalar) && scalar.isASCII || scalar == "-" || scalar == "."
                    ? Character(scalar) : "_"
            }
            .prefix(80))
        return root.appendingPathComponent(".cache/embeddings", isDirectory: true)
            .appendingPathComponent((safe.isEmpty ? "model" : safe) + ".tcvec")
    }

    /// Nhúng phần chênh của bài hát (bỏ bộ thường) và câu của bản dịch đang chọn vào `store` (TA.5 PR 2 mục 4).
    ///
    /// Mẻ 64 chữ; giữa các mẻ kiểm `isBusy()` (đang nhóm thì dừng) và huỷ; mỗi mẻ xong thì lưu, nên dừng giữa chừng
    /// không mất phần đã làm. Bộ nhúng lỗi thì dừng, lần sau làm tiếp phần còn lại. Bài đã xoá và câu của bản dịch khác
    /// bị xoá khỏi kho. Thu chữ ở luồng chính (rẻ), nhúng và ghi tệp ở nền.
    public func rebuildEmbeddings(
        using embedder: some TextEmbedding, store: EmbeddingStore, translation: BibleTranslation?,
        isBusy: @escaping @Sendable () -> Bool = { false }
    ) async -> EmbeddingRebuildReport {
        var report = EmbeddingRebuildReport()
        guard embedder.dimension == store.dimension, embedder.modelID == store.modelID else {
            report.failed = true
            return report
        }
        // Bài hát: chữ và dấu sửa chép ở luồng chính.
        var pending: [(EmbeddingRecord, String)] = []
        let songStamps = await store.stamps(kind: Self.embeddingSongKind)
        var liveSongs = Set<String>()
        for presentation in presentations.values where presentation.kind != .generic {
            let id = presentation.id.uuidString
            liveSongs.insert(id)
            let stamp = LibraryIndex.modificationStamp(presentation.modifiedAt)
            guard songStamps[id] != stamp else { continue }
            pending.append(
                (EmbeddingRecord(id: id, kind: Self.embeddingSongKind, stamp: stamp), Self.embeddingText(presentation)))
        }
        let goneSongs = songStamps.keys.filter { !liveSongs.contains($0) }

        // Câu Kinh Thánh: đọc bản dịch ở nền.
        var goneVerses: [String] = []
        let verseStamps = await store.stamps(kind: Self.embeddingVerseKind)
        if let translation {
            let code = translation.info.code
            let stamp = translation.info.importedAt.map(LibraryIndex.modificationStamp) ?? ""
            let verses = await Task.detached(priority: .utility) { Array(translation.allVerses()) }.value
            var live = Set<String>()
            for verse in verses {
                let id = EverythingSearch.verseIndexID(translation: code, verse: verse)
                live.insert(id)
                guard verseStamps[id] != stamp else { continue }
                pending.append((EmbeddingRecord(id: id, kind: Self.embeddingVerseKind, stamp: stamp), verse.text))
            }
            goneVerses = verseStamps.keys.filter { !live.contains($0) }
        } else {
            goneVerses = Array(verseStamps.keys)
        }

        let gone = goneSongs + goneVerses
        if !gone.isEmpty {
            await store.remove(ids: gone)
            report.removed = gone.count
        }
        var start = 0
        // Ghi kho theo nhịp thời gian, không sau mỗi mẻ: mỗi lần ghi chép lại cả kho nên ghi mỗi mẻ là bậc hai theo
        // số mục (dò lỗi 25/12, T32). Dừng giữa chừng, lỗi hay xong đều ghi phần đã nhúng ngay sau vòng lặp.
        var unsaved = false
        var lastSave = ContinuousClock.now
        while start < pending.count {
            if isBusy() || Task.isCancelled {
                report.interrupted = true
                break
            }
            let end = min(start + Self.embeddingBatchSize, pending.count)
            let batch = Array(pending[start..<end])
            let vectors: [[Float]]
            do {
                vectors = try await embedder.embed(batch.map(\.1))
            } catch {
                configuration.log.log(.warning, "Nhúng chữ lỗi, lần sau làm tiếp: \(error)", category: "LibraryStore")
                report.failed = true
                break
            }
            guard vectors.count == batch.count else {
                report.failed = true
                break
            }
            report.embedded += await store.upsert(zip(batch.map(\.0), vectors).map { ($0, $1) })
            unsaved = true
            if ContinuousClock.now - lastSave >= Self.embeddingSaveInterval {
                await saveEmbeddings(store)
                unsaved = false
                lastSave = .now
            }
            start = end
        }
        report.remaining = pending.count - start
        if unsaved || (!gone.isEmpty && report.embedded == 0) {
            await saveEmbeddings(store)
        }
        return report
    }

    /// Nhóm "Gần nghĩa" dùng cả Tìm rộng và kho vectơ, trộn theo thứ hạng (`RankFusion`). Kho rỗng, bộ nhúng lỗi hay
    /// khác mô hình thì ra đúng như ``searchRelated(_:translation:excluding:limit:lexicon:)``.
    public func searchSemantic(
        _ query: String, using embedder: some TextEmbedding, store: EmbeddingStore, translation: BibleTranslation?,
        excluding exact: EverythingResult, limit: Int = 12, lexicon: TopicLexicon = .bundled
    ) async -> RelatedResult {
        guard limit > 0 else { return .empty }
        let broad = await searchRelated(
            query, translation: translation, excluding: exact, limit: limit, lexicon: lexicon)
        let trimmed = String(
            query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TopicLexicon.maximumQueryLength))
        guard !trimmed.isEmpty, embedder.dimension == store.dimension, embedder.modelID == store.modelID,
            let vector = try? await embedder.embed([trimmed]).first, vector.count == store.dimension
        else { return broad }

        let excluded = Set(exact.rowsInKeyboardOrder.map(\.id))
        let words = trimmed.split(separator: " ").map(String.init)

        var songRows: [String: EverythingRow] = [:]
        for row in broad.songs { songRows[row.id] = row }
        var songOrder: [String] = []
        for hit in await store.nearest(to: vector, kinds: [Self.embeddingSongKind], limit: limit * 2) {
            guard let uuid = UUID(uuidString: hit.id), let document = presentations[uuid], document.kind != .generic
            else { continue }
            let row = EverythingRow(
                group: .songs, target: .presentation(id: uuid), title: document.title,
                number: document.song?.number.flatMap { $0.isEmpty ? nil : $0 },
                snippet: EverythingSearch.lyricSnippet(document, terms: words))
            guard !excluded.contains(row.id) else { continue }
            songRows[row.id] = songRows[row.id] ?? row
            songOrder.append(row.id)
        }
        let songs = RankFusion.merge([broad.songs.map(\.id), songOrder], limit: limit).compactMap { songRows[$0] }

        var verseRows: [String: EverythingRow] = [:]
        for row in broad.verses { verseRows[row.id] = row }
        var verseOrder: [String] = []
        if let translation {
            let code = translation.info.code
            let catalog = ReferenceParser().catalog
            for hit in await store.nearest(to: vector, kinds: [Self.embeddingVerseKind], limit: limit * 2) {
                guard let range = EverythingSearch.verseRange(fromIndexID: hit.id, translation: code) else { continue }
                let reference = ScriptureReference(ranges: [range], catalog: catalog)
                let text = (try? translation.verses(reference))?.first?.text ?? ""
                let row = EverythingRow(
                    group: .scripture, target: .scripture(translation: code, reference: reference.canonical),
                    title: reference.canonical, snippet: EverythingSearch.excerpt(text, terms: words))
                guard !excluded.contains(row.id) else { continue }
                verseRows[row.id] = verseRows[row.id] ?? row
                verseOrder.append(row.id)
            }
        }
        let verses = RankFusion.merge([broad.verses.map(\.id), verseOrder], limit: limit).compactMap { verseRows[$0] }
        return RelatedResult(songs: songs, verses: verses)
    }

    /// Chữ đưa vào bộ nhúng cho một bài: tên rồi lời, tối đa `embeddingSongCharacters` ký tự.
    static func embeddingText(_ presentation: Presentation) -> String {
        var parts = [presentation.title]
        for group in presentation.groups {
            for slide in group.slides {
                let text = slide.plainText
                if !text.isEmpty { parts.append(text) }
            }
        }
        return String(parts.joined(separator: "\n").prefix(embeddingSongCharacters))
    }

    private func saveEmbeddings(_ store: EmbeddingStore) async {
        do {
            try await store.save()
        } catch {
            configuration.log.log(.error, "Ghi kho vectơ lỗi: \(error)", category: "LibraryStore")
        }
    }
}
