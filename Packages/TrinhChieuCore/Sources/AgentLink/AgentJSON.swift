import Foundation

/// Giá trị JSON tuỳ ý của Kết nối Claude (TX.1): thân JSON-RPC, đối số công cụ, lược đồ.
///
/// Số nguyên giữ riêng (`integer`) để mã yêu cầu `"id": 7` trả về đúng `7`, không thành `7.0`.
public indirect enum AgentJSON: Sendable, Hashable, Codable {
    case null
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case string(String)
    case array([AgentJSON])
    case object([String: AgentJSON])

    /// Độ lồng tối đa của một dòng vào; sâu hơn coi là JSON hỏng (chống tràn ngăn xếp khi giải mã).
    public static let maxDepth = 32

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([AgentJSON].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: AgentJSON].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Không phải JSON")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let value):
            try container.encode(value)
        case .integer(let value):
            try container.encode(value)
        case .number(let value):
            // JSON không có NaN, vô cực: ghi `null` thay vì ném lỗi giữa chừng.
            if value.isFinite {
                try container.encode(value)
            } else {
                try container.encodeNil()
            }
        case .string(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        }
    }

    // MARK: Đọc nhanh

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var objectValue: [String: AgentJSON]? {
        if case .object(let value) = self { return value }
        return nil
    }

    public var arrayValue: [AgentJSON]? {
        if case .array(let value) = self { return value }
        return nil
    }

    public var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    /// Số nguyên, kể cả số thực không có phần lẻ (`3.0`).
    public var integerValue: Int64? {
        switch self {
        case .integer(let value):
            return value
        case .number(let value) where value.rounded() == value && abs(value) < 9.0e15:
            return Int64(value)
        default:
            return nil
        }
    }

    public subscript(key: String) -> AgentJSON? {
        objectValue?[key]
    }

    // MARK: Mã hoá một dòng

    /// Một dòng JSON, khoá xếp theo chữ cái, không có ký tự xuống dòng (bộ mã hoá thoát `\n` trong chuỗi).
    public func line() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self), let text = String(data: data, encoding: .utf8) else {
            return "null"
        }
        return text
    }

    /// Đọc một dòng; `nil` nếu không phải JSON, hay lồng sâu quá ``maxDepth``.
    public static func parse(_ line: String) -> AgentJSON? {
        guard depthWithinLimit(line) else { return nil }
        guard let data = line.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(AgentJSON.self, from: data)
    }

    /// Đếm độ lồng `[`, `{` bỏ qua chữ trong chuỗi, trước khi đưa cho bộ giải mã.
    static func depthWithinLimit(_ line: String) -> Bool {
        var depth = 0
        var inString = false
        var escaped = false
        for byte in line.utf8 {
            if inString {
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""):
                inString = true
            case UInt8(ascii: "["), UInt8(ascii: "{"):
                depth += 1
                if depth > maxDepth { return false }
            case UInt8(ascii: "]"), UInt8(ascii: "}"):
                depth -= 1
            default:
                break
            }
        }
        return true
    }
}

extension AgentJSON: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral
{
    public init(stringLiteral value: String) { self = .string(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(integerLiteral value: Int64) { self = .integer(value) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(arrayLiteral elements: AgentJSON...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, AgentJSON)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
    public init(nilLiteral: ()) { self = .null }
}
