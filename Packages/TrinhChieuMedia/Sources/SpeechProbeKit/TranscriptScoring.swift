import Foundation

/// Chuẩn hoá chữ để chấm: NFC, chữ thường, bỏ dấu câu. Tiếng Việt tách theo âm tiết, tiếng Anh theo từ (cả hai là
/// tách theo khoảng trắng). Gạch nối tách âm tiết ("Giê-hô-va" thành ba âm tiết); dấu nháy bỏ đi ("don't" thành
/// "dont").
public enum ScoringText {
    public static func words(_ text: String) -> [String] {
        var cleaned = ""
        cleaned.reserveCapacity(text.utf8.count)
        for character in text.precomposedStringWithCanonicalMapping.lowercased() {
            if character.isLetter || character.isNumber {
                cleaned.append(character)
            } else if character == "'" || character == "’" {
                continue
            } else {
                cleaned.append(" ")
            }
        }
        return cleaned.split(separator: " ").map(String.init)
    }
}

/// Tỉ lệ sai chữ (WER): (thay + thiếu + thừa) / số chữ của bản chuẩn.
public struct ErrorRate: Sendable, Hashable, Codable {
    public var substitutions: Int
    public var deletions: Int
    public var insertions: Int
    public var referenceCount: Int

    public init(substitutions: Int, deletions: Int, insertions: Int, referenceCount: Int) {
        self.substitutions = substitutions
        self.deletions = deletions
        self.insertions = insertions
        self.referenceCount = referenceCount
    }

    public var errors: Int { substitutions + deletions + insertions }

    public var rate: Double {
        referenceCount == 0 ? (insertions == 0 ? 0 : 1) : Double(errors) / Double(referenceCount)
    }

    /// Khoảng cách sửa nhỏ nhất giữa hai dãy chữ, kèm số lần thay, thiếu, thừa.
    public static func compute(reference: [String], hypothesis: [String]) -> ErrorRate {
        let rows = reference.count
        let columns = hypothesis.count
        let width = columns + 1
        var cost = [Int](repeating: 0, count: (rows + 1) * width)
        for column in 0...columns {
            cost[column] = column
        }
        for row in stride(from: 1, through: rows, by: 1) {
            cost[row * width] = row
            for column in stride(from: 1, through: columns, by: 1) {
                let substitution =
                    cost[(row - 1) * width + column - 1] + (reference[row - 1] == hypothesis[column - 1] ? 0 : 1)
                let deletion = cost[(row - 1) * width + column] + 1
                let insertion = cost[row * width + column - 1] + 1
                cost[row * width + column] = min(substitution, deletion, insertion)
            }
        }
        // Lần ngược để đếm từng loại lỗi.
        var row = rows
        var column = columns
        var result = ErrorRate(substitutions: 0, deletions: 0, insertions: 0, referenceCount: rows)
        while row > 0 || column > 0 {
            let here = cost[row * width + column]
            if row > 0, column > 0 {
                let same = reference[row - 1] == hypothesis[column - 1]
                if here == cost[(row - 1) * width + column - 1] + (same ? 0 : 1) {
                    if !same {
                        result.substitutions += 1
                    }
                    row -= 1
                    column -= 1
                    continue
                }
            }
            if row > 0, here == cost[(row - 1) * width + column] + 1 {
                result.deletions += 1
                row -= 1
            } else {
                result.insertions += 1
                column -= 1
            }
        }
        return result
    }
}

/// Nhớ thuật ngữ: số lần một thuật ngữ trong bảng xuất hiện ở bản chuẩn mà bản nhận dạng cũng viết đúng.
///
/// So trên chữ đã chuẩn hoá (giữ dấu tiếng Việt). Thuật ngữ dài khớp trước, hai lần khớp không chồng nhau, nên
/// "Đức Chúa Jêsus Christ" không bị đếm thêm một lần "Christ".
public struct TermRecall: Sendable, Hashable, Codable {
    public var found: Int
    public var expected: Int
    /// Thuật ngữ bị thiếu, kèm số lần thiếu.
    public var missed: [String: Int]

    public init(found: Int, expected: Int, missed: [String: Int]) {
        self.found = found
        self.expected = expected
        self.missed = missed
    }

    public var rate: Double? {
        expected == 0 ? nil : Double(found) / Double(expected)
    }

    public static func compute(reference: String, hypothesis: String, terms: [String]) -> TermRecall {
        var normalized: [(term: String, words: [String])] = []
        var seen = Set<[String]>()
        for term in terms {
            let words = ScoringText.words(term)
            if !words.isEmpty, seen.insert(words).inserted {
                normalized.append((term, words))
            }
        }
        normalized.sort { $0.words.count > $1.words.count }
        let expected = counts(of: normalized, in: ScoringText.words(reference))
        let actual = counts(of: normalized, in: ScoringText.words(hypothesis))
        var found = 0
        var total = 0
        var missed: [String: Int] = [:]
        for (term, count) in expected {
            let hit = min(count, actual[term] ?? 0)
            total += count
            found += hit
            if hit < count {
                missed[term] = count - hit
            }
        }
        return TermRecall(found: found, expected: total, missed: missed)
    }

    /// Số lần mỗi thuật ngữ xuất hiện trong `words`, khớp dài trước, không chồng nhau.
    static func counts(of terms: [(term: String, words: [String])], in words: [String]) -> [String: Int] {
        var used = [Bool](repeating: false, count: words.count)
        var result: [String: Int] = [:]
        for (term, pattern) in terms where pattern.count <= words.count {
            var start = 0
            while start + pattern.count <= words.count {
                let range = start..<(start + pattern.count)
                if Array(words[range]) == pattern, !used[range].contains(true) {
                    for index in range {
                        used[index] = true
                    }
                    result[term, default: 0] += 1
                    start += pattern.count
                } else {
                    start += 1
                }
            }
        }
        return result
    }
}

/// Trung vị và p95 (hạng gần nhất) của một dãy số đo.
public struct LatencySummary: Sendable, Hashable, Codable {
    public var count: Int
    public var median: Double
    public var p95: Double
    public var max: Double

    public init(count: Int, median: Double, p95: Double, max: Double) {
        self.count = count
        self.median = median
        self.p95 = p95
        self.max = max
    }

    public static func summarize(_ values: [Double]) -> LatencySummary? {
        guard !values.isEmpty else {
            return nil
        }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        let rank = Int((0.95 * Double(sorted.count)).rounded(.up)) - 1
        return LatencySummary(
            count: sorted.count, median: median, p95: sorted[Swift.max(0, rank)], max: sorted[sorted.count - 1])
    }
}
