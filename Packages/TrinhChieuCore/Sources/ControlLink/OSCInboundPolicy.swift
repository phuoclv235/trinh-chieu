import CoreModel
import Foundation

/// Cài đặt nhận OSC của máy (N11). Mặc định tắt: OSC không xác thực, không mã hoá.
public struct OSCInboundSettings: Sendable, Hashable, Codable {
    public static let defaultPort: UInt16 = 9300

    public var enabled: Bool
    public var port: UInt16
    /// Máy được phép gửi (địa chỉ IP); rỗng là mọi máy trong mạng nội bộ.
    public var allowedHosts: [String]

    public init(enabled: Bool = false, port: UInt16 = defaultPort, allowedHosts: [String] = []) {
        self.enabled = enabled
        self.port = port == 0 ? Self.defaultPort : port
        self.allowedHosts = allowedHosts
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, port, allowedHosts
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let enabled = (try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        let port = (try? container.decodeIfPresent(UInt16.self, forKey: .port)) ?? Self.defaultPort
        let hosts = (try? container.decodeIfPresent([String].self, forKey: .allowedHosts)) ?? []
        self.init(enabled: enabled, port: port, allowedHosts: hosts)
    }
}

/// Luật nhận OSC (N11.1). Thuần: tầng mạng đưa địa chỉ máy gửi và giờ vào, nhận về có cho đi tiếp không. Khoá, Đóng
/// băng, Tập dượt áp ở `AppEnvironment.perform` như bấm tay.
public struct OSCInboundPolicy: Sendable {
    public enum Decision: Sendable, Hashable {
        case accept
        /// Nhận OSC đang tắt.
        case disabled
        /// Máy gửi ngoài mạng nội bộ.
        case notLocal
        /// Máy gửi không có trong danh sách được phép.
        case notAllowed
        /// Vượt 30 thông điệp mỗi giây từ máy này.
        case rateLimited
        /// Hành động không nằm trong danh sách an toàn cho remote.
        case unsafeAction
    }

    public static let maxMessagesPerSecond = 30
    static let maxTrackedHosts = 64

    public var settings: OSCInboundSettings
    let isLocalAddress: @Sendable (String) -> Bool
    private var recent: [String: [Double]] = [:]

    /// `isLocalAddress`: ở ứng dụng là `RemoteAccessBox.allowsControl` (mạng nội bộ, trừ dải VPN đang bật).
    public init(settings: OSCInboundSettings, isLocalAddress: @escaping @Sendable (String) -> Bool) {
        self.settings = settings
        self.isLocalAddress = isLocalAddress
    }

    /// Có nhận `count` thông điệp (một gói OSC, có thể là bundle nhiều thông điệp) từ `host` lúc `time` (giây, đồng hồ
    /// đơn điệu) không. Trần tính theo thông điệp, không theo gói (D13, dò lỗi 25/12): gói vượt phần còn lại của giây bị
    /// bỏ cả gói. Thông điệp bị từ chối vì tắt, ngoài mạng, ngoài danh sách thì không tính vào trần tốc độ.
    public mutating func admit(host: String, at time: Double, count: Int = 1) -> Decision {
        guard settings.enabled else { return .disabled }
        guard isLocalAddress(host) else { return .notLocal }
        let normalized = Self.normalize(host)
        if !settings.allowedHosts.isEmpty, !settings.allowedHosts.map(Self.normalize).contains(normalized) {
            return .notAllowed
        }
        let count = max(1, count)
        var list = (recent[normalized] ?? []).filter { time - $0 < 1 && time >= $0 }
        guard list.count + count <= Self.maxMessagesPerSecond else {
            recent[normalized] = list
            return .rateLimited
        }
        if recent[normalized] == nil, recent.count >= Self.maxTrackedHosts {
            // Bảng đầy: chỉ bỏ máy đã im hơn một giây. Không xoá sạch bảng (D13: đủ 64 địa chỉ là xoá hết bộ đếm của
            // mọi máy); vẫn đầy thì từ chối máy mới cho tới khi có chỗ.
            recent = recent.filter { _, times in times.contains { time - $0 < 1 && time >= $0 } }
            guard recent.count < Self.maxTrackedHosts else {
                return .rateLimited
            }
        }
        list.append(contentsOf: repeatElement(time, count: count))
        recent[normalized] = list
        return .accept
    }

    /// Hành động có được chạy từ OSC không: chỉ các hành động an toàn cho remote.
    public static func permits(_ action: ControlAction) -> Decision {
        action.isRemoteSafe ? .accept : .unsafeAction
    }

    /// Bỏ vùng (`%en0`), ngoặc vuông, chữ hoa.
    static func normalize(_ host: String) -> String {
        var text = host.trimmingCharacters(in: .whitespaces).lowercased()
        if text.hasPrefix("["), text.hasSuffix("]") { text = String(text.dropFirst().dropLast()) }
        if let zone = text.firstIndex(of: "%") { text = String(text[..<zone]) }
        if text.hasPrefix("::ffff:") { text = String(text.dropFirst(7)) }
        return text
    }
}
