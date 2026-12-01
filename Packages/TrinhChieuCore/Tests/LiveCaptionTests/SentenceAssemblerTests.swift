import Foundation
import Testing

@testable import LiveCaption

/// Một đoạn lời gốc cho test bộ gom câu.
func segment(
    _ text: String, _ start: TimeInterval = 0, _ end: TimeInterval? = nil, language: CaptionLanguage = .vietnamese,
    isFinal: Bool = true, confidence: Double? = nil, id: UUID = UUID()
) -> TranscriptSegment {
    TranscriptSegment(
        id: id, language: language, text: text, isFinal: isFinal, startTime: start, endTime: end ?? start + 1,
        confidence: confidence)
}

/// `count` từ đệm không phải từ nối, giới từ hay mục bảng thuật ngữ.
func filler(_ count: Int, word: String = "lời") -> String {
    Array(repeating: word, count: count).joined(separator: " ")
}

func wordCount(_ text: String) -> Int {
    TextWords.split(text).count
}

@Suite("Bộ gom câu")
struct SentenceAssemblerTests {
    // MARK: Quy tắc 1: chỉ đoạn đã chốt

    @Test("Đoạn nháp bị bỏ qua, không bao giờ thành câu")
    func draftIgnored() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment("Đây là bản nháp.", isFinal: false)).isEmpty)
        #expect(!assembler.hasOpenSentence)
        #expect(assembler.flush(at: 100).isEmpty)
    }

    @Test("Đoạn nháp xen giữa không làm hỏng câu đang gom")
    func draftBetweenFinals() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment("Vì Đức Chúa Trời", 0, 1)).isEmpty)
        #expect(assembler.add(segment("yêu thương thế", 1, 1.5, isFinal: false)).isEmpty)
        let units = assembler.add(segment("yêu thương thế gian.", 1, 2))
        #expect(units.map(\.text) == ["Vì Đức Chúa Trời yêu thương thế gian."])
    }

    @Test("Đoạn rỗng hoặc chỉ khoảng trắng bị bỏ qua")
    func emptySegmentIgnored() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment("")).isEmpty)
        #expect(assembler.add(segment("   \n ")).isEmpty)
        #expect(!assembler.hasOpenSentence)
    }

    // MARK: Quy tắc 3: dấu kết câu

    @Test("Một đoạn một câu: id của đoạn, số thứ tự 0, giữ thời điểm")
    func singleSentence() throws {
        var assembler = SentenceAssembler()
        let id = UUID()
        let units = assembler.add(segment("Chúa ban bình an cho anh chị em.", 2, 4, confidence: 0.9, id: id))
        let unit = try #require(units.first)
        #expect(units.count == 1)
        #expect(unit.id == id)
        #expect(unit.sequence == 0)
        #expect(unit.language == .vietnamese)
        #expect(unit.startTime == 2 && unit.endTime == 4)
        #expect(unit.confidence == 0.9)
        #expect(unit.segmentIDs == [id])
        #expect(!assembler.hasOpenSentence)
    }

    @Test("Dấu hỏi, chấm than và ba chấm đều kết câu", arguments: ["?", "!", "…", "..."])
    func otherTerminators(mark: String) {
        var assembler = SentenceAssembler()
        let units = assembler.add(segment("Anh chị em có tin không\(mark)"))
        #expect(units.map(\.text) == ["Anh chị em có tin không\(mark)"])
    }

    @Test("Ngoặc kép hoặc ngoặc đơn đóng sau dấu chấm vẫn kết câu", arguments: ["\"", "\u{201D}", ")", "\u{201D})"])
    func closingQuote(close: String) {
        var assembler = SentenceAssembler()
        let units = assembler.add(segment("Ngài phán: \u{201C}Hãy đến cùng Ta.\(close) Rồi Ngài đi."))
        #expect(units.map(\.text) == ["Ngài phán: \u{201C}Hãy đến cùng Ta.\(close)", "Rồi Ngài đi."])
    }

    @Test("Gom hai đoạn ngắt hơi thành một câu")
    func joinsSegments() throws {
        var assembler = SentenceAssembler()
        let first = UUID()
        let second = UUID()
        #expect(assembler.add(segment("Vì Đức Chúa Trời yêu thương thế gian", 0, 2, id: first)).isEmpty)
        let units = assembler.add(segment("đến nỗi đã ban Con một của Ngài.", 2.3, 4, id: second))
        let unit = try #require(units.first)
        #expect(unit.text == "Vì Đức Chúa Trời yêu thương thế gian đến nỗi đã ban Con một của Ngài.")
        #expect(unit.id == first)
        #expect(unit.segmentIDs == [first, second])
        #expect(unit.startTime == 0 && unit.endTime == 4)
    }

    @Test("Một đoạn nhiều câu tách thành nhiều câu, id không trùng, số thứ tự tăng dần")
    func splitsSegment() {
        var assembler = SentenceAssembler()
        let id = UUID()
        let units = assembler.add(segment("Chúa yêu bạn. Ngài chết thay bạn! Bạn có tin không?", 0, 6, id: id))
        #expect(units.map(\.text) == ["Chúa yêu bạn.", "Ngài chết thay bạn!", "Bạn có tin không?"])
        #expect(units.map(\.sequence) == [0, 1, 2])
        #expect(units[0].id == id)
        #expect(Set(units.map(\.id)).count == 3)
        #expect(units.allSatisfy { $0.segmentIDs == [id] })
    }

    @Test("Id của câu bắt đầu giữa đoạn là tất định")
    func derivedIDIsDeterministic() {
        let id = UUID()
        var first = SentenceAssembler()
        var second = SentenceAssembler()
        let a = first.add(segment("Một. Hai.", id: id))
        let b = second.add(segment("Một. Hai.", id: id))
        #expect(a.map(\.id) == b.map(\.id))
        #expect(a[1].id != id)
    }

    @Test("Thời điểm của câu tách giữa đoạn chia theo số từ")
    func splitTimesInterpolated() {
        var assembler = SentenceAssembler()
        let units = assembler.add(segment("Một hai ba. Bốn năm sáu.", 10, 16))
        #expect(units[0].startTime == 10 && units[0].endTime == 13)
        #expect(units[1].startTime == 13 && units[1].endTime == 16)
    }

    @Test("Không tách ở dấu chấm của số", arguments: ["Giăng 3.16 dạy", "Có 1.000 người", "Năm 2.026,5 đồng"])
    func numberDots(text: String) {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment(text + " điều đó.")).map(\.text) == [text + " điều đó."])
    }

    @Test("Số có dấu chấm đứng trước một số không kết câu")
    func numberBeforeNumber() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment("Chúng ta đọc đoạn 3. 16 hôm nay.")).count == 1)
    }

    @Test("Số ở cuối câu vẫn kết câu")
    func numberEndsSentence() {
        var assembler = SentenceAssembler()
        let units = assembler.add(segment("Hội Thánh có 120. Xin cảm ơn."))
        #expect(units.map(\.text) == ["Hội Thánh có 120.", "Xin cảm ơn."])
    }

    @Test("Chữ viết tắt không kết câu", arguments: SentenceAssembler.abbreviations.sorted())
    func abbreviation(word: String) {
        var assembler = SentenceAssembler()
        let text = "Today \(word) Smith will preach."
        #expect(assembler.add(segment(text, language: .english)).map(\.text) == [text])
    }

    @Test("Chữ viết tắt trong ngoặc mở vẫn được nhận")
    func abbreviationAfterParenthesis() {
        var assembler = SentenceAssembler()
        let text = "The speaker (Dr. Smith) is here."
        #expect(assembler.add(segment(text, language: .english)).map(\.text) == [text])
    }

    @Test("Chữ giống viết tắt nhưng ngoài danh sách thì kết câu")
    func notAnAbbreviation() {
        var assembler = SentenceAssembler()
        let units = assembler.add(segment("We love the Lord. He loves us.", language: .english))
        #expect(units.count == 2)
    }

    // MARK: Quy tắc 3: địa chỉ Kinh Thánh

    @Test("Không tách giữa một địa chỉ Kinh Thánh có dấu chấm sau số chương")
    func referenceWithDot() {
        var assembler = SentenceAssembler()
        let text = "Mời Hội Thánh mở Giăng đoạn 3. Câu 16 chép rằng Đức Chúa Trời yêu thương thế gian."
        #expect(assembler.add(segment(text)).map(\.text) == [text])
    }

    @Test("Địa chỉ tiếng Anh có dấu chấm sau số chương không bị tách")
    func englishReferenceWithDot() {
        var assembler = SentenceAssembler()
        let text = "Turn with me to John chapter 3. Verse 16 says this."
        #expect(assembler.add(segment(text, language: .english)).map(\.text) == [text])
    }

    @Test("Địa chỉ chỉ có chương ở cuối đoạn: chờ đoạn sau, đoạn sau là câu thì gom chung")
    func chapterAtSegmentEndJoinsVerse() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment("Xin mở Giăng đoạn 3.", 0, 2)).isEmpty)
        let units = assembler.add(segment("Câu 16 chép rằng Chúa yêu thế gian.", 2, 4))
        #expect(units.map(\.text) == ["Xin mở Giăng đoạn 3. Câu 16 chép rằng Chúa yêu thế gian."])
    }

    @Test("Địa chỉ chỉ có chương ở cuối đoạn, đoạn sau là câu mới: tách đúng chỗ")
    func chapterAtSegmentEndThenNewSentence() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment("Hãy mở Thi Thiên 23.", 0, 2)).isEmpty)
        let units = assembler.add(segment("Chúa là Đấng chăn giữ tôi.", 2, 4))
        #expect(units.map(\.text) == ["Hãy mở Thi Thiên 23.", "Chúa là Đấng chăn giữ tôi."])
    }

    @Test("Địa chỉ chỉ có chương ở cuối đoạn rồi lặng: flush đóng câu")
    func chapterAtSegmentEndThenSilence() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment("Hãy mở Thi Thiên 23.", 0, 2)).isEmpty)
        #expect(assembler.flush(at: 3.5).map(\.text) == ["Hãy mở Thi Thiên 23."])
    }

    @Test("Địa chỉ đủ chương và câu ở cuối đoạn: kết câu ngay")
    func fullReferenceAtEnd() {
        var assembler = SentenceAssembler()
        let text = "Chúng ta cùng đọc Giăng 3:16."
        #expect(assembler.add(segment(text)).map(\.text) == [text])
    }

    // MARK: Quy tắc 2: đổi ngôn ngữ

    @Test("Đổi ngôn ngữ đóng câu đang mở")
    func languageSwitchCloses() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment("Xin chào Hội Thánh", 0, 1)).isEmpty)
        let units = assembler.add(segment("Good morning church.", 1, 2, language: .english))
        #expect(units.map(\.text) == ["Xin chào Hội Thánh", "Good morning church."])
        #expect(units.map(\.language) == [.vietnamese, .english])
        #expect(units.map(\.sequence) == [0, 1])
    }

    @Test("Đổi ngôn ngữ giữa câu không có dấu: câu mới mở bằng ngôn ngữ mới")
    func languageSwitchMidSentence() {
        var assembler = SentenceAssembler()
        _ = assembler.add(segment("Bây giờ chúng ta", 0, 1))
        #expect(assembler.add(segment("let us pray", 1, 2, language: .english)).map(\.text) == ["Bây giờ chúng ta"])
        let rest = assembler.flush(at: 10)
        #expect(rest.map(\.text) == ["let us pray"])
        #expect(rest.first?.language == .english)
    }

    // MARK: Quy tắc 4: dấu phẩy khi đủ dài

    @Test("Đủ softWords từ và đoạn dừng ở dấu phẩy: đóng", arguments: [",", ";", ":"])
    func softBreak(mark: String) {
        var assembler = SentenceAssembler()
        let text = filler(12) + mark
        #expect(assembler.add(segment(text)).map(\.text) == [text])
    }

    @Test("Chưa đủ softWords từ: dấu phẩy không đóng")
    func softBreakTooShort() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment(filler(11) + ",")).isEmpty)
        #expect(assembler.hasOpenSentence)
    }

    @Test("Đủ từ khi cộng dồn nhiều đoạn")
    func softBreakAcrossSegments() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment(filler(8), 0, 1)).isEmpty)
        #expect(assembler.add(segment(filler(4) + ",", 1, 2)).map(wordCountOfUnit) == [12])
    }

    @Test("Dấu phẩy giữa đoạn không đóng câu")
    func softBreakMidSegment() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment(filler(13) + ", " + filler(3))).isEmpty)
    }

    func wordCountOfUnit(_ unit: SourceUnit) -> Int { wordCount(unit.text) }

    // MARK: Quy tắc 5: câu quá dài

    @Test("Đạt maxWords: cắt trước từ nối gần nhất phía trước")
    func cutAtConnective() {
        var assembler = SentenceAssembler()
        let text = filler(20) + " và " + filler(9)
        let units = assembler.add(segment(text))
        #expect(units.map(wordCountOfUnit) == [20])
        #expect(assembler.flush(at: 100).map(\.text) == ["và " + filler(9)])
    }

    @Test("Đạt maxWords: chỗ sau dấu phẩy được ưu tiên như ranh giới cụm")
    func cutAfterComma() {
        var assembler = SentenceAssembler()
        let text = filler(23) + ", " + filler(7)
        #expect(assembler.add(segment(text)).map(wordCountOfUnit) == [23])
    }

    @Test("Ranh giới cụm quá gần đầu câu thì không dùng: cắt đúng maxWords")
    func cutIgnoresEarlyBoundary() {
        var assembler = SentenceAssembler()
        let text = filler(3) + " và " + filler(30)
        #expect(assembler.add(segment(text)).map(wordCountOfUnit) == [28])
    }

    @Test("Không có ranh giới cụm: cắt đúng maxWords")
    func cutAtLimit() {
        var assembler = SentenceAssembler()
        #expect(assembler.add(segment(filler(30))).map(wordCountOfUnit) == [28])
        #expect(assembler.flush(at: 100).map(wordCountOfUnit) == [2])
    }

    @Test("Không cắt giữa một mục bảng thuật ngữ")
    func cutKeepsGlossaryEntry() {
        var assembler = SentenceAssembler()
        let text = filler(26) + " Đức Chúa Jêsus Christ " + filler(4)
        let units = assembler.add(segment(text))
        #expect(units.map(wordCountOfUnit) == [26])
        #expect(assembler.flush(at: 100).first?.text.hasPrefix("Đức Chúa Jêsus Christ") == true)
    }

    @Test("Câu dài có dấu chấm sau maxWords: cắt trước, phần còn lại đóng ở dấu chấm")
    func longSentenceWithPeriod() {
        var assembler = SentenceAssembler()
        let text = filler(35) + "."
        let units = assembler.add(segment(text))
        #expect(units.map(wordCountOfUnit) == [28, 7])
        #expect(!assembler.hasOpenSentence)
    }

    @Test("Phần còn lại sau khi cắt nối tiếp với đoạn sau")
    func remainderContinues() {
        var assembler = SentenceAssembler()
        _ = assembler.add(segment(filler(30), 0, 3))
        let units = assembler.add(segment("hết câu.", 3, 4))
        #expect(units.map(\.text) == [filler(2) + " hết câu."])
    }

    @Test("Giới hạn tuỳ chỉnh được dùng")
    func customLimits() {
        var assembler = SentenceAssembler(limits: .init(maxWords: 10, softWords: 4))
        #expect(assembler.add(segment(filler(12))).map(wordCountOfUnit) == [10])
        #expect(assembler.add(segment(filler(2) + ",")).map(wordCountOfUnit) == [4])
    }

    // MARK: Quy tắc 6: flush

    @Test("Lặng quá maxGap: đóng; chưa quá: giữ")
    func flushGap() {
        var assembler = SentenceAssembler()
        _ = assembler.add(segment("Chúng ta hãy cùng nhau", 0, 2))
        #expect(assembler.flush(at: 3).isEmpty)
        #expect(assembler.flush(at: 3.5).map(\.text) == ["Chúng ta hãy cùng nhau"])
        #expect(!assembler.hasOpenSentence)
    }

    @Test("Mở quá maxAge: đóng dù không lặng")
    func flushAge() {
        var assembler = SentenceAssembler()
        _ = assembler.add(segment("Chúng ta", 0, 1))
        _ = assembler.add(segment("hãy cùng", 1, 2))
        _ = assembler.add(segment("nhau cầu", 2, 3.5))
        #expect(assembler.flush(at: 4).isEmpty)
        _ = assembler.add(segment("nguyện", 3.9, 4.1))
        #expect(assembler.flush(at: 4.2).map(\.text) == ["Chúng ta hãy cùng nhau cầu nguyện"])
    }

    @Test("Flush khi không có câu đang mở: không trả gì")
    func flushEmpty() {
        var assembler = SentenceAssembler()
        #expect(assembler.flush(at: 1000).isEmpty)
    }

    // MARK: Độ tin cậy, đặt lại, mã hoá

    @Test("Độ tin cậy là thấp nhất của các đoạn, bỏ qua đoạn không có")
    func confidenceMinimum() {
        var assembler = SentenceAssembler()
        _ = assembler.add(segment("Một", 0, 1, confidence: 0.8))
        _ = assembler.add(segment("hai", 1, 2))
        let units = assembler.add(segment("ba.", 2, 3, confidence: 0.6))
        #expect(units.first?.confidence == 0.6)

        _ = assembler.add(segment("Không có", 3, 4))
        #expect(assembler.add(segment("độ tin cậy.", 4, 5)).first?.confidence == nil)
    }

    @Test("Đặt lại bỏ câu đang mở, số thứ tự vẫn tăng tiếp")
    func resetKeepsSequence() {
        var assembler = SentenceAssembler()
        _ = assembler.add(segment("Câu một."))
        _ = assembler.add(segment("đang dở"))
        assembler.reset()
        #expect(!assembler.hasOpenSentence)
        let units = assembler.add(segment("Câu hai."))
        #expect(units.map(\.text) == ["Câu hai."])
        #expect(units.first?.sequence == 1)
    }

    @Test("Giới hạn mặc định đúng đặc tả và mã hoá JSON hai chiều")
    func limitsCoding() throws {
        let limits = SentenceAssembler.Limits()
        #expect(limits.maxWords == 28 && limits.softWords == 12 && limits.maxGap == 1.2 && limits.maxAge == 4)
        let data = try JSONEncoder().encode(limits)
        #expect(try JSONDecoder().decode(SentenceAssembler.Limits.self, from: data) == limits)
    }

    // MARK: Tính chất

    static let vocabulary = [
        "Chúa", "yêu", "thương", "và", "của", "lời", "Hội", "Thánh", "Đức", "Chúa", "Jêsus", "Christ", "ân", "điển",
        "3.16", "1.000", "Dr.", "Mr.", "St.", "v.", "Giăng", "đoạn", "3.", "câu", "16", "Thi", "Thiên", "23",
        "the", "Lord", "is", "good", "John", "chapter", "verse",
    ]
    static let endings = ["", "", "", "", ",", ".", "?", "!", "…", ";", ":", ".\u{201D}"]

    @Test("500 chuỗi ngẫu nhiên: không mất, không lặp từ; số thứ tự liên tục; không câu nào quá maxWords")
    func randomSequencesPreserveWords() {
        var generator = SeededGenerator(state: 0x7A3A)
        for _ in 0..<500 {
            var assembler = SentenceAssembler()
            var input: [String] = []
            var output: [SourceUnit] = []
            var time: TimeInterval = 0
            for _ in 0..<Int.random(in: 1...25, using: &generator) {
                let count = Int.random(in: 0...18, using: &generator)
                let words = (0..<count).map { _ in
                    Self.vocabulary.randomElement(using: &generator)!
                        + Self.endings.randomElement(using: &generator)!
                }
                let text = words.joined(separator: " ")
                let isFinal = Int.random(in: 0..<6, using: &generator) > 0
                let language: CaptionLanguage = Int.random(in: 0..<8, using: &generator) == 0 ? .english : .vietnamese
                let duration = Double.random(in: 0.2...3, using: &generator)
                if isFinal { input += TextWords.split(text).map(\.text) }
                output += assembler.add(
                    segment(text, time, time + duration, language: language, isFinal: isFinal))
                time += duration + Double.random(in: 0...2, using: &generator)
                if Int.random(in: 0..<3, using: &generator) == 0 {
                    output += assembler.flush(at: time)
                }
            }
            output += assembler.flush(at: time + 100)
            #expect(!assembler.hasOpenSentence)
            #expect(output.flatMap { TextWords.split($0.text).map(\.text) } == input)
            #expect(output.map(\.sequence) == Array(0..<output.count))
            #expect(Set(output.map(\.id)).count == output.count)
            #expect(output.allSatisfy { (1...28).contains(wordCount($0.text)) })
            #expect(output.allSatisfy { $0.startTime <= $0.endTime && !$0.segmentIDs.isEmpty })
        }
    }
}
