import Foundation
import Testing

@testable import ControlWeb

@Suite("Giai đoạn 5 X5: chữ của Cài đặt > Từ xa")
struct RemoteSettingsTextTests {
    @Test("Địa chỉ và đường dẫn mã QR chọn IPv4 nội bộ, mã nằm sau #")
    func addresses() {
        let list = ["127.0.0.1", "fe80::1", "10.0.0.4", "192.168.1.20"]
        #expect(RemoteSettingsText.address(addresses: list, port: 8_717) == "192.168.1.20:8717/remote")
        #expect(
            RemoteSettingsText.joinURL(addresses: list, port: 8_718, code: "481072")?.absoluteString
                == "http://192.168.1.20:8718/remote/#c=481072")
        #expect(RemoteSettingsText.address(addresses: ["127.0.0.1", "::1"], port: 8_717) == nil)
        #expect(RemoteSettingsText.joinURL(addresses: list, port: 8_717, code: "12") == nil)
        #expect(RemoteSettingsText.address(addresses: list, port: 0) == nil)
    }

    @Test("Mã tách hai nhóm, đếm ngược và thanh tiến độ")
    func codeAndCountdown() {
        #expect(RemoteSettingsText.code("481072") == "481 072")
        #expect(RemoteSettingsText.countdown(74) == "1:14")
        #expect(RemoteSettingsText.countdown(5.2) == "0:06")
        #expect(RemoteSettingsText.countdown(-3) == "0:00")
        #expect(RemoteSettingsText.progress(remaining: 60, lifetime: 120) == 0.5)
        #expect(RemoteSettingsText.progress(remaining: 200, lifetime: 120) == 1)
        #expect(RemoteSettingsText.progress(remaining: 10, lifetime: 0) == 0)
    }

    @Test("Lần cuối thấy: đang nối, phút, hôm qua, thứ tuần trước, ngày")
    func lastSeen() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        calendar.firstWeekday = 2
        // Thứ Tư 16/12/2026, 10:00 giờ VN.
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 10)))
        func text(_ offset: TimeInterval, connected: Bool = false) -> String {
            RemoteSettingsText.lastSeen(now - offset, connected: connected, now: now, calendar: calendar)
        }
        #expect(text(9_999, connected: true) == "Đang nối")
        #expect(text(20) == "Vừa xong")
        #expect(text(12 * 60) == "12 phút trước")
        #expect(text(3 * 3_600) == "Hôm nay")
        #expect(text(24 * 3_600) == "Hôm qua")
        #expect(text(2 * 24 * 3_600) == "Thứ Hai")
        #expect(text(3 * 24 * 3_600) == "Chúa Nhật trước")
        #expect(text(13 * 24 * 3_600) == "03/12")
    }

    @Test("Chân bảng, quyền, lời báo cổng và ghép xong")
    func labels() {
        #expect(RemoteSettingsText.footer(count: 3, connected: 2) == "3 thiết bị · 2 đang nối")
        #expect(RemoteSettingsText.role(.operator, short: true) == "Đầy đủ")
        #expect(RemoteSettingsText.role(.operator) == "Điều khiển đầy đủ")
        #expect(RemoteSettingsText.portMoved(port: 8_717, preferred: 8_717) == nil)
        #expect(RemoteSettingsText.portMoved(port: 8_718, preferred: 8_717)?.hasPrefix("Cổng 8717") == true)
        let device = RemoteDevice(
            id: "a", token: String(repeating: "0", count: 64), name: "iPhone", role: .advance,
            pairedAt: Date(), lastSeen: Date())
        #expect(RemoteSettingsText.paired(device) == "Đã ghép “iPhone” · Chỉ sang trang")
    }
}
