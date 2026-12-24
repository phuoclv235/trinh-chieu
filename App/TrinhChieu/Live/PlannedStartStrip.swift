import CoreModel
import SwiftUI

/// Dải báo "Đã tới giờ nhóm" (TD.6 PR 2, mẫu `design/live.html` trạng thái "Vòng: đã tới giờ nhóm"): cảnh báo vàng
/// nhẹ, không chuông (Phuoc duyệt 2026-12-02). Nút "Sang mục kế" khi vòng vẫn chạy; "Bỏ qua" ẩn tới lần tới giờ sau.
struct PlannedStartStrip: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let event = environment.plannedStartNotice {
            HStack(spacing: 12) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.late)
                    .accessibilityHidden(true)
                Text(verbatim: AppEnvironment.plannedStartMessage(event))
                    .font(Typography.control)
                    .foregroundStyle(Palette.text)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if Self.offersNext(event.outcome) {
                    Button {
                        if environment.goToNextPlanItem() {
                            environment.dismissedPlannedStart = event.startAt
                        }
                    } label: {
                        Text("Sang mục kế")
                    }
                    .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                }
                Button {
                    environment.dismissedPlannedStart = event.startAt
                } label: {
                    Text("Bỏ qua")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(Palette.late.opacity(0.10))
            .overlay(alignment: .bottom) { Hairline() }
            .accessibilityElement(children: .contain)
        }
    }

    /// Còn đứng ở vòng: mời sang mục kế bằng tay.
    static func offersNext(_ outcome: PlannedStartEvent.Outcome) -> Bool {
        switch outcome {
        case .waiting, .stopped, .expired, .missed: return true
        case .deferred, .wentNext, .noNextItem: return false
        }
    }
}

/// "còn 05:12" hay "đã tới giờ nhóm" ở đầu cột chương trình khi vòng trước giờ nhóm đang lên màn.
struct PlannedStartCountdown: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if environment.isPreServiceLoopLive, let start = environment.activePlanStartDate {
            TimelineView(DiagnosticSwitches.periodic(by: 1)) { context in
                let text = Self.text(start: start, now: context.date)
                Text(verbatim: text.value)
                    .font(Typography.numberSmall)
                    .monospacedDigit()
                    .foregroundStyle(text.isDue ? Palette.late : Palette.accent)
                    .lineLimit(1)
                    .help(
                        Text(verbatim: UIText.s("Thời gian còn lại tới giờ nhóm %@", "\(LiveClock.shortTime(start))")))
            }
            .fixedSize()
        }
    }

    /// Chữ đếm lùi: dưới một giờ "còn MM:SS", từ một giờ "còn H:MM:SS", qua giờ "đã tới giờ nhóm".
    static func text(start: Date, now: Date) -> (value: String, isDue: Bool) {
        let left = Int(start.timeIntervalSince(now).rounded(.up))
        guard left > 0 else { return (String(localized: "đã tới giờ nhóm"), true) }
        if left >= 3_600 {
            return (String(format: "còn %d:%02d:%02d", left / 3_600, left % 3_600 / 60, left % 60), false)
        }
        return (String(format: "còn %02d:%02d", left / 60, left % 60), false)
    }
}
