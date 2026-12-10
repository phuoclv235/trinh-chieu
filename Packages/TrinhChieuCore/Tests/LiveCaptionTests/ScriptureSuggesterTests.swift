import CoreModel
import Foundation
import Scripture
import Testing

@testable import LiveCaption

private typealias Fixture = SuggestionFixture

// MARK: - Chỉ mục dò theo lời

@Test func quoteIndexBuilds() throws {
    let index = try #require(Fixture.vietnameseIndex)
    // Câu "ngắn quá" dưới 5 từ không vào chỉ mục.
    #expect(index.verseCount == 3_011)
    #expect(!index.contains(.init(book: "Jude", chapter: 1, verse: 2)))
    #expect(index.contains(.init(book: "John", chapter: 3, verse: 16)))
    #expect(index.byteCount > 0)
    #expect(VerseQuoteIndex(verses: [Verse](), language: .vietnamese) == nil)
    let tiny = [Verse(book: "Gen", chapter: 1, verse: 1, text: "a b")]
    #expect(VerseQuoteIndex(verses: tiny, language: .vietnamese) == nil)
}

@Test func quoteIndexSkipsBrokenVerses() throws {
    let long = (0..<50_000).map { "tu\($0 % 500)" }.joined(separator: " ")
    let verses = [
        Verse(book: "", chapter: 1, verse: 1, text: Fixture.john316),
        Verse(book: "Gen", chapter: 0, verse: 1, text: Fixture.john316),
        Verse(book: "Gen", chapter: 1, verse: 0, text: Fixture.john316),
        Verse(book: "Gen", chapter: 1, verse: 1, text: Fixture.john316),
        Verse(book: "Gen", chapter: 1, verse: 1, text: Fixture.john317),
        Verse(book: "Gen", chapter: 1, verse: 2, text: long),
        Verse(book: "Xyz", chapter: 1, verse: 1, text: "!!! ... ??? --- ,,, ;;;"),
    ]
    let index = try #require(VerseQuoteIndex(verses: verses, language: .vietnamese))
    #expect(index.verseCount == 2)
    // Câu trùng địa chỉ giữ bản đầu.
    let found = index.matches(window: VerseQuoteIndex.keys(Fixture.john316, limit: 48), newCount: 18)
    #expect(found.first?.entry == .init(book: "Gen", chapter: 1, verse: 1))
}

@Test func quoteIndexRejectsTooManyVerses() {
    let verses = (0..<70_000).lazy.map { index in
        Verse(book: "Gen", chapter: index / 1_000 + 1, verse: index % 1_000 + 1, text: "mot hai ba bon nam sau")
    }
    #expect(VerseQuoteIndex(verses: verses, language: .vietnamese) == nil)
}

@Test func quoteIndexMatchesInOrder() throws {
    let index = try #require(Fixture.vietnameseIndex)
    let keys = VerseQuoteIndex.keys(Fixture.john316, limit: 48)
    let found = index.matches(window: keys, newCount: keys.count)
    let top = try #require(found.first)
    #expect(top.entry == .init(book: "John", chapter: 3, verse: 16))
    #expect(top.matchedWords == keys.count)
    #expect(top.precision == 1)
    #expect(top.coverage == 1)
    #expect(top.newWords == keys.count)
    // Cửa sổ rỗng, một từ, từ lạ.
    #expect(index.matches(window: [], newCount: 0).isEmpty)
    #expect(index.matches(window: ["nguoi"], newCount: 1).isEmpty)
    #expect(index.matches(window: ["zzz", "qqq", "www", "kkk"], newCount: 4).isEmpty)
    // Lời cũ trong cửa sổ không sinh kết quả mới.
    #expect(index.matches(window: keys, newCount: 1).isEmpty)
}

@Test func longestCommonPicksLatestTightMatch() throws {
    let common = try #require(VerseQuoteIndex.longestCommon([1, 2, 9, 1, 2, 3], [1, 2, 3]))
    #expect(common.count == 3)
    #expect(common.positions == [3, 4, 5])
    #expect(VerseQuoteIndex.longestCommon([], [1]) == nil)
    #expect(VerseQuoteIndex.longestCommon([-1, -1], [1, 2])?.count == 0)
}

// MARK: - Đọc nguyên văn

@Test func quoteWholeVerseIsSure() throws {
    var suggester = Fixture.suggester()
    let events = suggester.observe(Fixture.unit(Fixture.john316, at: 10))
    let added = try #require(events.first?.added)
    #expect(added.reference.canonical == "Giăng 3:16")
    #expect(added.kind == .quote)
    #expect(added.level == .sure)
    #expect(added.confidence > 0.8 && added.confidence <= 1)
    #expect(added.heard.count <= ScriptureSuggestion.maxHeardCharacters)
    #expect(suggester.anchor?.source == .quote)
}

@Test func quoteWithLeadInIsSure() {
    var suggester = Fixture.suggester()
    let events = suggester.observe(Fixture.unit("Kinh Thánh chép rằng " + Fixture.john316, at: 0))
    #expect(events.addedCanonicals == ["Giăng 3:16"])
    #expect(events.first?.added?.level == .sure)
}

@Test func quoteHalfVerseIsLikely() {
    var suggester = Fixture.suggester()
    let half = Fixture.john316.split(separator: " ").prefix(10).joined(separator: " ")
    let events = suggester.observe(Fixture.unit(half, at: 0))
    #expect(events.addedCanonicals == ["Giăng 3:16"])
    #expect(events.first?.added?.level == .likely)
}

@Test func quoteWithTwoWrongWords() {
    var suggester = Fixture.suggester()
    var words = Fixture.john316.split(separator: " ").prefix(12).map(String.init)
    words[4] = "nhầm"
    words[8] = "lẫn"
    let events = suggester.observe(Fixture.unit(words.joined(separator: " "), at: 0))
    #expect(events.addedCanonicals == ["Giăng 3:16"])
}

@Test func quoteAcrossThreeUnits() {
    var suggester = Fixture.suggester()
    let words = Fixture.john316.split(separator: " ").map(String.init)
    var all: [ScriptureSuggestionEvent] = []
    for (part, time) in zip(stride(from: 0, to: words.count, by: 6), [0.0, 2.0, 4.0]) {
        let piece = words[part..<min(part + 6, words.count)].joined(separator: " ")
        let unit = SourceUnit(
            id: UUID(hashing: "doc-\(part)"), sequence: part, language: .vietnamese, text: piece, startTime: time,
            endTime: time + 1.5, segmentIDs: [])
        all += suggester.observe(unit)
    }
    #expect(all.addedCanonicals == ["Giăng 3:16"])
    #expect(suggester.suggestions.map(\.reference.canonical) == ["Giăng 3:16"])
}

@Test func quoteConsecutiveVersesBecomeRange() {
    var suggester = Fixture.suggester()
    var all: [ScriptureSuggestionEvent] = []
    all += suggester.observe(Fixture.unit(Fixture.john316, at: 0))
    all += suggester.observe(Fixture.unit(Fixture.john317, at: 5))
    all += suggester.observe(Fixture.unit(Fixture.john318, at: 10))
    #expect(all.addedCanonicals == ["Giăng 3:16"])
    #expect(all.compactMap(\.updated?.reference.canonical) == ["Giăng 3:16-17", "Giăng 3:16-18"])
    #expect(suggester.suggestions.map(\.reference.canonical) == ["Giăng 3:16-18"])
}

@Test func quoteParallelGoesToAlternates() throws {
    var suggester = Fixture.suggester()
    let events = suggester.observe(Fixture.unit(Fixture.parallel, at: 0))
    let added = try #require(events.first?.added)
    #expect(added.reference.canonical == "Ma-thi-ơ 5:9")
    #expect(added.alternates.map(\.canonical) == ["Lu-ca 6:20"])
}

@Test func quoteFormulaIsIgnored() {
    var suggester = Fixture.suggester()
    #expect(suggester.observe(Fixture.unit(Fixture.formula, at: 0)).isEmpty)
}

@Test func quoteEnglish() {
    var suggester = Fixture.suggester()
    let events = suggester.observe(Fixture.unit(Fixture.english316, at: 0, .english))
    #expect(events.addedCanonicals == ["Giăng 3:16"])
}

@Test func quoteWindowBreaksAfterSilence() {
    var suggester = Fixture.suggester()
    let words = Fixture.john316.split(separator: " ").map(String.init)
    let first = words.prefix(5).joined(separator: " ")
    let second = words.dropFirst(5).prefix(4).joined(separator: " ")
    #expect(suggester.observe(Fixture.unit(first, at: 0)).isEmpty)
    // Lặng 20 giây: hai mẩu không ghép lại, mỗi mẩu quá ngắn.
    #expect(suggester.observe(Fixture.unit(second, at: 24)).isEmpty)
}

@Test func quoteNeedsIndexForLanguage() {
    var suggester = ScriptureSuggester()
    suggester.setBounds(Fixture.bounds)
    #expect(suggester.observe(Fixture.unit(Fixture.john316, at: 0)).isEmpty)
    // Lớp địa chỉ vẫn chạy.
    #expect(suggester.observe(Fixture.unit("Giăng 3:16", at: 5)).addedCanonicals == ["Giăng 3:16"])
    var limits = ScriptureSuggester.Limits()
    limits.useQuotes = false
    var off = Fixture.suggester(limits: limits)
    #expect(off.observe(Fixture.unit(Fixture.john316, at: 0)).isEmpty)
}

@Test func freeSpeechMakesNoSuggestion() {
    var suggester = Fixture.suggester()
    let lines = [
        "xin chào cả Hội Thánh hôm nay chúng ta rất vui được gặp lại nhau",
        "xin mời quý ông bà anh chị em đứng dậy cùng hát thánh ca số một trăm",
        "tuần này ban thanh niên sẽ có buổi nhóm vào chiều thứ bảy lúc bốn giờ",
        "chúng ta cùng cầu nguyện cho những người đang đau ốm trong Hội Thánh",
        "tôi muốn làm chứng về sự thành tín của Chúa trong gia đình tôi năm nay",
        "sau buổi nhóm xin mời mọi người ở lại dùng bữa trưa thân mật",
        "good morning church it is so good to see all of you here today",
        "let us stand and sing together hymn number one hundred",
        "please remember the youth meeting on saturday afternoon at four",
        "we thank the Lord for his faithfulness to our families this year",
    ]
    var all: [ScriptureSuggestionEvent] = []
    for (offset, line) in lines.enumerated() {
        let language: CaptionLanguage = offset >= 6 ? .english : .vietnamese
        all += suggester.observe(Fixture.unit(line, at: Double(offset) * 3, language))
    }
    #expect(all.isEmpty)
    #expect(suggester.suggestions.isEmpty)
}

// MARK: - Địa chỉ nói rõ và nối tiếp

@Test func spokenReferenceThenFollowUps() {
    var suggester = Fixture.suggester()
    let first = suggester.observe(Fixture.unit("Xin mở Kinh Thánh sách Giăng đoạn ba câu mười sáu", at: 0))
    #expect(first.addedCanonicals == ["Giăng 3:16"])
    #expect(first.first?.added?.kind == .spokenReference)
    #expect(first.first?.added?.level == .sure)
    let second = suggester.observe(Fixture.unit("rồi câu mười bảy", at: 30))
    #expect(second.addedCanonicals == ["Giăng 3:17"])
    #expect(second.first?.added?.kind == .followUp)
    let third = suggester.observe(Fixture.unit("và câu kế tiếp", at: 40))
    #expect(third.addedCanonicals == ["Giăng 3:18"])
    #expect(third.first?.added?.level == .likely)
    #expect(suggester.stats.spoken == 1)
    #expect(suggester.stats.followUps == 2)
}

@Test func followUpNeedsFreshAnchor() {
    var suggester = Fixture.suggester()
    _ = suggester.observe(Fixture.unit("Giăng 3:16", at: 0))
    // Chỉ hướng cần mốc trong 60 giây, có số cần mốc trong 180 giây.
    #expect(suggester.observe(Fixture.unit("câu sau", at: 100)).isEmpty)
    #expect(suggester.observe(Fixture.unit("câu 20", at: 150)).addedCanonicals == ["Giăng 3:20"])
    #expect(suggester.observe(Fixture.unit("câu 25", at: 400)).isEmpty)
    // Không có mốc.
    var fresh = Fixture.suggester()
    #expect(fresh.observe(Fixture.unit("câu 17", at: 0)).isEmpty)
}

@Test func onAirAnchorDoesNotAge() {
    var suggester = Fixture.suggester()
    _ = suggester.noteOnAir(ScriptureReference(ranges: [.verse("Rom", 8, 28)]), at: 0)
    #expect(suggester.observe(Fixture.unit("câu hai mươi chín", at: 600)).addedCanonicals == ["Rô-ma 8:29"])
}

@Test func chapterThenVerseInOneUnit() {
    var suggester = Fixture.suggester()
    let events = suggester.observe(Fixture.unit("mở sách Giăng đoạn ba và đọc câu mười sáu", at: 0))
    #expect(events.addedCanonicals == ["Giăng 3:16"])
    #expect(suggester.suggestions.count == 1)
}

@Test func referenceSplitAcrossUnits() {
    var suggester = Fixture.suggester()
    var all = suggester.observe(Fixture.unit("Xin Hội Thánh mở ra sách Giăng", at: 0))
    all += suggester.observe(Fixture.unit("đoạn ba câu mười sáu", at: 3))
    all += suggester.observe(Fixture.unit("Vì vậy chúng ta hãy suy nghĩ", at: 6))
    #expect(all.addedCanonicals == ["Giăng 3:16"])
}

@Test func vietnameseSpeakerSaysEnglishReference() {
    var suggester = Fixture.suggester()
    #expect(suggester.observe(Fixture.unit("như John 3:16 đã nói", at: 0)).addedCanonicals == ["Giăng 3:16"])
}

@Test func invalidReferenceIsDropped() {
    var suggester = Fixture.suggester()
    #expect(suggester.observe(Fixture.unit("Giăng 99:1", at: 0)).isEmpty)
    #expect(suggester.stats.invalid == 1)
    // Dải vượt chương bị cắt. Bộ gợi ý mới: "… 99:1 Giăng" nối đuôi sẽ đọc thành "1 Giăng" (I Giăng).
    var clipping = Fixture.suggester()
    #expect(clipping.observe(Fixture.unit("Giăng 3:30-40", at: 5)).addedCanonicals == ["Giăng 3:30-36"])
    // Không có giới hạn: nhận nguyên.
    var loose = ScriptureSuggester()
    #expect(loose.observe(Fixture.unit("Giăng 99:1", at: 0)).addedCanonicals == ["Giăng 99:1"])
}

// MARK: - Vòng đời

@Test func repeatsAreSkipped() {
    var suggester = Fixture.suggester()
    #expect(suggester.observe(Fixture.unit("Giăng 3:16", at: 0)).count == 1)
    #expect(suggester.observe(Fixture.unit("lại Giăng 3:16", at: 50)).isEmpty)
    #expect(suggester.stats.repeatsSkipped == 1)
    _ = suggester.tick(now: 200)
    #expect(suggester.suggestions.isEmpty)
    #expect(suggester.observe(Fixture.unit("một lần nữa Giăng 3:16", at: 200)).addedCanonicals == ["Giăng 3:16"])
}

@Test func onAirRemovesAndBlocks() {
    var suggester = Fixture.suggester()
    let added = suggester.observe(Fixture.unit("Giăng 3:16", at: 0)).first?.added
    let reference = ScriptureReference(ranges: [.verse("John", 3, 16)])
    let events = suggester.noteOnAir(reference, at: 1)
    #expect(events == [.removed(added?.id ?? UUID(), .onAir)])
    #expect(suggester.anchor?.source == .onAir)
    #expect(suggester.observe(Fixture.unit("Giăng 3:16 một lần nữa", at: 500)).isEmpty)
    #expect(suggester.noteOnAir(nil, at: 600).isEmpty)
}

@Test func suggestionsExpire() {
    var suggester = Fixture.suggester()
    _ = suggester.observe(Fixture.unit("Giăng 3:16", at: 0))
    #expect(suggester.tick(now: 60).isEmpty)
    let events = suggester.tick(now: 91)
    #expect(events.map(\.removedReason) == [.expired])
    #expect(suggester.stats.expired == 1)
}

@Test func keepsAtMostMaxVisible() {
    var suggester = Fixture.suggester()
    var all: [ScriptureSuggestionEvent] = []
    for verse in 1...5 {
        all += suggester.observe(Fixture.unit("Thi Thiên 23:\(min(verse, 6))", at: Double(verse)))
    }
    #expect(suggester.suggestions.count == 4)
    #expect(suggester.suggestions.first?.reference.canonical == "Thi-thiên 23:5")
    #expect(all.compactMap(\.removedReason) == [.expired])
}

@Test func acceptMakesAnchor() throws {
    var suggester = Fixture.suggester()
    let added = try #require(suggester.observe(Fixture.unit("Rô-ma 8:28", at: 0)).first?.added)
    #expect(suggester.accept(added.id, at: 5) == [.removed(added.id, .accepted)])
    #expect(suggester.anchor?.source == .accepted)
    #expect(suggester.stats.accepted == 1)
    #expect(suggester.accept(added.id, at: 6).isEmpty)
    #expect(suggester.observe(Fixture.unit("câu kế", at: 10)).addedCanonicals == ["Rô-ma 8:29"])
}

@Test func dismissBlocksTenMinutes() throws {
    var suggester = Fixture.suggester()
    let added = try #require(suggester.observe(Fixture.unit("Rô-ma 8:28", at: 0)).first?.added)
    #expect(suggester.dismiss(added.id, at: 1) == [.removed(added.id, .dismissed)])
    #expect(suggester.observe(Fixture.unit("Rô-ma 8:28 lần nữa", at: 300)).isEmpty)
    _ = suggester.tick(now: 700)
    #expect(suggester.observe(Fixture.unit("Rô-ma 8:28 lần ba", at: 700)).addedCanonicals == ["Rô-ma 8:28"])
    #expect(suggester.dismiss(UUID(), at: 701).isEmpty)
}

@Test func revisionRetractsUnaccepted() {
    var suggester = Fixture.suggester()
    let first = suggester.observe(Fixture.unit("Giăng 3:16", at: 0, id: "sua"))
    #expect(first.addedCanonicals == ["Giăng 3:16"])
    #expect(suggester.observe(Fixture.unit("Giăng 3:16", at: 0, id: "sua")).isEmpty)
    let revised = suggester.observe(Fixture.unit("Giăng 3:17", at: 0, id: "sua"))
    #expect(revised.compactMap(\.removedReason) == [.retracted])
    #expect(revised.addedCanonicals == ["Giăng 3:17"])
    #expect(suggester.stats.retracted == 1)
}

@Test func revisionKeepsAccepted() throws {
    var suggester = Fixture.suggester()
    let added = try #require(suggester.observe(Fixture.unit("Giăng 3:16", at: 0, id: "nhan")).first?.added)
    _ = suggester.accept(added.id, at: 1)
    let revised = suggester.observe(Fixture.unit("ông Giăng nói", at: 0, id: "nhan"))
    #expect(revised.compactMap(\.removedReason).isEmpty)
    #expect(suggester.stats.retracted == 0)
}

@Test func newSpeakerForgetsSpokenAnchor() {
    var suggester = Fixture.suggester()
    _ = suggester.observe(Fixture.unit("Giăng 3:16", at: 0))
    suggester.newSpeaker()
    #expect(suggester.anchor == nil)
    #expect(suggester.observe(Fixture.unit("câu 17", at: 5)).isEmpty)
    _ = suggester.noteOnAir(ScriptureReference(ranges: [.verse("Rom", 8, 28)]), at: 6)
    suggester.newSpeaker()
    #expect(suggester.anchor?.source == .onAir)
}

@Test func resetClearsButKeepsStats() {
    var suggester = Fixture.suggester()
    _ = suggester.observe(Fixture.unit("Giăng 3:16", at: 0))
    suggester.reset()
    #expect(suggester.suggestions.isEmpty)
    #expect(suggester.anchor == nil)
    #expect(suggester.stats.spoken == 1)
    #expect(suggester.observe(Fixture.unit("Giăng 3:16", at: 1)).addedCanonicals == ["Giăng 3:16"])
}

@Test func sameInputSameEvents() {
    let script: [(String, Double)] = [
        ("Xin mở sách Giăng đoạn ba câu mười sáu", 0), ("câu mười bảy", 5), (Fixture.john318, 9),
        (Fixture.psalm231, 20), ("Rô-ma 8:28", 30), (Fixture.parallel, 40),
    ]
    func run() -> [ScriptureSuggestionEvent] {
        var suggester = Fixture.suggester()
        var events: [ScriptureSuggestionEvent] = []
        for (text, time) in script {
            events += suggester.observe(Fixture.unit(text, at: time))
            events += suggester.tick(now: time + 1)
        }
        return events
    }
    let first = run()
    #expect(!first.isEmpty)
    #expect(first == run())
}

// MARK: - Đầu vào hỏng

@Test func brokenInputDoesNotCrash() {
    var suggester = Fixture.suggester()
    let texts = [
        "", "    ", "!!! ... ???", "\u{0000}\u{0007}\u{001B}", "🙏🙏🙏 ✝️",
        String(repeating: "Giăng 3:16 ", count: 10_000),
        String(repeating: "a", count: 10_000), "câu 99999999999999999999", "câu 0", "câu -3", "Giăng 0:0",
    ]
    for (offset, text) in texts.enumerated() {
        _ = suggester.observe(Fixture.unit(text, at: Double(offset)))
    }
    for time in [Double.nan, -5, .infinity, -.infinity, 3, 1] {
        var unit = Fixture.unit(Fixture.psalm231, at: 0)
        unit.startTime = time
        unit.endTime = time - 10
        _ = suggester.observe(unit)
        _ = suggester.tick(now: time)
    }
    #expect(suggester.suggestions.count <= 4)
    var other = Fixture.unit("Giăng 3:16", at: 0)
    other.language = CaptionLanguage(rawValue: "fr")
    #expect(suggester.observe(other).isEmpty)
}

@Test func limitsAreValidated() {
    var limits = ScriptureSuggester.Limits()
    limits.maxVisible = -1
    limits.lifetime = .nan
    limits.repeatGuard = -3
    limits.windowWords = 0
    limits.surePrecision = .infinity
    limits.likelyMargin = 0
    let checked = limits.validated
    let base = ScriptureSuggester.Limits()
    #expect(checked.maxVisible == base.maxVisible)
    #expect(checked.lifetime == base.lifetime)
    #expect(checked.repeatGuard == base.repeatGuard)
    #expect(checked.windowWords == base.windowWords)
    #expect(checked.surePrecision == base.surePrecision)
    #expect(checked.likelyMargin == base.likelyMargin)
    #expect(base.validated == base)
    var indexLimits = VerseQuoteIndex.Limits()
    indexLimits.maxCandidates = 0
    indexLimits.maxVerseWords = -5
    #expect(indexLimits.validated.maxCandidates == 1)
    #expect(indexLimits.validated.maxVerseWords >= indexLimits.validated.minVerseWords)
}

@Test(arguments: 0..<20)
func randomOperationsKeepInvariants(_ seed: Int) {
    var generator = SeededGenerator(state: UInt64(seed) &+ 0x51)
    var suggester = Fixture.suggester()
    let texts = [
        Fixture.john316, Fixture.john317, Fixture.psalm231, Fixture.parallel, Fixture.formula, "Giăng 3:16",
        "câu kế", "câu 17", "đoạn sau", "Rô-ma 8:28", "xin chào Hội Thánh", "Thi Thiên 23",
    ]
    var time = 0.0
    for step in 0..<200 {
        time += Double.random(in: 0...6, using: &generator)
        switch Int.random(in: 0..<10, using: &generator) {
        case 0..<5:
            let text = texts.randomElement(using: &generator) ?? ""
            let id = Int.random(in: 0..<40, using: &generator)
            _ = suggester.observe(Fixture.unit(text, at: time, id: "r\(seed)-\(id)-\(step % 3)"))
        case 5:
            _ = suggester.tick(now: time)
        case 6:
            if let id = suggester.suggestions.randomElement(using: &generator)?.id {
                _ = suggester.accept(id, at: time)
            }
        case 7:
            if let id = suggester.suggestions.randomElement(using: &generator)?.id {
                _ = suggester.dismiss(id, at: time)
            }
        case 8:
            let reference = Bool.random(using: &generator) ? ScriptureReference(ranges: [.verse("John", 3, 16)]) : nil
            _ = suggester.noteOnAir(reference, at: time)
        default:
            if Bool.random(using: &generator) { suggester.newSpeaker() } else { suggester.reset() }
        }
        #expect(suggester.suggestions.count <= 4)
        #expect(Set(suggester.suggestions.map(\.reference)).count == suggester.suggestions.count)
        #expect(Set(suggester.suggestions.map(\.id)).count == suggester.suggestions.count)
    }
}

@Test func suggesterNeverTouchesShow() {
    // Nguyên tắc 1: bộ gợi ý chỉ trả sự kiện gợi ý; kiểu trả về không có đường nào tới `ShowCommand`.
    var suggester = Fixture.suggester()
    let events: [ScriptureSuggestionEvent] = suggester.observe(Fixture.unit("Giăng 3:16", at: 0))
    #expect(events.count == 1)
}
