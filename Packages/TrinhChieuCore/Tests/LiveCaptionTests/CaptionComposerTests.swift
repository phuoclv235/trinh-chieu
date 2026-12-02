import Foundation
import Testing

@testable import LiveCaption

/// Đồng hồ giả: mọi thời điểm tính bằng giây từ một mốc cố định.
enum Clock {
    static let origin = Date(timeIntervalSinceReferenceDate: 800_000_000)
    static func at(_ seconds: TimeInterval) -> Date { origin.addingTimeInterval(seconds) }
}

func captionLine(_ text: String, id: UUID = UUID(), confidence: Double? = nil) -> CaptionLine {
    CaptionLine(id: id, text: text, readyAt: Clock.origin, confidence: confidence)
}

@Suite("Ghép dòng phụ đề")
struct CaptionComposerTests {
    func texts(_ frame: CaptionFrame, _ language: CaptionLanguage = .vietnamese) -> [String] {
        (frame.lines[language] ?? []).map(\.text)
    }

    // MARK: Quy tắc 1: chỉ dòng đã chốt, không đổi chữ

    @Test("Khung rỗng khi chưa có dòng")
    func emptyFrame() {
        var composer = CaptionComposer()
        #expect(composer.frame(at: Clock.at(0)).isEmpty)
    }

    @Test("Dòng thêm vào hiện ngay khi không giữ lại")
    func lineShowsImmediately() {
        var composer = CaptionComposer()
        composer.add(captionLine("Chúa ban bình an"), language: .vietnamese, at: Clock.at(0))
        #expect(texts(composer.frame(at: Clock.at(0))) == ["Chúa ban bình an"])
    }

    @Test("Hai dòng hiện theo thứ tự thêm")
    func twoLinesInOrder() {
        var composer = CaptionComposer()
        composer.add(captionLine("Một"), language: .vietnamese, at: Clock.at(0))
        composer.add(captionLine("Hai"), language: .vietnamese, at: Clock.at(0.1))
        #expect(texts(composer.frame(at: Clock.at(0.2))) == ["Một", "Hai"])
    }

    @Test("Dòng đã lên khung giữ nguyên chữ và id qua nhiều nhịp")
    func shownLineNeverChanges() {
        var composer = CaptionComposer()
        let line = captionLine("Ân điển của Chúa đủ cho chúng ta")
        composer.add(line, language: .vietnamese, at: Clock.at(0))
        let first = composer.frame(at: Clock.at(0)).lines[.vietnamese]
        composer.add(captionLine("Dòng sau"), language: .vietnamese, at: Clock.at(1))
        let second = composer.frame(at: Clock.at(1)).lines[.vietnamese]
        #expect(first?.first == second?.first)
        #expect(second?.first?.id == line.id)
    }

    // MARK: Quy tắc 2: tách dòng dài

    @Test("Dòng dài được tách, mọi phần trong ngân sách")
    func longLineIsSplit() throws {
        var composer = CaptionComposer()
        let text = "Vì Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài cho chúng ta"
        let line = captionLine(text)
        composer.add(line, language: .vietnamese, at: Clock.at(0))
        let shown = try #require(composer.frame(at: Clock.at(0)).lines[.vietnamese])
        #expect(shown.count == 2)
        #expect(shown.allSatisfy { $0.text.count <= 42 })
        #expect(shown.map(\.text).joined(separator: " ") == text)
    }

    @Test("Phần đầu giữ id gốc, phần sau có id khác, suy ra tất định")
    func splitPartIDs() throws {
        var composer = CaptionComposer()
        let id = UUID()
        composer.add(
            captionLine("Hãy để ý rằng tình yêu của Đức Chúa Trời đến trước, trước khi chúng ta yêu Ngài.", id: id),
            language: .vietnamese, at: Clock.at(0))
        let shown = try #require(composer.frame(at: Clock.at(0)).lines[.vietnamese])
        #expect(shown.map(\.id) == [id, CaptionComposer.partID(id, index: 1)])
        #expect(shown[1].id != id)
    }

    @Test("partID: phần 0 là chính nó, các phần khác nhau đôi một, gọi lại cho cùng kết quả")
    func partIDIsDeterministic() {
        let id = UUID()
        #expect(CaptionComposer.partID(id, index: 0) == id)
        let parts = (1...5).map { CaptionComposer.partID(id, index: $0) }
        #expect(Set(parts).count == 5)
        #expect(!parts.contains(id))
        #expect(parts == (1...5).map { CaptionComposer.partID(id, index: $0) })
    }

    // MARK: Quy tắc 3: cuộn, thời gian hiện tối thiểu

    @Test("Dòng thứ ba chờ tới khi dòng cũ nhất hiện đủ 1,5 giây")
    func thirdLineWaitsForMinimumDuration() {
        var composer = CaptionComposer()
        composer.add(captionLine("Một"), language: .vietnamese, at: Clock.at(0))
        composer.add(captionLine("Hai"), language: .vietnamese, at: Clock.at(0))
        _ = composer.frame(at: Clock.at(0))
        composer.add(captionLine("Ba"), language: .vietnamese, at: Clock.at(0.5))
        #expect(texts(composer.frame(at: Clock.at(0.5))) == ["Một", "Hai"])
        #expect(texts(composer.frame(at: Clock.at(1.4))) == ["Một", "Hai"])
        #expect(texts(composer.frame(at: Clock.at(1.5))) == ["Hai", "Ba"])
    }

    @Test("Không bao giờ quá maxLines dòng")
    func neverMoreThanMaxLines() {
        var composer = CaptionComposer()
        for index in 0..<6 {
            composer.add(captionLine("Dòng \(index)"), language: .vietnamese, at: Clock.at(Double(index) * 0.2))
            #expect(texts(composer.frame(at: Clock.at(Double(index) * 0.2))).count <= 2)
        }
    }

    @Test("maxLines 1: dòng mới thay dòng cũ sau thời gian tối thiểu")
    func singleLineLayout() {
        var composer = CaptionComposer(layout: CaptionLayout(maxLines: 1))
        composer.add(captionLine("Một"), language: .vietnamese, at: Clock.at(0))
        composer.add(captionLine("Hai"), language: .vietnamese, at: Clock.at(0))
        #expect(texts(composer.frame(at: Clock.at(0))) == ["Một"])
        #expect(texts(composer.frame(at: Clock.at(1.5))) == ["Hai"])
    }

    @Test("Thời gian hiện tối thiểu tuỳ chỉnh")
    func customMinimumDuration() {
        var composer = CaptionComposer(layout: CaptionLayout(maxLines: 1, minimumLineDuration: 3))
        composer.add(captionLine("Một"), language: .vietnamese, at: Clock.at(0))
        composer.add(captionLine("Hai"), language: .vietnamese, at: Clock.at(0))
        #expect(texts(composer.frame(at: Clock.at(0))) == ["Một"])
        #expect(texts(composer.frame(at: Clock.at(2.9))) == ["Một"])
        #expect(texts(composer.frame(at: Clock.at(3))) == ["Hai"])
    }

    // MARK: Quy tắc 4: đuổi kịp khi hàng đợi dài

    @Test("Hàng đợi quá 3 dòng: thời gian tối thiểu còn 0,8 giây")
    func backlogSpeedsUp() {
        var composer = CaptionComposer()
        for index in 1...6 { composer.add(captionLine("L\(index)"), language: .vietnamese, at: Clock.at(0)) }
        #expect(texts(composer.frame(at: Clock.at(0))) == ["L1", "L2"])
        #expect(texts(composer.frame(at: Clock.at(0.8))) == ["L3", "L4"])
        #expect(texts(composer.frame(at: Clock.at(1.6))) == ["L5", "L6"])
    }

    @Test("Hàng đợi đúng 3 dòng: vẫn giữ 1,5 giây")
    func backlogOfThreeKeepsNormalPace() {
        var composer = CaptionComposer()
        composer.add(captionLine("L1"), language: .vietnamese, at: Clock.at(0))
        composer.add(captionLine("L2"), language: .vietnamese, at: Clock.at(0))
        _ = composer.frame(at: Clock.at(0))
        for index in 3...5 { composer.add(captionLine("L\(index)"), language: .vietnamese, at: Clock.at(0.1)) }
        #expect(texts(composer.frame(at: Clock.at(0.8))) == ["L1", "L2"])
        #expect(texts(composer.frame(at: Clock.at(1.5))) == ["L3", "L4"])
    }

    @Test("Đuổi kịp xong (hàng đợi về 1): trở lại 1,5 giây")
    func catchUpEndsWhenQueueDrains() {
        var composer = CaptionComposer()
        for index in 1...6 { composer.add(captionLine("L\(index)"), language: .vietnamese, at: Clock.at(0)) }
        _ = composer.frame(at: Clock.at(0))
        _ = composer.frame(at: Clock.at(0.8))
        #expect(texts(composer.frame(at: Clock.at(1.6))) == ["L5", "L6"])
        _ = composer.frame(at: Clock.at(1.7))
        composer.add(captionLine("L7"), language: .vietnamese, at: Clock.at(1.7))
        #expect(texts(composer.frame(at: Clock.at(2.4))) == ["L5", "L6"])
        #expect(texts(composer.frame(at: Clock.at(3.1))) == ["L6", "L7"])
    }

    @Test("Thời gian tối thiểu ngắn hơn 0,8 giây thì giữ nguyên khi đuổi kịp")
    func catchUpNeverSlowsDown() {
        var composer = CaptionComposer(layout: CaptionLayout(minimumLineDuration: 0.5))
        for index in 1...6 { composer.add(captionLine("L\(index)"), language: .vietnamese, at: Clock.at(0)) }
        _ = composer.frame(at: Clock.at(0))
        #expect(texts(composer.frame(at: Clock.at(0.5))) == ["L3", "L4"])
    }

    // MARK: Quy tắc 5: xoá khi lặng

    @Test("Sau 6 giây không có dòng mới: khung rỗng")
    func clearsAfterSilence() {
        var composer = CaptionComposer()
        composer.add(captionLine("A-men"), language: .vietnamese, at: Clock.at(0))
        _ = composer.frame(at: Clock.at(0))
        #expect(texts(composer.frame(at: Clock.at(5.9))) == ["A-men"])
        #expect(composer.frame(at: Clock.at(6)).isEmpty)
    }

    @Test("Dòng mới lên khung thì tính lại thời gian lặng")
    func newLineRestartsSilence() {
        var composer = CaptionComposer()
        composer.add(captionLine("Một"), language: .vietnamese, at: Clock.at(0))
        _ = composer.frame(at: Clock.at(0))
        composer.add(captionLine("Hai"), language: .vietnamese, at: Clock.at(4))
        _ = composer.frame(at: Clock.at(4))
        #expect(texts(composer.frame(at: Clock.at(8))) == ["Một", "Hai"])
        #expect(composer.frame(at: Clock.at(10)).isEmpty)
    }

    @Test("Sau khi khung rỗng, dòng mới vẫn hiện bình thường")
    func showsAgainAfterSilence() {
        var composer = CaptionComposer()
        composer.add(captionLine("Một"), language: .vietnamese, at: Clock.at(0))
        _ = composer.frame(at: Clock.at(0))
        _ = composer.frame(at: Clock.at(7))
        composer.add(captionLine("Hai"), language: .vietnamese, at: Clock.at(8))
        #expect(texts(composer.frame(at: Clock.at(8))) == ["Hai"])
    }

    @Test("clear() làm rỗng khung ngay")
    func clearEmptiesFrame() {
        var composer = CaptionComposer()
        composer.add(captionLine("Một"), language: .vietnamese, at: Clock.at(0))
        _ = composer.frame(at: Clock.at(0))
        composer.clear()
        #expect(composer.frame(at: Clock.at(0.1)).isEmpty)
    }

    // MARK: Giữ dòng lại và chặn

    @Test("Giữ dòng lại 2 giây: chưa lên khung, có trong pending")
    func holdBeforeShow() {
        var composer = CaptionComposer(layout: CaptionLayout(holdBeforeShow: 2))
        composer.add(captionLine("Chờ duyệt"), language: .vietnamese, at: Clock.at(0))
        #expect(composer.frame(at: Clock.at(1)).isEmpty)
        #expect(composer.pending(at: Clock.at(1))[.vietnamese]?.map(\.text) == ["Chờ duyệt"])
        #expect(texts(composer.frame(at: Clock.at(2))) == ["Chờ duyệt"])
        #expect(composer.pending(at: Clock.at(2)).isEmpty)
    }

    @Test("Thời gian giữ lại kẹp trong 0...5 giây", arguments: [(-1.0, 0.0), (0, 0), (3, 3), (5, 5), (9, 5)])
    func holdIsClamped(_ item: (TimeInterval, TimeInterval)) {
        #expect(CaptionLayout(holdBeforeShow: item.0).holdBeforeShow == item.1)
    }

    @Test("Chặn dòng đang bị giữ: không bao giờ lên khung")
    func blockHeldLine() {
        var composer = CaptionComposer(layout: CaptionLayout(holdBeforeShow: 2))
        let line = captionLine("Câu nhận dạng sai")
        composer.add(line, language: .vietnamese, at: Clock.at(0))
        composer.block(lineID: line.id)
        #expect(composer.pending(at: Clock.at(1)).isEmpty)
        #expect(composer.frame(at: Clock.at(3)).isEmpty)
    }

    @Test("Chặn dòng đang hiện: rời khung ngay")
    func blockShownLine() {
        var composer = CaptionComposer()
        let bad = captionLine("Dòng sai")
        composer.add(captionLine("Dòng đúng"), language: .vietnamese, at: Clock.at(0))
        composer.add(bad, language: .vietnamese, at: Clock.at(0))
        _ = composer.frame(at: Clock.at(0))
        composer.block(lineID: bad.id)
        #expect(texts(composer.frame(at: Clock.at(0.1))) == ["Dòng đúng"])
    }

    @Test("Chặn theo id gốc bỏ mọi phần đã tách")
    func blockRemovesAllParts() {
        var composer = CaptionComposer()
        let line = captionLine("Tin Lành không phải là một triết lý của loài người mà là quyền phép của Đức Chúa Trời")
        composer.add(line, language: .vietnamese, at: Clock.at(0))
        #expect(texts(composer.frame(at: Clock.at(0))).count > 1)
        composer.block(lineID: line.id)
        #expect(composer.frame(at: Clock.at(0.1)).isEmpty)
    }

    @Test("Dòng đã chặn thêm lại sau đó vẫn bị bỏ")
    func blockedLineStaysBlocked() {
        var composer = CaptionComposer()
        let line = captionLine("Dòng sai")
        composer.block(lineID: line.id)
        composer.add(line, language: .vietnamese, at: Clock.at(0))
        #expect(composer.frame(at: Clock.at(0)).isEmpty)
    }

    // MARK: Quy tắc 6: độ tin cậy

    @Test("Độ tin cậy dưới ngưỡng: không vào khung, có trong pending")
    func lowConfidenceGoesToPending() {
        var composer = CaptionComposer()
        composer.add(captionLine("nghe không rõ", confidence: 0.3), language: .vietnamese, at: Clock.at(0))
        #expect(composer.frame(at: Clock.at(0)).isEmpty)
        #expect(composer.pending(at: Clock.at(0))[.vietnamese]?.map(\.text) == ["nghe không rõ"])
    }

    @Test("Ranh giới ngưỡng tin cậy", arguments: [(0.49, false), (0.5, true), (0.9, true)])
    func confidenceThreshold(_ item: (Double, Bool)) {
        var composer = CaptionComposer()
        composer.add(captionLine("Thử", confidence: item.0), language: .vietnamese, at: Clock.at(0))
        #expect(composer.frame(at: Clock.at(0)).isEmpty == !item.1)
    }

    @Test("Không có độ tin cậy thì coi là đủ tin")
    func missingConfidenceShows() {
        let layout = CaptionLayout(minimumConfidence: 0.99)
        #expect(!layout.isBelowConfidence(captionLine("Thử")))
        #expect(layout.isBelowConfidence(captionLine("Thử", confidence: 0.9)))
    }

    @Test("Dòng tin cậy thấp rời pending sau clearAfterSilence")
    func lowConfidenceExpires() {
        var composer = CaptionComposer()
        composer.add(captionLine("mờ", confidence: 0.2), language: .vietnamese, at: Clock.at(0))
        #expect(composer.pending(at: Clock.at(5.9))[.vietnamese] != nil)
        #expect(composer.pending(at: Clock.at(6)).isEmpty)
        _ = composer.frame(at: Clock.at(6))
        #expect(composer.pending(at: Clock.at(6)).isEmpty)
    }

    // MARK: Quy tắc 7: mỗi ngôn ngữ một hàng đợi

    @Test("Hai ngôn ngữ không chung hàng đợi")
    func languagesAreIndependent() {
        var composer = CaptionComposer()
        for index in 1...3 { composer.add(captionLine("VI \(index)"), language: .vietnamese, at: Clock.at(0)) }
        composer.add(captionLine("EN 1"), language: .english, at: Clock.at(0))
        let frame = composer.frame(at: Clock.at(0))
        #expect(texts(frame) == ["VI 1", "VI 2"])
        #expect(texts(frame, .english) == ["EN 1"])
    }

    @Test("Mỗi ngôn ngữ tự xoá khi lặng")
    func silencePerLanguage() {
        var composer = CaptionComposer()
        composer.add(captionLine("Xin chào"), language: .vietnamese, at: Clock.at(0))
        _ = composer.frame(at: Clock.at(0))
        composer.add(captionLine("Welcome"), language: .english, at: Clock.at(4))
        _ = composer.frame(at: Clock.at(4))
        let frame = composer.frame(at: Clock.at(6.5))
        #expect(frame.lines[.vietnamese] == nil)
        #expect(texts(frame, .english) == ["Welcome"])
    }

    @Test("Đuổi kịp của tiếng này không làm nhanh tiếng kia")
    func catchUpPerLanguage() {
        var composer = CaptionComposer()
        for index in 1...6 { composer.add(captionLine("VI \(index)"), language: .vietnamese, at: Clock.at(0)) }
        for index in 1...3 { composer.add(captionLine("EN \(index)"), language: .english, at: Clock.at(0)) }
        _ = composer.frame(at: Clock.at(0))
        let frame = composer.frame(at: Clock.at(0.8))
        #expect(texts(frame) == ["VI 3", "VI 4"])
        #expect(texts(frame, .english) == ["EN 1", "EN 2"])
    }
}

// MARK: - Tính chất "đã lên thì không sửa"

/// Sinh số giả ngẫu nhiên có hạt giống, để test lặp lại được.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Test("1.000 chuỗi sự kiện ngẫu nhiên: một id lên khung luôn mang cùng một chữ")
func shownLinesAreImmutable() {
    let vocabulary = [
        "Đức Chúa Trời", "yêu", "thương", "thế gian,", "Hội Thánh", "cầu nguyện", "và", "Giê-ru-sa-lem", "ân điển",
        "Lord", "grace", "the", "church.", "Đức Chúa Jêsus Christ", "để", "chúng ta", "sống", "đời đời",
    ]
    var random = SeededGenerator(state: 2026)
    for _ in 0..<1000 {
        let layout = CaptionLayout(
            maxLines: Int.random(in: 1...3, using: &random),
            holdBeforeShow: Double(Int.random(in: 0...2, using: &random)))
        var composer = CaptionComposer(layout: layout)
        var seen: [UUID: String] = [:]
        var added: [UUID] = []
        var now = 0.0
        var consistent = true
        var withinLimit = true
        for _ in 0..<30 {
            switch Int.random(in: 0..<10, using: &random) {
            case 0..<5:
                let count = Int.random(in: 1...16, using: &random)
                let text = (0..<count).map { _ in vocabulary.randomElement(using: &random) ?? "" }
                    .joined(separator: " ")
                let confidence: Double? = Bool.random(using: &random) ? Double.random(in: 0...1, using: &random) : nil
                let line = captionLine(text, confidence: confidence)
                added.append(line.id)
                let language: CaptionLanguage = Bool.random(using: &random) ? .vietnamese : .english
                composer.add(line, language: language, at: Clock.at(now))
            case 5:
                if let id = added.randomElement(using: &random) { composer.block(lineID: id) }
            default:
                now += Double.random(in: 0...3, using: &random)
            }
            for lines in composer.frame(at: Clock.at(now)).lines.values {
                withinLimit = withinLimit && lines.count <= layout.maxLines
                for line in lines {
                    if let previous = seen[line.id], previous != line.text { consistent = false }
                    seen[line.id] = line.text
                }
            }
        }
        #expect(consistent)
        #expect(withinLimit)
        if !consistent || !withinLimit { return }
    }
}

@Suite("Ghép dòng phụ đề: thay chữ tại chỗ")
struct CaptionComposerReplaceTests {
    @Test("Dòng dài một phần trên màn, một phần đang chờ: chữ mới chia một lượt, không lặp ở phần sau")
    func replaceAcrossShownAndQueue() {
        var composer = CaptionComposer(layout: CaptionLayout(maxLines: 1))
        let id = UUID()
        let old = "Vì Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài cho chúng ta"
        composer.add(captionLine(old, id: id), language: .vietnamese, at: Clock.at(0))
        let first = (composer.frame(at: Clock.at(0)).lines[.vietnamese] ?? []).map(\.text)
        #expect(first.count == 1)
        let new = "Vì Đức Chúa Trời yêu thương nhân loại, đến nỗi đã ban Con một của Ngài cho chúng ta"
        let replaced = composer.replace(lineID: id, language: .vietnamese, text: new)
        #expect(replaced)
        let shown = (composer.frame(at: Clock.at(0.1)).lines[.vietnamese] ?? []).map(\.text)
        let next = (composer.frame(at: Clock.at(1.6)).lines[.vietnamese] ?? []).map(\.text)
        #expect(shown.count == 1 && next.count == 1)
        #expect(shown != next)
        #expect((shown + next).joined(separator: " ") == new)
    }
}
