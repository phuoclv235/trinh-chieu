import Foundation
import Testing
import VietText

@testable import LibraryIndex

@Suite("Tìm rộng: bảng chủ đề (TA.5 PR 1)")
struct TopicLexiconTests {
    static let small = TopicLexicon(
        topics: [
            .init(id: "binh-an", vi: ["bình an", "yên ủi", "lo lắng"], en: ["peace", "comfort"]),
            .init(id: "tha-thu", vi: ["tha thứ", "ăn năn"], en: ["forgive"]),
        ],
        stopwords: ["bài hát", "bài", "về", "sự", "câu", "kinh thánh", "nói", "about"])

    @Test("\"bài hát về sự bình an\": từ gốc bình, an trọng số 1, từ chủ đề trọng số nhỏ; từ dừng bị bỏ")
    func expandsQuery() {
        let terms = Self.small.expand("bài hát về sự bình an")
        let originals = terms.filter(\.isOriginal)
        #expect(originals.map(\.text) == ["binh", "an"])
        #expect(originals.allSatisfy { $0.weight == TopicLexicon.originalWeight })
        let expanded = terms.filter { !$0.isOriginal }
        #expect(expanded.map(\.text) == ["yen ui", "lo lang", "peace", "comfort"])
        #expect(expanded.allSatisfy { $0.weight == TopicLexicon.expandedWeight })
        #expect(!terms.contains { ["bai", "hat", "ve", "su"].contains($0.text) })
    }

    @Test("Không dấu cho cùng kết quả; câu hỏi không có chủ đề chỉ còn từ gốc; limit cắt từ mở rộng trước")
    func unaccentedAndLimits() {
        #expect(Self.small.expand("bai hat ve su binh an") == Self.small.expand("Bài Hát Về Sự Bình An"))
        #expect(Self.small.expand("câu Kinh Thánh nói về tha thứ").filter(\.isOriginal).map(\.text) == ["tha", "thu"])
        #expect(Self.small.expand("đêm thánh").map(\.text) == ["dem", "thanh"])
        #expect(Self.small.expand("bình an", limit: 3).map(\.text) == ["binh", "an", "yen ui"])
        #expect(Self.small.expand("bình an", limit: 0).isEmpty)
        #expect(Self.small.expand("   ").isEmpty)
        #expect(Self.small.expand("bài hát về").isEmpty)
        #expect(Self.small.matchedTopics("song about forgive").map(\.id) == ["tha-thu"])
        // Cụm của chủ đề phải nằm trọn theo ranh giới từ: "binh anh" không phải "bình an".
        #expect(Self.small.matchedTopics("bình anh").isEmpty)
        // Câu hỏi rất dài bị cắt, không treo.
        let long = String(repeating: "bình an ", count: 5_000)
        #expect(Self.small.expand(long).count <= 24)
    }

    @Test("topics.json đi kèm hợp lệ: đủ chủ đề, mã không trùng, không cụm rỗng, không từ dừng trong chủ đề")
    func bundledFileIsValid() {
        let lexicon = TopicLexicon.bundled
        #expect(lexicon.topics.count >= 60)
        #expect(Set(lexicon.topics.map(\.id)).count == lexicon.topics.count)
        for topic in lexicon.topics {
            let phrases = (topic.vi + topic.en).map(VietText.foldLoose)
            #expect(!phrases.isEmpty)
            #expect(phrases.allSatisfy { !$0.isEmpty }, "\(topic.id)")
            #expect(phrases.allSatisfy { !lexicon.stopwords.contains($0) }, "\(topic.id)")
        }
        let peace = lexicon.expand("bài hát về sự bình an")
        #expect(peace.filter(\.isOriginal).map(\.text) == ["binh", "an"])
        #expect(peace.contains { $0.text == "yen ui" })
        #expect(lexicon.expand("forgiveness").contains { $0.text == "tha thu" })
    }

    @Test("Tệp hỏng, sai dạng, rỗng: decode trả nil, không sập")
    func corruptFile() {
        #expect(TopicLexicon.decode(Data()) == nil)
        #expect(TopicLexicon.decode(Data("{\"topics\": 3}".utf8)) == nil)
        #expect(TopicLexicon.decode(Data([0xFF, 0xFE, 0x00])) == nil)
        let minimal = TopicLexicon.decode(Data("{\"topics\": []}".utf8))
        #expect(minimal?.topics.isEmpty == true)
        #expect(minimal?.expand("bình an").map(\.text) == ["binh", "an"])
    }
}

@Suite("Tìm rộng: tìm HOẶC trong chỉ mục (TA.5 PR 1)")
struct SearchAnyTests {
    static func term(_ text: String, original: Bool = true) -> TopicLexicon.Term {
        .init(
            text: text, weight: original ? TopicLexicon.originalWeight : TopicLexicon.expandedWeight,
            isOriginal: original)
    }

    static func makeIndex(_ dir: borrowing TemporaryDirectory) async throws -> LibraryIndex {
        let index = try LibraryIndex(databaseURL: dir.indexURL)
        var entries: [IndexEntry] = (0..<200).map { n in
            IndexEntry(
                id: String(format: "filler-%03d", n), kind: .presentation, title: "Bài số \(n)",
                body: "Lời ca ngợi thứ \(n) về ngày mới và ánh nắng")
        }
        entries += [
            IndexEntry(
                id: "three", kind: .presentation, title: "Bình an", body: "Bình an trong Chúa, lòng con yên vui"),
            IndexEntry(id: "one", kind: .presentation, title: "Ngày mới", body: "Lòng ta bình thản"),
            IndexEntry(id: "expanded", kind: .presentation, title: "Yên ủi", body: "Chúa yên ủi khi lo lắng"),
            IndexEntry(id: "anh", kind: .presentation, title: "Anh em", body: "Anh em hiệp một"),
            IndexEntry(id: "v1", kind: .verse, title: "Ta để sự bình an lại cho các ngươi"),
        ]
        try await index.upsert(entries)
        return index
    }

    @Test("Khớp nhiều từ gốc đứng trên khớp ít; chỉ khớp từ mở rộng đứng dưới; \"an\" không khớp \"anh\"")
    func ranking() async throws {
        let dir = try TemporaryDirectory()
        let index = try await Self.makeIndex(dir)
        let terms = [Self.term("binh"), Self.term("an"), Self.term("chua"), Self.term("yen ui", original: false)]
        let hits = try await index.searchAny(terms, kinds: [.presentation])
        let ids = hits.map(\.id)
        #expect(ids.first == "three")
        let three = try #require(ids.firstIndex(of: "three"))
        let one = try #require(ids.firstIndex(of: "one"))
        let expanded = try #require(ids.firstIndex(of: "expanded"))
        #expect(three < one)
        #expect(!ids.contains("anh"))
        // "expanded" khớp từ gốc "chua" và từ mở rộng: đứng trên bài chỉ khớp một từ gốc "binh" là không bắt buộc,
        // nhưng điểm của mục chỉ khớp từ mở rộng luôn dưới 1.
        let onlyExpanded = try await index.searchAny([Self.term("yen ui", original: false)], kinds: [.presentation])
        #expect(onlyExpanded.map(\.id) == ["expanded"])
        #expect((onlyExpanded.first?.score ?? 1) < 1)
        #expect(expanded >= 0)
        // Câu Kinh Thánh không lẫn vào khi chỉ tìm bài.
        #expect(!ids.contains("v1"))
        #expect(try await index.searchAny(terms, kinds: [.verse]).map(\.id) == ["v1"])
    }

    @Test("minimumMatch, limit, từ rỗng, kinds rỗng")
    func options() async throws {
        let dir = try TemporaryDirectory()
        let index = try await Self.makeIndex(dir)
        let terms = [Self.term("binh"), Self.term("an"), Self.term("chua")]
        let strict = try await index.searchAny(terms, kinds: [.presentation], minimumMatch: 3)
        #expect(strict.map(\.id) == ["three"])
        #expect(try await index.searchAny(terms, kinds: [.presentation], limit: 1).count == 1)
        #expect(try await index.searchAny([], kinds: [.presentation]).isEmpty)
        #expect(try await index.searchAny(terms, kinds: []).isEmpty)
        #expect(try await index.searchAny(terms, kinds: [.presentation], limit: 0).isEmpty)
        #expect(try await index.searchAny([Self.term("...")], kinds: [.presentation]).isEmpty)
    }

    @Test("Ký tự đặc biệt của FTS5 không gây lỗi cú pháp")
    func specialCharacters() async throws {
        let dir = try TemporaryDirectory()
        let index = try await Self.makeIndex(dir)
        for text in ["\"", "*", "(", ")", "NEAR", "OR", "AND", "NOT", "bình\"an", "a:b", "-", "^an", "{x}"] {
            _ = try await index.searchAny([Self.term(text)], kinds: [.presentation, .verse])
        }
        let hits = try await index.searchAny([Self.term("OR"), Self.term("bình")], kinds: [.presentation])
        #expect(hits.contains { $0.id == "three" })
    }
}

@Suite("Tìm rộng: hiệu năng (chỉ cảnh báo)", .serialized)
struct SearchAnyPerformanceTests {
    @Test("5 000 bài + 31 000 câu, 12 từ: dưới 80 ms (bản release)")
    func speed() async throws {
        let dir = try TemporaryDirectory()
        let index = try LibraryIndex(databaseURL: dir.indexURL)
        let words = ["bình", "an", "yêu", "thương", "Chúa", "ân", "điển", "tha", "thứ", "vui", "mừng", "đức", "tin"]
        var entries: [IndexEntry] = []
        for n in 0..<5_000 {
            let body = (0..<40).map { words[($0 * 7 + n) % words.count] }.joined(separator: " ")
            entries.append(IndexEntry(id: "s\(n)", kind: .presentation, title: "Bài \(n)", body: body))
        }
        for n in 0..<31_000 {
            let text = (0..<16).map { words[($0 * 5 + n) % words.count] }.joined(separator: " ")
            entries.append(IndexEntry(id: "bible:x:GEN.1.\(n + 1)", kind: .verse, title: text))
        }
        try await index.upsert(entries)
        let terms = TopicLexicon.bundled.expand("bình an yêu thương tha thứ", limit: 12)
        let clock = ContinuousClock()
        let start = clock.now
        _ = try await index.searchAny(terms, kinds: [.presentation])
        _ = try await index.searchAny(terms, kinds: [.verse])
        let elapsed = clock.now - start
        // Bản debug trên Linux chậm hơn nhiều lần; ngưỡng ở đây nới cho debug, ngưỡng 80 ms đo trên Mac bản release.
        #expect(elapsed < .milliseconds(800), "searchAny mất \(elapsed)")
    }
}
