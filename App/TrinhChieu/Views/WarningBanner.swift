import SwiftUI

/// Chạy cách sửa của một cảnh báo (nút "Chọn thiết bị âm thanh", "Chọn lại màn hình"…), dùng chung cho bảng Tình trạng
/// và thẻ báo sự cố của nút Kiểm tra trên thanh công cụ (Phuoc chọn A 2026-12-30: bỏ dải cảnh báo dưới thanh công cụ).
@MainActor func performRemedy(
    _ remedy: AppWarning.Remedy, environment: AppEnvironment, openSettings: OpenSettingsAction,
    openWindow: OpenWindowAction
) {
    func open(_ tab: SettingsTab) {
        UserDefaults.standard.set(tab.rawValue, forKey: SettingsTab.storageKey)
        openSettings()
    }
    switch remedy {
    case .chooseScreens:
        open(.outputs)
    case .revealInFinder(let url):
        // Tệp đã mất thì mở thư mục chứa nó; hỏi đĩa ở nền để ổ chậm không làm đứng màn điều khiển.
        Task {
            let exists = await Task.detached(priority: .userInitiated) {
                FileManager.default.fileExists(atPath: url.path)
            }.value
            FilePicker.revealInFinder(exists ? url : url.deletingLastPathComponent())
        }
    case .openDiagnostics:
        environment.diagnostics.openFolder()
    case .unhideApp:
        NSApp.unhide(nil)
    case .chooseZoomWindow:
        Task {
            await environment.zoomSource.refreshWindows(autoSelect: false)
            environment.zoomSource.isPresentingSetup = true
        }
    case .chooseAudioDevice:
        open(.audio)
    case .openRemoteSettings:
        open(.remote)
    case .openLightingSettings:
        open(.lighting)
    case .openNodeSettings:
        open(.nodes)
    case .openDeviceSettings:
        open(.devices)
    case .openConflicts:
        UserDefaults.standard.set(LibraryWindow.Section.conflicts.rawValue, forKey: LibraryWindow.sectionKey)
        openWindow(id: LibraryWindow.windowID)
    }
}

func remedyTitle(_ remedy: AppWarning.Remedy) -> LocalizedStringKey {
    switch remedy {
    case .chooseScreens: return "Choose screens again"
    case .revealInFinder: return "Show file in Finder"
    case .unhideApp: return "Show the app again"
    case .chooseZoomWindow: return "Choose the window again"
    case .openDiagnostics: return "Mở thư mục chẩn đoán"
    case .chooseAudioDevice: return "Choose audio device"
    case .openRemoteSettings: return "Mở Cài đặt Từ xa"
    case .openLightingSettings: return "Mở Cài đặt Đèn"
    case .openNodeSettings: return "Mở Cài đặt Máy con"
    case .openDeviceSettings: return "Mở Cài đặt Thiết bị"
    case .openConflicts: return "Xem và chọn"
    }
}

/// Các dòng cảnh báo đang xảy ra trong bảng Tình trạng: mức nặng, lời báo, cách sửa, nút ẩn.
struct WarningRows: View {
    let warnings: [AppWarning]
    let perform: (AppWarning.Remedy) -> Void
    let dismiss: (AppWarning) -> Void

    var body: some View {
        ForEach(warnings) { warning in
            HStack(alignment: .top, spacing: 10) {
                StatusSymbol(level: warning.isCritical ? .critical : .warn, onFill: false)
                    .padding(.top, 1)
                if let title = warning.shortTitle {
                    // Hàng đầu: tên ngắn đậm + nút sửa; bên dưới, trải hết bề ngang: tên thiết bị một dòng (cắt
                    // giữa) và lời gọn tối đa hai dòng. Lời đủ ở lời nhắc. Cửa sổ Kiểm tra thấy đủ không cuộn dù tên dài
                    // (mẫu `design/status-window-merge.html`).
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .center, spacing: 8) {
                            Text(verbatim: title)
                                .font(Typography.controlStrong)
                                .foregroundStyle(Palette.text)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            actions(for: warning)
                        }
                        if let subject = warning.subject {
                            Text(verbatim: subject)
                                .font(Typography.small)
                                .foregroundStyle(Palette.text2)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Text(verbatim: warning.brief ?? warning.message)
                            .font(Typography.small)
                            .foregroundStyle(Palette.text3)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(Text(verbatim: warning.message))
                } else {
                    Text(verbatim: warning.message)
                        .font(Typography.control)
                        .foregroundStyle(Palette.text)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(Text(verbatim: warning.message))
                    actions(for: warning)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(warning.isCritical ? Palette.danger.opacity(0.12) : .clear)
            .overlay(alignment: .bottom) { Hairline() }
        }
    }

    /// Nút sửa (nếu có) và nút ẩn của một cảnh báo.
    @ViewBuilder private func actions(for warning: AppWarning) -> some View {
        if let remedy = warning.remedy {
            Button {
                perform(remedy)
            } label: {
                Text(remedyTitle(remedy))
            }
            .buttonStyle(ControlButtonStyle(small: true))
        }
        IconButton(systemImage: "xmark", label: "Hide warning", small: true) {
            dismiss(warning)
        }
    }
}
