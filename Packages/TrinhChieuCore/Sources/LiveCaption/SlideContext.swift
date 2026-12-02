import CoreModel
import Foundation
import VietText

/// Bối cảnh trang chiếu cho bộ dịch (TP.8): chữ của trang đang chiếu, trang kế, tên mục và ghi chú người giảng.
///
/// Chỉ là tài liệu tham khảo để dịch đúng thuật ngữ, tên riêng và mạch ý; Hệ thống không bao giờ dịch hay hiện chữ
/// của trang mà người giảng không nói. Mọi chữ đã được làm sạch khi tạo: bỏ ký tự điều khiển và ký tự định dạng vô
/// hình, gộp khoảng trắng và xuống dòng thành một dấu cách, cắt theo ``maxCharacters`` (ưu tiên `current`, rồi
/// `notes`, rồi `next`).
public struct SlideContext: Sendable, Hashable {
    /// Tên mục chương trình hoặc tên bài giảng.
    public var itemTitle: String?
    /// Các dòng chữ của trang đang chiếu, theo thứ tự đọc.
    public var current: [String]
    /// Các dòng của trang kế.
    public var next: [String]
    /// Ghi chú người giảng của trang đang chiếu.
    public var notes: String?
    /// Ngôn ngữ của chữ trên trang.
    public var language: CaptionLanguage
    /// Tăng mỗi lần đổi trang (người gọi đặt).
    public var revision: Int

    public static let maxCharacters = 1_200
    public static let maxTitleCharacters = 120

    public init(
        itemTitle: String? = nil, current: [String], next: [String] = [], notes: String? = nil,
        language: CaptionLanguage, revision: Int = 0
    ) {
        var budget = Self.maxCharacters
        func take(_ lines: [String]) -> [String] {
            var kept: [String] = []
            for line in lines.map(Self.clean) where !line.isEmpty {
                guard budget > 0 else { break }
                let piece = line.count <= budget ? line : Self.cut(line, to: budget)
                budget -= piece.count
                kept.append(piece)
            }
            return kept
        }
        self.current = take(current)
        self.notes = take(notes.map { [$0] } ?? []).first
        self.next = take(next)
        let title = itemTitle.map(Self.clean) ?? ""
        self.itemTitle = title.isEmpty ? nil : Self.cut(title, to: Self.maxTitleCharacters)
        self.language = language
        self.revision = revision
    }

    /// Không còn chữ nào để làm bối cảnh.
    public var isEmpty: Bool { current.isEmpty && next.isEmpty && notes == nil }

    /// Số ký tự chữ của trang (không tính nhãn), để thống kê chi phí.
    public var characterCount: Int {
        let lines = current.reduce(0) { $0 + $1.count } + next.reduce(0) { $0 + $1.count }
        return lines + (notes?.count ?? 0) + (itemTitle?.count ?? 0)
    }

    /// Bỏ ký tự điều khiển và ký tự định dạng vô hình (kể cả ký tự đảo chiều chữ), gộp mọi khoảng trắng thành một
    /// dấu cách: một dòng của trang không bao giờ tách được thành nhiều dòng trong lời nhắc.
    static func clean(_ text: String) -> String {
        let scalars = VietText.normalize(text).unicodeScalars.map { scalar -> Unicode.Scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: " "
            default: scalar
            }
        }
        return TextWords.pieces(String(String.UnicodeScalarView(scalars))).joined(separator: " ")
    }

    /// Cắt theo số ký tự, không để khoảng trắng cuối.
    static func cut(_ text: String, to count: Int) -> String {
        String(text.prefix(max(count, 0))).trimmingCharacters(in: .whitespaces)
    }
}

/// Trích bối cảnh từ dãy trang đang chiếu (TP.8). Hàm thuần.
public enum SlideContextExtractor {
    /// Bối cảnh của trang `index` trong `sequence`; `nil` với bài hát (`kind == .song`), Kinh Thánh, media, vị trí
    /// sai và trang không có chữ lẫn ghi chú. Trang kế là trang bật kế tiếp trong cùng dãy.
    public static func context(
        sequence: SlideSequence, index: Int, itemTitle: String?, kind: PresentationKind?, revision: Int = 0
    ) -> SlideContext? {
        switch sequence.source {
        case .scripture, .media: return nil
        case .planItem, .presentation: break
        }
        guard kind != .song, sequence.slides.indices.contains(index) else { return nil }
        let slide = sequence.slides[index].slide
        let current = lines(of: slide)
        let next = sequence.slides[(index + 1)...].first { $0.slide.enabled }.map { lines(of: $0.slide) } ?? []
        let notes = SlideContext.clean(slide.notes)
        let title = itemTitle ?? (sequence.title.isEmpty ? nil : sequence.title)
        let sample = (current + [notes]).joined(separator: " ")
        let language = LanguageGuesser.guess(sample, among: [.vietnamese, .english], previous: nil) ?? .vietnamese
        let context = SlideContext(
            itemTitle: title, current: current, next: next, notes: notes.isEmpty ? nil : notes, language: language,
            revision: revision)
        guard !context.current.isEmpty || context.notes != nil else { return nil }
        return context
    }

    /// Bối cảnh của trang Kinh Thánh `index`: chữ câu đang chiếu (bỏ dòng `//` và phần song ngữ bên dưới), tên đoạn,
    /// và bản tiếng Anh `english` của đúng các câu đó trong ghi chú, để bộ dịch dùng nguyên văn khi người giảng đọc
    /// câu này. `nil` khi vị trí sai hoặc trang không có chữ.
    public static func scripture(
        sequence: SlideSequence, index: Int, english: (reference: String, text: String)?, revision: Int = 0
    ) -> SlideContext? {
        guard sequence.slides.indices.contains(index) else { return nil }
        let all = lines(of: sequence.slides[index].slide)
        let current = Array(all.prefix { $0 != "//" })
        let notes = english.map { english in
            "Bản KJV của \(english.reference), khi người giảng đọc câu này thì dịch đúng nguyên văn: \(english.text)"
        }
        let title = sequence.title.isEmpty ? nil : sequence.title
        let context = SlideContext(
            itemTitle: title, current: current, notes: notes, language: .vietnamese, revision: revision)
        guard !context.current.isEmpty || context.notes != nil else { return nil }
        return context
    }

    /// Các dòng chữ của trang theo thứ tự đọc: ô chữ trên trước, cùng hàng thì trái trước; thẻ chữ động bị bỏ.
    static func lines(of slide: Slide) -> [String] {
        let texts = slide.elements.compactMap { element -> TextElement? in
            if case .text(let text) = element { return text }
            return nil
        }
        let ordered = texts.enumerated().sorted { lhs, rhs in
            let a = lhs.element.frame
            let b = rhs.element.frame
            if abs(a.y - b.y) > 1 { return a.y < b.y }
            if abs(a.x - b.x) > 1 { return a.x < b.x }
            return lhs.offset < rhs.offset
        }
        var result: [String] = []
        for (_, element) in ordered {
            let literal = DynamicText.parse(element.text).map { segment -> String in
                if case .text(let text) = segment { return text }
                return " "
            }.joined()
            for line in literal.split(whereSeparator: \.isNewline) {
                let cleaned = SlideContext.clean(String(line))
                if !cleaned.isEmpty { result.append(cleaned) }
            }
        }
        return result
    }
}

/// Nhận lúc người giảng nói tự do, không theo trang (TP.8 lớp 4).
///
/// Độ gần của một cụm với trang là phần từ mang nghĩa của cụm (đã bỏ hư từ, so theo khoá `fold`) có mặt trong chữ
/// của trang đang chiếu, trang kế và ghi chú. Trung bình của ``Limits/window`` cụm gần nhất dưới ``Limits/enter``
/// thì chuyển sang `free`; trên ``Limits/leave`` thì trở lại `following`. Hai ngưỡng khác nhau để chế độ không nhấp
/// nháy. Đổi trang đặt lại về `following`.
///
/// Trang và lời nói khác ngôn ngữ thì độ gần theo từ không dùng được: chỉ tính tên riêng, con số trùng nhau; mặc định
/// `following` trừ khi ``Limits/crossLanguageMisses`` cụm liên tiếp không trùng gì.
public struct ContextRelevance: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        /// Số cụm gần nhất.
        public var window: Int
        /// Dưới mức này thì coi là nói tự do.
        public var enter: Double
        /// Trên mức này thì trở lại bám trang.
        public var leave: Double
        /// Cụm ít từ mang nghĩa hơn thì không tính.
        public var minWords: Int
        /// Khác ngôn ngữ: số cụm liên tiếp không trùng gì thì coi là nói tự do.
        public var crossLanguageMisses: Int

        public init(
            window: Int = 4, enter: Double = 0.12, leave: Double = 0.25, minWords: Int = 3,
            crossLanguageMisses: Int = 8
        ) {
            self.window = max(window, 1)
            self.enter = enter.isFinite ? min(max(enter, 0), 1) : 0.12
            self.leave = leave.isFinite ? min(max(leave, self.enter), 1) : max(0.25, self.enter)
            self.minWords = max(minWords, 1)
            self.crossLanguageMisses = max(crossLanguageMisses, 1)
        }

        enum CodingKeys: String, CodingKey {
            case window, enter, leave, minWords, crossLanguageMisses
        }

        /// Thiếu trường dùng mặc định; giá trị hỏng bị kẹp như khi tạo.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let defaults = Limits()
            let misses = try container.decodeIfPresent(Int.self, forKey: .crossLanguageMisses)
            self.init(
                window: try container.decodeIfPresent(Int.self, forKey: .window) ?? defaults.window,
                enter: try container.decodeIfPresent(Double.self, forKey: .enter) ?? defaults.enter,
                leave: try container.decodeIfPresent(Double.self, forKey: .leave) ?? defaults.leave,
                minWords: try container.decodeIfPresent(Int.self, forKey: .minWords) ?? defaults.minWords,
                crossLanguageMisses: misses ?? defaults.crossLanguageMisses)
        }
    }

    public enum Mode: String, Sendable {
        case following
        case free
    }

    public let limits: Limits
    public private(set) var mode = Mode.following
    private var scores: [Double] = []
    private var misses = 0
    private var context: SlideContext?
    private var slideKeys: Set<String> = []
    private var slideAnchors: Set<String> = []

    public init(limits: Limits = Limits()) {
        self.limits = limits
    }

    /// Ghi nhận một cụm lời gốc; trả chế độ sau cụm này. Bối cảnh `nil` thì luôn `following` (không có gì để bám).
    public mutating func observe(_ unit: SourceUnit, context: SlideContext?) -> Mode {
        if context != self.context {
            reset(to: context)
        }
        guard let context else { return mode }
        let words = TextWords.split(unit.text)
        if unit.language == context.language {
            let keys = words.map(\.key).filter { Self.isContent($0, language: unit.language) }
            guard keys.count >= limits.minWords else { return mode }
            let hits = keys.filter(slideKeys.contains).count
            scores.append(Double(hits) / Double(keys.count))
            if scores.count > limits.window { scores.removeFirst(scores.count - limits.window) }
            let average = scores.reduce(0, +) / Double(scores.count)
            switch mode {
            case .following where scores.count >= limits.window && average < limits.enter:
                mode = .free
            case .free where average > limits.leave:
                mode = .following
            default:
                break
            }
        } else {
            let content = words.filter { Self.isContent($0.key, language: unit.language) }
            guard content.count >= limits.minWords else { return mode }
            let anchors = Self.anchors(unit.text)
            if anchors.contains(where: slideAnchors.contains) {
                misses = 0
                mode = .following
            } else {
                misses += 1
                if misses >= limits.crossLanguageMisses { mode = .free }
            }
        }
        return mode
    }

    /// Đổi trang (hay bỏ bối cảnh): quên các cụm cũ, trở lại `following`.
    public mutating func reset(to context: SlideContext?) {
        self.context = context
        mode = .following
        scores = []
        misses = 0
        guard let context else {
            slideKeys = []
            slideAnchors = []
            return
        }
        let text = (context.current + context.next + [context.notes ?? "", context.itemTitle ?? ""])
            .joined(separator: " ")
        slideKeys = Set(
            TextWords.split(text).map(\.key).filter { Self.isContent($0, language: context.language) })
        slideAnchors = Self.anchors(text)
    }

    // MARK: - Từ

    /// Khoá mang nghĩa: có chữ cái hoặc chữ số, không phải hư từ.
    static func isContent(_ key: String, language: CaptionLanguage) -> Bool {
        guard !key.isEmpty else { return false }
        switch language {
        case .vietnamese: return !vietnameseStopwords.contains(key)
        case .english: return !englishStopwords.contains(key)
        default: return !vietnameseStopwords.contains(key) && !englishStopwords.contains(key)
        }
    }

    /// Tên riêng (từ viết hoa không đứng đầu câu) và con số, theo khoá `fold`.
    static func anchors(_ text: String) -> Set<String> {
        var result = Set<String>()
        var sentenceStart = true
        for word in TextWords.split(text) {
            let letters = word.text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
            if let first = letters.first {
                let isNumber = CharacterSet.decimalDigits.contains(first)
                let isCapital = CharacterSet.uppercaseLetters.contains(first)
                if !word.key.isEmpty, isNumber || (isCapital && !sentenceStart) {
                    result.insert(word.key)
                }
            }
            sentenceStart = word.text.last.map { ".!?:".contains($0) } ?? false
        }
        return result
    }

    /// Hư từ tiếng Việt thường gặp (khoá đã bỏ dấu).
    static let vietnameseStopwords: Set<String> = [
        "la", "va", "cua", "co", "thi", "ma", "nhung", "cac", "mot", "cho", "voi", "trong", "nay", "do", "duoc",
        "khong", "chung", "ta", "toi", "ong", "ba", "anh", "chi", "em", "no", "ho", "da", "dang", "se", "rang", "nhu",
        "khi", "neu", "de", "cung", "lai", "ra", "vao", "di", "den", "tu", "theo", "ve", "vi", "nen", "hay", "hoac",
        "rat", "nhieu", "ay", "kia", "nao", "gi", "ai", "day", "the", "vay", "a", "oi", "nhe", "o",
        "tai", "bi", "phai", "len", "xuong", "roi", "chua", "minh", "cai", "nguoi", "qua", "tren", "duoi",
    ]

    /// Hư từ tiếng Anh thường gặp (khoá chữ thường).
    static let englishStopwords: Set<String> = [
        "the", "a", "an", "and", "or", "of", "to", "in", "on", "at", "for", "with", "by", "is", "are", "was", "were",
        "be", "been", "it", "its", "this", "that", "these", "those", "i", "you", "he", "she", "we", "they", "my",
        "your", "our", "his", "her", "their", "me", "us", "them", "as", "but", "if", "so", "not", "no", "do", "does",
        "did", "have", "has", "had", "will", "would", "can", "could", "should", "from", "into", "about", "what",
        "which", "who", "whom", "there", "here", "then", "than", "just", "also", "very", "all", "up", "out", "now",
        "im", "dont", "lets", "oh", "yes",
    ]
}
