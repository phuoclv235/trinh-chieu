import SwiftUI

/// Mục menu "Bài hát mới từ văn bản…" (⌥⌘N): mở Trợ lý soạn cho một bài hát mới (TA.2).
struct ComposeAssistantCommands: Commands {
    let environment: AppEnvironment

    var body: some Commands {
        CommandGroup(after: .newItem) {
            ComposeAssistantOpenButton(presentationID: nil) {
                Text(verbatim: "Bài hát mới từ văn bản…")
            }
            .environment(environment)
            .keyboardShortcut("n", modifiers: [.command, .option])
            .disabled(environment.library == nil)
        }
    }
}

/// Nút mở Trợ lý soạn: cho bài `presentationID` ("Dán lời…"), hoặc cho bài mới khi `nil`.
struct ComposeAssistantOpenButton<Label: View>: View {
    let presentationID: UUID?
    @ViewBuilder let label: () -> Label
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            environment.prepareComposeAssistant(for: presentationID)
            openWindow(id: ComposeAssistantWindow.windowID)
        } label: {
            label()
        }
    }
}

/// Nút "Dựng từ văn bản…" của khung Chương trình: mở Trợ lý soạn ở tab Chương trình.
struct ComposePlanOpenButton<Label: View>: View {
    @ViewBuilder let label: () -> Label
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            environment.composeAssistant.tab = .plan
            environment.preparePlanAssistant()
            openWindow(id: ComposeAssistantWindow.windowID)
        } label: {
            label()
        }
    }
}

/// Nút "Trình bày bằng AI…" của ô Soạn nhanh (bộ Nội dung, T1.26): mở Trợ lý soạn ở tab Nội dung.
struct ComposeContentOpenButton<Label: View>: View {
    let presentationID: UUID
    @ViewBuilder let label: () -> Label
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            environment.prepareContentAssistant(for: presentationID)
            openWindow(id: ComposeAssistantWindow.windowID)
        } label: {
            label()
        }
    }
}
