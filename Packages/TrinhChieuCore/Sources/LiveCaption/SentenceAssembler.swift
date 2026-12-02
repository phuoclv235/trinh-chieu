import CoreModel
import Foundation

/// Một câu (hoặc cụm đủ ý) lời gốc: đơn vị gửi đi dịch.
public struct SourceUnit: Sendable, Hashable, Identifiable {
    /// `id` của đoạn đầu tiên trong câu; câu bắt đầu giữa một đoạn (đoạn bị tách) thì là id suy ra tất định từ đoạn
    /// ấy và vị trí từ, để hai câu không bao giờ trùng id.
    public var id: UUID
    /// Tăng dần trong đời của bộ gom câu, bắt đầu từ 0.
    public var sequence: Int
    public var language: CaptionLanguage
    /// Các từ của câu nối bằng một dấu cách.
    public var text: String
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    /// Thấp nhất trong các đoạn được gom (bỏ qua đoạn không có độ tin cậy).
    public var confidence: Double?
    /// Các đoạn góp từ vào câu, theo thứ tự, không trùng.
    public var segmentIDs: [UUID]

    public init(
        id: UUID, sequence: Int, language: CaptionLanguage, text: String, startTime: TimeInterval,
        endTime: TimeInterval, confidence: Double? = nil, segmentIDs: [UUID]
    ) {
        self.id = id
        self.sequence = sequence
        self.language = language
        self.text = text
        self.startTime = startTime
        self.endTime = endTime
        self.confidence = confidence
        self.segmentIDs = segmentIDs
    }
}

/// Gom các đoạn `isFinal` của bộ nhận dạng (ngắt theo nhịp hơi) thành câu để dịch.
///
/// Quy tắc theo thứ tự ưu tiên (đặc tả TP.3a):
/// 1. Đoạn nháp (`isFinal == false`) và đoạn rỗng bị bỏ qua.
/// 2. Đổi ngôn ngữ: đóng câu đang mở trước khi nhận đoạn mới.
/// 3. Câu đóng ở từ kết thúc bằng `.`, `?`, `!`, `…` (kể cả có ngoặc đóng theo sau). Không tách ở chữ viết tắt
///    trong ``abbreviations``, ở số có dấu chấm đứng trước một số ("3. 16"), hay giữa một địa chỉ Kinh Thánh mà
///    ``SpokenReferenceDetector`` nhận ra. Địa chỉ chỉ có chương đứng cuối chữ đang gom ("Giăng đoạn 3.") thì chờ
///    đoạn sau, vì đoạn sau có thể là "câu 16".
/// 4. Câu đang mở đủ `softWords` từ và đoạn vừa thêm kết thúc bằng `,`, `;`, `:`: đóng.
/// 5. Câu đạt `maxWords` từ: cắt ở ranh giới cụm gần nhất phía trước (chỗ ngắt của ``CaptionLineSplitter``: không
///    xé mục bảng thuật ngữ); phần còn lại mở câu mới.
/// 6. ``flush(at:)``: lặng quá `maxGap` từ cuối đoạn cuối, hoặc câu mở quá `maxAge`: đóng.
/// 7. Đếm từ theo khoảng trắng (``TextWords``): tiếng Việt là âm tiết, tiếng Anh là từ.
///
/// Bất biến: nối các từ của mọi câu ra theo thứ tự bằng đúng nối các từ của mọi đoạn `isFinal` đã vào.
public struct SentenceAssembler: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        public var maxWords = 28
        /// Đủ dài để cắt ở dấu phẩy.
        public var softWords = 12
        public var maxGap: TimeInterval = 1.2
        /// Câu chưa xong mà đã mở quá lâu thì cắt.
        public var maxAge: TimeInterval = 4

        public init(maxWords: Int = 28, softWords: Int = 12, maxGap: TimeInterval = 1.2, maxAge: TimeInterval = 4) {
            self.maxWords = maxWords
            self.softWords = softWords
            self.maxGap = maxGap
            self.maxAge = maxAge
        }
    }

    /// Chữ viết tắt có dấu chấm không kết thúc câu (so đúng chữ, sau khi bỏ ngoặc mở).
    public static let abbreviations: Set<String> = [
        "Mr.", "Mrs.", "Dr.", "St.", "vs.", "v.", "ch.", "TS.", "MS.", "Ms.",
    ]
    static let terminators: Set<Character> = [".", "?", "!", "…"]
    static let softTerminators: Set<Character> = [",", ";", ":"]
    static let closingMarks: Set<Character> = ["\"", "'", "\u{201D}", "\u{2019}", ")", "]", "\u{00BB}"]
    static let openingMarks: Set<Character> = ["\"", "'", "\u{201C}", "\u{2018}", "(", "[", "\u{00AB}"]

    public private(set) var limits: Limits
    private let detector: SpokenReferenceDetector
    private let splitter: CaptionLineSplitter
    private var open: [Word] = []
    private var nextSequence = 0

    /// - Parameter glossary: để cắt câu quá dài không xé mục bảng thuật ngữ (thêm so với đặc tả, mặc định bảng chuẩn).
    public init(
        limits: Limits = .init(), glossary: Glossary = .standard, detector: SpokenReferenceDetector = .init()
    ) {
        self.limits = limits
        self.detector = detector
        self.splitter = CaptionLineSplitter(budget: 0, glossary: glossary)
    }

    /// Đưa một đoạn `isFinal` vào; trả các câu vừa hoàn tất (0, 1 hoặc nhiều).
    public mutating func add(_ segment: TranscriptSegment) -> [SourceUnit] {
        guard segment.isFinal else { return [] }
        let pieces = TextWords.pieces(segment.text)
        guard !pieces.isEmpty else { return [] }

        var units: [SourceUnit] = []
        if let first = open.first, first.language != segment.language {
            units.append(close(open.count))
        }
        let duration = max(0, segment.endTime - segment.startTime)
        let count = Double(pieces.count)
        for (index, text) in pieces.enumerated() {
            let start = segment.startTime + duration * Double(index) / count
            let end =
                index == pieces.count - 1 ? segment.endTime : segment.startTime + duration * Double(index + 1) / count
            open.append(
                Word(
                    text: text, segment: segment.id, index: index, language: segment.language, startTime: start,
                    endTime: end, confidence: segment.confidence))
        }
        units += drain()

        // Quy tắc 4: đủ dài và đoạn vừa thêm dừng ở dấu phẩy, chấm phẩy, hai chấm.
        if open.count >= limits.softWords, let last = open.last, last.segment == segment.id,
            let mark = Self.stripClosing(last.text).last, Self.softTerminators.contains(mark)
        {
            units.append(close(open.count))
        }
        return units
    }

    /// Gọi theo nhịp: cắt câu đang mở nếu đã lặng quá `maxGap` hoặc mở quá `maxAge`. `now` cùng thang với `endTime`.
    ///
    /// - Parameter gap: `false` thì chỉ xét `maxAge` (lớp chốt sớm ước mốc cuối của cụm, không dùng để đo lặng).
    public mutating func flush(at now: TimeInterval, gap: Bool = true) -> [SourceUnit] {
        guard let first = open.first, let last = open.last else { return [] }
        let silent = gap && now - last.endTime > limits.maxGap
        guard silent || now - first.startTime > limits.maxAge else { return [] }
        return [close(open.count)]
    }

    /// Đang có câu mở (chưa gửi đi dịch).
    public var isOpen: Bool { !open.isEmpty }

    /// Lớp chốt sớm (``DraftStabilizer``) đã cắt sẵn ở ranh giới cụm: đóng câu đang mở ngay thành một đơn vị dịch, trừ
    /// khi nó kết thúc bằng địa chỉ Kinh Thánh chỉ có chương ("Giăng đoạn 3.") mà cụm sau có thể nói tiếp "câu 16";
    /// khi đó chờ cụm sau, hoặc ``flush(at:)`` khi lặng.
    ///
    /// - Parameter minWords: câu đang mở ngắn hơn ngần này từ và chưa có dấu kết câu thì chờ gộp với cụm sau (cụm vụn
    ///   "năng của" dịch riêng ra "of"); ``flush(at:)`` vẫn đóng khi lặng hoặc mở quá lâu.
    public mutating func closeChunk(minWords: Int = 1) -> [SourceUnit] {
        guard !open.isEmpty else { return [] }
        if open.count < minWords, !openEndsSentence { return [] }
        let language = open[0].language
        let text = open.map(\.text).joined(separator: " ")
        let last = range(ofWord: open.count - 1, in: text)
        let waiting = detector.detect(in: text, language: language).contains {
            $0.range.upperBound > last.lowerBound && !$0.reference.canonical.contains(":")
        }
        return waiting ? [] : [close(open.count)]
    }

    /// Từ cuối của câu đang mở có dấu kết câu.
    private var openEndsSentence: Bool {
        guard let last = open.last, let mark = Self.stripClosing(last.text).last else { return false }
        return Self.terminators.contains(mark)
    }

    /// Bỏ câu đang mở. `sequence` vẫn tăng tiếp, để câu sau không bao giờ trùng số với câu trước.
    public mutating func reset() {
        open.removeAll()
    }

    /// Đổi giới hạn; câu đang mở giữ nguyên tới lần thêm hoặc `flush` sau.
    public mutating func update(_ limits: Limits) {
        self.limits = limits
    }

    /// Còn câu đang mở.
    public var hasOpenSentence: Bool { !open.isEmpty }

    // MARK: - Nội bộ

    struct Word: Sendable {
        var text: String
        var segment: UUID
        /// Vị trí từ trong đoạn gốc.
        var index: Int
        var language: CaptionLanguage
        var startTime: TimeInterval
        var endTime: TimeInterval
        var confidence: Double?
    }

    /// Đóng các câu đã đủ điều kiện theo quy tắc 3 và 5, tới khi phần còn lại chưa đủ.
    private mutating func drain() -> [SourceUnit] {
        var units: [SourceUnit] = []
        while !open.isEmpty {
            let end = firstSentenceEnd()
            let length = end.map { $0 + 1 } ?? open.count
            if length > limits.maxWords || (end == nil && open.count >= limits.maxWords) {
                units.append(close(cutPosition()))
            } else if let end {
                units.append(close(end + 1))
            } else {
                break
            }
        }
        return units
    }

    /// Vị trí từ kết thúc câu đầu tiên trong chữ đang gom (quy tắc 3), hoặc `nil`.
    private func firstSentenceEnd() -> Int? {
        let language = open[0].language
        let text = open.map(\.text).joined(separator: " ")
        var references: [SpokenReference]?
        for index in open.indices {
            let stripped = Self.stripClosing(open[index].text)
            guard let mark = stripped.last, Self.terminators.contains(mark) else { continue }
            if Self.abbreviations.contains(Self.stripOpening(stripped)) { continue }
            if mark == ".", index + 1 < open.count, Self.isNumberWithDot(stripped),
                open[index + 1].text.first.map(SpokenTokenizer.isDigit) == true
            {
                continue
            }
            let found = references ?? detector.detect(in: text, language: language)
            references = found
            let wordRange = range(ofWord: index, in: text)
            if found.contains(where: { $0.range.contains(Self.markIndex(in: text, word: wordRange)) }) { continue }
            let isLast = index == open.count - 1
            if isLast,
                found.contains(where: {
                    $0.range.upperBound > wordRange.lowerBound && !$0.reference.canonical.contains(":")
                })
            {
                // "Giăng đoạn 3." ở cuối: chờ đoạn sau, có thể là "câu 16".
                continue
            }
            return index
        }
        return nil
    }

    /// Vị trí từ thứ `index` của câu đang mở trong `text` (các từ nối bằng một khoảng trắng; từ không chứa khoảng
    /// trắng), tính theo byte UTF-8 thay vì tách lại cả câu.
    private func range(ofWord index: Int, in text: String) -> Range<String.Index> {
        let start = open[..<index].reduce(0) { $0 + $1.text.utf8.count + 1 }
        let lower = text.utf8.index(text.startIndex, offsetBy: start)
        return lower..<text.utf8.index(lower, offsetBy: open[index].text.utf8.count)
    }

    /// Số từ của câu thứ nhất khi câu đang mở đạt `maxWords` (quy tắc 5).
    private func cutPosition() -> Int {
        let limit = limits.maxWords
        let words = TextWords.split(open.map(\.text).joined(separator: " "))
        let language = open[0].language
        let breaks = splitter.allowedBreaks(in: words, language: language)
        let within = breaks.filter { $0 <= limit }
        let floor = max(1, limit / 2)
        let phrase = within.last { $0 >= floor && splitter.bonus(before: $0, words: words, language: language) > 0 }
        if let phrase {
            return phrase
        }
        if let last = within.last {
            return last
        }
        // Một mục bảng thuật ngữ dài hơn `maxWords` phủ từ đầu: cắt ở chỗ ngắt đầu tiên sau nó.
        return breaks.first ?? open.count
    }

    /// Đóng `count` từ đầu thành một câu.
    private mutating func close(_ count: Int) -> SourceUnit {
        let words = Array(open.prefix(count))
        open.removeFirst(min(count, open.count))
        let first = words[0]
        var segments: [UUID] = []
        for word in words where !segments.contains(word.segment) {
            segments.append(word.segment)
        }
        var lowest: Double?
        var seen = Set<UUID>()
        for word in words where seen.insert(word.segment).inserted {
            if let value = word.confidence { lowest = min(lowest ?? value, value) }
        }
        let id = first.index == 0 ? first.segment : UUID(hashing: "unit:\(first.segment.uuidString):\(first.index)")
        defer { nextSequence += 1 }
        return SourceUnit(
            id: id, sequence: nextSequence, language: first.language, text: words.map(\.text).joined(separator: " "),
            startTime: first.startTime, endTime: words[words.count - 1].endTime, confidence: lowest,
            segmentIDs: segments)
    }

    static func stripClosing(_ word: String) -> Substring {
        var end = word.endIndex
        while end > word.startIndex, closingMarks.contains(word[word.index(before: end)]) {
            end = word.index(before: end)
        }
        return word[word.startIndex..<end]
    }

    static func stripOpening(_ word: Substring) -> String {
        String(word.drop { openingMarks.contains($0) })
    }

    /// "3.", "1.000." : chữ số và dấu chấm, kết thúc bằng dấu chấm.
    static func isNumberWithDot(_ word: Substring) -> Bool {
        word.count > 1 && word.allSatisfy { SpokenTokenizer.isDigit($0) || $0 == "." }
            && word.first.map(SpokenTokenizer.isDigit) == true
    }

    /// Chỉ số của dấu kết câu (ký tự cuối trước các ngoặc đóng) của từ nằm ở `word` trong `text`.
    static func markIndex(in text: String, word: Range<String.Index>) -> String.Index {
        var end = word.upperBound
        while end > word.lowerBound, closingMarks.contains(text[text.index(before: end)]) {
            end = text.index(before: end)
        }
        return end > word.lowerBound ? text.index(before: end) : word.lowerBound
    }
}
