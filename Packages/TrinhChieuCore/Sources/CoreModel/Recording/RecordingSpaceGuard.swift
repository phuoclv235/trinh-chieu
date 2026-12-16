import Foundation

/// Canh chỗ trống của thư mục ghi (TG.1). Hàm thuần: phần máy đọc chỗ trống mỗi 10 giây rồi hỏi ở đây.
public enum RecordingSpaceGuard {
    public enum Level: Sendable, Hashable {
        /// Còn đủ chỗ.
        case ok
        /// Còn dưới ``warnMinutes`` phút ghi: cảnh báo vàng.
        case low(minutesLeft: Int)
        /// Còn dưới ``floorBytes``: dừng ghi sạch, báo đỏ.
        case full
    }

    public static let warnMinutes = 15
    /// Dừng khi còn dưới 2 GB, để tệp đóng sạch và ổ hệ thống không đầy.
    public static let floorBytes: Int64 = 2_000_000_000
    /// Phép kiểm trước buổi nhóm: chỗ trống nên đủ chừng này giờ ghi.
    public static let preflightHours = 3

    public static func level(freeBytes: Int64, settings: RecordingSettings) -> Level {
        guard freeBytes >= floorBytes else {
            return .full
        }
        let minutes = minutesLeft(freeBytes: freeBytes, settings: settings)
        return minutes < warnMinutes ? .low(minutesLeft: minutes) : .ok
    }

    /// Số phút còn ghi được trước khi chạm ``floorBytes``, làm tròn xuống; âm hay dưới sàn thì 0.
    public static func minutesLeft(freeBytes: Int64, settings: RecordingSettings) -> Int {
        let usable = freeBytes > floorBytes ? Double(freeBytes - floorBytes) : 0
        let rate = settings.bytesPerSecond
        guard rate > 0, rate.isFinite else {
            return Int.max
        }
        let minutes = (usable / rate / 60).rounded(.down)
        return minutes >= Double(Int.max) ? Int.max : Int(minutes)
    }

    /// Đủ chỗ cho ``preflightHours`` giờ ghi.
    public static func coversPreflight(freeBytes: Int64, settings: RecordingSettings) -> Bool {
        minutesLeft(freeBytes: freeBytes, settings: settings) >= preflightHours * 60
    }
}
