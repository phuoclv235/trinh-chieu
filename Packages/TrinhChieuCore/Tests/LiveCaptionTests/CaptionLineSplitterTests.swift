import Foundation
import Testing

@testable import LiveCaption

@Suite("Tách dòng phụ đề")
struct CaptionLineSplitterTests {
    let splitter = CaptionLineSplitter(budget: 42, glossary: .standard)

    static func sermon() throws -> [String] {
        let url = try #require(
            Bundle.module.url(forResource: "sermon-vi", withExtension: "txt", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Vị trí từ bắt đầu mỗi dòng (trừ dòng đầu) trong câu gốc.
    func breakPositions(_ lines: [String]) -> [Int] {
        var positions: [Int] = []
        var count = 0
        for line in lines.dropLast() {
            count += TextWords.split(line).count
            positions.append(count)
        }
        return positions
    }

    @Test("Bộ 30 câu giảng mẫu đủ 30 câu")
    func fixtureHasThirtySentences() throws {
        #expect(try Self.sermon().count == 30)
    }

    @Test("Câu giảng mẫu: không dòng nào vượt ngân sách, không mất chữ")
    func sermonLinesFitBudget() throws {
        for sentence in try Self.sermon() {
            let lines = splitter.split(sentence, language: .vietnamese)
            #expect(lines.allSatisfy { $0.count <= 42 }, "\(lines)")
            #expect(lines.joined(separator: " ") == sentence)
            #expect(lines.count == (sentence.count + 41) / 42 || lines.count == (sentence.count + 41) / 42 + 1)
        }
    }

    @Test("Câu giảng mẫu: không tách giữa mục bảng thuật ngữ")
    func sermonKeepsGlossarySpans() throws {
        for sentence in try Self.sermon() {
            let lines = splitter.split(sentence, language: .vietnamese)
            let spans = Glossary.standard.spans(in: TextWords.split(sentence), language: .vietnamese)
            for position in breakPositions(lines) {
                let inside = spans.contains { $0.words.lowerBound < position && position < $0.words.upperBound }
                #expect(!inside, "\(lines)")
            }
        }
    }

    @Test("Câu giảng mẫu: tên riêng có gạch nối còn nguyên trong một dòng")
    func sermonKeepsHyphenatedNames() throws {
        for sentence in try Self.sermon() {
            let lines = splitter.split(sentence, language: .vietnamese)
            for name in sentence.split(separator: " ") where name.contains("-") {
                #expect(lines.contains { $0.contains(name) })
            }
        }
    }

    @Test("Câu giảng mẫu: hai dòng liền nhau lệch không quá 2 lần")
    func sermonLinesAreBalanced() throws {
        for sentence in try Self.sermon() {
            let lines = splitter.split(sentence, language: .vietnamese)
            for (first, second) in zip(lines, lines.dropFirst()) {
                let ratio = Double(max(first.count, second.count)) / Double(min(first.count, second.count))
                #expect(ratio <= 2, "\(lines)")
            }
        }
    }

    @Test("Câu ngắn giữ nguyên một dòng, chuỗi trắng thành rỗng")
    func shortAndEmpty() {
        #expect(splitter.split("  Chúa ban bình an  ", language: .vietnamese) == ["Chúa ban bình an"])
        #expect(splitter.split("   ", language: .vietnamese).isEmpty)
    }

    @Test("Ưu tiên ngắt sau dấu phẩy")
    func prefersPunctuation() {
        let sentence = "Áp-ra-ham đã tin Đức Giê-hô-va, và điều đó kể là công bình cho người."
        let lines = splitter.split(sentence, language: .vietnamese)
        #expect(lines == ["Áp-ra-ham đã tin Đức Giê-hô-va,", "và điều đó kể là công bình cho người."])
    }

    @Test("Tiếng Anh ngắt sau dấu câu")
    func englishBreaksAfterPunctuation() {
        let lines = splitter.split("In the beginning was the Word, and the Word was with God.", language: .english)
        #expect(lines == ["In the beginning was the Word,", "and the Word was with God."])
    }

    @Test("Từ quá dài hơn ngân sách đứng riêng một dòng")
    func overlongWordStandsAlone() {
        let narrow = CaptionLineSplitter(budget: 10, glossary: .standard)
        let lines = narrow.split("Chúng ta yêu Giê-ru-sa-lem mãi", language: .vietnamese)
        #expect(lines.contains("Giê-ru-sa-lem"))
        #expect(lines.joined(separator: " ") == "Chúng ta yêu Giê-ru-sa-lem mãi")
    }

    @Test("Mục thuật ngữ dài hơn ngân sách không bị tách")
    func overlongGlossaryEntryStaysWhole() {
        let narrow = CaptionLineSplitter(budget: 12, glossary: .standard)
        let lines = narrow.split("Ngợi khen Đức Chúa Jêsus Christ luôn", language: .vietnamese)
        #expect(lines.contains("Đức Chúa Jêsus Christ"))
    }
}
