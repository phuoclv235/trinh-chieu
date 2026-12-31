import CoreModel
import SwiftUI
import UniformTypeIdentifiers

/// Thanh công cụ của cửa sổ Soạn thảo (mẫu `design/editor-modes.html`, T1.32 mục 3.2): về Điều khiển, hoàn tác, thêm
/// phần tử (chỉ ở Thiết kế); giữa là tên bài sửa tại chỗ, đèn lưu, nút Lời / Thiết kế; phải là "Mới" (nút tạo duy nhất,
/// gồm cả Nhập `⌘I`), hai nút gập khung, Lên màn.
struct EditorToolbarItems: View {
    @Binding var mode: WorkspaceMode
    @Environment(AppEnvironment.self) private var environment
    /// Kệ đang mở của khung Thư viện: tạo nội dung thì chuyển sang kệ Nội dung để thấy bộ mới.
    @AppStorage(EditorLibraryPane.shelfKey) private var shelfRaw = LibraryShelf.songs.rawValue

    var body: some View {
        let editing = environment.presentationEditing
        let editor = editing.editor
        let layout = editing.layout
        let editorMode = environment.editorMode
        HStack(spacing: 8) {
            Button {
                mode = .live
            } label: {
                Label {
                    Text("Điều khiển")
                } icon: {
                    Image(systemName: "chevron.left")
                }
            }
            .buttonStyle(ControlButtonStyle())
            .help(Text("Về màn Điều khiển trình chiếu (bản đang soạn đã tự lưu)"))
            ToolbarSeparator()
            IconButton(systemImage: "arrow.uturn.backward", label: "Undo", shortcutHint: "⌘Z") {
                environment.undoEditing()
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(editor?.canUndo != true)
            IconButton(systemImage: "arrow.uturn.forward", label: "Redo", shortcutHint: "⇧⌘Z") {
                environment.redoEditing()
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(editor?.canRedo != true)
            if editorMode == .design {
                ToolbarSeparator()
                AddElementButtons(compact: layout.isNarrow)
                    .disabled(environment.editingSlide == nil)
            }
        }
        .fixedSize()
        .padding(.leading, 12)
        Spacer(minLength: 8)
        HStack(spacing: 9) {
            if let presentation = environment.editingPresentation {
                EditorTitleField(presentation: presentation).id(presentation.id)
                PresentationKindChip(presentation: presentation).fixedSize()
                // Công tắc Live nằm ở dải nháp (mẫu T1.14 Phuoc duyệt 2026-12-16).
                SaveMeter(
                    savedAt: editing.savedAt, isHeld: editing.heldChanges != nil, heldAt: editing.heldAt,
                    compact: layout.isNarrow
                )
                .fixedSize()
                ToolbarSeparator()
            }
            EditorModeSwitch()
        }
        .layoutPriority(-1)
        Spacer(minLength: 8)
        HStack(spacing: 8) {
            Menu {
                Button("New song") { environment.createSong() }
                    .keyboardShortcut("n", modifiers: .command)
                Button("Blank presentation") { environment.createBlankPresentation() }
                Divider()
                Section(
                    String(localized: "Nội dung cho Chúa Nhật ")
                        + ContentKindStyle.dayMonth(ContentShelf.upcomingSunday(now: Date(), calendar: .current))
                ) {
                    ForEach([PresentationCategory.announcement, .sermon, .talk], id: \.self) { kind in
                        Button {
                            environment.createContent(category: kind)
                            shelfRaw = LibraryShelf.content.rawValue
                        } label: {
                            Label(ContentKindStyle.name(kind), systemImage: ContentKindStyle.symbol(kind))
                        }
                    }
                }
                Divider()
                ComposeAssistantOpenButton(presentationID: nil) {
                    Text("Bài hát mới từ văn bản…")
                }
                Button("Import…") { EditorImport.choose(environment) }
                    .keyboardShortcut("i", modifiers: .command)
                    .disabled(editing.isImporting)
            } label: {
                Label("New", systemImage: "plus")
            }
            .menuStyle(.button)
            .fixedSize()
            .menuHover()
            .help(Text("Tạo mới (⌘N) hoặc nhập tệp (⌘I)"))
            PaneToggles()
            Button {
                environment.goLiveFromEditor()
                mode = .live
            } label: {
                HStack(spacing: 6) {
                    Text("Go live")
                    KeyCap(keys: "⇧⌘↩", bare: true)
                }
            }
            // Có bản nháp thì "Áp dụng" ở dải nháp là nút chính duy nhất; "Lên màn" áp dụng rồi mới lên màn.
            .buttonStyle(ControlButtonStyle(kind: editing.heldChanges == nil ? .primary : .standard))
            .keyboardShortcut(.return, modifiers: [.command, .shift])
            .disabled(editor == nil || environment.show == nil)
            .help(Text("Show the selected slide on the main output"))
        }
        .fixedSize()
        // `⌘N`, `⌘I` cũng chạy khi menu "Mới" đang đóng; `⌘]` `⌘[` đổi lớp phần tử đang chọn.
        .background {
            ZStack {
                Button("New song") { environment.createSong() }
                    .keyboardShortcut("n", modifiers: .command)
                Button("Import…") { EditorImport.choose(environment) }
                    .keyboardShortcut("i", modifiers: .command)
                    .disabled(editing.isImporting)
                Button("Bring forward") {
                    if let id = editing.selectedElementID { environment.bringElementForward(id) }
                }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(editing.selectedElementID == nil)
                Button("Send backward") {
                    if let id = editing.selectedElementID { environment.sendElementBackward(id) }
                }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(editing.selectedElementID == nil)
            }
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
    }
}

/// Vạch mảnh ngăn các cụm nút.
private struct ToolbarSeparator: View {
    var body: some View {
        Rectangle().fill(Palette.lineStrong).frame(width: 1, height: 18).padding(.horizontal, 2)
            .accessibilityHidden(true)
    }
}

/// Tên bài ở giữa thanh công cụ: bấm vào là sửa tại chỗ. Return hay rời ô thì lưu thành một bước hoàn tác, Esc thì bỏ.
private struct EditorTitleField: View {
    let presentation: Presentation
    @Environment(AppEnvironment.self) private var environment
    /// Tên đang gõ; `nil` khi không sửa.
    @State private var draft: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        if draft != nil {
            TextField("Title", text: Binding(get: { draft ?? "" }, set: { draft = $0 }))
                .textFieldStyle(.plain)
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 8)
                .frame(minWidth: 120, idealWidth: 240, maxWidth: 280)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.accentLine, lineWidth: 1)
                )
                .focused($isFocused)
                .onAppear { isFocused = true }
                .onSubmit { commit() }
                .onExitCommand { draft = nil }
                .onChange(of: isFocused) { _, focused in
                    if !focused { commit() }
                }
        } else {
            Button {
                draft = presentation.title
            } label: {
                Text(verbatim: presentation.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hoverPlain)
            .frame(minWidth: 40)
            .help(Text(verbatim: presentation.title + "\n") + Text("Bấm để sửa tên"))
            .accessibilityLabel(Text(verbatim: presentation.title))
            .accessibilityHint(Text("Bấm để sửa tên"))
        }
    }

    private func commit() {
        guard let title = draft?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        draft = nil
        guard !title.isEmpty, title != presentation.title,
            environment.editingPresentation?.id == presentation.id
        else { return }
        environment.editPresentation(String(localized: "Đổi tên")) { $0.title = title }
    }
}

/// Nút hai đoạn "Lời | Thiết kế" (`⌥⌘T`); bộ Nội dung thì đoạn đầu ghi "Soạn nhanh".
private struct EditorModeSwitch: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let mode = environment.editorMode
        let isSong = environment.editingPresentation.map { $0.kind == .song } ?? true
        HStack(spacing: 0) {
            segment(isSong ? "Lời" : "Soạn nhanh", mode: .lyrics, selected: mode == .lyrics)
            Rectangle().fill(Palette.line).frame(width: 1)
            segment("Thiết kế", mode: .design, selected: mode == .design)
        }
        .toolbarCluster()
        .fixedSize()
        .disabled(mode == nil)
        .opacity(mode == nil ? 0.45 : 1)
        .background {
            Button("Đổi chế độ Lời, Thiết kế") {
                if let mode { environment.setEditorMode(mode.toggled) }
            }
            .keyboardShortcut("t", modifiers: [.option, .command])
            .disabled(mode == nil)
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
        .help(Text("Đổi chế độ Lời, Thiết kế") + Text(verbatim: " (⌥⌘T)"))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Chế độ soạn"))
    }

    private func segment(_ title: LocalizedStringKey, mode: EditorMode, selected: Bool) -> some View {
        Button {
            environment.setEditorMode(mode)
        } label: {
            Text(title)
                .font(Typography.bodyStrong)
                .foregroundStyle(selected ? Palette.accent : Palette.text)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(maxHeight: .infinity)
                .background(selected ? Palette.accentSoft : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Hai nút gập khung liền nhau: Thư viện (`⌃⌘S`), Thuộc tính (`⌃⌘I`); sáng khi khung đang mở. Thuộc tính không lấy
/// `⌥⌘I` vì phím đó mở Bảng Tình trạng ở mọi cửa sổ.
private struct PaneToggles: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let layout = environment.presentationEditing.layout
        let mode = environment.editorMode
        HStack(spacing: 0) {
            button("sidebar.left", label: "Đóng, mở khung Thư viện", hint: "⌃⌘S", isOn: layout.isLibraryOpen(mode)) {
                layout.toggleLibrary(mode)
            }
            .keyboardShortcut("s", modifiers: [.control, .command])
            Rectangle().fill(Palette.line).frame(width: 1)
            button(
                "sidebar.right", label: "Đóng, mở bảng Thuộc tính", hint: "⌃⌘I",
                isOn: mode.map { layout.isInspectorOpen($0) } ?? false
            ) {
                environment.toggleEditorInspector()
            }
            .keyboardShortcut("i", modifiers: [.control, .command])
            .disabled(mode == nil)
        }
        .toolbarCluster()
        .fixedSize()
    }

    private func button(
        _ systemImage: String, label: LocalizedStringKey, hint: String, isOn: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isOn ? Palette.accent : Palette.text2)
                .frame(width: Metrics.controlHeight)
                .frame(maxHeight: .infinity)
                .background(isOn ? Palette.accentSoft : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help(Text(label) + Text(verbatim: " (\(hint))"))
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension View {
    /// Khung chung của một cụm nút liền nhau trên thanh công cụ.
    fileprivate func toolbarCluster() -> some View {
        frame(height: Metrics.controlHeight)
            .background(Palette.bgRaised)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
    }
}

/// Nhóm "Thêm phần tử": Chữ (phím T trên khung vẽ), Ảnh và Video (từ thư viện Media hoặc chọn tệp), Hình.
/// Cửa sổ hẹp thì chỉ còn biểu tượng.
private struct AddElementButtons: View {
    let compact: Bool
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        HStack(spacing: 8) {
            Button {
                environment.addElement(.text)
            } label: {
                label("Text", systemImage: "textformat")
            }
            .buttonStyle(ControlButtonStyle())
            .help(Text("Add a text box") + Text(verbatim: " (T)"))
            mediaMenu(.image, title: "Image", systemImage: "photo", help: "Add an image from Media or drop a file")
            mediaMenu(.video, title: "Video", systemImage: "film", help: "Add a video")
            Button {
                environment.addElement(.rectangle)
            } label: {
                label("Shape", systemImage: "rectangle")
            }
            .buttonStyle(ControlButtonStyle())
            .help(Text("Add a rectangle"))
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Add element"))
    }

    @ViewBuilder private func label(_ title: LocalizedStringKey, systemImage: String) -> some View {
        if compact {
            Image(systemName: systemImage).accessibilityLabel(Text(title))
        } else {
            Label(title, systemImage: systemImage)
        }
    }

    private func mediaMenu(
        _ kind: MediaKind, title: LocalizedStringKey, systemImage: String, help: LocalizedStringKey
    ) -> some View {
        Menu {
            Button("Choose file…") { chooseFile(kind) }
            let items = environment.libraryMedia(kind)
            if !items.isEmpty {
                Divider()
                ForEach(items.prefix(20), id: \.id) { info in
                    Button {
                        environment.addElement(kind == .image ? .image(info.id) : .video(info.id))
                    } label: {
                        Text(verbatim: info.originalName)
                    }
                }
            }
        } label: {
            label(title, systemImage: systemImage)
        }
        .menuStyle(.button)
        .fixedSize()
        .menuHover()
        .help(Text(help))
    }

    private func chooseFile(_ kind: MediaKind) {
        let urls = FilePicker.files(
            message: String(localized: "Choose files to place on the slide"), prompt: String(localized: "Add"),
            types: kind == .image ? [.image] : [.movie])
        guard !urls.isEmpty else { return }
        Task { await environment.addMediaElements(from: urls, at: nil) }
    }
}

/// "Đã lưu 9:41": thư viện ghi đĩa sau 1 giây mỗi lần sửa. Cửa sổ hẹp thì chỉ còn đèn, giờ nằm ở chú giải.
private struct SaveMeter: View {
    let savedAt: Date?
    let isHeld: Bool
    let heldAt: Date?
    let compact: Bool

    var body: some View {
        HStack(spacing: 7) {
            Lamp(style: isHeld ? .idle : .steady(Palette.ok))
            if !compact {
                Text(verbatim: text).lineLimit(1)
            }
        }
        .font(Typography.numberSmall)
        .foregroundStyle(Palette.text2)
        .help(Text(verbatim: text))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text))
    }

    private var text: String {
        if isHeld {
            return heldAt.map { UIText.s("Bản nháp lúc %@", Self.time($0)) } ?? String(localized: "Bản nháp")
        }
        return savedAt.map { String(format: String(localized: "Saved %@"), Self.time($0)) }
            ?? String(localized: "Saved")
    }

    private static func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Locale(identifier: "vi_VN")))
    }
}
