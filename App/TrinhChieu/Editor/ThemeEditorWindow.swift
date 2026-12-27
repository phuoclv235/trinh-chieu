import AppKit
import CoreModel
import LibraryStore
import SwiftUI

/// Cửa sổ Sửa mẫu (mẫu `design/theme-edit.html` trạng thái `edit*`, `save*`, `cancel`, Phuoc duyệt 2026-12-20):
/// trái là Trang thử, giữa là khung vẽ có ba ô mẫu (kéo để dời, kéo góc đổi cỡ), phải là thẻ Chữ, Nền, Chia trang.
///
/// Mọi chỉnh sửa nằm ở bản soạn trong bộ nhớ (có hoàn tác); màn LED và các bài không đổi cho tới khi bấm
/// "Lưu mẫu" (hỏi lại vì đổi cho mọi bài dùng mẫu). "Lưu thành mẫu mới…" giữ mẫu gốc, tạo mẫu mới. "Huỷ" bỏ thay
/// đổi (hỏi lại nếu có). Mở bằng `ThemeEditorWindow.open(_:openWindow:)`.
struct ThemeEditorWindow: View {
    static let windowID = "theme-editor"
    /// Mẫu cần mở (UUID dạng chuỗi): nơi gọi đặt khoá này rồi mở cửa sổ.
    static let selectionKey = "themeEditor.requestedTheme"

    /// Mở cửa sổ Sửa mẫu với mẫu `id`.
    @MainActor static func open(_ id: UUID, openWindow: OpenWindowAction) {
        UserDefaults.standard.set(id.uuidString, forKey: selectionKey)
        openWindow(id: windowID)
    }

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismissWindow) private var dismissWindow
    @AppStorage(ThemeEditorWindow.selectionKey) private var requestedID = ""

    @State private var editor: DocumentEditor<Theme>?
    /// Bản thư viện lúc mở hoặc lưu gần nhất.
    @State private var saved: Theme?
    @State private var sample: ThemeSample = .lyricsShort
    /// Chữ đã gõ tại chỗ trên trang thử (chỉ trong cửa sổ này).
    @State private var sampleTexts: [ThemeSample: [ThemeSlotKind: String]] = [:]
    @State private var slot: ThemeSlotKind = .body
    @State private var tab: ThemeEditorTab = .text
    /// Khung ô đang kéo, chưa thả tay: chỉ để dựng thử.
    @State private var draft: (slot: ThemeSlotKind, rect: PixelRect)?
    @State private var image: CGImage?
    @State private var pending: Pending?
    @State private var newName = ""
    @State private var errorText: String?

    private enum Pending: Identifiable {
        case save
        case saveAsNew
        case discard
        /// Bản soạn đang có thay đổi mà có yêu cầu mở mẫu khác.
        case switchTo(UUID)

        var id: String {
            switch self {
            case .save: return "save"
            case .saveAsNew: return "saveAsNew"
            case .discard: return "discard"
            case .switchTo(let id): return "switch-\(id)"
            }
        }
    }

    private var theme: Theme? { editor?.document }
    private var isDirty: Bool {
        guard let theme, let saved else { return false }
        return theme != saved
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if let theme {
                HStack(spacing: 0) {
                    sampleList(theme)
                        .frame(width: 248)
                    Divider()
                    VStack(spacing: 0) {
                        modeBar(theme)
                        stage(theme)
                    }
                    .frame(maxWidth: .infinity)
                    .background(Palette.bgStage)
                    Divider()
                    ThemeEditorInspector(theme: theme, tab: $tab, slot: $slot) { name, key, change in
                        editor?.apply(change, actionName: name, coalescingKey: key)
                    }
                    .frame(width: 300)
                }
            } else {
                Text("Mẫu này không còn trong thư viện.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.text3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 1100, minHeight: 640)
        .background(Palette.bgPanel)
        .background {
            // Nút đỏ và ⌘W cũng hỏi như nút Huỷ khi còn thay đổi chưa lưu (dò lỗi 25/12, E14).
            WindowCloseGuard(shouldClose: { !isDirty }, onBlocked: { pending = .discard })
        }
        .onAppear { load(requested: requestedID) }
        .onChange(of: requestedID) { _, newValue in load(requested: newValue) }
        .onExitCommand { cancel() }
        .alert(alertTitle, isPresented: isPresentingAlert, presenting: pending) { action in
            alertButtons(action)
        } message: { action in
            Text(verbatim: alertMessage(action))
        }
    }

    // MARK: - Thanh công cụ

    private var toolbar: some View {
        HStack(spacing: 8) {
            Text(verbatim: UIText.s("Sửa mẫu: %@", theme?.name ?? ""))
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .padding(.leading, 16)
            HStack(spacing: 4) {
                Button {
                    // E17: đang gõ trong ô chữ thì ⌘Z hoàn tác chữ đang gõ, không hoàn tác thay đổi của mẫu.
                    if !TextFieldUndo.perform(redo: false) { editor?.undo() }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!(editor?.canUndo ?? false))
                .help(Text("Hoàn tác ⌘Z"))
                Button {
                    if !TextFieldUndo.perform(redo: true) { editor?.redo() }
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!(editor?.canRedo ?? false))
                .help(Text("Làm lại ⇧⌘Z"))
            }
            // Menu Sửa (đề xuất 57): cùng ngăn với hai nút này.
            .focusedSceneValue(
                \.undoMenu,
                UndoMenuTarget(
                    undoName: editor?.undoActionName, redoName: editor?.redoActionName,
                    canUndo: editor?.canUndo ?? false, canRedo: editor?.canRedo ?? false
                ) { redo in
                    if redo { editor?.redo() } else { editor?.undo() }
                })
            Spacer()
            if let errorText {
                Text(verbatim: errorText).font(Typography.caption).foregroundStyle(Palette.danger).lineLimit(1)
            }
            Button {
                cancel()
            } label: {
                Text("Huỷ")
            }
            .buttonStyle(ControlButtonStyle())
            .help(Text("Bỏ thay đổi và đóng (Esc)"))
            Button {
                newName = "\(theme?.name ?? "Mẫu") (mới)"
                pending = .saveAsNew
            } label: {
                Text("Lưu thành mẫu mới…")
            }
            .buttonStyle(ControlButtonStyle())
            .disabled(theme == nil)
            Button {
                pending = .save
            } label: {
                Text("Lưu mẫu")
            }
            .buttonStyle(ControlButtonStyle(kind: .primary))
            .keyboardShortcut("s", modifiers: .command)
            .disabled(!isDirty)
            .help(Text("Lưu mẫu ⌘S"))
        }
        .padding(.trailing, 12)
        .frame(height: Metrics.toolbarHeight)
        .background(Palette.bgPanel)
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// Dải "Đang sửa mẫu": số bài dùng mẫu, mặc định, thay đổi chưa lưu; LED không đổi khi đang sửa.
    private func modeBar(_ theme: Theme) -> some View {
        HStack(spacing: 12) {
            Text("Đang sửa mẫu")
                .font(Typography.controlStrong)
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .strokeBorder(Palette.text3, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
            Text(verbatim: summary(theme))
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
            Spacer()
            Text("Màn LED không đổi khi đang sửa")
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
        }
        .padding(.horizontal, 20)
        .frame(height: 40)
        .background(Palette.bgPanel)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func summary(_ theme: Theme) -> String {
        guard let library = environment.library else { return "" }
        let usage = library.themeUsage(theme.id)
        var parts = [UIText.s("%@ bài dùng mẫu này", "\(usage.presentationTotal)")]
        if library.info.defaultThemeID == theme.id { parts.append("mặc định cho Bài hát") }
        if library.info.defaultScriptureThemeID == theme.id { parts.append("mặc định cho Kinh Thánh") }
        parts.append(isDirty ? "có thay đổi chưa lưu" : "chưa có thay đổi")
        return parts.joined(separator: " · ")
    }

    // MARK: - Trang thử

    private func sampleList(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Trang thử").font(Typography.controlStrong).foregroundStyle(Palette.text2)
                Spacer()
                Text(verbatim: "\(ThemeSample.allCases.count)").font(Typography.caption).foregroundStyle(Palette.text3)
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
            .overlay(alignment: .bottom) { Hairline() }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(ThemeSample.allCases) { item in
                        sampleRow(item)
                    }
                }
            }
            Text("Trang thử chỉ để xem mẫu. Không bài nào bị sửa ở đây.")
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                .overlay(alignment: .top) { Hairline() }
        }
        .background(Palette.bgPanel)
    }

    private func sampleRow(_ item: ThemeSample) -> some View {
        let selected = item == sample
        return Button {
            sample = item
            if item.isScripture, slot == .title { slot = .body }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.title).font(Typography.controlStrong).foregroundStyle(Palette.text)
                Text(verbatim: item.subtitle).font(Typography.caption).foregroundStyle(Palette.text3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .padding(.leading, 16)
            .background(selected ? Palette.bgRaised : Color.clear)
            .overlay(alignment: .leading) {
                if selected { Rectangle().fill(Palette.text).frame(width: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Khung vẽ

    private func stage(_ theme: Theme) -> some View {
        let texts = sampleTexts[sample] ?? [:]
        let preview = previewTheme(theme)
        return GeometryReader { proxy in
            let size = fitted(canvas: theme.canvasSize, in: proxy.size)
            CanvasView(
                slide: sample.canvasSlide(theme: theme, texts: texts), theme: theme, image: image,
                selectedElementID: ThemeSample.elementIDs[slot], callbacks: callbacks
            )
            .frame(width: size.width, height: size.height)
            .overlay(Rectangle().strokeBorder(Palette.lineStrong, lineWidth: 1).allowsHitTesting(false))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: PreviewKey(theme: preview, sample: sample, texts: texts, width: Int(size.width))) {
                await render(theme: preview, texts: texts, width: size.width, live: draft != nil)
            }
        }
        .padding(EdgeInsets(top: 24, leading: 32, bottom: 20, trailing: 32))
        .overlay(alignment: .bottom) {
            Text("Kéo ô để dời, kéo góc để đổi cỡ · giữ ⇧ để giữ tỉ lệ")
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .padding(.bottom, 2)
        }
    }

    /// Mẫu để dựng thử: bản soạn, thay khung ô đang kéo nếu có.
    private func previewTheme(_ theme: Theme) -> Theme {
        var preview = theme
        if let draft { preview.slots[draft.slot].frame = draft.rect }
        return preview
    }

    private var callbacks: CanvasView.Callbacks {
        CanvasView.Callbacks(
            select: { id in
                if let id, let kind = ThemeSample.slot(ofElement: id) { slot = kind }
            },
            commitFrame: { id, rect, coalescing in
                draft = nil
                guard let kind = ThemeSample.slot(ofElement: id) else { return }
                editor?.apply(
                    { $0.slots[kind].frame = rect }, actionName: String(localized: "Dời ô mẫu"),
                    coalescingKey: coalescing.map { "\(kind.rawValue).\($0)" })
            },
            previewFrame: { id, rect in
                guard let kind = ThemeSample.slot(ofElement: id) else { return }
                draft = rect.map { (kind, $0) }
            },
            commitText: { id, text in
                guard let kind = ThemeSample.slot(ofElement: id) else { return }
                sampleTexts[sample, default: [:]][kind] = text
            },
            editingText: { _ in },
            splitAtLine: { _ in },
            delete: { _ in },
            bringForward: { _ in },
            sendBackward: { _ in },
            detach: { _ in },
            dropFiles: { _, _ in },
            addText: {})
    }

    private func fitted(canvas: PixelSize, in available: CGSize) -> CGSize {
        let width = CGFloat(canvas.width)
        let height = CGFloat(canvas.height)
        guard width > 0, height > 0, available.width > 0, available.height > 0 else { return .zero }
        let scale = min(available.width / width, available.height / height)
        return CGSize(width: (width * scale).rounded(), height: (height * scale).rounded())
    }

    /// Dựng trang thử bằng mẫu đang soạn, có hoãn 50 ms (trừ khi đang kéo). Dựng hỏng thì để khung đen.
    private func render(theme: Theme, texts: [ThemeSlotKind: String], width: CGFloat, live: Bool) async {
        guard width > 0, let base = environment.content else {
            image = nil
            return
        }
        if !live {
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return }
        }
        let presentation = sample.presentation(theme: theme, texts: texts)
        let provider = EditorContentProvider(base: base, presentation: presentation, themeOverride: theme)
        guard let slide = provider.sequence.slides.first?.slide else {
            image = nil
            return
        }
        let canvas = theme.canvasSize
        let shown = Double(width)
        let scale = min(2, canvas.width / max(1, shown))
        let pixelWidth = (shown * max(1, scale)).rounded()
        let pixelHeight = (pixelWidth * canvas.height / canvas.width).rounded()
        let rendered = await environment.thumbnails.renderLarge(
            slide, at: 0, in: provider.sequence, provider: provider,
            size: PixelSize(width: pixelWidth, height: pixelHeight))
        guard !Task.isCancelled || live else { return }
        image = rendered
    }

    // MARK: - Mở, lưu, huỷ

    private func load(requested: String) {
        guard let id = UUID(uuidString: requested) else { return }
        if let theme, theme.id == id { return }
        if isDirty {
            pending = .switchTo(id)
            return
        }
        open(id)
    }

    private func open(_ id: UUID) {
        guard let theme = environment.library?.themes[id] else {
            editor = nil
            saved = nil
            return
        }
        saved = theme
        draft = nil
        errorText = nil
        if let editor {
            editor.reset(to: theme)
        } else {
            editor = DocumentEditor(document: theme)
        }
    }

    private func save() {
        guard var theme, let library = environment.library else { return }
        // E18: cửa sổ giữ bản chụp lúc mở. Mẫu đã bị xoá ở nơi khác thì không lặng lẽ tạo lại; tên đổi ở Cài đặt (bạn
        // chưa đổi tên trong cửa sổ này) thì giữ tên mới.
        guard let stored = library.themes[theme.id] else {
            errorText = String(localized: "Mẫu này đã bị xoá ở nơi khác. Bấm “Lưu thành mẫu mới” để giữ thay đổi.")
            return
        }
        if let saved, saved.name == theme.name, stored.name != saved.name {
            theme.name = stored.name
            let name = stored.name
            editor?.apply({ $0.name = name }, actionName: String(localized: "Đổi tên mẫu"))
        }
        library.save(theme)
        saved = theme
        errorText = nil
    }

    private func saveAsNew() {
        guard var theme, let library = environment.library else { return }
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        theme.id = UUID()
        theme.name = name.isEmpty ? UIText.s("%@ (mới)", "\(theme.name)") : name
        library.save(theme)
        // Mẫu gốc giữ nguyên; cửa sổ chuyển sang mẫu mới.
        saved = theme
        editor?.reset(to: theme)
        requestedID = theme.id.uuidString
    }

    private func cancel() {
        if isDirty {
            pending = .discard
        } else {
            dismissWindow(id: Self.windowID)
        }
    }

    // MARK: - Hộp hỏi

    private var isPresentingAlert: Binding<Bool> {
        Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
    }

    private var alertTitle: Text {
        switch pending {
        case .save: return Text(verbatim: UIText.s("Lưu mẫu “%@”?", theme?.name ?? ""))
        case .saveAsNew: return Text("Lưu thành mẫu mới")
        case .discard: return Text("Bỏ các thay đổi chưa lưu?")
        case .switchTo: return Text("Mở mẫu khác khi còn thay đổi chưa lưu?")
        case nil: return Text(verbatim: "")
        }
    }

    private func alertMessage(_ action: Pending) -> String {
        switch action {
        case .save:
            guard let theme, let library = environment.library else { return "" }
            let usage = library.themeUsage(theme.id)
            if library.isDefaultTheme(theme.id) {
                return UIText.s(
                    """
                    Thay đổi áp cho %@ bài đang dùng mẫu này và mọi bài, đoạn Kinh Thánh mới dùng mẫu mặc định. \
                    Trang đang lên màn đổi theo ngay.
                    """,
                    "\(usage.presentationTotal)")
            }
            return UIText.s(
                "Thay đổi áp cho %@ bài đang dùng mẫu này. Trang đang lên màn đổi theo ngay.",
                "\(usage.presentationTotal)")
        case .saveAsNew:
            return "Mẫu \"\(saved?.name ?? "")\" giữ nguyên. Đặt tên cho mẫu mới:"
        case .discard:
            return String(localized: "Mẫu giữ như lần lưu gần nhất.")
        case .switchTo:
            return "Thay đổi của mẫu \"\(theme?.name ?? "")\" sẽ bị bỏ."
        }
    }

    @ViewBuilder private func alertButtons(_ action: Pending) -> some View {
        switch action {
        case .save:
            Button {
                save()
            } label: {
                Text("Lưu mẫu")
            }
            .keyboardShortcut(.defaultAction)
            Button(role: .cancel) {
            } label: {
                Text("Huỷ")
            }
        case .saveAsNew:
            TextField(text: $newName) { Text("Tên mẫu") }
            Button {
                saveAsNew()
            } label: {
                Text("Lưu mẫu mới")
            }
            .keyboardShortcut(.defaultAction)
            Button(role: .cancel) {
            } label: {
                Text("Huỷ")
            }
        case .discard:
            Button(role: .destructive) {
                if let saved { editor?.reset(to: saved) }
                dismissWindow(id: Self.windowID)
            } label: {
                Text("Bỏ thay đổi")
            }
            Button(role: .cancel) {
            } label: {
                Text("Sửa tiếp")
            }
        case .switchTo(let id):
            Button(role: .destructive) {
                open(id)
            } label: {
                Text("Bỏ thay đổi và mở")
            }
            Button(role: .cancel) {
                // Giữ mẫu đang sửa: trả khoá về mẫu hiện tại để lần yêu cầu sau vẫn nhận ra.
                if let theme { requestedID = theme.id.uuidString }
            } label: {
                Text("Sửa tiếp")
            }
        }
    }
}

/// Khoá dựng lại ảnh trang thử.
private struct PreviewKey: Hashable {
    let theme: Theme
    let sample: ThemeSample
    let texts: [ThemeSlotKind: String]
    let width: Int
}

/// ⌘Z của nút Hoàn tác chặn mất ⌘Z của ô chữ: đang gõ trong ô chữ thì chuyển cho bộ hoàn tác của ô đó (E17).
@MainActor enum TextFieldUndo {
    /// Hoàn tác (hoặc làm lại) trong ô chữ đang gõ; trả `false` khi không có ô chữ nào đang gõ hay ô không còn gì để
    /// hoàn tác.
    static func perform(redo: Bool) -> Bool {
        guard let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.isEditable,
            let manager = text.undoManager
        else { return false }
        if redo {
            guard manager.canRedo else { return false }
            manager.redo()
        } else {
            guard manager.canUndo else { return false }
            manager.undo()
        }
        return true
    }
}
