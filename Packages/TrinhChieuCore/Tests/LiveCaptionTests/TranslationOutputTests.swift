import Foundation
import Testing

@testable import LiveCaption

@Suite("Kết quả dịch")
struct TranslationOutputTests {
    static let toEnglish = TranslationRequest(
        text: "Vì Đức Chúa Trời yêu thương thế gian.", source: .vietnamese, target: .english)
    static let toVietnamese = TranslationRequest(
        text: "For God so loved the world.", source: .english, target: .vietnamese)

    func error(_ raw: String, _ request: TranslationRequest) -> TranslationOutputError? {
        do {
            _ = try TranslationOutput.validated(raw, for: request)
            return nil
        } catch let error as TranslationOutputError {
            return error
        } catch {
            return nil
        }
    }

    // MARK: Làm sạch

    @Test("Kết quả sạch giữ nguyên")
    func cleanPassesThrough() throws {
        let result = try TranslationOutput.validated("For God so loved the world.", for: Self.toEnglish)
        #expect(result == "For God so loved the world.")
    }

    @Test("Gộp khoảng trắng và xuống dòng thành một dấu cách")
    func collapsesWhitespace() throws {
        let raw = "  For God\n so  loved\t\tthe\r\nworld.  "
        #expect(try TranslationOutput.validated(raw, for: Self.toEnglish) == "For God so loved the world.")
    }

    @Test("Bỏ cặp ngoặc kép bọc ngoài", arguments: ["\"%\"", "\u{201C}%\u{201D}", "'%'", "\u{00AB}%\u{00BB}"])
    func stripsQuotes(pattern: String) throws {
        let raw = pattern.replacingOccurrences(of: "%", with: "For God so loved the world.")
        #expect(try TranslationOutput.validated(raw, for: Self.toEnglish) == "For God so loved the world.")
    }

    @Test("Giữ ngoặc khi bên trong còn ngoặc cùng loại")
    func keepsInnerQuotes() throws {
        let raw = "\"Come,\" He said, \"follow Me.\""
        #expect(try TranslationOutput.validated(raw, for: Self.toEnglish) == raw)
    }

    @Test(
        "Bỏ tiền tố nhãn",
        arguments: ["Translation:", "translation :", "TRANSLATION:", "English:", "Bản dịch:", "Tiếng Việt:"])
    func stripsLabel(label: String) throws {
        // "translation :" có dấu cách trước hai chấm, không phải tiền tố chuẩn: giữ nguyên.
        let raw = "\(label) For God so loved the world."
        let result = try TranslationOutput.validated(raw, for: Self.toEnglish)
        if label == "translation :" {
            #expect(result == raw)
        } else {
            #expect(result == "For God so loved the world.")
        }
    }

    @Test("Tiền tố rồi ngoặc kép: bỏ cả hai")
    func labelThenQuotes() throws {
        let raw = "Translation: \"For God so loved the world.\""
        #expect(try TranslationOutput.validated(raw, for: Self.toEnglish) == "For God so loved the world.")
    }

    // MARK: Lỗi

    @Test("Rỗng, chỉ khoảng trắng, chỉ ngoặc hay chỉ nhãn: empty", arguments: ["", "   \n", "\"\"", "Translation:"])
    func empty(raw: String) {
        #expect(error(raw, Self.toEnglish) == .empty)
    }

    @Test("Dài hơn ba lần nguồn: tooLong")
    func tooLong() {
        let source = String(repeating: "a", count: 40)
        let request = TranslationRequest(text: source, source: .vietnamese, target: .english)
        #expect(error(String(repeating: "word ", count: 30), request) == .tooLong)
        #expect(error(String(repeating: "b", count: 120), request) == nil)
    }

    @Test("Nguồn ngắn: ngưỡng tối thiểu 80 ký tự")
    func tooLongMinimum() {
        let request = TranslationRequest(text: "A-men", source: .vietnamese, target: .english)
        #expect(error(String(repeating: "x", count: 80), request) == nil)
        #expect(error(String(repeating: "x", count: 81), request) == .tooLong)
    }

    @Test("Trùng nguồn sau khi gộp dấu, nguồn từ 4 từ: unchanged")
    func unchanged() {
        #expect(error("Vì Đức Chúa Trời yêu thương thế gian.", Self.toEnglish) == .unchanged)
        #expect(error("vi duc chua troi yeu thuong the gian.", Self.toEnglish) == .unchanged)
        #expect(error("For God so loved the world.", Self.toVietnamese) == .unchanged)
    }

    @Test("Nguồn dưới 4 từ trùng kết quả: không phải lỗi")
    func shortUnchangedAllowed() throws {
        let request = TranslationRequest(text: "Ha-lê-lu-gia!", source: .vietnamese, target: .english)
        #expect(try TranslationOutput.validated("Ha-lê-lu-gia!", for: request) == "Ha-lê-lu-gia!")
    }

    @Test("Đích tiếng Anh mà ra tiếng Việt: wrongLanguage")
    func vietnameseInsteadOfEnglish() {
        #expect(error("Vì Chúa yêu thế gian lắm.", Self.toEnglish) == .wrongLanguage)
    }

    @Test("Đích tiếng Anh, lẫn vài từ tiếng Việt dưới 20%: chấp nhận")
    func fewVietnameseWordsAllowed() {
        let raw = "We sing the hymn số 12 together with the whole church today and give thanks"
        #expect(error(raw, Self.toEnglish) == nil)
    }

    @Test("Đích tiếng Việt mà ra tiếng Anh: wrongLanguage")
    func englishInsteadOfVietnamese() {
        #expect(error("For God so loved the whole world.", Self.toVietnamese) == .wrongLanguage)
    }

    @Test("Đích tiếng Việt, câu viết không dấu từ 6 từ: wrongLanguage")
    func vietnameseWithoutMarks() {
        #expect(error("Vi Chua yeu the gian lam", Self.toVietnamese) == .wrongLanguage)
    }

    @Test("Thứ tự kiểm: rỗng trước, rồi quá dài, rồi trùng, rồi sai ngôn ngữ")
    func checkOrder() {
        let long = String(repeating: "Đức Chúa Trời yêu thương ", count: 10)
        #expect(error(long, Self.toEnglish) == .tooLong)
        let request = TranslationRequest(text: "Chúa yêu thương thế gian", source: .vietnamese, target: .english)
        #expect(error("Chúa yêu thương thế gian", request) == .unchanged)
    }

    // MARK: Không được bắt nhầm

    @Test("Câu tiếng Việt ngắn không dấu như A-men, Ô-sa-na: hợp lệ", arguments: ["A-men", "Amen.", "Ô-sa-na"])
    func shortVietnameseWithoutMarks(text: String) throws {
        let request = TranslationRequest(text: "Amen.", source: .english, target: .vietnamese)
        #expect(try TranslationOutput.validated(text, for: request) == text)
    }

    @Test("Câu tiếng Anh có tên riêng tiếng Việt: hợp lệ")
    func englishWithVietnameseNames() throws {
        let raw = "Pastor Nguyễn Văn Hùng from Hội Thánh Đà Nẵng will lead us in prayer."
        #expect(try TranslationOutput.validated(raw, for: Self.toEnglish) == raw)
    }

    @Test("Câu tiếng Anh chỉ gồm tên riêng tiếng Việt: hợp lệ")
    func englishOnlyNames() throws {
        let result = try TranslationOutput.validated("Đà Nẵng, Huế, Sài Gòn.", for: Self.toEnglish)
        #expect(result == "Đà Nẵng, Huế, Sài Gòn.")
    }

    @Test("Câu tiếng Anh có từ mượn có dấu: hợp lệ")
    func englishWithLoanWords() throws {
        let raw = "After the service we will share a simple café lunch with every family here."
        #expect(try TranslationOutput.validated(raw, for: Self.toEnglish) == raw)
    }

    @Test("Câu tiếng Anh nhiều từ mượn có dấu sắc, huyền, ngã: hợp lệ")
    func englishWithManyLoanWords() throws {
        let raw = "café résumé señor fiancée naïve à la carte entrée"
        let request = TranslationRequest(
            text: "Một câu đủ dài để nhận bản dịch này.", source: .vietnamese, target: .english)
        #expect(try TranslationOutput.validated(raw, for: request) == raw)
    }

    @Test("Tiếng Việt chỉ có dấu mũ hoặc thanh đơn vẫn bị nhận khi đủ từ đặc trưng")
    func vietnameseDetectedByDistinctMarks() {
        #expect(error("chúng tôi được ở trong nhà của Chúa mãi mãi", Self.toEnglish) == .wrongLanguage)
    }

    @Test("Câu tiếng Việt có tên riêng tiếng Anh: hợp lệ")
    func vietnameseWithEnglishNames() throws {
        let raw = "Mục sư John Smith từ Texas sẽ giảng Lời Chúa sáng nay."
        #expect(try TranslationOutput.validated(raw, for: Self.toVietnamese) == raw)
    }

    @Test("Nguồn tiếng Anh ngắn trùng kết quả tiếng Việt (tên riêng): không bắt nhầm unchanged")
    func shortNameEcho() throws {
        let request = TranslationRequest(text: "John Smith", source: .english, target: .vietnamese)
        #expect(try TranslationOutput.validated("John Smith", for: request) == "John Smith")
    }

    // MARK: Bảng thuật ngữ

    @Test("Bản dịch dùng đúng chữ đích: không thiếu mục nào")
    func glossaryHit() {
        let entry = GlossaryEntry(vi: "Đức Thánh Linh", en: "the Holy Spirit")
        let request = TranslationRequest(
            text: "Đức Thánh Linh ở cùng anh em.", source: .vietnamese, target: .english, glossary: [entry])
        #expect(TranslationOutput.glossaryMisses(in: "The HOLY spirit is with you.", for: request).isEmpty)
    }

    @Test("Bản dịch không dùng chữ đích: báo mục thiếu, không sửa")
    func glossaryMiss() {
        let spirit = GlossaryEntry(vi: "Đức Thánh Linh", en: "the Holy Spirit")
        let grace = GlossaryEntry(vi: "ân điển", en: "grace")
        let request = TranslationRequest(
            text: "Đức Thánh Linh ban ân điển.", source: .vietnamese, target: .english, glossary: [spirit, grace])
        #expect(TranslationOutput.glossaryMisses(in: "The Holy Ghost gives grace.", for: request) == [spirit])
    }

    @Test("Đích tiếng Việt so sau khi gộp dấu")
    func glossaryFoldedVietnamese() {
        let entry = GlossaryEntry(vi: "Hội Thánh", en: "the church")
        let request = TranslationRequest(
            text: "Welcome to the church.", source: .english, target: .vietnamese, glossary: [entry])
        #expect(TranslationOutput.glossaryMisses(in: "Chào mừng đến hoi thanh.", for: request).isEmpty)
        #expect(TranslationOutput.glossaryMisses(in: "Chào mừng đến nhà thờ.", for: request) == [entry])
    }

    @Test("Mục không có trong nguồn thì không tính")
    func glossaryNotInSource() {
        let entry = GlossaryEntry(vi: "ân điển", en: "grace")
        let request = TranslationRequest(
            text: "Chúa yêu anh em.", source: .vietnamese, target: .english, glossary: [entry])
        #expect(TranslationOutput.glossaryMisses(in: "God loves you.", for: request).isEmpty)
    }
}
