import CoreModel
import Foundation
import Observation

/// Bố cục của cửa sổ Soạn thảo (T1.32): chế độ Lời / Thiết kế nhớ theo loại bộ, khung Thư viện và Thuộc tính nhớ theo
/// chế độ. Chỉ đổi bố cục, không đụng bản soạn hay đầu ra. Phép tính nằm ở ``EditorLayout`` trong lõi.
@MainActor @Observable final class EditorLayoutState {
    static let lyricsWidthKey = "editor.lyricsWidth"
    static let pageColumnWidthKey = "editor.pageColumnWidth"
    /// Bề rộng thẻ của lưới trang chế độ Lời đã chọn bằng thanh kéo cỡ slide.
    static let gridCardKey = "editor.gridCardWidth"

    /// Cửa sổ dưới 1400: Thư viện là ngăn trượt, thanh công cụ gọn lại. Cửa sổ Soạn thảo tự báo khi đổi cỡ.
    var isNarrow = false
    /// Chế độ đã nhớ theo loại bộ (khoá `editor.mode.song`, `editor.mode.content`).
    private var storedModes: [String: String]
    private var panes: [EditorMode: EditorLayout.PaneVisibility]
    /// Bộ vừa tạo: ở Lời cho tới khi bạn tự đổi chế độ hoặc mở bộ khác, không ghi thành thói quen của loại đó.
    private var writingID: UUID?
    /// Ngăn trượt Thư viện ở cửa sổ hẹp.
    private var drawerOpen = false
    /// Khung Thư viện cạnh màn bắt đầu (chưa mở bộ nào).
    private var startLibraryOpen = true
    @ObservationIgnored private let defaults: UserDefaults
    /// Đã mở Thuộc tính ở chế độ Lời lần nào chưa: lần đầu mở ở thẻ Bài.
    @ObservationIgnored private var openedInspectorInLyrics = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var modes: [String: String] = [:]
        for kind in ["song", "content"] {
            modes[kind] = defaults.string(forKey: "editor.mode.\(kind)")
        }
        storedModes = modes
        var panes: [EditorMode: EditorLayout.PaneVisibility] = [:]
        for mode in EditorMode.allCases {
            let standard = EditorLayout.PaneVisibility.standard(for: mode)
            panes[mode] = EditorLayout.PaneVisibility(
                library: defaults.object(forKey: Self.paneKey(mode, "library")) as? Bool ?? standard.library,
                inspector: defaults.object(forKey: Self.paneKey(mode, "inspector")) as? Bool ?? standard.inspector)
        }
        self.panes = panes
    }

    private static func paneKey(_ mode: EditorMode, _ pane: String) -> String {
        "editor.pane.\(mode.rawValue).\(pane)"
    }

    private static func kindKey(_ kind: PresentationKind) -> String { kind == .song ? "song" : "content" }

    // MARK: - Chế độ

    func mode(for presentation: Presentation) -> EditorMode {
        if writingID == presentation.id { return .lyrics }
        return EditorLayout.mode(stored: storedModes[Self.kindKey(presentation.kind)], kind: presentation.kind)
    }

    func setMode(_ mode: EditorMode, for presentation: Presentation) {
        writingID = nil
        store(mode, kind: Self.kindKey(presentation.kind))
    }

    private func store(_ mode: EditorMode, kind: String) {
        storedModes[kind] = mode.rawValue
        defaults.set(mode.rawValue, forKey: "editor.mode.\(kind)")
    }

    /// Bộ `id` vừa được tạo.
    func startWriting(_ id: UUID) {
        writingID = id
        drawerOpen = false
    }

    /// Đổi sang bộ khác: bộ vừa tạo trước đó trở lại chế độ đã nhớ.
    func didOpen(_ id: UUID?) {
        if writingID != id { writingID = nil }
    }

    /// Cửa sổ cũ đang "Phóng to ô soạn" thì coi như đang ở Lời; loại đã có chế độ nhớ thì giữ.
    func adoptQuickWide() {
        for kind in [PresentationKind.song, .generic] where storedModes[Self.kindKey(kind)] == nil {
            store(EditorLayout.mode(stored: nil, kind: kind, migratingQuickWide: true), kind: Self.kindKey(kind))
        }
    }

    // MARK: - Khung

    /// Vào Soạn thảo: Thư viện tự hiện ở chế độ Lời (Phuoc 2026-12-20); ngăn trượt chỉ tự hiện khi chưa mở bộ nào.
    func didEnter(presentation: Presentation?) {
        startLibraryOpen = true
        guard let presentation else { return }
        let mode = mode(for: presentation)
        drawerOpen = EditorLayout.showsLibraryOnEntry(mode: mode, isDrawer: true, hasDocument: true)
        if EditorLayout.showsLibraryOnEntry(mode: mode, isDrawer: false, hasDocument: true) {
            setPane(mode) { $0.library = true }
        }
    }

    func isLibraryOpen(_ mode: EditorMode?) -> Bool {
        guard let mode else { return startLibraryOpen }
        return isNarrow ? drawerOpen : visibility(mode).library
    }

    func toggleLibrary(_ mode: EditorMode?) {
        guard let mode else {
            startLibraryOpen.toggle()
            return
        }
        if isNarrow {
            drawerOpen.toggle()
        } else {
            setPane(mode) { $0.library.toggle() }
        }
    }

    func closeDrawer() { drawerOpen = false }

    func isInspectorOpen(_ mode: EditorMode) -> Bool { visibility(mode).inspector }

    /// Gập, mở Thuộc tính. Trả `true` khi vừa mở lần đầu ở chế độ Lời: mở ở thẻ Bài.
    func toggleInspector(_ mode: EditorMode) -> Bool {
        setPane(mode) { $0.inspector.toggle() }
        guard mode == .lyrics, isInspectorOpen(mode), !openedInspectorInLyrics else { return false }
        openedInspectorInLyrics = true
        return true
    }

    private func visibility(_ mode: EditorMode) -> EditorLayout.PaneVisibility {
        panes[mode] ?? .standard(for: mode)
    }

    private func setPane(_ mode: EditorMode, _ change: (inout EditorLayout.PaneVisibility) -> Void) {
        var value = visibility(mode)
        change(&value)
        panes[mode] = value
        defaults.set(value.library, forKey: Self.paneKey(mode, "library"))
        defaults.set(value.inspector, forKey: Self.paneKey(mode, "inspector"))
    }
}

extension AppEnvironment {
    /// Chế độ của bộ đang soạn; `nil` khi chưa mở bộ nào.
    var editorMode: EditorMode? {
        editingPresentation.map { presentationEditing.layout.mode(for: $0) }
    }

    /// Đổi chế độ Lời / Thiết kế. Lời đang gõ dở được hợp nhất trước; trang đang chọn và bản nháp giữ nguyên.
    func setEditorMode(_ mode: EditorMode) {
        flushLyrics()
        guard let presentation = editingPresentation else { return }
        presentationEditing.layout.setMode(mode, for: presentation)
    }

    func toggleEditorInspector() {
        guard let mode = editorMode else { return }
        if presentationEditing.layout.toggleInspector(mode) {
            presentationEditing.inspectorTab = .presentation
        }
    }
}
