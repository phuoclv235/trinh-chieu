import Foundation

/// Bộ dịch giả cho công cụ phát lại và test: trả lại chữ nguồn có gắn nhãn ngôn ngữ đích, không gọi mạng.
///
/// Để kết quả qua được ``TranslationOutput/validated(_:for:)`` (không bị coi là sai ngôn ngữ): đích tiếng Anh thì
/// bỏ dấu tiếng Việt ("[en] Vi Duc Chua Troi…"), đích tiếng Việt thì thêm chữ "dịch:" ("[vi] dịch: For God…").
public struct EchoTranslator: TextTranslating {
    public var delay: TimeInterval
    public var clock: (any CaptionClock)?

    /// - Parameters:
    ///   - delay: độ trễ giả mỗi lời gọi, chờ bằng `clock` (mặc định đồng hồ thật).
    public init(delay: TimeInterval = 0, clock: (any CaptionClock)? = nil) {
        self.delay = delay
        self.clock = clock
    }

    public func translate(_ request: TranslationRequest) async throws -> String {
        if delay > 0 {
            try await (clock ?? SystemCaptionClock()).sleep(for: delay)
        }
        try Task.checkCancellation()
        return Self.echo(request)
    }

    public static func echo(_ request: TranslationRequest) -> String {
        let text = TranslationPrompt.flatten(request.text)
        switch request.target {
        case .english: return "[en] " + withoutVietnameseMarks(text)
        case .vietnamese: return "[vi] dịch: " + text
        default: return "[\(request.target.rawValue)] " + text
        }
    }

    /// Bỏ dấu tiếng Việt, giữ hoa thường: "Đức Chúa" → "Duc Chua".
    static func withoutVietnameseMarks(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar {
            case "đ": scalars.append("d")
            case "Đ": scalars.append("D")
            default:
                if !TranslationOutput.vietnameseMarks.contains(scalar) { scalars.append(scalar) }
            }
        }
        return String(scalars).precomposedStringWithCanonicalMapping
    }
}
