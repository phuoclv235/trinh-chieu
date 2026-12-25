import CoreModel
import Foundation

/// Thiết lập phiên dịch của máy (TP.4), lưu ở thiết lập ứng dụng, **không** nằm trong thư viện. Khoá API và mã Zoom
/// không bao giờ nằm ở đây (Keychain).
///
/// Giải mã khoan dung: thiếu trường dùng mặc định, giá trị ngoài khoảng bị kẹp, trường hỏng bị bỏ qua; tệp hỏng hẳn
/// thì ``decoded(from:)`` trả mặc định. Không bao giờ ném lỗi ra ngoài.
public struct InterpretationSettings: Sendable, Hashable, Codable {
    /// Thiết bị thu tiếng theo `uniqueID` của hệ thống (cắm lại là nhận lại đúng thiết bị).
    public var inputDeviceID: String?
    public var channels: ChannelSelection
    /// Các ngôn ngữ được nói trong buổi nhóm (cặp ngôn ngữ).
    public var spokenLanguages: [CaptionLanguage]
    /// Ngôn ngữ phụ đề của từng nơi; nơi không có trong bảng thì không có phụ đề.
    public var outputLanguages: [OutputTarget: CaptionLanguage]
    public var mode: InterpretationMode
    public var sameLanguagePolicy: SameLanguagePolicy
    /// Tự nghỉ khi mục đang chiếu là bài hát.
    public var autoRest: Bool
    /// Giữ dòng lại 0...5 giây trước khi lên màn, để người trực kịp chặn.
    public var holdSeconds: TimeInterval
    /// Mã bản dịch Kinh Thánh dùng cho phụ đề của từng ngôn ngữ (ví dụ "vi1925").
    public var scriptureTranslations: [CaptionLanguage: String]
    /// Mã model dịch.
    public var translationModel: String
    public var stabilizer: DraftStabilizer.Limits
    /// Gửi chữ của trang đang chiếu kèm yêu cầu dịch (TP.8). Chữ của trang và ghi chú người giảng tới dịch vụ dịch
    /// khi phiên dịch đang Bật; tắt thì phiên dịch như trước TP.8.
    public var useSlideContext: Bool
    /// Gợi ý câu Kinh Thánh khi nghe lời giảng (TA.1). Gợi ý chỉ ở màn điều khiển, không bao giờ tự lên màn.
    public var suggestScripture: Bool
    /// Dò cả câu đọc nguyên văn mà không nói địa chỉ (TA.1, lớp B). Tắt thì chỉ còn địa chỉ nghe được.
    public var suggestQuotes: Bool
    /// Gợi ý cả khi Mục sư diễn ý, không đọc nguyên văn (TA.1 PR 4): gửi tối đa 600 ký tự lời giảng tới Claude, có trần
    /// lời gọi. Mặc định tắt.
    public var suggestParaphrase: Bool
    /// Tự nhận người nói theo kênh mic (TA.4). Mặc định tắt, không hồ sơ.
    public var speakers: SpeakerSettings

    public static let defaultLanguages: [CaptionLanguage] = [.vietnamese, .english]
    public static let maxHoldSeconds: TimeInterval = 5
    static let maxTextLength = 200

    public init(
        inputDeviceID: String? = nil, channels: ChannelSelection = .single(0),
        spokenLanguages: [CaptionLanguage] = InterpretationSettings.defaultLanguages,
        outputLanguages: [OutputTarget: CaptionLanguage] = [.program: .vietnamese, .broadcast: .english],
        mode: InterpretationMode = .machine, sameLanguagePolicy: SameLanguagePolicy = .showOriginal,
        autoRest: Bool = true, holdSeconds: TimeInterval = 0,
        scriptureTranslations: [CaptionLanguage: String] = [.vietnamese: "vi1925"],
        translationModel: String = ClaudeTranslatorConfiguration.haiku,
        stabilizer: DraftStabilizer.Limits = DraftStabilizer.Limits(), useSlideContext: Bool = true,
        suggestScripture: Bool = true, suggestQuotes: Bool = true, suggestParaphrase: Bool = false,
        speakers: SpeakerSettings = SpeakerSettings()
    ) {
        self.inputDeviceID = Self.clean(inputDeviceID)
        self.channels = Self.valid(channels) ? channels : .single(0)
        self.spokenLanguages = Self.languages(spokenLanguages)
        self.outputLanguages = outputLanguages.filter { Self.isKnown($0.value) }
        self.mode = mode
        self.sameLanguagePolicy = sameLanguagePolicy
        self.autoRest = autoRest
        self.holdSeconds = holdSeconds.isFinite ? min(max(holdSeconds, 0), Self.maxHoldSeconds) : 0
        self.scriptureTranslations = scriptureTranslations.compactMapValues(Self.clean)
            .filter { Self.isKnown($0.key) }
        self.translationModel = Self.clean(translationModel) ?? ClaudeTranslatorConfiguration.haiku
        self.stabilizer = stabilizer.validated
        self.useSlideContext = useSlideContext
        self.suggestScripture = suggestScripture
        self.suggestQuotes = suggestQuotes
        self.suggestParaphrase = suggestParaphrase
        self.speakers = speakers
    }

    /// Một chỗ duy nhất chuyển thiết lập thành cấu hình phiên phụ đề.
    public func configuration() -> CaptionSessionConfiguration {
        var targets = Set(outputLanguages.values)
        // Trang phụ đề trên điện thoại chọn ngôn ngữ riêng: luôn có đủ các ngôn ngữ của buổi nhóm.
        targets.formUnion(spokenLanguages)
        return CaptionSessionConfiguration(
            targets: targets, mode: mode, sameLanguagePolicy: sameLanguagePolicy,
            layout: CaptionLayout(holdBeforeShow: holdSeconds), stabilizer: stabilizer,
            useSlideContext: useSlideContext)
    }

    /// Đọc thiết lập đã lưu; dữ liệu hỏng, cụt hay không phải JSON thì trả mặc định.
    public static func decoded(from data: Data) -> InterpretationSettings {
        (try? JSONDecoder().decode(InterpretationSettings.self, from: data)) ?? InterpretationSettings()
    }

    public func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)) ?? Data()
    }

    // MARK: - Codable

    enum CodingKeys: String, CodingKey {
        case inputDeviceID, channels, spokenLanguages, outputLanguages, mode, sameLanguagePolicy, autoRest
        case holdSeconds, scriptureTranslations, translationModel, stabilizer, useSlideContext
        case suggestScripture, suggestQuotes, suggestParaphrase, speakers
    }

    public init(from decoder: any Decoder) throws {
        let fallback = InterpretationSettings()
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            self = fallback
            return
        }
        func field<T: Decodable>(_ key: CodingKeys, _ type: T.Type) -> T? {
            (try? container.decodeIfPresent(type, forKey: key)) ?? nil
        }
        let outputs = field(.outputLanguages, [String: String].self).map { raw in
            Dictionary(
                raw.compactMap { key, value in
                    OutputTarget(rawValue: key).map { ($0, CaptionLanguage(rawValue: value)) }
                },
                uniquingKeysWith: { first, _ in first })
        }
        let scripture = field(.scriptureTranslations, [String: String].self).map { raw in
            Dictionary(
                raw.map { (CaptionLanguage(rawValue: $0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        let spoken = field(.spokenLanguages, [String].self)?.map(CaptionLanguage.init(rawValue:))
        self.init(
            inputDeviceID: field(.inputDeviceID, String.self),
            channels: field(.channels, ChannelSelection.self) ?? fallback.channels,
            spokenLanguages: spoken.flatMap { $0.isEmpty ? nil : $0 } ?? fallback.spokenLanguages,
            outputLanguages: outputs ?? fallback.outputLanguages,
            mode: field(.mode, InterpretationMode.self) ?? fallback.mode,
            sameLanguagePolicy: field(.sameLanguagePolicy, SameLanguagePolicy.self) ?? fallback.sameLanguagePolicy,
            autoRest: field(.autoRest, Bool.self) ?? fallback.autoRest,
            holdSeconds: field(.holdSeconds, Double.self) ?? fallback.holdSeconds,
            scriptureTranslations: scripture ?? fallback.scriptureTranslations,
            translationModel: field(.translationModel, String.self) ?? fallback.translationModel,
            stabilizer: field(.stabilizer, DraftStabilizer.Limits.self) ?? fallback.stabilizer,
            useSlideContext: field(.useSlideContext, Bool.self) ?? fallback.useSlideContext,
            suggestScripture: field(.suggestScripture, Bool.self) ?? fallback.suggestScripture,
            suggestQuotes: field(.suggestQuotes, Bool.self) ?? fallback.suggestQuotes,
            suggestParaphrase: field(.suggestParaphrase, Bool.self) ?? fallback.suggestParaphrase,
            speakers: field(.speakers, SpeakerSettings.self) ?? fallback.speakers)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(inputDeviceID, forKey: .inputDeviceID)
        try container.encode(channels, forKey: .channels)
        try container.encode(spokenLanguages.map(\.rawValue), forKey: .spokenLanguages)
        try container.encode(
            Dictionary(
                outputLanguages.map { ($0.key.rawValue, $0.value.rawValue) }, uniquingKeysWith: { first, _ in first }),
            forKey: .outputLanguages)
        try container.encode(mode, forKey: .mode)
        try container.encode(sameLanguagePolicy, forKey: .sameLanguagePolicy)
        try container.encode(autoRest, forKey: .autoRest)
        try container.encode(holdSeconds, forKey: .holdSeconds)
        try container.encode(
            Dictionary(
                scriptureTranslations.map { ($0.key.rawValue, $0.value) }, uniquingKeysWith: { first, _ in first }),
            forKey: .scriptureTranslations)
        try container.encode(translationModel, forKey: .translationModel)
        try container.encode(stabilizer, forKey: .stabilizer)
        try container.encode(useSlideContext, forKey: .useSlideContext)
        try container.encode(suggestScripture, forKey: .suggestScripture)
        try container.encode(suggestQuotes, forKey: .suggestQuotes)
        try container.encode(suggestParaphrase, forKey: .suggestParaphrase)
        try container.encode(speakers, forKey: .speakers)
    }

    // MARK: - Kiểm giá trị

    /// Chỉ các ngôn ngữ phụ đề đã hỗ trợ.
    static func isKnown(_ language: CaptionLanguage) -> Bool {
        language == .vietnamese || language == .english
    }

    /// Ngôn ngữ đã biết, không lặp, giữ thứ tự; rỗng thì về mặc định.
    static func languages(_ languages: [CaptionLanguage]) -> [CaptionLanguage] {
        var seen = Set<CaptionLanguage>()
        let result = languages.filter { isKnown($0) && seen.insert($0).inserted }
        return result.isEmpty ? defaultLanguages : result
    }

    static func valid(_ channels: ChannelSelection) -> Bool {
        channels.channels.allSatisfy { (0..<AudioFormatConverter.maxChannels).contains($0) }
    }

    static func clean(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty,
            trimmed.count <= maxTextLength
        else {
            return nil
        }
        return trimmed
    }
}
