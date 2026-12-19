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
            Text(verbatim: "Đổi tên")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            TextField(text: $draft) {
                Text(verbatim: "Tên mới")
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
            Text(verbatim: "Dọn nội dung cũ hơn 4 tuần")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            Text(verbatim: "Các bộ được chọn vào thùng rác. Bấm ⌘Z ngay sau đó để lấy lại.")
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
                                        ? "Đang lên màn" : ContentKindStyle.dayMonth(presentation.modifiedAt)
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
                Text(verbatim: "Đã chọn \(chosen.count) / \(entries.count)")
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
                    Text(verbatim: "Xoá \(chosen.count) bộ vào thùng rác")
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
