import CoreModel
import SwiftUI

/// Nút Ghi trên thanh công cụ (TG.1 PR 3, mẫu `design/recording.html`): bốn trạng thái Sẵn sàng, Đang ghi, Cảnh báo
/// (vẫn ghi), Lỗi (đã dừng). Bấm mở bảng chi tiết ngay dưới nút, không ghi ngay, để không lỡ tay.
struct RecordButton: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isShown = false

    enum Look: Equatable {
        case ready
        case recording
        case warning(String)
        case failed
    }

    var body: some View {
        let recording = environment.recording
        let look = Self.look(of: recording)
        Button {
            isShown.toggle()
        } label: {
            label(look: look, recording: recording)
                .padding(.leading, 9)
                .padding(.trailing, 10)
                .frame(height: Metrics.controlHeight)
                .background(
                    RoundedRectangle(cornerRadius: Metrics.radius).fill(isShown ? Palette.bgPressed : Palette.bgRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(border(look), lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: tooltip(look: look, recording: recording)))
        .accessibilityLabel(Text("Ghi hình"))
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            RecordingPanel(close: { isShown = false })
                .environment(environment)
        }
    }

    static func look(of recording: RecordingController) -> Look {
        if recording.isFailed { return .failed }
        guard recording.isActive else { return .ready }
        switch recording.warning {
        case .lowSpace(let minutes)?: return .warning(UIText.s("còn %@ phút", "\(minutes)"))
        case .noAudio?: return .warning("Không có tiếng")
        case .switchedToFallback?: return .warning("Đã chuyển ổ")
        case nil: return recording.frameStats.isDroppingTooMuch ? .warning("Rớt khung") : .recording
        }
    }

    @ViewBuilder private func label(look: Look, recording: RecordingController) -> some View {
        HStack(spacing: 8) {
            switch look {
            case .ready:
                RecordDot(isOn: false)
                Text(verbatim: "Ghi").font(Typography.controlStrong).foregroundStyle(Palette.text)
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.danger)
                Text("Đã dừng ghi").font(Typography.controlStrong).foregroundStyle(Palette.danger)
            case .recording, .warning:
                RecordDot(isOn: true)
                if recording.autoRun != nil {
                    // TG.2: bản do hành động mở.
                    AutoRecordChip(isLate: look == .recording && Self.autoWarning(recording))
                }
                ElapsedText(start: recording.startedAt)
                // Cửa sổ hẹp chỉ còn chấm và thời lượng.
                ViewThatFits(in: .horizontal) {
                    tail(look: look, recording: recording)
                    EmptyView()
                }
            }
        }
    }

    @ViewBuilder private func tail(look: Look, recording: RecordingController) -> some View {
        HStack(spacing: 8) {
            Rectangle().fill(Palette.lineStrong).frame(width: 1, height: 14)
            if case .warning(let text) = look {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10)).foregroundStyle(Palette.late)
                Text(verbatim: text).font(Typography.control).foregroundStyle(Palette.late)
            } else if let run = recording.autoRun {
                AutoStopText(stopAt: run.stopAt, isLate: Self.autoWarning(recording))
            } else if let left = recording.minutesLeft {
                Text(verbatim: UIText.s("còn %@", "\(RecordingFormat.hoursLeft(minutes: left))"))
                    .font(Typography.control)
                    .foregroundStyle(Palette.text2)
            }
        }
        .fixedSize()
    }

    /// Tự ghi còn ít phút tới trần (dải báo "Tự ghi sẽ dừng lúc …" đang hiện).
    static func autoWarning(_ recording: RecordingController) -> Bool {
        if case .warn? = recording.autoNotice { return recording.autoRun != nil }
        return false
    }

    private func border(_ look: Look) -> Color {
        if look == .recording, Self.autoWarning(environment.recording) { return Palette.late }
        return switch look {
        case .ready, .recording: Palette.lineStrong
        case .warning: Palette.late
        case .failed: Palette.danger
        }
    }

    private func tooltip(look: Look, recording: RecordingController) -> String {
        switch look {
        case .ready:
            let target = recording.prospect().settings.target == .program ? "Màn LED" : "hình gửi Zoom"
            return UIText.s("Ghi %@ · bấm để xem chi tiết rồi Bắt đầu ghi", "\(target)")
        case .recording:
            if let run = recording.autoRun {
                let item = run.itemTitle.map { UIText.s(" từ mục \u{201C}%@\u{201D}", "\($0)") } ?? ""
                return UIText.s("Tự ghi%@ · tự dừng lúc %@", "\(item)", "\(RecordingFormat.clock(run.stopAt))")
            }
            return String(localized: "Đang ghi hình · bấm để xem chi tiết hoặc dừng")
        case .warning(let text): return UIText.s("Vẫn đang ghi · %@", "\(text)")
        case .failed: return String(localized: "Đã dừng ghi vì lỗi · bấm để xem lý do")
        }
    }
}

/// Nhãn "Tự ghi" trên nút Ghi (TG.2): viền mảnh, vàng chanh khi sắp chạm trần.
struct AutoRecordChip: View {
    var isLate: Bool

    var body: some View {
        Text("Tự ghi")
            .font(Typography.small.weight(.semibold))
            .foregroundStyle(isLate ? Palette.late : Palette.text2)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radiusXS)
                    .strokeBorder(isLate ? Palette.late : Palette.lineStrong, lineWidth: 1))
    }
}

/// "dừng lúc 11:30", hay "dừng sau 5 phút" (vàng chanh) khi sắp chạm trần; đếm lại mỗi 15 giây.
struct AutoStopText: View {
    var stopAt: Date
    var isLate: Bool

    var body: some View {
        if isLate {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                let minutes = max(1, Int((stopAt.timeIntervalSince(context.date) / 60).rounded(.up)))
                HStack(spacing: 4) {
                    Image(systemName: "clock").font(.system(size: 10))
                    Text(verbatim: UIText.s("dừng sau %@ phút", "\(minutes)")).font(Typography.control)
                }
                .foregroundStyle(Palette.late)
            }
        } else {
            Text(verbatim: UIText.s("dừng lúc %@", "\(RecordingFormat.clock(stopAt))"))
                .font(Typography.control)
                .foregroundStyle(Palette.text2)
        }
    }
}

/// Chấm ghi: vòng rỗng khi chưa ghi; đỏ `--rec` thở chậm khi đang ghi (tắt thở khi giảm chuyển động).
struct RecordDot: View {
    var isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(isOn ? Palette.rec : Color.clear)
            .overlay(Circle().strokeBorder(isOn ? Color.clear : Palette.text2, lineWidth: 1.5))
            .frame(width: 9, height: 9)
            .opacity(isOn && dim ? 0.45 : 1)
            .onAppear {
                guard isOn, !reduceMotion else { return }
                withAnimation(.easeInOut(duration: Motion.breath / 2).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

/// Thời lượng đã ghi, đổi mỗi giây.
struct ElapsedText: View {
    var start: Date?
    var font: Font = Typography.number

    var body: some View {
        if let start {
            TimelineView(.periodic(from: start, by: 1)) { context in
                Text(verbatim: RecordingFormat.elapsed(context.date.timeIntervalSince(start)))
                    .font(font)
                    .foregroundStyle(Palette.text)
            }
        }
    }
}

/// Định dạng số của phần ghi hình.
enum RecordingFormat {
    static func elapsed(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    /// "58 giờ", "14 phút".
    static func hoursLeft(minutes: Int) -> String {
        minutes >= 120 ? UIText.s("%@ giờ", "\(minutes / 60)") : UIText.s("%@ phút", "\(minutes)")
    }

    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// "~/Movies/TrinhChieu".
    static func path(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }
}
