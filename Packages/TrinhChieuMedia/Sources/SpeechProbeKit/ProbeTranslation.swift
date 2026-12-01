import Foundation
import LiveCaption

/// Số token một lần gọi mô hình dịch.
public struct TokenUsage: Sendable, Hashable, Codable {
    public var input: Int
    public var output: Int
    public var cacheRead: Int
    public var cacheWrite: Int

    public init(input: Int = 0, output: Int = 0, cacheRead: Int = 0, cacheWrite: Int = 0) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
    }

    public static func + (lhs: TokenUsage, rhs: TokenUsage) -> TokenUsage {
        TokenUsage(
            input: lhs.input + rhs.input, output: lhs.output + rhs.output, cacheRead: lhs.cacheRead + rhs.cacheRead,
            cacheWrite: lhs.cacheWrite + rhs.cacheWrite)
    }
}

/// Giá mô hình dịch, USD mỗi triệu token. Số lấy từ bảng giá Anthropic (bản lưu ngày 2026-11-03); kiểm lại trang giá
/// trước khi viết kết luận.
public struct TranslatorPrice: Sendable, Hashable {
    public var input: Double
    public var output: Double
    public var cacheRead: Double
    /// Ghi lưu đệm 5 phút: 1,25 lần giá vào.
    public var cacheWrite: Double

    public init(input: Double, output: Double, cacheRead: Double, cacheWrite: Double) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
    }

    public static let haiku = TranslatorPrice(input: 0.10, output: 0.50, cacheRead: 0.01, cacheWrite: 0.125)
    public static let sonnet = TranslatorPrice(input: 2, output: 10, cacheRead: 0.10, cacheWrite: 2.5)

    public static func of(_ mode: TranslationMode) -> TranslatorPrice? {
        switch mode {
        case .haiku: .haiku
        case .sonnet: .sonnet
        case .none, .vendor: nil
        }
    }

    /// Chi phí thật (có lưu đệm).
    public func cost(_ usage: TokenUsage) -> Double {
        (Double(usage.input) * input + Double(usage.output) * output + Double(usage.cacheRead) * cacheRead
            + Double(usage.cacheWrite) * cacheWrite) / 1_000_000
    }

    /// Chi phí nếu không có lưu đệm: mọi token vào tính giá thường.
    public func costWithoutCache(_ usage: TokenUsage) -> Double {
        (Double(usage.input + usage.cacheRead + usage.cacheWrite) * input + Double(usage.output) * output)
            / 1_000_000
    }
}

/// Kết quả một lần gọi mô hình dịch.
public struct TranslatorReply: Sendable, Hashable {
    public var text: String
    public var usage: TokenUsage
    /// Mô hình từ chối (`stop_reason: "refusal"`).
    public var refused: Bool

    public init(text: String, usage: TokenUsage = TokenUsage(), refused: Bool = false) {
        self.text = text
        self.usage = usage
        self.refused = refused
    }
}

/// Bộ dịch thử: gửi lời nhắc đã dựng sẵn, trả chữ thô.
public protocol ProbeTranslator: Sendable {
    func translate(_ prompt: TranslationPrompt) async throws -> TranslatorReply
}

// MARK: - Claude Messages API

/// Yêu cầu và trả lời của Claude Messages API, gọi bằng HTTP thô (Swift không có SDK chính thức).
///
/// Dịch cần nhanh: tắt suy nghĩ (Haiku: `disabled`; Sonnet 5.5 không nhận `disabled` nên dùng `between_tools`, không
/// có công cụ nên không suy nghĩ) và `effort: low`. Lời nhắc hệ thống cố định theo cặp ngôn ngữ nên đánh dấu lưu đệm.
/// Sonnet bật dự phòng phía máy chủ khi bị từ chối (`fallbacks: "default"`); Haiku không có dự phòng phía máy chủ.
public enum ClaudeMessages {
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let apiVersion = "2026-10-21"
    public static let fallbackBeta = "server-side-fallback-2026-07-01"

    public static func model(for mode: TranslationMode) -> String? {
        switch mode {
        case .haiku: "claude-haiku-5-5"
        case .sonnet: "claude-sonnet-5-5"
        case .none, .vendor: nil
        }
    }

    public static func body(_ prompt: TranslationPrompt, mode: TranslationMode, fallbacks: Bool) throws -> Data {
        guard let model = model(for: mode) else {
            throw ProbeError.invalidArgument("Cách dịch \(mode.rawValue) không gọi Claude.")
        }
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 1024,
            "system": [["type": "text", "text": prompt.system, "cache_control": ["type": "ephemeral"]]],
            "messages": [["role": "user", "content": prompt.user]],
            "output_config": ["effort": "low"],
            "thinking": ["type": mode == .sonnet ? "between_tools" : "disabled"],
        ]
        if fallbacks, mode == .sonnet {
            body["fallbacks"] = "default"
        }
        return jsonData(body)
    }

    /// Đầu đề HTTP, trừ khoá.
    public static func headers(mode: TranslationMode, fallbacks: Bool) -> [String: String] {
        var headers = ["content-type": "application/json", "anthropic-version": apiVersion]
        if fallbacks, mode == .sonnet {
            headers["anthropic-beta"] = fallbackBeta
        }
        return headers
    }

    public static func parse(_ data: Data) throws -> TranslatorReply {
        let object = try jsonObject(data)
        if object["type"] as? String == "error" {
            let error = object["error"] as? [String: Any]
            let type = error?["type"] as? String ?? ""
            throw ProbeError.service("Claude lỗi \(type): \(error?["message"] as? String ?? "")")
        }
        let blocks = object["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        let usage = object["usage"] as? [String: Any]
        func count(_ key: String) -> Int {
            (usage?[key] as? NSNumber)?.intValue ?? 0
        }
        return TranslatorReply(
            text: text,
            usage: TokenUsage(
                input: count("input_tokens"), output: count("output_tokens"),
                cacheRead: count("cache_read_input_tokens"), cacheWrite: count("cache_creation_input_tokens")),
            refused: object["stop_reason"] as? String == "refusal")
    }
}

// MARK: - Đường ống dịch

/// Một câu đã dịch (hoặc dịch hỏng) trong lần đo.
public struct TranslationRecord: Sendable, Hashable, Codable {
    public var sequence: Int
    public var source: String
    public var sourceLanguage: String
    public var targetLanguage: String
    /// Bản dịch đã làm sạch; rỗng khi hỏng.
    public var translation: String
    /// Giây trong tệp âm thanh lúc câu nguồn kết thúc.
    public var audioEnd: TimeInterval
    /// Mốc gửi yêu cầu và mốc nhận bản dịch, cùng thang với ``ProbeEvent/at``.
    public var requestedAt: TimeInterval
    public var at: TimeInterval
    public var usage: TokenUsage
    /// Thuật ngữ có trong nguồn mà bản dịch không dùng đúng.
    public var glossaryMisses: [String]
    public var error: String?

    public var latency: TimeInterval { at - audioEnd }
}

/// Gom chữ chốt thành câu bằng ``SentenceAssembler`` của ứng dụng, dịch từng câu bằng ``TranslationPrompt`` và
/// ``TranslationOutput`` của ứng dụng: bản đo đo đúng đường ống sẽ chạy trong buổi nhóm.
public actor TranslationPipeline {
    private let translator: any ProbeTranslator
    private let clock: @Sendable () -> TimeInterval
    private let glossary: Glossary
    private let defaultLanguage: String?
    private var assembler: SentenceAssembler
    private var context: [String: [String]] = [:]
    private var pending: [Task<Void, Never>] = []
    public private(set) var records: [TranslationRecord] = []

    /// - Parameter defaultLanguage: ngôn ngữ của chữ chốt không mang nhãn; `nil` (đặt ngôn ngữ tự nhận) là đoán theo
    ///   chữ cái (``TranslationPipeline/guessLanguage(_:)``).
    public init(
        translator: any ProbeTranslator, defaultLanguage: String?, glossary: Glossary = .standard,
        clock: @escaping @Sendable () -> TimeInterval
    ) {
        self.translator = translator
        self.clock = clock
        self.glossary = glossary
        self.defaultLanguage = defaultLanguage
        self.assembler = SentenceAssembler(glossary: glossary)
    }

    /// Nhận một sự kiện của bộ nhận dạng; chỉ chữ chốt có mốc âm thanh được gom.
    public func add(_ event: ProbeEvent) {
        guard event.kind == .final else {
            return
        }
        let end = event.audioEnd ?? event.at
        let language = event.language ?? defaultLanguage ?? Self.guessLanguage(event.text)
        let segment = TranscriptSegment(
            language: CaptionLanguage(rawValue: language), text: event.text, isFinal: true,
            startTime: event.audioStart ?? end, endTime: end, confidence: event.confidence)
        start(assembler.add(segment))
    }

    /// Đoán ngôn ngữ của chữ không mang nhãn: có chữ cái riêng của tiếng Việt (đ, ă, â, ê, ô, ơ, ư hoặc dấu thanh) là
    /// "vi", không thì "en".
    public static func guessLanguage(_ text: String) -> String {
        for scalar in text.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars
        where scalar == "đ" || vietnameseMarks.contains(scalar) {
            return "vi"
        }
        return "en"
    }

    /// Dấu thanh (huyền, sắc, ngã, hỏi, nặng) và dấu mũ, trăng, móc ở dạng tách.
    private static let vietnameseMarks: Set<Unicode.Scalar> = [
        "\u{300}", "\u{301}", "\u{303}", "\u{309}", "\u{323}", "\u{302}", "\u{306}", "\u{31B}",
    ]

    /// Gọi theo nhịp với giây âm thanh hiện tại: cắt câu đang mở khi đã lặng đủ lâu.
    public func tick(at audioTime: TimeInterval) {
        start(assembler.flush(at: audioTime))
    }

    /// Cắt câu còn mở và chờ mọi bản dịch về.
    public func finish() async {
        start(assembler.flush(at: .infinity))
        let tasks = pending
        pending.removeAll()
        for task in tasks {
            await task.value
        }
    }

    private func start(_ units: [SourceUnit]) {
        for unit in units {
            let source = unit.language.rawValue
            guard source == "vi" || source == "en" else {
                continue
            }
            let target = CaptionLanguage(rawValue: RecognizerConfig.target(of: source))
            let request = TranslationRequest(
                text: unit.text, source: unit.language, target: target, context: context[source] ?? [],
                glossary: glossary.matches(in: unit.text, language: unit.language))
            context[source, default: []].append(unit.text)
            context[source] = Array((context[source] ?? []).suffix(TranslationRequest.maxContext))
            let requestedAt = clock()
            let translator = translator
            let sequence = unit.sequence
            let audioEnd = unit.endTime
            pending.append(
                Task {
                    let record = await Self.translate(
                        request, sequence: sequence, audioEnd: audioEnd, requestedAt: requestedAt,
                        translator: translator)
                    self.append(record)
                })
        }
    }

    private func append(_ record: TranslationRecord) {
        var record = record
        record.at = clock()
        records.append(record)
    }

    private static func translate(
        _ request: TranslationRequest, sequence: Int, audioEnd: TimeInterval, requestedAt: TimeInterval,
        translator: any ProbeTranslator
    ) async -> TranslationRecord {
        var record = TranslationRecord(
            sequence: sequence, source: request.text, sourceLanguage: request.source.rawValue,
            targetLanguage: request.target.rawValue, translation: "", audioEnd: audioEnd, requestedAt: requestedAt,
            at: requestedAt, usage: TokenUsage(), glossaryMisses: [], error: nil)
        do {
            let reply = try await translator.translate(TranslationPrompt.make(request))
            record.usage = reply.usage
            if reply.refused {
                record.error = "refusal"
                return record
            }
            do {
                record.translation = try TranslationOutput.validated(reply.text, for: request)
                record.glossaryMisses = TranslationOutput.glossaryMisses(in: record.translation, for: request)
                    .map { $0.text(in: request.target) }
            } catch {
                record.error = "invalid: \(error)"
            }
        } catch {
            record.error = String(describing: error)
        }
        return record
    }
}
