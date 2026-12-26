import Foundation

/// Lời báo nhẹ ở màn điều khiển về sự cố (TR.4 mục 3), dựng từ bản ghi nhật ký. Không chứa nội dung người dùng: chỉ
/// loại sự cố, giờ, thời lượng và nhãn việc (nhãn hằng).
public enum IncidentNotice {
    /// Lời báo lúc mở về lần chạy trước, `nil` khi không có sự cố đáng báo.
    ///
    /// - Parameters:
    ///   - records: các bản ghi chưa báo (của lần chạy trước).
    ///   - recoveryShown: dải khôi phục buổi nhóm (TR.2) đã báo lần trước thoát không sạch: không báo lại
    ///     `uncleanExit`.
    ///   - now: giờ hiện tại, để biết sự cố có cùng ngày không.
    ///   - calendar: lịch có múi giờ của máy.
    public static func previousRun(
        _ records: [IncidentRecord], recoveryShown: Bool, now: Date, calendar: Calendar = .current
    ) -> String? {
        let relevant = records.filter { record in
            record.kind.isSerious && !(recoveryShown && record.kind == .uncleanExit)
        }
        guard let worst = IncidentSummary(records: relevant).worst else { return nil }
        let time = timeText(worst.startedAt, now: now, calendar: calendar)
        var text: String
        switch worst.kind {
        case .stall, .hangReport, .hitch:
            if let duration = worst.duration {
                text = UIText.s("Lần chạy trước Hệ thống bị đứng %@ lúc %@", "\(secondsText(duration))", "\(time)")
            } else {
                text = UIText.s("Lần chạy trước Hệ thống bị đứng lúc %@ và không chạy lại được", "\(time)")
            }
            if let activity = worst.activity {
                text += UIText.s(" khi đang %@", "\(activity)")
            }
        case .renderStall:
            text = UIText.s("Lần chạy trước một đầu ra ngừng ra hình lúc %@", "\(time)")
        case .crashReport:
            text = UIText.s("Lần chạy trước Hệ thống bị dừng đột ngột lúc %@", "\(time)")
        case .uncleanExit:
            text = UIText.s("Lần chạy trước Hệ thống không thoát bình thường (lần cuối còn chạy lúc %@)", "\(time)")
        case .deviceLost, .deviceFlapping:
            text = deviceLost(worst, time: time)
        }
        let others = relevant.reduce(0) { $0 + $1.count } - worst.count
        if others > 0 {
            text += UIText.s(", cùng %@ sự cố khác", "\(others)")
        }
        return text + "."
    }

    /// "Lần chạy trước thiết bị âm thanh đã chọn bị rớt lúc 10:42, có lại sau 3 giây".
    static func deviceLost(_ record: IncidentRecord, time: String) -> String {
        let device = record.device?.localizedName ?? UIText.t("một thiết bị")
        var text = UIText.s("Lần chạy trước %@ bị rớt lúc %@", "\(device)", "\(time)")
        if let duration = record.duration {
            text += UIText.s(", có lại sau %@", "\(secondsText(duration))")
        } else {
            text += UIText.t(" và chưa có lại")
        }
        return text
    }

    /// Lời báo ngay sau khi luồng chính hết đứng (chỉ cho `stall`; `hitch` không báo gì).
    public static func stallEnded(duration: Double, activity: String?) -> String {
        var text = UIText.s("Hệ thống vừa bị đứng %@", "\(secondsText(duration))")
        if let activity {
            text += UIText.s(" khi đang %@", "\(activity)")
        }
        return text + UIText.t("; nay đã chạy lại.")
    }

    /// Lời báo ngay khi một đầu ra hết đứng hình (`renderStall`).
    public static func renderStallEnded(duration: Double) -> String {
        UIText.s("Một đầu ra vừa đứng hình %@; nay đã chạy lại.", "\(secondsText(duration))")
    }

    /// "3 giây"; dưới 10 giây không tròn thì một chữ số thập phân ("2,5 giây").
    static func secondsText(_ duration: Double) -> String {
        let value = max(0, duration)
        let tenths = (value * 10).rounded()
        if value < 10, tenths.truncatingRemainder(dividingBy: 10) != 0 {
            let whole = Int(tenths / 10)
            let fraction = Int(tenths) % 10
            return UIText.s("%@,%@ giây", "\(whole)", "\(fraction)")
        }
        return UIText.s("%@ giây", "\(Int(value.rounded()))")
    }

    /// "10:42" khi cùng ngày, "10:42 ngày 09/12" khi khác ngày.
    static func timeText(_ date: Date, now: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute, .day, .month], from: date)
        let clock = "\(twoDigits(parts.hour)):\(twoDigits(parts.minute))"
        if calendar.isDate(date, inSameDayAs: now) {
            return clock
        }
        return clock + UIText.s(" ngày %@/%@", "\(twoDigits(parts.day))", "\(twoDigits(parts.month))")
    }

    private static func twoDigits(_ value: Int?) -> String {
        let number = value ?? 0
        return number < 10 ? "0\(number)" : "\(number)"
    }
}
