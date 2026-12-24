import Foundation

/// Loại tệp đèn. Mỗi loại có `schemaVersion` và chuỗi bước chuyển đổi riêng.
public enum LightingFileKind: String, Sendable, Hashable, CaseIterable {
    /// `lighting/rig.json`.
    case rig
    /// `lighting/profiles/<uuid>.json`.
    case profile
    /// `lighting/scenes/<uuid>.json` (TL.3).
    case scene

    /// Phiên bản định dạng hiện tại của loại tệp.
    public var currentSchemaVersion: Int {
        switch self {
        case .rig: return LightRig.currentSchemaVersion
        case .profile: return FixtureProfile.currentSchemaVersion
        case .scene: return LightScene.currentSchemaVersion
        }
    }
}

/// Lỗi đọc tệp đèn. Lời tiếng Việt để hiện thẳng cho người dùng.
public enum LightingCodecError: Error, Sendable, Hashable, LocalizedError {
    /// Không phải đối tượng JSON (tệp cụt, rác, lồng quá sâu).
    case notAnObject
    /// `schemaVersion` không phải số nguyên dương.
    case invalidSchemaVersion
    /// Tệp của bản Hệ thống mới hơn: không đọc, không ghi đè.
    case newerSchema(found: Int, supported: Int)
    /// Thiếu trường bắt buộc hay sai kiểu ở cấp tệp (mã tệp).
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .notAnObject:
            return LightingUIText.t("Tệp đèn hỏng: không phải dữ liệu JSON đọc được.")
        case .invalidSchemaVersion:
            return LightingUIText.t("Tệp đèn hỏng: số phiên bản định dạng không hợp lệ.")
        case .newerSchema(let found, let supported):
            return LightingUIText.s(
                "Tệp đèn do bản Hệ thống mới hơn tạo (định dạng %@, bản này hiểu tới %@). ", "\(found)", "\(supported)")
                + LightingUIText.t("Hãy cập nhật Hệ thống; tệp được giữ nguyên.")
        case .unreadable(let reason):
            return LightingUIText.s("Tệp đèn hỏng: %@.", "\(reason)")
        }
    }
}

/// Kết quả đọc: giá trị và các chỗ đã tự sửa.
public struct LightingDecoded<Value: Sendable>: Sendable {
    public var value: Value
    public var notes: [LightingDecodeNote]
    /// Phiên bản gốc nếu tệp đã được chuyển đổi lên định dạng hiện tại (người gọi giữ bản `.bak` trước khi ghi đè).
    public var migratedFrom: Int?
}

/// Chuyển đổi tệp đèn định dạng cũ lên định dạng hiện tại, theo mẫu `DocumentMigration` nhưng nằm trong `Lighting`.
public enum LightingMigration {
    /// Một bước từ phiên bản `n` lên `n + 1`, làm trên cây JSON.
    typealias Step = @Sendable (inout [String: JSONValue]) throws -> Void

    /// Các bước theo loại tệp, khoá là phiên bản nguồn. Chưa có bước nào (mọi tệp đang ở phiên bản 1).
    static let steps: [LightingFileKind: [Int: Step]] = [:]

    /// Độ sâu lồng tối đa; tệp đèn thật sâu dưới 10 tầng.
    static let maxDepth = 64

    /// JSON lồng sâu quá `limit` tầng (quét byte, bỏ qua ngoặc trong chuỗi), để không tràn ngăn xếp khi phân tích.
    static func exceedsDepth(_ data: Data, limit: Int) -> Bool {
        var depth = 0
        var inString = false
        var escaped = false
        for byte in data {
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
                if depth > limit { return true }
            case UInt8(ascii: "]"), UInt8(ascii: "}"):
                depth -= 1
            default:
                break
            }
        }
        return false
    }

    /// Kiểm phiên bản và chuyển đổi.
    /// - Returns: cây JSON ở định dạng hiện tại, phiên bản gốc nếu đã đổi, tệp có thiếu `schemaVersion` không.
    static func migrate(_ data: Data, kind: LightingFileKind) throws -> (
        object: [String: JSONValue], migratedFrom: Int?, missingVersion: Bool
    ) {
        guard !exceedsDepth(data, limit: maxDepth) else { throw LightingCodecError.notAnObject }
        let root: JSONValue
        do {
            root = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            throw LightingCodecError.notAnObject
        }
        guard case .object(var object) = root else { throw LightingCodecError.notAnObject }
        let version: Int
        let missing: Bool
        switch object["schemaVersion"] {
        case nil:
            version = 1
            missing = true
        case .number(let number)?:
            guard number.rounded() == number, number >= 1, number < 1_000_000 else {
                throw LightingCodecError.invalidSchemaVersion
            }
            version = Int(number)
            missing = false
        default:
            throw LightingCodecError.invalidSchemaVersion
        }
        let supported = kind.currentSchemaVersion
        if version > supported { throw LightingCodecError.newerSchema(found: version, supported: supported) }
        guard version < supported else { return (object, nil, missing) }
        var current = version
        while current < supported {
            if let step = steps[kind]?[current] { try step(&object) }
            current += 1
        }
        object["schemaVersion"] = .number(Double(supported))
        return (object, version, missing)
    }
}

/// Đọc ghi tệp đèn (TL.1 mục 4): JSON khoá sắp xếp, thụt lề, giải mã khoan dung kèm ghi chú.
public enum LightingCodec {
    /// Ghi một Giàn đèn.
    public static func encode(_ rig: LightRig) throws -> Data { try encoder().encode(rig) }

    /// Ghi một loại đèn.
    public static func encode(_ profile: FixtureProfile) throws -> Data { try encoder().encode(profile) }

    /// Ghi một Cảnh đèn.
    public static func encode(_ scene: LightScene) throws -> Data { try encoder().encode(scene) }

    /// Đọc một Cảnh đèn.
    public static func decodeScene(_ data: Data) throws -> LightingDecoded<LightScene> {
        try decode(LightScene.self, kind: .scene, from: data)
    }

    /// Đọc một Giàn đèn.
    public static func decodeRig(_ data: Data) throws -> LightingDecoded<LightRig> {
        try decode(LightRig.self, kind: .rig, from: data)
    }

    /// Đọc một loại đèn.
    public static func decodeProfile(_ data: Data) throws -> LightingDecoded<FixtureProfile> {
        try decode(FixtureProfile.self, kind: .profile, from: data)
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    static func decode<T: Decodable & Sendable>(_ type: T.Type, kind: LightingFileKind, from data: Data) throws
        -> LightingDecoded<T>
    {
        let (object, migratedFrom, missingVersion) = try LightingMigration.migrate(data, kind: kind)
        let collector = LightingNoteCollector()
        if missingVersion {
            collector.add(
                LightingDecodeNote(
                    kind: .missingSchemaVersion, path: "schemaVersion",
                    message: LightingUIText.t("tệp không ghi phiên bản định dạng, coi là phiên bản 1")))
        }
        let decoder = JSONDecoder()
        decoder.userInfo[.lightingNotes] = collector
        let value: T
        do {
            // Giải mã lại từ cây đã chuyển đổi; cây này nhỏ (tệp đèn dưới vài trăm KB).
            let normalized = try JSONEncoder().encode(JSONValue.object(object))
            value = try decoder.decode(type, from: normalized)
        } catch let error as DecodingError {
            throw LightingCodecError.unreadable(LenientContainer<AnyKey>.reason(error))
        } catch {
            throw LightingCodecError.unreadable(LightingUIText.t("không đọc được"))
        }
        return LightingDecoded(value: value, notes: collector.notes, migratedFrom: migratedFrom)
    }
}
