import CoreModel
import SwiftUI

extension AppEnvironment {
    /// Chữ phím Trực tiếp đang gán cho `action` theo bảng phím của máy này (giai đoạn 5, K3b); `nil` khi không có.
    func keyLabel(_ action: ControlAction) -> String? {
        KeyBindingResolver.label(for: action, in: settings.value.effectiveKeyBindings)
    }
}

/// Mục "Gán phím tắt…" (hoặc "Đổi phím tắt (⌃1)…") trong menu chuột phải của Thao tác nhanh, ô Bảng bấm nhanh, ô
/// Cảnh (giai đoạn 5, K3b): mở Cài đặt > Phím tắt, lọc tới đúng dòng và bật sẵn ô ghi phím.
struct AssignShortcutMenuItem: View {
    let action: ControlAction
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue

    var body: some View {
        Button {
            environment.shortcutRequest = action
            settingsTab = SettingsTab.shortcuts.rawValue
            openSettings()
        } label: {
            Text(
                verbatim: environment.keyLabel(action).map { UIText.s("Đổi phím tắt (%@)…", "\($0)") }
                    ?? String(localized: "Gán phím tắt…"))
        }
    }
}
