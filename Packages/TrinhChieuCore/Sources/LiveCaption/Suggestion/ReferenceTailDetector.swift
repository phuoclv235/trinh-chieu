import Foundation
import Scripture

/// Nhận địa chỉ Kinh Thánh trong từng câu nói, có nối các từ cuối của câu trước cùng ngôn ngữ: lớp chốt sớm có thể cắt
/// "Giăng ba" và "câu mười sáu" thành hai câu. Chỉ trả địa chỉ chạm tới chữ của câu này và chưa có trong riêng phần
/// nối, nên một địa chỉ không bị nhận hai lần. Dùng chung cho ``CaptionSession`` và bộ gợi ý câu (TA.1).
public struct ReferenceTailDetector: Sendable {
    public let detector: SpokenReferenceDetector
    /// Số từ cuối của câu trước được nối vào.
    public let contextWords: Int
    private var tails: [CaptionLanguage: String] = [:]

    public init(
        detector: SpokenReferenceDetector = .init(), contextWords: Int = DraftStabilizer.referenceContextWords
    ) {
        self.detector = detector
        self.contextWords = max(0, contextWords)
    }

    /// Địa chỉ trong `text`; `range` của kết quả chỉ vào `text`. Ghi nhớ các từ cuối của `text` cho câu sau.
    public mutating func detect(in text: String, language: CaptionLanguage) -> [SpokenReference] {
        let words = text.split(whereSeparator: \.isWhitespace)
        let previous = tails[language]
        let kept = ((previous.map { [$0] } ?? []) + words.map(String.init))
            .joined(separator: " ").split(whereSeparator: \.isWhitespace)
            .suffix(contextWords)
        tails[language] = kept.joined(separator: " ")
        guard let tail = previous, !tail.isEmpty else {
            return detector.detect(in: text, language: language)
        }
        let prefix = tail + " "
        let combined = prefix + text
        let prefixCount = prefix.count
        var earlier: Set<ScriptureReference>?
        var found: [SpokenReference] = []
        for reference in detector.detect(in: combined, language: language) {
            let end = combined.distance(from: combined.startIndex, to: reference.range.upperBound)
            let offset = combined.distance(from: combined.startIndex, to: reference.range.lowerBound)
            guard end > prefixCount else { continue }
            // Bắt đầu trong phần nối và đã có trong riêng phần nối: lần nhắc cũ. Nằm trọn trong câu này: lần nhắc mới.
            if offset < prefixCount {
                let known = earlier ?? Set(detector.detect(in: tail, language: language).map(\.reference))
                earlier = known
                if known.contains(reference.reference) { continue }
            }
            let start = max(offset - prefixCount, 0)
            let lower = text.index(text.startIndex, offsetBy: min(start, text.count))
            let upper = text.index(text.startIndex, offsetBy: min(end - prefixCount, text.count))
            var mapped = reference
            mapped.range = lower..<max(lower, upper)
            found.append(mapped)
        }
        return found
    }

    /// Quên phần nối của mọi ngôn ngữ (người nói mới, phiên mới).
    public mutating func reset() {
        tails = [:]
    }
}
