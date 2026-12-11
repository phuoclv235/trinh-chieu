import Foundation

/// Phiên bản gói Cầu nối Zoom (`ZoomBridgeHost.app`, TZ.16) mà bản Hệ thống này cần.
///
/// Là 12 ký tự đầu SHA-256 của thư mục `Extensions/ZoomBridge/Kit`, do `scripts/zoom-kit-version.sh --write` ghi;
/// `scripts/check.sh --quick` báo lỗi khi mã Kit đổi mà hằng này chưa ghi lại. Kịch bản dựng gói ghi cùng giá trị vào
/// khoá ``infoKey`` của `Info.plist` trong gói; dịch vụ XPC và bộ cài so hai giá trị trước khi dùng gói.
enum ZoomBridgeKitVersion {
    static let expected = "012bcebeedfb"
    /// Khoá trong `Info.plist` của `ZoomBridgeHost.app`. Gói dựng trước TZ.16 không có khoá này.
    static let infoKey = "TCKitVersion"

    /// Phiên bản ghi trong gói tại `app`; `nil` khi gói không ghi (bản cũ) hoặc không đọc được `Info.plist`.
    static func installedVersion(of app: URL) -> String? {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
            let object = try? PropertyListSerialization.propertyList(from: data, format: nil),
            let dict = object as? [String: Any]
        else { return nil }
        return dict[infoKey] as? String
    }
}
