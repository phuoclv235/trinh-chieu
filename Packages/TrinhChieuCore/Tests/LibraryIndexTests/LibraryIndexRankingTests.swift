import Foundation
import Testing

@testable import LibraryIndex

/// Thứ tự kết quả tìm theo bậc (Phuoc 20/12: ưu tiên tựa bài trước, rồi bài có lời giống).
@Suite("LibraryIndex: xếp hạng theo tựa rồi theo lời")
struct LibraryIndexRankingTests {
    static let songs: [IndexEntry] = [
        // Lời ngắn, lặp đúng các từ nhiều lần: bm25 cũ đẩy bài này lên trên bài có tựa khớp.
        song("lyrics-heavy", "Hát Mừng", lyrics: "Ân điển Chúa, ân điển Chúa, ân điển Chúa"),
        song("title-long", "Ân Điển Chúa Đủ Cho Con", lyrics: "Ngài phán cùng con"),
        song("title-exact", "Ân Điển Chúa", lyrics: "Lời một bài khác hẳn"),
        song("title-mid", "Ôi Ân Điển Chúa Lạ Lùng", lyrics: "Xin dâng lời cảm tạ"),
        song("title-scattered", "Chúa Ban Ân Điển", lyrics: "Ngợi khen danh Ngài"),
        song("lyrics-near", "Bài Ca Mới", lyrics: "Ân sâu rộng thay điển chương Chúa ban cho"),
        song(
            "lyrics-far", "Bài Ca Cũ",
            lyrics: "Ân tình xưa nay vẫn luôn còn mãi mãi trong lòng con, điển tích về Chúa"),
    ]

    static func makeIndex(_ dir: borrowing TemporaryDirectory) async throws -> LibraryIndex {
        let index = try LibraryIndex(databaseURL: dir.indexURL)
        try await index.upsert(songs)
        return index
    }

    @Test("Tựa khớp đứng trước lời: tựa trùng hẳn, tựa bắt đầu bằng cụm, tựa chứa cụm, tựa đủ từ, rồi lời")
    func titleTiersComeBeforeLyrics() async throws {
        let dir = try TemporaryDirectory()
        let index = try await Self.makeIndex(dir)
        let ids = try await index.search("an dien chua", kinds: [.presentation]).map(\.id)
        #expect(
            ids == [
                "title-exact", "title-long", "title-mid", "title-scattered", "lyrics-heavy", "lyrics-near",
                "lyrics-far",
            ])
    }

    @Test("Gõ một câu hát: bài có câu liền mạch đứng trước bài chỉ có đủ từ rải rác")
    func lyricPhraseBeatsScatteredWords() async throws {
        let dir = try TemporaryDirectory()
        let index = try LibraryIndex(databaseURL: dir.indexURL)
        try await index.upsert([
            song("scattered", "Bài Một", lyrics: "Con đến với Ngài hôm nay. Ngài yêu thương con mãi, dẫn đường con đi"),
            song("phrase", "Bài Hai", lyrics: "Ngài yêu con dẫu con lầm lạc"),
        ])
        let ids = try await index.search("ngai yeu con", kinds: [.presentation]).map(\.id)
        #expect(ids == ["phrase", "scattered"])
    }

    @Test("Một từ: tựa chứa từ đứng trước bài chỉ có trong lời; tựa trùng hẳn đứng đầu")
    func singleWordPrefersTitle() async throws {
        let dir = try TemporaryDirectory()
        let index = try LibraryIndex(databaseURL: dir.indexURL)
        try await index.upsert([
            song("lyrics", "Bài Ca", lyrics: "Hallelujah hallelujah hallelujah"),
            song("title", "Hallelujah Chúa Sống", lyrics: "Ngài sống lại"),
            song("exact", "Hallelujah", lyrics: "Ca ngợi"),
        ])
        let hits = try await index.search("hallelujah", kinds: [.presentation])
        #expect(hits.map(\.id) == ["exact", "title", "lyrics"])
        #expect(hits.map(\.score) == hits.map(\.score).sorted(by: >))
        #expect(hits[0].score >= LibraryIndex.titleExactScore)
        #expect(hits[0].score < LibraryIndex.numberPrefixScore)
    }

    @Test("Tựa trùng hẳn bỏ qua dấu câu và dấu thanh")
    func exactTitleIgnoresPunctuation() {
        #expect(LibraryIndex.titleRank("Chúa Ơi!", foldedQuery: "chua oi") == 0)
        #expect(LibraryIndex.titleRank("Chúa Ơi, Con Cần Ngài", foldedQuery: "chua oi") == 1)
        #expect(LibraryIndex.titleRank("Lạy Chúa Ơi", foldedQuery: "chua oi") == 2)
        #expect(LibraryIndex.titleRank("Chúa", foldedQuery: "") == 2)
    }

    @Test("Ký tự đặc biệt của FTS5 trong truy vấn nhiều từ không gây lỗi ở các bậc cụm từ và NEAR")
    func specialCharactersInTiers() async throws {
        let dir = try TemporaryDirectory()
        let index = try await Self.makeIndex(dir)
        for query in ["an \"dien", "an) dien(", "an NEAR( dien", "{an} : dien", "an * dien", "an - dien", "an ^dien"] {
            _ = try await index.search(query, kinds: Set(IndexKind.allCases))
        }
        #expect(try await index.search("ân, điển! chúa?", kinds: [.presentation]).first?.id == "title-exact")
    }
}
