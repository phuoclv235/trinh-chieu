import Foundation
import Scripture

/// Một gợi ý câu Kinh Thánh trên màn điều khiển. Không bao giờ tự lên đầu ra: người trực bấm thì giao diện mới gọi
/// lệnh đưa câu lên (TA.1).
public struct ScriptureSuggestion: Sendable, Hashable, Identifiable, Codable {
    public enum Kind: String, Sendable, Codable {
        /// Địa chỉ nói rõ có tên sách.
        case spokenReference
        /// Địa chỉ nối tiếp không có tên sách ("câu 17", "chương sau").
        case followUp
        /// Câu đọc nguyên văn mà không nói địa chỉ.
        case quote
        /// Lời diễn ý (PR 4, tuỳ chọn).
        case paraphrase
    }

    public enum Level: String, Sendable, Codable { case sure, likely }

    /// Suy ra tất định từ `id` của câu nói và địa chỉ.
    public var id: UUID
    public var reference: ScriptureReference
    public var kind: Kind
    public var level: Level
    /// 0...1, để xếp thứ tự.
    public var confidence: Double
    /// Ngôn ngữ của lời nói.
    public var language: CaptionLanguage
    /// Giây của phiên lúc nghe được.
    public var spokenAt: TimeInterval
    public var unitID: UUID
    /// Đoạn lời gốc làm căn cứ, tối đa ``maxHeardCharacters`` ký tự.
    public var heard: String
    /// Câu song song trùng điểm (tối đa 2).
    public var alternates: [ScriptureReference]

    public static let maxHeardCharacters = 120

    public init(
        id: UUID, reference: ScriptureReference, kind: Kind, level: Level, confidence: Double,
        language: CaptionLanguage, spokenAt: TimeInterval, unitID: UUID, heard: String,
        alternates: [ScriptureReference] = []
    ) {
        self.id = id
        self.reference = reference
        self.kind = kind
        self.level = level
        self.confidence = confidence
        self.language = language
        self.spokenAt = spokenAt
        self.unitID = unitID
        self.heard = heard
        self.alternates = alternates
    }
}

/// Thay đổi của danh sách gợi ý, để giao diện vẽ lại từng thẻ.
public enum ScriptureSuggestionEvent: Sendable, Hashable {
    case added(ScriptureSuggestion)
    /// Dải câu nối dài, mức tin tăng.
    case updated(ScriptureSuggestion)
    case removed(UUID, Reason)

    public enum Reason: String, Sendable, Codable {
        case expired, superseded, retracted, onAir, dismissed, accepted
    }
}
