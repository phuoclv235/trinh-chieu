import Foundation

/// Nhóm mục trong tệp cấu hình, cũng là các ô bạn tick khi nhập.
public enum SettingsGroup: String, Codable, Sendable, CaseIterable, Comparable {
    case apiKeys
    case interpretation
    case zoom
    /// Mảng Đèn (TL.5): công tắc, dây USB-DMX, cách thoát. Bản cũ không biết nhóm này thì bỏ qua mục đó.
    case lighting
    case general

    public var title: String {
        switch self {
        case .apiKeys: return SettingsTransferUIText.t("Khoá API")
        case .interpretation: return SettingsTransferUIText.t("Phiên dịch")
        case .zoom: return SettingsTransferUIText.t("Zoom và Cửa sổ phát")
        case .lighting: return SettingsTransferUIText.t("Đèn")
        case .general: return SettingsTransferUIText.t("Cài đặt chung")
        }
    }

    private var order: Int {
        switch self {
        case .apiKeys: return 0
        case .interpretation: return 1
        case .zoom: return 2
        case .lighting: return 3
        case .general: return 4
        }
    }

    public static func < (lhs: SettingsGroup, rhs: SettingsGroup) -> Bool { lhs.order < rhs.order }
}

/// Giá trị của một mục. Kiểu tường minh, không dùng `Any`, để tệp từ máy khác không ghi sai kiểu vào cài đặt.
public enum SettingsValue: Codable, Sendable, Equatable {
    case string(String)
    case bool(Bool)
    case number(Double)
    /// Bảng chữ theo khoá (ví dụ bối cảnh buổi nhóm theo mã chương trình). Khi nhập: gộp, mục từ tệp thắng.
    case stringMap([String: String])
    /// Một trường cài đặt mã hoá JSON (ví dụ `zoomSource` của cài đặt ứng dụng). Ứng dụng tự đọc.
    case json(Data)

    /// Gộp giá trị từ tệp vào giá trị hiện có: bảng chữ thì gộp (tệp thắng), kiểu khác thì thay.
    public func merged(over current: SettingsValue?) -> SettingsValue {
        guard case .stringMap(let incoming) = self, case .stringMap(let existing)? = current else { return self }
        return .stringMap(existing.merging(incoming) { _, new in new })
    }
}

/// Một mục cấu hình: mã ổn định (`secret.gemini`, `defaults.interpretation.overlay`, `app.zoomSource`), nhóm, tên
/// hiển thị và giá trị.
public struct SettingsEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var group: SettingsGroup
    public var title: String
    public var value: SettingsValue
    /// Khoá bí mật: không bao giờ hiện nguyên văn ở bản xem trước, nhật ký hay thông báo lỗi.
    public var isSecret: Bool

    public init(id: String, group: SettingsGroup, title: String, value: SettingsValue, isSecret: Bool = false) {
        self.id = id
        self.group = group
        self.title = title
        self.value = value
        self.isSecret = isSecret
    }
}

/// Toàn bộ nội dung đã giải mã của một tệp cấu hình.
public struct SettingsBundle: Codable, Sendable, Equatable {
    /// Phiên bản nội dung. Bản mới hơn thêm mục thì bản cũ bỏ qua mục lạ; đổi nghĩa mục cũ mới tăng số.
    public static let currentVersion = 1

    public var version: Int
    public var createdAt: Date
    /// Tên máy xuất (hiện ở bản xem trước: "Từ máy …").
    public var sourceDevice: String
    public var appVersion: String
    public var entries: [SettingsEntry]

    public init(
        version: Int = SettingsBundle.currentVersion, createdAt: Date, sourceDevice: String, appVersion: String,
        entries: [SettingsEntry]
    ) {
        self.version = version
        self.createdAt = createdAt
        self.sourceDevice = sourceDevice
        self.appVersion = appVersion
        self.entries = entries
    }

    /// Đọc khoan dung từng mục: một mục hỏng hay kiểu lạ (từ bản mới hơn) chỉ mục đó bị bỏ, các mục khác vẫn nhập.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        createdAt = (try? container.decode(Date.self, forKey: .createdAt)) ?? Date(timeIntervalSince1970: 0)
        sourceDevice = (try? container.decode(String.self, forKey: .sourceDevice)) ?? ""
        appVersion = (try? container.decode(String.self, forKey: .appVersion)) ?? ""
        var list = try container.nestedUnkeyedContainer(forKey: .entries)
        var entries: [SettingsEntry] = []
        while !list.isAtEnd {
            if let entry = try? list.decode(SettingsEntry.self) {
                entries.append(entry)
            } else {
                _ = try? list.decode(Skipped.self)
            }
        }
        self.entries = entries
    }

    /// Nhận mọi phần tử (không đọc gì) để con trỏ danh sách luôn đi tiếp qua mục hỏng.
    private struct Skipped: Decodable {
        init(from decoder: any Decoder) {}
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        encoder.dataEncodingStrategy = .base64
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.dataDecodingStrategy = .base64
        return decoder
    }
}
