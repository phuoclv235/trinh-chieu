import Foundation

/// Mức của một sự kiện trong Sổ sự kiện (TR.9 mục 3.2).
public enum EventSeverity: String, Sendable, Hashable, Codable, CaseIterable, Comparable {
    case info
    case warning
    case error

    private var rank: Int {
        switch self {
        case .info: return 0
        case .warning: return 1
        case .error: return 2
        }
    }

    public static func < (lhs: EventSeverity, rhs: EventSeverity) -> Bool {
        lhs.rank < rhs.rank
    }

    /// Tên hiện ở Bảng Tình trạng và `docs/ma-su-kien.md`.
    public var vietnameseName: String {
        switch self {
        case .info: return "tin"
        // giữ tiếng Việt: tên mức cho bảng mã tiếng Việt, có englishName
        case .warning: return "cảnh báo"
        // giữ tiếng Việt: tên mức cho bảng mã tiếng Việt, có englishName
        case .error: return "lỗi"
        }
    }

    public var englishName: String {
        switch self {
        case .info: return "info"
        case .warning: return "warning"
        case .error: return "error"
        }
    }
}

/// Mã sự kiện dạng `<module>-<số ba chữ số>`, ví dụ `audio-012` (TR.9 mục 3.2).
///
/// Tiền tố là mã module của nhật ký hệ thống (``LogModule``, `docs/ban-do-ma.md` mục 3), nên đọc mã là biết mở module
/// nào. Nghĩa của từng mã nằm ở ``EventCatalog`` và `docs/ma-su-kien.md`.
public struct EventCode: Sendable, Hashable, Comparable, CustomStringConvertible {
    public let module: LogModule
    public let number: Int

    public init(_ module: LogModule, _ number: Int) {
        self.module = module
        self.number = min(max(number, 0), 999)
    }

    /// Đọc mã từ chữ; sai dạng hay mã module lạ thì `nil`.
    public init?(rawValue: String) {
        guard let dash = rawValue.lastIndex(of: "-") else { return nil }
        let digits = rawValue[rawValue.index(after: dash)...]
        guard digits.count == 3, digits.allSatisfy(\.isASCII), let number = Int(digits),
            let module = LogModule(rawValue: String(rawValue[..<dash]))
        else { return nil }
        self.init(module, number)
    }

    public var rawValue: String {
        let digits = String(number)
        return "\(module.rawValue)-\(String(repeating: "0", count: max(0, 3 - digits.count)))\(digits)"
    }

    public var description: String { rawValue }

    public static func < (lhs: EventCode, rhs: EventCode) -> Bool {
        lhs.module.rawValue == rhs.module.rawValue
            ? lhs.number < rhs.number : lhs.module.rawValue < rhs.module.rawValue
    }
}

extension EventCode: Codable {
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let code = EventCode(rawValue: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "mã sự kiện lạ"))
        }
        self = code
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Một sự kiện của Sổ sự kiện (TR.9 mục 3.2).
///
/// **Riêng tư:** không có trường chữ tự do. Chữ hiển thị tra từ ``EventCatalog`` theo ``code``, nên sổ không thể vô
/// tình chứa tên bài, tên tệp, lời bài hát, câu Kinh Thánh, tên người dự Zoom hay khoá. Chỉ có vài con số.
public struct DiagnosticEvent: Sendable, Hashable, Codable {
    public var at: Date
    public var code: EventCode
    /// Ghi lại khi viết, để bản cũ đọc sổ của bản mới (mã chưa có trong bảng) vẫn biết mức.
    public var severity: EventSeverity
    /// Vai thiết bị liên quan, nếu có.
    public var role: DeviceRole?
    /// Giây (thời lượng vắng, thời lượng nghẽn...).
    public var duration: Double?
    /// Số lần đã gộp vào sự kiện này (cùng mã, cùng vai trong 10 giây).
    public var count: Int
    /// Mã lỗi hệ thống (`OSStatus`, `errno`, mã lỗi `NSError`).
    public var status: Int?
    /// Một con số theo nghĩa của mã (MB mỗi phút, phần trăm...).
    public var value: Double?

    public init(
        at: Date, code: EventCode, severity: EventSeverity? = nil, role: DeviceRole? = nil, duration: Double? = nil,
        count: Int = 1, status: Int? = nil, value: Double? = nil
    ) {
        self.at = at
        self.code = code
        self.severity = severity ?? EventCatalog.definition(for: code)?.severity ?? .info
        self.role = role
        self.duration = duration.flatMap { $0.isFinite ? $0 : nil }
        self.count = max(1, count)
        self.status = status
        self.value = value.flatMap { $0.isFinite ? $0 : nil }
    }

    private enum CodingKeys: String, CodingKey {
        case at, code
        case severity = "level"
        case role, duration, count, status, value
    }

    /// Đọc khoan dung: trường lạ hay hỏng thì bỏ trường, chỉ thiếu giờ hay mã mới bỏ cả dòng.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        at = try container.decode(Date.self, forKey: .at)
        code = try container.decode(EventCode.self, forKey: .code)
        let decodedSeverity = (try? container.decodeIfPresent(EventSeverity.self, forKey: .severity)) ?? nil
        severity = decodedSeverity ?? EventCatalog.definition(for: code)?.severity ?? .info
        role = (try? container.decodeIfPresent(DeviceRole.self, forKey: .role)) ?? nil
        duration = ((try? container.decodeIfPresent(Double.self, forKey: .duration)) ?? nil).flatMap {
            $0.isFinite ? $0 : nil
        }
        count = max(1, ((try? container.decodeIfPresent(Int.self, forKey: .count)) ?? nil) ?? 1)
        status = (try? container.decodeIfPresent(Int.self, forKey: .status)) ?? nil
        value = ((try? container.decodeIfPresent(Double.self, forKey: .value)) ?? nil).flatMap {
            $0.isFinite ? $0 : nil
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(at, forKey: .at)
        try container.encode(code, forKey: .code)
        try container.encode(severity, forKey: .severity)
        try container.encodeIfPresent(role, forKey: .role)
        try container.encodeIfPresent(duration, forKey: .duration)
        if count > 1 { try container.encode(count, forKey: .count) }
        try container.encodeIfPresent(status, forKey: .status)
        try container.encodeIfPresent(value, forKey: .value)
    }

    /// Câu tiếng Việt (hay tiếng Anh) của mã; mã chưa có trong bảng (sổ do bản mới hơn ghi) thì nói rõ là mã lạ.
    public func text(english: Bool = false) -> String {
        guard let definition = EventCatalog.definition(for: code) else {
            return english ? "Unknown event \(code.rawValue)" : "Sự kiện chưa biết \(code.rawValue)"
        }
        return english ? definition.english : definition.vietnamese
    }
}
