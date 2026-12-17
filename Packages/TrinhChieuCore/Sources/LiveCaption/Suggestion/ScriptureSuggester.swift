import CoreModel
import Foundation
import Scripture

/// Nghe từng câu lời gốc và đưa ra gợi ý câu Kinh Thánh: địa chỉ nói rõ, địa chỉ nối tiếp, câu đọc nguyên văn.
///
/// Kiểu giá trị thuần, đồng bộ, không ném lỗi, không gọi mạng, không phát lệnh trình chiếu nào: người trực bấm thì
/// giao diện mới đưa câu lên (TA.1, nguyên tắc 1). Mọi ngưỡng nghiêng về phía im lặng (nguyên tắc 2).
public struct ScriptureSuggester: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        /// Số gợi ý giữ cùng lúc; cũ nhất bị đẩy ra.
        public var maxVisible = 4
        /// Gợi ý chưa bấm tự mất sau chừng này giây.
        public var lifetime: TimeInterval = 90
        /// Cùng địa chỉ không gợi ý lại trong khoảng này.
        public var repeatGuard: TimeInterval = 120
        /// Địa chỉ người trực đã bỏ không gợi ý lại trong khoảng này.
        public var dismissGuard: TimeInterval = 600
        /// Mốc còn dùng được cho dạng nối tiếp có số ("câu 17").
        public var anchorLifetime: TimeInterval = 180
        /// Mốc còn dùng được cho dạng chỉ hướng ("câu sau").
        public var relativeLifetime: TimeInterval = 60
        /// Cửa sổ lời nói cho dò theo lời.
        public var windowWords = 48
        /// Hai câu nói cách nhau quá chừng này giây thì cửa sổ bắt đầu lại.
        public var windowGap: TimeInterval = 5
        public var sureWords = 8
        public var surePrecision = 0.8
        public var sureCoverage = 0.6
        public var sureMargin = 1.3
        public var likelyWords = 6
        public var likelyPrecision = 0.75
        public var likelyCoverage = 0.4
        public var likelyLongWords = 10
        public var likelyMargin = 1.15
        public var minDistinctiveness = 18.0
        /// Các câu liền nhau đọc nối tiếp gộp thành một dải tối đa chừng này câu.
        public var maxRangeVerses = 6
        /// Câu liền sau phải được nghe trong chừng này giây mới nối dải.
        public var rangeJoin: TimeInterval = 8
        public var useQuotes = true
        public var useFollowUps = true
        /// Nhận gợi ý diễn ý từ model (TA.1 PR 4). Mặc định tắt.
        public var useParaphrase = false
        /// Số từ mang nghĩa tối thiểu mà nguyên văn câu phải chung với lời diễn ý.
        public var minSharedWords = 3
        /// Trả lời của model về muộn hơn chừng này giây so với câu nói thì bỏ.
        public var paraphraseMaxDelay: TimeInterval = 20

        public init() {}

        /// Kẹp mọi số về khoảng hợp lệ; NaN, vô cùng và số âm về mặc định.
        public var validated: Limits {
            let base = Limits()
            var limits = self
            func count(_ value: Int, _ fallback: Int, _ range: ClosedRange<Int>) -> Int {
                value < range.lowerBound ? fallback : min(value, range.upperBound)
            }
            func number(_ value: Double, _ fallback: Double, _ range: ClosedRange<Double>) -> Double {
                guard value.isFinite, value >= range.lowerBound else { return fallback }
                return min(value, range.upperBound)
            }
            limits.maxVisible = count(maxVisible, base.maxVisible, 1...20)
            limits.lifetime = number(lifetime, base.lifetime, 1...3_600)
            limits.repeatGuard = number(repeatGuard, base.repeatGuard, 0...3_600)
            limits.dismissGuard = number(dismissGuard, base.dismissGuard, 0...86_400)
            limits.anchorLifetime = number(anchorLifetime, base.anchorLifetime, 1...3_600)
            limits.relativeLifetime = number(relativeLifetime, base.relativeLifetime, 1...3_600)
            limits.windowWords = count(windowWords, base.windowWords, 4...256)
            limits.windowGap = number(windowGap, base.windowGap, 0.1...600)
            limits.sureWords = count(sureWords, base.sureWords, 2...100)
            limits.surePrecision = number(surePrecision, base.surePrecision, 0.01...1)
            limits.sureCoverage = number(sureCoverage, base.sureCoverage, 0...1)
            limits.sureMargin = number(sureMargin, base.sureMargin, 1...100)
            limits.likelyWords = count(likelyWords, base.likelyWords, 2...100)
            limits.likelyPrecision = number(likelyPrecision, base.likelyPrecision, 0.01...1)
            limits.likelyCoverage = number(likelyCoverage, base.likelyCoverage, 0...1)
            limits.likelyLongWords = count(likelyLongWords, base.likelyLongWords, 2...100)
            limits.likelyMargin = number(likelyMargin, base.likelyMargin, 1...100)
            limits.minDistinctiveness = number(minDistinctiveness, base.minDistinctiveness, 0...10_000)
            limits.maxRangeVerses = count(maxRangeVerses, base.maxRangeVerses, 1...50)
            limits.rangeJoin = number(rangeJoin, base.rangeJoin, 0...600)
            limits.minSharedWords = count(minSharedWords, base.minSharedWords, 1...50)
            limits.paraphraseMaxDelay = number(paraphraseMaxDelay, base.paraphraseMaxDelay, 0...600)
            return limits
        }
    }

    public struct Stats: Sendable, Hashable, Codable {
        public var units = 0
        public var spoken = 0
        public var followUps = 0
        public var quotes = 0
        public var invalid = 0
        public var retracted = 0
        public var expired = 0
        public var accepted = 0
        public var dismissed = 0
        public var repeatsSkipped = 0
        /// Số lần hỏi model (người gọi đếm bằng ``ScriptureSuggester/noteParaphraseAsked()``).
        public var paraphraseAsked = 0
        public var paraphraseOffered = 0
        /// Địa chỉ model đề nghị bị bỏ (không có thật, không chung đủ từ, về quá muộn).
        public var paraphraseRejected = 0

        public init() {}
    }

    /// Chữ dài hơn chừng này ký tự chỉ xét phần cuối.
    static let maxTextCharacters = 2_000
    /// Trùng điểm từ chừng này câu trở lên là cụm công thức: không gợi ý.
    static let maxParallels = 3

    public let detector: SpokenReferenceDetector
    public let limits: Limits
    /// Mới nhất trước.
    public private(set) var suggestions: [ScriptureSuggestion] = []
    public private(set) var anchor: ReferenceAnchor?
    public private(set) var stats = Stats()

    private var bounds: ScriptureBounds?
    private var indexes: [CaptionLanguage: VerseQuoteIndex] = [:]
    private var tails: ReferenceTailDetector
    private var window: [String] = []
    private var windowLanguage: CaptionLanguage?
    private var windowEnd: TimeInterval?
    private var lastTime: TimeInterval = 0
    private var onAir: ScriptureReference?
    private var shownAt: [ScriptureReference: TimeInterval] = [:]
    private var dismissedAt: [ScriptureReference: TimeInterval] = [:]
    /// Lần nghe gần nhất của từng gợi ý (nối dải, đọc tiếp cùng câu làm mới lại).
    private var heardAt: [UUID: TimeInterval] = [:]
    /// Câu nói đã xét, để nhận bản sửa của lớp chốt sớm (cùng `id`).
    private var seenUnits: [UUID: String] = [:]
    private var unitOrder: [UUID] = []
    static let maxRememberedUnits = 64

    public init(detector: SpokenReferenceDetector = .init(), limits: Limits = .init()) {
        self.detector = detector
        self.limits = limits.validated
        self.tails = ReferenceTailDetector(detector: detector)
    }

    // MARK: - Nguồn dữ liệu

    /// Giới hạn chương, câu của bản dịch đang dùng. nil hoặc rỗng: chỉ còn địa chỉ đầy đủ, không kiểm có thật.
    public mutating func setBounds(_ bounds: ScriptureBounds?) {
        self.bounds = bounds
    }

    /// Chỉ mục dò theo lời cho một ngôn ngữ; nil gỡ chỉ mục đó.
    public mutating func setIndex(_ index: VerseQuoteIndex?, for language: CaptionLanguage) {
        indexes[language] = index
    }

    // MARK: - Lời nói

    /// Một câu lời gốc. Gọi lại với cùng `id` là bản sửa của lớp chốt sớm: gợi ý của bản cũ chưa được nhận thì rút.
    public mutating func observe(_ unit: SourceUnit) -> [ScriptureSuggestionEvent] {
        guard unit.language == .vietnamese || unit.language == .english else { return [] }
        var events: [ScriptureSuggestionEvent] = []
        let time = advance(to: unit.startTime)
        let text = String(unit.text.suffix(Self.maxTextCharacters))

        if let previous = seenUnits[unit.id] {
            guard previous != text else { return [] }
            for suggestion in suggestions where suggestion.unitID == unit.id {
                events += remove(suggestion.id, reason: .retracted)
                stats.retracted += 1
            }
            window = []
        }
        remember(unit.id, text: text)
        guard text.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) else {
            return events
        }
        stats.units += 1

        var candidates: [Candidate] = []
        let full = fullReferences(in: text, language: unit.language)
        for item in full {
            candidates.append(
                Candidate(
                    reference: item.reference, kind: .spokenReference, level: .sure, confidence: 1,
                    heard: Self.heard(text, item.range)))
            setAnchor(item.reference, at: time, source: .spoken)
        }
        if limits.useFollowUps, let bounds, !bounds.isEmpty, let current = anchor,
            Self.mayHaveFollowUp(text, language: unit.language)
        {
            let found = detector.detectFollowUps(
                in: text, language: unit.language, anchor: current, bounds: bounds, excluding: full.map(\.range))
            for item in found where isAlive(current, at: time, relative: item.form.isRelative) {
                candidates.append(
                    Candidate(
                        reference: item.reference, kind: .followUp, level: item.form.isRelative ? .likely : .sure,
                        confidence: item.form.isRelative ? 0.6 : 0.9, heard: Self.heard(text, item.range)))
                setAnchor(item.reference, at: time, source: .spoken)
            }
        }
        if candidates.isEmpty {
            events += quote(unit, text: text, at: time)
        } else {
            window = []
            windowLanguage = nil
            for candidate in Self.collapsed(candidates) {
                events += add(candidate, unit: unit, at: time)
            }
        }
        return events
    }

    /// Gỡ gợi ý quá hạn.
    public mutating func tick(now: TimeInterval) -> [ScriptureSuggestionEvent] {
        let time = advance(to: now)
        var events: [ScriptureSuggestionEvent] = []
        for suggestion in suggestions where time - (heardAt[suggestion.id] ?? suggestion.spokenAt) > limits.lifetime {
            events += remove(suggestion.id, reason: .expired)
            stats.expired += 1
        }
        shownAt = shownAt.filter { time - $0.value <= limits.repeatGuard }
        dismissedAt = dismissedAt.filter { time - $0.value <= limits.dismissGuard }
        return events
    }

    /// Câu Kinh Thánh đang trên màn (nil khi không phải Kinh Thánh): thành mốc, gỡ gợi ý trùng.
    public mutating func noteOnAir(
        _ reference: ScriptureReference?, at now: TimeInterval
    ) -> [ScriptureSuggestionEvent] {
        let time = advance(to: now)
        onAir = reference
        guard let reference else {
            if anchor?.source == .onAir { anchor?.setAt = time }
            return []
        }
        setAnchor(reference, at: time, source: .onAir)
        var events: [ScriptureSuggestionEvent] = []
        for suggestion in suggestions where suggestion.reference == reference {
            events += remove(suggestion.id, reason: .onAir)
        }
        return events
    }

    /// Người trực đã bấm gợi ý: địa chỉ thành mốc, gợi ý rời danh sách.
    public mutating func accept(_ id: UUID, at now: TimeInterval) -> [ScriptureSuggestionEvent] {
        let time = advance(to: now)
        guard let suggestion = suggestions.first(where: { $0.id == id }) else { return [] }
        setAnchor(suggestion.reference, at: time, source: .accepted)
        stats.accepted += 1
        return remove(id, reason: .accepted)
    }

    /// Người trực bỏ gợi ý: địa chỉ không gợi ý lại trong `dismissGuard`.
    public mutating func dismiss(_ id: UUID, at now: TimeInterval) -> [ScriptureSuggestionEvent] {
        let time = advance(to: now)
        guard let suggestion = suggestions.first(where: { $0.id == id }) else { return [] }
        dismissedAt[suggestion.reference] = time
        stats.dismissed += 1
        return remove(id, reason: .dismissed)
    }

    /// Người nói mới: quên mốc nghe được và cửa sổ lời nói; giữ mốc người trực đã bấm hay câu đang trên màn.
    public mutating func newSpeaker() {
        if let source = anchor?.source, source == .spoken || source == .quote { anchor = nil }
        window = []
        windowLanguage = nil
        windowEnd = nil
        tails.reset()
    }

    /// Xoá gợi ý, mốc, cửa sổ và trí nhớ chống lặp. Giữ giới hạn, chỉ mục và số liệu thống kê.
    public mutating func reset() {
        suggestions = []
        anchor = nil
        window = []
        windowLanguage = nil
        windowEnd = nil
        onAir = nil
        shownAt = [:]
        dismissedAt = [:]
        heardAt = [:]
        seenUnits = [:]
        unitOrder = []
        tails.reset()
    }

    // MARK: - Lớp A: địa chỉ

    struct Candidate {
        var reference: ScriptureReference
        var kind: ScriptureSuggestion.Kind
        var level: ScriptureSuggestion.Level
        var confidence: Double
        var heard: String
        var alternates: [ScriptureReference] = []
    }

    /// Địa chỉ đầy đủ đã kiểm. Không ra gì theo ngôn ngữ của câu thì thử ngôn ngữ kia, chỉ nhận địa chỉ có chữ số
    /// (người giảng tiếng Việt nói "John 3:16").
    private mutating func fullReferences(in text: String, language: CaptionLanguage) -> [SpokenReference] {
        var found = tails.detect(in: text, language: language)
        if found.isEmpty, text.contains(where: { $0.isASCII && $0.isNumber }) {
            let other: CaptionLanguage = language == .english ? .vietnamese : .english
            found = detector.detect(in: text, language: other).filter { item in
                text[item.range].contains { $0.isASCII && $0.isNumber }
            }
        }
        var result: [SpokenReference] = []
        for item in found {
            guard let checked = checked(item.reference) else {
                stats.invalid += 1
                continue
            }
            var kept = item
            kept.reference = checked
            result.append(kept)
        }
        return result
    }

    private func checked(_ reference: ScriptureReference) -> ScriptureReference? {
        guard let bounds, !bounds.isEmpty else { return reference }
        return bounds.validated(reference)
    }

    /// Mốc còn dùng được: câu đang trên màn luôn còn; còn lại theo tuổi của mốc.
    private func isAlive(_ anchor: ReferenceAnchor, at time: TimeInterval, relative: Bool) -> Bool {
        if anchor.source == .onAir, onAir != nil { return true }
        let age = time - anchor.setAt
        return age <= (relative ? limits.relativeLifetime : limits.anchorLifetime)
    }

    private mutating func setAnchor(
        _ reference: ScriptureReference, at time: TimeInterval, source: ReferenceAnchor.Source
    ) {
        if let made = ReferenceAnchor(reference, at: time, source: source) { anchor = made }
    }

    /// Lọc nhanh trước khi tách từ: địa chỉ nối tiếp luôn có chữ số hoặc một từ khoá chương, câu.
    static func mayHaveFollowUp(_ text: String, language: CaptionLanguage) -> Bool {
        if text.contains(where: { $0.isASCII && $0.isNumber }) { return true }
        let lower = text.lowercased()
        let keywords = language == .english ? ["verse", "chapter"] : ["câu", "đoạn", "chương"]
        return keywords.contains { lower.contains($0) }
    }

    /// Trong một câu nói, gợi ý cả chương bị thay bằng gợi ý câu nằm trong chương đó ("mở sách Giăng đoạn ba và đọc
    /// câu mười sáu" chỉ ra "Giăng 3:16"); địa chỉ trùng chỉ giữ một.
    static func collapsed(_ candidates: [Candidate]) -> [Candidate] {
        var result: [Candidate] = []
        for candidate in candidates {
            if result.contains(where: { $0.reference == candidate.reference }) { continue }
            result.removeAll { earlier in isWholeChapter(earlier.reference, containing: candidate.reference) }
            result.append(candidate)
        }
        return result
    }

    static func isWholeChapter(_ chapter: ScriptureReference, containing other: ScriptureReference) -> Bool {
        guard chapter.ranges.count == 1, let whole = chapter.ranges.first, whole.startVerse == nil,
            whole.startChapter == whole.endChapter, let first = other.ranges.first, first.startVerse != nil
        else { return false }
        return first.book == whole.book && first.startChapter == whole.startChapter
    }

    // MARK: - Lớp B: đọc nguyên văn

    private mutating func quote(_ unit: SourceUnit, text: String, at time: TimeInterval) -> [ScriptureSuggestionEvent] {
        guard limits.useQuotes, let index = indexes[unit.language] else {
            window = []
            return []
        }
        if windowLanguage != unit.language || windowEnd.map({ time - $0 > limits.windowGap }) == true {
            window = []
        }
        windowLanguage = unit.language
        let end = unit.endTime.isFinite ? max(unit.endTime, time) : time
        windowEnd = end
        let keys = VerseQuoteIndex.keys(text, limit: limits.windowWords)
        guard !keys.isEmpty else { return [] }
        window = Array((window + keys).suffix(limits.windowWords))
        let matches = index.matches(window: window, newCount: min(keys.count, window.count))
        guard let top = matches.first else { return [] }
        let ties = matches.filter { abs($0.score - top.score) <= 1e-9 * max(1, top.score) }
        guard ties.count <= Self.maxParallels else { return [] }
        let runnerUp = matches.first { abs($0.score - top.score) > 1e-9 * max(1, top.score) }
        let margin = runnerUp.map { $0.score > 0 ? top.score / $0.score : .infinity } ?? .infinity
        guard let level = level(of: top, margin: margin) else { return [] }
        let confidence = min(1, 0.5 * top.precision + 0.3 * top.coverage + 0.2 * min(1, margin - 1))
        let reference = ScriptureReference(ranges: [.verse(top.entry.book, top.entry.chapter, top.entry.verse)])

        if let events = extendRange(with: top.entry, level: level, confidence: confidence, at: time) {
            setAnchor(reference, at: time, source: .quote)
            return events
        }
        let alternates = ties.dropFirst().map { match in
            ScriptureReference(ranges: [.verse(match.entry.book, match.entry.chapter, match.entry.verse)])
        }
        let candidate = Candidate(
            reference: reference, kind: .quote, level: level, confidence: confidence, heard: Self.heard(text, nil),
            alternates: Array(alternates.prefix(2)))
        setAnchor(reference, at: time, source: .quote)
        return add(candidate, unit: unit, at: time)
    }

    private func level(of match: VerseQuoteIndex.Match, margin: Double) -> ScriptureSuggestion.Level? {
        guard match.distinctiveness >= limits.minDistinctiveness else { return nil }
        if match.matchedWords >= limits.sureWords, match.precision >= limits.surePrecision,
            match.coverage >= limits.sureCoverage, margin >= limits.sureMargin
        {
            return .sure
        }
        if match.matchedWords >= limits.likelyWords, match.precision >= limits.likelyPrecision,
            match.coverage >= limits.likelyCoverage || match.matchedWords >= limits.likelyLongWords,
            margin >= limits.likelyMargin
        {
            return .likely
        }
        return nil
    }

    /// Người giảng đọc tiếp cùng câu, hoặc câu liền sau của một gợi ý đọc nguyên văn còn sống: cập nhật gợi ý đó thay
    /// vì thêm dòng. nil khi không có gợi ý nào để nối.
    private mutating func extendRange(
        with entry: VerseQuoteIndex.Entry, level: ScriptureSuggestion.Level, confidence: Double, at time: TimeInterval
    ) -> [ScriptureSuggestionEvent]? {
        for (position, suggestion) in suggestions.enumerated() where suggestion.kind == .quote {
            guard suggestion.reference.ranges.count == 1, let range = suggestion.reference.ranges.first,
                range.book == entry.book, range.startChapter == entry.chapter, range.endChapter == entry.chapter,
                let first = range.startVerse, let last = range.endVerse
            else { continue }
            let heard = heardAt[suggestion.id] ?? suggestion.spokenAt
            var updated = suggestion
            if (first...last).contains(entry.verse) {
                guard confidence > suggestion.confidence || (level == .sure && suggestion.level == .likely) else {
                    heardAt[suggestion.id] = time
                    return []
                }
                updated.confidence = max(confidence, suggestion.confidence)
                if level == .sure { updated.level = .sure }
            } else if entry.verse == last + 1, time - heard <= limits.rangeJoin,
                last - first + 2 <= limits.maxRangeVerses
            {
                updated.reference = ScriptureReference(ranges: [.verses(entry.book, entry.chapter, first, entry.verse)])
                shownAt[ScriptureReference(ranges: [.verse(entry.book, entry.chapter, entry.verse)])] = time
            } else {
                continue
            }
            heardAt[suggestion.id] = time
            suggestions[position] = updated
            shownAt[updated.reference] = time
            return [.updated(updated)]
        }
        return nil
    }

    // MARK: - Danh sách

    private mutating func add(
        _ candidate: Candidate, unit: SourceUnit, at time: TimeInterval
    ) -> [ScriptureSuggestionEvent] {
        let reference = candidate.reference
        if reference == onAir || suggestions.contains(where: { $0.reference == reference })
            || shownAt[reference].map({ time - $0 <= limits.repeatGuard }) == true
            || dismissedAt[reference].map({ time - $0 <= limits.dismissGuard }) == true
        {
            stats.repeatsSkipped += 1
            return []
        }
        var events: [ScriptureSuggestionEvent] = []
        for earlier in suggestions where earlier.unitID == unit.id {
            let weaker = earlier.level == .likely && candidate.level == .sure
            if weaker || Self.isWholeChapter(earlier.reference, containing: reference) {
                events += remove(earlier.id, reason: .superseded)
            }
        }
        let suggestion = ScriptureSuggestion(
            id: UUID(hashing: "ta1:\(unit.id.uuidString):\(reference.canonical)"), reference: reference,
            kind: candidate.kind, level: candidate.level, confidence: min(max(candidate.confidence, 0), 1),
            language: unit.language, spokenAt: time, unitID: unit.id, heard: candidate.heard,
            alternates: candidate.alternates)
        suggestions.insert(suggestion, at: 0)
        shownAt[reference] = time
        heardAt[suggestion.id] = time
        switch candidate.kind {
        case .spokenReference: stats.spoken += 1
        case .followUp: stats.followUps += 1
        case .quote: stats.quotes += 1
        case .paraphrase: stats.paraphraseOffered += 1
        }
        events.append(.added(suggestion))
        while suggestions.count > limits.maxVisible, let oldest = suggestions.last {
            events += remove(oldest.id, reason: .expired)
            stats.expired += 1
        }
        return events
    }

    private mutating func remove(_ id: UUID, reason: ScriptureSuggestionEvent.Reason) -> [ScriptureSuggestionEvent] {
        guard let position = suggestions.firstIndex(where: { $0.id == id }) else { return [] }
        suggestions.remove(at: position)
        heardAt[id] = nil
        return [.removed(id, reason)]
    }

    private mutating func remember(_ id: UUID, text: String) {
        if seenUnits[id] == nil {
            unitOrder.append(id)
            if unitOrder.count > Self.maxRememberedUnits {
                seenUnits[unitOrder.removeFirst()] = nil
            }
        }
        seenUnits[id] = text
    }

    /// Thời gian của phiên chỉ tiến: NaN, vô cùng hay lùi thì giữ mốc cũ.
    private mutating func advance(to time: TimeInterval) -> TimeInterval {
        if time.isFinite, time > lastTime { lastTime = time }
        return lastTime
    }

    /// Đoạn lời gốc làm căn cứ: quanh `range` nếu có, tối đa ``ScriptureSuggestion/maxHeardCharacters`` ký tự.
    static func heard(_ text: String, _ range: Range<String.Index>?) -> String {
        let limit = ScriptureSuggestion.maxHeardCharacters
        if let range, range.lowerBound >= text.startIndex, range.upperBound <= text.endIndex {
            let piece = String(text[range])
            if piece.count >= limit { return String(piece.prefix(limit)) }
            let before = text[..<range.lowerBound].suffix((limit - piece.count) / 2)
            let after = text[range.upperBound...].prefix(limit - piece.count - before.count)
            return (before + piece + after).trimmingCharacters(in: .whitespaces)
        }
        return String(text.suffix(limit)).trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Diễn ý (TA.1 PR 4)

extension ScriptureSuggester {
    /// Từ không mang nghĩa khi so lời diễn ý với nguyên văn (khoá ``TextWords/key(_:)``). Gồm cả "Chúa", "God" vì có
    /// ở gần như mọi câu.
    static let paraphraseStopwords: Set<String> = [
        "va", "la", "cua", "cho", "nhung", "mot", "cac", "co", "khong", "duoc", "trong", "nay", "do", "thi", "ma", "de",
        "voi", "nhu", "khi", "ta", "toi", "chung", "ho", "no", "se", "da", "dang", "rang", "vi", "ra", "vao", "len",
        "xuong", "ay", "kia", "chua", "duc", "troi", "ngai", "nguoi", "the", "and", "of", "to", "in", "that", "for",
        "is", "was", "are", "be", "he", "you", "it", "not", "with", "as", "they", "them", "shall", "unto", "which",
        "but", "this", "have", "from", "by", "his", "him", "all", "we", "our", "your", "my", "god", "lord",
    ]

    /// Các từ mang nghĩa của một đoạn chữ.
    static func meaningfulWords(_ text: String) -> Set<String> {
        Set(TextWords.split(String(text.prefix(maxTextCharacters))).map(\.key))
            .filter { $0.count >= 2 && !paraphraseStopwords.contains($0) }
    }

    /// Người gọi vừa hỏi model một lần (để đếm thống kê).
    public mutating func noteParaphraseAsked() {
        stats.paraphraseAsked += 1
    }

    /// Nhận địa chỉ model đề nghị cho lời diễn ý `spoken` (câu `unitID`, nói lúc `now`). Mỗi địa chỉ phải:
    /// 1. có thật theo ``ScriptureBounds`` (dải dài hơn `maxRangeVerses` thì cắt);
    /// 2. nguyên văn (qua `verseText`) chung ít nhất `minSharedWords` từ mang nghĩa với `spoken`.
    /// Đạt thì thành gợi ý `paraphrase`, mức `likely`, `confidence` 0,4 đến 0,6 theo số từ chung. Trùng gợi ý đang hiện
    /// hay vừa bỏ, vừa nhận: không thêm. Trả lời về muộn hơn `paraphraseMaxDelay` giây: bỏ hết.
    public mutating func offerParaphrase(
        _ hints: [ScriptureHint], spoken: String, unitID: UUID, language: CaptionLanguage, at now: TimeInterval,
        verseText: (ScriptureReference) -> String?
    ) -> [ScriptureSuggestionEvent] {
        guard limits.useParaphrase, !hints.isEmpty else { return [] }
        let time = advance(to: now)
        guard now.isFinite, time - now <= limits.paraphraseMaxDelay else {
            stats.paraphraseRejected += hints.count
            return []
        }
        let spokenWords = Self.meaningfulWords(spoken)
        let unit = SourceUnit(
            id: unitID, sequence: 0, language: language, text: spoken, startTime: now, endTime: now, segmentIDs: [])
        var events: [ScriptureSuggestionEvent] = []
        for hint in hints.prefix(2) {
            guard let bounds, !bounds.isEmpty, let valid = bounds.validated(hint.reference),
                let reference = Self.trimmed(valid, maxVerses: limits.maxRangeVerses),
                let text = verseText(reference)
            else {
                stats.paraphraseRejected += 1
                continue
            }
            let shared = Self.meaningfulWords(text).intersection(spokenWords).count
            guard shared >= limits.minSharedWords else {
                stats.paraphraseRejected += 1
                continue
            }
            let confidence = min(0.6, 0.4 + 0.05 * Double(shared - limits.minSharedWords))
            let candidate = Candidate(
                reference: reference, kind: .paraphrase, level: .likely, confidence: confidence,
                heard: Self.heard(spoken, nil))
            events += add(candidate, unit: unit, at: time)
        }
        return events
    }

    /// Cắt dải câu còn tối đa `maxVerses` câu đầu; địa chỉ nhiều dải hay cả chương thì giữ nguyên.
    static func trimmed(_ reference: ScriptureReference, maxVerses: Int) -> ScriptureReference? {
        guard reference.ranges.count == 1, let range = reference.ranges.first, let first = range.startVerse,
            let last = range.endVerse, range.startChapter == range.endChapter, last - first + 1 > maxVerses
        else { return reference }
        return ScriptureReference(
            ranges: [.verses(range.book, range.startChapter, first, first + max(1, maxVerses) - 1)])
    }
}
