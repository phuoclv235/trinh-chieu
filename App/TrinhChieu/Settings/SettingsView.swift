import SwiftUI

/// Tab của cửa sổ Cài đặt (`⌘,`). Lưu tab đang mở để "Chọn lại màn hình" mở thẳng tab Đầu ra.
enum SettingsTab: String, CaseIterable {
    case outputs
    case audio
    case recording
    case backup
    case library
    case live
    case stage
    case interpretation
    case lighting
    case remote
    case audience
    case nodes
    case devices
    case shortcuts

    static let storageKey = "settings.tab"
}

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @AppStorage(SettingsTab.storageKey) private var tab = SettingsTab.outputs.rawValue

    var body: some View {
        TabView(selection: $tab) {
            OutputsSettingsTab()
                .tabItem { Label("Outputs", systemImage: "display") }
                .tag(SettingsTab.outputs.rawValue)
            AudioSettingsTab()
                .tabItem { Label("Audio", systemImage: "speaker.wave.2") }
                .tag(SettingsTab.audio.rawValue)
            RecordingSettingsTab()
                .tabItem {
                    Label {
                        Text(verbatim: "Ghi hình")
                    } icon: {
                        Image(systemName: "record.circle")
                    }
                }
                .tag(SettingsTab.recording.rawValue)
            BackupSettingsTab()
                .tabItem {
                    Label {
                        Text(verbatim: "Sao lưu")
                    } icon: {
                        Image(systemName: "externaldrive")
                    }
                }
                .tag(SettingsTab.backup.rawValue)
            LibrarySettingsTab()
                .tabItem { Label("Library", systemImage: "folder") }
                .tag(SettingsTab.library.rawValue)
            LiveSettingsTab()
                .tabItem { Label("Live", systemImage: "dot.radiowaves.left.and.right") }
                .tag(SettingsTab.live.rawValue)
            StageSettingsTab()
                .tabItem { Label("Màn hình nhắc", systemImage: "rectangle.on.rectangle") }
                .tag(SettingsTab.stage.rawValue)
            InterpretationSettingsTab()
                .tabItem { Label("Phiên dịch", systemImage: "captions.bubble") }
                .tag(SettingsTab.interpretation.rawValue)
            LightingSettingsTab()
                .tabItem { Label("Đèn", systemImage: "lightbulb") }
                .tag(SettingsTab.lighting.rawValue)
            RemoteSettingsTab()
                .tabItem { Label("Từ xa", systemImage: "iphone") }
                .tag(SettingsTab.remote.rawValue)
            AudienceSettingsTab()
                .tabItem {
                    Label {
                        Text(verbatim: "Tương tác")
                    } icon: {
                        Image(systemName: "person.3")
                    }
                }
                .tag(SettingsTab.audience.rawValue)
            NodesSettingsTab()
                .tabItem { Label("Máy con", systemImage: "display.2") }
                .tag(SettingsTab.nodes.rawValue)
            DevicesSettingsTab()
                .tabItem { Label("Thiết bị", systemImage: "slider.horizontal.3") }
                .tag(SettingsTab.devices.rawValue)
            ShortcutsSettingsTab()
                .tabItem { Label("Phím tắt", systemImage: "keyboard") }
                .tag(SettingsTab.shortcuts.rawValue)
        }
        // Màn hình nhắc có bản xem trước bên phải nên rộng hơn (mẫu `design/stage-settings.html`).
        .frame(width: tab == SettingsTab.stage.rawValue ? 1180 : 760)
        .tint(Palette.accent)
        .background(Palette.bgPanel)
        // Nhập cấu hình (.tccfg) hay đổi ở thẻ Thiết bị: áp OSC mới ngay (N11.4).
        .onChange(of: environment.settings.value.oscInbound) { _, value in
            environment.controlLink.apply(value)
        }
        .onChange(of: environment.settings.value.externalDevices) { _, _ in
            environment.applyExternalDevices()
        }
    }
}

/// Khung chung của một tab: cuộn dọc, lề 24, nền `--bg-panel`.
struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                content
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 420, idealHeight: 640)
        .background(Palette.bgPanel)
    }
}

/// Nhóm biểu mẫu: viền 1 px, bo 8, các hàng chia bằng đường mảnh.
struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgWindow))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line, lineWidth: 1))
    }
}

/// Một hàng trong nhóm: nhãn và mô tả bên trái, điều khiển bên phải.
struct SettingsRow<Control: View>: View {
    let title: LocalizedStringKey
    var detail: String?
    var showsDivider = true
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typography.body).foregroundStyle(Palette.text)
                if let detail {
                    Text(verbatim: detail)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .help(Text(verbatim: detail))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            if showsDivider {
                Hairline()
            }
        }
    }
}
