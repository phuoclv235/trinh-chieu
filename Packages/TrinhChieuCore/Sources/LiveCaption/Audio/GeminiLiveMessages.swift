import CoreModel
import Foundation

/// Thông điệp WebSocket của Gemini Live API (ai.google.dev/api/live) khi dùng làm bộ nhận dạng: chỉ lấy chữ của âm
/// thanh vào (`inputAudioTranscription`), không lấy câu trả lời của mô hình. Theo mã `SpeechProbe` đã chạy được
/// với dịch vụ thật ở TP.0 (PR #63). Thuần dữ liệu; kết nối mạng và khoá thuộc bộ chuyển đổi phía Mac (TP.2 PR 2).
public enum GeminiLiveMessages {
    public static let defaultModel = "gemini-3.5-transcribe-live"
    static let host = "wss://generativelanguage.googleapis.com/ws/"
    static let method = "google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
    // do-ben: cho phép, URL hằng hợp lệ
    public static let endpoint = URL(string: host + method)!
    /// Giới hạn số từ gợi ý gửi đi, để tin cấu hình không quá dài.
    public static let maxHints = 300
    /// Số mẫu lớn nhất trong một tin âm thanh (1 giây); khung dài hơn được chia nhiều tin.
    public static let maxSamplesPerMessage = 16_000

    /// Địa chỉ kèm khoá trong tham số `key` (cách tài liệu chỉ cho WebSocket). Không bao giờ in địa chỉ này ra nhật ký.
    public static func url(key: String, endpoint: URL = endpoint) -> URL? {
        guard !key.isEmpty, var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.queryItems = [URLQueryItem(name: "key", value: key)]
        return components.url
    }

    /// Tin cấu hình đầu phiên. Gắn mã của mọi ngôn ngữ trong cặp đang chọn để dịch vụ chỉ nhận trong cặp đó (Phuoc
    /// 2026-12-02: "chỉ giới hạn trong đó để tránh dịch bậy"); nhãn từng câu Hệ thống tự đoán ở ``LanguageGuesser``.
    /// `restrictLanguages` false (dịch vụ từ chối nhiều mã) thì nhiều ngôn ngữ để dịch vụ tự nhận. Luôn bật nối phiên.
    public static func setup(
        model: String = defaultModel, languages: [CaptionLanguage], hints: [String], resumption: String? = nil,
        restrictLanguages: Bool = true
    ) -> Data {
        var transcription: [String: Any] = [:]
        let codes = languages.count == 1 || restrictLanguages ? languages.compactMap(languageCode) : []
        transcription["languageCodes"] = codes
        let cleanHints = hints.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if resumption == nil, !cleanHints.isEmpty {
            transcription["customVocabulary"] = Array(cleanHints.prefix(maxHints))
        }
        let setup: [String: Any] = [
            "model": "models/\(model)",
            "generationConfig": ["responseModalities": ["TEXT"]],
            "inputAudioTranscription": transcription,
            "sessionResumption": resumption.map { ["handle": $0] } ?? [String: String](),
        ]
        return json(["setup": setup])
    }

    /// Âm thanh PCM 16 kHz một kênh Int16, little-endian, mỗi tin tối đa ``maxSamplesPerMessage`` mẫu.
    public static func audio(_ samples: [Int16]) -> [Data] {
        guard !samples.isEmpty else { return [] }
        var messages = [Data]()
        var offset = 0
        while offset < samples.count {
            let end = min(offset + maxSamplesPerMessage, samples.count)
            var bytes = Data(capacity: (end - offset) * 2)
            for sample in samples[offset..<end] {
                let value = UInt16(bitPattern: sample.littleEndian)
                bytes.append(UInt8(truncatingIfNeeded: value))
                bytes.append(UInt8(truncatingIfNeeded: value >> 8))
            }
            let blob = ["data": bytes.base64EncodedString(), "mimeType": "audio/pcm;rate=16000"]
            messages.append(json(["realtimeInput": ["audio": blob]]))
            offset = end
        }
        return messages
    }

    /// Báo hết luồng âm thanh (SpeechGate đóng lâu, hoặc Tắt phiên dịch): dịch vụ chốt phần đang nghe.
    public static let audioStreamEnd = json(["realtimeInput": ["audioStreamEnd": true]])

    static func languageCode(_ language: CaptionLanguage) -> String? {
        switch language {
        case .vietnamese: "vi-VN"
        case .english: "en-US"
        default: nil
        }
    }

    static func language(fromCode code: String?) -> CaptionLanguage {
        guard let code = code?.lowercased(), !code.isEmpty else { return .undetermined }
        if code == "vi" || code.hasPrefix("vi-") { return .vietnamese }
        if code == "en" || code.hasPrefix("en-") { return .english }
        return .undetermined
    }

    static func json(_ object: [String: Any]) -> Data {
        // Đối tượng tự dựng từ chuỗi, số, mảng và từ điển nên luôn mã hoá được; lỗi thì trả rỗng, không sập.
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }
}

/// Một sự kiện đọc được từ tin của Gemini Live.
public enum GeminiLiveEvent: Sendable, Hashable {
    /// Phiên sẵn sàng nhận âm thanh.
    case ready
    /// Lời gốc: bản nháp (cả lời từ đầu, thay bản trước cùng `id`) hoặc đoạn chốt.
    case segment(TranscriptSegment)
    /// Mã để nối lại phiên sau khi bị đóng.
    case resumption(handle: String)
    /// Dịch vụ sắp đóng phiên: nối phiên mới ngay (gửi chồng âm thanh gần nhất).
    case goAway(timeLeft: TimeInterval?)
    /// Dịch vụ báo lỗi. `message` đã cắt ngắn; không chứa khoá (khoá chỉ nằm ở địa chỉ).
    case serviceError(code: Int?, message: String)
    /// Tin không đọc được (JSON hỏng, cụt, lạ): bỏ qua.
    case malformed
}

/// Đọc tin của Gemini Live thành ``GeminiLiveEvent``. Giữ `id` của lời đang nghe: các bản nháp của một lời cùng
/// `id`; đoạn chốt dùng `id` đó rồi lời sau lấy `id` mới. Không bao giờ ném lỗi.
///
/// `id` tất định theo số thứ tự lời trong phiên (``UUID(hashing:)``), để chạy lại cùng dữ liệu cho cùng kết quả.
public struct GeminiLiveDecoder: Sendable {
    /// Tin dài hơn ngần này (byte) bị coi là hỏng.
    public static let maxMessageBytes = 1_000_000
    /// Chữ dài hơn ngần này (ký tự) chỉ giữ phần cuối.
    public static let maxTextLength = 4_000
    static let maxErrorLength = 200

    private let session: String
    private var utterance = 0
    private var utteranceStart: TimeInterval?
    private var continuity = TranscriptContinuity()
    /// Đếm tin hỏng, cho bảng của người trực.
    public private(set) var malformed = 0

    /// - Parameter session: chuỗi phân biệt các phiên (các lần Bật), để `id` không trùng giữa hai lần.
    public init(session: String = UUID().uuidString) {
        self.session = session
    }

    /// Nối phiên mới (sau `goAway` hay mất mạng): lời đang nghe dở coi như bỏ, lời sau lấy `id` mới.
    public mutating func startNewConnection() {
        if utteranceStart != nil {
            utterance += 1
            utteranceStart = nil
        }
        continuity.abandon()
    }

    /// - Parameter time: giây từ đầu phiên dịch lúc nhận tin (cùng mốc với ``CaptionSession``).
    public mutating func decode(_ data: Data, at time: TimeInterval) -> [GeminiLiveEvent] {
        let now = time.isFinite ? max(time, 0) : 0
        guard data.count <= Self.maxMessageBytes,
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else {
            malformed += 1
            return [.malformed]
        }
        var events = [GeminiLiveEvent]()
        if object["setupComplete"] != nil {
            events.append(.ready)
        }
        if let update = object["sessionResumptionUpdate"] as? [String: Any], update["resumable"] as? Bool == true,
            let handle = update["newHandle"] as? String, !handle.isEmpty
        {
            events.append(.resumption(handle: handle))
        }
        if let away = object["goAway"] {
            events.append(.goAway(timeLeft: Self.duration((away as? [String: Any])?["timeLeft"])))
        }
        if let error = object["error"] as? [String: Any] {
            let message = (error["message"] as? String) ?? ""
            events.append(
                .serviceError(
                    code: Self.number(error["code"]).map { Int($0) },
                    message: String(message.prefix(Self.maxErrorLength))))
        }
        if let content = object["serverContent"] as? [String: Any] {
            if let interim = content["interimInputTranscription"] as? [String: Any],
                let segment = segment(interim, isFinal: false, at: now)
            {
                events.append(.segment(segment))
            }
            if let final = content["inputTranscription"] as? [String: Any],
                let segment = segment(final, isFinal: true, at: now)
            {
                events.append(.segment(segment))
            }
        }
        if events.isEmpty, object.isEmpty {
            malformed += 1
            return [.malformed]
        }
        return events
    }

    private mutating func segment(
        _ fields: [String: Any], isFinal: Bool, at time: TimeInterval
    ) -> TranscriptSegment? {
        guard var text = (fields["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
        else {
            return nil
        }
        // Chỉ nhận tiếng Việt, tiếng Anh: chữ phần lớn không phải chữ Latinh (dịch vụ nghe nhầm sang ngôn ngữ thứ ba)
        // thì bỏ, không dịch.
        guard Self.isMostlyLatin(text) else {
            // Đoạn chốt bị bỏ vẫn kết thúc lời đang nghe, để lời sau lấy `id` mới.
            if isFinal {
                utterance += 1
                utteranceStart = nil
                continuity.abandon()
            }
            return nil
        }
        if text.count > Self.maxTextLength {
            text = String(text.suffix(Self.maxTextLength))
        }
        let label = GeminiLiveMessages.language(fromCode: fields["languageCode"] as? String)
        let smoothed: TranscriptContinuity.Output?
        if isFinal {
            smoothed = continuity.final(text, language: label, at: time)
        } else {
            smoothed = continuity.interim(text, language: label, at: time)
        }
        let id = UUID(hashing: "gemini-live:\(session):\(utterance)")
        let start = utteranceStart ?? time
        if isFinal {
            utterance += 1
            utteranceStart = nil
        }
        // Cả chữ chỉ lặp lời trước: bỏ, lời vẫn mở (hoặc đã đóng nếu là đoạn chốt).
        guard let smoothed else { return nil }
        if !isFinal { utteranceStart = start }
        var output = smoothed.text
        if output.count > Self.maxTextLength {
            output = String(output.suffix(Self.maxTextLength))
        }
        return TranscriptSegment(
            id: id, language: smoothed.language, text: output, isFinal: isFinal, startTime: start,
            endTime: max(time, start))
    }

    /// Ít nhất một nửa số chữ cái là chữ Latinh (gồm chữ có dấu tiếng Việt); không có chữ cái thì coi là có.
    static func isMostlyLatin(_ text: String) -> Bool {
        var letters = 0
        var latin = 0
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            letters += 1
            let value = scalar.value
            if value < 0x0250 || (0x1E00...0x1EFF).contains(value) { latin += 1 }
        }
        return letters == 0 || latin * 2 >= letters
    }

    /// Thời lượng dạng JSON của protobuf ("1.500s") ra giây.
    static func duration(_ value: Any?) -> TimeInterval? {
        if let text = value as? String, text.hasSuffix("s"), let seconds = TimeInterval(text.dropLast()),
            seconds.isFinite
        {
            return seconds
        }
        return number(value)
    }

    /// Số JSON (Int, Double hoặc NSNumber tuỳ nền tảng), bỏ NaN, vô hạn và số quá lớn.
    static func number(_ value: Any?) -> Double? {
        let result: Double?
        if let integer = value as? Int {
            result = Double(integer)
        } else if let double = value as? Double {
            result = double
        } else if let number = value as? NSNumber {
            result = number.doubleValue
        } else {
            result = nil
        }
        guard let result, result.isFinite, abs(result) < 1e9 else { return nil }
        return result
    }
}
