import ComposeAssistant
import Foundation
import Importers
import Testing

@Suite("Trợ lý soạn: làm sạch văn bản dán")
struct PastedTextTests {
    private func texts(_ text: String) -> [String] {
        PastedText.clean(text).lines.map(\.text)
    }

    @Test("Rỗng, toàn khoảng trắng, toàn dấu câu, toàn biểu tượng: không dòng nào, cảnh báo empty")
    func emptyInputs() {
        for input in ["", "   \n\t\n  ", "... --- !!! //", "🙏🙏 🎵", "\u{200B}\u{FEFF}"] {
            let cleaned = PastedText.clean(input)
            #expect(cleaned.lines.isEmpty, "\(input)")
            #expect(cleaned.issues.contains { $0.code == .empty }, "\(input)")
        }
    }

    @Test("CRLF, BOM, NFD thành NFC, ký tự vô hình, khoảng trắng lạ")
    func normalization() {
        let nfd = "Nguye\u{0302}\u{0303}n"
        let result = texts("\u{FEFF}Dòng một\r\nDòng\u{00A0}\u{00A0}hai\r\n\(nfd) có\u{200B} chữ\u{3000}lạ\tvà TAB")
        #expect(result == ["Dòng một", "Dòng hai", "Nguyễn có chữ lạ và TAB"])
        #expect(result[2].unicodeScalars.count == "Nguyễn có chữ lạ và TAB".unicodeScalars.count)
    }

    @Test("U+2028 và U+2029 tách dòng, cùng số dòng gốc")
    func lineSeparators() {
        let cleaned = PastedText.clean("Một\u{2028}Hai\nBa\u{2029}Bốn")
        #expect(cleaned.lines.map(\.text) == ["Một", "Hai", "Ba", "Bốn"])
        #expect(cleaned.lines.map(\.sourceLine) == [1, 1, 2, 2])
    }

    @Test("Cắt ở 20 000 ký tự, không cắt giữa một chữ có dấu")
    func characterLimit() {
        let decomposed = "e\u{0302}\u{0301}"
        let line = String(repeating: "a", count: 99) + "\n"
        let lineCount = (ComposeLimits.maxCharacters - 1) / 100
        let padding = ComposeLimits.maxCharacters - 1 - lineCount * 100
        let text =
            String(repeating: line, count: lineCount) + String(repeating: "a", count: padding) + decomposed + "bbb"
        let cleaned = PastedText.clean(text)
        #expect(cleaned.issues.contains { $0.code == .truncated && $0.message.contains("20 000") })
        let last = cleaned.lines.last?.text ?? ""
        #expect(last.hasSuffix("ế"))
        #expect(!last.contains("b"))
    }

    @Test("Cắt ở 600 dòng, dòng dài cắt ở 400 ký tự")
    func lineLimits() {
        let many = (1...700).map { "Dòng \($0)" }.joined(separator: "\n")
        let cleaned = PastedText.clean(many)
        #expect(cleaned.lines.count == ComposeLimits.maxLines)
        #expect(cleaned.issues.contains { $0.code == .truncated && $0.message.contains("700") })

        let long = PastedText.clean(String(repeating: "chữ ", count: 200))
        #expect(long.lines.first?.text.count ?? 0 <= ComposeLimits.maxLineCharacters)
        #expect(long.issues.contains { $0.code == .lineCut && $0.line == 1 })
    }

    @Test("Đường dẫn và dòng chỉ có biểu tượng bị bỏ; biểu tượng đầu dòng bị bỏ, giữa dòng giữ nguyên")
    func junk() {
        let cleaned = PastedText.clean(
            "https://vi-du.test/a\nwww.vi-du.test\n🙏🙏\n👉 Ca ngợi 🎵 Chúa\nXem tại https://vi-du.test nhé")
        #expect(cleaned.lines.map(\.text) == ["Ca ngợi 🎵 Chúa", "Xem tại https://vi-du.test nhé"])
        let junk = cleaned.issues.first { $0.code == .junkRemoved }
        #expect(junk?.line == 1)
        #expect(junk?.message.contains("3 dòng") == true)
    }

    @Test("Chữ ngoài tiếng Việt, tiếng Anh giữ nguyên; chuỗi biểu tượng nối giữ nguyên")
    func otherScripts() {
        #expect(texts("주님을 찬양해\n讚美主") == ["주님을 찬양해", "讚美主"])
        #expect(texts("Gia đình 👨‍👩‍👧 hát") == ["Gia đình 👨‍👩‍👧 hát"])
    }

    @Test("Dòng trống: bỏ ở hai đầu, từ ba dòng liền nhau còn hai")
    func blankLines() {
        #expect(texts("\n\nMột\n\n\n\n\nHai\n\n") == ["Một", "", "", "Hai"])
        #expect(texts("Một\n\nHai") == ["Một", "", "Hai"])
    }

    @Test("Giải mã tệp: UTF-16 có BOM, Windows-1258, byte hỏng; nhận ra tệp nhị phân")
    func decoding() {
        var utf16 = Data([0xFF, 0xFE])
        utf16.append("Sáng nay".data(using: .utf16LittleEndian) ?? Data())
        #expect(PastedText.decode(utf16) == "Sáng nay")
        // "Chúa" theo Windows-1258: C h ú(0xFA) a.
        #expect(PastedText.decode(Data([0x43, 0x68, 0xFA, 0x61])) == "Chúa")
        let broken = PastedText.decode(Data([0x41, 0xC3, 0x28, 0x42]))
        #expect(broken.hasPrefix("A"))
        #expect(PastedText.looksBinary(Data([0x25, 0x50, 0x44, 0x46, 0x00, 0x01, 0x02])))
        #expect(!PastedText.looksBinary(Data("Lời bài hát\n".utf8)))
    }
}
