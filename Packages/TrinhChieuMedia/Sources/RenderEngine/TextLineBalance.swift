import CoreModel
import CoreText
import Foundation

/// Cân dòng chữ trang chiếu trên LED và mọi bản xem trước (Phuoc 2026-12-30: "Slide chiếu chính cũng không được rớt
/// chữ, gom vào 1 hàng hoặc cân đối", chọn A): chia lại từng đoạn sau khi Core Text ngắt tham lam, theo luật chung
/// ``SlideTextBalance`` của lõi (cùng luật với chữ trên nút trang của lưới Slides).
///
/// Giữ số dòng và mọi chỗ xuống dòng có sẵn; mỗi dòng mới được đo lại bằng Core Text và không vượt bề rộng khung.
/// Đoạn có dòng tham lam cắt giữa chữ (chữ dài hơn khung) thì giữ nguyên.
extension TextLayout {
    mutating func balanceLines() {
        guard lines.count > 1 else { return }
        let text = CFAttributedStringGetString(attributed) as NSString
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        let mode = SlideTextBalance.mode(for: style.alignment)
        var result: [Line] = []
        result.reserveCapacity(lines.count)
        var index = 0
        while index < lines.count {
            var end = index
            while !lines[end].endsParagraph, end + 1 < lines.count { end += 1 }
            let paragraph = Array(lines[index...end])
            result +=
                Self.balanced(
                    paragraph, text: text, typesetter: typesetter, width: Double(width), mode: mode) ?? paragraph
            index = end + 1
        }
        lines = result
    }

    /// Các dòng mới của một đoạn, hoặc `nil` khi giữ nguyên cách ngắt tham lam.
    static func balanced(
        _ paragraph: [Line], text: NSString, typesetter: CTTypesetter, width maxWidth: Double,
        mode: SlideTextBalance.Mode
    ) -> [Line]? {
        guard paragraph.count > 1, let first = paragraph.first, let last = paragraph.last else { return nil }
        let start = first.range.location
        let end = last.range.location + last.range.length
        let words = wordRanges(in: text, from: start, to: end)
        guard words.count >= 2 else { return nil }

        // Số chữ mỗi dòng tham lam; dòng sau phải bắt đầu đúng đầu một chữ (không cắt giữa chữ).
        var counts: [Int] = []
        var cursor = 0
        for (lineIndex, line) in paragraph.enumerated() {
            let lineEnd = line.range.location + line.range.length
            if lineIndex > 0, cursor < words.count, words[cursor].location != line.range.location { return nil }
            var count = 0
            while cursor < words.count, words[cursor].location < lineEnd {
                guard NSMaxRange(words[cursor]) <= lineEnd else { return nil }
                count += 1
                cursor += 1
            }
            guard count > 0 else { return nil }
            counts.append(count)
        }
        guard cursor == words.count else { return nil }

        let strings = words.map { text.substring(with: $0) }
        let measure: (Range<Int>) -> Double = { range in
            let from = words[range.lowerBound].location
            let to = NSMaxRange(words[range.upperBound - 1])
            let line = CTTypesetterCreateLine(typesetter, CFRange(location: from, length: to - from))
            return CTLineGetTypographicBounds(line, nil, nil, nil)
        }
        let ranges = SlideTextBalance.lines(
            words: strings, greedyCounts: counts, maxWidth: maxWidth + 0.01, mode: mode, width: measure)
        guard ranges.count == paragraph.count else { return nil }

        var result: [Line] = []
        for (lineIndex, range) in ranges.enumerated() {
            let isLast = lineIndex == ranges.count - 1
            let from = lineIndex == 0 ? start : words[range.lowerBound].location
            let to = isLast ? end : words[ranges[lineIndex + 1].lowerBound].location
            guard to > from else { return nil }
            result.append(
                Line(range: CFRange(location: from, length: to - from), endsParagraph: isLast && last.endsParagraph))
        }
        return result
    }

    /// Các chữ (dãy ký tự không phải khoảng trắng) trong `[start, end)`, theo UTF-16 như Core Text.
    static func wordRanges(in text: NSString, from start: Int, to end: Int) -> [NSRange] {
        let separators = CharacterSet.whitespacesAndNewlines
        var ranges: [NSRange] = []
        var location = start
        while location < end {
            let search = NSRange(location: location, length: end - location)
            let nextWord = text.rangeOfCharacter(from: separators.inverted, options: [], range: search)
            guard nextWord.location != NSNotFound else { break }
            let rest = NSRange(location: nextWord.location, length: end - nextWord.location)
            let gap = text.rangeOfCharacter(from: separators, options: [], range: rest)
            let wordEnd = gap.location == NSNotFound ? end : gap.location
            ranges.append(NSRange(location: nextWord.location, length: wordEnd - nextWord.location))
            location = wordEnd
        }
        return ranges
    }
}
