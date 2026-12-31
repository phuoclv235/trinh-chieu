import CoreModel
import SwiftUI

// Nút Kiểm tra trên thanh công cụ (Phuoc 2026-12-30, chọn A, mẫu `design/status-check-button.html`): biểu tượng trạng
// thái ngay trước chữ "Kiểm tra", tự kiểm lúc mở app, gom dải cảnh báo dưới thanh công cụ và dải "Live đang tắt" vào bảng
// Tình trạng của nút. Sự cố nặng khi đang chiếu: nút đỏ đặc kèm số, không có thẻ nổi.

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
    /// Sự cố nặng khi đang chiếu: nút đỏ đặc kèm số. Mất màn, mất tiếng, mất hình Zoom, mất ổ thư viện.
    var isCritical: Bool {
        switch id {
        case .outputMissing, .outputBlocked, .outputFailed, .audioDeviceMissing, .zoomLost, .zoomAudioSend,
            .libraryDrive, .broadcastHidden:
            return true
        default:
            return false
        }
    }

    /// Tên ngắn in đậm ở dòng đầu của cửa sổ Kiểm tra; sự cố khác dùng nguyên lời báo.
    var shortTitle: String? {
        switch id {
        case .outputMissing: return String(localized: "Mất màn đầu ra")
        case .outputBlocked: return String(localized: "Màn đầu ra bị chặn")
        case .outputFailed: return String(localized: "Màn đầu ra lỗi")
        case .audioDeviceMissing: return String(localized: "Mất thiết bị âm thanh")
        case .zoomLost: return String(localized: "Zoom mất hình")
        case .zoomAudioSend: return String(localized: "Zoom không nhận tiếng")
        case .libraryDrive: return String(localized: "Mất ổ thư viện")
        case .broadcastHidden: return String(localized: "Cửa sổ phát bị ẩn")
        default: return nil
        }
    }

    /// Loại kết quả Kiểm tra nói cùng việc với cảnh báo này: cửa sổ Kiểm tra bỏ dòng kết quả đó, giữ dòng cảnh báo vì
    /// có nút sửa ngay (Mac Studio 30/12: mỗi sự cố hiện hai lần, ở "Đang xảy ra" và ở "Chặn").
    var duplicatedFindingKinds: Set<PreflightFinding.Kind> {
        switch id {
        case .outputMissing: return [.outputUnattached]
        case .outputBlocked, .outputFailed: return [.outputUnavailable]
        case .audioDeviceMissing: return [.audioDeviceMissing]
        default: return []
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

    /// Loại kết quả Kiểm tra đang trùng với một cảnh báo trực tiếp (không hiện, không đếm).
    var statusHiddenFindingKinds: Set<PreflightFinding.Kind> {
        statusWarnings.reduce(into: []) { $0.formUnion($1.duplicatedFindingKinds) }
    }

    /// Dòng "Live đang tắt": mở app mà Live đang tắt, chưa bấm Ẩn, chưa bật Live.
    var statusShowsLiveOff: Bool {
        preflight.wasLiveOffAtLaunch == true && !preflight.liveOffDismissed && !isMainOutputLive
    }
}

/// Nút Kiểm tra trên thanh công cụ, ngay trước nút LIVE. Bấm là mở bảng nổi Kiểm tra ngay dưới nút (chưa có kết quả
/// thì kiểm luôn); `⌥⌘P` vẫn kiểm lại. Bảng nổi thay cửa sổ riêng (Phuoc 2026-12-30 "bảng nổi để hiện đúng chỗ ngay
/// dưới nút", chọn A "Giữ mở khi làm việc"): không tự tắt khi bấm vào cửa sổ chính, cú bấm đó vẫn đi vào app.
struct StatusCheckButton: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.toolbarIsCompact) private var isCompact
    /// Đã tự kiểm đầy đủ một lần trong lần mở app này.
    @State private var autoRan = false

    var body: some View {
        let preflight = environment.preflight
        let warnings = currentWarnings
        let liveOff = showsLiveOff
        let level = level(warnings: warnings, liveOff: liveOff)
        let count = warnings.count + (liveOff ? 1 : 0) + findingCount
        Button {
            open()
        } label: {
            label(level: level, count: count)
        }
        .buttonStyle(.hoverPlain)
        .help(Text(verbatim: help(level: level, count: count)))
        .accessibilityLabel(Text(verbatim: help(level: level, count: count)))
        .fixedSize()
        .background(
            FloatingPanelAnchor(isPresented: Bindable(preflight).isPanelShown, detachable: false, takesKeyOnClick: true)
            {
                popoverContent
            }
        )
        .onAppear {
            if environment.preflight.wasLiveOffAtLaunch == nil {
                environment.preflight.wasLiveOffAtLaunch = !environment.isMainOutputLive
            }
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

    /// Nội dung bảng nổi; dựng trong NSHostingController riêng nên gắn lại `AppEnvironment`.
    private var popoverContent: some View {
        let environment = environment
        let openSettings = openSettings
        let openWindow = openWindow
        return StatusPanel(
            warnings: environment.statusWarnings, showsLiveOff: environment.statusShowsLiveOff,
            perform: {
                performRemedy($0, environment: environment, openSettings: openSettings, openWindow: openWindow)
            },
            dismiss: { environment.warnings.dismiss($0, library: environment.library) },
            dismissLiveOff: { environment.preflight.liveOffDismissed = true },
            close: { environment.preflight.isPanelShown = false }
        )
        .environment(environment)
    }

    private var showsLiveOff: Bool { environment.statusShowsLiveOff }

    /// Số điểm cần xem của lần kiểm mới nhất (bỏ điểm chỉ để biết).
    private var findingCount: Int {
        let report = environment.preflight.latestReport(for: environment.activePlan?.id)
        let hidden = environment.statusHiddenFindingKinds
        return report?.findings.filter { $0.severity != .info && !hidden.contains($0.kind) }.count ?? 0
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
}

/// Bảng Tình trạng: "Đang xảy ra" (cảnh báo trực tiếp, Live đang tắt) ở trên, kết quả Kiểm tra trước buổi nhóm ở dưới.
private struct StatusPanel: View {
    let warnings: [AppWarning]
    let showsLiveOff: Bool
    let perform: (AppWarning.Remedy) -> Void
    let dismiss: (AppWarning) -> Void
    let dismissLiveOff: () -> Void
    let close: () -> Void
    @Environment(AppEnvironment.self) private var environment

    /// Bảng cao theo nội dung tới mức này rồi mới cuộn: vừa màn 1080 trừ thanh menu và thanh công cụ, nên trường hợp
    /// thường gặp (vài sự cố, vài điểm nên sửa) thấy đủ không cần cuộn (Mac Studio 30/12: cửa sổ ~420 điểm phải cuộn).
    static let maxHeight: CGFloat = 640

    var body: some View {
        let width: CGFloat = environment.nodes.farRoomReport.isEmpty ? 420 : 760
        // Một danh sách (mẫu `design/status-window-merge.html`): đầu bảng (giờ kiểm, Kiểm lại), rồi "Cần xử lý ngay" là
        // sự cố đang xảy ra, rồi kết quả Kiểm tra đã bỏ dòng trùng với sự cố. Cả bảng cuộn chung một chỗ.
        ScrollView {
            if environment.activePlan != nil {
                PreflightPanel(
                    hiddenKinds: environment.statusHiddenFindingKinds, title: .short, scrolls: false,
                    prelude: AnyView(liveSection), onClose: close)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Text("Kiểm tra")
                            .font(Typography.bodyStrong)
                            .foregroundStyle(Palette.text)
                        Spacer(minLength: 8)
                        IconButton(systemImage: "xmark", label: "Đóng", small: true, action: close)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    Hairline()
                    liveSection
                    Text("Mở một chương trình để kiểm tra trước buổi nhóm.")
                        .font(Typography.control)
                        .foregroundStyle(Palette.text3)
                        .padding(14)
                }
            }
        }
        .frame(maxHeight: Self.maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: width)
        .background(Palette.bgOverlay)
        // Esc đóng bảng khi bảng đang nhận phím (vừa bấm vào bảng).
        .background {
            Button("Đóng", action: close)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    /// Sự cố đang xảy ra và dòng "Live đang tắt": nhóm đầu của danh sách.
    @ViewBuilder private var liveSection: some View {
        if !warnings.isEmpty || showsLiveOff {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Lamp(style: .steady(warnings.contains(where: \.isCritical) ? Palette.danger : Palette.late))
                    Text("Cần xử lý ngay")
                        .font(.system(size: 10.5, weight: .bold))
                        .textCase(.uppercase)
                        .tracking(0.6)
                    Text(verbatim: "\(warnings.count + (showsLiveOff ? 1 : 0))")
                        .font(Typography.numberSmall)
                    Text("đang xảy ra")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(warnings.contains(where: \.isCritical) ? Palette.danger : Palette.text3)
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 4)
                WarningRows(warnings: warnings, perform: perform, dismiss: dismiss)
                if showsLiveOff {
                    liveOffRow
                }
            }
        }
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
