import Foundation
import Testing

@testable import TrinhChieu

@Suite("Hướng dẫn sử dụng (T1.11b)")
struct HelpBookTests {
    @Test("Đọc bài: tiêu đề, câu tóm tắt, bước, gạch đầu dòng, bảng, Xem thêm")
    func parsesArticle() {
        let markdown = """
            # Trình chiếu
            Đưa lời lên màn trong buổi nhóm.

            ## Đưa một trang lên màn

            1. Bấm thẻ trang.
            2. Bấm ⌘K để tìm.

            - F1 xoá tất cả.
            - F2 xoá Nền.

            | Phím | Việc |
            | --- | --- |
            | ⌘B | Gắn Màn LED |

            Xem thêm: Bảng phím tắt · Khi có sự cố
            """
        let article = HelpArticle.parse(id: "trinh-chieu", markdown: markdown)
        #expect(article.title == "Trình chiếu")
        #expect(article.lede == "Đưa lời lên màn trong buổi nhóm.")
        #expect(
            article.blocks == [
                .heading("Đưa một trang lên màn", level: 2),
                .steps(["Bấm thẻ trang.", "Bấm ⌘K để tìm."]),
                .bullets(["F1 xoá tất cả.", "F2 xoá Nền."]),
                .table([["Phím", "Việc"], ["⌘B", "Gắn Màn LED"]]),
            ])
        #expect(article.seeAlso == ["Bảng phím tắt", "Khi có sự cố"])
    }

    @Test("Tệp thiếu tiêu đề vẫn đọc được, lấy tên tệp")
    func missingTitle() {
        let article = HelpArticle.parse(id: "bai-la", markdown: "Chỉ có một dòng.")
        #expect(article.title == "bai-la")
        #expect(article.lede == "Chỉ có một dòng.")
    }

    @Test("Tìm không phân biệt dấu, hoa thường; đoạn trích trỏ đúng chữ khớp")
    func searchFoldsDiacritics() {
        let article = HelpArticle.parse(
            id: "khi-co-su-co",
            markdown:
                "# Khi có sự cố\nXử lý nhanh.\n\n## LED màn đen\n\n1. Nhìn nút **Live**, đèn tắt là LED không gắn."
        )
        let book = HelpBook(articles: [article])
        let hits = book.search("MAN DEN")
        #expect(hits.first?.heading == "LED màn đen")
        if let hit = hits.first {
            #expect(String(Array(hit.snippet)[hit.match]).lowercased() == "màn đen")
        }
        #expect(book.search("   ").isEmpty)
        #expect(book.search("không có chữ này").isEmpty)
    }

    @Test(
        "Bộ bài đi kèm app đủ bài, Xem thêm trỏ tới bài có thật", arguments: [InterfaceLanguage.vietnamese, .english])
    func bundledBook(language: InterfaceLanguage) {
        let book = HelpBook.load(language: language)
        #expect(book.articles.count == HelpBook.groups.flatMap(\.ids).count)
        for article in book.articles {
            for title in article.seeAlso {
                #expect(book.article(titled: title) != nil, "\(article.id): Xem thêm “\(title)” không có bài")
            }
        }
    }

    @Test("Giao diện tiếng Anh đọc bản .en.md của từng bài (TQ.1)")
    func englishArticles() {
        let vietnamese = HelpBook.load(language: .vietnamese)
        let english = HelpBook.load(language: .english)
        #expect(english.article("bat-dau")?.title == "Getting started")
        for article in english.articles {
            #expect(article.title != vietnamese.article(article.id)?.title, "\(article.id): chưa có bản tiếng Anh")
        }
    }

    @Test("Dòng See also: của bài tiếng Anh")
    func parsesEnglishSeeAlso() {
        let article = HelpArticle.parse(
            id: "trinh-chieu",
            markdown: "# Presenting\nPut lyrics on screen.\n\nSee also: Keyboard shortcuts · Scripture")
        #expect(article.seeAlso == ["Keyboard shortcuts", "Scripture"])
    }
}
