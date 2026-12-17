import Foundation
import VietText

/// Cổng của gợi ý diễn ý (TA.1 PR 4): quyết định có hỏi model cho một câu không. Thuần, tất định.
///
/// Chỉ hỏi khi câu (gom tối đa ``Limits/maxUnits`` câu liền nhau) có từ báo hiệu ("Kinh Thánh chép", "Jesus said")
/// và đủ từ; lớp A, B vừa ra thẻ thì im; có trần lời gọi theo khoảng cách và theo giờ; một lời gọi một lúc.
public struct ParaphraseGate: Sendable, Codable {
    public struct Limits: Sendable, Hashable, Codable {
        /// Tối đa một lời gọi mỗi chừng này giây.
        public var minInterval: TimeInterval = 10
        public var maxPerHour = 120
        /// Gom chưa đủ từ thì chưa hỏi.
        public var minWords = 8
        /// Gom tối đa chừng này câu liền nhau.
        public var maxUnits = 3
        public var maxCharacters = 600
        /// Lớp A, B vừa ra thẻ: không hỏi trong chừng này giây.
        public var quietAfterSuggestion: TimeInterval = 8
        /// Hai câu cách nhau hơn chừng này giây thì không gom chung.
        public var maxGap: TimeInterval = 20

        public init() {}
    }

    public enum Decision: Sendable, Hashable {
        case skip
        /// Hỏi model với `text`; `unitIDs` là các câu đã gom, câu cuối là câu vừa nghe.
        case ask(text: String, unitIDs: [UUID])
    }

    private struct Pending: Sendable, Codable {
        var id: UUID
        var text: String
        var endTime: TimeInterval
    }

    public let limits: Limits
    /// Đang có lời gọi chưa xong (``finish()`` chưa được gọi).
    public private(set) var isAsking = false
    private var pending: [Pending] = []
    private var askTimes: [TimeInterval] = []
    private var quietUntil: TimeInterval = -.infinity

    public init(limits: Limits = .init()) {
        self.limits = limits
    }

    /// Xét một câu vừa nghe. `hadLocalSuggestion`: lớp A hoặc B đã ra gợi ý cho câu này.
    public mutating func consider(_ unit: SourceUnit, hadLocalSuggestion: Bool, now: TimeInterval) -> Decision {
        guard now.isFinite else { return .skip }
        if hadLocalSuggestion {
            quietUntil = now + limits.quietAfterSuggestion
            pending.removeAll()
            return .skip
        }
        if now < quietUntil {
            pending.removeAll()
            return .skip
        }
        let text = String(unit.text.suffix(limits.maxCharacters))
        if let last = pending.last, unit.startTime.isFinite, unit.startTime - last.endTime > limits.maxGap {
            pending.removeAll()
        }
        pending.removeAll { $0.id == unit.id }
        pending.append(Pending(id: unit.id, text: text, endTime: unit.endTime.isFinite ? unit.endTime : now))
        if pending.count > limits.maxUnits { pending.removeFirst(pending.count - limits.maxUnits) }

        let combined = pending.map(\.text).joined(separator: " ")
        let words = combined.split(whereSeparator: \.isWhitespace).count
        guard words >= limits.minWords, Self.hasCue(combined, language: unit.language), !isAsking else { return .skip }
        askTimes.removeAll { now - $0 >= 3_600 }
        if let last = askTimes.last, now - last < limits.minInterval { return .skip }
        guard askTimes.count < limits.maxPerHour else { return .skip }

        askTimes.append(now)
        isAsking = true
        let ids = pending.map(\.id)
        pending.removeAll()
        return .ask(text: String(combined.suffix(limits.maxCharacters)), unitIDs: ids)
    }

    /// Lời gọi vừa xong (có hay không có kết quả).
    public mutating func finish() {
        isAsking = false
    }

    public mutating func reset() {
        isAsking = false
        pending.removeAll()
        askTimes.removeAll()
        quietUntil = -.infinity
    }

    // MARK: - Từ báo hiệu

    /// Cụm báo hiệu (đã gộp dấu, so theo ranh giới từ).
    static let cues: [String] = [
        // Tiếng Việt
        "kinh thanh chep", "kinh thanh noi", "kinh thanh day", "loi chua", "chua phan", "chua gie xu phan",
        "duc chua gie xu phan", "chua jesus phan", "co loi chep", "nhu da chep", "tac gia thi thien", "trong sach",
        "trong thu", "an du", "ngu ngon", "cau chuyen ve", "chuyen nguoi",
        // Tiếng Anh
        "the bible says", "scripture says", "as it is written", "it is written", "jesus said", "the lord said",
        "paul says", "paul writes", "paul wrote", "the psalmist", "the prophet", "the parable of", "the story of",
        "in the book of", "in his letter",
    ]

    /// Cụm hai vế: người nói (đứng trước) rồi động từ (trong vài từ sau).
    static let speakerCues: [(speaker: String, verbs: [String])] = [
        ("su do", ["noi", "viet", "day", "chep"]),
        ("tien tri", ["noi", "viet", "phan", "chep"]),
    ]

    /// Câu có từ báo hiệu không (so trên chữ đã gộp dấu, theo ranh giới từ; xét cả hai ngôn ngữ vì người giảng hay xen).
    public static func hasCue(_ text: String, language: CaptionLanguage) -> Bool {
        let folded = VietText.foldLoose(String(text.prefix(4_000)))
        guard !folded.isEmpty else { return false }
        let padded = " " + folded + " "
        if cues.contains(where: { padded.contains(" " + $0 + " ") }) { return true }
        let words = folded.split(separator: " ").map(String.init)
        for (speaker, verbs) in speakerCues {
            let parts = speaker.split(separator: " ").map(String.init)
            guard parts.count <= words.count else { continue }
            for start in 0...(words.count - parts.count) where Array(words[start..<start + parts.count]) == parts {
                let after = words[(start + parts.count)..<min(words.count, start + parts.count + 6)]
                if after.contains(where: verbs.contains) { return true }
            }
        }
        return false
    }
}
