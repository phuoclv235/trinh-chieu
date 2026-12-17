import CoreModel
import Foundation
import LibraryIndex
import Scripture
import SemanticSearch
import Testing

@testable import LibraryStore

/// Bộ nhúng giả: dùng bộ băm, ném lỗi ở mẻ thứ `failAt` (đếm từ 1), đếm số chữ đã nhúng.
final class FlakyEmbedding: TextEmbedding, @unchecked Sendable {
    let inner = HashingEmbedding(dimension: 64)
    private let lock = NSLock()
    private var calls = 0
    private var texts = 0
    nonisolated(unsafe) var failAt: Int?

    init(failAt: Int? = nil) {
        self.failAt = failAt
    }

    var modelID: String { inner.modelID }
    var dimension: Int { inner.dimension }

    var embeddedTexts: Int {
        lock.lock()
        defer { lock.unlock() }
        return texts
    }

    func embed(_ batch: [String]) async throws -> [[Float]] {
        let shouldFail = lock.withLock { () -> Bool in
            calls += 1
            if failAt == calls { return true }
            texts += batch.count
            return false
        }
        if shouldFail {
            throw CancellationError()
        }
        return try await inner.embed(batch)
    }
}

/// Cờ "đang nhóm" bật sau một số lần hỏi.
final class BusyAfter: @unchecked Sendable {
    private let lock = NSLock()
    private var asked = 0
    let limit: Int

    init(_ limit: Int) {
        self.limit = limit
    }

    func check() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        asked += 1
        return asked > limit
    }
}

@Suite("Tìm theo nghĩa qua thư viện thật (TA.5 PR 2)")
@MainActor
struct SemanticStoreTests {
    static func library(_ dir: borrowing TemporaryDirectory, songs: Int) async throws -> LibraryStore {
        let store = try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        for index in 0..<songs {
            store.save(makeSong(index + 1, title: "Bài \(index + 1)", lyrics: "Lời số \(index + 1)\nNgợi khen Chúa"))
        }
        return store
    }

    @Test("Bộ nhúng lỗi ở mẻ hai: mẻ một được lưu, lần sau chỉ nhúng phần còn lại")
    func failingBatch() async throws {
        let dir = try TemporaryDirectory()
        let library = try await Self.library(dir, songs: 100)
        let embedder = FlakyEmbedding(failAt: 2)
        let url = library.embeddingStoreURL(modelID: embedder.modelID)
        #expect(url.path.contains(".cache/embeddings/hash64.tcvec"))
        let store = EmbeddingStore(fileURL: url, modelID: embedder.modelID, dimension: embedder.dimension)
        let first = await library.rebuildEmbeddings(using: embedder, store: store, translation: nil)
        #expect(first.failed)
        #expect(first.embedded == LibraryStore.embeddingBatchSize)
        #expect(first.remaining == 100 - LibraryStore.embeddingBatchSize)

        // Mở lại từ đĩa: phần đã làm còn.
        let reopened = EmbeddingStore(fileURL: url, modelID: embedder.modelID, dimension: embedder.dimension)
        await reopened.load()
        #expect(await reopened.count == LibraryStore.embeddingBatchSize)
        embedder.failAt = nil
        let second = await library.rebuildEmbeddings(using: embedder, store: reopened, translation: nil)
        #expect(!second.failed)
        #expect(second.embedded == 100 - LibraryStore.embeddingBatchSize)
        #expect(second.remaining == 0)
        let third = await library.rebuildEmbeddings(using: embedder, store: reopened, translation: nil)
        #expect(third.embedded == 0)
    }

    @Test("isBusy giữa chừng: dừng, không mất phần đã làm; xoá bài thì xoá khỏi kho")
    func busy() async throws {
        let dir = try TemporaryDirectory()
        let library = try await Self.library(dir, songs: 150)
        let embedder = FlakyEmbedding()
        let store = EmbeddingStore(
            fileURL: library.embeddingStoreURL(modelID: embedder.modelID), modelID: embedder.modelID,
            dimension: embedder.dimension)
        let flag = BusyAfter(1)
        let report = await library.rebuildEmbeddings(
            using: embedder, store: store, translation: nil, isBusy: { flag.check() })
        #expect(report.interrupted)
        #expect(report.embedded == LibraryStore.embeddingBatchSize)
        let rest = await library.rebuildEmbeddings(using: embedder, store: store, translation: nil)
        #expect(rest.embedded == 150 - LibraryStore.embeddingBatchSize)
        #expect(await store.count == 150)

        let victim = try #require(library.presentations.keys.first)
        _ = try library.moveToTrash([victim])
        let after = await library.rebuildEmbeddings(using: embedder, store: store, translation: nil)
        #expect(after.removed == 1)
        #expect(await store.count == 149)
    }

    @Test("searchSemantic trộn Tìm rộng và kho vectơ; kho khác mô hình thì như searchRelated")
    func semanticMerge() async throws {
        let dir = try TemporaryDirectory()
        let library = try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        library.save(makeSong(1, title: "Đấng Yên Ủi", lyrics: "Khi lo lắng Ngài yên ủi"))
        library.save(makeSong(2, title: "Ngày Mới", lyrics: "Nắng lên trên đồi xanh"))
        library.save(makeSong(3, title: "Thuyền Đời", lyrics: "Sóng gió nổi lên con vững tin"))
        await library.waitForIndexing()
        let embedder = HashingEmbedding(dimension: 64)
        let store = EmbeddingStore(
            fileURL: library.embeddingStoreURL(modelID: embedder.modelID), modelID: embedder.modelID, dimension: 64)
        _ = await library.rebuildEmbeddings(using: embedder, store: store, translation: nil)

        let broad = await library.searchRelated("bình an", translation: nil, excluding: .empty)
        let merged = await library.searchSemantic(
            "sóng gió vững tin", using: embedder, store: store, translation: nil, excluding: .empty)
        #expect(merged.songs.first?.title == "Thuyền Đời")
        #expect(Set(merged.songs.map(\.id)).count == merged.songs.count)

        let other = EmbeddingStore(fileURL: dir.url.appendingPathComponent("x.tcvec"), modelID: "khac", dimension: 64)
        let fallback = await library.searchSemantic(
            "bình an", using: embedder, store: other, translation: nil, excluding: .empty)
        #expect(fallback == broad)
    }
}
