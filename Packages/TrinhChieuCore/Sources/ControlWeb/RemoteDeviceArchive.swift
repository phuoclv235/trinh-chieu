import Foundation

/// Danh sách thiết bị đã ghép dạng lưu được (giai đoạn 5, X3): ứng dụng cất chuỗi này trong Keychain (mục
/// `remote.devices`), không vào `AppSettings`, không ra `.tccfg`, không ghi nhật ký. Thuần để test trên Linux.
public enum RemoteDeviceArchive {
    /// Tên mục trong Keychain.
    public static let keychainName = "remote.devices"
    /// Ghi "lần cuối thấy" thưa nhất chừng này giây (mỗi lệnh remote đều cập nhật nó).
    public static let lastSeenInterval: TimeInterval = 300

    struct Envelope: Codable {
        var version: Int
        var devices: [RemoteDevice]
    }

    public static func encode(_ devices: [RemoteDevice]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        guard let data = try? encoder.encode(Envelope(version: 1, devices: devices)) else {
            return "{\"devices\":[],\"version\":1}"
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Đọc lại; chuỗi hỏng hay phiên bản lạ là `nil` (ứng dụng coi như chưa ghép máy nào và báo nhẹ).
    public static func decode(_ text: String) -> [RemoteDevice]? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        guard let envelope = try? decoder.decode(Envelope.self, from: Data(text.utf8)), envelope.version == 1 else {
            return nil
        }
        return envelope.devices
    }

    /// Có cần ghi lại không: danh sách đổi (thêm, gỡ, đổi tên, đổi quyền) thì ghi ngay; chỉ "lần cuối thấy" đổi thì
    /// ghi thưa theo ``lastSeenInterval``.
    public static func needsSave(saved: [RemoteDevice], current: [RemoteDevice], lastSave: Date, now: Date) -> Bool {
        func identity(_ list: [RemoteDevice]) -> [String] {
            list.map { "\($0.id)|\($0.token)|\($0.name)|\($0.role.rawValue)" }
        }
        if identity(saved) != identity(current) {
            return true
        }
        return saved != current && now.timeIntervalSince(lastSave) >= lastSeenInterval
    }
}
