import CoreModel
import Foundation

/// Bộ dò theo lời hát (TA.7): biết trước lời của bài, nghe vài từ khớp theo thứ tự để biết ban hát đã hát xong trang
/// đang chiếu hay đã sang trang kế. Phép tính thuần: không ném, không đụng mạng hay đĩa. Chỉ nhìn tới **trang kế** trong
/// thứ tự hát; không bao giờ lùi, không nhảy xa hơn một trang, im trong `minDwell` sau khi đổi trang và `manualHold`
/// sau khi người trực bấm tay.
///
/// Cách tính (đặc tả TA.7 mục 3.1): mỗi trang thành dãy khoá từ; từ **phân biệt** là từ không phải từ dừng và có ở
/// không quá 2 trang khác nhau của bài. Bằng chứng "đã sang trang kế" (`eHead`) là chuỗi con chung theo thứ tự giữa từ
/// nghe được và vài từ đầu trang kế; "hát xong trang này" (`eTail`) là với vài từ cuối trang hiện tại, và từ khớp cuối
/// cùng phải nằm trong `tailWords` từ cuối. Chỉ tính từ phân biệt.
public struct LyricFollower: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        /// Ở mỗi trang ít nhất chừng này giây.
        public var minDwell: TimeInterval = 2.0
        /// Im chừng này giây sau khi người trực bấm tay.
        public var manualHold: TimeInterval = 4.0
        /// Chỉ xét từ nghe được trong chừng này giây gần nhất.
        public var windowSeconds: TimeInterval = 8.0
        /// Từ khớp cuối phải nằm trong chừng này từ cuối trang để coi là "hát xong trang".
        public var tailWords = 3
        /// Số từ đầu trang kế cần nghe để coi là "đã sang".
        public var headWords = 2
        /// Từ khớp phải có ít nhất chừng này từ phân biệt.
        public var minDistinctWords = 2
        /// Ngưỡng cho chế độ tự chuyển.
        public var autoConfidence = 0.8
        /// Ngưỡng cho gợi ý.
        public var hintConfidence = 0.5
        /// Chừng này giây không khớp từ nào của trang hiện tại hay trang kế: phát một `lost`.
        public var lostAfter: TimeInterval = 20
        /// Nhịp hát mặc định (giây mỗi từ) khi chưa đo được từ các từ khớp.
        public var secondsPerWord: TimeInterval = 0.55
        /// Gợi ý theo dự đoán: phát trước lúc dự đoán hết trang chừng này giây.
        public var predictLead: TimeInterval = 1.0

        public init() {}

        /// Giá trị không phải số hay ngoài khoảng (tệp cài đặt sửa tay) kẹp về khoảng dùng được.
        public var validated: Limits {
            var copy = self
            copy.minDwell = Self.clamp(minDwell, 0...30, 2)
            copy.manualHold = Self.clamp(manualHold, 0...60, 4)
            copy.windowSeconds = Self.clamp(windowSeconds, 1...30, 8)
            copy.tailWords = min(max(tailWords, 1), 12)
            copy.headWords = min(max(headWords, 1), 12)
            copy.minDistinctWords = min(max(minDistinctWords, 1), 12)
            copy.autoConfidence = Self.clamp(autoConfidence, 0...1, 0.8)
            copy.hintConfidence = Self.clamp(hintConfidence, 0...1, 0.5)
            copy.lostAfter = Self.clamp(lostAfter, 1...600, 20)
            copy.secondsPerWord = Self.clamp(secondsPerWord, 0.2...2, 0.55)
            copy.predictLead = Self.clamp(predictLead, 0...5, 1.0)
            return copy
        }

        private static func clamp(_ value: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback
        }
    }

    /// Một trang trong thứ tự hát.
    public struct Page: Sendable, Hashable {
        public var slideID: UUID
        public var occurrence: Int
        public var lines: [String]

        public init(slideID: UUID, occurrence: Int = 0, lines: [String]) {
            self.slideID = slideID
            self.occurrence = occurrence
            self.lines = lines
        }
    }

    public enum Event: Sendable, Hashable {
        /// Tới lúc sang trang `index` (luôn là trang kế của trang đang chiếu).
        case hint(index: Int, confidence: Double)
        /// Chỉ phát khi bật tự chuyển.
        case advance(index: Int, confidence: Double)
        /// Lâu không khớp gì: giao diện tắt viền, không làm gì khác.
        case lost
    }

    public struct Stats: Sendable, Hashable {
        public var hints = 0
        public var advances = 0
        public var blockedByDwell = 0
        public var blockedByManual = 0
        public var lost = 0
    }

    /// Trần đầu vào (đặc tả mục 4).
    public static let maxPages = 400
    public static let maxLines = 60
    public static let maxHeardCharacters = 400
    /// Số đoạn nhận dạng nhớ phần đã xét.
    static let maxSegments = 16
    /// Số từ nghe được giữ tối đa (người hát khoảng 2 từ mỗi giây: cửa sổ 6 giây chừng 12 từ).
    static let maxWindowWords = 48

    public let limits: Limits
    public let autoAdvance: Bool
    public private(set) var stats = Stats()
    /// Trang đang chiếu (chỉ số trong thứ tự hát).
    public private(set) var current: Int

    private let pages: [Prepared]
    private var currentSince: TimeInterval = -.infinity
    private var manualAt: TimeInterval = -.infinity
    private var hintSent = false
    private var advanceSent = false
    private var lastMatchAt: TimeInterval?
    private var lostSent = false
    /// Từ nghe được: khoá và lúc nghe.
    private var heardWords: [(key: String, at: TimeInterval)] = []
    /// Số từ đã xét của mỗi đoạn nháp (bản nháp gọi nhiều lần với chữ dài dần).
    private var consumed: [(segmentID: UUID, count: Int)] = []

    public init(pages: [Page], limits: Limits = Limits(), autoAdvance: Bool) {
        self.limits = limits.validated
        self.autoAdvance = autoAdvance
        self.current = 0
        self.pages = Self.prepare(Array(pages.prefix(Self.maxPages)))
    }

    /// Trang đang trên màn đổi (do người trực hay do chính bộ dò). `manual`: người trực bấm.
    public mutating func setCurrent(index: Int, manual: Bool, at now: TimeInterval) {
        current = min(max(index, 0), max(pages.count - 1, 0))
        currentSince = now
        if manual {
            manualAt = now
        }
        hintSent = false
        advanceSent = false
        lastMatchAt = now
        lostSent = false
    }

    /// Từ mới nghe được. Bản nháp gọi nhiều lần với chữ dài dần: chỉ xét phần đuôi mới so với lần trước của cùng
    /// `segmentID`. Chữ quá dài chỉ xét ``maxHeardCharacters`` ký tự cuối.
    public mutating func heard(_ text: String, segmentID: UUID, at now: TimeInterval) -> [Event] {
        guard now.isFinite else { return [] }
        let clipped = text.count > Self.maxHeardCharacters ? String(text.suffix(Self.maxHeardCharacters)) : text
        let keys = TextWords.pieces(clipped).map(TextWords.key).filter { !$0.isEmpty }
        // K6 (dò lỗi 25/12): đếm từ đã xét theo cả bản nháp, không theo phần đuôi đã cắt. Đếm theo phần cắt thì khi bản
        // nháp vượt ``maxHeardCharacters`` số từ đứng yên và mọi từ mới bị coi là đã xét: hát liền ~40 giây là mất dấu.
        let total =
            clipped.count == text.count
            ? keys.count : TextWords.pieces(text).map(TextWords.key).filter { !$0.isEmpty }.count
        let index = consumed.firstIndex { $0.segmentID == segmentID }
        let already = index.map { consumed[$0].count } ?? 0
        if total > already {
            for key in keys.suffix(min(total - already, keys.count)) {
                heardWords.append((key, now))
            }
            if heardWords.count > Self.maxWindowWords {
                heardWords.removeFirst(heardWords.count - Self.maxWindowWords)
            }
        }
        if let index {
            consumed[index].count = total
        } else {
            consumed.append((segmentID, total))
            if consumed.count > Self.maxSegments {
                consumed.removeFirst(consumed.count - Self.maxSegments)
            }
        }
        return evaluate(now: now)
    }

    /// Gọi định kỳ (mỗi giây đủ): từ cũ rơi khỏi cửa sổ, hết `minDwell` thì có thể phát, lâu không khớp thì `lost`.
    public mutating func tick(now: TimeInterval) -> [Event] {
        guard now.isFinite else { return [] }
        return evaluate(now: now)
    }

    // MARK: - Tính

    private mutating func evaluate(now: TimeInterval) -> [Event] {
        let since = max(now - limits.windowSeconds, currentSince - 0.5)
        heardWords.removeAll { $0.at < now - limits.windowSeconds }
        let entries = heardWords.filter { $0.at >= since }
        let window = entries.map(\.key)
        guard pages.indices.contains(current), current + 1 < pages.count else {
            // Trang cuối, bài trống: im.
            return []
        }
        let here = pages[current]
        let next = pages[current + 1]
        guard here.trackable || next.trackable else {
            // Trang toàn từ dừng hay một từ lặp: bộ dò tắt cho trang đó.
            return []
        }
        var events: [Event] = []
        let windowSet = Set(window)
        if !window.isEmpty,
            here.distinctKeys.contains(where: windowSet.contains)
                || next.distinctKeys.contains(where: windowSet.contains)
        {
            lastMatchAt = now
            lostSent = false
        }
        if let lastMatchAt, now - lastMatchAt >= limits.lostAfter, !lostSent {
            lostSent = true
            stats.lost += 1
            events.append(.lost)
        }
        let sameOpening = !here.firstLine.isEmpty && here.firstLine == next.firstLine
        var head = 0.0
        if !sameOpening {
            let slice = Array(next.keys.prefix(limits.headWords + 3))
            let matched = Self.matchedDistinct(window, slice, distinct: next.distinct)
            if matched >= limits.minDistinctWords {
                head = min(1, Double(matched) / Double(limits.headWords + 1))
                // Từ khớp cũng khớp phần đầu của chính trang này (dòng lặp trong trang): trừ điểm.
                let own = Array(here.keys.prefix(limits.headWords + 3))
                if Self.matchedDistinct(window, own, distinct: here.distinct) >= matched {
                    head *= 0.5
                }
            }
        }
        var tail = 0.0
        let tailStart = max(0, here.keys.count - (limits.tailWords + 5))
        let tailSlice = Array(here.keys[tailStart...])
        let tailDistinct = Array(here.distinct[tailStart...])
        let (tailMatched, lastPosition) = Self.match(window, tailSlice, distinct: tailDistinct)
        if tailMatched >= limits.minDistinctWords, let lastPosition,
            lastPosition >= tailSlice.count - limits.tailWords
        {
            // Đủ số từ tối thiểu là 0,75 (nhân 0,7 vẫn qua ngưỡng gợi ý), mỗi từ thêm 0,125. Riêng bằng chứng cuối
            // trang không bao giờ đủ ngưỡng tự chuyển (0,7 × 1 < 0,8).
            tail = min(1, 0.75 + 0.125 * Double(tailMatched - limits.minDistinctWords))
        } else if let progress = Self.progress(entries, page: here, defaultPace: limits.secondsPerWord),
            progress.count >= limits.minDistinctWords, progress.lastPosition * 2 >= here.keys.count
        {
            // Từ cuối trang hay bị rơi hoặc tới muộn: đã nghe được nửa sau của trang thì dự đoán lúc hết trang theo
            // nhịp hát đo được, gợi ý trước đó `predictLead` giây. Chỉ đủ ngưỡng gợi ý, không bao giờ tự chuyển.
            let remaining = Double(here.keys.count - 1 - progress.lastPosition) * progress.pace
            if now >= progress.lastAt + remaining - limits.predictLead {
                tail = 0.75
            }
        }
        let confidence = max(head, 0.7 * tail)
        guard confidence >= limits.hintConfidence else {
            return events
        }
        let dwellOK = now - currentSince >= limits.minDwell
        let manualOK = now - manualAt >= limits.manualHold
        guard dwellOK, manualOK else {
            if !hintSent {
                if !manualOK {
                    stats.blockedByManual += 1
                } else {
                    stats.blockedByDwell += 1
                }
            }
            return events
        }
        if !hintSent {
            hintSent = true
            stats.hints += 1
            events.append(.hint(index: current + 1, confidence: confidence))
        }
        let autoThreshold = limits.autoConfidence + (sameOpening ? 0.1 : 0)
        if autoAdvance, !advanceSent, confidence >= autoThreshold {
            advanceSent = true
            stats.advances += 1
            events.append(.advance(index: current + 1, confidence: confidence))
        }
        return events
    }

    /// Vị trí đã hát tới trong trang: khớp tham lam theo thứ tự các từ phân biệt nghe được (mỗi bước nhìn tới tối đa 8 từ),
    /// kèm nhịp hát đo được (giây mỗi từ, kẹp 0,3 đến 1,2; khớp quá gần nhau thì dùng `defaultPace`).
    static func progress(
        _ heard: [(key: String, at: TimeInterval)], page: Prepared, defaultPace: TimeInterval
    ) -> (count: Int, lastPosition: Int, lastAt: TimeInterval, pace: TimeInterval)? {
        var position = 0
        var matches: [(position: Int, at: TimeInterval)] = []
        for word in heard {
            let end = min(page.keys.count, position + 8)
            guard position < end,
                let found = (position..<end).first(where: { page.distinct[$0] && page.keys[$0] == word.key })
            else {
                continue
            }
            matches.append((found, word.at))
            position = found + 1
        }
        guard let first = matches.first, let last = matches.last else { return nil }
        var pace = defaultPace
        if last.position - first.position >= 3, last.at > first.at {
            pace = min(max((last.at - first.at) / Double(last.position - first.position), 0.3), 1.2)
        }
        return (matches.count, last.position, last.at, pace)
    }

    /// Số từ phân biệt khớp theo thứ tự giữa `heard` và `target` (chuỗi con chung dài nhất, chỉ tính từ phân biệt).
    static func matchedDistinct(_ heard: [String], _ target: [String], distinct: [Bool]) -> Int {
        match(heard, target, distinct: distinct).count
    }

    /// Như ``matchedDistinct(_:_:distinct:)`` kèm vị trí (trong `target`) của từ khớp cuối cùng của một cách khớp tốt
    /// nhất, ưu tiên vị trí xa nhất.
    static func match(_ heard: [String], _ target: [String], distinct: [Bool]) -> (count: Int, last: Int?) {
        guard !heard.isEmpty, !target.isEmpty else { return (0, nil) }
        let columns = target.count + 1
        // best[i][j]: số khớp tốt nhất giữa heard[..<i] và target[..<j]; last: vị trí khớp cuối xa nhất tương ứng.
        var best = [Int](repeating: 0, count: (heard.count + 1) * columns)
        var last = [Int](repeating: -1, count: (heard.count + 1) * columns)
        for i in 1...heard.count {
            for j in 1...target.count {
                let here = i * columns + j
                let up = (i - 1) * columns + j
                let left = i * columns + j - 1
                var value = best[up]
                var position = last[up]
                if best[left] > value || (best[left] == value && last[left] > position) {
                    value = best[left]
                    position = last[left]
                }
                if distinct[j - 1], heard[i - 1] == target[j - 1] {
                    let diagonal = best[(i - 1) * columns + j - 1] + 1
                    if diagonal > value || (diagonal == value && j - 1 > position) {
                        value = diagonal
                        position = j - 1
                    }
                }
                best[here] = value
                last[here] = position
            }
        }
        let end = heard.count * columns + target.count
        return (best[end], last[end] >= 0 ? last[end] : nil)
    }

    // MARK: - Chuẩn bị

    struct Prepared: Sendable {
        var keys: [String]
        var distinct: [Bool]
        var distinctKeys: Set<String>
        var firstLine: [String]
        /// Có ít nhất 2 từ phân biệt.
        var trackable: Bool
    }

    static func prepare(_ pages: [Page]) -> [Prepared] {
        let keyed: [(slideID: UUID, keys: [String], first: [String], vietnamese: Bool)] = pages.map { page in
            let lines = page.lines.prefix(maxLines)
            let keys = lines.flatMap { TextWords.pieces($0).map(TextWords.key) }.filter { !$0.isEmpty }
            let first =
                lines.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { TextWords.pieces($0).map(TextWords.key).filter { !$0.isEmpty } } ?? []
            return (page.slideID, keys, first, lines.contains(where: LyricStopWords.looksVietnamese))
        }
        // Mỗi khoá có ở bao nhiêu trang khác nhau (theo mã trang: điệp khúc lặp là một trang).
        var slidesByKey: [String: Set<UUID>] = [:]
        for page in keyed {
            for key in Set(page.keys) {
                slidesByKey[key, default: []].insert(page.slideID)
            }
        }
        return keyed.map { page in
            let distinct = page.keys.map { key in
                !LyricStopWords.contains(key, vietnamese: page.vietnamese) && (slidesByKey[key]?.count ?? 0) <= 2
            }
            let distinctKeys = Set(zip(page.keys, distinct).filter(\.1).map(\.0))
            return Prepared(
                keys: page.keys, distinct: distinct, distinctKeys: distinctKeys, firstLine: page.first,
                trackable: distinctKeys.count >= 2)
        }
    }
}

extension LyricFollower {
    /// Trang của một chuỗi trang, theo đúng chỉ số trong chuỗi (trang tắt vẫn có mặt để chỉ số khớp; chữ là
    /// `Slide.plainText`, mỗi dòng một dòng). Lần xuất hiện đếm như ``PageTimingPlayer/steps(in:)``.
    public static func pages(of sequence: SlideSequence) -> [Page] {
        zip(sequence.slides, PageTimingPlayer.steps(in: sequence)).map { entry, step in
            let lines = entry.slide.plainText.split(whereSeparator: \.isNewline).map(String.init)
            return Page(slideID: step.slideID, occurrence: step.occurrence, lines: lines)
        }
    }
}

/// Từ dừng của lời hát (khoá đã gộp dấu, ``TextWords/key(_:)``), theo ngôn ngữ của trang: khoá gộp dấu của tiếng Việt
/// trùng nhiều từ tiếng Anh ("ơn" và "on", "an", "to"), nên trang tiếng Việt chỉ dùng danh sách tiếng Việt và ngược lại.
enum LyricStopWords {
    static func contains(_ key: String, vietnamese: Bool) -> Bool {
        vietnamese ? vietnameseWords.contains(key) : englishWords.contains(key)
    }

    /// Dòng có chữ mang dấu tiếng Việt (hay chữ đ).
    static func looksVietnamese(_ line: String) -> Bool {
        line.unicodeScalars.contains { scalar in
            vietnameseMarks.contains(scalar)
                || (scalar.value >= 0x1EA0 && scalar.value <= 0x1EF9)
        }
    }

    private static let vietnameseMarks = Set(
        "àáảãạâầấẩẫậăằắẳẵặèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ"
            .uppercased().unicodeScalars
    ).union("àáảãạâầấẩẫậăằắẳẵặèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ".unicodeScalars)

    static let vietnameseWords: Set<String> = [
        "va", "la", "cua", "co", "khong", "nhung", "cac", "mot", "cho", "voi", "trong", "nguoi", "ta", "toi", "chung",
        "da", "se", "duoc", "nay", "do", "thi", "ma", "nhu", "khi", "ra", "vao", "len", "di", "den", "roi", "o", "con",
        "em", "anh", "minh", "ai", "gi", "nao", "dau", "bao", "hay", "vi", "nen", "neu", "tu", "tren", "duoi", "het",
        "moi", "ca", "chi", "cung", "van", "dang", "luon", "oi", "a", "hoi", "ngai", "chua", "cha",
    ]

    static let englishWords: Set<String> = [
        "the", "a", "an", "and", "of", "to", "in", "is", "my", "me", "i", "you", "your", "he", "his", "him", "we",
        "our",
        "us", "for", "with", "on", "be", "all", "it", "that", "this", "are", "was", "will", "so", "o", "oh", "at", "as",
        "by", "from", "but", "not", "no", "lord", "god",
    ]
}
