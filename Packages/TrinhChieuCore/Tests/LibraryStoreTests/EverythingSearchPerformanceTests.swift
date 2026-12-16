import CoreModel
import Foundation
import Scripture
import Testing

@testable import LibraryStore

/// Tìm mọi thứ với một bản dịch cỡ thật (31.000 câu) trong chỉ mục. Số đo ghi ra luồng lỗi chuẩn ("ĐO HIỆU NĂNG").
///
/// Bộ từ giả chỉ 40 từ nên mỗi truy vấn khớp hàng nghìn câu (nặng hơn bản dịch thật). Ngưỡng là chặn thoái lui: Linux
/// 80 ms (đo bản debug lúc viết: p95 34 ms, trung vị 24 ms), máy ảo macOS của GitHub Actions chậm hơn: 200 ms.
@Suite("Tìm mọi thứ: hiệu năng", .serialized)
@MainActor
struct EverythingSearchPerformanceTests {
    nonisolated static let verseCount = 31_000

    #if os(Linux)
        static let searchBudgetMs = 80.0
    #else
        static let searchBudgetMs = 200.0
    #endif

    /// Bản dịch giả cỡ thật: chữ ghép từ một bộ từ cố định, không dùng chữ của bản dịch thật nào.
    nonisolated static func writeBible(in directory: URL) async throws -> BibleTranslation {
        let words = [
            "Đức", "Chúa", "Trời", "yêu", "thương", "thế", "gian", "ban", "Con", "một", "hầu", "cho", "ai", "tin",
            "không", "hư", "mất", "được", "sự", "sống", "đời", "đời", "bình", "an", "ân", "điển", "đất", "trời",
            "ánh", "sáng", "lời", "dân", "sự", "thành", "núi", "biển", "chiên", "người", "chăn", "giữ",
        ]
        var verses: [Verse] = []
        verses.reserveCapacity(verseCount)
        var seed: UInt64 = 42
        for index in 0..<verseCount {
            var text: [String] = []
            for _ in 0..<18 {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                text.append(words[Int((seed >> 33) % UInt64(words.count))])
            }
            verses.append(
                Verse(book: "John", chapter: index / 100 + 1, verse: index % 100 + 1, text: text.joined(separator: " "))
            )
        }
        let store = BibleStore(directory: directory)
        let info = TranslationInfo(
            code: "do1", name: "Bản đo", abbreviation: "DO", language: "vi", license: "Dữ liệu thử",
            importedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let chapters = verseCount / 100
        try await store.write(
            code: "do1", info: info, books: [BookInfo(osis: "John", ordinal: 43, name: "Giăng", chapters: chapters)],
            verses: verses)
        return try await store.open("do1")
    }

    @Test("31.000 câu: lập chỉ mục ở nền, Tìm mọi thứ p95 trong ngưỡng")
    func searchWithFullBible() async throws {
        let dir = try TemporaryDirectory()
        let bibles = try dir.child("bibles")
        let translation = try await Task.detached { try await Self.writeBible(in: bibles) }.value
        let store = try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        for number in 1...200 {
            store.save(makeSong(number))
        }
        await store.waitForIndexing()

        let indexStart = ContinuousClock.now
        store.indexScripture(translation)
        await store.waitForIndexing()
        reportMeasurement(
            "lập chỉ mục \(Self.verseCount) câu: \(PerformanceTests.milliseconds(ContinuousClock.now - indexStart)) ms")

        var samples: [Double] = []
        for query in ["yeu thuong", "binh an", "chua", "an dien the gian", "song doi", "gian", "cho"] {
            for _ in 0..<5 {
                let start = ContinuousClock.now
                let result = await store.searchEverything(query, translation: translation)
                samples.append(PerformanceTests.milliseconds(ContinuousClock.now - start))
                #expect(!result.isEmpty)
            }
        }
        samples.sort()
        let p95 = samples[Int(Double(samples.count - 1) * 0.95)]
        reportMeasurement("Tìm mọi thứ p95 (31.000 câu, 200 bài): \(p95) ms, trung vị \(samples[samples.count / 2]) ms")
        #expect(p95 < Self.searchBudgetMs, "p95 \(p95) ms")
    }
}
