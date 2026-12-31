import CoreModel
import LibraryStore
import SwiftUI

/// Cột phải của trình soạn: ba thẻ thuộc tính theo phạm vi (mẫu `design/editor-modes.html`, T1.32): Phần tử đang chọn
/// trên khung vẽ, Trang đang chọn, cả Bài (bộ Nội dung ghi "Bộ").
struct PresentationInspector: View {
    let presentation: Presentation
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        @Bindable var editing = environment.presentationEditing
        VStack(spacing: 0) {
            InspectorTabs(selection: $editing.inspectorTab, isSong: presentation.kind == .song)
            ScrollView {
                Group {
                    switch editing.inspectorTab {
                    case .element: ElementInspector()
                    case .slide: SlideInspector()
                    case .presentation: PresentationFields(presentation: presentation).id(presentation.id)
                    }
                }
                .padding(InspectorMetrics.bodyInsets)
            }
        }
    }
}

/// Hàng thẻ: một nút ba đoạn bằng nhau cao 26 trong đầu cột cao 40.
private struct InspectorTabs: View {
    @Binding var selection: InspectorTab
    let isSong: Bool

    var body: some View {
        HStack(spacing: 0) {
            ForEach(InspectorTab.allCases, id: \.self) { tab in
                let selected = tab == selection
                if tab != .element {
                    Rectangle().fill(Palette.lineStrong).frame(width: 1)
                }
                Button {
                    selection = tab
                } label: {
                    Text(title(tab))
                        .font(selected ? Typography.controlStrong : Typography.control)
                        .foregroundStyle(selected ? Palette.text : Palette.text2)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(selected ? Palette.bgPressed : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .frame(height: 26)
        .background(Palette.bgRaised)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .padding(.horizontal, InspectorMetrics.margin)
        .frame(height: InspectorMetrics.columnHeader)
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Property groups"))
    }

    private func title(_ tab: InspectorTab) -> LocalizedStringKey {
        switch tab {
        case .element: return "Phần tử"
        case .slide: return "Trang"
        case .presentation: return isSong ? "Bài" : "Bộ"
        }
    }
}

/// Thẻ Bài: mục Thông tin (tiêu đề, loại, số, sách thánh ca, tác giả, bản quyền, tông, thẻ), Mẫu trình bày, Nhịp
/// trang, Dò theo lời hát.
private struct PresentationFields: View {
    let presentation: Presentation
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            InspectorSection("Thông tin", key: "info", isFirst: true) {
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
                    SwitchRow(title: "Giữ lâu dài", isOn: pinnedBinding)
                        .help(Text("Không bị Dọn, luôn ở nhóm Giữ lâu dài"))
                }
                if presentation.kind == .song {
                    HStack(spacing: 12) {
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
            }
            InspectorSection("Theme", key: "theme") {
                Picker("Theme", selection: themeBinding) {
                    Text("Library default").tag(UUID?.none)
                    ForEach(themes) { theme in
                        Text(verbatim: theme.name).tag(UUID?.some(theme.id))
                    }
                }
                .labelsHidden()
                themeActions
                TextTemplateMenu(presentationID: presentation.id)
                    .menuStyle(.button)
                    .controlSize(.small)
                    .fixedSize()
                    .menuHover()
            }
            // Nhịp trang (TA.6 PR 3): chỉ cho bộ đã lưu vào thư viện (nhịp gắn với mã bộ trình chiếu).
            if environment.library?.presentations[presentation.id] != nil {
                PageTimingSection(presentation: presentation)
                LyricFollowRow(presentationID: presentation.id)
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
