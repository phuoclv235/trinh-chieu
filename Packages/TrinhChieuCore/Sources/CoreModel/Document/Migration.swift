import Foundation

/// Loại tài liệu trong thư viện. Mỗi loại có chuỗi bước chuyển đổi riêng.
public enum DocumentKind: String, Sendable, Hashable, Codable, CaseIterable {
    case library
    case presentation
    case theme
    case plan
    case media
    case serviceLog
    /// Cảnh đầu ra (`looks/<uuid>.json`, TB.1).
    case look
    /// Chương trình mẫu (`plan-templates/<uuid>.json`, TD.1).
    case planTemplate
    /// Thao tác nhanh (`macros/<uuid>.json`, TD.4).
    case macro
    /// Danh sách phát của khung Media (`media-playlists/<uuid>.json`, T1.21).
    case mediaPlaylist
    /// Bảng bấm nhanh (`quick-board.json` ở gốc thư viện, TD.7).
    case quickBoard
    /// Bố cục sân khấu đã lưu (`stage-presets.json` ở gốc thư viện, TZ.10).
    case stagePresets
    /// Nhịp trang (`timings/<uuid>.json`, TA.6).
    case pageTiming
}

/// Chuyển đổi tài liệu từ định dạng cũ sang định dạng hiện tại.
public enum DocumentMigration {
    /// Phiên bản định dạng tệp hiện tại (`schemaVersion`).
    public static let currentSchemaVersion = 1

    /// Một bước chuyển đổi từ phiên bản `n` lên `n + 1`, làm việc trên cây JSON.
    typealias Step = @Sendable (inout [String: Any]) throws -> Void

    /// Các bước chuyển đổi theo loại tài liệu, khoá là phiên bản nguồn.
    /// Ví dụ khi có schema 2: `[.presentation: [1: { json in ... }]]`.
    static let steps: [DocumentKind: [Int: Step]] = [:]

    /// Độ sâu lồng tối đa của mảng và đối tượng trong một tài liệu.
    static let maxDepth = 256

    /// JSON lồng sâu quá `limit` tầng. Quét byte một lượt, bỏ qua ngoặc nằm trong chuỗi.
    static func exceedsDepth(_ data: Data, limit: Int) -> Bool {
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            var depth = 0
            var inString = false
            var escaped = false
            for byte in buffer {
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
    }

    /// Kiểm và chuyển đổi dữ liệu JSON của một tài liệu.
    /// - Returns: dữ liệu ở định dạng hiện tại và phiên bản gốc nếu đã chuyển đổi (`nil` nếu không đổi gì).
    /// - Throws: `DocumentError.newerSchema` nếu tệp do phiên bản Hệ thống mới hơn tạo ra.
    public static func migrate(_ data: Data, kind: DocumentKind) throws -> (Data, migratedFrom: Int?) {
        // Phân tích đệ quy JSON lồng hàng chục nghìn tầng làm tràn ngăn xếp luồng nền (macOS: SIGBUS) trước khi
        // bộ phân tích kịp báo lỗi; tài liệu thật chỉ sâu dưới 20 tầng (TR.6).
        guard !exceedsDepth(data, limit: maxDepth) else {
            throw DocumentError.notAnObject
        }
        let json: Any
        do {
            json = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw DocumentError.notAnObject
        }
        guard var object = json as? [String: Any] else {
            throw DocumentError.notAnObject
        }
        let version: Int
        if let raw = object["schemaVersion"] {
            guard let number = raw as? Int, number >= 1 else {
                throw DocumentError.invalidSchemaVersion
            }
            version = number
        } else {
            version = 1
        }
        if version > currentSchemaVersion {
            throw DocumentError.newerSchema(found: version, supported: currentSchemaVersion)
        }
        if version == currentSchemaVersion {
            return (data, migratedFrom: nil)
        }
        var current = version
        while current < currentSchemaVersion {
            if let step = steps[kind]?[current] {
                try step(&object)
            }
            current += 1
        }
        object["schemaVersion"] = currentSchemaVersion
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let migrated = try JSONSerialization.data(withJSONObject: object, options: options)
        return (migrated, migratedFrom: version)
    }
}

/// Kiểm và chuyển đổi dữ liệu JSON của một tài liệu lên định dạng hiện tại.
/// Xem `DocumentMigration.migrate(_:kind:)`.
public func migrate(_ data: Data, kind: DocumentKind) throws -> (Data, migratedFrom: Int?) {
    try DocumentMigration.migrate(data, kind: kind)
}
