import CoreModel
import SwiftUI

/// Dòng đang được "Đổi tên…".
struct LibraryRenaming: Identifiable, Equatable {
    let id: UUID
    let title: String
}

/// Hộp "Đổi tên…" của một dòng thư viện.
struct LibraryRenameSheet: View {
    let title: String
    let onRename: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Đổi tên")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            TextField(text: $draft) {
                Text("Tên mới")
            }
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .onSubmit(rename)
            HStack {
                Spacer()
                Button("Huỷ") { dismiss() }
                    .buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button("Đổi tên", action: rename)
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
        .background(Palette.bgOverlay)
        .onAppear {
            draft = title
            focused = true
        }
    }

    private func rename() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed != title { onRename(trimmed) }
        dismiss()
    }
}

/// Hộp "Dọn…" (T1.26): chọn các bộ Nội dung cũ hơn 4 tuần để đưa vào thùng rác một lần. Bộ Giữ lâu dài không có ở
/// đây; bộ đang lên màn bị bỏ qua. `⌘Z` ngay sau đó lấy lại tất cả.
struct ContentCleanupSheet: View {
    let ids: [UUID]
    let close: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var chosen: Set<UUID> = []

    var body: some View {
        let entries = ids.compactMap { id in environment.library?.presentations[id] }
        VStack(alignment: .leading, spacing: 14) {
            Text("Dọn nội dung cũ hơn 4 tuần")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            Text("Các bộ được chọn vào thùng rác. Bấm ⌘Z ngay sau đó để lấy lại.")
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(entries) { presentation in
                        let onAir = !environment.canTrashPresentation(presentation.id)
                        Toggle(
                            isOn: Binding(
                                get: { chosen.contains(presentation.id) },
                                set: { isOn in
                                    if isOn { chosen.insert(presentation.id) } else { chosen.remove(presentation.id) }
                                })
                        ) {
                            HStack(spacing: 8) {
                                let kind = ContentClassifier.classify(presentation).category
                                Image(systemName: ContentKindStyle.symbol(kind))
                                    .foregroundStyle(Palette.text3)
                                    .frame(width: 16)
                                    .accessibilityHidden(true)
                                Text(verbatim: presentation.title)
                                    .foregroundStyle(onAir ? Palette.text3 : Palette.text)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(
                                    verbatim: onAir
                                        ? String(localized: "Đang lên màn")
                                        : ContentKindStyle.dayMonth(presentation.modifiedAt)
                                )
                                .font(Typography.small)
                                .foregroundStyle(Palette.text3)
                            }
                        }
                        .toggleStyle(.checkbox)
                        .disabled(onAir)
                        .padding(.vertical, 5)
                    }
                }
            }
            .frame(maxHeight: 300)
            HStack {
                Text(verbatim: UIText.s("Đã chọn %@ / %@", "\(chosen.count)", "\(entries.count)"))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                Spacer()
                Button("Huỷ") { close() }
                    .buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button {
                    environment.trashPresentations(Array(chosen))
                    close()
                } label: {
                    Text(verbatim: UIText.s("Xoá %@ bộ vào thùng rác", "\(chosen.count)"))
                }
                .buttonStyle(ControlButtonStyle(kind: .danger))
                .disabled(chosen.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(Palette.bgOverlay)
        .onAppear {
            chosen = Set(ids.filter { environment.canTrashPresentation($0) })
        }
    }
}

/// Menu chuột phải của một bài hát, một bộ Nội dung (mẫu `lib-row-menu`), dùng chung cho Thư viện màn Trực tiếp và
/// khung Thư viện trong trình soạn. Đổi tên và Xoá có ở cả hai kệ (Phuoc 2026-12-19: "Cho phép chuột phải đổi tên,
/// xóa bài bên slide, bài hát"); Xoá hỏi lại trước khi đưa vào thùng rác.
struct LibraryPresentationMenu: View {
    let id: UUID
    @Binding var renaming: LibraryRenaming?
    @Binding var trashing: LibraryRenaming?
    /// Ẩn "Sửa…" khi đang ở trình soạn (bấm dòng là mở).
    var showsEdit = true
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let presentation = environment.library?.presentations[id]
        let isContent = presentation?.kind == .generic
        if showsEdit {
            Button {
                environment.requestEdit(id)
            } label: {
                Text(verbatim: isContent ? String(localized: "Sửa…") : String(localized: "Sửa bài hát…"))
            }
        }
        if let presentation {
            Button {
                renaming = LibraryRenaming(id: id, title: presentation.title)
            } label: {
                Text("Đổi tên…")
            }
        }
        QuickPinButton(target: .document(id))
        AttachedLookMenu(
            subject: .presentation(id),
            onSendKeeping: showsEdit ? { environment.sendPresentationKeepingLook(id) } : nil)
        if presentation?.kind == .song, environment.songHasTranslation(id) {
            Toggle(
                isOn: Binding(
                    get: { environment.songShowsTranslation(id) },
                    set: { environment.setSongShowsTranslation(id, $0) })
            ) {
                Text("Song ngữ")
            }
        }
        if let presentation, isContent {
            Divider()
            let current = ContentClassifier.classify(presentation).category
            Menu {
                ForEach([PresentationCategory.announcement, .sermon, .talk], id: \.self) { kind in
                    Toggle(
                        isOn: Binding(get: { current == kind }, set: { _ in environment.setContentCategory(id, kind) })
                    ) {
                        Label(ContentKindStyle.name(kind), systemImage: ContentKindStyle.symbol(kind))
                    }
                }
                Toggle(isOn: Binding(get: { current == nil }, set: { _ in environment.setContentCategory(id, nil) })) {
                    Text("Khác")
                }
            } label: {
                Text("Loại nội dung")
            }
            Button {
                environment.convertContentToSong(id)
            } label: {
                Text("Chuyển thành Bài hát")
            }
            Toggle(isOn: Binding(get: { presentation.pinned }, set: { environment.setContentPinned(id, $0) })) {
                Text("Giữ lâu dài")
            }
            Button {
                environment.duplicateContentForThisWeek(id)
            } label: {
                Text("Nhân bản cho tuần này")
            }
        }
        Divider()
        let canTrash = environment.canTrashPresentation(id)
        Button(role: .destructive) {
            if let presentation { trashing = LibraryRenaming(id: id, title: presentation.title) }
        } label: {
            Text(
                verbatim: canTrash
                    ? String(localized: "Xoá vào thùng rác…") : String(localized: "Xoá vào thùng rác (đang lên màn)"))
        }
        .disabled(!canTrash)
    }
}

extension View {
    /// Hộp Đổi tên và hộp xác nhận Xoá của menu ``LibraryPresentationMenu``.
    func libraryRowActions(
        renaming: Binding<LibraryRenaming?>, trashing: Binding<LibraryRenaming?>
    ) -> some View {
        modifier(LibraryRowActions(renaming: renaming, trashing: trashing))
    }
}

private struct LibraryRowActions: ViewModifier {
    @Binding var renaming: LibraryRenaming?
    @Binding var trashing: LibraryRenaming?
    @Environment(AppEnvironment.self) private var environment

    func body(content: Content) -> some View {
        content
            .sheet(item: $renaming) { item in
                LibraryRenameSheet(title: item.title) { newTitle in
                    environment.renameLibraryPresentation(item.id, to: newTitle)
                }
            }
            .confirmationDialog(
                Text(verbatim: "Xoá “\(trashing?.title ?? "")” vào thùng rác?"),
                isPresented: Binding(get: { trashing != nil }, set: { if !$0 { trashing = nil } }),
                presenting: trashing
            ) { item in
                Button(role: .destructive) {
                    environment.trashPresentation(item.id)
                    trashing = nil
                } label: {
                    Text("Xoá")
                }
                Button(role: .cancel) {
                    trashing = nil
                } label: {
                    Text("Giữ lại")
                }
            } message: { _ in
                Text("Bấm ⌘Z ngay sau đó để lấy lại.")
            }
    }
}
