import AppKit
import CoreModel
import RenderEngine
import SwiftUI

/// Điểm vào: ghi ngôn ngữ mặc định (TQ.1) trước khi bất kỳ chữ nào được tra bảng chuỗi. Gọi ở `TrinhChieuApp.init`
/// thì đã muộn: các thuộc tính `@State` (như `AppEnvironment()`) dựng trước thân `init` và có thể tra chữ, khiến gói
/// ứng dụng chốt ngôn ngữ theo máy Mac. Ghi `AppleLanguages` trước lần tra đầu tiên thì lần mở đầu trên máy để tiếng
/// Anh vẫn hiện Tiếng Việt.
@main
enum TrinhChieuMain {
    static func main() {
        InterfaceLanguage.applyDefaultIfNeeded()
        // P18: gắn bộ tra của lõi trước khi `@State` của `TrinhChieuApp` (như `AppEnvironment()`) dựng, để tên mặc
        // định sinh ở lõi lúc dựng đã theo ngôn ngữ giao diện.
        InterfaceLanguage.installCoreLookup()
        TrinhChieuApp.main()
    }
}

struct TrinhChieuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var environment = AppEnvironment()
    @State private var interpretation = InterpretationController()
    @State private var updater = AppUpdater()
    /// Chế độ của máy này (TM.6), đọc một lần lúc mở: chế độ đầy đủ, Chế độ máy con, hay chưa chọn (màn chọn).
    @State private var launch = AppLaunch()

    init() {
        // TQ.1: ngôn ngữ mặc định và bộ tra của lõi đã gắn ở `TrinhChieuMain` (P18).
        // Lời song ngữ đặt theo căn dọc của Mẫu cần chiều cao chữ thật: đo bằng Core Text như lúc dựng hình.
        BilingualLyrics.setHeightMeasure { block, width in
            Double(TextRenderer.naturalHeight(block, width: CGFloat(width)))
        }
    }

    var body: some Scene {
        Window(Text("Main window"), id: "main") {
            switch launch.mode {
            case .none:
                AppModeChooser { mode in launch.choose(mode, settings: environment.settings) }
            case .some(.full):
                RootView()
                    .environment(environment)
                    .environment(interpretation)
                    // Nền của thanh công cụ rỗng (giữ chỗ cho ba nút cửa sổ) không được che thanh tự vẽ.
                    .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                    // T1.11b: cho menu Trợ giúp của macOS mở được cửa sổ Hướng dẫn.
                    .background(HelpWindowOpener())
                    .onAppear {
                        delegate.environment = environment
                        delegate.interpretation = interpretation
                        environment.preflight.interpretation = interpretation
                        startUpdater()
                        environment.backup.start(environment: environment)
                        ZoomBridgeDebug.startIfRequested(feeds: environment.zoomFeeds)
                    }
            case .some(.node):
                // Chế độ máy con: không khởi động `AppEnvironment` (thư viện, remote, Zoom...), chỉ phần nhận cảnh.
                let controller = launch.nodeController(settings: environment.settings)
                NodeModeRoot(controller: controller)
                    .onAppear {
                        delegate.nodeMode = controller
                        wireStandby(controller)
                        startNodeUpdater(controller)
                    }
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: launch.mode == .full ? 1512 : 640, height: launch.mode == .full ? 945 : 520)
        .windowResizability(launch.mode == .full ? .automatic : .contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            AboutCommands()
            UpdateCommands(updater: updater)
            // TM.7: menu và phím tắt của chế độ đầy đủ trỏ vào `AppEnvironment` chưa khởi động; ở Chế độ máy con và màn
            // chọn chế độ thì ẩn hết để không bấm nhầm vào phần chưa chạy. Chế độ máy con chỉ có mục "Về chế độ đầy đủ…".
            if launch.mode == .full {
                FullModeCommands(environment: environment, interpretation: interpretation)
            } else if launch.mode == .node {
                NodeModeCommands(controller: launch.nodeController(settings: environment.settings))
            } else {
                EmptyCommands()
            }
        }

        Window(Text("Soạn thảo"), id: SongEditorWindow.windowID) {
            SongEditorWindow()
                .environment(environment)
                .environment(interpretation)
        }
        .defaultSize(width: 1400, height: 860)
        // Không tự mở lại khi khởi động (T1.14): cửa sổ phụ chỉ mở khi bạn gọi.
        .restorationBehavior(.disabled)

        Window(Text("Sửa mẫu"), id: ThemeEditorWindow.windowID) {
            ThemeEditorWindow()
                .environment(environment)
        }
        .defaultSize(width: 1512, height: 900)
        // Không tự mở lại khi khởi động (T1.14): cửa sổ phụ chỉ mở khi bạn gọi.
        .restorationBehavior(.disabled)

        Window(Text("Trợ lý soạn"), id: ComposeAssistantWindow.windowID) {
            ComposeAssistantWindow()
                .environment(environment)
        }
        .defaultSize(width: 1512, height: 900)
        // Không tự mở lại khi khởi động (T1.14): cửa sổ phụ chỉ mở khi bạn gọi.
        .restorationBehavior(.disabled)

        Window(Text("Cảnh đầu ra"), id: OutputLookEditorWindow.windowID) {
            OutputLookEditorWindow()
                .environment(environment)
        }
        // Menu Cửa sổ đã có mục "Cảnh đầu ra…" (⌥⌘L, `OutputLookCommands`): bỏ mục SwiftUI tự thêm cho cảnh này.
        .commandsRemoved()
        .defaultSize(width: 1280, height: 760)
        // Không tự mở lại khi khởi động (T1.14): cửa sổ phụ chỉ mở khi bạn gọi.
        .restorationBehavior(.disabled)

        Window(Text("Thư viện"), id: LibraryWindow.windowID) {
            LibraryWindow()
                .environment(environment)
        }
        .defaultSize(width: 1512, height: 900)
        // Không tự mở lại khi khởi động (T1.14): cửa sổ phụ chỉ mở khi bạn gọi. Mục menu tự sinh được thay bằng
        // `LibraryWindowCommands`.
        .restorationBehavior(.disabled)
        .commandsRemoved()

        Window(Text("Xuất tờ"), id: SheetExportWindow.windowID) {
            SheetExportWindow()
                .environment(environment)
        }
        .defaultSize(width: 1280, height: 820)
        // Không tự mở lại khi khởi động (T1.14). Mục menu tự sinh được thay bằng `SheetExportCommands`.
        .restorationBehavior(.disabled)
        .commandsRemoved()

        // Đồng hồ (Phuoc chọn B 2026-12-20, mẫu `design/timers-dock.html`): cửa sổ nhỏ nổi trên cùng thay tấm thả
        // từ thanh công cụ vốn che dải màn hình. macOS nhớ vị trí theo mã cửa sổ; lần đầu đặt góc dưới phải.
        Window(Text("Đồng hồ"), id: TimersPanel.windowID) {
            TimersPanel()
                .environment(environment)
        }
        .windowLevel(.floating)
        .windowResizability(.contentSize)
        .defaultPosition(.bottomTrailing)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        // Kiểm tra (Phuoc 2026-12-30 "Nút kiểm tra hiện kế bên nút Trực Tiếp. bấm vào mở ra cửa sổ"): cửa sổ nhỏ nổi
        // trên cùng như Đồng hồ, mở bằng nút Kiểm tra cạnh LIVE; kéo đi được, không tự tắt khi bấm vào cửa sổ chính.
        Window(Text("Kiểm tra trước buổi nhóm"), id: StatusWindow.windowID) {
            StatusWindow()
                .environment(environment)
        }
        .windowLevel(.floating)
        .windowResizability(.contentSize)
        .defaultPosition(.topTrailing)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        // Hướng dẫn sử dụng (T1.11b, Phuoc chọn A 2026-12-22, mẫu `design/help-window.html`): đọc song song màn Trực
        // tiếp; mở bằng ⌘? hay ô Tìm của menu Trợ giúp.
        Window(Text("Hướng dẫn sử dụng"), id: HelpWindow.windowID) {
            HelpWindow()
        }
        .defaultSize(width: 1100, height: 760)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        Window(Text("Cảnh đèn"), id: LightSceneEditorWindow.windowID) {
            LightSceneEditorWindow()
                .environment(environment)
        }
        .defaultSize(width: 1180, height: 720)
        // Không tự mở lại khi khởi động; mục menu tự sinh được thay bằng mục chỉ có khi mảng Đèn bật (TL.5 mục 3.8).
        .restorationBehavior(.disabled)
        .commandsRemoved()

        Settings {
            if launch.mode == .node {
                NodeModeSettingsView()
            } else if launch.mode == nil {
                // Dò lỗi 25/12, E25: chưa chọn chế độ thì môi trường chưa khởi động; ⌘, không mở Cài đặt đầy đủ.
                Text("Chọn chế độ chạy ở cửa sổ chính trước, rồi mở lại Cài đặt.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.text2)
                    .padding(32)
                    .frame(width: 420)
            } else {
                SettingsView()
                    .environment(environment)
                    .environment(interpretation)
            }
        }
    }

    /// Tự cập nhật (TU.1): chặn khi đầu ra chính có nội dung, phiên dịch bật hoặc camera ảo đang được dùng.
    private func startUpdater() {
        updater.start { [environment, interpretation] in
            UpdateGate.Activity(
                showingOnProgram: environment.isShowingOnProgram,
                interpreting: interpretation.isRunning || interpretation.listensOnly,
                // App khác đang nhận hình qua Syphon (TX.1) cũng tính là đang dùng hình: chờ, không tự cập nhật.
                virtualCameraInUse: environment.virtualCamera.state.isInUse
                    || environment.sharedOutputs.receivingCount > 0,
                recording: environment.recording.isActive)
        }
    }

    /// Máy dự phòng (TM.11) nhập khoá API bằng tệp `.tccfg` ngay ở cửa sổ máy con.
    private func wireStandby(_ controller: NodeModeController) {
        controller.standby.importKeys = { [environment, interpretation, weak controller] in
            SettingsTransferController(environment: environment, interpretation: interpretation).importKeys {
                controller?.standby.recheckMachine()
            }
        }
    }

    /// Tự cập nhật ở Chế độ máy con: chặn khi máy đang chiếu ra màn nào đó.
    private func startNodeUpdater(_ controller: NodeModeController) {
        updater.start { [controller] in
            UpdateGate.Activity(
                showingOnProgram: !controller.outputs.attached.isEmpty, interpreting: false, virtualCameraInUse: false)
        }
    }
}

/// Chế độ của máy lúc mở ứng dụng (TM.6). Đổi chế độ khi đang chạy thì mở lại ứng dụng (`AppRelaunch`), trừ lần chọn
/// đầu tiên: lúc đó chưa phần nào khởi động nên chuyển thẳng.
@MainActor @Observable final class AppLaunch {
    private(set) var mode: AppMode?
    @ObservationIgnored private var node: NodeModeController?

    init(defaults: UserDefaults = .standard) {
        let settings = SettingsStore.load(from: defaults)
        // Giữ ⌥ (Option) lúc mở: hiện lại màn chọn chế độ (lối thoát khi Chế độ máy con che hết màn). Chỉ hỏi lại,
        // không xoá cài đặt nào; chọn xong mới ghi chế độ mới.
        mode = Self.initialMode(
            chosen: settings.appModeChosen, saved: settings.appMode,
            optionHeld: NSEvent.modifierFlags.contains(.option))
    }

    /// Chế độ lúc mở: `nil` là hiện màn chọn chế độ (chưa chọn lần nào, hay giữ ⌥ lúc mở).
    nonisolated static func initialMode(chosen: Bool, saved: AppMode, optionHeld: Bool) -> AppMode? {
        guard chosen, !optionHeld else { return nil }
        return saved
    }

    func choose(_ mode: AppMode, settings: SettingsStore) {
        settings.value.appMode = mode
        settings.value.appModeChosen = true
        self.mode = mode
    }

    func nodeController(settings: SettingsStore) -> NodeModeController {
        if let node { return node }
        let created = NodeModeController(settings: settings)
        node = created
        return created
    }
}

/// Hỏi trước khi thoát khi đang chiếu, ghi thư viện và nhật ký buổi nhóm rồi mới thoát.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var environment: AppEnvironment?
    /// Phiên dịch: thoát app thì ghi nốt các dòng cuối vào tệp lời (Z16).
    weak var interpretation: InterpretationController?
    /// Chế độ máy con (TM.6); `nil` ở chế độ đầy đủ.
    weak var nodeMode: NodeModeController?
    private var isTerminating = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Máy con: đóng cửa sổ tình trạng không tắt hình trên màn (bấm biểu tượng trên Dock để mở lại cửa sổ).
        nodeMode == nil
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Máy con: màn ghép, màn chờ, đầu ra là cửa sổ đang hiện nên macOS không tự mở lại cửa sổ tình trạng; tự đưa
        // nó ra trước (mở lại nếu đã đóng). Chế độ đầy đủ giữ cách cũ.
        guard let nodeMode else { return true }
        nodeMode.showControlWindow()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let nodeMode {
            guard !isTerminating else { return .terminateLater }
            isTerminating = true
            Task { @MainActor in
                await nodeMode.shutdown()
                sender.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
        guard let environment else { return .terminateNow }
        guard !isTerminating else { return .terminateLater }
        // TM.11: người trực vừa xác nhận chuyển quyền (hay chọn làm máy dự phòng); không hỏi lại. Bản ghi hình được đóng
        // tệp trong `shutdown()`.
        let isRelaunching = environment.nodes.standby.isRelaunching
        if !isRelaunching, environment.isShowingOnProgram {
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
        if !isRelaunching, environment.recording.isActive,
            !RecordingPrompts.confirmQuitWhileRecording(environment.recording)
        {
            return .terminateCancel
        }
        isTerminating = true
        Task { @MainActor [interpretation] in
            await interpretation?.shutdownForQuit()
            await environment.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

/// Menu của Chế độ máy con: chỉ "Về chế độ đầy đủ…" (⇧⌘M), cùng hộp hỏi với nút ở cửa sổ máy con; lối thoát khi cửa
/// sổ bị che hay đã đóng (Phuoc báo 2026-12-21: máy một màn mở lên chỉ thấy nền đen). Mục Thoát mặc định giữ nguyên.
private struct NodeModeCommands: Commands {
    let controller: NodeModeController

    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button {
                controller.requestFullMode()
            } label: {
                Text("Về chế độ đầy đủ…")
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
        }
    }
}

/// Menu chỉ có nghĩa ở chế độ đầy đủ (TM.7 tách ra để ẩn ở Chế độ máy con).
private struct FullModeCommands: Commands {
    let environment: AppEnvironment
    let interpretation: InterpretationController

    var body: some Commands {
        InterpretationCommands(environment: environment, controller: interpretation)
        SettingsTransferCommands(environment: environment, interpretation: interpretation)
        // CI-32: khối `.commands` tối đa 10 phần tử (tính cả `#if DEBUG`); gộp các mục không cần đứng riêng vào `Group`.
        Group {
            OutputLookCommands()
            LibraryWindowCommands()
            SheetExportCommands(environment: environment)
            BundleOpenCommands(environment: environment)
            HelpCommands()
            UndoMenuCommands()
        }
        OutputCommands(environment: environment)
        LightingCommands(environment: environment)
        ComposeAssistantCommands(environment: environment)
        StageCommands(environment: environment)
        PreflightCommands(environment: environment)
        DiagnosticsCommands(environment: environment)
        #if DEBUG
            DebugCaptionCommands(environment: environment)
        #endif
    }
}
