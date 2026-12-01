import Foundation

/// Tách một câu dài thành các dòng không vượt ngân sách ký tự.
///
/// - Không bao giờ tách giữa một tên riêng có gạch nối ("Giê-ru-sa-lem" là một từ) hay giữa một mục của bảng thuật
///   ngữ dịch ("Đức Chúa Jêsus Christ").
/// - Dùng ít dòng nhất có thể. Trong số đó chọn cách ngắt cân nhất trên cả câu (quy hoạch động, cực tiểu tổng bình
///   phương độ lệch so với độ dài trung bình), có thưởng cho chỗ ngắt sau dấu câu và, tiếng Việt, trước từ nối
///   ("và", "nhưng", "vì", "để", "mà", "thì", "là", "của", "trong"…) hay giới từ ("với", "cho", "ở"…).
/// - Không tìm được cách nào vừa ngân sách (một mục thuật ngữ dài hơn ngân sách) thì cụm không tách được ấy đứng
///   riêng một dòng, dài hơn ngân sách.
struct CaptionLineSplitter: Sendable {
    var budget: Int
    var glossary: Glossary {
        didSet { matchers = Self.matchers(for: glossary) }
    }
    /// Bảng thuật ngữ đã tính sẵn cho tiếng Việt và tiếng Anh; tiếng khác tính mỗi lần.
    private var matchers: [CaptionLanguage: GlossaryMatcher]

    init(budget: Int, glossary: Glossary) {
        self.budget = budget
        self.glossary = glossary
        self.matchers = Self.matchers(for: glossary)
    }

    static func matchers(for glossary: Glossary) -> [CaptionLanguage: GlossaryMatcher] {
        [
            .vietnamese: GlossaryMatcher(glossary, language: .vietnamese),
            .english: GlossaryMatcher(glossary, language: .english),
        ]
    }

    func matcher(_ language: CaptionLanguage) -> GlossaryMatcher {
        matchers[language] ?? GlossaryMatcher(glossary, language: language)
    }

    /// Từ nối: ngắt trước các từ này tự nhiên nhất.
    static let vietnameseConnectives: Set<String> = [
        "và", "nhưng", "vì", "để", "mà", "thì", "là", "của", "trong", "rằng", "nếu", "hoặc", "hay", "nên",
    ]
    /// Giới từ: ngắt trước được, kém từ nối một bậc.
    static let vietnamesePrepositions: Set<String> = [
        "với", "cho", "tại", "ở", "về", "từ", "đến", "qua", "trên", "dưới", "bởi", "như", "sau", "trước", "vào", "ra",
    ]
    static let sentencePunctuation: Set<Character> = [",", ".", ";", ":", "!", "?", "…", ")", "\u{201D}"]

    /// Điểm thưởng tính bằng bình phương số ký tự lệch: sau dấu câu đáng 14 ký tự lệch, trước từ nối 10, trước giới
    /// từ 7.
    static let punctuationBonus = 196.0
    static let connectiveBonus = 100.0
    static let prepositionBonus = 49.0

    func split(_ text: String, language: CaptionLanguage) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = TextWords.split(trimmed)
        guard budget > 0, trimmed.count > budget, words.count > 1 else { return trimmed.isEmpty ? [] : [trimmed] }

        let breaks = allowedBreaks(in: words, language: language)
        // Chỗ có thể bắt đầu hoặc kết thúc một dòng, tăng dần.
        let stops = [0] + breaks + [words.count]
        var prefix = [0]
        for word in words { prefix.append(prefix[prefix.count - 1] + word.text.count) }
        func length(_ from: Int, _ to: Int) -> Int { prefix[to] - prefix[from] + max(0, to - from - 1) }

        let total = length(0, words.count)
        let bonuses = stops.map { stop in
            stop > 0 && stop < words.count ? bonus(before: stop, words: words, language: language) : 0
        }
        // Đoạn [a, b) không có chỗ ngắt nào bên trong thì luôn được dùng, kể cả khi dài hơn ngân sách.
        func fits(_ a: Int, _ b: Int) -> Bool { b - a == 1 || length(stops[a], stops[b]) <= budget }

        let minimum = (total + budget - 1) / budget
        for lineCount in minimum...max(minimum, stops.count - 1) {
            if let cuts = bestCuts(
                lines: lineCount, stops: stops, total: total, length: length, bonuses: bonuses, fits: fits)
            {
                return zip(cuts, cuts.dropFirst()).map { join(words[$0..<$1]) }
            }
        }
        return [trimmed]
    }

    /// Các chỗ ngắt được phép, tăng dần: vị trí `p` là ngắt trước từ thứ `p`, không bao giờ nằm trong một mục bảng
    /// thuật ngữ nhiều từ. Bộ gom câu (``SentenceAssembler``) dùng chung để cắt câu quá dài.
    func allowedBreaks(in words: [TextWord], language: CaptionLanguage) -> [Int] {
        guard words.count > 1 else { return [] }
        var blocked = Set<Int>()
        for span in matcher(language).spans(in: words) where span.words.count > 1 {
            for position in (span.words.lowerBound + 1)..<span.words.upperBound { blocked.insert(position) }
        }
        return (1..<words.count).filter { !blocked.contains($0) }
    }

    /// Các chỗ ngắt (kể cả 0 và cuối câu) cho đúng `lines` dòng, cực tiểu tổng bình phương độ lệch trừ điểm thưởng.
    private func bestCuts(
        lines: Int, stops: [Int], total: Int, length: (Int, Int) -> Int, bonuses: [Double], fits: (Int, Int) -> Bool
    ) -> [Int]? {
        let target = Double(total) / Double(lines)
        let last = stops.count - 1
        // cost[j][b]: chi phí tốt nhất để `j` dòng phủ từ đầu tới chỗ ngắt thứ `b`; from[j][b]: chỗ ngắt trước đó.
        var cost = Array(repeating: Array(repeating: Double.infinity, count: stops.count), count: lines + 1)
        var from = Array(repeating: Array(repeating: -1, count: stops.count), count: lines + 1)
        cost[0][0] = 0
        for line in 1...lines {
            for end in 1...last {
                for start in 0..<end where cost[line - 1][start] < .infinity && fits(start, end) {
                    let deviation = Double(length(stops[start], stops[end])) - target
                    let value = cost[line - 1][start] + deviation * deviation - bonuses[end]
                    if value < cost[line][end] {
                        cost[line][end] = value
                        from[line][end] = start
                    }
                }
            }
        }
        guard cost[lines][last] < .infinity else { return nil }
        var cuts = [stops[last]]
        var index = last
        for line in stride(from: lines, to: 0, by: -1) {
            index = from[line][index]
            cuts.append(stops[index])
        }
        return cuts.reversed()
    }

    /// Điểm thưởng cho chỗ ngắt trước từ `position`: lớn hơn 0 là ranh giới cụm (sau dấu câu, trước từ nối hay
    /// giới từ).
    func bonus(before position: Int, words: [TextWord], language: CaptionLanguage) -> Double {
        if let last = words[position - 1].text.last, Self.sentencePunctuation.contains(last) {
            return Self.punctuationBonus
        }
        guard language == .vietnamese else { return 0 }
        let next = words[position].text.lowercased()
        if Self.vietnameseConnectives.contains(next) { return Self.connectiveBonus }
        if Self.vietnamesePrepositions.contains(next) { return Self.prepositionBonus }
        return 0
    }

    private func join(_ words: ArraySlice<TextWord>) -> String {
        words.map(\.text).joined(separator: " ")
    }
}
