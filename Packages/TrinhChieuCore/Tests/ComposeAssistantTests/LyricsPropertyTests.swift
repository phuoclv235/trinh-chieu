import ComposeAssistant
import CoreModel
import CorruptCorpus
import Foundation
import Importers
import Testing

/// Văn bản lời bài hát sinh có hạt giống: trộn dòng lời, nhãn, dòng trống, `//`, hợp âm.
func generatedLyrics(seed: UInt64) -> String {
    var random = SeededRandom(seed: seed)
    let words = ["Sáng", "nay", "con", "đến", "trước", "mặt", "Ngài", "Morning", "light", "I", "come", "to", "You"]
    let labels = ["[Câu 1]", "[Câu 2]", "[Điệp khúc]", "ĐK:", "Câu 3", "[Cầu nối]", "[Kết]"]
    let chords = ["C G Am F", "[C]", "Dm7 G"]
    var lines: [String] = []
    let count = 3 + Int(random.next(below: 40))
    for _ in 0..<count {
        switch random.next(below: 10) {
        case 0:
            lines.append(labels[Int(random.next(below: UInt64(labels.count)))])
        case 1:
            lines.append("")
        case 2:
            lines.append("//")
        case 3:
            lines.append(chords[Int(random.next(below: UInt64(chords.count)))])
        default:
            let length = 1 + Int(random.next(below: 12))
            let line = (0..<length).map { _ in words[Int(random.next(below: UInt64(words.count)))] }
            lines.append(line.joined(separator: " "))
        }
    }
    return lines.joined(separator: "\n")
}

/// Bỏ dấu cách và dấu `//` để so chữ theo thứ tự.
private func letters(_ text: String) -> String {
    String(text.filter { !$0.isWhitespace && $0 != "/" })
}

@Suite("Trợ lý soạn: tính chất trên văn bản sinh")
struct LyricsPropertyTests {
    @Test("200 văn bản: mỗi dòng nháp là phần liền của một dòng gốc, đúng thứ tự; không trang rỗng; tất định")
    func generated() {
        let options = LyricsComposeOptions(removeChords: false)
        for seed in 0..<200 {
            let text = generatedLyrics(seed: UInt64(seed))
            let draft = LyricsComposer.compose(text, options: options)
            #expect(draft == LyricsComposer.compose(text, options: options), "hạt giống \(seed)")
            let source = text.components(separatedBy: "\n")
            // Lời chính và lời dịch là hai dòng chảy riêng, mỗi dòng chảy giữ thứ tự của văn bản gốc.
            var cursors = [0, 0]
            for section in draft.lyrics.sections {
                for slide in section.slides {
                    #expect(!slide.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "hạt giống \(seed)")
                    var stream = 0
                    for line in slide.components(separatedBy: "\n") {
                        if line == "//" {
                            stream = 1
                            continue
                        }
                        let found = (cursors[stream]..<source.count).first { source[$0].contains(line) }
                        #expect(found != nil, "hạt giống \(seed): “\(line)”")
                        cursors[stream] = found ?? cursors[stream]
                    }
                }
            }
        }
    }

    @Test("Soạn lại văn bản dựng từ bản nháp cho cùng các trang")
    func roundTrip() {
        for seed in 0..<200 {
            let draft = LyricsComposer.compose(generatedLyrics(seed: UInt64(seed)))
            guard !draft.isEmpty else { continue }
            let presentation = draft.lyrics.makePresentation(
                fallbackTitle: "Bài", now: Date(timeIntervalSince1970: 0))
            let again = LyricsComposer.compose(LyricsText.render(presentation))
            #expect(pages(again) == pages(draft), "hạt giống \(seed)")
        }
    }

    @Test("repaginateCompact: đơn ngữ 2 dòng, song ngữ 2+2, không quá mẫu")
    func repaginateCompact() throws {
        let text = "[Câu 1]\nMột\nHai\nBa\nBốn\nNăm\n\n[Điệp khúc]\nSáu\nBảy\nTám\n//\nSix\nSeven\nEight"
        let song = LyricsText.parse(text, maxLinesPerSlide: 12).makePresentation(
            fallbackTitle: "Bài", now: Date(timeIntervalSince1970: 0))
        let result = LyricsComposer.repaginateCompact(song, themeMaxLines: 4)
        let texts = result.groups.map { $0.slides.map(LyricsText.slideText) }
        let expected: [[String]] = [
            ["Một\nHai", "Ba\nBốn", "Năm"],
            ["Sáu\nBảy\n//\nSix\nSeven", "Tám\n//\nEight"],
        ]
        #expect(texts == expected)
        let narrow = LyricsComposer.repaginateCompact(song, themeMaxLines: 1)
        let first = try #require(narrow.groups.first)
        #expect(first.slides.count == 5)
    }

    @Test("repaginate: giữ mã trang đầu, ghi chú, nền; trang sau mã mới; bài không cần chia trả đúng giá trị cũ")
    func repaginate() throws {
        let text = "[Câu 1]\nMột\nHai\nBa\nBốn\nNăm\nSáu\n\n[Điệp khúc]\nBảy\nTám"
        var song = LyricsText.parse(text, maxLinesPerSlide: 12).makePresentation(
            fallbackTitle: "Bài", now: Date(timeIntervalSince1970: 0))
        song.groups[0].slides[0].notes = "Ghi chú của bạn"
        let options = LyricsComposeOptions(maxLinesPerSlide: 4)
        let result = LyricsComposer.repaginate(song, options: options)
        let first = try #require(result.groups.first)
        #expect(first.slides.map(LyricsText.slideText) == ["Một\nHai\nBa\nBốn", "Năm\nSáu"])
        #expect(first.slides[0].id == song.groups[0].slides[0].id)
        #expect(first.slides[0].notes == "Ghi chú của bạn")
        #expect(first.slides[0].background == song.groups[0].slides[0].background)
        #expect(first.slides[1].id != first.slides[0].id)
        #expect(first.slides[1].notes.isEmpty)
        #expect(result.groups[1] == song.groups[1])
        #expect(result.arrangements == song.arrangements)

        #expect(LyricsComposer.repaginate(result, options: options) == result)
    }

    @Test("repaginate: trang song ngữ chia theo lời chính")
    func repaginateBilingual() {
        let text = "[Câu 1]\nA\nB\nC\nD\n//\na\nb\nc\nd"
        let song = LyricsText.parse(text, maxLinesPerSlide: 12).makePresentation(
            fallbackTitle: "Bài", now: Date(timeIntervalSince1970: 0))
        let result = LyricsComposer.repaginate(song, options: LyricsComposeOptions(maxLinesPerSlide: 4))
        let texts = result.groups[0].slides.map(LyricsText.slideText)
        #expect(texts == ["A\nB\n//\na\nb", "C\nD\n//\nc\nd"])
    }
}
