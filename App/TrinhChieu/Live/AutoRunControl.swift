import CoreModel
import SwiftUI

// Khối "Tự chạy" của Hành động theo trang (TD.4 PR 2, mẫu `design/service-flow.html` mục Hành động theo trang). Mẫu đặt
// khối này ở cột phải; từ T1.20 màn Trực tiếp không còn cột phải nên khối nằm trong thanh dưới lưới trang (nút nhỏ hiện
// giây đếm) và mở thành tấm nổi.

extension AppEnvironment {
    /// Công tắc tổng "Chạy hành động theo trang" (lưu trong trạng thái buổi nhóm, khôi phục sau crash).
    var runsSlideActions: Bool {
        show?.state.settings.runSlideActions ?? true
    }

    func setRunSlideActions(_ enabled: Bool) {
        var value = showSettings
        value.runSlideActions = enabled
        show?.updateSettings(value)
    }

    /// Trang đang lên màn có hẹn giờ tự sang trang.
    var hasAutoAdvance: Bool {
        show?.state.autoAdvance != nil
    }

    var isAutoAdvancePaused: Bool {
        show?.state.autoAdvance?.dueAt == nil
    }

    /// `⌘.`: tạm dừng hoặc chạy tiếp hẹn giờ tự sang trang. Không có hẹn giờ thì không làm gì.
    func toggleAutoAdvancePause() {
        guard let auto = show?.state.autoAdvance else { return }
        send(.setAutoAdvancePaused(auto.dueAt != nil))
    }
}

/// Câu trạng thái của khối Tự chạy, tách riêng để test.
enum AutoRunText {
    /// Dòng chính và dòng phụ. `nil` khi không có hẹn giờ.
    static func status(_ auto: AutoAdvanceState?, now: Date) -> (title: String, detail: String)? {
        guard let auto else { return nil }
        let left = auto.dueAt.map { max(0, $0.timeIntervalSince(now)) } ?? max(0, auto.remaining)
        let seconds = Int(left.rounded(.up))
        let then = auto.then == .next ? "Rồi sang trang kế" : "Rồi về lại trang đầu của mục"
        if auto.dueAt == nil {
            let reason = auto.isPausedByUser ? String(localized: "Đang tạm dừng") : String(localized: "Đang đóng băng")
            return (UIText.s("%@, còn %@ giây", "\(reason)", "\(seconds)"), then)
        }
        if auto.onMediaEnd {
            return (UIText.s("Chờ video hết, chậm nhất %@ giây", "\(seconds)"), then)
        }
        return (UIText.s("Sang trang sau %@ giây", "\(seconds)"), then)
    }

    /// Chữ ngắn trên nút ở thanh dưới lưới.
    static func short(_ auto: AutoAdvanceState?, runsActions: Bool, now: Date) -> String {
        guard runsActions else { return String(localized: "Hành động: tắt") }
        guard let auto else { return String(localized: "Tự chạy") }
        let left = auto.dueAt.map { max(0, $0.timeIntervalSince(now)) } ?? max(0, auto.remaining)
        let seconds = Int(left.rounded(.up))
        return auto.dueAt == nil ? UIText.s("Dừng · %@ giây", "\(seconds)") : UIText.s("%@ giây", "\(seconds)")
    }
}

/// Nút "Tự chạy" ở thanh dưới lưới trang: biểu tượng lặp, giây còn lại khi có hẹn giờ, chữ cam khi công tắc tổng tắt.
struct AutoRunButton: View {
    /// Khung Trang chiếu hẹp: khi chưa có hẹn giờ thì chỉ còn biểu tượng (câu đầy đủ ở `help`); đang đếm vẫn hiện số.
    var compact = false
    @Environment(AppEnvironment.self) private var environment
    @State private var isShown = false

    var body: some View {
        let auto = environment.show?.state.autoAdvance
        let runs = environment.runsSlideActions
        Button {
            isShown.toggle()
        } label: {
            // Chỉ đếm từng giây khi có hẹn giờ sang trang; không thì nhịp thưa (nhịp 1 giây bắt cả cửa sổ chính dàn lại
            // suốt buổi, đo CPU 26/12).
            TimelineView(DiagnosticSwitches.periodic(by: auto?.dueAt == nil ? 3_600 : 1)) { context in
                HStack(spacing: 5) {
                    Image(systemName: auto == nil ? "repeat" : (auto?.dueAt == nil ? "pause.circle" : "timer"))
                        .font(.system(size: 11, weight: .semibold))
                    if !compact || auto?.dueAt != nil {
                        Text(verbatim: AutoRunText.short(auto, runsActions: runs, now: context.date))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(runs ? (auto == nil ? Palette.text2 : Palette.accent) : Palette.late)
            }
        }
        .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
        .fixedSize()
        .help(Text("Tự chạy: tạm dừng tự sang trang (⌘.), bật tắt hành động theo trang"))
        .disabled(environment.show == nil)
        .popover(isPresented: $isShown, arrowEdge: .top) {
            AutoRunPanel()
                .environment(environment)
        }
    }
}

/// Khối Tự chạy: trạng thái hẹn giờ, nút Tạm dừng (`⌘.`), công tắc tổng, gợi ý `⌥`.
struct AutoRunPanel: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let auto = environment.show?.state.autoAdvance
        let runs = environment.runsSlideActions
        VStack(alignment: .leading, spacing: 10) {
            Text("Tự chạy")
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
            if runs {
                TimelineView(DiagnosticSwitches.periodic(by: 0.5)) { context in
                    statusView(auto, now: context.date)
                }
                Button {
                    environment.toggleAutoAdvancePause()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: auto?.dueAt == nil && auto != nil ? "play.fill" : "pause.fill")
                        Text(verbatim: auto?.dueAt == nil && auto != nil ? "Chạy tiếp tự chạy" : "Tạm dừng tự chạy")
                        Spacer(minLength: 8)
                        KeyCap(keys: "⌘.", bare: true)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(ControlButtonStyle())
                .disabled(auto == nil)
            }
            Toggle(isOn: Binding(get: { runs }, set: { environment.setRunSlideActions($0) })) {
                Text("Chạy hành động theo trang")
                    .font(Typography.body)
                    .foregroundStyle(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            Text(verbatim: runs ? Self.onHint : Self.offHint)
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 300)
        .background(Palette.bgOverlay)
    }

    static let onHint = String(
        localized: "Giữ ⌥ khi bấm thẻ để chiếu trần. Bấm tay sang trang hoặc F1 là huỷ tự sang trang.")
    static let offHint = String(localized: "Đang tắt: bấm trang chỉ lên chữ. Dấu trên thẻ mờ đi.")

    @ViewBuilder
    private func statusView(_ auto: AutoAdvanceState?, now: Date) -> some View {
        if let status = AutoRunText.status(auto, now: now) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "repeat")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: status.title)
                        .font(Typography.bodyStrong)
                        .monospacedDigit()
                        .foregroundStyle(Palette.text)
                    Text(verbatim: status.detail)
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                }
            }
        } else {
            Text("Không tự sang trang")
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
        }
    }
}

/// Mục trình đơn `⌘.` "Tạm dừng tự chạy" (khuyến nghị Phuoc duyệt 2026-12-15).
struct AutoRunCommands: Commands {
    let environment: AppEnvironment

    private var pauseTitle: String {
        environment.hasAutoAdvance && environment.isAutoAdvancePaused
            ? String(localized: "Chạy tiếp tự chạy") : String(localized: "Tạm dừng tự chạy")
    }

    var body: some Commands {
        CommandGroup(after: .importExport) {
            Button {
                environment.toggleAutoAdvancePause()
            } label: {
                Text(verbatim: pauseTitle)
            }
            .keyboardShortcut(".", modifiers: .command)
            .disabled(!environment.hasAutoAdvance)
            Button {
                environment.setRunSlideActions(!environment.runsSlideActions)
            } label: {
                Text(
                    verbatim: environment.runsSlideActions
                        ? String(localized: "Tắt hành động theo trang") : String(localized: "Bật hành động theo trang"))
            }
            .disabled(environment.show == nil)
            // Thao tác nhanh (TD.4 PR 2b) đi kèm ở đây: khối `.commands` của ứng dụng đã đủ mười mục.
            Button {
                environment.openMacroManager()
            } label: {
                Text("Thao tác nhanh…")
            }
            // ⌃⌥⌘M: ⌥⌘M đã là hiện, ẩn khung Media (LiveKeyMap), hai việc không chung một phím (G2, 22/12).
            .keyboardShortcut("m", modifiers: [.command, .option, .control])
            .disabled(environment.library == nil)
            // TD.10 (Phuoc chọn 2A 2027-01-01): lưu những gì đang chiếu thành Thao tác nhanh mới và ghim.
            Button {
                environment.openMacroCapture()
            } label: {
                Text("Lưu đang chiếu thành Thao tác nhanh…")
            }
            .keyboardShortcut("s", modifiers: [.command, .option, .control])
            .disabled(environment.library == nil)
        }
    }
}
