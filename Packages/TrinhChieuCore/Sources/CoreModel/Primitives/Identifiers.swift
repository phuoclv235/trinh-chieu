import Foundation

/// Mã media trong thư viện: 12 ký tự đầu của SHA-256 nội dung, hoặc `l-` + 10 ký tự cho media liên kết.
public struct MediaID: Sendable, Hashable, Codable, Comparable, ExpressibleByStringLiteral, CustomStringConvertible {
    public var rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.rawValue = value
    }

    public var description: String { rawValue }

    public static func < (lhs: MediaID, rhs: MediaID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// UUID tất định băm từ mã media, dùng làm `contentID` của lớp và `id` của trang media.
    public var contentUUID: UUID {
        UUID(hashing: "media:" + rawValue)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.rawValue = try container.decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

extension UUID {
    /// UUID tất định (dạng phiên bản 8) băm từ chuỗi bằng hai lượt FNV-1a 64 bit.
    /// Cùng chuỗi luôn cho cùng UUID trên mọi máy.
    public init(hashing string: String) {
        let first = UUID.fnv1a(string.utf8, seed: 0xcbf2_9ce4_8422_2325)
        let second = UUID.fnv1a(string.utf8, seed: 0x8422_2325_cbf2_9ce4)
        var bytes: [UInt8] = []
        for value in [first, second] {
            for shift in stride(from: 56, through: 0, by: -8) {
                bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
            }
        }
        bytes[6] = (bytes[6] & 0x0F) | 0x80
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        // Dựng thẳng từ 16 byte, không qua chuỗi (TR.1: không ép mở `!`); cùng kết quả như trước.
        let b = bytes
        let uuid: uuid_t = (
            b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]
        )
        self = UUID(uuid: uuid)
    }

    private static func fnv1a(_ bytes: String.UTF8View, seed: UInt64) -> UInt64 {
        var hash = seed
        for byte in bytes {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}

/// Mã một nguồn vào trực tiếp (cửa sổ Zoom, nguồn bắt hình, camera). Mã hoá JSON thành chuỗi.
public struct InputSourceID: RawRepresentable, Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    /// Nguồn cửa sổ Zoom (TZ.3).
    public static let zoomWindow = InputSourceID("zoom-window")

    /// Bí danh "Camera chính" (TV.1): bố cục trỏ vào đây để đổi camera không phải sửa bố cục. Danh sách nguồn đổi ra
    /// mã thật bằng ``InputSourceList/resolved(_:)``.
    public static let mainCamera = InputSourceID("camera-main")

    /// Mã của một camera hoặc bí danh ``mainCamera`` (tiền tố `camera-`).
    public var isCamera: Bool { rawValue.hasPrefix("camera-") }

    /// Mã một Nguồn trang web (tiền tố `web-`, TH.1): đi ngân sách trang web riêng.
    public var isWebPage: Bool { rawValue.hasPrefix("web-") }

    public var description: String { rawValue }

    public static func < (lhs: InputSourceID, rhs: InputSourceID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.rawValue = try container.decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
