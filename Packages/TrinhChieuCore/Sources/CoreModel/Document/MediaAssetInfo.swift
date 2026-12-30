import Foundation

/// Loại media.
public enum MediaKind: String, Sendable, Hashable, Codable, CaseIterable {
    case image
    case video
    case audio
}

/// Nguồn của media: chép vào thư viện hay liên kết tới NAS.
public enum MediaOriginKind: String, Sendable, Hashable, Codable, CaseIterable {
    case copied
    case linked
}

/// Nguồn của media. Với media liên kết, `url` là đường dẫn trực tiếp ổn định (với Slate là `/d/...`).
public struct MediaOrigin: Sendable, Hashable, Codable {
    public var kind: MediaOriginKind
    public var url: String?
    public var provider: String?
    public var etag: String?

    public init(kind: MediaOriginKind, url: String? = nil, provider: String? = nil, etag: String? = nil) {
        self.kind = kind
        self.url = url
        self.provider = provider
        self.etag = etag
    }

    public static let copied = MediaOrigin(kind: .copied)
}

/// Thông tin media (`media/<id>.json`).
public struct MediaAssetInfo: Sendable, Hashable, Codable, Identifiable {
    public var schemaVersion: Int
    public var id: MediaID
    public var kind: MediaKind
    /// Tên tệp gốc khi nhập.
    public var originalName: String
    /// Phần mở rộng của tệp trong `media/`, không có dấu chấm.
    public var fileExtension: String
    public var byteCount: Int?
    public var pixelSize: PixelSize?
    /// Thời lượng (giây) với video và âm thanh.
    public var duration: Double?
    public var tags: [String]
    public var importedAt: Date
    public var origin: MediaOrigin
    /// Khi phát hết (T1.19). `nil`: theo mặc định gợi ý (``EndAction/suggested(kind:duration:hasAudio:)``). Thiếu
    /// trong tệp là `nil`, `nil` thì không ghi ra: tệp cũ đọc rồi ghi lại y nguyên.
    public var endAction: EndAction?
    /// Video có rãnh tiếng (do `MediaProbe` đo khi nhập). `nil`: chưa biết (media nhập trước T1.19).
    public var hasAudio: Bool?
    /// Ngăn media (T1.23). `nil`: theo ngăn gợi ý (``MediaRole/suggested(kind:duration:hasAudio:hasAlpha:)``). Thiếu
    /// hoặc giá trị lạ trong tệp là `nil`, `nil` thì không ghi ra: tệp cũ đọc rồi ghi lại y nguyên.
    public var role: MediaRole?
    /// Mốc trên video (N3b, ĐC10), tối đa ``MediaCue/maxCues``. `nil`: không có mốc, không ghi ra tệp.
    public var cues: [MediaCue]?
    /// Cảnh đi kèm (T1.31): Màn LED đổi sang Cảnh này khi media lên màn, trả lại khi media rời màn. `nil`: không có,
    /// không ghi ra tệp.
    public var lookID: UUID?
    /// Lệch tiếng của clip (Phuoc 2026-12-30): mili giây, dương là tiếng trễ hơn hình, âm là tiếng sớm hơn. Chỉ video,
    /// trong ``audioOffsetRange``. `nil` (hay 0): không lệch, không ghi ra tệp.
    public var audioOffsetMilliseconds: Int?

    /// Khoảng chỉnh Lệch tiếng (mili giây).
    public static let audioOffsetRange = -500...500

    /// Lệch tiếng đã kẹp vào khoảng; 0 khi không có hay không phải video.
    public var effectiveAudioOffsetMilliseconds: Int {
        guard kind == .video, !isGeneratedBackground else { return 0 }
        return Self.normalizedAudioOffset(audioOffsetMilliseconds) ?? 0
    }

    /// Kẹp vào ``audioOffsetRange``; 0 thành `nil`.
    public static func normalizedAudioOffset(_ value: Int?) -> Int? {
        guard let value else { return nil }
        let clamped = min(max(value, audioOffsetRange.lowerBound), audioOffsetRange.upperBound)
        return clamped == 0 ? nil : clamped
    }

    public init(
        schemaVersion: Int = DocumentMigration.currentSchemaVersion, id: MediaID, kind: MediaKind,
        originalName: String, fileExtension: String, byteCount: Int? = nil, pixelSize: PixelSize? = nil,
        duration: Double? = nil, tags: [String] = [], importedAt: Date, origin: MediaOrigin = .copied,
        endAction: EndAction? = nil, hasAudio: Bool? = nil, role: MediaRole? = nil, cues: [MediaCue]? = nil,
        lookID: UUID? = nil, audioOffsetMilliseconds: Int? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.kind = kind
        self.originalName = originalName
        self.fileExtension = fileExtension
        self.byteCount = byteCount
        self.pixelSize = pixelSize
        self.duration = duration
        self.tags = tags
        self.importedAt = importedAt
        self.origin = origin
        self.endAction = endAction?.normalized(for: id)
        self.hasAudio = hasAudio
        self.role = role
        self.cues = cues.flatMap { $0.isEmpty ? nil : Array($0.prefix(MediaCue.maxCues)) }
        self.lookID = lookID
        self.audioOffsetMilliseconds = Self.normalizedAudioOffset(audioOffsetMilliseconds)
    }

    /// Khi phát hết đang có hiệu lực: đặt tay, không thì mặc định gợi ý.
    /// Nền chuyển động (N7) luôn Lặp: không có điểm hết.
    public var effectiveEndAction: EndAction {
        if isGeneratedBackground {
            return .loop
        }
        return endAction?.normalized(for: id)
            ?? EndAction.suggested(kind: kind, duration: duration, hasAudio: hasAudio)
    }

    /// Cần đọc lại tệp bằng `MediaProbe` ở nền: video, âm thanh chưa biết thời lượng, hoặc video chưa biết có rãnh tiếng
    /// không (media nhập trước T1.19, quét bù ở T1.19 PR 3b). Ảnh và Nền chuyển động không cần.
    public var needsProbe: Bool {
        guard kind != .image, !isGeneratedBackground else {
            return false
        }
        return duration == nil || (kind == .video && hasAudio == nil)
    }

    /// Media là Nền chuyển động (`media/<mã>.tcbg`, N7): không tiếng, không thời lượng, không dải tua.
    public var isGeneratedBackground: Bool {
        GeneratedBackground.isGeneratedBackground(fileExtension: fileExtension)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case kind
        case originalName
        case fileExtension
        case byteCount
        case pixelSize
        case duration
        case tags
        case importedAt
        case origin
        case endAction
        case hasAudio
        case role
        case cues
        case lookID
        case audioOffsetMilliseconds = "audioOffsetMs"
    }

    /// Như mã hoá tự sinh, trừ `endAction`, `role`, `lookID`, `audioOffsetMs`: giá trị hỏng hoặc lạ (bản Hệ thống mới
    /// hơn ghi) thành `nil`, không làm hỏng cả tệp media; "Phát tiếp" trỏ về chính nó thành Lặp. Lệch tiếng ngoài khoảng
    /// thì kẹp lại.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        id = try container.decode(MediaID.self, forKey: .id)
        kind = try container.decode(MediaKind.self, forKey: .kind)
        originalName = try container.decode(String.self, forKey: .originalName)
        fileExtension = try container.decode(String.self, forKey: .fileExtension)
        byteCount = try container.decodeIfPresent(Int.self, forKey: .byteCount)
        pixelSize = try container.decodeIfPresent(PixelSize.self, forKey: .pixelSize)
        duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        tags = try container.decode([String].self, forKey: .tags)
        importedAt = try container.decode(Date.self, forKey: .importedAt)
        origin = try container.decode(MediaOrigin.self, forKey: .origin)
        let action = (try? container.decodeIfPresent(EndAction.self, forKey: .endAction)) ?? nil
        endAction = action?.normalized(for: id)
        hasAudio = (try? container.decodeIfPresent(Bool.self, forKey: .hasAudio)) ?? nil
        role = (try? container.decodeIfPresent(MediaRole.self, forKey: .role)) ?? nil
        cues = Self.decodeCues(container)
        lookID = (try? container.decodeIfPresent(UUID.self, forKey: .lookID)) ?? nil
        audioOffsetMilliseconds = Self.normalizedAudioOffset(
            (try? container.decodeIfPresent(Int.self, forKey: .audioOffsetMilliseconds)) ?? nil)
    }

    /// Mốc hỏng hoặc kiểu lạ thì bỏ riêng mốc đó; quá ``MediaCue/maxCues`` thì cắt; rỗng là `nil`.
    private static func decodeCues(_ container: KeyedDecodingContainer<CodingKeys>) -> [MediaCue]? {
        guard var list = try? container.nestedUnkeyedContainer(forKey: .cues) else { return nil }
        var result: [MediaCue] = []
        while !list.isAtEnd, result.count < MediaCue.maxCues {
            if let cue = try? list.decode(MediaCue.self) {
                result.append(cue)
            } else if (try? list.decode(DiscardedValue.self)) == nil {
                break
            }
        }
        return result.isEmpty ? nil : result
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(originalName, forKey: .originalName)
        try container.encode(fileExtension, forKey: .fileExtension)
        try container.encodeIfPresent(byteCount, forKey: .byteCount)
        try container.encodeIfPresent(pixelSize, forKey: .pixelSize)
        try container.encodeIfPresent(duration, forKey: .duration)
        try container.encode(tags, forKey: .tags)
        try container.encode(importedAt, forKey: .importedAt)
        try container.encode(origin, forKey: .origin)
        try container.encodeIfPresent(endAction, forKey: .endAction)
        try container.encodeIfPresent(hasAudio, forKey: .hasAudio)
        try container.encodeIfPresent(role, forKey: .role)
        if let cues, !cues.isEmpty {
            try container.encode(Array(cues.prefix(MediaCue.maxCues)), forKey: .cues)
        }
        try container.encodeIfPresent(lookID, forKey: .lookID)
        try container.encodeIfPresent(
            Self.normalizedAudioOffset(audioOffsetMilliseconds), forKey: .audioOffsetMilliseconds)
    }
}

/// Bỏ qua một phần tử JSON bất kỳ trong mảng (mốc hỏng), để đọc tiếp phần tử sau.
private struct DiscardedValue: Decodable {
    init(from decoder: any Decoder) throws {}
}
