import Foundation
import Scripture

/// Chỉ mục cặp từ liền nhau của một bản dịch, trong bộ nhớ: nhận ra câu Kinh Thánh khi người giảng đọc nguyên văn mà
/// không nói địa chỉ. Dựng một lần ở nền, sau đó chỉ đọc; không ghi tệp nào.
///
/// Không dùng FTS5 của `LibraryIndex`: truy vấn ghép AND theo tiền tố nên một từ chép sai là trượt, và không xét thứ
/// tự từ (đặc tả TA.1 mục 4.1).
public struct VerseQuoteIndex: Sendable {
    public struct Limits: Sendable, Hashable {
        /// Cặp từ có mặt ở nhiều câu hơn mức này không dùng để tìm ứng viên.
        public var maxDocumentFrequency = 300
        public var maxCandidates = 6
        /// Câu ngắn hơn không gợi ý theo đường dò lời.
        public var minVerseWords = 5
        /// Câu dài bất thường (tệp hỏng) cắt ở đây.
        public var maxVerseWords = 400
        /// Ứng viên phải chung ít nhất chừng này cặp từ với lời nói.
        public var minSharedPairs = 3
        /// Chỉ xét chừng này từ cuối của cửa sổ.
        public var maxWindowWords = 64

        public init() {}

        /// Kẹp mọi số về khoảng hợp lệ.
        public var validated: Limits {
            var limits = self
            limits.maxDocumentFrequency = min(max(maxDocumentFrequency, 1), 65_535)
            limits.maxCandidates = min(max(maxCandidates, 1), 50)
            limits.minVerseWords = min(max(minVerseWords, 2), 50)
            limits.maxVerseWords = min(max(maxVerseWords, limits.minVerseWords), 2_000)
            limits.minSharedPairs = min(max(minSharedPairs, 1), 20)
            limits.maxWindowWords = min(max(maxWindowWords, 2), 256)
            return limits
        }
    }

    public struct Entry: Sendable, Hashable, Codable {
        /// Mã sách OSIS.
        public var book: String
        public var chapter: Int
        public var verse: Int

        public init(book: String, chapter: Int, verse: Int) {
            self.book = book
            self.chapter = chapter
            self.verse = verse
        }
    }

    public struct Match: Sendable, Hashable {
        public var entry: Entry
        /// Độ dài chuỗi con chung dài nhất theo thứ tự giữa lời nói và câu.
        public var matchedWords: Int
        /// `matchedWords` chia số từ của đoạn lời nói từ từ khớp đầu tới từ khớp cuối.
        public var precision: Double
        /// `matchedWords` chia số từ của câu.
        public var coverage: Double
        /// Tổng ln(tổng số câu / số câu chứa cặp từ) của các cặp từ khớp.
        public var distinctiveness: Double
        /// Số từ khớp nằm trong câu nói mới nhất.
        public var newWords: Int

        /// Điểm để xếp thứ tự và tính độ cách biệt giữa hai ứng viên.
        public var score: Double { distinctiveness * precision * (0.5 + 0.5 * coverage) }
    }

    public let limits: Limits
    public let language: CaptionLanguage
    private let entries: [Entry]
    /// Vị trí bắt đầu của từng câu trong `words`; thêm một phần tử cuối là `words.count`.
    private let starts: [Int32]
    private let words: [UInt16]
    private let vocabulary: [String: UInt16]
    /// Cặp từ (từ trước nhân 65 536 cộng từ sau), đã sắp xếp, không trùng.
    private let pairKeys: [UInt32]
    /// Vị trí bắt đầu danh sách câu của từng cặp trong `pairVerses`; thêm một phần tử cuối.
    private let pairStarts: [Int32]
    private let pairVerses: [UInt16]

    /// nil khi không có câu nào dùng được, quá 65 535 câu hoặc quá 65 535 từ khác nhau (bản dịch hỏng hay không
    /// phải Kinh Thánh).
    public init?<S: Sequence>(verses: S, language: CaptionLanguage, limits: Limits = .init())
    where S.Element == Verse {
        let limits = limits.validated
        var entries: [Entry] = []
        var seen = Set<Entry>()
        var starts: [Int32] = [0]
        var words: [UInt16] = []
        var vocabulary: [String: UInt16] = [:]
        var pairs: [UInt64] = []
        for verse in verses {
            guard !verse.book.isEmpty, verse.chapter >= 1, verse.verse >= 1 else { continue }
            let entry = Entry(book: verse.book, chapter: verse.chapter, verse: verse.verse)
            guard !seen.contains(entry) else { continue }
            let keys = Self.keys(verse.text, limit: limits.maxVerseWords)
            guard keys.count >= limits.minVerseWords else { continue }
            guard entries.count < 65_535 else { return nil }
            var ids: [UInt16] = []
            ids.reserveCapacity(keys.count)
            for key in keys {
                if let id = vocabulary[key] {
                    ids.append(id)
                } else {
                    guard vocabulary.count < 65_535 else { return nil }
                    let id = UInt16(vocabulary.count)
                    vocabulary[key] = id
                    ids.append(id)
                }
            }
            let index = UInt64(entries.count)
            var verseKeys = Set<UInt32>()
            for position in 0..<(ids.count - 1) {
                let pair = UInt32(ids[position]) << 16 | UInt32(ids[position + 1])
                if verseKeys.insert(pair).inserted {
                    pairs.append(UInt64(pair) << 16 | index)
                }
            }
            seen.insert(entry)
            entries.append(entry)
            words.append(contentsOf: ids)
            starts.append(Int32(words.count))
        }
        guard !entries.isEmpty else { return nil }
        pairs.sort()
        var pairKeys: [UInt32] = []
        var pairStarts: [Int32] = []
        var pairVerses: [UInt16] = []
        pairVerses.reserveCapacity(pairs.count)
        for item in pairs {
            let key = UInt32(truncatingIfNeeded: item >> 16)
            if pairKeys.last != key {
                pairKeys.append(key)
                pairStarts.append(Int32(pairVerses.count))
            }
            pairVerses.append(UInt16(truncatingIfNeeded: item))
        }
        pairStarts.append(Int32(pairVerses.count))
        self.limits = limits
        self.language = language
        self.entries = entries
        self.starts = starts
        self.words = words
        self.vocabulary = vocabulary
        self.pairKeys = pairKeys
        self.pairStarts = pairStarts
        self.pairVerses = pairVerses
    }

    /// Khoá từ của chữ, bỏ từ rỗng (dấu câu), tối đa `limit` từ.
    static func keys(_ text: String, limit: Int) -> [String] {
        var keys: [String] = []
        for word in TextWords.split(text) where !word.key.isEmpty {
            keys.append(word.key)
            if keys.count >= limit { break }
        }
        return keys
    }

    public var verseCount: Int { entries.count }

    /// Bộ nhớ đang giữ (ước lượng), để test và cảnh báo.
    public var byteCount: Int {
        let index = starts.count * 4 + words.count * 2
        let arrays = index + pairKeys.count * 4 + pairStarts.count * 4 + pairVerses.count * 2
        let entryBytes = entries.count * (MemoryLayout<Entry>.stride + 8)
        let vocabularyBytes = vocabulary.reduce(0) { $0 + $1.key.utf8.count + 40 }
        return arrays + entryBytes + vocabularyBytes
    }

    /// Câu có địa chỉ `entry` có trong chỉ mục.
    public func contains(_ entry: Entry) -> Bool {
        entries.contains(entry)
    }

    /// Các câu khớp với lời nói, điểm cao trước, tối đa `limits.maxCandidates`.
    ///
    /// - Parameters:
    ///   - window: khoá các từ gần nhất (``TextWords``), cũ trước mới sau.
    ///   - newCount: số từ cuối của `window` thuộc câu nói mới nhất; ứng viên có dưới 2 từ khớp ở phần này bị bỏ.
    public func matches(window: [String], newCount: Int) -> [Match] {
        let recent = window.suffix(limits.maxWindowWords)
        guard recent.count >= 2 else { return [] }
        let ids: [Int] = recent.map { key in vocabulary[key].map(Int.init) ?? -1 }
        let firstNew = ids.count - min(max(newCount, 0), ids.count)
        let total = Double(entries.count)

        var scores: [UInt16: (weight: Double, pairs: Int)] = [:]
        var used = Set<UInt32>()
        for position in 0..<(ids.count - 1) {
            let first = ids[position]
            let second = ids[position + 1]
            guard first >= 0, second >= 0 else { continue }
            let pair = UInt32(first) << 16 | UInt32(second)
            guard used.insert(pair).inserted, let slot = slot(of: pair) else { continue }
            let lower = Int(pairStarts[slot])
            let upper = Int(pairStarts[slot + 1])
            let frequency = upper - lower
            guard frequency > 0, frequency <= limits.maxDocumentFrequency else { continue }
            let weight = log(total / Double(frequency))
            for item in lower..<upper {
                let verse = pairVerses[item]
                let current = scores[verse] ?? (0, 0)
                scores[verse] = (current.weight + weight, current.pairs + 1)
            }
        }
        let candidates = scores.filter { $0.value.pairs >= limits.minSharedPairs }
            .sorted { $0.value.weight != $1.value.weight ? $0.value.weight > $1.value.weight : $0.key < $1.key }
            .prefix(limits.maxCandidates)

        var result: [Match] = []
        for (verse, score) in candidates {
            let index = Int(verse)
            let lower = Int(starts[index])
            let upper = Int(starts[index + 1])
            let verseWords = words[lower..<upper].map(Int.init)
            guard let common = Self.longestCommon(ids, verseWords), common.count > 0 else { continue }
            let newWords = common.positions.filter { $0 >= firstNew }.count
            guard newWords >= 2 else { continue }
            let span = common.positions[common.positions.count - 1] - common.positions[0] + 1
            result.append(
                Match(
                    entry: entries[index], matchedWords: common.count,
                    precision: Double(common.count) / Double(max(span, 1)),
                    coverage: Double(common.count) / Double(max(verseWords.count, 1)),
                    distinctiveness: score.weight, newWords: newWords))
        }
        return result.sorted { left, right in
            if left.score != right.score { return left.score > right.score }
            return order(of: left.entry) < order(of: right.entry)
        }
    }

    /// Thứ tự của câu trong bản dịch (thứ tự quy điển khi bản dịch đưa vào theo thứ tự đó).
    private func order(of entry: Entry) -> Int {
        entries.firstIndex(of: entry) ?? Int.max
    }

    private func slot(of pair: UInt32) -> Int? {
        var low = 0
        var high = pairKeys.count
        while low < high {
            let middle = (low + high) / 2
            if pairKeys[middle] < pair {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low < pairKeys.count && pairKeys[low] == pair ? low : nil
    }

    /// Chuỗi con chung dài nhất theo thứ tự; trả số từ khớp và vị trí của chúng trong `spoken`. Từ không có trong
    /// bản dịch (-1) không khớp gì.
    static func longestCommon(_ spoken: [Int], _ verse: [Int]) -> (count: Int, positions: [Int])? {
        let rows = spoken.count
        let columns = verse.count
        guard rows > 0, columns > 0 else { return nil }
        var table = [Int32](repeating: 0, count: (rows + 1) * (columns + 1))
        let width = columns + 1
        for row in 1...rows {
            let word = spoken[row - 1]
            for column in 1...columns {
                let cell = row * width + column
                if word >= 0, word == verse[column - 1] {
                    table[cell] = table[cell - width - 1] + 1
                } else {
                    table[cell] = max(table[cell - width], table[cell - 1])
                }
            }
        }
        var positions: [Int] = []
        var row = rows
        var column = columns
        while row > 0, column > 0 {
            let word = spoken[row - 1]
            if word >= 0, word == verse[column - 1] {
                positions.append(row - 1)
                row -= 1
                column -= 1
            } else if table[(row - 1) * width + column] >= table[row * width + column - 1] {
                row -= 1
            } else {
                column -= 1
            }
        }
        return (positions.count, positions.reversed())
    }
}
