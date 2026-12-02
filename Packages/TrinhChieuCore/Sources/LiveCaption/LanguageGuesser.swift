import Foundation
import VietText

extension CaptionLanguage {
    /// Ngôn ngữ chưa rõ: bộ chuyển đổi nhận dạng gắn khi dịch vụ không cho nhãn (chế độ tự nhận Anh, Việt của Gemini).
    /// Phiên phụ đề đoán lại bằng ``LanguageGuesser`` trước khi gom câu.
    public static let undetermined = CaptionLanguage(rawValue: "und")
}

/// Đoán một cụm lời gốc là tiếng Việt hay tiếng Anh, không dùng mô hình, không gọi mạng (đặc tả TP.3b mục 3.2).
///
/// Căn cứ, theo từng từ:
/// - Có dấu tiếng Việt (gồm "đ"): nghiêng hẳn về tiếng Việt. Tên riêng phiên âm có gạch nối ("Giê-ru-sa-lem") cũng
///   có dấu nên vẫn tính là tiếng Việt.
/// - Từ chức năng thường gặp của mỗi tiếng (danh sách cố định trong mã, đã bỏ các từ hai tiếng cùng dùng như "to",
///   "do", "an").
/// - Âm tiết không thể là tiếng Việt: có chữ f, j, w, z; phụ âm đầu ghép lạ ("str", "bl", "sh"); phụ âm cuối ngoài
///   c, ch, m, n, ng, nh, p, t ("-ed", "-th", "-rd"); hai cụm nguyên âm trong một từ không gạch nối ("love", "amen").
public enum LanguageGuesser {
    /// Điểm của hai tiếng cho một cụm.
    public struct Scores: Sendable, Hashable {
        public var vietnamese: Double
        public var english: Double
        /// Số từ có chữ cái.
        public var words: Int
    }

    /// Đoán `vi` hay `en` cho một cụm. Không đủ căn cứ (cụm ngắn, toàn tên riêng, số): trả `previous` nếu nó nằm
    /// trong `among`, không thì `nil`. `among` chỉ có một tiếng thì trả tiếng đó.
    public static func guess(
        _ text: String, among languages: [CaptionLanguage], previous: CaptionLanguage?
    ) -> CaptionLanguage? {
        let supported = languages.filter { $0 == .vietnamese || $0 == .english }
        if languages.count == 1 { return languages[0] }
        guard !supported.isEmpty else { return previous.flatMap { languages.contains($0) ? $0 : nil } }
        let fallback = previous.flatMap { languages.contains($0) ? $0 : nil }
        guard let winner = decisive(scores(text)), supported.contains(winner) else { return fallback }
        return winner
    }

    /// Điểm của cụm.
    public static func scores(_ text: String) -> Scores {
        var result = Scores(vietnamese: 0, english: 0, words: 0)
        for raw in text.split(whereSeparator: \.isWhitespace) {
            let word = trimmed(raw.lowercased())
            guard word.contains(where: \.isLetter) else { continue }
            result.words += 1
            let folded = VietText.fold(word)
            if folded != word {
                // Có dấu tiếng Việt hoặc "đ".
                result.vietnamese += 2
                continue
            }
            if vietnameseWords.contains(word) {
                result.vietnamese += 1.5
            } else if englishWords.contains(word) {
                result.english += 1.5
            } else if !word.split(separator: "-").allSatisfy({ isVietnameseSyllable($0) }) {
                result.english += 1
            }
        }
        return result
    }

    /// Tiếng thắng khi đủ căn cứ: điểm cao nhất từ 2 trở lên và hơn tiếng kia từ 1,5 trở lên.
    static func decisive(_ scores: Scores) -> CaptionLanguage? {
        let (winner, high, low): (CaptionLanguage, Double, Double) =
            scores.vietnamese >= scores.english
            ? (.vietnamese, scores.vietnamese, scores.english) : (.english, scores.english, scores.vietnamese)
        guard high >= 2, high - low >= 1.5 else { return nil }
        return winner
    }

    /// Áp đảo: cụm từ 6 từ, điểm thắng từ 4 và gấp ba điểm thua.
    static func overwhelming(_ scores: Scores) -> CaptionLanguage? {
        guard scores.words >= 6, let winner = decisive(scores) else { return nil }
        let high = max(scores.vietnamese, scores.english)
        let low = min(scores.vietnamese, scores.english)
        return high >= 4 && high >= 3 * low ? winner : nil
    }

    /// Gán ngôn ngữ cho dòng cụm liên tiếp, chống giật: đổi tiếng chỉ có hiệu lực khi hai cụm liên tiếp cùng đoán ra
    /// tiếng mới, hoặc một cụm từ 6 từ có điểm áp đảo. Cụm không đủ căn cứ giữ tiếng hiện tại.
    public struct Tracker: Sendable {
        public let languages: [CaptionLanguage]
        public private(set) var current: CaptionLanguage?
        private var pending: CaptionLanguage?

        /// - Parameter initial: tiếng mặc định trước khi có cụm đủ căn cứ.
        public init(languages: [CaptionLanguage], initial: CaptionLanguage? = nil) {
            self.languages = languages
            self.current = initial
        }

        /// Tiếng của cụm `text`; `nil` khi chưa từng có căn cứ và không có tiếng mặc định.
        public mutating func assign(_ text: String) -> CaptionLanguage? {
            if languages.count == 1 {
                current = languages[0]
                return current
            }
            let scores = LanguageGuesser.scores(text)
            guard let guess = LanguageGuesser.decisive(scores), languages.contains(guess) else { return current }
            guard let now = current else {
                current = guess
                pending = nil
                return guess
            }
            if guess == now {
                pending = nil
                return now
            }
            if pending == guess || LanguageGuesser.overwhelming(scores) == guess {
                current = guess
                pending = nil
                return guess
            }
            pending = guess
            return now
        }

        /// Quên tiếng đang chờ đổi (đặt lại phiên).
        public mutating func reset(to language: CaptionLanguage? = nil) {
            current = language
            pending = nil
        }
    }

    // MARK: - Chính tả

    /// Bỏ dấu câu đầu cuối, giữ gạch nối và nháy đơn giữa từ.
    static func trimmed(_ word: String) -> String {
        let marks = CharacterSet.punctuationCharacters.union(.symbols)
        return word.trimmingCharacters(in: marks)
    }

    static let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y"]
    /// Phụ âm đầu có thể có của âm tiết tiếng Việt (viết không dấu).
    static let onsets: Set<String> = [
        "", "b", "c", "ch", "d", "g", "gh", "h", "k", "kh", "l", "m", "n", "ng", "ngh", "nh", "p", "ph", "q", "r", "s",
        "t", "th", "tr", "v", "x",
    ]
    /// Phụ âm cuối có thể có.
    static let codas: Set<String> = ["", "c", "ch", "m", "n", "ng", "nh", "p", "t"]

    /// Một âm tiết viết bằng chữ Latin không dấu có thể là tiếng Việt không. Chữ số và chữ ngoài a–z coi là có thể.
    static func isVietnameseSyllable(_ syllable: Substring) -> Bool {
        let letters = Array(syllable.filter(\.isLetter))
        guard !letters.isEmpty else { return true }
        guard letters.allSatisfy({ $0.isASCII }) else { return true }
        if letters.contains(where: { "fjwz".contains($0) }) { return false }
        var index = 0
        var onset = ""
        while index < letters.count, !vowels.contains(letters[index]) {
            onset.append(letters[index])
            index += 1
        }
        // "qu", "gi": nguyên âm thứ nhất thuộc phụ âm đầu.
        guard onsets.contains(onset) else { return false }
        var nucleus = 0
        while index < letters.count, vowels.contains(letters[index]) {
            nucleus += 1
            index += 1
        }
        guard nucleus > 0, nucleus <= 3 else { return nucleus == 0 && onset.isEmpty }
        var coda = ""
        while index < letters.count, !vowels.contains(letters[index]) {
            coda.append(letters[index])
            index += 1
        }
        // Còn nguyên âm sau phụ âm cuối: hai âm tiết trong một từ.
        guard index == letters.count else { return false }
        return codas.contains(coda)
    }

    /// Từ chức năng tiếng Việt viết không dấu (từ có dấu đã tính riêng).
    static let vietnameseWords: Set<String> = Set([
        "anh", "em", "con", "cho", "khi", "tin", "ta", "ai", "nay", "sao", "xin", "theo", "vui", "mai", "nhau", "hay",
        "hai", "ba", "bao", "nhanh", "lam", "thi", "va", "la", "ma", "nha", "chi", "toi", "minh", "chung", "cung",
        "rang", "nhung", "neu", "hoac", "nen", "trong", "ngoai", "tren", "sau", "truoc", "voi", "tai", "qua", "vao",
        "ra", "len", "xuong", "mot", "nam", "sinh", "thanh", "kinh", "hoi", "khong", "chua", "rat", "nhieu", "tinh",
        "yeu", "thuong", "cau", "nguyen", "ban", "nhan", "danh", "sang", "chieu", "tuan", "thang", "nhom", "giang",
        "thien", "dang", "duc", "ngai", "nguoi", "gian", "song", "dau", "lai", "vinh", "hien", "thay",
        "trai", "tim", "cha", "linh", "phuoc", "an", "binh", "sach", "doan", "chuong", "the", "xem", "nghe", "noi",
        "tay", "chan", "manh", "phai", "nhin", "tieng", "moi", "luon", "cuoc", "doi", "thoi", "kia", "nao", "gi",
    ]).subtracting(englishOnly)

    /// Từ chức năng tiếng Anh thường gặp.
    static let englishWords: Set<String> = [
        "the", "and", "of", "is", "that", "it", "for", "you", "we", "he", "his", "with", "be", "are", "was", "not",
        "this", "have", "all", "but", "they", "from", "my", "our", "will", "us", "your", "who", "what", "so", "on",
        "at", "by", "or", "if", "when", "there", "their", "them", "him", "her", "she", "has", "had", "were", "been",
        "would", "could", "should", "can", "may", "into", "out", "up", "about", "which", "one", "no", "yes", "in",
        "does", "did", "how", "why", "where", "because", "than", "then", "now", "more", "most", "some", "any",
        "every", "very", "just", "also", "only", "even", "over", "after", "before", "through", "under", "these",
        "those", "here", "let", "me", "i", "i'm", "it's", "don't", "we're", "you're", "lord", "god", "jesus",
        "christ", "holy", "spirit", "church", "pray", "prayer", "amen", "bless", "blessed", "love", "grace",
        "faith", "hope", "peace", "joy", "heart", "word", "words", "life", "today", "people", "brothers",
        "sisters", "friends", "welcome", "thank", "thanks", "father", "son", "king", "kingdom", "heaven", "earth",
        "world", "come", "came", "go", "went", "know", "knew", "said", "say", "says", "see", "saw", "give", "gave",
        "take", "took", "make", "made", "like", "want", "need", "good", "great", "new", "first", "last", "many",
        "much", "own", "other", "each", "both", "such", "well", "way", "day", "days", "time", "shall", "unto",
        "upon", "thy", "thou", "thee", "hath", "saith", "verse", "chapter", "book", "read", "open", "please",
        "together", "everyone", "everything", "something", "nothing", "never", "always", "again", "still",
        "being", "become", "while", "until", "against", "among", "within", "without", "toward",
    ]

    /// Từ chỉ coi là tiếng Anh dù viết giống âm tiết tiếng Việt không dấu.
    static let englishOnly: Set<String> = ["the", "can", "son", "man", "in", "on", "an", "to", "do", "me", "he"]
}
