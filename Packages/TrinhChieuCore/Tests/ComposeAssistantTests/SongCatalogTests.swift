import ComposeAssistant
import CoreModel
import Foundation
import Importers
import Testing

@Suite("Trợ lý soạn: danh mục bài hát")
struct SongCatalogTests {
    @Test("Theo số: bỏ số 0 đầu; tập ưu tiên đứng trước; số lạ không có gì")
    func byNumber() {
        let leadingZero = testCatalog.matches(number: "56", hymnal: nil)
        #expect(leadingZero.map(\.entry.id) == [songID(4)])
        let padded = testCatalog.matches(number: "0012", hymnal: nil)
        #expect(padded.map(\.entry.id) == [songID(1)])

        let plain = testCatalog.matches(number: "34", hymnal: nil)
        #expect(plain.map(\.entry.id) == [songID(2), songID(3)])
        let preferred = testCatalog.matches(number: "34", hymnal: "tôn vinh ca")
        #expect(preferred.map(\.entry.id) == [songID(3), songID(2)])

        #expect(testCatalog.matches(number: "999", hymnal: nil).isEmpty)
        #expect(testCatalog.matches(number: "", hymnal: nil).isEmpty)
    }

    @Test("Theo tên: đúng tên không dấu 1,0; tiền tố 0,85; theo từ từ 0,6")
    func byTitle() throws {
        let exact = testCatalog.matches(title: "anh sang ban mai")
        let first = try #require(exact.first)
        #expect(first.entry.id == songID(1))
        #expect(first.score == 1)
        #expect(first.reason == .exactTitle)

        let prefix = testCatalog.matches(title: "Ngợi Khen Đấng Chăn Chiên")
        #expect(prefix.map(\.entry.id) == [songID(6), songID(7)])
        #expect(prefix.map(\.reason) == [.exactTitle, .titlePrefix])
        #expect(prefix.last?.score == 0.85)

        let words = testCatalog.matches(title: "Vững Vàng Đá")
        #expect(words.first?.entry.id == songID(8))
        #expect(words.first?.reason == .titleWords)
        #expect((words.first?.score ?? 0) >= 0.6)

        #expect(testCatalog.matches(title: "Một tên không có").isEmpty)
        #expect(testCatalog.matches(title: "   ").isEmpty)
        #expect(testCatalog.matches(title: "Ánh Sáng Ban Mai", limit: 0).isEmpty)
    }

    @Test("Trùng tên: cả hai bài cùng điểm, theo thứ tự trong danh mục; bài không tên không khớp")
    func duplicateTitles() {
        let matches = testCatalog.matches(title: "Tạ Ơn Ngài")
        #expect(matches.map(\.entry.id) == [songID(9), songID(10)])
        #expect(matches.allSatisfy { $0.score == 1 })
        #expect(!testCatalog.matches(title: "Tạ Ơn").contains { $0.entry.id == songID(11) })
    }

    @Test("Từ các bài có sẵn: chỉ lấy bài hát; quá giới hạn thì cắt")
    func fromPresentations() {
        let song = LyricsText.parse("Tiêu đề: Ánh Sáng Ban Mai\nSố: 12\n\n[Câu 1]\nMột")
            .makePresentation(fallbackTitle: "Bài", now: Date(timeIntervalSince1970: 0))
        let catalog = SongCatalog(presentations: [song])
        #expect(catalog.count == 1)
        #expect(catalog.matches(number: "12", hymnal: nil).first?.entry.id == song.id)

        let many = (0..<(ComposeLimits.maxSongCatalog + 10)).map {
            SongCatalog.Entry(id: UUID(hashing: "many:\($0)"), title: "Bài \($0)")
        }
        #expect(SongCatalog(entries: many).count == ComposeLimits.maxSongCatalog)
    }
}
