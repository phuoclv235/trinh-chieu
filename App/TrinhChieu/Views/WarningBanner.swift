import SwiftUI

/// Thanh cảnh báo dưới thanh công cụ: cảnh báo khẩn nhất, cách khắc phục, và danh sách đầy đủ khi có nhiều cảnh báo.
struct WarningBanner: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue
    @State private var showsAll = false

    var body: some View {
        let zoomLost = environment.isZoomPictureLost
        let warnings = environment.warnings.warnings(
            library: environment.library, outputs: environment.outputs, zoomLostWhileLive: zoomLost)
        if let first = warnings.first {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.warn)
                    .accessibilityHidden(true)
                Text(verbatim: first.message)
                    .font(Typography.control)
                    .foregroundStyle(Palette.text)
                    .lineLimit(2)
                    .help(Text(verbatim: first.message))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if warnings.count > 1 {
                    Button {
                        showsAll.toggle()
                    } label: {
                        Text(String(format: String(localized: "%lld more"), warnings.count - 1))
                    }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                    .popover(isPresented: $showsAll, arrowEdge: .bottom) {
                        WarningList(warnings: warnings, perform: perform, dismiss: dismiss)
                    }
                }
                if let remedy = first.remedy {
                    Button {
                        perform(remedy)
                    } label: {
                        Text(remedyTitle(remedy))
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
                IconButton(systemImage: "xmark", label: "Hide warning", small: true) {
                    dismiss(first)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.vertical, 4)
            .frame(minHeight: 38)
            .background(Palette.warnSoft)
            .overlay(alignment: .bottom) { Hairline() }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Warnings"))
        }
    }

    private func perform(_ remedy: AppWarning.Remedy) {
        switch remedy {
        case .chooseScreens:
            settingsTab = SettingsTab.outputs.rawValue
            openSettings()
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
            settingsTab = SettingsTab.audio.rawValue
            openSettings()
        case .openRemoteSettings:
            settingsTab = SettingsTab.remote.rawValue
            openSettings()
        case .openLightingSettings:
            settingsTab = SettingsTab.lighting.rawValue
            openSettings()
        case .openNodeSettings:
            settingsTab = SettingsTab.nodes.rawValue
            openSettings()
        case .openDeviceSettings:
            settingsTab = SettingsTab.devices.rawValue
            openSettings()
        case .openConflicts:
            UserDefaults.standard.set(LibraryWindow.Section.conflicts.rawValue, forKey: LibraryWindow.sectionKey)
            openWindow(id: LibraryWindow.windowID)
        }
    }

    private func dismiss(_ warning: AppWarning) {
        environment.warnings.dismiss(warning, library: environment.library)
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

private struct WarningList: View {
    let warnings: [AppWarning]
    let perform: (AppWarning.Remedy) -> Void
    let dismiss: (AppWarning) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(warnings) { warning in
                    HStack(alignment: .top, spacing: 10) {
                        Text(verbatim: warning.message)
                            .font(Typography.control)
                            .foregroundStyle(Palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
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
                    .padding(.vertical, 10)
                    .overlay(alignment: .bottom) { Hairline() }
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(width: 460)
        .frame(maxHeight: 360)
    }
}
