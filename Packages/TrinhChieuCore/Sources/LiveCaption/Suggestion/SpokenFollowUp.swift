import Foundation
import Scripture

/// Một địa chỉ không có tên sách trong lời nói, đã hiểu theo mốc: "câu 17", "đoạn 4", "câu kế", "next chapter".
public struct SpokenFollowUp: Sendable, Hashable {
    public enum Form: String, Sendable, Codable {
        case verse, verseRange, chapter, chapterVerse, nextVerse, previousVerse, nextChapter, previousChapter

        /// Dạng chỉ hướng, không có số ("câu sau", "chương trước"): hay gặp trong lời thường nên cần mốc mới hơn.
        public var isRelative: Bool {
            switch self {
            case .nextVerse, .previousVerse, .nextChapter, .previousChapter: true
            case .verse, .verseRange, .chapter, .chapterVerse: false
            }
        }
    }

    /// Vị trí trong chuỗi đã đưa vào ``SpokenReferenceDetector/detectFollowUps(in:language:anchor:bounds:)``.
    public var range: Range<String.Index>
    public var form: Form
    public var reference: ScriptureReference

    public init(range: Range<String.Index>, form: Form, reference: ScriptureReference) {
        self.range = range
        self.form = form
        self.reference = reference
    }
}

extension ReferenceAnchor {
    /// Mốc từ câu cuối của một địa chỉ (đoạn cuối, chương cuối, câu cuối).
    public init?(_ reference: ScriptureReference, at time: TimeInterval, source: Source) {
        guard let last = reference.ranges.last else { return nil }
        self.init(
            book: last.book, chapter: last.endChapter, lastVerse: last.endVerse, setAt: time, source: source)
    }
}

extension SpokenReferenceDetector {
    /// Từ đứng sau con số cho biết đó là số đếm thường, không phải số câu: "câu 3 lần", "đoạn 2 người".
    static let countNounsVietnamese: Set<String> = [
        "lần", "người", "điều", "phút", "ngày", "giờ", "tuổi", "tháng", "tuần", "cái", "con", "năm",
    ]
    static let countNounsEnglish: Set<String> = [
        "times", "people", "things", "minutes", "days", "hours", "years", "weeks", "months",
    ]
    /// Từ đứng trước hay sau "7:30" cho biết đó là giờ giấc, không phải đoạn:câu (K22): "at 7:30 tonight", "lúc 7:30".
    static let timeWordsBeforeEnglish: Set<String> = ["at", "by", "until", "till", "around", "about"]
    static let timeWordsAfterEnglish: Set<String> = [
        "am", "pm", "a.m", "p.m", "tonight", "today", "tomorrow", "morning", "afternoon", "evening", "sharp", "o'clock",
    ]
    static let timeWordsBeforeVietnamese: Set<String> = ["lúc", "khoảng", "tới", "đến"]
    static let timeWordsAfterVietnamese: Set<String> = ["sáng", "trưa", "chiều", "tối", "đêm", "giờ", "hôm", "mai"]
    static let nextWordsVietnamese: Set<String> = ["kế", "sau", "tiếp"]
    static let previousWordsVietnamese: Set<String> = ["trước"]
    static let nextWordsEnglish: Set<String> = ["next", "following"]
    static let previousWordsEnglish: Set<String> = ["previous", "preceding"]
    /// Số lớn hơn mức này không phải số chương hay câu.
    static let maxSpokenNumber = 999

    /// Địa chỉ không có tên sách trong `text`, hiểu theo `anchor`. Trả rỗng khi `bounds` không chứa chương của mốc.
    /// Mỗi kết quả đã qua ``ScriptureBounds/validated(_:)``.
    public func detectFollowUps(
        in text: String, language: CaptionLanguage, anchor: ReferenceAnchor, bounds: ScriptureBounds
    ) -> [SpokenFollowUp] {
        detectFollowUps(in: text, language: language, anchor: anchor, bounds: bounds, excluding: [])
    }

    /// Như trên, bỏ qua các mẩu nằm trong `excluding` (phần đã là địa chỉ đầy đủ).
    public func detectFollowUps(
        in text: String, language: CaptionLanguage, anchor: ReferenceAnchor, bounds: ScriptureBounds,
        excluding: [Range<String.Index>]
    ) -> [SpokenFollowUp] {
        guard bounds.verseCount(anchor.book, chapter: anchor.chapter) > 0 else { return [] }
        let words = Vocabulary(language)
        let english = language == .english
        let tokens = SpokenTokenizer.tokenize(text, language: language).filter { token in
            !excluding.contains { $0.overlaps(token.range) }
        }
        var result: [SpokenFollowUp] = []
        var index = 0
        while index < tokens.count {
            if let found = followUp(at: index, tokens: tokens, words: words, english: english) {
                let range = tokens[index].range.lowerBound..<tokens[found.last].range.upperBound
                if let reference = resolve(found.request, anchor: anchor, bounds: bounds) {
                    result.append(SpokenFollowUp(range: range, form: found.request.form, reference: reference))
                }
                index = found.last + 1
            } else {
                index += 1
            }
        }
        return result
    }

    struct FollowUpRequest {
        var form: SpokenFollowUp.Form
        var chapter: Int?
        var verse: Int?
        var endVerse: Int?
    }

    private func followUp(
        at index: Int, tokens: [SpokenToken], words: Vocabulary, english: Bool
    ) -> (request: FollowUpRequest, last: Int)? {
        func lower(_ i: Int) -> String? { i < tokens.count ? tokens[i].lower : nil }
        func number(_ i: Int) -> Int? {
            guard i < tokens.count, let value = tokens[i].number, (1...Self.maxSpokenNumber).contains(value) else {
                return nil
            }
            return value
        }
        let token = tokens[index]
        let nextWords = english ? Self.nextWordsEnglish : Self.nextWordsVietnamese
        let previousWords = english ? Self.previousWordsEnglish : Self.previousWordsVietnamese

        // "4:24" bằng chữ số, không có từ khoá.
        if token.isDigitNumber, let chapter = number(index), index + 2 < tokens.count,
            tokens[index + 1].kind == .colon, tokens[index + 2].isDigitNumber, let verse = number(index + 2)
        {
            if isCountNoun(after: index + 2, tokens: tokens, english: english)
                || isClockTime(at: index, tokens: tokens, english: english)
            {
                return nil
            }
            return (FollowUpRequest(form: .chapterVerse, chapter: chapter, verse: verse), index + 2)
        }

        // Tiếng Anh: "next verse", "following verse", "previous chapter".
        if english, let word = token.lower, nextWords.contains(word) || previousWords.contains(word),
            let kind = lower(index + 1)
        {
            let next = nextWords.contains(word)
            if words.verse.contains(kind) {
                return (FollowUpRequest(form: next ? .nextVerse : .previousVerse), index + 1)
            }
            if words.chapter.contains(kind) {
                return (FollowUpRequest(form: next ? .nextChapter : .previousChapter), index + 1)
            }
            return nil
        }

        guard let word = token.lower else { return nil }
        if words.verse.contains(word) {
            if let verse = number(index + 1) {
                if isUnit(index + 1, tokens: tokens, words: words)
                    || isCountNoun(after: index + 1, tokens: tokens, english: english)
                {
                    return nil
                }
                if let end = rangeEnd(after: index + 1, tokens: tokens, words: words, english: english) {
                    guard end.value >= verse else { return nil }
                    return (FollowUpRequest(form: .verseRange, verse: verse, endVerse: end.value), end.last)
                }
                return (FollowUpRequest(form: .verse, verse: verse), index + 1)
            }
            if !english, let direction = lower(index + 1) {
                if nextWords.contains(direction) {
                    // "câu kế tiếp", "câu tiếp theo": nuốt luôn từ chỉ hướng thứ hai.
                    let tail = lower(index + 2).map { ["tiếp", "theo"].contains($0) } ?? false
                    return (FollowUpRequest(form: .nextVerse), tail ? index + 2 : index + 1)
                }
                if previousWords.contains(direction) {
                    return (FollowUpRequest(form: .previousVerse), index + 1)
                }
            }
            return nil
        }
        if words.chapter.contains(word) {
            if let chapter = number(index + 1) {
                if isUnit(index + 1, tokens: tokens, words: words) { return nil }
                var verseIndex: Int?
                if index + 2 < tokens.count, tokens[index + 2].kind == .colon {
                    verseIndex = index + 3
                } else if let next = lower(index + 2), words.verse.contains(next) {
                    verseIndex = index + 3
                }
                if let verseIndex, let verse = number(verseIndex) {
                    if isCountNoun(after: verseIndex, tokens: tokens, english: english) { return nil }
                    return (FollowUpRequest(form: .chapterVerse, chapter: chapter, verse: verse), verseIndex)
                }
                if isCountNoun(after: index + 1, tokens: tokens, english: english) { return nil }
                return (FollowUpRequest(form: .chapter, chapter: chapter), index + 1)
            }
            if !english, let direction = lower(index + 1) {
                if nextWords.contains(direction) {
                    let tail = lower(index + 2).map { ["tiếp", "theo"].contains($0) } ?? false
                    return (FollowUpRequest(form: .nextChapter), tail ? index + 2 : index + 1)
                }
                if previousWords.contains(direction) {
                    return (FollowUpRequest(form: .previousChapter), index + 1)
                }
            }
        }
        return nil
    }

    /// "đến 19", "tới câu 19", "through 19", "to verse 19", "-19".
    private func rangeEnd(
        after index: Int, tokens: [SpokenToken], words: Vocabulary, english: Bool
    ) -> (value: Int, last: Int)? {
        var position = index + 1
        guard position < tokens.count else { return nil }
        if tokens[position].kind == .dash {
            position += 1
        } else if let word = tokens[position].lower, words.through.contains(word) {
            position += 1
        } else {
            return nil
        }
        if position < tokens.count, let word = tokens[position].lower, words.verse.contains(word) { position += 1 }
        guard position < tokens.count, let value = tokens[position].number, (1...Self.maxSpokenNumber).contains(value)
        else { return nil }
        if isCountNoun(after: position, tokens: tokens, english: english) { return nil }
        return (value, position)
    }

    /// Số đọc bằng chữ kết thúc bằng "năm" (thời gian), như ở bộ nhận địa chỉ đầy đủ.
    private func isUnit(_ index: Int, tokens: [SpokenToken], words: Vocabulary) -> Bool {
        guard words.language != .english, case .number(_, true, let last) = tokens[index].kind else { return false }
        return last == "năm"
    }

    /// "7:30" bằng chữ số mà có từ chỉ giờ đứng trước hay sau thì là giờ giấc (K22).
    private func isClockTime(at index: Int, tokens: [SpokenToken], english: Bool) -> Bool {
        let before = english ? Self.timeWordsBeforeEnglish : Self.timeWordsBeforeVietnamese
        let after = english ? Self.timeWordsAfterEnglish : Self.timeWordsAfterVietnamese
        if index > 0, let word = tokens[index - 1].lower, before.contains(word) { return true }
        if index + 3 < tokens.count, let word = tokens[index + 3].lower, after.contains(word) { return true }
        return false
    }

    private func isCountNoun(after index: Int, tokens: [SpokenToken], english: Bool) -> Bool {
        guard index + 1 < tokens.count, let word = tokens[index + 1].lower else { return false }
        return (english ? Self.countNounsEnglish : Self.countNounsVietnamese).contains(word)
    }

    /// Đổi yêu cầu thành địa chỉ theo mốc và kiểm với bản dịch.
    func resolve(_ request: FollowUpRequest, anchor: ReferenceAnchor, bounds: ScriptureBounds) -> ScriptureReference? {
        let book = anchor.book
        let chapters = bounds.chapterCount(book)
        var range: VerseRange
        switch request.form {
        case .verse:
            guard let verse = request.verse else { return nil }
            range = .verse(book, anchor.chapter, verse)
        case .verseRange:
            guard let verse = request.verse, let end = request.endVerse else { return nil }
            range = .verses(book, anchor.chapter, verse, end)
        case .chapter:
            guard let chapter = request.chapter else { return nil }
            range = .chapters(book, chapter, chapter)
        case .chapterVerse:
            guard let chapter = request.chapter, let verse = request.verse else { return nil }
            range = .verse(book, chapter, verse)
        case .nextVerse:
            guard let last = anchor.lastVerse else { return nil }
            if last < bounds.verseCount(book, chapter: anchor.chapter) {
                range = .verse(book, anchor.chapter, last + 1)
            } else if anchor.chapter < chapters {
                range = .verse(book, anchor.chapter + 1, 1)
            } else {
                return nil
            }
        case .previousVerse:
            guard let last = anchor.lastVerse else { return nil }
            if last > 1 {
                range = .verse(book, anchor.chapter, last - 1)
            } else if anchor.chapter > 1 {
                let count = bounds.verseCount(book, chapter: anchor.chapter - 1)
                guard count > 0 else { return nil }
                range = .verse(book, anchor.chapter - 1, count)
            } else {
                return nil
            }
        case .nextChapter:
            guard anchor.chapter < chapters else { return nil }
            range = .chapters(book, anchor.chapter + 1, anchor.chapter + 1)
        case .previousChapter:
            guard anchor.chapter > 1 else { return nil }
            range = .chapters(book, anchor.chapter - 1, anchor.chapter - 1)
        }
        guard let checked = bounds.validated(range) else { return nil }
        return ScriptureReference(ranges: [checked])
    }
}
