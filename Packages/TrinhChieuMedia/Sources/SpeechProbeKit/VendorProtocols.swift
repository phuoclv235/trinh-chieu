import Foundation

/// Cấu hình một lần nhận dạng.
public struct RecognizerConfig: Sendable, Hashable {
    public var vendor: ASRVendor
    public var model: String
    public var language: ProbeLanguage
    /// Bật dịch kèm của dịch vụ (`--translate vendor`).
    public var vendorTranslation: Bool
    /// Từ riêng gửi cho bộ nhận dạng (thuật ngữ, tên sách).
    public var terms: [String]
    /// Địa chỉ WebSocket thay cho mặc định (vùng khác của dịch vụ).
    public var endpoint: URL?

    public init(
        vendor: ASRVendor, model: String? = nil, language: ProbeLanguage, vendorTranslation: Bool = false,
        terms: [String] = [], endpoint: URL? = nil
    ) {
        self.vendor = vendor
        self.model = model ?? vendor.defaultModel
        self.language = language
        self.vendorTranslation = vendorTranslation
        self.terms = terms
        self.endpoint = endpoint
    }

    /// Kiểm tổ hợp dịch vụ, ngôn ngữ và cách dịch theo tài liệu từng dịch vụ.
    public func validate() throws {
        if vendorTranslation, !vendor.hasVendorTranslation {
            throw ProbeError.unsupported("\(vendor.rawValue) không có dịch kèm; dùng --translate haiku hoặc sonnet.")
        }
        if language == .auto, vendor == .deepgram || vendor == .speechmatics {
            throw ProbeError.unsupported(
                "\(vendor.rawValue) không tự nhận tiếng Việt cùng tiếng Anh; đặt --language vi hoặc en.")
        }
        if vendorTranslation, vendor == .speechmatics, language == .auto {
            throw ProbeError.unsupported("Speechmatics cần biết ngôn ngữ nguồn để dịch.")
        }
    }

    /// Ngôn ngữ đích khi dịch từ `source`.
    public static func target(of source: String) -> String {
        source == "vi" ? "en" : "vi"
    }
}

/// Kết quả đọc một tin nhắn của dịch vụ.
public struct ParseOutput: Sendable, Hashable {
    public var events: [ProbeEvent] = []
    /// Dịch vụ báo đã xong, sẽ đóng kết nối.
    public var finished = false
    /// Gemini, Speechmatics: phiên đã sẵn sàng nhận âm thanh.
    public var setupComplete = false
    /// Gemini: mã để nối lại phiên sau khi bị đóng.
    public var resumptionHandle: String?
    /// Gemini: máy chủ sắp đóng phiên.
    public var goAway = false

    public init() {}
}

func jsonData(_ object: Any) -> Data {
    // Đối tượng do công cụ tự dựng từ chuỗi, số và mảng nên luôn mã hoá được.
    (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
}

func jsonObject(_ data: Data) throws -> [String: Any] {
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw ProbeError.service("Dịch vụ trả dữ liệu không phải đối tượng JSON.")
    }
    return object
}

func number(_ value: Any?) -> Double? {
    (value as? NSNumber)?.doubleValue
}

/// Giới hạn số từ riêng gửi đi, để tin nhắn cấu hình không quá dài.
let maxTerms = 300

// MARK: - Soniox

/// Giao thức WebSocket thời gian thật của Soniox (docs.soniox.com/api-reference/stt/websocket-api).
public enum SonioxProtocol {
    public static let endpoint = URL(string: "wss://stt-rt.soniox.com/transcribe-websocket")!

    public static func startMessage(_ config: RecognizerConfig) -> Data {
        var message: [String: Any] = [
            "model": config.model,
            "audio_format": "s16le",
            "sample_rate": ProbeAudio.sampleRate,
            "num_channels": 1,
            "enable_language_identification": true,
            "enable_endpoint_detection": true,
        ]
        switch config.language {
        case .vi: message["language_hints"] = ["vi"]
        case .en: message["language_hints"] = ["en"]
        case .auto: message["language_hints"] = ["vi", "en"]
        }
        if !config.terms.isEmpty {
            message["context"] = ["terms": Array(config.terms.prefix(maxTerms))]
        }
        if config.vendorTranslation {
            message["translation"] = ["type": "two_way", "language_a": "vi", "language_b": "en"]
        }
        return jsonData(message)
    }

    /// Đọc tin nhắn: mỗi tin gom token chốt thành một đoạn chốt, token nháp thành một đoạn nháp. Token dịch không có
    /// mốc giờ; mốc âm thanh của bản dịch lấy theo đoạn chốt mới nhất.
    public struct Parser: Sendable {
        var lastAudioEnd: TimeInterval?
        /// M26: token chốt của từ cuối chưa chắc đã trọn (Soniox chốt nửa từ ở tin này, nửa sau ở tin sau). Giữ lại tới
        /// khi thấy từ mới bắt đầu (token mở đầu bằng khoảng trắng), điểm ngắt `<end>`/`<fin>`, hay hết phiên.
        var heldFinals: [HeldToken] = []

        struct HeldToken: Sendable {
            var text: String
            var confidence: Double?
            var start: Double?
            var end: Double?
            var language: String?

            init(_ token: [String: Any]) {
                text = token["text"] as? String ?? ""
                confidence = number(token["confidence"])
                start = number(token["start_ms"])
                end = number(token["end_ms"])
                language = token["language"] as? String
            }

            var dictionary: [String: Any] {
                var token: [String: Any] = ["text": text]
                token["confidence"] = confidence
                token["start_ms"] = start
                token["end_ms"] = end
                token["language"] = language
                return token
            }
        }

        public init() {}

        public mutating func parse(_ data: Data, at time: TimeInterval) throws -> ParseOutput {
            let object = try jsonObject(data)
            if let code = object["error_code"] {
                let type = object["error_type"] as? String ?? ""
                let message = object["error_message"] as? String ?? ""
                throw ProbeError.service("Soniox lỗi \(code) \(type): \(message)")
            }
            var output = ParseOutput()
            let tokens = object["tokens"] as? [[String: Any]] ?? []
            var finals: [[String: Any]] = []
            var partials: [[String: Any]] = []
            var translations: [[String: Any]] = []
            var sawBoundary = false
            for token in tokens {
                let text = token["text"] as? String ?? ""
                if text == "<end>" || text == "<fin>" {
                    sawBoundary = true
                    continue
                }
                let isFinal = token["is_final"] as? Bool ?? false
                if token["translation_status"] as? String == "translation" {
                    if isFinal {
                        translations.append(token)
                    }
                } else if isFinal {
                    finals.append(token)
                } else {
                    partials.append(token)
                }
            }
            let finished = object["finished"] as? Bool ?? false
            finals = heldFinals.map(\.dictionary) + finals
            heldFinals = []
            let nextWordStarted = (partials.first?["text"] as? String)?.first?.isWhitespace == true
            if !(sawBoundary || finished || nextWordStarted), let split = Self.incompleteTail(finals) {
                heldFinals = finals[split...].map(HeldToken.init)
                finals.removeSubrange(split...)
            }
            if let event = Self.event(.final, finals, at: time) {
                lastAudioEnd = event.audioEnd ?? lastAudioEnd
                output.events.append(event)
            }
            if let event = Self.event(.partial, partials, at: time) {
                output.events.append(event)
            }
            if var event = Self.event(.translation, translations, at: time) {
                event.audioEnd = lastAudioEnd
                output.events.append(event)
            }
            output.finished = finished
            return output
        }

        /// Chỉ số token đầu của từ cuối khi từ đó có thể chưa trọn: token cuối không kết thúc bằng khoảng trắng hay dấu
        /// câu. `nil` khi không cần giữ gì.
        static func incompleteTail(_ tokens: [[String: Any]]) -> Int? {
            guard let last = tokens.last?["text"] as? String, let lastCharacter = last.last,
                !lastCharacter.isWhitespace, !lastCharacter.isPunctuation
            else {
                return nil
            }
            return tokens.lastIndex { ($0["text"] as? String)?.first?.isWhitespace == true } ?? 0
        }

        static func event(_ kind: ProbeEvent.Kind, _ tokens: [[String: Any]], at time: TimeInterval) -> ProbeEvent? {
            let text = tokens.map { $0["text"] as? String ?? "" }.joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                return nil
            }
            let confidences = tokens.compactMap { number($0["confidence"]) }
            let starts = tokens.compactMap { number($0["start_ms"]) }
            let ends = tokens.compactMap { number($0["end_ms"]) }
            return ProbeEvent(
                kind: kind, at: time, text: text, language: shortLanguage(tokens.first?["language"] as? String),
                confidence: confidences.min(), audioStart: starts.first.map { $0 / 1000 },
                audioEnd: ends.last.map { $0 / 1000 })
        }
    }
}

// MARK: - Deepgram

/// Giao thức WebSocket của Deepgram (developers.deepgram.com). Tiếng Việt của nova-3 chỉ có dạng một ngôn ngữ.
public enum DeepgramProtocol {
    public static let endpoint = URL(string: "wss://api.deepgram.com/v1/listen")!
    /// Tin nhắn chữ báo hết âm thanh.
    public static let closeMessage = #"{"type":"CloseStream"}"#
    /// Deepgram nhận ít từ riêng hơn các dịch vụ khác.
    static let maxKeyterms = 100

    public static func url(_ config: RecognizerConfig) throws -> URL {
        // do-ben: cho phép, URL wss hợp lệ luôn tách được thành phần; công cụ đo TP.0
        var components = URLComponents(url: config.endpoint ?? endpoint, resolvingAgainstBaseURL: false)!
        var items = [
            URLQueryItem(name: "model", value: config.model),
            URLQueryItem(name: "language", value: config.language.rawValue),
            URLQueryItem(name: "encoding", value: "linear16"),
            URLQueryItem(name: "sample_rate", value: String(ProbeAudio.sampleRate)),
            URLQueryItem(name: "channels", value: "1"),
            URLQueryItem(name: "interim_results", value: "true"),
            URLQueryItem(name: "punctuate", value: "true"),
            URLQueryItem(name: "smart_format", value: "true"),
            URLQueryItem(name: "endpointing", value: "300"),
        ]
        items += config.terms.prefix(maxKeyterms).map { URLQueryItem(name: "keyterm", value: $0) }
        components.queryItems = items
        guard let url = components.url else {
            throw ProbeError.invalidArgument("Không dựng được địa chỉ Deepgram.")
        }
        return url
    }

    public static func parse(_ data: Data, at time: TimeInterval, language: ProbeLanguage) throws -> ParseOutput {
        let object = try jsonObject(data)
        var output = ParseOutput()
        switch object["type"] as? String {
        case "Results":
            let channel = object["channel"] as? [String: Any]
            let alternative = (channel?["alternatives"] as? [[String: Any]])?.first
            let text = (alternative?["transcript"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                return output
            }
            let start = number(object["start"])
            let end = start.flatMap { start in number(object["duration"]).map { start + $0 } }
            let detected = (alternative?["languages"] as? [String])?.first
            output.events.append(
                ProbeEvent(
                    kind: object["is_final"] as? Bool == true ? .final : .partial, at: time, text: text,
                    language: shortLanguage(detected) ?? language.rawValue,
                    confidence: number(alternative?["confidence"]), audioStart: start, audioEnd: end))
        case "Metadata":
            output.finished = true
        case "Error":
            let description = object["description"] as? String ?? String(decoding: data, as: UTF8.self)
            throw ProbeError.service("Deepgram lỗi: \(description)")
        default:
            break
        }
        return output
    }
}

// MARK: - Speechmatics

/// Giao thức WebSocket thời gian thật của Speechmatics (docs.speechmatics.com/rt-api-ref).
public enum SpeechmaticsProtocol {
    public static let endpoint = URL(string: "wss://global.rt.speechmatics.com/v2")!

    public static func startMessage(_ config: RecognizerConfig) -> Data {
        var transcription: [String: Any] = [
            "language": config.language.rawValue,
            "enable_partials": true,
            "max_delay": 2,
            "operating_point": config.model,
        ]
        if !config.terms.isEmpty {
            transcription["additional_vocab"] = config.terms.prefix(maxTerms).map { ["content": $0] }
        }
        var message: [String: Any] = [
            "message": "StartRecognition",
            "audio_format": ["type": "raw", "encoding": "pcm_s16le", "sample_rate": ProbeAudio.sampleRate],
            "transcription_config": transcription,
        ]
        if config.vendorTranslation {
            message["translation_config"] = [
                "target_languages": [RecognizerConfig.target(of: config.language.rawValue)], "enable_partials": false,
            ]
        }
        return jsonData(message)
    }

    public static func endMessage(lastSequence: Int) -> Data {
        jsonData(["message": "EndOfStream", "last_seq_no": lastSequence])
    }

    public static func parse(_ data: Data, at time: TimeInterval, language: ProbeLanguage) throws -> ParseOutput {
        let object = try jsonObject(data)
        var output = ParseOutput()
        let results = object["results"] as? [[String: Any]] ?? []
        switch object["message"] as? String {
        case "AddTranscript", "AddPartialTranscript":
            let metadata = object["metadata"] as? [String: Any]
            let text = (metadata?["transcript"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                return output
            }
            let alternatives = results.compactMap { ($0["alternatives"] as? [[String: Any]])?.first }
            let isFinal = object["message"] as? String == "AddTranscript"
            output.events.append(
                ProbeEvent(
                    kind: isFinal ? .final : .partial, at: time, text: text,
                    language: shortLanguage(alternatives.first?["language"] as? String) ?? language.rawValue,
                    confidence: isFinal ? alternatives.compactMap { number($0["confidence"]) }.min() : nil,
                    audioStart: number(metadata?["start_time"]), audioEnd: number(metadata?["end_time"])))
        case "AddTranslation":
            let text = results.compactMap { $0["content"] as? String }.joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                return output
            }
            output.events.append(
                ProbeEvent(
                    kind: .translation, at: time, text: text, language: object["language"] as? String,
                    audioStart: results.compactMap { number($0["start_time"]) }.first,
                    audioEnd: results.compactMap { number($0["end_time"]) }.last))
        case "RecognitionStarted":
            output.setupComplete = true
        case "EndOfTranscript":
            output.finished = true
        case "Warning":
            output.events.append(
                ProbeEvent(
                    kind: .error, at: time, text: object["reason"] as? String ?? "",
                    detail: "warning \(object["type"] as? String ?? "")"))
        case "Error":
            throw ProbeError.service(
                "Speechmatics lỗi \(object["type"] as? String ?? ""): \(object["reason"] as? String ?? "")")
        default:
            break
        }
        return output
    }
}

// MARK: - Gemini Live

/// Giao thức WebSocket của Gemini Live API (ai.google.dev/api/live), dùng làm bộ nhận dạng: chỉ lấy chữ của âm
/// thanh vào (`inputAudioTranscription`), không lấy câu trả lời của mô hình.
public enum GeminiProtocol {
    static let host = "wss://generativelanguage.googleapis.com/ws/"
    static let method = "google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
    // do-ben: cho phép, URL hằng hợp lệ, công cụ đo TP.0
    public static let endpoint = URL(string: host + method)!
    public static let audioEnd = jsonData(["realtimeInput": ["audioStreamEnd": true]])

    /// Khoá đi trong tham số `key` của địa chỉ (cách tài liệu chỉ cho WebSocket). Không in địa chỉ này ra nhật ký.
    public static func url(_ config: RecognizerConfig, key: String) throws -> URL {
        // do-ben: cho phép, URL https hợp lệ luôn tách được thành phần; công cụ đo TP.0
        var components = URLComponents(url: config.endpoint ?? endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "key", value: key)]
        guard let url = components.url else {
            throw ProbeError.invalidArgument("Không dựng được địa chỉ Gemini.")
        }
        return url
    }

    public static func setupMessage(_ config: RecognizerConfig, vocabulary: Bool, resumption: String?) -> Data {
        var transcription: [String: Any] = [:]
        switch config.language {
        case .vi: transcription["languageCodes"] = ["vi-VN"]
        case .en: transcription["languageCodes"] = ["en-US"]
        case .auto: transcription["languageCodes"] = [String]()
        }
        if vocabulary, !config.terms.isEmpty {
            transcription["customVocabulary"] = Array(config.terms.prefix(maxTerms))
        }
        var setup: [String: Any] = [
            "model": "models/\(config.model)",
            "generationConfig": ["responseModalities": ["TEXT"]],
            "inputAudioTranscription": transcription,
        ]
        // Luôn bật nối phiên (khối rỗng) để máy chủ gửi mã nối phiên.
        setup["sessionResumption"] = resumption.map { ["handle": $0] } ?? [String: String]()
        return jsonData(["setup": setup])
    }

    public static func audioMessage(_ chunk: Data) -> Data {
        let audio = ["data": chunk.base64EncodedString(), "mimeType": "audio/pcm;rate=16000"]
        return jsonData(["realtimeInput": ["audio": audio]])
    }

    /// - Parameter offset: giây trong tệp âm thanh lúc phiên hiện tại bắt đầu (mốc của Gemini tính từ đầu phiên).
    public static func parse(
        _ data: Data, at time: TimeInterval, offset: TimeInterval, language: ProbeLanguage
    ) throws -> ParseOutput {
        let object = try jsonObject(data)
        var output = ParseOutput()
        if object["setupComplete"] != nil {
            output.setupComplete = true
        }
        if let update = object["sessionResumptionUpdate"] as? [String: Any], update["resumable"] as? Bool == true,
            let handle = update["newHandle"] as? String, !handle.isEmpty
        {
            output.resumptionHandle = handle
        }
        if object["goAway"] != nil {
            output.goAway = true
            output.events.append(ProbeEvent(kind: .error, at: time, text: "", detail: "goAway"))
        }
        if let error = object["error"] as? [String: Any] {
            throw ProbeError.service("Gemini lỗi: \(error["message"] as? String ?? "")")
        }
        guard let content = object["serverContent"] as? [String: Any] else {
            return output
        }
        let fallback = language == .auto ? nil : language.rawValue
        if let interim = content["interimInputTranscription"] as? [String: Any],
            let text = (interim["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        {
            output.events.append(
                ProbeEvent(
                    kind: .partial, at: time, text: text,
                    language: shortLanguage(interim["languageCode"] as? String) ?? fallback))
        }
        if let final = content["inputTranscription"] as? [String: Any],
            let text = (final["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        {
            output.events.append(
                ProbeEvent(
                    kind: .final, at: time, text: text,
                    language: shortLanguage(final["languageCode"] as? String) ?? fallback,
                    audioStart: duration(final["startOffset"]).map { $0 + offset },
                    audioEnd: duration(final["endOffset"]).map { $0 + offset }))
        }
        return output
    }

    /// Thời lượng dạng JSON của protobuf ("1.500s") ra giây.
    static func duration(_ value: Any?) -> TimeInterval? {
        guard let text = value as? String, text.hasSuffix("s") else {
            return number(value)
        }
        return TimeInterval(text.dropLast())
    }
}
