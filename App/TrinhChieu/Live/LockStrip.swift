import CoreModel
import SwiftUI

/// Dải dưới thanh công cụ của Khoá khi đang nhóm (TD.2 PR 2, mẫu `design/service-flow.html` phần "Khoá"):
/// - dòng giải thích khi một thao tác bị chặn, hiện ``LockFeedback/hintDuration`` giây rồi tự ẩn;
/// - lời nhắc lúc tới giờ nhóm mà chưa khoá, có nút "Khoá" và "Bỏ qua", tự ẩn sau ``reminderDuration`` giây,
///   không bao giờ tự khoá.
/// Nổi trên vùng làm việc thành khối gọn giữa mép trên (`MainWindow`), không đẩy bố cục xuống; dòng giải thích
/// không nhận chuột, lời nhắc chỉ nhận chuột trên chính khối của nó.
/// Chỉ đọc trạng thái, không chặn luồng chính; `TimelineView` thức đúng lúc dòng giải thích hết hạn, còn lại 15 giây một lần.
struct LockStrip: View {
    @Environment(AppEnvironment.self) private var environment

    /// Lời nhắc tự ẩn sau bao lâu.
    static let reminderDuration: TimeInterval = 20

    var body: some View {
        // Không thức mỗi giây (nhịp 1 giây bắt cả cửa sổ chính dàn lại, đo CPU 26/12): dòng giải thích tắt đúng lúc hết
        // hạn; lời nhắc khoá theo giờ bắt đầu thì xét mỗi 15 giây là đủ.
        let now = Date()
        if let blockedAt = environment.lockFeedback.blockedAt,
            case let hintEnd = blockedAt.addingTimeInterval(LockFeedback.hintDuration), hintEnd > now
        {
            TimelineView(.explicit([now, hintEnd])) { context in
                content(now: context.date)
            }
        } else {
            TimelineView(DiagnosticSwitches.periodic(by: 15)) { context in
                content(now: context.date)
            }
        }
    }

    @ViewBuilder private func content(now: Date) -> some View {
        if environment.isShowLocked, environment.lockFeedback.showsHint(now: now) {
            LockHintLine()
        } else if environment.showsLockReminder(now: now), let plan = environment.activePlan {
            LockReminderLine(planID: plan.id, start: plan.plannedStart ?? "")
        }
    }
}

/// "Đang khoá khi đang nhóm. Bấm ⌘L để mở khoá."
private struct LockHintLine: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.lock)
                .accessibilityHidden(true)
            Text("Đang khoá khi đang nhóm. Bấm")
                .font(Typography.control)
                .foregroundStyle(Palette.text2)
            KeyCap(keys: "⌘L")
            Text("để mở khoá.")
                .font(Typography.control)
                .foregroundStyle(Palette.text2)
        }
        .padding(.horizontal, 14)
        .frame(height: 30)
        .floatingStripBackground()
        // Chỉ để đọc: không nuốt cú bấm vào nút bên dưới.
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Đang khoá khi đang nhóm. Bấm Command L để mở khoá."))
    }
}

/// "Đã tới giờ nhóm 09:00. Khoá chương trình để không lỡ tay xoá, kéo mục?" kèm vạch đếm lùi 20 giây.
private struct LockReminderLine: View {
    let planID: UUID
    let start: String
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var remaining: CGFloat = 1

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "clock")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.text2)
                .accessibilityHidden(true)
            (Text(verbatim: UIText.s("Đã tới giờ nhóm %@. ", "\(start)")).font(Typography.controlStrong)
                .foregroundStyle(Palette.text)
                + Text("Khoá khi đang nhóm?").font(Typography.control)
                .foregroundStyle(Palette.text3))
                .lineLimit(1)
                .fixedSize()
            Button {
                environment.toggleShowLock()
            } label: {
                Label {
                    Text("Khoá")
                } icon: {
                    Image(systemName: "lock.fill")
                }
            }
            .buttonStyle(ControlButtonStyle(small: true))
            Button {
                environment.lockFeedback.dismissReminder(for: planID)
            } label: {
                Text("Bỏ qua")
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 4)
        .frame(minHeight: 38)
        .overlay(alignment: .bottom) {
            GeometryReader { proxy in
                Rectangle()
                    .fill(Palette.text3)
                    .frame(width: proxy.size.width * remaining, height: 2)
            }
            .frame(height: 2)
        }
        .floatingStripBackground()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Nhắc khoá chương trình"))
        .task(id: planID) {
            remaining = 1
            if !reduceMotion {
                withAnimation(.linear(duration: LockStrip.reminderDuration)) { remaining = 0 }
            }
            // Tự ẩn sau 20 giây: coi như "Bỏ qua", không tự khoá. Bị huỷ (bấm Khoá, đổi chương trình) thì thôi.
            try? await Task.sleep(for: .seconds(LockStrip.reminderDuration))
            guard !Task.isCancelled else { return }
            environment.lockFeedback.dismissReminder(for: planID)
        }
    }
}

extension View {
    /// Khối nổi của dải khoá: nền nút, bo góc, bóng nhẹ, cách mép trên 8 điểm (không đẩy bố cục, Phuoc từng góp ý
    /// "thanh cảnh báo làm nhảy danh sách").
    fileprivate func floatingStripBackground() -> some View {
        self
            .background(Palette.bgRaised)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
            .padding(.top, 8)
            .padding(.horizontal, 16)
    }
}
