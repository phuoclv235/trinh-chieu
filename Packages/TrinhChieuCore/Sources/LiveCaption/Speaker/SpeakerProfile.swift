import Foundation

/// Một người nói gắn với một kênh mic (TA.4). Tên là tên vai ("Mục sư", "Thông dịch"), không cần tên người thật.
public struct SpeakerProfile: Sendable, Hashable, Codable, Identifiable {
    public static let maxName = 40
    public static let maxNote = 300
    public static let channelRange = 0...63

    public var id: UUID
    public var name: String
    /// Kênh của thiết bị vào, đếm từ 0.
    public var channel: Int
    /// Ngôn ngữ người này nói; `nil` là để bộ đoán ngôn ngữ.
    public var language: CaptionLanguage?
    /// Nối vào bối cảnh gửi bộ dịch khi người này nói; tối đa ``maxNote`` ký tự.
    public var contextNote: String
    public var enabled: Bool

    public init(
        id: UUID = UUID(), name: String, channel: Int, language: CaptionLanguage? = nil, contextNote: String = "",
        enabled: Bool = true
    ) {
        self.id = id
        self.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxName))
        self.channel = channel
        self.language = language
        self.contextNote = String(contextNote.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNote))
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, channel, language, contextNote, enabled
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID(),
            name: (try? container.decodeIfPresent(String.self, forKey: .name)) ?? "",
            channel: try container.decode(Int.self, forKey: .channel),
            language: (try? container.decodeIfPresent(String.self, forKey: .language))
                .flatMap { $0.map(CaptionLanguage.init(rawValue:)) },
            contextNote: (try? container.decodeIfPresent(String.self, forKey: .contextNote)) ?? "",
            enabled: (try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(channel, forKey: .channel)
        try container.encodeIfPresent(language?.rawValue, forKey: .language)
        try container.encode(contextNote, forKey: .contextNote)
        try container.encode(enabled, forKey: .enabled)
    }
}

/// Thiết lập tự nhận người nói. Giải mã khoan dung: hồ sơ hỏng bị bỏ, tối đa 8, kênh trùng giữ hồ sơ đầu.
public struct SpeakerSettings: Sendable, Hashable, Codable {
    public static let maxProfiles = 8

    public var autoDetect: Bool
    public private(set) var profiles: [SpeakerProfile]
    public var thresholds: SpeakerSwitchDetector.Limits

    public init(
        autoDetect: Bool = false, profiles: [SpeakerProfile] = [],
        thresholds: SpeakerSwitchDetector.Limits = SpeakerSwitchDetector.Limits()
    ) {
        self.autoDetect = autoDetect
        self.profiles = Self.cleaned(profiles)
        self.thresholds = thresholds.validated
    }

    public mutating func setProfiles(_ profiles: [SpeakerProfile]) {
        self.profiles = Self.cleaned(profiles)
    }

    /// Có chạy bộ tự nhận không: bật và có ít nhất hai hồ sơ đang dùng.
    public var isActive: Bool {
        autoDetect && enabledProfiles.count >= 2
    }

    public var enabledProfiles: [SpeakerProfile] {
        profiles.filter(\.enabled)
    }

    /// Hồ sơ đang dùng của một kênh.
    public func profile(channel: Int) -> SpeakerProfile? {
        enabledProfiles.first { $0.channel == channel }
    }

    /// Kênh của hồ sơ đang dùng mà thiết bị có (`channelCount` kênh), và số hồ sơ bị bỏ vì thiếu kênh.
    public func channels(available channelCount: Int) -> (channels: [Int], skipped: Int) {
        let channels = enabledProfiles.map(\.channel)
        let usable = channels.filter { $0 < max(channelCount, 0) }
        return (usable, channels.count - usable.count)
    }

    static func cleaned(_ profiles: [SpeakerProfile]) -> [SpeakerProfile] {
        var seen = Set<Int>()
        var result: [SpeakerProfile] = []
        for profile in profiles where SpeakerProfile.channelRange.contains(profile.channel) {
            guard seen.insert(profile.channel).inserted else { continue }
            result.append(profile)
            if result.count == maxProfiles { break }
        }
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case autoDetect, profiles, thresholds
    }

    /// Một phần tử của mảng hồ sơ; phần tử hỏng thành `nil` thay vì làm hỏng cả mảng.
    private struct Lossy: Decodable {
        var value: SpeakerProfile?
        init(from decoder: any Decoder) throws {
            value = try? SpeakerProfile(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            self.init()
            return
        }
        let profiles = ((try? container.decodeIfPresent([Lossy].self, forKey: .profiles)) ?? nil)?
            .compactMap(\.value)
        self.init(
            autoDetect: (try? container.decodeIfPresent(Bool.self, forKey: .autoDetect)) ?? false,
            profiles: profiles ?? [],
            thresholds: ((try? container.decodeIfPresent(SpeakerSwitchDetector.Limits.self, forKey: .thresholds))
                ?? nil) ?? SpeakerSwitchDetector.Limits())
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(autoDetect, forKey: .autoDetect)
        try container.encode(profiles, forKey: .profiles)
        try container.encode(thresholds, forKey: .thresholds)
    }
}
