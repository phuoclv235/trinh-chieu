import Foundation

/// Một tham số OSC 1.0 (N11). Chỉ các kiểu `i f s T F N`.
public enum OSCArgument: Sendable, Hashable, Codable {
    case int(Int32)
    case float(Float)
    case string(String)
    case bool(Bool)
    case null

    /// Giá trị số (kiểu `i`, `f`; `T` là 1, `F` là 0), dùng cho tham số chỉ số và lần nhả.
    public var number: Double? {
        switch self {
        case .int(let value): return Double(value)
        case .float(let value): return value.isFinite ? Double(value) : nil
        case .bool(let value): return value ? 1 : 0
        default: return nil
        }
    }

    public var string: String? {
        if case .string(let text) = self { return text }
        return nil
    }

    public var typeTag: Character {
        switch self {
        case .int: return "i"
        case .float: return "f"
        case .string: return "s"
        case .bool(let value): return value ? "T" : "F"
        case .null: return "N"
        }
    }

    // MARK: Mã hoá JSON: {"type":"int","value":1}

    private enum CodingKeys: String, CodingKey {
        case type
        case value
    }

    private enum Kind: String, Codable {
        case int, float, string, bool, null
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .int: self = .int(try container.decode(Int32.self, forKey: .value))
        case .float: self = .float(try container.decode(Float.self, forKey: .value))
        case .string: self = .string(try container.decode(String.self, forKey: .value))
        case .bool: self = .bool(try container.decode(Bool.self, forKey: .value))
        case .null: self = .null
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .int(let value):
            try container.encode(Kind.int, forKey: .type)
            try container.encode(value, forKey: .value)
        case .float(let value):
            try container.encode(Kind.float, forKey: .type)
            try container.encode(value, forKey: .value)
        case .string(let value):
            try container.encode(Kind.string, forKey: .type)
            try container.encode(value, forKey: .value)
        case .bool(let value):
            try container.encode(Kind.bool, forKey: .type)
            try container.encode(value, forKey: .value)
        case .null:
            try container.encode(Kind.null, forKey: .type)
        }
    }
}

/// Một thông điệp OSC: địa chỉ và tham số.
public struct OSCMessage: Sendable, Hashable, Codable {
    public var address: String
    public var arguments: [OSCArgument]

    public init(_ address: String, _ arguments: [OSCArgument] = []) {
        self.address = address
        self.arguments = arguments
    }
}
