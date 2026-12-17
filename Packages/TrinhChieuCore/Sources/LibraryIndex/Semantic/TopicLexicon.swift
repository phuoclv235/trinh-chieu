import Foundation
import VietText

/// Bảng chủ đề cho Tìm rộng (TA.5 PR 1): mở rộng câu hỏi bằng các cụm cùng chủ đề, để tìm ra bài hát, câu Kinh Thánh
/// nói về một ý dù lời không chứa đúng chữ đã gõ ("bài hát về sự bình an" ra cả bài nói về yên ủi, lo lắng).
///
/// Nội dung nằm ở `Resources/topics.json` (Phuoc xem lại, đây là nội dung chứ không phải mã). Mọi so khớp chạy trên chữ
/// đã gộp dấu và bỏ dấu câu (``VietText/foldLoose(_:)``), nên gõ không dấu cho cùng kết quả.
public struct TopicLexicon: Sendable {
    /// Một chủ đề: các cụm tiếng Việt và tiếng Anh cùng ý.
    public struct Topic: Sendable, Hashable, Codable {
        public var id: String
        public var vi: [String]
        public var en: [String]

        public init(id: String, vi: [String], en: [String]) {
            self.id = id
            self.vi = vi
            self.en = en
        }
    }

    /// Một từ hay cụm dùng để tìm. `text` đã gộp dấu, các từ cách nhau một khoảng trắng.
    public struct Term: Sendable, Hashable {
        public var text: String
        public var weight: Double
        /// Từ người dùng gõ (không phải từ mở rộng theo chủ đề).
        public var isOriginal: Bool

        public init(text: String, weight: Double, isOriginal: Bool) {
            self.text = text
            self.weight = weight
            self.isOriginal = isOriginal
        }
    }

    /// Trọng số của từ gốc.
    public static let originalWeight = 1.0
    /// Trọng số của từ mở rộng theo chủ đề.
    public static let expandedWeight = 0.35
    /// Câu hỏi dài hơn chừng này ký tự bị cắt.
    public static let maximumQueryLength = 500

    public let topics: [Topic]
    /// Từ dừng (đã gộp dấu), có thể là cụm nhiều từ ("bai hat").
    public let stopwords: Set<String>
    /// Cụm đã gộp của từng chủ đề, cùng thứ tự với `topics`.
    private let foldedTopics: [[String]]
    /// Số từ nhiều nhất của một cụm từ dừng.
    private let longestStopword: Int

    public init(topics: [Topic], stopwords: [String] = []) {
        self.topics = topics
        let foldedStops = Set(stopwords.map(VietText.foldLoose).filter { !$0.isEmpty })
        self.stopwords = foldedStops
        longestStopword = foldedStops.map { $0.split(separator: " ").count }.max() ?? 0
        foldedTopics = topics.map { topic in
            var seen = Set<String>()
            return (topic.vi + topic.en).map(VietText.foldLoose).filter { !$0.isEmpty && seen.insert($0).inserted }
        }
    }

    /// Bảng đi kèm ứng dụng. Tệp thiếu hay hỏng thì bảng rỗng (Tìm rộng chỉ còn tìm HOẶC theo từ gốc), không sập.
    public static let bundled: TopicLexicon = {
        guard let url = Bundle.module.url(forResource: "topics", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return TopicLexicon(topics: []) }
        return decode(data) ?? TopicLexicon(topics: [])
    }()

    /// Đọc bảng từ JSON (`{"stopwords": [...], "topics": [...]}`); sai dạng thì `nil`.
    public static func decode(_ data: Data) -> TopicLexicon? {
        struct File: Decodable {
            var stopwords: [String]?
            var topics: [Topic]
        }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        return TopicLexicon(topics: file.topics, stopwords: file.stopwords ?? [])
    }

    /// Các chủ đề có ít nhất một cụm nằm trọn trong câu hỏi (theo ranh giới từ).
    public func matchedTopics(_ query: String) -> [Topic] {
        let padded = " " + Self.fold(query) + " "
        return zip(topics, foldedTopics).compactMap { topic, phrases in
            phrases.contains { padded.contains(" " + $0 + " ") } ? topic : nil
        }
    }

    /// Từ gốc của câu hỏi (trọng số ``originalWeight``) rồi các cụm cùng chủ đề (``expandedWeight``), bỏ từ dừng và cụm
    /// đã có trong câu hỏi, không trùng, tối đa `limit` từ.
    public func expand(_ query: String, limit: Int = 24) -> [Term] {
        guard limit > 0 else { return [] }
        let folded = Self.fold(query)
        let words = folded.split(separator: " ").map(String.init)
        var terms: [Term] = []
        var seen = Set<String>()
        for word in removingStopwords(words) where seen.insert(word).inserted {
            terms.append(Term(text: word, weight: Self.originalWeight, isOriginal: true))
        }
        let padded = " " + folded + " "
        for phrases in foldedTopics {
            guard phrases.contains(where: { padded.contains(" " + $0 + " ") }) else { continue }
            for phrase in phrases where !padded.contains(" " + phrase + " ") && !stopwords.contains(phrase) {
                if seen.insert(phrase).inserted {
                    terms.append(Term(text: phrase, weight: Self.expandedWeight, isOriginal: false))
                }
            }
        }
        return Array(terms.prefix(limit))
    }

    /// Gộp dấu, bỏ dấu câu, cắt độ dài.
    static func fold(_ query: String) -> String {
        VietText.foldLoose(String(query.prefix(maximumQueryLength)))
    }

    /// Bỏ từ dừng, ưu tiên cụm dài nhất tại mỗi vị trí ("bai hat" trước "bai").
    private func removingStopwords(_ words: [String]) -> [String] {
        guard longestStopword > 0 else { return words }
        var result: [String] = []
        var index = 0
        while index < words.count {
            var skipped = 0
            var length = min(longestStopword, words.count - index)
            while length > 0 {
                if stopwords.contains(words[index..<index + length].joined(separator: " ")) {
                    skipped = length
                    break
                }
                length -= 1
            }
            if skipped > 0 {
                index += skipped
            } else {
                result.append(words[index])
                index += 1
            }
        }
        return result
    }
}
