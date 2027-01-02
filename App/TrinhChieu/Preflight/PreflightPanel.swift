import AppKit
import CoreModel
import NodeSync
import RenderEngine
import SwiftUI

/// Tấm kết quả: đang kiểm, sẵn sàng, hoặc các điểm cần xem gộp theo loại, nặng nhất lên đầu.
struct PreflightPanel: View {
    /// Loại điểm không hiện vì đã có cảnh báo trực tiếp nói cùng việc (`AppEnvironment.statusHiddenFindingKinds`).
    var hiddenKinds: Set<PreflightFinding.Kind> = []
    /// Tên ở đầu bảng: đủ "Kiểm tra trước buổi nhóm", hay gọn "Kiểm tra" cho bảng nổi hẹp dưới nút Kiểm tra.
    enum Title { case full, short }
    var title: Title = .full
    /// Danh sách tự cuộn; tắt khi cả cửa sổ Kiểm tra cuộn chung một chỗ.
    var scrolls = true
    /// Phần chen giữa đầu bảng và kết quả: nhóm "Cần xử lý ngay" của cửa sổ Kiểm tra.
    var prelude: AnyView?
    /// Có thì đầu bảng thêm nút × đóng bảng (bảng nổi Kiểm tra).
    var onClose: (() -> Void)?
    @Environment(AppEnvironment.self) private var environment

    /// Có phòng phụ để xem (TM.18): tấm rộng ra và có mục riêng.
    private var hasFarRooms: Bool { !environment.nodes.farRoomReport.isEmpty }

    var body: some View {
        let preflight = environment.preflight
        VStack(alignment: .leading, spacing: 0) {
            header(preflight)
            Hairline()
            if let prelude {
                prelude
            }
            switch preflight.phase {
            case .running(let done, let total, let file):
                running(done: done, total: total, file: file)
            case .idle, .finished:
                if let report = preflight.report {
                    let general = generalPart(of: report)
                    // Chỉ còn điểm trùng với sự cố đang xảy ra: không báo "Sẵn sàng", nhóm "Cần xử lý ngay" đã nói.
                    if report.findings.isEmpty {
                        ready(report)
                    } else if !general.findings.isEmpty {
                        findings(general)
                    }
                }
                if preflight.report != nil, let line = environment.nodes.standby.preflightReady {
                    Hairline()
                    checked(line)
                }
                if preflight.machineDeferred {
                    Hairline()
                    footnote(
                        String(localized: "Đang chiếu nên chưa giải mã thử media; bấm Kiểm lại khi màn trống."),
                        icon: "exclamationmark.triangle")
                }
                if hasFarRooms {
                    Hairline()
                    PreflightFarRoomSection()
                }
            }
        }
        .frame(width: hasFarRooms ? 760 : 420)
        .background(Palette.bgOverlay)
        .onAppear {
            environment.nodes.farRoomReportWanted = true
            environment.nodes.refreshFarRoomReport(environment, noting: false)
        }
        .onDisappear { environment.nodes.farRoomReportWanted = false }
    }

    /// Các điểm không phải của phòng phụ; phòng phụ có mục riêng bên dưới nên không nhắc hai lần.
    private func generalPart(of report: PreflightReport) -> PreflightReport {
        guard hasFarRooms || !hiddenKinds.isEmpty else { return report }
        return PreflightReport(
            findings: report.findings.filter {
                !(hasFarRooms && $0.kind == .farRoom) && !hiddenKinds.contains($0.kind)
            },
            checkedAt: report.checkedAt, itemCount: report.itemCount)
    }

    private func header(_ preflight: PreflightController) -> some View {
        HStack(spacing: 8) {
            switch title {
            case .full:
                Text("Kiểm tra trước buổi nhóm")
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
            case .short:
                Text("Kiểm tra")
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
            }
            Spacer(minLength: 8)
            Text(verbatim: meta(preflight))
                .font(Typography.numberSmall)
                .foregroundStyle(Palette.text3)
            if case .finished = preflight.phase {
                IconButton(systemImage: "arrow.clockwise", label: "Kiểm lại", small: true) {
                    preflight.runFull(environment)
                }
            }
            if let onClose {
                IconButton(systemImage: "xmark", label: "Đóng", small: true, action: onClose)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
    }

    private func meta(_ preflight: PreflightController) -> String {
        switch preflight.phase {
        case .running(let done, let total, _):
            return total > 0 ? UIText.s("%@/%@ tệp", "\(min(done, total))", "\(total)") : String(localized: "đang kiểm")
        case .idle, .finished:
            guard let report = preflight.report else { return "" }
            // Có giây: bấm ↻ trong cùng một phút vẫn thấy giờ kiểm đổi (Mac Studio thử PR 687).
            let time = report.checkedAt.formatted(.dateTime.hour().minute().second())
            return UIText.s("kiểm lúc %@ · %@ giây", "\(time)", "\(max(1, Int(preflight.elapsed.rounded())))")
        }
    }

    private func running(done: Int, total: Int, file: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { proxy in
                Rectangle()
                    .fill(Palette.text2)
                    .frame(width: total > 0 ? proxy.size.width * CGFloat(min(done, total)) / CGFloat(total) : 0)
            }
            .frame(height: 2)
            .background(Palette.line)
            HStack(spacing: 8) {
                Text(
                    verbatim: file.isEmpty
                        ? String(localized: "Đang kiểm nội dung và máy…") : UIText.s("Đang giải mã thử “%@”", "\(file)")
                )
                .font(Typography.control)
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
                .truncationMode(.middle)
                Spacer(minLength: 8)
                Button {
                    environment.preflight.stop()
                } label: {
                    Text("Dừng")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
        }
    }

    private func ready(_ report: PreflightReport) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(Palette.ok)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Sẵn sàng cho buổi nhóm")
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
                Text(
                    verbatim: UIText.s(
                        "%@ mục, đầu ra, âm thanh, phiên dịch: không có gì cần xem.", "\(report.itemCount)")
                )
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
            }
        }
        .padding(14)
    }

    @ViewBuilder private func findings(_ report: PreflightReport) -> some View {
        if scrolls {
            ScrollView { findingList(report) }
                .frame(maxHeight: hasFarRooms ? 280 : 460)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            findingList(report)
        }
    }

    private func findingList(_ report: PreflightReport) -> some View {
        let groups = report.grouped()
        let order: [PreflightFinding.Severity] = [.blocking, .shouldFix, .info]
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(order, id: \.self) { severity in
                let members = groups.filter { $0.severity == severity }
                if !members.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        severityLabel(severity)
                        ForEach(members, id: \.kind) { group in
                            PreflightGroupRow(group: group)
                        }
                    }
                }
            }
        }
        .padding(14)
    }

    private func severityLabel(_ severity: PreflightFinding.Severity) -> some View {
        HStack(spacing: 6) {
            switch severity {
            case .blocking: Lamp(style: .steady(Palette.danger))
            case .shouldFix: Lamp(style: .steady(Palette.late))
            case .info: Lamp(style: .off)
            }
            Text(verbatim: PreflightText.severityLabel(severity))
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(severity == .blocking ? Palette.danger : Palette.text3)
        }
        .padding(.bottom, 2)
    }

    /// Nhóm "đã kiểm": chỉ có dòng máy dự phòng (TM.11, mẫu `standby-preflight`).
    private func checked(_ line: StandbyText.Line) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Lamp(style: .steady(Palette.ok))
                Text(verbatim: StandbyText.preflightChecked)
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(Palette.text3)
            }
            HStack(spacing: 10) {
                Image(systemName: "display.2").font(.system(size: 12)).foregroundStyle(Palette.text2)
                    .frame(width: 16).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: line.title).font(Typography.controlStrong).foregroundStyle(Palette.text)
                    Text(verbatim: line.detail).font(Typography.small).foregroundStyle(Palette.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.ok).accessibilityHidden(true)
            }
            .padding(.vertical, 6)
        }
        .padding(14)
    }

    private func footnote(_ text: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(Palette.text3)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

/// Một dòng gộp theo loại; có nhiều điểm hoặc điểm gắn với mục thì mở ra được, mỗi dòng con một việc để bấm.
private struct PreflightGroupRow: View {
    let group: PreflightGroup
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue
    @State private var isOpen = false

    private var expandable: Bool {
        group.findings.contains { $0.planItemID != nil } && group.findings.count > 1
    }

    var body: some View {
        let lines = rowLines
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: PreflightText.icon(group.kind))
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.text2)
                    .frame(width: 16)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: lines.title)
                        .font(Typography.controlStrong)
                        .foregroundStyle(Palette.text)
                    Text(verbatim: lines.detail)
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .onTapGesture {
                if expandable { isOpen.toggle() }
            }
            if expandable, isOpen {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(group.findings) { finding in
                        HStack(spacing: 8) {
                            Text(verbatim: PreflightText.subLine(finding, itemNumber: itemNumber(finding)))
                                .font(Typography.caption)
                                .foregroundStyle(Palette.text2)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            actionButton(for: finding)
                        }
                    }
                }
                .padding(.leading, 26)
                .padding(.bottom, 6)
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Câu của dòng; dòng sao lưu hiện lỗi của lần bấm Sao lưu ngay (đang có nội dung trên màn, ổ chưa cắm).
    private var rowLines: (title: String, detail: String) {
        let lines = PreflightText.lines(for: group)
        if group.kind == .backupMissing, let problem = environment.backup.problem {
            return (lines.title, problem)
        }
        return lines
    }

    @ViewBuilder private var trailing: some View {
        if expandable {
            Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.text3)
                .accessibilityLabel(Text(verbatim: isOpen ? String(localized: "Thu gọn") : String(localized: "Mở ra")))
        } else if let action = PreflightText.groupAction(group.kind) {
            Button {
                perform(action, finding: group.findings.first)
            } label: {
                Text(
                    verbatim: action == .backupNow && environment.backup.isRunning
                        ? String(localized: "Đang sao lưu…") : PreflightText.actionTitle(action))
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(action == .backupNow && environment.backup.isRunning)
        } else if let finding = group.findings.first {
            actionButton(for: finding)
        }
    }

    @ViewBuilder private func actionButton(for finding: PreflightFinding) -> some View {
        if finding.planItemID != nil {
            Button {
                perform(.goToItem, finding: finding)
            } label: {
                Text(verbatim: PreflightText.actionTitle(.goToItem))
            }
            .buttonStyle(ControlButtonStyle(small: true))
        } else if finding.subject.hasPrefix("/") {
            Button {
                perform(.revealInFinder, finding: finding)
            } label: {
                Text(verbatim: PreflightText.actionTitle(.revealInFinder))
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
        }
    }

    private func itemNumber(_ finding: PreflightFinding) -> Int? {
        guard let id = finding.planItemID, let plan = environment.activePlan,
            let index = plan.items.firstIndex(where: { $0.id == id })
        else { return nil }
        return index + 1
    }

    private func perform(_ action: PreflightText.Action, finding: PreflightFinding?) {
        switch action {
        case .goToItem:
            guard let id = finding?.planItemID, let item = environment.activePlan?.items.first(where: { $0.id == id })
            else { return }
            environment.preflight.isPanelShown = false
            environment.selectPlanItem(item)
        case .openOutputSettings:
            environment.preflight.isPanelShown = false
            settingsTab = SettingsTab.outputs.rawValue
            openSettings()
        case .openAudioSettings:
            environment.preflight.isPanelShown = false
            settingsTab = SettingsTab.audio.rawValue
            openSettings()
        case .openNodeSettings:
            environment.preflight.isPanelShown = false
            settingsTab = SettingsTab.nodes.rawValue
            openSettings()
        case .showStandbyUpdate:
            environment.preflight.isPanelShown = false
            environment.nodes.standby.showUpdateHelp()
        case .rehearseStandby:
            environment.preflight.isPanelShown = false
            environment.nodes.standby.requestHandover(environment)
        case .openScreenCapturePrivacy:
            ScreenCaptureAccess.expectGrant()
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        case .revealInFinder:
            guard let path = finding?.subject, path.hasPrefix("/") else { return }
            FilePicker.revealInFinder(URL(fileURLWithPath: path))
        case .backupNow:
            environment.backup.backupNow()
        case .openLook:
            let subject = PreflightText.MissingInputSubject(finding?.subject ?? "")
            if let lookID = subject.lookID {
                UserDefaults.standard.set(lookID.uuidString, forKey: OutputLookEditorWindow.selectionKey)
            }
            if let target = subject.target {
                UserDefaults.standard.set(target.rawValue, forKey: OutputLookEditorWindow.targetKey)
            }
            UserDefaults.standard.set(subject.regionID?.uuidString ?? "", forKey: OutputLookEditorWindow.regionKey)
            environment.preflight.isPanelShown = false
            openWindow(id: OutputLookEditorWindow.windowID)
        }
    }
}

/// Mục menu "Tệp > Kiểm tra trước buổi nhóm" (`⌥⌘P`).
struct PreflightCommands: Commands {
    let environment: AppEnvironment

    var body: some Commands {
        CommandGroup(after: .importExport) {
            Button {
                environment.preflight.runFull(environment)
            } label: {
                Text("Kiểm tra trước buổi nhóm")
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(environment.activePlan == nil)
        }
        // Tự chạy (TD.4) đi kèm ở đây: khối `.commands` của ứng dụng đã đủ mười mục.
        AutoRunCommands(environment: environment)
    }
}
