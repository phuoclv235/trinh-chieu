import Foundation

/// Hằng chung của camera ảo (TZ.2), biên dịch vào cả ứng dụng lẫn tiện ích `TrinhChieuCamera`.
///
/// Tên thiết bị và tên hãng chỉ đặt ở đây: đổi một chỗ khi có tên thương mại.
enum VirtualCameraIdentity {
    /// Tên camera mà Zoom, Meet, Teams thấy.
    static let deviceName = "Hệ thống: Camera ảo"
    /// Tên hãng (giữ chỗ, đổi cùng tên thương mại).
    static let manufacturer = "TrinhChieu"
    /// Mã gói của tiện ích, cũng là định danh dùng khi cài và gỡ: mã gói của ứng dụng chủ thêm `.Camera` (bản thử
    /// `app.trinhchieu.TrinhChieu.thu` có tiện ích riêng). Chỉ có nghĩa khi đọc trong ứng dụng chủ.
    static func extensionBundleID(hostBundleID: String?) -> String {
        (hostBundleID ?? "app.trinhchieu.TrinhChieu") + ".Camera"
    }
    /// Định danh bền của thiết bị: ứng dụng tìm thiết bị theo mã này (`kCMIODevicePropertyDeviceUID`).
    static let deviceID = UUID(uuidString: "6F1C2B0E-3D7A-4C59-9E0B-6A8D1F2C7B31") ?? UUID()
    static let sourceStreamID = UUID(uuidString: "0C4E7A21-58B3-4F6D-A2C9-3E1B7D5F9A04") ?? UUID()
    static let sinkStreamID = UUID(uuidString: "B7D93F10-2A6C-4E85-91F4-5C0A8E3D6B72") ?? UUID()
    /// Thuộc tính tuỳ biến trên thiết bị: số phần mềm đang mở camera, dạng chuỗi ("0", "1"). Mã bốn ký tự `tcus`.
    static let clientsSelector: UInt32 = fourCharCode("tcus")
    static let clientsPropertyName = "4cc_tcus_glob_0000"
    /// Dòng chữ của khung chờ khi ứng dụng chưa gửi hình.
    static let placeholderText = "Hệ thống chưa phát hình"
    /// Nền than chì của khung chờ (`--bg-window`, #0e0f13).
    static let placeholderBackground: (red: Double, green: Double, blue: Double) = (14 / 255, 15 / 255, 19 / 255)
    /// Nhịp khung hình của camera.
    static let frameRate: Int32 = 30
    /// Hai cỡ hình camera khai báo, lớn trước.
    static let sizes: [(width: Int32, height: Int32)] = [(1920, 1080), (1280, 720)]

    static func fourCharCode(_ text: String) -> UInt32 {
        text.utf8.prefix(4).reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

/// Chọn khung để phát: khung mới nhất của ứng dụng nếu còn tươi, không thì khung chờ. Thuần, test được.
struct VirtualCameraFeed: Equatable, Sendable {
    /// Quá thời hạn này không có khung mới thì coi như ứng dụng đã tắt hoặc ngừng phát.
    static let staleAfterNanoseconds: UInt64 = 1_000_000_000

    enum Choice: Equatable, Sendable {
        case latest
        case placeholder
    }

    /// Mốc giờ máy (nano giây) của khung cuối nhận từ ứng dụng; `nil` là chưa nhận khung nào.
    var lastFrameTime: UInt64?

    mutating func received(at time: UInt64) {
        lastFrameTime = time
    }

    func choice(at now: UInt64) -> Choice {
        // Đồng hồ máy không lùi; nếu lùi (phòng xa) thì phát khung chờ thay vì giữ khung cũ mãi.
        guard let last = lastFrameTime, now >= last, now - last < Self.staleAfterNanoseconds else {
            return .placeholder
        }
        return .latest
    }

    /// Đọc số phần mềm đang dùng từ chuỗi của thuộc tính tuỳ biến. Chuỗi lạ coi như 0.
    static func clients(from text: String?) -> Int {
        guard let text, let value = Int(text.trimmingCharacters(in: .whitespaces)), value > 0 else { return 0 }
        return value
    }
}
