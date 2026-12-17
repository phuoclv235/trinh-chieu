import CorruptCorpus
import Foundation
import Testing

@testable import SemanticSearch

func tempDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("tcvec-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Suite("TA.5 PR 2: bộ nhúng băm, kho vectơ, trộn thứ hạng")
struct SemanticSearchTests {
    let embedding = HashingEmbedding(dimension: 128)

    func store(_ directory: URL) -> EmbeddingStore {
        EmbeddingStore(
            fileURL: directory.appendingPathComponent("hash128.tcvec"), modelID: embedding.modelID, dimension: 128)
    }

    @Test("HashingEmbedding tất định, độ dài 1, câu chung từ gần hơn")
    func hashing() {
        let a = embedding.vector("Sự bình an của Chúa ở cùng anh em")
        #expect(a == embedding.vector("Sự bình an của Chúa ở cùng anh em"))
        let length = VectorMath.dot(a, a).squareRoot()
        #expect(abs(length - 1) < 1e-4)
        // Không dấu cho cùng vectơ.
        #expect(a == embedding.vector("su binh an cua chua o cung anh em"))
        let near = embedding.vector("bình an của Chúa")
        let far = embedding.vector("thuyền ra khơi lúc bình minh")
        #expect(VectorMath.dot(a, near) > VectorMath.dot(a, far))
        #expect(embedding.vector("  ...  ").allSatisfy { $0 == 0 })
        #expect(HashingEmbedding(dimension: 1).dimension == 16)
    }

    @Test("Kho: thêm, sửa, xoá, lưu, nạp lại cùng thứ tự nearest; sai số lượng tử dưới 0,02")
    func storeRoundTrip() async throws {
        let directory = tempDirectory()
        let store = store(directory)
        let texts = [
            "a": "ân điển của Chúa đủ cho con", "b": "tha thứ tội lỗi", "c": "bình an trong cơn bão",
            "d": "hát ngợi khen Đức Giê-hô-va",
        ]
        var items: [(EmbeddingRecord, [Float])] = []
        for (id, text) in texts.sorted(by: { $0.key < $1.key }) {
            items.append(
                (EmbeddingRecord(id: id, kind: id == "d" ? "verse" : "song", stamp: "1"), embedding.vector(text)))
        }
        #expect(await store.upsert(items) == 4)
        #expect(await store.upsert([(EmbeddingRecord(id: "x", kind: "song", stamp: "1"), [1, 2])]) == 0)
        await store.upsert([(EmbeddingRecord(id: "b", kind: "song", stamp: "2"), embedding.vector("tha thứ cho nhau"))])
        await store.remove(ids: ["a", "khong-co"])
        #expect(await store.count == 3)
        #expect(await store.stamps(kind: "song") == ["b": "2", "c": "1"])

        let query = embedding.vector("tha thứ")
        let before = await store.nearest(to: query, kinds: [], limit: 10, minimumScore: -1)
        try await store.save()
        let reloaded = self.store(directory)
        await reloaded.load()
        let after = await reloaded.nearest(to: query, kinds: [], limit: 10, minimumScore: -1)
        #expect(before.map(\.id) == after.map(\.id))
        #expect(after.first?.id == "b")
        let exact = VectorMath.dot(query, embedding.vector("tha thứ cho nhau"))
        #expect(abs((after.first?.score ?? 0) - exact) < 0.02)
        #expect(await reloaded.nearest(to: query, kinds: ["verse"], limit: 10, minimumScore: -1).map(\.id) == ["d"])
        #expect(await reloaded.nearest(to: [1], kinds: [], limit: 10).isEmpty)
    }

    @Test("Tệp hỏng, cắt cụt, sai chữ ký, sai số chiều, sai mô hình, 0 byte: rỗng, không sập, tệp cũ thành .bad")
    func corruptFiles() async throws {
        let directory = tempDirectory()
        let good = store(directory)
        await good.upsert([(EmbeddingRecord(id: "a", kind: "song", stamp: "1"), embedding.vector("bình an"))])
        try await good.save()
        let sample = try Data(contentsOf: good.fileURL)
        var variants = CorruptCorpus.variants(of: sample).map(\.data)
        variants.append(Data())
        variants.append(Data("TCVEC2".utf8) + sample.dropFirst(6))
        variants.append(EmbeddingStore.encode(modelID: "hash128", dimension: 64, records: [], vectors: []))
        variants.append(EmbeddingStore.encode(modelID: "khac", dimension: 128, records: [], vectors: []))
        for data in variants where data != sample {
            try data.write(to: good.fileURL)
            let store = self.store(directory)
            await store.load()
            let count = await store.count
            // Biến thể hỏng chỉ ở phần vectơ vẫn đọc được 1 mục; còn lại phải rỗng và có .bad.
            if count == 0 {
                #expect(FileManager.default.fileExists(atPath: good.fileURL.appendingPathExtension("bad").path))
                #expect(!FileManager.default.fileExists(atPath: good.fileURL.path))
            } else {
                #expect(count == 1)
            }
        }
        let missing = EmbeddingStore(
            fileURL: directory.appendingPathComponent("khong-co.tcvec"), modelID: "hash128", dimension: 128)
        await missing.load()
        #expect(await missing.count == 0)
    }

    @Test("RankFusion: ổn định, không trùng, đúng limit")
    func fusion() {
        #expect(RankFusion.merge([["a", "b", "c"], ["b", "d"]], limit: 10) == ["b", "a", "d", "c"])
        #expect(RankFusion.merge([["a", "a", "b"]], limit: 10) == ["a", "b"])
        #expect(RankFusion.merge([["a", "b"], ["c", "d"]], limit: 3) == ["a", "c", "b"])
        #expect(RankFusion.merge([["a"]], limit: 0).isEmpty)
        #expect(RankFusion.merge([], limit: 5).isEmpty)
    }
}

@Suite("TA.5 PR 2: SemanticSearchPerformanceTests (chỉ cảnh báo)")
struct SemanticSearchPerformanceTests {
    @Test(
        "35 000 vectơ 512 chiều: nearest dưới 30 ms, nạp dưới 150 ms (debug nới 100 lần, tốt nhất 3 vòng; -O đo 5,5 ms, 82 ms)"
    )
    func large() async throws {
        let directory = tempDirectory()
        let url = directory.appendingPathComponent("p.tcvec")
        let store = EmbeddingStore(fileURL: url, modelID: "p", dimension: 512)
        var rng = SystemRandomNumberGenerator()
        var batch: [(EmbeddingRecord, [Float])] = []
        for index in 0..<35_000 {
            let vector = VectorMath.normalized((0..<512).map { _ in Float.random(in: -1...1, using: &rng) })
            batch.append((EmbeddingRecord(id: "v\(index)", kind: "verse", stamp: "1"), vector))
        }
        await store.upsert(batch)
        try await store.save()
        #if DEBUG
            // MacBook đo 2,17 s ở bản debug khi máy bận (17/12, CI-13): nới 100 lần, lấy vòng tốt nhất trong 3.
            let factor = 100.0
        #else
            let factor = 1.0
        #endif
        let query = batch[7].1
        var hits: [(id: String, score: Float)] = []
        var searchTime = Duration.seconds(3600)
        for _ in 0..<3 {
            let start = ContinuousClock.now
            hits = await store.nearest(to: query, kinds: ["verse"], limit: 10)
            searchTime = min(searchTime, ContinuousClock.now - start)
        }
        #expect(hits.first?.id == "v7")
        let reloaded = EmbeddingStore(fileURL: url, modelID: "p", dimension: 512)
        let loadStart = ContinuousClock.now
        await reloaded.load()
        let loadTime = ContinuousClock.now - loadStart
        #expect(await reloaded.count == 35_000)
        #expect(searchTime < .milliseconds(30 * factor), "nearest \(searchTime)")
        #expect(loadTime < .milliseconds(150 * factor), "nạp \(loadTime)")
    }
}
