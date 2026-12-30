import CoreModel
import SwiftUI
import UniformTypeIdentifiers

/// Phần thanh công cụ của chế độ Soạn thảo (mẫu `design/editor.html`): hoàn tác, làm lại, tạo mới, trạng thái lưu,
/// thêm phần tử (Chữ, Ảnh, Video, Hình), Lên màn. "Mới" là nút tạo duy nhất của cửa sổ, gồm cả Nhập (`⌘I`).
struct EditorToolbarItems: View {
    @Binding var mode: WorkspaceMode
    @Environment(AppEnvironment.self) private var environment
    /// Khung Thư viện trong trình soạn (T1.26), chung với `EditorWorkspace`.
    @AppStorage(EditorLibraryPane.openKey) private var libraryOpen = false
    /// Kệ đang mở của khung Thư viện: tạo nội dung thì chuyển sang kệ Nội dung để thấy bộ mới.
    @AppStorage(EditorLibraryPane.shelfKey) private var shelfRaw = LibraryShelf.songs.rawValue

    var body: some View {
        let editing = environment.presentationEditing
        let editor = editing.editor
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
            IconButton(
                systemImage: "sidebar.left", label: "Đóng, mở khung Thư viện", shortcutHint: "⌃⌘S",
                isOn: libraryOpen
            ) {
                libraryOpen.toggle()
            }
            .keyboardShortcut("s", modifiers: [.control, .command])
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
        }
        .padding(.leading, 12)
        Spacer(minLength: 12)
        AddElementButtons()
            .disabled(environment.editingSlide == nil)
        Spacer(minLength: 12)
        HStack(spacing: 8) {
            // Công tắc Live nằm ở dải nháp (mẫu T1.14 Phuoc duyệt 2026-12-16).
            SaveMeter(
                savedAt: editing.savedAt, isOpen: editor != nil, isHeld: editing.heldChanges != nil,
                heldAt: editing.heldAt)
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
            .help(Text("Tạo mới (⌘N) hoặc nhập tệp (⌘I)"))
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

/// Nhóm "Thêm phần tử": Chữ (phím T trên khung vẽ), Ảnh và Video (từ thư viện Media hoặc chọn tệp), Hình.
private struct AddElementButtons: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        HStack(spacing: 8) {
            Button {
                environment.addElement(.text)
            } label: {
                Label("Text", systemImage: "textformat")
            }
            .buttonStyle(ControlButtonStyle())
            .help(Text("Add a text box") + Text(verbatim: " (T)"))
            mediaMenu(.image, title: "Image", systemImage: "photo", help: "Add an image from Media or drop a file")
            mediaMenu(.video, title: "Video", systemImage: "film", help: "Add a video")
            Button {
                environment.addElement(.rectangle)
            } label: {
                Label("Shape", systemImage: "rectangle")
            }
            .buttonStyle(ControlButtonStyle())
            .help(Text("Add a rectangle"))
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Add element"))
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
            Label(title, systemImage: systemImage)
        }
        .menuStyle(.button)
        .fixedSize()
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

/// "Đã lưu 9:41": thư viện ghi đĩa sau 1 giây mỗi lần sửa.
private struct SaveMeter: View {
    let savedAt: Date?
    let isOpen: Bool
    var isHeld = false
    var heldAt: Date?

    var body: some View {
        if isOpen && isHeld {
            HStack(spacing: 8) {
                Lamp(style: .idle)
                Text(
                    verbatim: heldAt.map { UIText.s("Bản nháp lúc %@", Self.time($0)) }
                        ?? String(localized: "Bản nháp"))
            }
            .font(Typography.numberSmall)
            .foregroundStyle(Palette.text2)
            .padding(.horizontal, 10)
            .frame(height: Metrics.controlHeight)
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
            .accessibilityElement(children: .combine)
        } else if isOpen {
            HStack(spacing: 8) {
                Lamp(style: .steady(Palette.ok))
                if let savedAt {
                    Text(verbatim: String(format: String(localized: "Saved %@"), Self.time(savedAt)))
                } else {
                    Text("Saved")
                }
            }
            .font(Typography.numberSmall)
            .foregroundStyle(Palette.text2)
            .padding(.horizontal, 10)
            .frame(height: Metrics.controlHeight)
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
            .accessibilityElement(children: .combine)
        }
    }

    private static func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Locale(identifier: "vi_VN")))
    }
}
