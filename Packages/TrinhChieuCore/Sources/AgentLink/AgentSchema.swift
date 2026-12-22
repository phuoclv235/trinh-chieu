import Foundation

/// Kiểu của một trường đối số. Một nguồn cho cả lược đồ gửi khách (`inputSchema`) lẫn bộ kiểm đối số.
public indirect enum AgentFieldKind: Sendable, Hashable {
    /// Chuỗi đã cắt khoảng trắng hai đầu, độ dài (ký tự) trong `1...max`.
    case string(max: Int)
    case integer(min: Int64, max: Int64)
    case boolean
    case uuid
    /// Ngày `yyyy-MM-dd` có thật.
    case date
    /// Giờ `HH:mm`.
    case time
    case choice([String])
    case array(of: AgentFieldKind, maxItems: Int)
    case object(AgentShape)
}

public struct AgentField: Sendable, Hashable {
    public var name: String
    public var kind: AgentFieldKind
    public var required: Bool
    public var summary: String

    public init(_ name: String, _ kind: AgentFieldKind, required: Bool = false, _ summary: String) {
        self.name = name
        self.kind = kind
        self.required = required
        self.summary = summary
    }
}

/// Một đối tượng có danh sách trường cố định; khoá lạ bị từ chối (`additionalProperties: false`).
public struct AgentShape: Sendable, Hashable {
    public var fields: [AgentField]

    public init(_ fields: [AgentField]) {
        self.fields = fields
    }

    public static let empty = AgentShape([])

    // MARK: Lược đồ

    public var schema: AgentJSON {
        var properties: [String: AgentJSON] = [:]
        for field in fields {
            var property = Self.schema(of: field.kind)
            if case .object(var object) = property {
                object["description"] = .string(field.summary)
                property = .object(object)
            }
            properties[field.name] = property
        }
        var result: [String: AgentJSON] = [
            "type": "object",
            "properties": .object(properties),
            "additionalProperties": false,
        ]
        let required = fields.filter(\.required).map { AgentJSON.string($0.name) }
        if !required.isEmpty {
            result["required"] = .array(required)
        }
        return .object(result)
    }

    static func schema(of kind: AgentFieldKind) -> AgentJSON {
        switch kind {
        case .string(let max):
            return ["type": "string", "minLength": 1, "maxLength": .integer(Int64(max))]
        case .integer(let min, let max):
            return ["type": "integer", "minimum": .integer(min), "maximum": .integer(max)]
        case .boolean:
            return ["type": "boolean"]
        case .uuid:
            return ["type": "string", "format": "uuid"]
        case .date:
            return ["type": "string", "format": "date"]
        case .time:
            return ["type": "string", "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$"]
        case .choice(let values):
            return ["type": "string", "enum": .array(values.map { .string($0) })]
        case .array(let item, let maxItems):
            return ["type": "array", "items": schema(of: item), "minItems": 1, "maxItems": .integer(Int64(maxItems))]
        case .object(let shape):
            return shape.schema
        }
    }

    // MARK: Kiểm

    /// Kiểm đối số; trả từ điển đã chuẩn hoá (chuỗi đã cắt khoảng trắng). `nil` coi như đối tượng rỗng.
    public func validate(_ value: AgentJSON?, path: String = "") throws(AgentArgumentError) -> [String: AgentJSON] {
        let object: [String: AgentJSON]
        switch value {
        case nil, .null?:
            object = [:]
        case .object(let given)?:
            object = given
        default:
            throw AgentArgumentError(path.isEmpty ? "arguments" : path, "phải là đối tượng")
        }
        let known = Set(fields.map(\.name))
        if let stray = object.keys.sorted().first(where: { !known.contains($0) }) {
            throw AgentArgumentError(Self.join(path, stray), "không có trường này")
        }
        var result: [String: AgentJSON] = [:]
        for field in fields {
            let fieldPath = Self.join(path, field.name)
            guard let raw = object[field.name], raw != .null else {
                if field.required {
                    throw AgentArgumentError(fieldPath, "bắt buộc")
                }
                continue
            }
            result[field.name] = try Self.check(raw, kind: field.kind, path: fieldPath)
        }
        return result
    }

    static func check(_ raw: AgentJSON, kind: AgentFieldKind, path: String) throws(AgentArgumentError) -> AgentJSON {
        switch kind {
        case .string(let max):
            guard let text = raw.stringValue else { throw AgentArgumentError(path, "phải là chuỗi") }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw AgentArgumentError(path, "không được rỗng") }
            guard trimmed.count <= max else { throw AgentArgumentError(path, "dài quá \(max) ký tự") }
            return .string(trimmed)
        case .integer(let min, let max):
            guard let number = raw.integerValue else { throw AgentArgumentError(path, "phải là số nguyên") }
            guard number >= min, number <= max else {
                throw AgentArgumentError(path, "phải từ \(min) đến \(max)")
            }
            return .integer(number)
        case .boolean:
            guard raw.boolValue != nil else { throw AgentArgumentError(path, "phải là true hoặc false") }
            return raw
        case .uuid:
            guard let text = raw.stringValue, UUID(uuidString: text) != nil else {
                throw AgentArgumentError(path, "phải là UUID")
            }
            return .string(text.uppercased())
        case .date:
            guard let text = raw.stringValue, AgentDates.isValidDate(text) else {
                throw AgentArgumentError(path, "phải là ngày yyyy-MM-dd")
            }
            return raw
        case .time:
            guard let text = raw.stringValue, AgentDates.isValidTime(text) else {
                throw AgentArgumentError(path, "phải là giờ HH:mm")
            }
            return raw
        case .choice(let values):
            guard let text = raw.stringValue, values.contains(text) else {
                throw AgentArgumentError(path, "phải là một trong: \(values.joined(separator: ", "))")
            }
            return raw
        case .array(let item, let maxItems):
            guard let items = raw.arrayValue else { throw AgentArgumentError(path, "phải là mảng") }
            guard !items.isEmpty else { throw AgentArgumentError(path, "không được rỗng") }
            guard items.count <= maxItems else { throw AgentArgumentError(path, "tối đa \(maxItems) phần tử") }
            var checked: [AgentJSON] = []
            for (index, element) in items.enumerated() {
                checked.append(try check(element, kind: item, path: "\(path)[\(index)]"))
            }
            return .array(checked)
        case .object(let shape):
            return .object(try shape.validate(raw, path: path))
        }
    }

    static func join(_ path: String, _ name: String) -> String {
        path.isEmpty ? name : "\(path).\(name)"
    }
}

/// Đối số sai; `path` chỉ trường sai (`items[2].kind`).
public struct AgentArgumentError: Error, Sendable, Equatable {
    public var path: String
    public var reason: String

    public init(_ path: String, _ reason: String) {
        self.path = path
        self.reason = reason
    }

    public var message: String { "\(path): \(reason)" }
}

/// Kiểm ngày giờ không dùng `DateFormatter` (chậm, phụ thuộc vùng).
public enum AgentDates {
    public static func isValidDate(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
            parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
            let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
            (2000...2100).contains(year), (1...12).contains(month), day >= 1
        else { return false }
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day <= lengths[month - 1]
    }

    public static func isValidTime(_ text: String) -> Bool {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
            parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
            let hour = Int(parts[0]), let minute = Int(parts[1])
        else { return false }
        return (0...23).contains(hour) && (0...59).contains(minute)
    }
}
