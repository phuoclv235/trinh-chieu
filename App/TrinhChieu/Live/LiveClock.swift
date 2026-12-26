import AppKit
import CoreModel
import SwiftUI

// MARK: - Đồng hồ

/// Khối "Giờ thật": ngày (gọi Chúa Nhật theo cách Hội Thánh), giờ lớn, giờ trang đang chiếu lên màn.
struct LiveClockBlock: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        // Giờ lớn tự vẽ theo nhịp ngoài SwiftUI (``TickingText``), ngày đổi mỗi phút: khối này không bắt cửa sổ chính
        // dàn lại mỗi giây (đo CPU 26/12).
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Real time").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                Spacer(minLength: 8)
                TimelineView(DiagnosticSwitches.periodic(by: 60)) { context in
                    Text(verbatim: LiveClock.dayText(context.date)).font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                }
            }
            .padding(.bottom, 8)
            TickingText(
                interval: 1, font: NSFont.monospacedDigitSystemFont(ofSize: 40, weight: .semibold),
                color: Palette.text, widthSample: "00:00:00", tracking: -1
            ) { date in
                LiveClock.timeText(date)
            }
            .padding(.bottom, 8)
            .accessibilityElement()
            .accessibilityLabel(Text("Real time"))
            if let item = environment.livePlanItemID, let plan = environment.activePlan,
                let actual = environment.actualStart(of: item)
            {
                planRows(item: item, plan: plan, actual: actual)
            } else if let wentLive = environment.show?.state.live?.wentLiveAt {
                ClockRow(
                    title: String(localized: "Current slide went live"), value: LiveClock.shortTime(wentLive))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Mục chương trình đang chiếu: giờ bắt đầu thật, chênh lệch với dự kiến, giờ kết thúc dự kiến.
    @ViewBuilder private func planRows(item: UUID, plan: ServicePlan, actual: Date) -> some View {
        let schedule = PlanSchedule(plan: plan)
        ClockRow(title: String(localized: "This item started"), value: LiveClock.shortTime(actual))
        if let planned = schedule.starts[item] {
            ClockRow(
                title: String(format: String(localized: "Compared with plan %@"), LiveClock.shortTime(planned)),
                value: Self.punctualityText(Punctuality(actual: actual, planned: planned)),
                tint: Punctuality.isLate(actual: actual, planned: planned) ? Palette.late : Palette.ok)
        }
        if let end = schedule.end {
            ClockRow(title: String(localized: "Planned end"), value: LiveClock.shortTime(end))
        }
    }

    static func punctualityText(_ punctuality: Punctuality) -> String {
        switch punctuality {
        case .onTime: return String(localized: "On time")
        case .early(let minutes) where minutes >= 60: return String(localized: "Sớm ") + spanText(minutes: minutes)
        case .late(let minutes) where minutes >= 60: return String(localized: "Trễ ") + spanText(minutes: minutes)
        case .early(let minutes): return String(format: String(localized: "%lld min early"), minutes)
        case .late(let minutes): return String(format: String(localized: "%lld min late"), minutes)
        }
    }

    /// Khoảng chênh từ 1 giờ: "1 giờ 5 phút", "2 ngày 11 giờ" (thử trên Mac 2026-12-03: "Sớm 3540 phút" khó đọc).
    static func spanText(minutes: Int) -> String {
        let days = minutes / 1440
        let hours = (minutes % 1440) / 60
        let rest = minutes % 60
        if days > 0 {
            return hours > 0 ? UIText.s("%@ ngày %@ giờ", "\(days)", "\(hours)") : UIText.s("%@ ngày", "\(days)")
        }
        return rest > 0 ? UIText.s("%@ giờ %@ phút", "\(hours)", "\(rest)") : UIText.s("%@ giờ", "\(hours)")
    }
}

/// Một dòng của khối đồng hồ (`.clock__row`).
struct ClockRow: View {
    let title: String
    let value: String
    var tint: Color = Palette.text

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack {
                Text(verbatim: title).font(Typography.caption).foregroundStyle(Palette.text2)
                Spacer(minLength: 8)
                Text(verbatim: value).font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(tint)
            }
            .padding(.vertical, 4)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Định dạng giờ cho khối đồng hồ.
enum LiveClock {
    /// Tên thứ theo cách gọi của Hội Thánh Tin Lành: Chúa Nhật, không "Chủ Nhật".
    static let weekdays = [
        String(localized: "Chúa Nhật"), String(localized: "Thứ Hai"), String(localized: "Thứ Ba"),
        String(localized: "Thứ Tư"), String(localized: "Thứ Năm"), String(localized: "Thứ Sáu"),
        String(localized: "Thứ Bảy"),
    ]

    /// "Chúa Nhật 30/11/2026".
    static func dayText(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.weekday, .day, .month, .year], from: date)
        let weekday = weekdays[((parts.weekday ?? 1) - 1 + 7) % 7]
        return String(format: "%@ %02d/%02d/%d", weekday, parts.day ?? 1, parts.month ?? 1, parts.year ?? 2000)
    }

    /// "9:12:48".
    static func timeText(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%d:%02d:%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    /// "9:10".
    static func shortTime(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}
