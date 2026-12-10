import CoreModel
import Foundation
import Scripture

@testable import LiveCaption

/// Bản dịch dựng cho test TA.1. Repo không chứa chữ của bản dịch thật (`docs/nguon-kinh-thanh.md`), nên các "câu" dưới
/// đây là câu tự viết, chỉ mượn mã OSIS thật để kiểm địa chỉ.
enum SuggestionFixture {
    static let john316 = "người gieo giống ra đồng sớm mai khi sương còn đọng trên lá xanh của vườn nho cũ"
    static let john317 = "rồi người trở về nhà ngồi bên bếp lửa hồng mà kể chuyện cho con cháu nghe"
    static let john318 = "ai nghe chuyện ấy thì nhớ mãi trong lòng như ngọn đèn sáng giữa đêm khuya"
    static let psalm231 = "chiên con nằm nghỉ dưới bóng cây sung bên dòng suối mát chảy quanh đồi"
    static let romans828 = "mọi điều nhỏ bé góp lại thành bức tranh đẹp đẽ mà người thợ dệt đã vẽ sẵn"
    /// Hai câu giống hệt nhau ở hai sách: câu song song.
    static let parallel = "phước cho kẻ biết lắng nghe tiếng gió thổi qua rặng tre làng bên"
    /// Cụm công thức có ở bốn câu.
    static let formula = "người thợ cả nói cùng các thợ phụ rằng hãy dọn sạch sân trước"
    static let english316 =
        "the sower walked out to the field at dawn while dew still rested on the old vineyard leaves"

    static var vietnameseVerses: [Verse] {
        [
            Verse(book: "John", chapter: 3, verse: 16, text: john316),
            Verse(book: "John", chapter: 3, verse: 17, text: john317),
            Verse(book: "John", chapter: 3, verse: 18, text: john318 + "."),
            Verse(book: "Ps", chapter: 23, verse: 1, text: psalm231),
            Verse(book: "Rom", chapter: 8, verse: 28, text: romans828),
            Verse(book: "Matt", chapter: 5, verse: 9, text: parallel),
            Verse(book: "Luke", chapter: 6, verse: 20, text: parallel),
            Verse(book: "Gen", chapter: 1, verse: 3, text: formula),
            Verse(book: "Gen", chapter: 1, verse: 6, text: formula),
            Verse(book: "Gen", chapter: 1, verse: 9, text: formula),
            Verse(book: "Gen", chapter: 1, verse: 14, text: formula),
            Verse(book: "Jude", chapter: 1, verse: 2, text: "ngắn quá"),
        ] + filler(count: 3_000, seed: 0x7A1)
    }

    static var englishVerses: [Verse] {
        [Verse(book: "John", chapter: 3, verse: 16, text: english316)] + filler(count: 3_000, seed: 0x7A2)
    }

    /// Câu đệm từ bộ từ tự sinh ("xa12"…), để trọng số cặp từ gần với một bản dịch thật.
    static func filler(count: Int, seed: UInt64) -> [Verse] {
        var generator = SeededGenerator(state: seed)
        return (0..<count).map { index in
            let words = (0..<12).map { _ in "xa\(Int.random(in: 0..<400, using: &generator))" }
            let text = words.joined(separator: " ")
            return Verse(book: "Num", chapter: index / 50 + 1, verse: index % 50 + 1, text: text)
        }
    }

    static let vietnameseIndex = VerseQuoteIndex(verses: vietnameseVerses, language: .vietnamese)
    static let englishIndex = VerseQuoteIndex(verses: englishVerses, language: .english)

    static let bounds = ScriptureBounds(verseCounts: [
        "John": [51, 25, 36, 54, 47, 71, 53, 59, 41, 42, 57, 50, 38, 31, 27, 33, 26, 40, 42, 31, 25],
        "Ps": Array(repeating: 10, count: 150),
        "Rom": [32, 29, 31, 25, 21, 23, 25, 39, 33, 21, 36, 21, 14, 23, 33, 27],
        "Matt": Array(repeating: 50, count: 28),
        "Luke": Array(repeating: 50, count: 24),
        "Gen": Array(repeating: 31, count: 50),
        "Jude": [25],
        "Num": Array(repeating: 50, count: 60),
    ])

    static func suggester(limits: ScriptureSuggester.Limits = .init()) -> ScriptureSuggester {
        var suggester = ScriptureSuggester(limits: limits)
        suggester.setBounds(bounds)
        suggester.setIndex(vietnameseIndex, for: .vietnamese)
        suggester.setIndex(englishIndex, for: .english)
        return suggester
    }

    static func unit(
        _ text: String, at time: TimeInterval, _ language: CaptionLanguage = .vietnamese, id: String? = nil
    ) -> SourceUnit {
        SourceUnit(
            id: UUID(hashing: id ?? "unit:\(time):\(text)"), sequence: 0, language: language, text: text,
            startTime: time, endTime: time + 4, segmentIDs: [])
    }
}

extension ScriptureSuggestionEvent {
    var added: ScriptureSuggestion? {
        if case .added(let suggestion) = self { return suggestion }
        return nil
    }

    var updated: ScriptureSuggestion? {
        if case .updated(let suggestion) = self { return suggestion }
        return nil
    }

    var removedReason: Reason? {
        if case .removed(_, let reason) = self { return reason }
        return nil
    }
}

extension Array where Element == ScriptureSuggestionEvent {
    var addedCanonicals: [String] { compactMap(\.added?.reference.canonical) }
}
