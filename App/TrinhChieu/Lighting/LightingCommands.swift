import SwiftUI

/// Mục menu "Cửa sổ > Cảnh đèn…" (TL.5 mục 3.8): chỉ có khi mảng Đèn bật. Mục tự sinh của cảnh `Window` được gỡ bằng
/// `commandsRemoved()` để mục này là đường mở duy nhất từ menu.
struct LightingCommands: Commands {
    let environment: AppEnvironment

    var body: some Commands {
        CommandGroup(before: .windowList) {
            if environment.lighting.isEnabled {
                OpenButton()
            }
        }
    }

    private struct OpenButton: View {
        @Environment(\.openWindow) private var openWindow

        var body: some View {
            Button {
                openWindow(id: LightSceneEditorWindow.windowID)
            } label: {
                Text(verbatim: "Cảnh đèn…")
            }
        }
    }
}
