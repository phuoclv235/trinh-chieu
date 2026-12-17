import Foundation

/// Ngôn ngữ của lời gốc và phụ đề. Chặng này chỉ có "vi" và "en"; kiểu mở để thêm tiếng khác không phá vỡ.
public struct CaptionLanguage: RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable {
    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let vietnamese = CaptionLanguage(rawValue: "vi")
    public static let english = CaptionLanguage(rawValue: "en")
    /// Chưa rõ (mã `und` của BCP 47): bộ chuyển đổi nhận dạng gắn khi nhà cung cấp không báo ngôn ngữ; Hệ thống tự
    /// đoán bằng ``LanguageGuesser`` (TP.3b).
    public static let undetermined = CaptionLanguage(rawValue: "und")

    public var codingKey: any CodingKey { LanguageKey(stringValue: rawValue) }

    public init?<T: CodingKey>(codingKey: T) {
        self.init(rawValue: codingKey.stringValue)
    }

    private struct LanguageKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}

/// Một đoạn lời gốc do bộ nhận dạng trả về.
public struct TranscriptSegment: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var language: CaptionLanguage
    /// Chữ đã chuẩn hoá NFC.
    public var text: String
    /// `false` là bản nháp, bộ nhận dạng còn đổi.
    public var isFinal: Bool
    /// Giây tính từ lúc bắt đầu phiên.
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    /// 0...1 nếu bộ máy trả.
    public var confidence: Double?

    public init(
        id: UUID = UUID(), language: CaptionLanguage, text: String, isFinal: Bool, startTime: TimeInterval,
        endTime: TimeInterval, confidence: Double? = nil
    ) {
        self.id = id
        self.language = language
        self.text = text.precomposedStringWithCanonicalMapping
        self.isFinal = isFinal
        self.startTime = startTime
        self.endTime = endTime
        self.confidence = confidence
    }
}

/// Nguồn của một dòng phụ đề.
public enum CaptionOrigin: Sendable, Hashable, Codable {
    /// Dịch máy.
    case machine
    /// Nguyên văn từ bản dịch Kinh Thánh.
    case scripture(translation: String, reference: String)
    /// Lời gốc đã đúng ngôn ngữ đích.
    case passthrough
    /// Bản dịch sẵn của một dòng trang chiếu mà người giảng đọc đúng (TP.8). Vẽ như dịch máy; bảng Phiên dịch và
    /// thống kê phân biệt được.
    case prepared
}

/// Một dòng phụ đề đã sẵn sàng hiển thị trong một ngôn ngữ.
///
/// Chỉ dòng đã chốt (từ đoạn lời gốc `isFinal`) mới được tạo thành `CaptionLine`; bản nháp không bao giờ vào
/// ``CaptionComposer``.
public struct CaptionLine: Sendable, Hashable, Codable, Identifiable {
    /// Bằng `id` của ``TranscriptSegment`` gốc, hoặc id phần đã tách (xem ``CaptionComposer``).
    public var id: UUID
    public var text: String
    public var origin: CaptionOrigin
    public var readyAt: Date
    /// Độ tin cậy của đoạn gốc (0...1) nếu bộ máy trả. Thêm so với đặc tả để ``CaptionComposer`` áp quy tắc 6.
    public var confidence: Double?

    public init(id: UUID, text: String, origin: CaptionOrigin = .machine, readyAt: Date, confidence: Double? = nil) {
        self.id = id
        self.text = text
        self.origin = origin
        self.readyAt = readyAt
        self.confidence = confidence
    }
}

/// Ảnh chụp phụ đề cho mọi ngôn ngữ tại một thời điểm.
public struct CaptionFrame: Sendable, Hashable, Codable {
    /// Tối đa `CaptionLayout.maxLines` dòng mỗi tiếng, dòng cũ trước.
    public var lines: [CaptionLanguage: [CaptionLine]]

    public init(lines: [CaptionLanguage: [CaptionLine]] = [:]) {
        self.lines = lines
    }

    /// Không tiếng nào có dòng.
    public var isEmpty: Bool { lines.values.allSatisfy(\.isEmpty) }
}

// MARK: - Giao thức cho bộ máy nhận dạng và dịch (TP.2, TP.3 cài đặt)

/// Bộ nhận dạng lời nói.
public protocol SpeechTranscribing: Sendable {
    /// Nhận âm thanh PCM 16 kHz, một kênh, Int16; trả dòng sự kiện. Kết thúc dòng khi `finish()` hoặc lỗi.
    func start(
        languages: [CaptionLanguage], hints: [String]
    ) async throws -> AsyncThrowingStream<TranscriptSegment, any Error>
    func append(_ samples: [Int16]) async
    func finish() async
}

/// Bộ dịch chữ.
public protocol TextTranslating: Sendable {
    func translate(_ request: TranslationRequest) async throws -> String
}

/// Một yêu cầu dịch.
public struct TranslationRequest: Sendable, Hashable {
    public var text: String
    public var source: CaptionLanguage
    public var target: CaptionLanguage
    /// Tối đa 3 đoạn trước, cùng ngôn ngữ nguồn.
    public var context: [String]
    /// Chỉ các mục xuất hiện trong `text`.
    public var glossary: [GlossaryEntry]
    /// Bối cảnh trang chiếu (TP.8), chỉ khi người giảng đang nói theo trang; `nil` như trước TP.8.
    public var slide: SlideContext?
    /// Ghi chú về người đang nói (TA.4, hồ sơ người nói); `nil` như trước TA.4.
    public var speakerNote: String?

    public static let maxContext = 8

    public init(
        text: String, source: CaptionLanguage, target: CaptionLanguage, context: [String] = [],
        glossary: [GlossaryEntry] = [], slide: SlideContext? = nil, speakerNote: String? = nil
    ) {
        self.text = text
        self.source = source
        self.target = target
        self.context = Array(context.suffix(Self.maxContext))
        self.glossary = glossary
        self.slide = slide
        self.speakerNote = speakerNote
    }
}
