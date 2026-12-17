import AppKit
import SwiftUI

@main
struct TrinhChieuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var environment = AppEnvironment()
    @State private var interpretation = InterpretationController()
    @State private var updater = AppUpdater()

    var body: some Scene {
        Window(Text("Main window"), id: "main") {
            RootView()
                .environment(environment)
                .environment(interpretation)
                // Nền của thanh công cụ rỗng (giữ chỗ cho ba nút cửa sổ) không được che thanh tự vẽ.
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .onAppear {
                    delegate.environment = environment
                    environment.preflight.interpretation = interpretation
                    startUpdater()
                    ZoomBridgeDebug.startIfRequested(feeds: environment.zoomFeeds)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1512, height: 945)
        .commands {
            CommandGroup(replacing: .newItem) {}
            UpdateCommands(updater: updater)
            InterpretationCommands(environment: environment, controller: interpretation)
            SettingsTransferCommands(environment: environment, interpretation: interpretation)
            // Gộp hai mục menu Cửa sổ thành một: khối `.commands` nhận tối đa 10 phần tử.
            Group {
                OutputLookCommands()
                LightingCommands(environment: environment)
            }
            ComposeAssistantCommands(environment: environment)
            StageCommands(environment: environment)
            PreflightCommands(environment: environment)
            DiagnosticsCommands(environment: environment)
            #if DEBUG
                DebugCaptionCommands(environment: environment)
            #endif
        }

        Window(Text(verbatim: "Soạn thảo"), id: SongEditorWindow.windowID) {
            SongEditorWindow()
                .environment(environment)
                .environment(interpretation)
        }
        .defaultSize(width: 1400, height: 860)
        // Không tự mở lại khi khởi động (T1.14): cửa sổ phụ chỉ mở khi bạn gọi.
        .restorationBehavior(.disabled)

        Window(Text(verbatim: "Trợ lý soạn"), id: ComposeAssistantWindow.windowID) {
            ComposeAssistantWindow()
                .environment(environment)
        }
        .defaultSize(width: 1512, height: 900)
        // Không tự mở lại khi khởi động (T1.14): cửa sổ phụ chỉ mở khi bạn gọi.
        .restorationBehavior(.disabled)

        Window(Text(verbatim: "Cảnh đầu ra"), id: OutputLookEditorWindow.windowID) {
            OutputLookEditorWindow()
                .environment(environment)
        }
        .defaultSize(width: 1280, height: 760)
        // Không tự mở lại khi khởi động (T1.14): cửa sổ phụ chỉ mở khi bạn gọi.
        .restorationBehavior(.disabled)

        Window(Text(verbatim: "Cảnh đèn"), id: LightSceneEditorWindow.windowID) {
            LightSceneEditorWindow()
                .environment(environment)
        }
        .defaultSize(width: 1180, height: 720)
        // Không tự mở lại khi khởi động; mục menu tự sinh được thay bằng mục chỉ có khi mảng Đèn bật (TL.5 mục 3.8).
        .restorationBehavior(.disabled)
        .commandsRemoved()

        Settings {
            SettingsView()
                .environment(environment)
                .environment(interpretation)
        }
    }

    /// Tự cập nhật (TU.1): chặn khi đầu ra chính có nội dung, phiên dịch bật hoặc camera ảo đang được dùng.
    private func startUpdater() {
        updater.start { [environment, interpretation] in
            UpdateGate.Activity(
                showingOnProgram: environment.isShowingOnProgram,
                interpreting: interpretation.isRunning || interpretation.listensOnly,
                virtualCameraInUse: environment.virtualCamera.state.isInUse)
        }
    }
}

/// Hỏi trước khi thoát khi đang chiếu, ghi thư viện và nhật ký buổi nhóm rồi mới thoát.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var environment: AppEnvironment?
    private var isTerminating = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let environment else { return .terminateNow }
        guard !isTerminating else { return .terminateLater }
        if environment.isShowingOnProgram {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "Showing on screen. Quit the system?")
            alert.informativeText = String(localized: "The main output goes dark when the system quits.")
            alert.addButton(withTitle: String(localized: "Quit"))
            alert.addButton(withTitle: String(localized: "Stay"))
            // "Ở lại" là nút mặc định: lỡ tay bấm Enter không làm tắt hình giữa buổi nhóm.
            alert.buttons[0].keyEquivalent = ""
            alert.buttons[1].keyEquivalent = "\r"
            guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        }
        if environment.recording.isActive, !RecordingPrompts.confirmQuitWhileRecording(environment.recording) {
            return .terminateCancel
        }
        isTerminating = true
        Task { @MainActor in
            await environment.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
