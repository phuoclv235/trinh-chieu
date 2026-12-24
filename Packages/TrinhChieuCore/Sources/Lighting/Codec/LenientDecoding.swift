import Foundation

/// Một chỗ bộ đọc tệp đèn đã tự sửa thay vì bỏ cả tệp (TL.1 mục 2): phần tử hỏng bị bỏ, trường hỏng lấy mặc định, số
/// ngoài khoảng bị kẹp.
public struct LightingDecodeNote: Sendable, Hashable, CustomStringConvertible {
    public enum Kind: String, Sendable, Hashable {
        /// Một phần tử của danh sách đọc không được, bị bỏ riêng phần tử đó.
        case droppedElement
        /// Một trường có mặt nhưng sai kiểu, lấy giá trị mặc định.
        case defaultedField
        /// Một số ngoài khoảng cho phép, đã kẹp về khoảng.
        case clampedValue
        /// Tệp không ghi `schemaVersion`, coi là phiên bản 1.
        case missingSchemaVersion
    }

    public var kind: Kind
    /// Đường dẫn trong tệp, ví dụ `fixtures.3.address.channel`.
    public var path: String
    /// Lời tiếng Việt cho nhật ký.
    public var message: String

    public init(kind: Kind, path: String, message: String) {
        self.kind = kind
        self.path = path
        self.message = message
    }

    public var description: String { "\(path): \(message)" }
}

/// Gom ghi chú trong một lần đọc. Chỉ một luồng dùng (lần đọc chạy tuần tự), khoá chỉ để thoả kiểm tra Sendable.
final class LightingNoteCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [LightingDecodeNote] = []

    init() {}

    func add(_ note: LightingDecodeNote) {
        lock.lock()
        defer { lock.unlock() }
        // Tệp hỏng nặng có thể sinh hàng chục nghìn ghi chú; giữ 1.000 cái đầu là đủ cho nhật ký.
        if items.count < 1_000 { items.append(note) }
    }

    var notes: [LightingDecodeNote] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

extension CodingUserInfoKey {
    // do-ben: cho phép, chuỗi hằng không rỗng nên init không bao giờ trả nil
    static let lightingNotes = CodingUserInfoKey(rawValue: "trinhchieu.lighting.notes")!
}

/// Bỏ qua một phần tử bất kỳ của mảng JSON để đọc tiếp phần tử sau.
private struct SkipAnything: Decodable {
    init(from decoder: any Decoder) throws {}
}

func lightingPath(_ codingPath: [any CodingKey]) -> String {
    codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
}

extension Decoder {
    func lightingNote(_ kind: LightingDecodeNote.Kind, path: [any CodingKey], _ message: String) {
        guard let collector = userInfo[.lightingNotes] as? LightingNoteCollector else { return }
        collector.add(LightingDecodeNote(kind: kind, path: lightingPath(path), message: message))
    }
}

/// Đọc khoan dung một đối tượng JSON: trường thiếu lấy mặc định, trường hỏng lấy mặc định kèm ghi chú, mảng bỏ riêng
/// phần tử hỏng, số bị kẹp vào khoảng.
struct LenientContainer<Key: CodingKey> {
    let container: KeyedDecodingContainer<Key>
    let decoder: any Decoder

    init(_ decoder: any Decoder, keyedBy type: Key.Type) throws {
        self.decoder = decoder
        container = try decoder.container(keyedBy: type)
    }

    private func note(_ kind: LightingDecodeNote.Kind, _ key: Key, _ message: String) {
        decoder.lightingNote(kind, path: container.codingPath + [key], message)
    }

    private func isAbsent(_ key: Key) -> Bool {
        !container.contains(key) || ((try? container.decodeNil(forKey: key)) ?? false)
    }

    /// Trường bắt buộc: thiếu hay hỏng thì ném lỗi (phần tử chứa nó bị bỏ ở cấp mảng).
    func required<T: Decodable>(_ type: T.Type, _ key: Key) throws -> T {
        try container.decode(type, forKey: key)
    }

    func value<T: Decodable>(_ key: Key, default fallback: T) -> T {
        if isAbsent(key) { return fallback }
        do {
            return try container.decode(T.self, forKey: key)
        } catch {
            note(
                .defaultedField, key,
                LightingUIText.s("trường \"%@\" sai kiểu, dùng giá trị mặc định", "\(key.stringValue)"))
            return fallback
        }
    }

    func optional<T: Decodable>(_ key: Key) -> T? {
        if isAbsent(key) { return nil }
        do {
            return try container.decode(T.self, forKey: key)
        } catch {
            note(.defaultedField, key, LightingUIText.s("trường \"%@\" sai kiểu, bỏ qua", "\(key.stringValue)"))
            return nil
        }
    }

    func int(_ key: Key, default fallback: Int, in range: ClosedRange<Int>) -> Int {
        clamp(value(key, default: fallback), key, range)
    }

    func optionalInt(_ key: Key, in range: ClosedRange<Int>) -> Int? {
        let raw: Int? = optional(key)
        return raw.map { clamp($0, key, range) }
    }

    func double(_ key: Key, default fallback: Double, in range: ClosedRange<Double>) -> Double {
        let raw: Double = value(key, default: fallback)
        guard raw.isFinite else {
            note(.clampedValue, key, LightingUIText.t("số không hữu hạn, dùng giá trị mặc định"))
            return fallback
        }
        return clamp(raw, key, range)
    }

    func optionalDouble(_ key: Key, in range: ClosedRange<Double>) -> Double? {
        let raw: Double? = optional(key)
        guard let raw else { return nil }
        guard raw.isFinite else {
            note(.clampedValue, key, LightingUIText.t("số không hữu hạn, bỏ qua"))
            return nil
        }
        return clamp(raw, key, range)
    }

    private func clamp<T: Comparable>(_ raw: T, _ key: Key, _ range: ClosedRange<T>) -> T {
        let clamped = min(max(raw, range.lowerBound), range.upperBound)
        if clamped != raw {
            note(
                .clampedValue, key,
                LightingUIText.s(
                    "%@ ngoài khoảng %@...%@, kẹp về %@", "\(raw)", "\(range.lowerBound)", "\(range.upperBound)",
                    "\(clamped)"))
        }
        return clamped
    }

    /// Mảng khoan dung: phần tử đọc không được bị bỏ kèm ghi chú, các phần tử còn lại giữ nguyên thứ tự.
    func array<T: Decodable>(_ key: Key) -> [T] {
        if isAbsent(key) { return [] }
        var nested: any UnkeyedDecodingContainer
        do {
            nested = try container.nestedUnkeyedContainer(forKey: key)
        } catch {
            note(
                .defaultedField, key,
                LightingUIText.s("trường \"%@\" không phải danh sách, coi là rỗng", "\(key.stringValue)"))
            return []
        }
        var result: [T] = []
        while !nested.isAtEnd {
            let index = nested.currentIndex
            do {
                result.append(try nested.decode(T.self))
            } catch {
                decoder.lightingNote(
                    .droppedElement, path: container.codingPath + [key, IndexKey(index)],
                    LightingUIText.s(
                        "bỏ phần tử thứ %@ của \"%@\": %@", "\(index + 1)", "\(key.stringValue)",
                        "\(Self.reason(error))"))
                _ = try? nested.decode(SkipAnything.self)
                // Không tiến được thì dừng, tránh lặp vô hạn trên bộ giải mã lạ.
                if nested.currentIndex == index { break }
            }
        }
        return result
    }

    static func reason(_ error: any Error) -> String {
        switch error {
        case DecodingError.keyNotFound(let key, _):
            return LightingUIText.s("thiếu trường \"%@\"", "\(key.stringValue)")
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context):
            return LightingUIText.s("sai kiểu ở \"%@\"", "\(lightingPath(context.codingPath))")
        case DecodingError.dataCorrupted(let context):
            return LightingUIText.s("dữ liệu hỏng ở \"%@\"", "\(lightingPath(context.codingPath))")
        default:
            return LightingUIText.t("dữ liệu hỏng")
        }
    }
}

struct IndexKey: CodingKey {
    var intValue: Int?
    var stringValue: String

    init(_ index: Int) {
        intValue = index
        stringValue = String(index)
    }

    init?(intValue: Int) { self.init(intValue) }
    init?(stringValue: String) { nil }
}

/// Khoá bất kỳ, để đọc và ghi trường lạ ở cấp tệp.
struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }

    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension Decoder {
    /// Các trường của đối tượng hiện tại mà kiểu không biết, để giữ lại khi ghi.
    func unknownFields(known: Set<String>) -> [String: JSONValue] {
        guard let container = try? self.container(keyedBy: AnyKey.self) else { return [:] }
        var result: [String: JSONValue] = [:]
        for key in container.allKeys where !known.contains(key.stringValue) {
            if let value = try? container.decode(JSONValue.self, forKey: key) {
                result[key.stringValue] = value
            }
        }
        return result
    }
}

extension Encoder {
    /// Ghi lại các trường lạ đã giữ khi đọc (không đè lên trường đã biết).
    func encodeUnknownFields(_ fields: [String: JSONValue], known: Set<String>) throws {
        guard !fields.isEmpty else { return }
        var container = self.container(keyedBy: AnyKey.self)
        for (key, value) in fields where !known.contains(key) {
            try container.encode(value, forKey: AnyKey(key))
        }
    }
}
