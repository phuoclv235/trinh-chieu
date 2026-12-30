import CoreModel
import SwiftUI

// Nút Kiểm tra trên thanh công cụ (Phuoc 2026-12-30, chọn A, mẫu `design/status-check-button.html`): biểu tượng trạng
// thái ngay trước chữ "Kiểm tra", tự kiểm lúc mở app, gom dải cảnh báo dưới thanh công cụ và dải "Live đang tắt" vào bảng
// Tình trạng của nút. Sự cố nặng khi đang chiếu: nút đỏ đặc và một thẻ báo nổi dưới nút, không đẩy giao diện xuống.

/// Mức của nút Kiểm tra.
enum StatusLevel: Equatable {
    /// Chưa kiểm (chưa mở chương trình) và không có cảnh báo.
    case idle
    case running
    case ok
    /// Có điểm nên sửa hay cảnh báo nhẹ.
    case warn
    /// Có điểm sẽ hỏng trên màn, hay sự cố nặng đang xảy ra.
    case critical
}

extension AppWarning {
    /// Sự cố nặng khi đang chiếu: nút đỏ đặc và thẻ báo nổi. Mất màn, mất tiếng, mất hình Zoom, mất ổ thư viện.
    var isCritical: Bool {
        switch id {
        case .outputMissing, .outputBlocked, .outputFailed, .audioDeviceMissing, .zoomLost, .zoomAudioSend,
            .libraryDrive, .broadcastHidden:
            return true
        default:
            return false
        }
    }
}

/// Biểu tượng mức: vòng xoay, tích xanh, chấm than vàng, chấm than đỏ (trắng khi nằm trên nền đỏ của nút).
struct StatusSymbol: View {
    let level: StatusLevel
    /// Nằm trên nền đỏ đặc của nút: chấm than vẽ trắng cho rõ.
    var onFill = false

    var body: some View {
        Group {
            switch level {
            case .running:
                ProgressView().controlSize(.mini)
            case .idle:
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(Palette.text3)
            case .ok:
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Palette.lateInk, Palette.ok)
            case .warn:
                Image(systemName: "exclamationmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Palette.lateInk, Palette.late)
            case .critical:
                Image(systemName: "exclamationmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(
                        onFill ? Palette.dangerFill : Palette.onDanger, onFill ? Palette.onDanger : Palette.danger)
            }
        }
        .font(.system(size: 14, weight: .semibold))
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }
}

extension AppEnvironment {
    /// Cảnh báo đang xảy ra mà nút và cửa sổ Kiểm tra cùng hiện.
    var statusWarnings: [AppWarning] {
        warnings.warnings(library: library, outputs: outputs, zoomLostWhileLive: isZoomPictureLost)
    }

    /// Dòng "Live đang tắt": mở app mà Live đang tắt, chưa bấm Ẩn, chưa bật Live.
    var statusShowsLiveOff: Bool {
        preflight.wasLiveOffAtLaunch == true && !preflight.liveOffDismissed && !isMainOutputLive
    }
}

/// Nút Kiểm tra trên thanh công cụ, ngay trước nút LIVE. Bấm là mở cửa sổ Kiểm tra (chưa có kết quả thì kiểm luôn);
/// `⌥⌘P` vẫn kiểm lại. Cửa sổ riêng thay tấm bật lên của PR 636 (Phuoc 2026-12-30 "bấm vào mở ra cửa sổ"): kéo đi được,
/// không tự tắt khi bấm chỗ khác.
struct StatusCheckButton: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.toolbarIsCompact) private var isCompact
    /// Thẻ báo đã bấm Ẩn; sự cố hết rồi có lại thì thẻ hiện lại.
    @State private var hiddenToasts: Set<AppWarning.Source> = []
    /// Đã tự kiểm đầy đủ một lần trong lần mở app này.
    @State private var autoRan = false

    var body: some View {
        let preflight = environment.preflight
        let warnings = currentWarnings
        let liveOff = showsLiveOff
        let level = level(warnings: warnings, liveOff: liveOff)
        let count = warnings.count + (liveOff ? 1 : 0) + findingCount
        let toastWarning = warnings.first { $0.isCritical && !hiddenToasts.contains($0.id) }
        Button {
            open()
        } label: {
            label(level: level, count: count)
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: help(level: level, count: count)))
        .accessibilityLabel(Text(verbatim: help(level: level, count: count)))
        .fixedSize()
        .onChange(of: preflight.isPanelShown) { _, shown in
            if shown {
                openWindow(id: StatusWindow.windowID)
            } else {
                dismissWindow(id: StatusWindow.windowID)
            }
        }
        // Thẻ canh mép phải theo nút: nút nay ở cụm phải của thanh công cụ, canh trái thì thẻ 420 tràn khỏi cửa sổ.
        .overlay(alignment: .topTrailing) {
            if let toastWarning, !preflight.isPanelShown {
                WarningToast(
                    warning: toastWarning, total: count, perform: perform,
                    showAll: { preflight.isPanelShown = true },
                    hide: { hiddenToasts.insert(toastWarning.id) }
                )
                .offset(y: Metrics.controlHeight + 8)
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
        .onAppear {
            if environment.preflight.wasLiveOffAtLaunch == nil {
                environment.preflight.wasLiveOffAtLaunch = !environment.isMainOutputLive
            }
        }
        .onChange(of: warnings.map(\.id)) { _, ids in
            // Sự cố đã hết thì quên lần bấm Ẩn: có lại là thẻ hiện lại.
            hiddenToasts.formIntersection(ids)
        }
        // Tự kiểm khi mở app (Phuoc 2026-12-30): đợi 3 giây cho màn, thiết bị âm thanh nhận xong rồi kiểm đầy đủ chương
        // trình mở đầu tiên. Đang chiếu thì không giải mã thử media (luật cũ của `runFull`). Đổi chương trình sau đó thì
        // phần tự kiểm Nội dung (`autoCheck`) lo.
        .task(id: environment.activePlan?.id) {
            guard !autoRan, environment.activePlan != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, !autoRan, environment.activePlan != nil else { return }
            autoRan = true
            environment.preflight.runFull(environment, showsPanel: false)
        }
    }

    private var currentWarnings: [AppWarning] { environment.statusWarnings }

    private var showsLiveOff: Bool { environment.statusShowsLiveOff }

    /// Số điểm cần xem của lần kiểm mới nhất (bỏ điểm chỉ để biết).
    private var findingCount: Int {
        let report = environment.preflight.latestReport(for: environment.activePlan?.id)
        return report?.findings.filter { $0.severity != .info }.count ?? 0
    }

    private func level(warnings: [AppWarning], liveOff: Bool) -> StatusLevel {
        let worst = environment.preflight.lampState(for: environment.activePlan?.id)
        if warnings.contains(where: \.isCritical) || worst.worst == .blocking { return .critical }
        if environment.preflight.isRunning { return .running }
        if !warnings.isEmpty || liveOff || worst.worst == .shouldFix { return .warn }
        return worst.checked ? .ok : .idle
    }

    @ViewBuilder private func label(level: StatusLevel, count: Int) -> some View {
        let filled = level == .critical
        HStack(spacing: 6) {
            StatusSymbol(level: level, onFill: filled)
            // Cửa sổ hẹp: chỉ còn biểu tượng và số; chữ "Kiểm tra" ở lời nhắc khi rê chuột.
            if !isCompact {
                Text("Kiểm tra").font(Typography.controlStrong)
                Text(verbatim: "⌥⌘P")
                    .font(Typography.numberSmall)
                    .foregroundStyle(filled ? Palette.onDanger.opacity(0.7) : Palette.text3)
            }
            if count > 0, level != .ok {
                Text(verbatim: "\(count)")
                    .font(Typography.numberSmall.weight(.semibold))
                    .foregroundStyle(filled ? Palette.onDanger : Palette.late)
                    .padding(.horizontal, 5)
                    .frame(minHeight: 16)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(filled ? Color.black.opacity(0.25) : Palette.late.opacity(0.13)))
            }
        }
        .foregroundStyle(filled ? Palette.onDanger : Palette.text)
        .padding(.horizontal, isCompact ? 7 : 10)
        .frame(height: Metrics.controlHeight)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(filled ? Palette.dangerFill : Palette.bgRaised))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(
                    filled ? Palette.dangerFill : (level == .warn ? Palette.late.opacity(0.55) : Palette.lineStrong),
                    lineWidth: 1)
        )
        .contentShape(Rectangle())
    }

    private func help(level: StatusLevel, count: Int) -> String {
        switch level {
        case .idle: return String(localized: "Kiểm tra trước buổi nhóm (⌥⌘P)")
        case .running: return String(localized: "Đang kiểm tra…")
        case .ok: return String(localized: "Kiểm tra: sẵn sàng")
        case .warn: return UIText.s("Kiểm tra: %@ điểm cần xem", "\(count)")
        case .critical: return UIText.s("Kiểm tra: có sự cố, %@ điểm cần xem", "\(count)")
        }
    }

    private func open() {
        let preflight = environment.preflight
        if preflight.latestReport(for: environment.activePlan?.id) == nil, !preflight.isRunning,
            environment.activePlan != nil
        {
            preflight.runFull(environment)
        } else {
            preflight.isPanelShown.toggle()
        }
    }

    private func perform(_ remedy: AppWarning.Remedy) {
        performRemedy(remedy, environment: environment, openSettings: openSettings, openWindow: openWindow)
    }

    private func dismiss(_ warning: AppWarning) {
        environment.warnings.dismiss(warning, library: environment.library)
    }
}

/// Cửa sổ Kiểm tra (Phuoc 2026-12-30 "bấm vào mở ra cửa sổ", mẫu tổng dòng 30): cửa sổ nhỏ nổi trên cùng như Đồng hồ,
/// kéo đi được, không tự tắt khi bấm chỗ khác. Đóng cửa sổ là `isPanelShown` về sai để nút mở lại được.
struct StatusWindow: View {
    static let windowID = "status-check"
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        StatusPanel(
            warnings: environment.statusWarnings, showsLiveOff: environment.statusShowsLiveOff,
            perform: {
                performRemedy($0, environment: environment, openSettings: openSettings, openWindow: openWindow)
            },
            dismiss: { environment.warnings.dismiss($0, library: environment.library) },
            dismissLiveOff: { environment.preflight.liveOffDismissed = true }
        )
        .onAppear { environment.preflight.isPanelShown = true }
        .onDisappear { environment.preflight.isPanelShown = false }
    }
}

/// Bảng Tình trạng: "Đang xảy ra" (cảnh báo trực tiếp, Live đang tắt) ở trên, kết quả Kiểm tra trước buổi nhóm ở dưới.
private struct StatusPanel: View {
    let warnings: [AppWarning]
    let showsLiveOff: Bool
    let perform: (AppWarning.Remedy) -> Void
    let dismiss: (AppWarning) -> Void
    let dismissLiveOff: () -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let width: CGFloat = environment.nodes.farRoomReport.isEmpty ? 420 : 760
        VStack(alignment: .leading, spacing: 0) {
            if !warnings.isEmpty || showsLiveOff {
                HStack(spacing: 6) {
                    Text("Đang xảy ra")
                        .font(.system(size: 10.5, weight: .bold))
                        .textCase(.uppercase)
                        .tracking(0.6)
                        .foregroundStyle(Palette.text3)
                    Text(verbatim: "\(warnings.count + (showsLiveOff ? 1 : 0))")
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text3)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 4)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        WarningRows(warnings: warnings, perform: perform, dismiss: dismiss)
                        if showsLiveOff {
                            liveOffRow
                        }
                    }
                }
                .frame(maxHeight: 260)
                .fixedSize(horizontal: false, vertical: true)
            }
            if environment.activePlan != nil {
                PreflightPanel()
            } else {
                Text("Mở một chương trình để kiểm tra trước buổi nhóm.")
                    .font(Typography.control)
                    .foregroundStyle(Palette.text3)
                    .padding(14)
            }
        }
        .frame(width: width)
        .background(Palette.bgOverlay)
    }

    /// Dải "Live đang tắt" cũ (T1.25), nay là một dòng của bảng.
    private var liveOffRow: some View {
        HStack(alignment: .top, spacing: 10) {
            StatusSymbol(level: .warn)
                .padding(.top, 1)
            Text("Màn LED chưa gắn: hình chỉ hiện ở khung xem trước, chưa ra LED.")
                .font(Typography.control)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                environment.setMainOutputLive(true)
            } label: {
                Text("Gắn màn LED")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            IconButton(systemImage: "xmark", label: "Hide warning", small: true) {
                dismissLiveOff()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// Thẻ báo sự cố nặng nổi dưới nút Kiểm tra: ở lại tới khi bấm Ẩn hay sự cố hết; có nút sửa và nút mở cả bảng.
private struct WarningToast: View {
    let warning: AppWarning
    let total: Int
    let perform: (AppWarning.Remedy) -> Void
    let showAll: () -> Void
    let hide: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            StatusSymbol(level: .critical)
                .padding(.top, 1)
            Text(verbatim: warning.message)
                .font(Typography.controlStrong)
                .foregroundStyle(Palette.text)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 6) {
                if let remedy = warning.remedy {
                    Button {
                        perform(remedy)
                    } label: {
                        Text(remedyTitle(remedy))
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
                HStack(spacing: 6) {
                    if total > 1 {
                        Button {
                            showAll()
                        } label: {
                            Text(verbatim: UIText.s("Xem cả %@", "\(total)"))
                        }
                        .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                    }
                    Button {
                        hide()
                    } label: {
                        Text("Ẩn")
                    }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                }
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .frame(width: 420)
        .background(RoundedRectangle(cornerRadius: 9).fill(Palette.bgOverlay))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.danger.opacity(0.6), lineWidth: 1))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 9, bottomLeadingRadius: 9)
                .fill(Palette.danger)
                .frame(width: 3)
        }
        .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Warnings"))
    }
}
