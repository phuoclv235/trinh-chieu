import SwiftUI

/// Mục menu "Cửa sổ > Cảnh đầu ra…" (⌥⌘L): mở trình soạn cảnh kéo thả của màn LED.
struct OutputLookCommands: Commands {
    var body: some Commands {
        CommandGroup(before: .windowList) {
            OpenButton()
        }
    }

    private struct OpenButton: View {
        @Environment(\.openWindow) private var openWindow

        var body: some View {
            Button {
                openWindow(id: OutputLookEditorWindow.windowID)
            } label: {
                Text(verbatim: "Cảnh đầu ra…")
            }
            .keyboardShortcut("l", modifiers: [.command, .option])
        }
    }
}
