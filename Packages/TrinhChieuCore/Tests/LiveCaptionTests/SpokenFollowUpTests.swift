import Foundation
import Scripture
import Testing

@testable import LiveCaption

/// Giới hạn dựng tay (không chứa chữ bản dịch): Giăng 21 chương, Thi Thiên 150 chương, Rô-ma 16 chương, Giu-đe 1.
let followUpBounds = ScriptureBounds(verseCounts: [
    "John": [51, 25, 36, 54, 47, 71, 53, 59, 41, 42, 57, 50, 38, 31, 27, 33, 26, 40, 42, 31, 25],
    "Ps": Array(repeating: 10, count: 150),
    "Rom": [32, 29, 31, 25, 21, 23, 25, 39, 33, 21, 36, 21, 14, 23, 33, 27],
    "Jude": [25],
])

private let followDetector = SpokenReferenceDetector()

private func makeAnchor(_ book: String, _ chapter: Int, _ verse: Int?) -> ReferenceAnchor {
    ReferenceAnchor(book: book, chapter: chapter, lastVerse: verse, setAt: 0, source: .spoken)
}

private func followUps(
    _ text: String, _ language: CaptionLanguage, anchor: ReferenceAnchor = makeAnchor("John", 3, 16)
) -> [String] {
    followDetector.detectFollowUps(in: text, language: language, anchor: anchor, bounds: followUpBounds)
        .map(\.reference.canonical)
}

private let followUpCases: [(text: String, language: CaptionLanguage, canonical: String, form: SpokenFollowUp.Form)] =
    [
        ("rồi đọc tiếp câu 17", .vietnamese, "Giăng 3:17", .verse),
        ("câu mười bảy", .vietnamese, "Giăng 3:17", .verse),
        ("câu 17 đến 19", .vietnamese, "Giăng 3:17-19", .verseRange),
        ("câu mười bảy tới câu mười chín", .vietnamese, "Giăng 3:17-19", .verseRange),
        ("đoạn 4 câu 24", .vietnamese, "Giăng 4:24", .chapterVerse),
        ("chương bốn câu hai mươi bốn", .vietnamese, "Giăng 4:24", .chapterVerse),
        ("4:24", .vietnamese, "Giăng 4:24", .chapterVerse),
        ("đoạn 4", .vietnamese, "Giăng 4", .chapter),
        ("chương bốn", .vietnamese, "Giăng 4", .chapter),
        ("câu kế", .vietnamese, "Giăng 3:17", .nextVerse),
        ("câu kế tiếp", .vietnamese, "Giăng 3:17", .nextVerse),
        ("câu tiếp theo", .vietnamese, "Giăng 3:17", .nextVerse),
        ("câu sau", .vietnamese, "Giăng 3:17", .nextVerse),
        ("câu trước", .vietnamese, "Giăng 3:15", .previousVerse),
        ("đoạn sau", .vietnamese, "Giăng 4", .nextChapter),
        ("chương sau", .vietnamese, "Giăng 4", .nextChapter),
        ("đoạn kế tiếp", .vietnamese, "Giăng 4", .nextChapter),
        ("chương tiếp theo", .vietnamese, "Giăng 4", .nextChapter),
        ("đoạn trước", .vietnamese, "Giăng 2", .previousChapter),
        ("verse seventeen", .english, "Giăng 3:17", .verse),
        ("verse 17", .english, "Giăng 3:17", .verse),
        ("verses 17 to 19", .english, "Giăng 3:17-19", .verseRange),
        ("verses seventeen through nineteen", .english, "Giăng 3:17-19", .verseRange),
        ("chapter four verse twenty-four", .english, "Giăng 4:24", .chapterVerse),
        ("chapter four", .english, "Giăng 4", .chapter),
        ("the next verse says", .english, "Giăng 3:17", .nextVerse),
        ("the following verse", .english, "Giăng 3:17", .nextVerse),
        ("the previous verse", .english, "Giăng 3:15", .previousVerse),
        ("in the next chapter", .english, "Giăng 4", .nextChapter),
        ("the previous chapter", .english, "Giăng 2", .previousChapter),
    ]

@Test(arguments: 0..<followUpCases.count)
func followUpForms(_ index: Int) {
    let item = followUpCases[index]
    let found = followDetector.detectFollowUps(
        in: item.text, language: item.language, anchor: makeAnchor("John", 3, 16), bounds: followUpBounds)
    #expect(found.map(\.reference.canonical) == [item.canonical], "\(item.text)")
    #expect(found.first?.form == item.form, "\(item.text)")
    if let first = found.first {
        #expect(!item.text[first.range].isEmpty)
    }
}

@Test(arguments: [
    ("câu hỏi này rất hay", CaptionLanguage.vietnamese),
    ("một câu chuyện cảm động", .vietnamese),
    ("một câu nói của ông", .vietnamese),
    ("chương trình hôm nay", .vietnamese),
    ("đoạn phim ngắn", .vietnamese),
    ("tôi đã đọc câu 3 lần", .vietnamese),
    ("hai năm trước", .vietnamese),
    ("verse of the day", .english),
    ("I read verse 3 times", .english),
    ("the next step is prayer", .english),
    // K22: giờ giấc không phải đoạn:câu.
    ("we meet at 7:30 tonight", .english),
    ("service starts 10:15 am", .english),
    ("nhóm lúc 7:30 tối nay", .vietnamese),
    ("7:30 sáng Chúa Nhật", .vietnamese),
    ("", .vietnamese),
    ("   ", .english),
    ("!!! ??? ...", .vietnamese),
])
func followUpRejects(_ text: String, _ language: CaptionLanguage) {
    #expect(followUps(text, language).isEmpty, "\(text)")
}

@Test func followUpChecksBounds() {
    // Câu vượt chương, chương vượt sách.
    #expect(followUps("câu 40", .vietnamese).isEmpty)
    #expect(followUps("đoạn 22", .vietnamese).isEmpty)
    #expect(followUps("đoạn 4 câu 60", .vietnamese).isEmpty)
    // Dải có câu cuối vượt chương bị cắt.
    #expect(followUps("câu 30 đến 40", .vietnamese) == ["Giăng 3:30-36"])
    // Dải ngược bị bỏ.
    #expect(followUps("câu 19 đến 17", .vietnamese).isEmpty)
    // Câu 0, số tràn.
    #expect(followUps("câu 0", .vietnamese).isEmpty)
    #expect(followUps("câu 99999999999999999999", .vietnamese).isEmpty)
    #expect(followUps("câu -3", .vietnamese).count <= 1)
}

@Test func followUpCrossesChapterEdges() {
    #expect(followUps("câu kế", .vietnamese, anchor: makeAnchor("John", 3, 36)) == ["Giăng 4:1"])
    #expect(followUps("câu trước", .vietnamese, anchor: makeAnchor("John", 4, 1)) == ["Giăng 3:36"])
    #expect(followUps("câu kế", .vietnamese, anchor: makeAnchor("John", 21, 25)).isEmpty)
    #expect(followUps("câu trước", .vietnamese, anchor: makeAnchor("John", 1, 1)).isEmpty)
    #expect(followUps("chương sau", .vietnamese, anchor: makeAnchor("John", 21, nil)).isEmpty)
    #expect(followUps("chương trước", .vietnamese, anchor: makeAnchor("John", 1, nil)).isEmpty)
    // Mốc là cả chương: "câu kế" không có nghĩa, "câu 5" thì có.
    #expect(followUps("câu kế", .vietnamese, anchor: makeAnchor("Ps", 23, nil)).isEmpty)
    #expect(followUps("câu 5", .vietnamese, anchor: makeAnchor("Ps", 23, nil)) == ["Thi-thiên 23:5"])
    // Sách một chương.
    #expect(followUps("câu 3", .vietnamese, anchor: makeAnchor("Jude", 1, 2)) == ["Giu-đe 1:3"])
}

@Test func followUpNeedsAnchorInBounds() {
    #expect(followUps("câu 17", .vietnamese, anchor: makeAnchor("Gen", 1, 1)).isEmpty)
    #expect(followUps("câu 17", .vietnamese, anchor: makeAnchor("John", 30, 1)).isEmpty)
    #expect(followUps("câu 17", .vietnamese, anchor: makeAnchor("Xyz", 1, 1)).isEmpty)
    let empty = ScriptureBounds(verseCounts: [:])
    let none = followDetector.detectFollowUps(
        in: "câu 17", language: .vietnamese, anchor: makeAnchor("John", 3, 16), bounds: empty)
    #expect(none.isEmpty)
}

@Test func followUpSkipsExcludedRanges() {
    let text = "Giăng đoạn ba câu mười sáu, rồi câu mười bảy"
    let full = followDetector.detect(in: text, language: .vietnamese)
    #expect(full.map(\.reference.canonical) == ["Giăng 3:16"])
    let found = followDetector.detectFollowUps(
        in: text, language: .vietnamese, anchor: makeAnchor("John", 3, 16), bounds: followUpBounds,
        excluding: full.map(\.range))
    #expect(found.map(\.reference.canonical) == ["Giăng 3:17"])
}

@Test func followUpSeveralInOneText() {
    #expect(followUps("câu 17, rồi câu 18 và đoạn 5", .vietnamese) == ["Giăng 3:17", "Giăng 3:18", "Giăng 5"])
}

@Test func followUpSurvivesBrokenInput() {
    let long = String(repeating: "câu 17 ", count: 2_000)
    #expect(followUps(long, .vietnamese).count == 2_000)
    let word = String(repeating: "a", count: 10_000)
    #expect(followUps(word, .english).isEmpty)
    #expect(followUps("câu \u{0007}\u{0000} 17 🙏", .vietnamese).count <= 1)
}

@Test func anchorFromReference() throws {
    let reference = ScriptureReference(ranges: [.verses("John", 3, 16, 18)])
    let made = try #require(ReferenceAnchor(reference, at: 12, source: .onAir))
    #expect(made == ReferenceAnchor(book: "John", chapter: 3, lastVerse: 18, setAt: 12, source: .onAir))
    #expect(ReferenceAnchor(ScriptureReference(ranges: [], canonical: ""), at: 0, source: .spoken) == nil)
}

// MARK: - ScriptureBounds

@Test func boundsCounts() {
    #expect(followUpBounds.chapterCount("John") == 21)
    #expect(followUpBounds.chapterCount("Gen") == 0)
    #expect(followUpBounds.verseCount("John", chapter: 3) == 36)
    #expect(followUpBounds.verseCount("John", chapter: 0) == 0)
    #expect(followUpBounds.verseCount("John", chapter: 22) == 0)
    #expect(!followUpBounds.isEmpty)
    #expect(ScriptureBounds(verseCounts: [:]).isEmpty)
}

@Test func boundsValidate() {
    let john316 = ScriptureReference(ranges: [.verse("John", 3, 16)])
    #expect(followUpBounds.validated(john316) == john316)
    #expect(followUpBounds.validated(ScriptureReference(ranges: [.verse("John", 99, 1)])) == nil)
    #expect(followUpBounds.validated(ScriptureReference(ranges: [.verse("John", 3, 37)])) == nil)
    #expect(followUpBounds.validated(ScriptureReference(ranges: [.verse("John", 0, 1)])) == nil)
    #expect(followUpBounds.validated(ScriptureReference(ranges: [.verse("John", 3, 0)])) == nil)
    #expect(followUpBounds.validated(ScriptureReference(ranges: [.verse("Xyz", 1, 1)])) == nil)
    #expect(followUpBounds.validated(ScriptureReference(ranges: [.chapters("John", 20, 22)])) == nil)
    #expect(followUpBounds.validated(ScriptureReference(ranges: [], canonical: "")) == nil)
    let clipped = followUpBounds.validated(ScriptureReference(ranges: [.verses("John", 3, 34, 40)]))
    #expect(clipped?.canonical == "Giăng 3:34-36")
    // Một đoạn hỏng làm hỏng cả địa chỉ.
    let mixed = ScriptureReference(ranges: [.verse("John", 3, 16), .verse("John", 50, 1)])
    #expect(followUpBounds.validated(mixed) == nil)
}

@Test func boundsSurviveBrokenData() {
    let broken = ScriptureBounds(verseCounts: [
        "": [1], "Gen": [], "Ps": Array(repeating: 5, count: 500), "Rom": [-3, 1_000_000],
    ])
    #expect(broken.chapterCount("") == 0)
    #expect(broken.chapterCount("Gen") == 0)
    #expect(broken.chapterCount("Ps") == ScriptureBounds.maxChapters)
    #expect(broken.verseCount("Rom", chapter: 1) == 0)
    #expect(broken.verseCount("Rom", chapter: 2) == ScriptureBounds.maxVerses)
    #expect(broken.validated(ScriptureReference(ranges: [.chapters("Rom", 1, 1)])) == nil)
}
