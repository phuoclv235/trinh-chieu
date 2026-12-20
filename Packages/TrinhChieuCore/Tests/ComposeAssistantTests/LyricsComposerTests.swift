import ComposeAssistant
import CoreModel
import Foundation
import Importers
import Testing

@Suite("Trợ lý soạn: nhận đoạn, hợp âm, dấu lặp")
struct LyricsSectionTests {
    @Test("Nhãn ngoặc vuông, đầu bài giữ nguyên")
    func bracketLabels() {
        let draft = LyricsComposer.compose(
            "Tiêu đề: Sáng Nay\nSố: 7\n\n[Câu 1]\nMột hai\nBa bốn\n\n[Điệp khúc]\nNăm sáu\n")
        #expect(draft.lyrics.title == "Sáng Nay")
        #expect(draft.lyrics.number == "7")
        #expect(labels(draft) == ["Câu 1", "Điệp khúc"])
        #expect(pages(draft) == [["Một hai\nBa bốn"], ["Năm sáu"]])
        #expect(draft.confidence == .good)
        #expect(!draft.isBilingual)
        #expect(draft.stats.sections == 2)
        #expect(draft.stats.slides == 2)
    }

    @Test("Nhãn trần và đánh số 1., 2.")
    func bareAndNumberedLabels() {
        let bare = LyricsComposer.compose("Câu 1:\nMột\n\nĐK:\nHai\n\nCâu 2\nBa")
        #expect(labels(bare) == ["Câu 1", "Điệp khúc", "Câu 2"])
        let numbered = LyricsComposer.compose("1. Lời một\nTiếp một\n\nĐK: Lời điệp\n\n2. Lời hai")
        #expect(labels(numbered) == ["Câu 1", "Điệp khúc", "Câu 2"])
        #expect(pages(numbered)[0] == ["Lời một\nTiếp một"])
    }

    @Test("Không nhãn, khối trùng chữ là Điệp khúc; dòng Thứ tự: giữ, không gợi ý")
    func unlabeledAndExplicitOrder() {
        let draft = LyricsComposer.compose("A một\nA hai\n\nĐiệp\nĐiệp hai\n\nB một\nB hai\n\nĐiệp\nĐiệp hai")
        #expect(labels(draft) == ["Câu 1", "Điệp khúc", "Câu 2"])
        #expect(draft.lyrics.order == [0, 1, 2, 1])
        #expect(draft.suggestedOrder == nil)

        let ordered = LyricsComposer.compose(
            "Thứ tự: Câu 1, Câu 2\n\n[Câu 1]\nMột\n\n[Điệp khúc]\nĐiệp\n\n[Câu 2]\nHai")
        #expect(ordered.lyrics.hasExplicitOrder)
        #expect(ordered.suggestedOrder == nil)
    }

    @Test("Tên lạ trong dòng Thứ tự: cảnh báo unknownOrderName ở đúng dòng")
    func unknownOrderName() {
        let draft = LyricsComposer.compose("\n\nThứ tự: Câu 1, Cầu nối\n\n[Câu 1]\nMột")
        let issue = draft.issues.first { $0.code == .unknownOrderName }
        #expect(issue?.line == 3)
    }

    @Test("Hợp âm trong dòng và dòng toàn hợp âm bị gỡ; chữ Am trong lời tiếng Anh giữ")
    func chords() {
        let text = "[Verse 1]\n[C]Chúa là [Am]ánh sáng\nC G Am F\nI Am the light, Be my song\nIntro: C G\n[G7]\n"
        let draft = LyricsComposer.compose(text)
        #expect(pages(draft) == [["Chúa là ánh sáng\nI Am the light, Be my song"]])
        #expect(draft.stats.chordLinesRemoved == 3)
        #expect(draft.issues.filter { $0.code == .chordsRemoved }.count == 1)

        let kept = LyricsComposer.compose(text, options: LyricsComposeOptions(removeChords: false))
        #expect(pages(kept)[0][0].contains("[C]"))
    }

    @Test("[A], [B] đứng riêng trong văn bản không có hợp âm khác là nhãn tự đặt")
    func letterLabelsWithoutChords() {
        let draft = LyricsComposer.compose("[A]\nLời phần A\n\n[B]\nLời phần B")
        #expect(draft.lyrics.sections.map(\.label.custom) == ["A", "B"])
        #expect(draft.stats.chordLinesRemoved == 0)
    }

    @Test("Mẫu hợp âm")
    func chordPattern() {
        let chords = ["A", "Am", "C#m7", "Gsus4", "D/F#", "Bb", "Cmaj7", "Eadd9", "F#m7b5", "Gdim", "Caug"]
        let words = ["Amen", "Be", "I", "Hát", "Am7x", "H", "Chúa", "C/", "Cm/H"]
        let chordLine = chords.joined(separator: " ")
        let wordLine = words.joined(separator: " ")
        #expect(LyricsComposer.compose("\(chordLine)\nLời").stats.chordLinesRemoved == 1)
        #expect(LyricsComposer.compose("\(wordLine)\nLời").stats.chordLinesRemoved == 0)
    }

    @Test("Dấu lặp cuối dòng, đứng riêng, trên dòng nhãn: gỡ khỏi chữ, lặp đoạn trong thứ tự gợi ý")
    func repeatMarks() {
        let text = """
            [Câu 1]
            Lời một (x2)
            Lời một tiếp

            [Điệp khúc] (hát 2 lần)
            Điệp khúc

            [Câu 2]
            Lời hai
            x3

            [Câu 3]
            Lời ba
            """
        let draft = LyricsComposer.compose(text)
        #expect(pages(draft) == [["Lời một\nLời một tiếp"], ["Điệp khúc"], ["Lời hai"], ["Lời ba"]])
        #expect(draft.issues.first { $0.code == .repeatMarkRemoved }?.message.contains("3 dấu lặp") == true)
        #expect(draft.suggestedOrder == [0, 1, 1, 2, 2, 2, 1, 1, 3, 1, 1])
    }

    @Test("Dấu lặp: (2x), (2 lần), ĐK x2 trên dòng nhãn trần")
    func repeatMarkForms() {
        let draft = LyricsComposer.compose("Câu 1\nMột\n(2x)\n\nĐK x2\nĐiệp\n\nCâu 2\nHai\n(2 lần)")
        #expect(labels(draft) == ["Câu 1", "Điệp khúc", "Câu 2"])
        #expect(draft.suggestedOrder == [0, 0, 1, 1, 2, 2, 1, 1])
    }

    @Test("Khối liền có điệp khúc lặp: tách Câu và Điệp khúc")
    func continuousBlockWithChorus() {
        let lines = ["V1 a", "V1 b", "V1 c", "Điệp a", "Điệp b", "V2 a", "V2 b", "V2 c", "Điệp a", "Điệp b"]
        let draft = LyricsComposer.compose(lines.joined(separator: "\n"))
        #expect(labels(draft) == ["Câu 1", "Điệp khúc", "Câu 2"])
        #expect(draft.lyrics.order == [0, 1, 2, 1])
        #expect(pages(draft)[1] == ["Điệp a\nĐiệp b"])
        #expect(draft.confidence == .good)
    }

    @Test("Khối liền không lặp: một đoạn Câu, cần xem lại, cảnh báo noSections")
    func continuousBlockWithoutChorus() {
        let lines = (1...10).map { "Dòng lời số \($0)" }
        let draft = LyricsComposer.compose(lines.joined(separator: "\n"))
        #expect(labels(draft) == ["Câu"])
        #expect(draft.confidence == .needsReview)
        #expect(codes(draft.issues).contains(.noSections))
        #expect(pages(draft)[0].count == 3)
    }

    @Test("Văn bản rỗng: bản nháp rỗng, cảnh báo empty")
    func empty() {
        let draft = LyricsComposer.compose("  \n//\n")
        #expect(draft.isEmpty)
        #expect(codes(draft.issues) == [.empty])
    }
}

@Suite("Trợ lý soạn: chia trang lời bài hát")
struct LyricsPaginationTests {
    private func lines(_ count: Int) -> String {
        (1...count).map { "Dòng \($0)" }.joined(separator: "\n")
    }

    private func sizes(_ count: Int, max: Int) -> [Int] {
        let options = LyricsComposeOptions(maxLinesPerSlide: max)
        let draft = LyricsComposer.compose("[Câu 1]\n" + lines(count), options: options)
        return draft.lyrics.sections[0].slides.map { $0.components(separatedBy: "\n").count }
    }

    @Test("Mức 4 dòng: 4 đến 9 dòng")
    func fourLines() {
        #expect(sizes(4, max: 4) == [4])
        #expect(sizes(5, max: 4) == [4, 1])
        #expect(sizes(6, max: 4) == [4, 2])
        #expect(sizes(7, max: 4) == [4, 3])
        #expect(sizes(8, max: 4) == [4, 4])
        #expect(sizes(9, max: 4) == [4, 4, 1])
    }

    @Test("Mức 2 và mức 1")
    func smallLimits() {
        #expect(sizes(5, max: 2) == [2, 2, 1])
        #expect(sizes(3, max: 1) == [1, 1, 1])
    }

    @Test("Giữ chỗ ngắt trang của bạn; tắt thì gộp rồi chia lại")
    func manualBreaks() {
        let text = "[Câu 1]\nA\nB\n\nC\nD\nE"
        #expect(pages(LyricsComposer.compose(text)) == [["A\nB", "C\nD\nE"]])
        let merged = LyricsComposer.compose(text, options: LyricsComposeOptions(keepManualPageBreaks: false))
        #expect(pages(merged) == [["A\nB\nC\nD", "E"]])
    }

    @Test("Dòng dài ngắt sau dấu phẩy gần giữa, không thì ở dấu cách; từ dài không ngắt; mức 0 không xét")
    func longLines() {
        let comma = LyricsComposer.compose("[Câu 1]\nChúa là ánh sáng, Chúa là sức mạnh của con")
        #expect(pages(comma) == [["Chúa là ánh sáng,\nChúa là sức mạnh của con"]])
        #expect(comma.stats.longLinesBroken == 1)

        let spaces = LyricsComposer.compose("[Câu 1]\nmột hai ba bốn năm sáu bảy tám chín mười mười một")
        let pieces = pages(spaces)[0][0].components(separatedBy: "\n")
        #expect(pieces.count == 2)
        #expect(pieces.allSatisfy { $0.count <= 36 })
        #expect(pieces.joined(separator: " ") == "một hai ba bốn năm sáu bảy tám chín mười mười một")

        let word = String(repeating: "a", count: 50)
        let long = LyricsComposer.compose("[Câu 1]\n\(word)")
        #expect(pages(long) == [[word]])
        #expect(codes(long.issues).contains(.pageOverBudget))

        let off = LyricsComposer.compose(
            "[Câu 1]\nChúa là ánh sáng, Chúa là sức mạnh của con",
            options: LyricsComposeOptions(maxCharactersPerLine: 0))
        #expect(pages(off) == [["Chúa là ánh sáng, Chúa là sức mạnh của con"]])
    }

    @Test("Hơn một phần ba số trang vượt khung: cần xem lại")
    func overBudgetReview() {
        let word = String(repeating: "x", count: 60)
        let draft = LyricsComposer.compose("[Câu 1]\n\(word)\n\n[Câu 2]\nNgắn")
        #expect(draft.confidence == .needsReview)
    }

    @Test("Tuỳ chọn kẹp về khoảng hợp lệ")
    func validatedOptions() {
        let low = LyricsComposeOptions(maxLinesPerSlide: 0, maxCharactersPerLine: -5).validated
        #expect(low.maxLinesPerSlide == 1)
        #expect(low.maxCharactersPerLine == 0)
        let high = LyricsComposeOptions(maxLinesPerSlide: 99, maxCharactersPerLine: 9_999).validated
        #expect(high.maxLinesPerSlide == 12)
        #expect(high.maxCharactersPerLine == 200)
        #expect(LyricsComposeOptions(maxCharactersPerLine: 3).validated.maxCharactersPerLine == 12)
        let draft = LyricsComposer.compose("[Câu 1]\n" + lines(5), options: LyricsComposeOptions(maxLinesPerSlide: -3))
        #expect(pages(draft)[0].count == 5)
    }
}

@Suite("Trợ lý soạn: lời song ngữ")
struct LyricsBilingualTests {
    @Test("Theo đoạn, cùng số dòng: lời dịch đi cùng trang")
    func sameCount() {
        let draft = LyricsComposer.compose("[Câu 1]\na\nb\nc\nd\n//\nA\nB\nC\nD")
        #expect(pages(draft) == [["a\nb\n//\nA\nB", "c\nd\n//\nC\nD"]])
        #expect(draft.isBilingual)
        #expect(!codes(draft.issues).contains(.translationMismatch))
    }

    @Test("Theo đoạn, khác số dòng: chia đều, ghi translationMismatch mức info")
    func differentCount() {
        let draft = LyricsComposer.compose("[Câu 1]\na\nb\nc\nd\n//\nA\nB\nC")
        #expect(pages(draft) == [["a\nb\n//\nA\nB", "c\nd\n//\nC"]])
        let issue = draft.issues.first { $0.code == .translationMismatch }
        #expect(issue?.severity == .info)
        #expect(draft.confidence == .good)
    }

    @Test("Lời dịch rỗng; hai dòng // (dòng sau bị bỏ)")
    func edgeSeparators() {
        let empty = LyricsComposer.compose("[Câu 1]\na\nb\n//")
        #expect(pages(empty) == [["a\nb"]])
        #expect(!empty.isBilingual)
        let twice = LyricsComposer.compose("[Câu 1]\na\n//\nA\n//\nB")
        #expect(pages(twice) == [["a\n//\nA\nB"]])
    }

    @Test("Mỗi trang bạn ngắt có dòng // riêng")
    func perPage() {
        let draft = LyricsComposer.compose("[Câu 1]\na\n//\nA\n\nb\n//\nB")
        #expect(pages(draft) == [["a\n//\nA", "b\n//\nB"]])
    }

    @Test("Trang gọn 2 dòng (Phuoc 20/12): Việt 36, Anh 40 ký tự; cặp dòng gốc đi cùng trang; ngắt ở dấu câu")
    func compactPairs() {
        let options = LyricsComposeOptions(maxLinesPerSlide: LyricsComposeOptions.compactLinesPerLanguage * 2)
        // Dòng Việt 41 ký tự ngắt sau dấu phẩy; dòng Anh 38 ký tự (dưới 40) giữ nguyên.
        let text = """
            [Câu 1]
            Ngài là Đấng Chăn Chiên, Ngài dẫn tôi đi
            Đến nơi đồng cỏ xanh
            //
            He is the Shepherd who leads me along
            To pastures green
            """
        let draft = LyricsComposer.compose(text, options: options)
        #expect(
            pages(draft) == [
                [
                    "Ngài là Đấng Chăn Chiên,\nNgài dẫn tôi đi\n//\nHe is the Shepherd who leads me along",
                    "Đến nơi đồng cỏ xanh\n//\nTo pastures green",
                ]
            ])
        #expect(!codes(draft.issues).contains(.translationMismatch))
        #expect(!codes(draft.issues).contains(.pageOverBudget))

        // Đơn ngữ: tối đa 2 dòng, chia đều (5 dòng thành 2, 2, 1).
        let single = LyricsComposer.compose(
            "[Câu 1]\na\nb\nc\nd\ne",
            options: LyricsComposeOptions(maxLinesPerSlide: LyricsComposeOptions.compactLinesPerLanguage))
        #expect(pages(single)[0].map { $0.components(separatedBy: "\n").count } == [2, 2, 1])
    }

    @Test("Trang gọn: dòng Anh dài ngắt theo 40 ký tự, không làm lệch cặp dòng; dấu hai chấm là chỗ ngắt")
    func compactTranslationWidth() {
        let options = LyricsComposeOptions(maxLinesPerSlide: 4)
        let text = "[Câu 1]\nChúa ơi\nCon đến\n//\nLord, I come to You with all my heart today\nHere I am"
        let draft = LyricsComposer.compose(text, options: options)
        // Dòng Anh 2 dòng thì dòng Việt thứ hai sang trang sau cùng dòng Anh của nó.
        #expect(
            pages(draft) == [
                ["Chúa ơi\n//\nLord, I come to You\nwith all my heart today", "Con đến\n//\nHere I am"]
            ])
        let colon = LyricsComposer.compose("[Câu 1]\nHãy nghe đây: Chúa phán cùng dân sự Ngài", options: options)
        #expect(pages(colon) == [["Hãy nghe đây:\nChúa phán cùng dân sự Ngài"]])
    }

    @Test("Tuỳ chọn cũ chưa có số ký tự lời Anh vẫn đọc được, theo lời chính")
    func decodesOldOptions() throws {
        let json =
            #"{"maxLinesPerSlide":4,"maxCharactersPerLine":30,"breakLongLines":true,"removeChords":true,"keepManualPageBreaks":true}"#
        let options = try JSONDecoder().decode(LyricsComposeOptions.self, from: Data(json.utf8)).validated
        #expect(options.characterLimit(translation: true) == 30)
        #expect(LyricsComposeOptions().validated.characterLimit(translation: true) == 40)
        #expect(LyricsComposeOptions(maxCharactersPerLine: 0).validated.characterLimit(translation: true) == 0)
    }

    @Test("Cả bài: ghép đoạn theo nhãn")
    func wholeSong() {
        let text = "[Câu 1]\nmột\nhai\n\n[Điệp khúc]\nba\n\n//\n\n[Điệp khúc]\nthree\n\n[Câu 1]\none\ntwo"
        let draft = LyricsComposer.compose(text)
        #expect(labels(draft) == ["Câu 1", "Điệp khúc"])
        #expect(pages(draft) == [["một\nhai\n//\none\ntwo"], ["ba\n//\nthree"]])
        #expect(draft.isBilingual)
    }

    @Test("Cả bài không nhãn, cùng số khối: ghép theo thứ tự")
    func wholeSongUnlabeled() {
        let draft = LyricsComposer.compose("một\n\nhai\n\n//\n\none\n\ntwo")
        #expect(pages(draft) == [["một\n//\none"], ["hai\n//\ntwo"]])
    }

    @Test("Cả bài lệch số đoạn: giữ lời chính, cảnh báo, cần xem lại")
    func wholeSongMismatch() {
        let draft = LyricsComposer.compose("[Câu 1]\nmột\n\n[Câu 2]\nhai\n\n//\n\n[Câu 1]\none")
        #expect(pages(draft) == [["một"], ["hai"]])
        let issue = draft.issues.first { $0.code == .translationMismatch }
        #expect(issue?.severity == .warning)
        #expect(issue?.message.contains("2 đoạn") == true)
        #expect(draft.confidence == .needsReview)
    }

    @Test("Dòng // đứng riêng trong văn bản không nhãn, số khối khác nhau: bỏ dòng //, không thành đoạn rỗng")
    func strayWholeSongSeparator() {
        let draft = LyricsComposer.compose("một\n\nhai\n\n//\n\nba")
        #expect(labels(draft) == ["Câu 1", "Câu 2", "Câu 3"])
        #expect(!draft.isBilingual)
    }
}

@Suite("Trợ lý soạn: thứ tự hát gợi ý")
struct LyricsOrderTests {
    private func section(_ kind: GroupLabelKind, _ number: Int? = nil) -> ParsedLyrics.Section {
        ParsedLyrics.Section(label: GroupLabel(kind: kind, number: number), slides: ["x"], line: 1)
    }

    @Test("Ba Câu một Điệp khúc")
    func threeVerses() {
        let lyrics = ParsedLyrics(
            sections: [section(.verse, 1), section(.chorus), section(.verse, 2), section(.verse, 3)],
            order: [0, 1, 2, 3])
        #expect(LyricsComposer.suggestOrder(for: lyrics) == [0, 1, 2, 1, 3, 1])
    }

    @Test("Có Cầu nối, Dạo, Tiền điệp khúc, Kết, Tag")
    func fullForm() {
        let lyrics = ParsedLyrics(
            sections: [
                section(.intro), section(.verse, 1), section(.prechorus), section(.chorus), section(.verse, 2),
                section(.bridge), section(.ending), section(.tag),
            ],
            order: Array(0..<8))
        #expect(LyricsComposer.suggestOrder(for: lyrics) == [0, 1, 2, 3, 4, 2, 3, 5, 3, 7, 6])
    }

    @Test("Điệp khúc đã chép lặp, có dòng Thứ tự:, chỉ một Câu: không gợi ý")
    func noSuggestion() {
        let copied = ParsedLyrics(
            sections: [section(.verse, 1), section(.chorus), section(.verse, 2)], order: [0, 1, 2, 1])
        #expect(LyricsComposer.suggestOrder(for: copied) == nil)
        let explicit = ParsedLyrics(
            sections: [section(.verse, 1), section(.chorus), section(.verse, 2)], order: [0, 2],
            hasExplicitOrder: true)
        #expect(LyricsComposer.suggestOrder(for: explicit) == nil)
        let single = ParsedLyrics(sections: [section(.verse, 1), section(.chorus)], order: [0, 1])
        #expect(LyricsComposer.suggestOrder(for: single) == nil)
    }

    @Test("Gợi ý bằng đúng thứ tự đang có: nil")
    func sameAsCurrent() {
        let lyrics = ParsedLyrics(
            sections: [section(.verse, 1), section(.chorus), section(.verse, 2)], order: [0, 1, 2])
        let suggested = LyricsComposer.suggestOrder(for: lyrics)
        #expect(suggested == [0, 1, 2, 1])
        var applied = lyrics
        applied.order = [0, 1, 2, 1]
        #expect(LyricsComposer.suggestOrder(for: applied) == nil)
    }
}
