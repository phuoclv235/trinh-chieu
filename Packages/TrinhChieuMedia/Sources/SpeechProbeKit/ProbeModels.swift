import Foundation

/// Dịch vụ nhận dạng giọng nói thử trong TP.0.
public enum ASRVendor: String, Sendable, CaseIterable, Codable {
    case soniox
    case deepgram
    case speechmatics
    case gemini

    /// Mô hình mặc định, đổi được bằng `--model`.
    public var defaultModel: String {
        switch self {
        case .soniox: "stt-rt-v6"
        case .deepgram: "nova-3"
        case .speechmatics: "enhanced"
        case .gemini: "gemini-3.5-transcribe-live"
        }
    }

    /// Có dịch kèm trong cùng kết nối không.
    public var hasVendorTranslation: Bool {
        switch self {
        case .soniox, .speechmatics: true
        case .deepgram, .gemini: false
        }
    }
}

/// Cách dịch thử.
public enum TranslationMode: String, Sendable, CaseIterable, Codable {
    case none
    /// Dịch kèm của dịch vụ nhận dạng.
    case vendor
    case haiku
    case sonnet
}

/// Ngôn ngữ đặt cho bộ nhận dạng. `auto`: tự nhận Anh hoặc Việt (bản X).
public enum ProbeLanguage: String, Sendable, CaseIterable, Codable {
    case vi
    case en
    case auto
}

/// Một sự kiện trong lần đo. `at` tính bằng giây từ lúc gửi khối âm thanh đầu tiên, theo đồng hồ đơn điệu; vì âm
/// thanh gửi theo nhịp thời gian thật nên `at` cùng thang với giây trong tệp âm thanh.
public struct ProbeEvent: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Codable {
        /// Chữ nháp, dịch vụ còn đổi.
        case partial
        /// Chữ chốt.
        case final
        case translation
        /// Lỗi hoặc cảnh báo của dịch vụ, nối lại phiên.
        case error
    }

    public var kind: Kind
    public var at: TimeInterval
    public var text: String
    /// Mã ngôn ngữ ngắn ("vi", "en") khi dịch vụ trả hoặc theo cấu hình.
    public var language: String?
    public var confidence: Double?
    /// Giây trong tệp âm thanh mà đoạn chữ phủ, khi dịch vụ trả.
    public var audioStart: TimeInterval?
    public var audioEnd: TimeInterval?
    public var detail: String?

    public init(
        kind: Kind, at: TimeInterval, text: String, language: String? = nil, confidence: Double? = nil,
        audioStart: TimeInterval? = nil, audioEnd: TimeInterval? = nil, detail: String? = nil
    ) {
        self.kind = kind
        self.at = at
        self.text = text
        self.language = language
        self.confidence = confidence
        self.audioStart = audioStart
        self.audioEnd = audioEnd
        self.detail = detail
    }

    /// Độ trễ: mốc tới trừ mốc âm thanh kết thúc đoạn. `nil` khi không biết mốc âm thanh.
    public var latency: TimeInterval? {
        audioEnd.map { at - $0 }
    }
}

/// Lỗi cấu hình của công cụ đo.
public enum ProbeError: Error, Sendable, Equatable, CustomStringConvertible {
    case unsupported(String)
    case invalidArgument(String)
    case service(String)

    public var description: String {
        switch self {
        case .unsupported(let message), .invalidArgument(let message), .service(let message): message
        }
    }
}

/// Mã ngôn ngữ ngắn từ thẻ BCP-47 ("vi-VN" thành "vi"); rỗng thành `nil`.
func shortLanguage(_ tag: String?) -> String? {
    guard let tag, !tag.isEmpty else {
        return nil
    }
    return String(tag.split(separator: "-").first ?? Substring(tag)).lowercased()
}
