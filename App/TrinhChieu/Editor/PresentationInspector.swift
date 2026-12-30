import CoreModel
import LibraryStore
import SwiftUI

/// Cột phải của trình soạn: bốn thẻ thuộc tính (mẫu `design/editor.html`, `.insp`): Chữ, Bố cục, Nền trang, Bộ trình
/// chiếu. Thẻ Chữ và Bố cục làm việc với phần tử đang chọn trên khung vẽ, thẻ Nền trang với trang đang chọn.
struct PresentationInspector: View {
    let presentation: Presentation
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        @Bindable var editing = environment.presentationEditing
        VStack(spacing: 0) {
            InspectorTabs(selection: $editing.inspectorTab)
            ScrollView {
                Group {
                    switch editing.inspectorTab {
                    case .text: TextInspector()
                    case .layout: LayoutInspector()
                    case .background: BackgroundInspector()
                    case .presentation: PresentationFields(presentation: presentation).id(presentation.id)
                    }
                }
                .padding(16)
            }
        }
    }
}

/// Hàng thẻ (`.tabs`): thẻ đang mở chữ đậm, vạch cam đất 2 px ở đáy.
private struct InspectorTabs: View {
    @Binding var selection: InspectorTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(InspectorTab.allCases, id: \.self) { tab in
                let selected = tab == selection
                Button {
                    selection = tab
                } label: {
                    Text(title(tab))
                        .font(selected ? Typography.controlStrong : Typography.control)
                        .foregroundStyle(selected ? Palette.text : Palette.text2)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .frame(maxHeight: .infinity)
                        .overlay(alignment: .bottom) {
                            if selected { Rectangle().fill(Palette.accent).frame(height: 2) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .frame(height: 40)
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Property groups"))
    }

    private func title(_ tab: InspectorTab) -> LocalizedStringKey {
        switch tab {
        case .text: return "Text"
        case .layout: return "Layout"
        case .background: return "Slide background"
        case .presentation: return "Presentation"
        }
    }
}

/// Các trường của tab "Bộ trình chiếu": tiêu đề, loại, số, sách thánh ca, tác giả, bản quyền, tông, thẻ, mẫu.
private struct PresentationFields: View {
    let presentation: Presentation
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            field("Title") {
                TextField("Title", text: binding(\.title, key: "title"))
            }
            field("Type") {
                Picker("Type", selection: kindBinding) {
                    Text("Song").tag(PresentationKind.song)
                    Text("Presentation").tag(PresentationKind.generic)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if presentation.kind == .generic {
                // Kệ Nội dung (T1.26): loại quyết định biểu tượng và chỗ trong Thư viện; Giữ lâu dài không bị Dọn.
                field("Loại nội dung") {
                    Picker("Loại nội dung", selection: categoryBinding) {
                        ForEach([PresentationCategory.announcement, .sermon, .talk], id: \.self) { kind in
                            Text(verbatim: ContentKindStyle.name(kind)).tag(PresentationCategory?.some(kind))
                        }
                        Text("Khác").tag(PresentationCategory?.none)
                    }
                    .labelsHidden()
                }
                Toggle(isOn: pinnedBinding) {
                    Text("Giữ lâu dài")
                }
                .toggleStyle(.checkbox)
                .help(Text("Không bị Dọn, luôn ở nhóm Giữ lâu dài"))
            }
            if presentation.kind == .song {
                HStack(spacing: 8) {
                    field("Number") {
                        TextField("Number", text: songBinding(\.number, key: "number"))
                    }
                    field("Key") {
                        TextField("Key", text: songBinding(\.key, key: "key"))
                    }
                }
                field("Hymnal") {
                    TextField("Hymnal", text: songBinding(\.hymnal, key: "hymnal"))
                }
                field("Authors") {
                    ListField(value: presentation.song?.authors ?? []) { authors in
                        edit("authors") { presentation in
                            var song = presentation.song ?? SongInfo()
                            song.authors = authors
                            presentation.song = song
                        }
                    }
                }
                field("Copyright") {
                    TextField("Copyright", text: songBinding(\.copyright, key: "copyright"))
                }
            }
            field("Tags") {
                ListField(value: presentation.tags) { tags in edit("tags") { $0.tags = tags } }
            }
            field("Theme") {
                Picker("Theme", selection: themeBinding) {
                    Text("Library default").tag(UUID?.none)
                    ForEach(themes) { theme in
                        Text(verbatim: theme.name).tag(UUID?.some(theme.id))
                    }
                }
                .labelsHidden()
                themeActions
            }
            // Nhịp trang (TA.6 PR 3): chỉ cho bộ đã lưu vào thư viện (nhịp gắn với mã bộ trình chiếu).
            if environment.library?.presentations[presentation.id] != nil {
                Hairline()
                PageTimingSection(presentation: presentation)
            }
        }
        .textFieldStyle(.roundedBorder)
        .font(Typography.body)
    }

    /// "Sửa mẫu…", "Mẫu mới…" (mẫu `design/theme-edit.html` trạng thái `entry`): mở cửa sổ Sửa mẫu.
    @ViewBuilder private var themeActions: some View {
        let themeID = presentation.themeID ?? environment.library?.info.defaultThemeID
        let usage = themeID.flatMap { environment.library?.themeUsage($0).presentationTotal } ?? 0
        HStack(spacing: 6) {
            Button {
                if let themeID { ThemeEditorWindow.open(themeID, openWindow: openWindow) }
            } label: {
                Text("Sửa mẫu…").frame(maxWidth: .infinity)
            }
            .disabled(themeID == nil)
            Button {
                newThemeFromPresentation(themeID)
            } label: {
                Text("Mẫu mới…").frame(maxWidth: .infinity)
            }
            .disabled(themeID == nil)
        }
        .buttonStyle(ControlButtonStyle(small: true))
        Text(
            verbatim:
                UIText.s(
                    "Sửa mẫu đổi cho cả %@ bài dùng mẫu này. \"Mẫu mới\" lấy kiểu chữ và nền của bài này làm mẫu.",
                    "\(usage)")
        )
        .font(Typography.caption)
        .foregroundStyle(Palette.text3)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Nhân bản mẫu của bài, lấy kiểu chữ ô Lời và nền của trang đầu có chữ làm mẫu mới, rồi mở cửa sổ Sửa mẫu.
    private func newThemeFromPresentation(_ themeID: UUID?) {
        guard let themeID, let library = environment.library,
            var theme = library.duplicateTheme(themeID, name: presentation.title)
        else { return }
        let slides = presentation.groups.flatMap(\.slides)
        if let slide = slides.first(where: { slide in
            slide.elements.contains { if case .text = $0 { return true } else { return false } }
        }) {
            for case .text(let text) in slide.elements where (text.slot ?? .body) == .body {
                theme.slots.body.style = text.resolvedStyle(in: theme)
                break
            }
            if slide.background.kind != .none { theme.background = slide.background }
            library.save(theme)
        }
        ThemeEditorWindow.open(theme.id, openWindow: openWindow)
    }

    private var themes: [Theme] {
        (environment.library?.themes.values.map { $0 } ?? []).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func field<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Typography.caption).foregroundStyle(Palette.text2)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Ràng buộc: mỗi lần gõ là một thay đổi, các lần gõ liền nhau gộp thành một bước hoàn tác.

    private func edit(_ key: String, _ change: @escaping (inout Presentation) -> Void) {
        environment.editPresentation(String(localized: "Edit presentation info"), coalescingKey: "info.\(key)", change)
    }

    private func binding(_ path: WritableKeyPath<Presentation, String>, key: String) -> Binding<String> {
        Binding(
            get: { presentation[keyPath: path] },
            set: { value in edit(key) { $0[keyPath: path] = value } })
    }

    private func songBinding(_ path: WritableKeyPath<SongInfo, String?>, key: String) -> Binding<String> {
        Binding(
            get: { presentation.song?[keyPath: path] ?? "" },
            set: { value in
                edit(key) { presentation in
                    var song = presentation.song ?? SongInfo()
                    song[keyPath: path] = value.isEmpty ? nil : value
                    presentation.song = song
                }
            })
    }

    private var kindBinding: Binding<PresentationKind> {
        Binding(
            get: { presentation.kind },
            set: { kind in
                environment.editPresentationNow(String(localized: "Edit presentation info")) { presentation in
                    if kind == .song {
                        // Bỏ Loại nội dung và Giữ lâu dài, như "Chuyển thành Bài hát…" (T1.26).
                        presentation.convertToSong()
                    } else {
                        presentation.kind = kind
                    }
                }
            })
    }

    private var categoryBinding: Binding<PresentationCategory?> {
        Binding(
            get: { ContentClassifier.classify(presentation).category },
            set: { category in
                environment.editPresentationNow(String(localized: "Edit presentation info")) {
                    $0.setCategory(category)
                }
            })
    }

    private var pinnedBinding: Binding<Bool> {
        Binding(
            get: { presentation.pinned },
            set: { pinned in
                environment.editPresentationNow(String(localized: "Edit presentation info")) { $0.pinned = pinned }
            })
    }

    private var themeBinding: Binding<UUID?> {
        Binding(
            get: { presentation.themeID },
            set: { id in edit("theme") { $0.themeID = id } })
    }
}

/// Ô danh sách cách nhau bằng dấu phẩy (tác giả, thẻ): gõ tự do, lưu khi nhấn Return hoặc rời ô.
private struct ListField: View {
    let value: [String]
    let onCommit: ([String]) -> Void
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Separate with commas", text: $draft)
            .focused($isFocused)
            .onSubmit { commit() }
            .onChange(of: isFocused) { _, focused in
                if !focused { commit() }
            }
            .onAppear { draft = value.joined(separator: ", ") }
            .onChange(of: value) { _, newValue in
                // Giá trị đổi từ ngoài (đổi bài, Hoàn tác) khi ô còn con trỏ: bỏ chữ nháp, không ghi nháp cũ vào bài
                // mới (dò lỗi 25/12, E3).
                draft = newValue.joined(separator: ", ")
            }
    }

    private func commit() {
        let items = draft.split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if items != value { onCommit(items) }
    }
}
