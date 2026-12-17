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

    var typeTag: Character {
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

/// Mã hoá, giải mã OSC 1.0 (N11.1). Thuần, không ném lỗi ra ngoài: gói hỏng, cụt, quá cỡ trả danh sách rỗng.
public enum OSCCodec {
    /// Gói lớn nhất nhận hay gửi.
    public static let maxPacketSize = 4096
    /// Số tầng gói lồng tối đa.
    public static let maxBundleDepth = 4
    /// Số thông điệp tối đa lấy ra từ một gói (chống gói lồng nổ số lượng).
    public static let maxMessagesPerPacket = 64

    // MARK: Giải mã

    /// Mọi thông điệp trong `data` (thông điệp đơn hoặc gói lồng, làm phẳng theo thứ tự). Thông điệp hỏng trong gói
    /// bị bỏ riêng; gói hỏng thì bỏ cả gói.
    public static func decode(_ data: Data) -> [OSCMessage] {
        guard !data.isEmpty, data.count <= maxPacketSize, data.count % 4 == 0 else { return [] }
        var messages: [OSCMessage] = []
        decodePacket([UInt8](data), depth: 0, into: &messages)
        return messages
    }

    static func decodePacket(_ bytes: [UInt8], depth: Int, into messages: inout [OSCMessage]) {
        guard messages.count < maxMessagesPerPacket, bytes.count >= 4 else { return }
        if bytes.first == UInt8(ascii: "#") {
            guard depth < maxBundleDepth else { return }
            var reader = Reader(bytes)
            guard reader.string() == "#bundle", reader.skip(8) else { return }
            var elements: [[UInt8]] = []
            while !reader.atEnd {
                guard let size = reader.int32(), size > 0, size % 4 == 0, let element = reader.bytes(Int(size)) else {
                    return  // gói hỏng: bỏ cả gói
                }
                elements.append(element)
            }
            for element in elements {
                decodePacket(element, depth: depth + 1, into: &messages)
            }
        } else if let message = decodeMessage(bytes) {
            messages.append(message)
        }
    }

    static func decodeMessage(_ bytes: [UInt8]) -> OSCMessage? {
        var reader = Reader(bytes)
        guard let address = reader.string(), address.hasPrefix("/") else { return nil }
        if reader.atEnd { return OSCMessage(address) }  // OSC 1.0 cũ: không có chuỗi kiểu
        guard let tags = reader.string(), tags.hasPrefix(",") else { return nil }
        var arguments: [OSCArgument] = []
        for tag in tags.dropFirst() {
            switch tag {
            case "i":
                guard let value = reader.int32() else { return nil }
                arguments.append(.int(value))
            case "f":
                guard let bits = reader.int32() else { return nil }
                arguments.append(.float(Float(bitPattern: UInt32(bitPattern: bits))))
            case "s":
                guard let text = reader.string() else { return nil }
                arguments.append(.string(text))
            case "T": arguments.append(.bool(true))
            case "F": arguments.append(.bool(false))
            case "N": arguments.append(.null)
            default: return nil  // kiểu chưa hỗ trợ: bỏ thông điệp
            }
        }
        guard reader.atEnd else { return nil }
        return OSCMessage(address, arguments)
    }

    struct Reader {
        let bytes: [UInt8]
        var offset = 0

        init(_ bytes: [UInt8]) { self.bytes = bytes }

        var atEnd: Bool { offset >= bytes.count }

        mutating func skip(_ count: Int) -> Bool {
            guard offset + count <= bytes.count else { return false }
            offset += count
            return true
        }

        mutating func bytes(_ count: Int) -> [UInt8]? {
            guard count >= 0, offset + count <= bytes.count else { return nil }
            defer { offset += count }
            return Array(bytes[offset..<(offset + count)])
        }

        mutating func int32() -> Int32? {
            guard let raw = bytes(4) else { return nil }
            let value = raw.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            return Int32(bitPattern: value)
        }

        /// Chuỗi kết thúc bằng byte 0, đệm tới bội 4; phải là UTF-8 hợp lệ.
        mutating func string() -> String? {
            guard offset < bytes.count, let end = bytes[offset...].firstIndex(of: 0) else { return nil }
            let text = String(validating: bytes[offset..<end], as: UTF8.self)
            let padded = ((end - offset) / 4 + 1) * 4
            guard text != nil, offset + padded <= bytes.count,
                bytes[end..<(offset + padded)].allSatisfy({ $0 == 0 })
            else { return nil }
            offset += padded
            return text
        }
    }

    // MARK: Mã hoá

    /// Thông điệp thành byte; `nil` khi địa chỉ không bắt đầu bằng `/`, chứa byte 0, hay quá cỡ gói.
    public static func encode(_ message: OSCMessage) -> Data? {
        guard message.address.hasPrefix("/"), !message.address.utf8.contains(0) else { return nil }
        var out: [UInt8] = []
        appendString(message.address, to: &out)
        appendString("," + String(message.arguments.map(\.typeTag)), to: &out)
        for argument in message.arguments {
            switch argument {
            case .int(let value): appendInt32(UInt32(bitPattern: value), to: &out)
            case .float(let value): appendInt32(value.bitPattern, to: &out)
            case .string(let text):
                guard !text.utf8.contains(0) else { return nil }
                appendString(text, to: &out)
            case .bool, .null: break
            }
        }
        guard out.count <= maxPacketSize else { return nil }
        return Data(out)
    }

    /// Gói chứa nhiều thông điệp, nhãn thời gian 1 ("ngay"). `nil` khi có thông điệp không mã hoá được hay quá cỡ.
    public static func encodeBundle(_ messages: [OSCMessage]) -> Data? {
        var out: [UInt8] = []
        appendString("#bundle", to: &out)
        appendInt32(0, to: &out)
        appendInt32(1, to: &out)
        for message in messages {
            guard let element = encode(message) else { return nil }
            appendInt32(UInt32(element.count), to: &out)
            out.append(contentsOf: element)
        }
        guard out.count <= maxPacketSize else { return nil }
        return Data(out)
    }

    static func appendString(_ text: String, to out: inout [UInt8]) {
        let bytes = Array(text.utf8)
        out.append(contentsOf: bytes)
        out.append(contentsOf: repeatElement(0, count: 4 - bytes.count % 4))
    }

    static func appendInt32(_ value: UInt32, to out: inout [UInt8]) {
        out.append(contentsOf: [
            UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF),
        ])
    }
}
