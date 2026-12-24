import CoreModel
import Foundation
import LocalWeb

/// Chữ và địa chỉ cho Cài đặt > Từ xa (giai đoạn 5, X5; mẫu `design/settings-remote.html`). Thuần để test trên Linux;
/// thẻ Cài đặt ở ứng dụng chỉ hiển thị.
public enum RemoteSettingsText {
    /// Địa chỉ hiện ở dòng "Địa chỉ" và hộp Ghép, dạng `192.168.1.20:8717/remote`; `nil` khi chưa có IPv4 nội bộ.
    public static func address(addresses: [String], port: Int) -> String? {
        guard (1...65_535).contains(port), let host = JoinInfo.bestAddress(addresses) else {
            return nil
        }
        return "\(host):\(port)/remote"
    }

    /// Đường dẫn in vào mã QR: mở trang remote và điền sẵn mã ghép (trang đọc `#c=`, rồi xoá khỏi thanh địa chỉ).
    /// Mã nằm sau `#` nên trình duyệt không gửi lên máy chủ hay ghi vào lịch sử máy chủ.
    public static func joinURL(addresses: [String], port: Int, code: String) -> URL? {
        guard let base = JoinInfo.url(addresses: addresses, port: port) else {
            return nil
        }
        let digits = code.filter { $0.isASCII && $0.isNumber }
        guard digits.count == 6 else {
            return nil
        }
        return URL(string: "\(base.absoluteString)remote/#c=\(digits)")
    }

    /// Mã 6 số tách hai nhóm cho dễ đọc: "481 072".
    public static func code(_ code: String) -> String {
        guard code.count == 6 else {
            return code
        }
        return "\(code.prefix(3)) \(code.suffix(3))"
    }

    /// Đếm ngược "1:14" tới lúc mã đổi; âm thì "0:00".
    public static func countdown(_ remaining: TimeInterval) -> String {
        let seconds = max(Int(remaining.rounded(.up)), 0)
        let tail = seconds % 60
        return "\(seconds / 60):\(tail < 10 ? "0" : "")\(tail)"
    }

    /// Phần đã trôi của mã (0 tới 1) cho thanh dưới đếm ngược.
    public static func progress(remaining: TimeInterval, lifetime: TimeInterval) -> Double {
        guard lifetime > 0 else {
            return 0
        }
        return min(max(remaining / lifetime, 0), 1)
    }

    /// Tên quyền trên giao diện. `short` cho cột bảng thiết bị ("Đầy đủ").
    public static func role(_ role: RemoteRole, short: Bool = false) -> String {
        switch role {
        case .advance: return UIText.t("Chỉ sang trang")
        case .operator: return short ? UIText.t("Đầy đủ") : UIText.t("Điều khiển đầy đủ")
        }
    }

    /// Cột "lần cuối thấy": "Đang nối", "Vừa xong", "12 phút trước", "Hôm nay", "Hôm qua", "Chúa Nhật trước" (tuần
    /// trước), "Thứ Tư" (trong tuần này), hoặc "03/12".
    public static func lastSeen(_ date: Date, connected: Bool, now: Date, calendar: Calendar = .current) -> String {
        if connected {
            return UIText.t("Đang nối")
        }
        let elapsed = now.timeIntervalSince(date)
        if elapsed < 60 {
            return UIText.t("Vừa xong")
        }
        if elapsed < 3_600 {
            return UIText.s("%@ phút trước", "\(Int(elapsed / 60))")
        }
        if calendar.isDate(date, inSameDayAs: now) {
            return UIText.t("Hôm nay")
        }
        let startOfToday = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: startOfToday).day ?? 0
        if days == 1 {
            return UIText.t("Hôm qua")
        }
        if days < 7 {
            let weekday = weekdayName(calendar.component(.weekday, from: date))
            let sameWeek = calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear)
            return sameWeek ? weekday : UIText.s("%@ trước", "\(weekday)")
        }
        let parts = calendar.dateComponents([.day, .month], from: date)
        let day = parts.day ?? 1
        let month = parts.month ?? 1
        return "\(day < 10 ? "0" : "")\(day)/\(month < 10 ? "0" : "")\(month)"
    }

    /// Chân bảng thiết bị: "3 thiết bị · 2 đang nối".
    public static func footer(count: Int, connected: Int) -> String {
        UIText.s("%@ thiết bị · %@ đang nối", "\(count)", "\(connected)")
    }

    /// Lời báo khi Hệ thống phải nghe ở cổng khác cổng mặc định; `nil` khi đúng cổng mặc định.
    public static func portMoved(port: Int, preferred: Int) -> String? {
        guard port != preferred else {
            return nil
        }
        return UIText.s(
            "Cổng %@ đang bị ứng dụng khác dùng nên Hệ thống chuyển sang %@. Điện thoại đã ghép tự ", "\(preferred)",
            "\(port)")
            + UIText.t("tìm địa chỉ mới; mã QR cũ in ra giấy cần in lại.")
    }

    /// Lời báo sau khi ghép xong: "Đã ghép “iPhone” · Chỉ sang trang".
    public static func paired(_ device: RemoteDevice) -> String {
        UIText.s("Đã ghép “%@” · %@", "\(device.name)", "\(role(device.role))")
    }

    /// Tên thứ theo `Calendar.component(.weekday)` (1 là Chúa Nhật).
    static func weekdayName(_ weekday: Int) -> String {
        switch weekday {
        case 1: return UIText.t("Chúa Nhật")
        case 2: return UIText.t("Thứ Hai")
        case 3: return UIText.t("Thứ Ba")
        case 4: return UIText.t("Thứ Tư")
        case 5: return UIText.t("Thứ Năm")
        case 6: return UIText.t("Thứ Sáu")
        default: return UIText.t("Thứ Bảy")
        }
    }
}
