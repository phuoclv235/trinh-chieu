import Foundation

/// Đoán một cụm lời gốc là tiếng Việt hay tiếng Anh (TP.3b), cho bộ nhận dạng không gắn nhãn ngôn ngữ.
///
/// Căn cứ, không mô hình, không gọi mạng:
/// - Chữ có dấu tiếng Việt (Latin mở rộng U+00C0–U+1EFF, kể cả "đ"): căn cứ mạnh cho tiếng Việt.
/// - Từ chức năng thường gặp của mỗi tiếng (danh sách cố định trong mã).
/// - Từ không thể là âm tiết tiếng Việt: có chữ f, j, w, z; phụ âm đầu ghép kiểu "str", "bl"; phụ âm cuối ngoài
///   c, ch, m, n, ng, nh, p, t ("-ed", "-th", "-s").
///
/// Không đủ căn cứ (cụm ngắn, toàn tên riêng, số) thì giữ ngôn ngữ của cụm trước.
public enum LanguageGuesser {
    /// Điểm của mỗi tiếng cho một cụm.
    public struct Score: Sendable, Hashable {
        public var vietnamese: Double
        public var english: Double
        /// Số từ có chữ cái.
        public var words: Int

        public init(vietnamese: Double = 0, english: Double = 0, words: Int = 0) {
            self.vietnamese = vietnamese
            self.english = english
            self.words = words
        }
    }

    /// Điểm tối thiểu của tiếng thắng để coi là đủ căn cứ.
    static let minimumEvidence = 2.0
    /// Tiếng thắng phải hơn tiếng kia ít nhất chừng này.
    static let minimumMargin = 1.0

    /// Đoán `vi` hay `en` cho `text`, chỉ trong `among`; không đủ căn cứ thì trả `previous` (có thể `nil`).
    public static func guess(
        _ text: String, among languages: [CaptionLanguage], previous: CaptionLanguage?
    ) -> CaptionLanguage? {
        let candidates = languages.filter { $0 == .vietnamese || $0 == .english }
        if languages.count == 1, let only = languages.first { return only }
        guard !candidates.isEmpty else { return previous }
        let score = score(text)
        let isVietnamese = score.vietnamese >= score.english
        let winner: CaptionLanguage = isVietnamese ? .vietnamese : .english
        let best = max(score.vietnamese, score.english)
        let other = min(score.vietnamese, score.english)
        guard best >= minimumEvidence, best - other >= minimumMargin, candidates.contains(winner) else {
            return previous
        }
        return winner
    }

    /// Điểm thô của từng tiếng.
    public static func score(_ text: String) -> Score {
        var score = Score()
        for piece in text.split(whereSeparator: \.isWhitespace).prefix(maxWords) {
            let word = letters(of: piece)
            guard !word.isEmpty else { continue }
            score.words += 1
            let lower = word.lowercased()
            // Tên có gạch nối ("Áp-ra-ham"): xét từng âm tiết.
            let syllables = piece.split(separator: "-").map { letters(of: $0).lowercased() }
            if syllables.contains(where: hasVietnameseMark) {
                score.vietnamese += 2
                if vietnameseFunctionWords.contains(lower) { score.vietnamese += 1 }
                continue
            }
            if englishFunctionWords.contains(lower) {
                score.english += 2
            } else if vietnameseFunctionWords.contains(lower) {
                score.vietnamese += 1
            } else if !isPossibleVietnameseSyllable(lower) {
                score.english += 1
            }
        }
        return score
    }

    /// Chỉ xét chừng này từ đầu của một cụm (cụm phụ đề ngắn hơn nhiều).
    static let maxWords = 64

    /// Phần chữ cái của một từ; tên có gạch nối ("Giê-ru-sa-lem") xét từng âm tiết qua chữ đầu có dấu.
    private static func letters(of piece: Substring) -> String {
        String(String.UnicodeScalarView(piece.unicodeScalars.filter { CharacterSet.letters.contains($0) }))
    }

    /// Chữ chỉ tiếng Việt có: đ, ă, â, ê, ô, ơ, ư (và chữ hoa), cùng khối dấu tiếng Việt U+1EA0...U+1EF9.
    static let vietnameseOnlyScalars: Set<UInt32> = [
        0x0110, 0x0111, 0x0102, 0x0103, 0x00C2, 0x00E2, 0x00CA, 0x00EA, 0x00D4, 0x00F4, 0x01A0, 0x01A1, 0x01AF, 0x01B0,
    ]

    /// Từ mang dấu tiếng Việt. Chữ riêng của tiếng Việt luôn tính; dấu chung với tiếng khác (é, à, ã...) chỉ tính khi
    /// bỏ dấu đi từ vẫn là một âm tiết tiếng Việt được ("là" có, "café" không).
    static func hasVietnameseMark(_ word: String) -> Bool {
        let scalars = word.unicodeScalars
        let vietnameseOnly = scalars.contains { scalar in
            vietnameseOnlyScalars.contains(scalar.value) || (0x1EA0...0x1EF9).contains(scalar.value)
        }
        if vietnameseOnly {
            return true
        }
        guard scalars.contains(where: { (0x00C0...0x024F).contains($0.value) }) else {
            return false
        }
        let bare = word.folding(options: .diacriticInsensitive, locale: nil)
        return isPossibleVietnameseSyllable(bare)
    }

    static let vietnameseInitials: [String] = [
        "ngh", "ng", "nh", "ch", "tr", "th", "ph", "kh", "gh", "gi", "qu", "b", "c", "d", "g", "h", "k", "l", "m", "n",
        "p", "r", "s", "t", "v", "x",
    ]
    static let vietnameseFinals: [String] = ["ng", "nh", "ch", "c", "m", "n", "p", "t"]
    static let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y"]

    /// Chữ thường không dấu có thể là một âm tiết tiếng Việt viết không dấu: phụ âm đầu hợp lệ, nguyên âm, phụ âm
    /// cuối hợp lệ, không có f, j, w, z.
    static func isPossibleVietnameseSyllable(_ word: String) -> Bool {
        guard word.allSatisfy({ $0.isASCII && $0.isLetter }), word.count <= 7 else { return false }
        if word.contains(where: { "fjwz".contains($0) }) { return false }
        var rest = Substring(word)
        if let initial = vietnameseInitials.first(where: { rest.hasPrefix($0) }) {
            rest = rest.dropFirst(initial.count)
        }
        if let final = vietnameseFinals.first(where: { rest.hasSuffix($0) }) {
            rest = rest.dropLast(final.count)
        }
        // Phần giữa: một đến ba nguyên âm.
        return !rest.isEmpty && rest.count <= 3 && rest.allSatisfy { vowels.contains($0) }
    }

    /// Khoảng 150 từ chức năng tiếng Việt thường gặp trong lời giảng, thông báo, cầu nguyện.
    static let vietnameseFunctionWords: Set<String> = [
        "và", "là", "của", "có", "không", "những", "các", "một", "người", "trong", "cho", "với", "được", "đã", "sẽ",
        "đang", "này", "đó", "kia", "ấy", "khi", "thì", "mà", "nhưng", "vì", "nên", "để", "rằng", "nếu", "hay",
        "hoặc", "cũng", "đều", "rất", "lắm", "quá", "hơn", "nhất", "chúng", "ta", "tôi", "mình", "anh", "chị", "em",
        "ông", "bà", "họ", "nó", "ai", "gì", "nào", "sao", "đâu", "bao", "nhiêu", "ở", "tại", "từ", "đến", "tới",
        "ra", "vào", "lên", "xuống", "qua", "lại", "đi", "về", "theo", "trên", "dưới", "trước", "sau", "giữa",
        "ngoài", "bên", "cùng", "nhau", "hãy", "xin", "đừng", "chớ", "phải", "cần", "muốn", "biết", "nói", "làm",
        "thấy", "nghe", "đọc", "mở", "ngày", "hôm", "nay", "mai", "giờ", "lúc", "bây", "còn", "vẫn", "chỉ", "mới",
        "luôn", "thường", "hết", "mọi", "cả", "tất", "nhiều", "ít", "thật", "như", "thế", "vậy", "bởi", "do",
        "nhờ", "ngay", "vừa", "rồi", "chưa", "đây", "kìa", "ơi", "nhé", "nha", "ạ", "vâng", "dạ", "thưa", "con",
        "cha", "mẹ", "bạn", "điều", "việc", "sự", "cách", "lời", "đời", "chúa", "đức", "trời", "thánh", "hội",
        "kinh", "lạy", "cầu", "nguyện", "tin", "yêu", "thương", "sống", "chết", "ban", "nhận",
        "đoạn", "câu", "sách",
    ]

    /// Khoảng 150 từ chức năng tiếng Anh thường gặp.
    static let englishFunctionWords: Set<String> = [
        "the", "a", "an", "and", "or", "but", "of", "to", "in", "on", "at", "for", "with", "from", "by", "about",
        "as", "into", "through", "over", "after", "before", "under", "between", "out", "up", "down", "off", "is",
        "are", "was", "were", "be", "been", "being", "am", "do", "does", "did", "have", "has", "had", "will",
        "would", "shall", "should", "can", "could", "may", "might", "must", "not", "no", "yes", "this", "that",
        "these", "those", "there", "here", "where", "when", "what", "which", "who", "whom", "whose", "why", "how",
        "i", "me", "my", "mine", "you", "your", "yours", "he", "him", "his", "she", "her", "hers", "it", "its",
        "we", "us", "our", "ours", "they", "them", "their", "theirs", "all", "any", "each", "every", "some",
        "many", "much", "more", "most", "other", "such", "only", "own", "same", "so", "than", "too", "very",
        "just", "now", "then", "also", "again", "still", "even", "if", "because", "while", "until", "unless",
        "let", "lord", "god", "jesus", "christ", "church", "pray", "prayer", "please", "today", "thank",
        "thanks", "brothers", "sisters", "everyone", "verse", "chapter", "book", "read", "open", "says",
        "said", "know", "come", "go", "see", "love", "life", "people", "word", "words", "himself",
    ]
}

/// Theo dõi ngôn ngữ của một luồng lời gốc không gắn nhãn, chống giật (TP.3b mục 3.2): đổi ngôn ngữ chỉ có hiệu lực
/// khi hai cụm liên tiếp cùng đoán ra tiếng mới, hoặc một cụm từ ``decisiveWords`` từ trở lên có điểm áp đảo.
public struct LanguageTracker: Sendable {
    public static let decisiveWords = 6

    public private(set) var current: CaptionLanguage?
    private var pending: CaptionLanguage?
    private let languages: [CaptionLanguage]

    public init(languages: [CaptionLanguage] = [.vietnamese, .english], initial: CaptionLanguage? = nil) {
        self.languages = languages
        self.current = initial
    }

    /// Ngôn ngữ gắn cho cụm `text`; `nil` khi chưa từng có căn cứ.
    public mutating func label(_ text: String) -> CaptionLanguage? {
        guard let guessed = LanguageGuesser.guess(text, among: languages, previous: nil) else {
            pending = nil
            return current
        }
        guard let known = current, guessed != known else {
            current = guessed
            pending = nil
            return guessed
        }
        let score = LanguageGuesser.score(text)
        let (winner, loser) =
            guessed == .vietnamese ? (score.vietnamese, score.english) : (score.english, score.vietnamese)
        if pending == guessed || (score.words >= Self.decisiveWords && winner >= 3 * max(loser, 1)) {
            current = guessed
            pending = nil
            return guessed
        }
        pending = guessed
        return known
    }
}
