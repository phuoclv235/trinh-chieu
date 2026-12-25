import CoreModel
import SwiftUI

/// Bảng chi tiết của nút Ghi (mẫu `design/recording.html`): đầu bảng theo trạng thái, các dòng sự thật (ghi gì, lưu
/// vào đâu, còn trống, tiếng, tên tệp), cảnh báo vàng hay lỗi đỏ, hàng nút cuối.
struct RecordingPanel: View {
    var close: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue

    var body: some View {
        let recording = environment.recording
        let prospect = recording.prospect()
        let look = RecordButton.look(of: recording)
        VStack(alignment: .leading, spacing: 12) {
            head(look: look, recording: recording, prospect: prospect)
            warnings(look: look, recording: recording)
            facts(look: look, recording: recording, prospect: prospect)
            actions(look: look, recording: recording)
        }
        .padding(14)
        .frame(width: environment.recording.autoRun == nil ? 380 : 400)
        .background(Palette.bgOverlay)
    }

    // MARK: - Đầu bảng

    @ViewBuilder private func head(look: RecordButton.Look, recording: RecordingController, prospect: RecordingProspect)
        -> some View
    {
        let target =
            prospect.settings.target == .program ? String(localized: "Màn LED") : String(localized: "Hình gửi Zoom")
        switch look {
        case .ready:
            headRow(dot: RecordDot(isOn: false), title: String(localized: "Chưa ghi"), big: nil) {
                String(localized: "Bấm Bắt đầu ghi. Đầu ra chính không bị ảnh hưởng.")
            }
        case .recording, .warning:
            let run = recording.autoRun
            headRow(
                dot: RecordDot(isOn: true), title: run == nil ? "Đang ghi" : "Tự ghi",
                big: AnyView(
                    ElapsedText(
                        start: recording.startedAt, font: .system(size: 20, weight: .medium, design: .monospaced)))
            ) {
                let start = recording.startedAt.map(RecordingFormat.clock) ?? ""
                guard let run else { return UIText.s("%@ · bắt đầu %@", "\(target)", "\(start)") }
                // TG.2: bản do hành động mở nói rõ mục nào bắt đầu.
                let item =
                    run.itemTitle.map { UIText.s("Bắt đầu ở mục \u{201C}%@\u{201D} lúc %@", "\($0)", "\(start)") }
                    ?? UIText.s("Bắt đầu lúc %@", "\(start)")
                return "\(item) · \(target.lowercased())"
            }
        case .failed:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.danger)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(verbatim: "Đã dừng ghi lúc \(recording.failedAt.map(RecordingFormat.clock) ?? "")")
                            .font(Typography.bodyStrong)
                        Spacer()
                        Text(verbatim: RecordingFormat.elapsed(recording.failedDuration))
                            .font(.system(size: 20, weight: .medium, design: .monospaced))
                            .foregroundStyle(Palette.text2)
                    }
                    Text("Buổi chiếu không bị ảnh hưởng. Bấm Bắt đầu ghi để ghi tiếp vào tệp mới.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                }
            }
        }
    }

    private func headRow(dot: RecordDot, title: String, big: AnyView?, sub: () -> String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            dot
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(verbatim: title).font(Typography.bodyStrong).foregroundStyle(Palette.text)
                    Spacer()
                    if let big { big }
                }
                Text(verbatim: sub()).font(Typography.caption).foregroundStyle(Palette.text3)
            }
        }
    }

    // MARK: - Cảnh báo

    @ViewBuilder private func warnings(look: RecordButton.Look, recording: RecordingController) -> some View {
        let rows = warningRows(look: look, recording: recording)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rows, id: \.self) { text in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10))
                        Text(verbatim: text).font(Typography.caption).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(look == .failed ? Palette.danger : Palette.late)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill((look == .failed ? Palette.danger : Palette.late).opacity(0.1))
            )
        }
    }

    private func warningRows(look: RecordButton.Look, recording: RecordingController) -> [String] {
        if look == .failed { return [recording.lastError ?? "Bộ ghi đã dừng."] }
        var rows: [String] = []
        if case .lowSpace(let minutes)? = recording.warning {
            rows.append(
                UIText.s(
                    "Ổ sắp đầy: còn khoảng %@ phút. Còn dưới 2 GB thì Hệ thống dừng ghi sạch, tệp vẫn xem được.",
                    "\(minutes)"))
        }
        if recording.isOnFallback {
            rows.append("Đã chuyển sang thư mục dự phòng vì ổ đã chọn bị rút hoặc lỗi. Phần trước vẫn nằm trên ổ đó.")
        }
        if recording.warning == .noAudio {
            rows.append("Không có tiếng: thiết bị tiếng đang vắng. Hình vẫn ghi, phần này im. Cắm lại là tiếng tự về.")
        }
        if recording.frameStats.isDroppingTooMuch {
            rows.append(
                UIText.s(
                    "Bản ghi đang rớt khung (%@). Máy đang bận: đóng bớt ứng dụng nặng. LED và hình gửi Zoom không bị ảnh hưởng.",
                    "\(recording.frameStats.dropText)")
            )
        }
        return rows
    }

    // MARK: - Dòng sự thật

    private func facts(look: RecordButton.Look, recording: RecordingController, prospect: RecordingProspect)
        -> some View
    {
        let target =
            prospect.settings.target == .program ? String(localized: "Màn LED") : String(localized: "Hình gửi Zoom")
        var rows: [(String, String)] = []
        switch look {
        case .ready:
            rows.append(
                (
                    String(localized: "Ghi"),
                    UIText.s("%@ · 1920 × 1080 · %@ k/g", target, "\(prospect.settings.frameRate)")
                ))
            rows.append((String(localized: "Lưu vào"), folderText(prospect)))
            rows.append((String(localized: "Còn trống"), spaceText(prospect)))
            rows.append((String(localized: "Tiếng"), prospect.audioDescription))
            rows.append((String(localized: "Tên tệp"), prospect.fileName))
        case .recording, .warning:
            if let run = recording.autoRun {
                let stop = RecordingFormat.clock(run.stopAt)
                let detail =
                    RecordButton.autoWarning(recording)
                    ? UIText.s("còn %@ phút", "\(max(1, Int((run.stopAt.timeIntervalSinceNow / 60).rounded(.up))))")
                    : UIText.s("trần %@ phút của hành động", "\(run.capMinutes)")
                rows.append((String(localized: "Tự dừng"), "\(stop) · \(detail)"))
                let stopItem = environment.recording.stopItemTitle(run.itemID)
                rows.append(
                    (
                        String(localized: "Dừng ở"),
                        stopItem.map { UIText.s("mục \u{201C}%@\u{201D}", "\($0)") }
                            ?? String(localized: "chưa có hành động Dừng: tới trần")
                    ))
            }
            rows.append((String(localized: "Tệp"), prospect.fileName))
            rows.append((String(localized: "Lưu vào"), folderText(prospect)))
            rows.append((String(localized: "Còn trống"), spaceText(prospect)))
            rows.append((String(localized: "Tiếng"), prospect.audioDescription))
            rows.append((String(localized: "Khung rớt"), recording.frameStats.dropText))
        case .failed:
            for (index, url) in recording.parts.enumerated() {
                rows.append((UIText.s("Phần %@", "\(index + 1)"), url.lastPathComponent))
            }
        }
        return Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
            ForEach(rows.indices, id: \.self) { index in
                GridRow {
                    Text(verbatim: rows[index].0).font(Typography.caption).foregroundStyle(Palette.text3)
                    Text(verbatim: rows[index].1)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(Text(verbatim: rows[index].1))
                }
            }
        }
    }

    private func folderText(_ prospect: RecordingProspect) -> String {
        let path = RecordingFormat.path(prospect.folder)
        return prospect.volume.map { "\(path) · \($0)" } ?? path
    }

    private func spaceText(_ prospect: RecordingProspect) -> String {
        guard let free = prospect.freeBytes else { return String(localized: "Không đọc được") }
        let hours =
            prospect.minutesLeft.map { UIText.s(" · khoảng %@", "\(RecordingFormat.hoursLeft(minutes: $0))") } ?? ""
        return RecordingFormat.bytes(free) + hours
    }

    // MARK: - Nút

    @ViewBuilder private func actions(look: RecordButton.Look, recording: RecordingController) -> some View {
        HStack(spacing: 8) {
            switch look {
            case .ready:
                Button("Cài đặt ghi hình…") { showSettings() }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                Spacer()
                Button {
                    close()
                    recording.startRecording()
                } label: {
                    Label {
                        Text("Bắt đầu ghi")
                    } icon: {
                        Image(systemName: "record.circle")
                    }
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            case .recording, .warning:
                if recording.autoRun != nil {
                    // TG.2 (mẫu "auto"): Finder thành chữ để đủ chỗ cho Ghi thêm.
                    Button("Hiện trong Finder") { recording.revealInFinder() }
                        .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                    Spacer()
                    Button {
                        recording.extendAutoRecording()
                    } label: {
                        Label {
                            Text(verbatim: UIText.s("Ghi thêm %@ phút", "\(RecordingActionGuard.extendMinutes)"))
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    Button("Dừng ghi…") {
                        close()
                        environment.confirmStopRecording()
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                } else {
                    Button {
                        recording.revealInFinder()
                    } label: {
                        Label {
                            Text("Hiện trong Finder")
                        } icon: {
                            Image(systemName: "folder")
                        }
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    Spacer()
                    Button("Dừng ghi…") {
                        close()
                        environment.confirmStopRecording()
                    }
                    .buttonStyle(ControlButtonStyle())
                }
            case .failed:
                Button {
                    recording.revealInFinder()
                } label: {
                    Label {
                        Text("Hiện trong Finder")
                    } icon: {
                        Image(systemName: "folder")
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                Spacer()
                Button("Cài đặt ghi hình…") { showSettings() }
                    .buttonStyle(ControlButtonStyle(small: true))
                Button("Bắt đầu ghi") {
                    close()
                    recording.startRecording()
                }
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            }
        }
    }

    private func showSettings() {
        close()
        settingsTab = SettingsTab.recording.rawValue
        openSettings()
    }
}
