import Foundation

/// Cân dòng chữ trang chiếu, một luật cho cả nút trang của lưới Slides và chữ trên LED (Phuoc 2026-12-30: "Text cho
/// canh giữa và cân đối xuống dòng cho phù hợp luôn, tránh bị rớt 1 chữ làm chênh lệch dòng quá dài dòng quá ngắn";
/// "Slide chiếu chính cũng không được rớt chữ, gom vào 1 hàng hoặc cân đối", chọn A: cân từng đoạn). Thuần, đo chữ qua
/// hàm truyền vào để test được trên Linux; mẫu `design/slide-text-font.html` chạy cùng thuật toán bằng JavaScript.
///
/// - Mỗi dòng lời (ngăn bằng xuống dòng có sẵn) cân riêng, không gộp các dòng lời; dòng vừa bề ngang giữ nguyên.
/// - Giữ đúng số dòng của cách ngắt tham lam: cỡ chữ, chiều cao khối, tự co và kiểm tràn không đổi.
/// - Canh giữa (``Mode/balance``): chọn chỗ ngắt để các dòng dài gần bằng nhau (tối thiểu tổng bình phương phần hụt
///   so với bề rộng khung), phạt nặng dòng chỉ có một chữ khi dòng lời có từ ba chữ, ưu tiên ngắt sau dấu câu, tránh
///   tách hai chữ viết hoa liền nhau ("Thánh Linh", "Tin Lành").
/// - Canh trái, phải, đều (``Mode/avoidOrphan``): giữ cách ngắt tham lam, chỉ kéo chữ xuống để dòng cuối không còn
///   một chữ, mép canh vẫn thẳng.
///
/// Nút trang dùng ``lines(_:maxWidth:width:)`` (đo từng chữ). Bộ dựng chữ LED (`TextRenderer`) dùng
/// ``lines(words:greedyCounts:maxWidth:mode:width:)``: tự ngắt tham lam bằng Core Text rồi đo cả dòng thật.
public enum SlideTextBalance {
    /// - Parameters:
    ///   - text: lời của trang, có thể nhiều dòng.
    ///   - maxWidth: bề ngang chỗ vẽ chữ.
    ///   - width: bề ngang của một đoạn chữ (một từ, hay khoảng trắng " ").
    /// - Returns: các dòng đã chia, theo thứ tự.
    public static func lines(_ text: String, maxWidth: Double, width: (String) -> Double) -> [String] {
        let space = width(" ")
        return text.split(separator: "\n", omittingEmptySubsequences: false).flatMap { line -> [String] in
            let words = line.split(separator: " ").map(String.init)
            guard words.count > 1, maxWidth > 0 else { return [words.joined(separator: " ")] }
            let sizes = words.map(width)
            return balance(words: words, sizes: sizes, space: space, maxWidth: maxWidth)
        }
    }

    static func balance(words: [String], sizes: [Double], space: Double, maxWidth: Double) -> [String] {
        // Bề ngang đoạn từ i đến j - 1.
        func span(_ range: Range<Int>) -> Double {
            sizes[range].reduce(0, +) + space * Double(max(0, range.count - 1))
        }
        // Cách ngắt tham lam (một từ dài hơn bề ngang vẫn chiếm một dòng).
        var counts: [Int] = []
        var start = 0
        while start < words.count {
            var end = start + 1
            while end < words.count, span(start..<(end + 1)) <= maxWidth { end += 1 }
            counts.append(end - start)
            start = end
        }
        return lines(words: words, greedyCounts: counts, maxWidth: maxWidth, mode: .balance, width: span)
            .map { words[$0].joined(separator: " ") }
    }

    public enum Mode: Sendable, Equatable {
        case balance
        case avoidOrphan
    }

    /// Cách cân theo canh lề của khối chữ.
    public static func mode(for alignment: TextAlignment) -> Mode {
        alignment == .center ? .balance : .avoidOrphan
    }

    /// Các dòng (dãy chỉ số chữ) sau khi cân.
    /// - Parameters:
    ///   - words: chữ của một đoạn, theo thứ tự (không có khoảng trắng).
    ///   - greedyCounts: số chữ mỗi dòng theo cách ngắt tham lam của bộ dựng chữ; tổng phải bằng `words.count`.
    ///   - maxWidth: bề rộng khung.
    ///   - width: bề rộng một dòng gồm các chữ trong dãy, kể cả khoảng trắng giữa chúng.
    /// - Returns: cách ngắt tham lam khi không cân được (một dòng, dữ liệu lệch, không tìm được cách nào vừa khung).
    public static func lines(
        words: [String],
        greedyCounts: [Int],
        maxWidth: Double,
        mode: Mode,
        width: (Range<Int>) -> Double
    ) -> [Range<Int>] {
        let greedy = ranges(from: greedyCounts)
        let count = greedyCounts.count
        guard count >= 2, words.count >= 2, greedyCounts.allSatisfy({ $0 > 0 }),
            greedyCounts.reduce(0, +) == words.count, maxWidth.isFinite, maxWidth > 0
        else { return greedy }
        switch mode {
        case .avoidOrphan:
            return avoidOrphan(greedyCounts: greedyCounts, maxWidth: maxWidth, width: width) ?? greedy
        case .balance:
            return balance(words: words, lineCount: count, maxWidth: maxWidth, width: width) ?? greedy
        }
    }

    /// Dòng có đúng một chữ trong khi đoạn có nhiều chữ: dấu hiệu "rớt chữ" mà luật này loại bỏ.
    public static func hasOrphan(_ lines: [Range<Int>]) -> Bool {
        lines.count >= 2 && lines.contains { $0.count == 1 }
    }

    // MARK: - Canh trái, phải, đều

    private static func avoidOrphan(
        greedyCounts: [Int], maxWidth: Double, width: (Range<Int>) -> Double
    ) -> [Range<Int>]? {
        var counts = greedyCounts
        let last = counts.count - 1
        // Kéo chữ cuối của dòng áp chót xuống tới khi dòng cuối có hai chữ, dòng áp chót vẫn giữ ít nhất hai chữ.
        while counts[last] < 2, counts[last - 1] > 2 {
            counts[last - 1] -= 1
            counts[last] += 1
        }
        let result = ranges(from: counts)
        guard let tail = result.last, width(tail) <= maxWidth else { return nil }
        return result
    }

    // MARK: - Canh giữa

    /// Phạt (theo bình phương bề rộng khung) cho từng loại chỗ ngắt.
    static let orphanPenalty = 1.0
    static let lastLineOrphanPenalty = 4.0
    static let punctuationBonus = 0.06
    static let properNounPenalty = 0.08

    private static func balance(
        words: [String], lineCount: Int, maxWidth: Double, width: (Range<Int>) -> Double
    ) -> [Range<Int>]? {
        let total = words.count
        let square = maxWidth * maxWidth
        // Chỉ phạt dòng một chữ khi dòng lời có từ ba chữ.
        let penalizeSingles = total >= 3
        let breakAfterPunctuation = words.map(endsWithPunctuation)
        let capitalized = words.map(startsWithCapital)
        var widths: [Range<Int>: Double] = [:]
        func measure(_ range: Range<Int>) -> Double {
            if let known = widths[range] { return known }
            let value = width(range)
            widths[range] = value
            return value
        }

        let unreachable = Double.infinity
        // best[k][j]: chi phí nhỏ nhất xếp `j` chữ đầu vào `k` dòng; from[k][j]: chữ đầu của dòng thứ `k`.
        var best = Array(repeating: Array(repeating: unreachable, count: total + 1), count: lineCount + 1)
        var from = Array(repeating: Array(repeating: -1, count: total + 1), count: lineCount + 1)
        best[0][0] = 0
        for line in 1...lineCount {
            let isLast = line == lineCount
            // Chừa ít nhất một chữ cho mỗi dòng còn lại.
            let lowestEnd = line
            let highestEnd = isLast ? total : total - (lineCount - line)
            guard lowestEnd <= highestEnd else { return nil }
            for end in lowestEnd...highestEnd {
                if isLast, end != total { continue }
                var start = end - 1
                while start >= line - 1 {
                    defer { start -= 1 }
                    let previous = best[line - 1][start]
                    guard previous < unreachable else { continue }
                    let lineWidth = measure(start..<end)
                    // Dòng dài dần khi lùi chữ đầu: quá khung thì các chữ đầu sớm hơn cũng quá.
                    if lineWidth > maxWidth { break }
                    var cost = (maxWidth - lineWidth) * (maxWidth - lineWidth)
                    if end - start == 1, penalizeSingles {
                        cost += square * (isLast ? lastLineOrphanPenalty : orphanPenalty)
                    }
                    if !isLast {
                        if breakAfterPunctuation[end - 1] { cost -= square * punctuationBonus }
                        if capitalized[end - 1], capitalized[end] { cost += square * properNounPenalty }
                    }
                    let candidate = previous + cost
                    if candidate < best[line][end] {
                        best[line][end] = candidate
                        from[line][end] = start
                    }
                }
            }
        }
        guard best[lineCount][total] < unreachable else { return nil }
        var result: [Range<Int>] = []
        var end = total
        for line in stride(from: lineCount, through: 1, by: -1) {
            let start = from[line][end]
            guard start >= 0 else { return nil }
            result.append(start..<end)
            end = start
        }
        return result.reversed()
    }

    private static func ranges(from counts: [Int]) -> [Range<Int>] {
        var start = 0
        return counts.map { count in
            defer { start += max(0, count) }
            return start..<(start + max(0, count))
        }
    }

    private static let punctuation: Set<Character> = [",", ";", ":", ".", "!", "?", "…", "—", "–", "”", "\"", ")", "»"]

    private static func endsWithPunctuation(_ word: String) -> Bool {
        guard let last = word.last else { return false }
        return punctuation.contains(last)
    }

    private static func startsWithCapital(_ word: String) -> Bool {
        guard let first = word.first(where: { $0.isLetter }) else { return false }
        return first.isUppercase
    }
}
