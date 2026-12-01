import Foundation
import Scripture
import Testing

@testable import LiveCaption

@Suite("Bảng thuật ngữ dịch")
struct GlossaryTests {
    let standard = Glossary.standard

    func english(_ text: String, language: CaptionLanguage = .vietnamese) -> [String] {
        standard.matches(in: text, language: language).map(\.en)
    }

    @Test("Bảng mặc định có ít nhất 80 mục, schemaVersion 1")
    func standardSize() {
        #expect(standard.entries.count >= 80)
        #expect(standard.schemaVersion == Glossary.currentSchemaVersion)
        #expect(Glossary.currentSchemaVersion == 1)
    }

    @Test("Mỗi mục có id riêng, đủ hai tiếng")
    func standardEntriesAreWellFormed() {
        #expect(Set(standard.entries.map(\.id)).count == standard.entries.count)
        #expect(standard.entries.allSatisfy { !$0.vi.isEmpty && !$0.en.isEmpty })
        #expect(Set(standard.entries.map(\.vi)).count == standard.entries.count)
    }

    @Test("Không chép tên 66 sách vào bảng")
    func standardHasNoBookNames() {
        let books = Set(BookCatalog.standard.books.map(\.nameVi))
        #expect(standard.entries.allSatisfy { !books.contains($0.vi) })
    }

    @Test("Thuật ngữ Tin Lành, không dùng từ của Công giáo")
    func standardUsesProtestantTerms() {
        let vietnamese = Set(standard.entries.map(\.vi))
        for term in ["Hội Thánh", "buổi nhóm", "Mục sư", "Chúa Nhật", "thánh ca", "Đức Giê-hô-va"] {
            #expect(vietnamese.contains(term))
        }
        for term in ["Giáo hội", "Thánh lễ", "Linh mục"] {
            #expect(!vietnamese.contains(term))
        }
    }

    @Test("Mục dài thắng mục ngắn")
    func longestMatchWins() {
        #expect(english("Đức Chúa Jêsus Christ đã sống lại") == ["the Lord Jesus Christ"])
        #expect(english("Đức Chúa Trời Toàn Năng") == ["God Almighty"])
        #expect(english("Hội Thánh Tin Lành Việt Nam") == ["the Evangelical Church of Vietnam"])
    }

    @Test("Tiếng Việt so không phân biệt dấu và hoa thường")
    func vietnameseIgnoresDiacritics() {
        #expect(english("duc chua jesus christ") == ["the Lord Jesus Christ"])
        #expect(english("HỘI THÁNH") == ["the church"])
    }

    @Test("Dấu câu dính liền không cản việc khớp")
    func punctuationIsIgnored() {
        #expect(english("về Giê-ru-sa-lem, rồi") == ["Jerusalem"])
        #expect(english("(Phao-lô)") == ["Paul"])
    }

    @Test("Tiếng Việt khớp theo ranh giới âm tiết")
    func vietnameseRespectsSyllables() {
        #expect(english("Ba Ngôi") == ["the Trinity"])
        #expect(english("Thánhh Linh").isEmpty)
    }

    @Test("Tiếng Anh không phân biệt hoa thường, theo ranh giới từ")
    func englishWordBoundaries() {
        #expect(english("the holy spirit moves", language: .english) == ["the Holy Spirit"])
        #expect(english("a godly life", language: .english).isEmpty)
        #expect(english("God is good", language: .english) == ["God"])
    }

    @Test("Mỗi mục trả một lần, theo thứ tự xuất hiện")
    func uniqueInOrder() {
        let found = english("Hội Thánh cầu nguyện, rồi Hội Thánh ngợi khen")
        #expect(found == ["the church", "pray", "praise"])
    }

    @Test("Hai lần khớp không chồng lên nhau")
    func matchesDoNotOverlap() {
        let found = standard.matches(in: "Đức Chúa Jêsus Christ", language: .vietnamese)
        #expect(found.count == 1)
        #expect(!found.contains { $0.vi == "Jêsus Christ" })
    }

    @Test("Chuỗi rỗng hay bảng rỗng không khớp gì")
    func emptyInputs() {
        #expect(standard.matches(in: "", language: .vietnamese).isEmpty)
        #expect(Glossary().matches(in: "Hội Thánh", language: .vietnamese).isEmpty)
    }

    @Test("Bảng tự tạo")
    func customGlossary() {
        let entry = GlossaryEntry(vi: "Nhà Nguyện", en: "chapel")
        let glossary = Glossary(entries: [entry])
        #expect(glossary.matches(in: "Chúng ta gặp ở nhà nguyện", language: .vietnamese) == [entry])
        #expect(glossary.matches(in: "the Chapel is open", language: .english) == [entry])
    }

    @Test("text(in:) trả đúng tiếng")
    func entryText() {
        let entry = GlossaryEntry(vi: "ân điển", en: "grace")
        #expect(entry.text(in: .vietnamese) == "ân điển")
        #expect(entry.text(in: .english) == "grace")
    }

    @Test("hints có cả hai tiếng và tên 66 sách, không trùng")
    func hintsIncludeBooks() {
        let hints = standard.hints()
        #expect(Set(hints).count == hints.count)
        for word in ["Hội Thánh", "the church", "Giăng", "John", "Thi-thiên", "Psalms"] {
            #expect(hints.contains(word))
        }
        #expect(BookCatalog.standard.books.allSatisfy { hints.contains($0.nameVi) && hints.contains($0.nameEn) })
    }

    @Test("Mã hoá rồi giải mã giữ nguyên bảng")
    func codableRoundTrip() throws {
        let data = try JSONEncoder().encode(standard)
        #expect(try JSONDecoder().decode(Glossary.self, from: data) == standard)
    }

    @Test("Đọc tệp glossary.json mẫu trong tài liệu định dạng")
    func decodesDocumentedFormat() throws {
        let json = """
            {"schemaVersion": 1, "entries": [
              {"id": "8F477E46-F614-59E0-8CF4-55DED860CBD7", "vi": "Jêsus Christ", "en": "Jesus Christ"},
              {"id": "BE237CA2-1959-5C9B-A7DF-49259BDA43B8", "vi": "Đức Giê-hô-va", "en": "the LORD", "note": "Cựu Ước"}
            ]}
            """
        let glossary = try JSONDecoder().decode(Glossary.self, from: Data(json.utf8))
        #expect(glossary.entries.count == 2)
        #expect(glossary.entries[0].note == nil)
        #expect(glossary.entries[1].note == "Cựu Ước")
    }
}
