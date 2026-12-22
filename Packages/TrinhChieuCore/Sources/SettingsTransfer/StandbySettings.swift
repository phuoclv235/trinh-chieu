import Foundation

/// Gói cài đặt gửi máy dự phòng qua `GET /node/standby/settings` (TM.11 mục 4.3). Đường `/node/` chưa mã hoá, nên gói chỉ
/// gồm nhóm được cho phép rõ ràng ở đây và không bao giờ có khoá bí mật. Lọc ở cả hai đầu: máy chính trước khi gửi, máy dự
/// phòng lúc đọc.
///
/// Những thứ gắn với máy (gán màn theo UUID, thiết bị tiếng, thư mục thư viện, đăng nhập Zoom) vốn không có trong
/// ``SettingsBundle`` nào: tầng ứng dụng không đưa vào khi gom mục.
public enum StandbySettings {
    /// Trần thân gói, cả lúc gửi lẫn lúc đọc.
    public static let maxBytes = 1 << 20
    static let secretPrefix = "secret."

    /// Nhóm có được gửi không. `switch` đủ ca, không `default`: thêm nhóm mới vào ``SettingsGroup`` là phải quyết định ở
    /// đây. Chưa chắc thì `false`.
    public static func isShared(_ group: SettingsGroup) -> Bool {
        switch group {
        case .apiKeys:
            // Khoá trả tiền và khoá ứng dụng Zoom: nhập riêng ở máy dự phòng bằng tệp `.tccfg` có mật khẩu.
            return false
        case .interpretation:
            // Kiểu phụ đề, bối cảnh buổi nhóm.
            return true
        case .zoom:
            // Khung cắt Nguồn Zoom, Cửa sổ phát; tài khoản Zoom nằm ở Keychain, không ở nhóm này.
            return true
        case .lighting:
            // Công tắc, tên dây đã xác nhận, cách thoát: dây USB-DMX chuyển sang là chạy.
            return true
        case .general:
            // Phím tắt, mẫu chữ, bản Kinh Thánh, kiểu đếm ngược, màn hình nhắc.
            return true
        }
    }

    public static var sharedGroups: [SettingsGroup] {
        SettingsGroup.allCases.filter(isShared)
    }

    /// Mục có được gửi không: nhóm cho phép, và không phải khoá bí mật dù bị xếp nhầm nhóm.
    public static func isShared(_ entry: SettingsEntry) -> Bool {
        isShared(entry.group) && !entry.isSecret && !entry.id.lowercased().hasPrefix(secretPrefix)
    }

    public static func filtered(_ bundle: SettingsBundle) -> SettingsBundle {
        var copy = bundle
        copy.entries = bundle.entries.filter(isShared)
        return copy
    }

    /// Thân để gửi, đã lọc. `nil` khi không mã hoá được hay quá trần.
    public static func encode(_ bundle: SettingsBundle) -> Data? {
        guard let data = try? SettingsBundle.encoder().encode(filtered(bundle)), data.count <= maxBytes else {
            return nil
        }
        return data
    }

    /// Đọc thân nhận được, lọc lại lần nữa. `nil` khi hỏng, quá trần, hay của bản mới hơn: giữ gói đang có.
    public static func decode(_ data: Data) -> SettingsBundle? {
        guard data.count <= maxBytes,
            let bundle = try? SettingsBundle.decoder().decode(SettingsBundle.self, from: data),
            (1...SettingsBundle.currentVersion).contains(bundle.version)
        else {
            return nil
        }
        return filtered(bundle)
    }
}
