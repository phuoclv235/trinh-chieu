import AppKit
import CoreModel
import SwiftUI

/// Gốc của cửa sổ chính: khởi động, các trạng thái lỗi khi mở, rồi cửa sổ làm việc.
struct RootView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Group {
            switch environment.phase {
            case .starting, .renderUnavailable:
                Palette.bgWindow
            case .ready:
                MainWindowView()
            case .libraryMissing(let url):
                LibraryProblemView(
                    title: "Library folder not found",
                    message: String(
                        format: String(localized: "Folder \"%@\" is missing. Plug the external drive back in."),
                        url.path),
                    url: url)
            case .libraryFailed(let url, let reason):
                LibraryProblemView(title: "Cannot open the library", message: reason, url: url)
            }
        }
        .frame(minWidth: 1180, minHeight: 700)
        .background(Palette.bgWindow)
        .background(WindowConfigurator { window in environment.outputs.observeMainWindow(window) })
        .overlay(alignment: .bottomTrailing) { StandbyControlRequestOverlay() }
        // Kết nối Claude (TY.1): gắn ở gốc cửa sổ, không gắn vào màn Trực tiếp. Ở bề rộng nhỏ nhất (1180) màn Trực tiếp
        // có thể rộng hơn cửa sổ, thẻ gắn ở đó bị cắt mép phải.
        .overlay(alignment: .topTrailing) { AgentApprovalOverlay() }
        .overlay { StandbyReturnOverlay() }
        .task { await environment.start() }
        .onChange(of: environment.phase) { _, phase in
            if case .renderUnavailable = phase {
                Self.reportMetalUnavailable()
            }
        }
    }

    /// "Máy này không hỗ trợ Metal" rồi thoát.
    private static func reportMetalUnavailable() {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = String(localized: "This Mac does not support Metal")
        alert.informativeText = String(localized: "The system needs Metal to draw the outputs and will quit now.")
        alert.addButton(withTitle: String(localized: "Quit"))
        alert.runModal()
        NSApp.terminate(nil)
    }
}

/// Thư mục thư viện không còn hoặc mở lỗi: chọn lại thư mục, tạo thư viện mới, hoặc thử lại.
private struct LibraryProblemView: View {
    let title: LocalizedStringKey
    let message: String
    let url: URL
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Palette.late)
                .accessibilityHidden(true)
            Text(title).font(Typography.blockTitle).foregroundStyle(Palette.text)
            Text(verbatim: message)
                .font(Typography.body)
                .foregroundStyle(Palette.text2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            HStack(spacing: 8) {
                Button {
                    Task { await environment.openLibrary(at: url) }
                } label: {
                    Text("Try again")
                }
                .buttonStyle(ControlButtonStyle())
                Button {
                    choose(prompt: String(localized: "Create library"))
                } label: {
                    Text("Create new library…")
                }
                .buttonStyle(ControlButtonStyle())
                Button {
                    choose(prompt: String(localized: "Open library"))
                } label: {
                    Text("Choose folder again…")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 8)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func choose(prompt: String) {
        guard
            let folder = FilePicker.folder(
                message: String(localized: "Choose the library folder, or an empty folder for a new library"),
                prompt: prompt)
        else { return }
        Task { await environment.openLibrary(at: folder) }
    }
}

/// Cửa sổ làm việc: thanh công cụ, thanh cảnh báo, chế độ Trực tiếp hoặc Soạn thảo, màn chào khi thư viện trống.
struct MainWindowView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @SceneStorage("main.mode") private var modeRaw = WorkspaceMode.live.rawValue
    /// Dải màn hình của chế độ Trực tiếp đang hiện (T1.20; khoá cũ của cột phải giữ nguyên để nhớ lựa chọn cũ).
    @SceneStorage("main.rightRail") private var showsBand = true
    /// Đang dựng thử Bảng lệnh (trong suốt) để làm ấm.
    @State private var warmsUpPalette = false

    private var zoomSetupBinding: Binding<Bool> {
        Binding(
            get: { environment.zoomSource.isPresentingSetup },
            set: { environment.zoomSource.isPresentingSetup = $0 }
        )
    }

    private var captureSetupBinding: Binding<InputSource?> {
        Binding(
            get: { environment.captureSources.editing },
            set: { if $0 == nil { environment.captureSources.cancelEditing() } }
        )
    }

    private var cameraSetupBinding: Binding<CameraSetupRequest?> {
        Binding(
            get: { environment.captureSources.cameraSetup },
            set: { if $0 == nil { environment.captureSources.closeCameraSetup() } }
        )
    }

    private var sourceAdjustBinding: Binding<SourceAdjustRequest?> {
        Binding(
            get: { environment.captureSources.adjusting },
            set: { if $0 == nil { environment.captureSources.closeAdjust() } }
        )
    }

    var body: some View {
        let mode = WorkspaceMode(rawValue: modeRaw) ?? .live
        VStack(spacing: 0) {
            MainToolbar(mode: modeBinding, showsBand: $showsBand)
                // Nền các cột tràn lên vùng an toàn trên cùng: thanh công cụ phải vẽ sau để không bị đè.
                .zIndex(1)
            StartupBanners()
            // Dải cảnh báo và dải "Live đang tắt" nay nằm trong bảng của nút Kiểm tra trên thanh công cụ (Phuoc 2026-12-30).
            PlannedStartStrip()
            Group {
                switch mode {
                case .live:
                    LiveWorkspace(showsBand: showsBand) { presentationID in
                        environment.requestEdit(presentationID)
                    }
                case .editor: EditorWorkspace()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Dải khoá nổi trên vùng làm việc, không đẩy bố cục xuống (trước nằm trong VStack, đẩy cả màn 30 điểm).
            .overlay(alignment: .top) { LockStrip() }
            .overlay(alignment: .bottomTrailing) {
                if mode == .editor {
                    MiniOutputPreview()
                } else if !showsBand {
                    FloatingOutputPreview()
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .onChange(of: environment.editRequest) { _, _ in
            // Sửa bài từ màn Trực tiếp: mở cửa sổ Soạn thảo riêng, cửa sổ chính ở lại màn Trực tiếp.
            openWindow(id: SongEditorWindow.windowID)
        }
        .sheet(isPresented: zoomSetupBinding) {
            ZoomSourceSheet()
        }
        .sheet(item: captureSetupBinding) { source in
            CaptureSourceSheet(initial: source)
        }
        .sheet(item: cameraSetupBinding) { request in
            CameraSetupSheet(request: request)
        }
        .sheet(item: sourceAdjustBinding) { request in
            SourceAdjustSheet(request: request)
        }
        // Các hộp gắn vào `AppEnvironment`: tách ra modifier riêng để trình biên dịch suy kiểu kịp (CI-09).
        .modifier(MainWindowSheets())
        .animation(Motion.standard(reduceMotion: reduceMotion), value: showsBand)
        .overlay {
            if environment.show?.state.isRehearsal == true {
                // Bo theo góc cửa sổ, vuông khi toàn màn hình (Phuoc 31/12).
                WindowEdgeBorder(color: Palette.warn)
            }
        }
        .overlay {
            if showsWelcome {
                WelcomeView()
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
        .animation(Motion.standard(reduceMotion: reduceMotion), value: showsWelcome)
        .overlay {
            if environment.isCommandPalettePresented {
                CommandPalette(host: paletteHost)
            } else if warmsUpPalette {
                CommandPalette(host: paletteHost, isWarmUp: true)
                    .opacity(0.001)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .task {
            // Làm ấm Bảng lệnh sau khi cửa sổ đã vẽ xong: dựng thử một lần rồi bỏ.
            try? await Task.sleep(for: .milliseconds(800))
            guard !environment.isCommandPalettePresented else { return }
            warmsUpPalette = true
            try? await Task.sleep(for: .milliseconds(400))
            warmsUpPalette = false
        }
        .animation(Motion.standard(reduceMotion: reduceMotion), value: environment.isCommandPalettePresented)
        .background {
            // `⌘K` mở Bảng lệnh ở cả hai chế độ.
            Button("Open command palette") { environment.openCommandPalette() }
                .keyboardShortcut("k", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onChange(of: environment.outputs.missing) { _, _ in
            environment.warnings.pruneDismissed(outputs: environment.outputs)
        }
        .onChange(of: environment.isZoomPictureLost) { _, lost in
            environment.warnings.noteZoomPicture(lost: lost)
        }
        .onChange(of: modeRaw, initial: true) { _, raw in
            // Cửa sổ chính luôn ở màn Điều khiển; trạng thái "editor" cũ còn lưu từ bản trước thì trả về.
            if raw == WorkspaceMode.editor.rawValue {
                modeRaw = WorkspaceMode.live.rawValue
                return
            }
            environment.diagnostics.context.set(mode: WorkspaceMode(rawValue: raw) ?? .live)
        }
    }

    private var modeBinding: Binding<WorkspaceMode> {
        Binding(
            get: { WorkspaceMode(rawValue: modeRaw) ?? .live },
            set: { select($0) }
        )
    }

    /// Đổi chế độ. Soạn thảo luôn mở Cửa sổ Soạn thảo riêng để cửa sổ chính giữ cố định màn Trực tiếp
    /// (Phuoc 2026-12-20 "Nút Soạn thảo đổi qua luôn pop up ra cửa sổ để giữ cửa sổ Trực Tiếp Điều Khiển luôn cố định").
    private func select(_ mode: WorkspaceMode) {
        switch mode {
        case .live: modeRaw = WorkspaceMode.live.rawValue
        case .editor:
            modeRaw = WorkspaceMode.live.rawValue
            openWindow(id: SongEditorWindow.windowID)
        }
    }

    private var paletteHost: PaletteHost {
        PaletteHost(
            setMode: { select($0) },
            openSettings: { openSettings() },
            openThemeEditor: { ThemeEditorWindow.open($0, openWindow: openWindow) })
    }

    private var showsWelcome: Bool {
        environment.isLibraryEmpty && !environment.settings.value.welcomeDismissed
    }
}

/// Hộp vòng chờ trước buổi nhóm, macro, thao tác mục, Mở gói mang đi của cửa sổ chính; thả tệp gói vào cửa sổ.
private struct MainWindowSheets: ViewModifier {
    @Environment(AppEnvironment.self) private var environment

    func body(content: Content) -> some View {
        content
            .sheet(
                item: Binding(
                    get: { environment.preServiceLoopDraft }, set: { environment.preServiceLoopDraft = $0 })
            ) { draft in
                PreServiceLoopSheet(draft: draft)
            }
            .sheet(
                item: Binding(get: { environment.macroManager }, set: { environment.macroManager = $0 })
            ) { request in
                MacroManagerSheet(request: request)
            }
            .sheet(
                item: Binding(get: { environment.macroCapture }, set: { environment.macroCapture = $0 })
            ) { request in
                MacroCaptureSheet(request: request)
            }
            .sheet(
                item: Binding(get: { environment.itemActions }, set: { environment.itemActions = $0 })
            ) { request in
                ItemActionsSheet(request: request)
            }
            .sheet(item: Binding(get: { environment.bundleOpen }, set: { environment.bundleOpen = $0 })) { request in
                BundleOpenSheet(request: request)
            }
            .sheet(
                item: Binding(
                    get: { environment.captureSources.webPages.editing },
                    set: { environment.captureSources.webPages.editing = $0 })
            ) { draft in
                WebPageSheet(draft: draft)
            }
            // Kéo tệp gói mang đi từ Finder vào bất kỳ chỗ nào của cửa sổ (G2); nơi thả bên trong nhận trước.
            .dropDestination(for: URL.self) { urls, _ in environment.openDroppedBundle(urls) }
    }
}
