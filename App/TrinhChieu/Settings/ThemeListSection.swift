import AppKit
import CoreModel
import LibraryStore
import SwiftUI

/// Cài đặt › Thư viện, nhóm "Mẫu trình bày" (mẫu `design/theme-edit.html` trạng thái `manage*`, Phuoc duyệt
/// 2026-12-20): danh sách mẫu kèm số bài đang dùng, nhãn Mặc định và Dựng sẵn; menu mỗi mẫu: Nhân bản, Đổi tên, Đặt
/// làm mặc định, Trả về bản dựng sẵn, Xoá vào thùng rác (chọn mẫu thay cho bài đang dùng; mẫu mặc định không xoá
/// được). Xoá xong có nút Hoàn tác. "Sửa", "Sửa mẫu…" và "Mẫu mới" mở cửa sổ Sửa mẫu (`ThemeEditorWindow`).
struct ThemeListSection: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow
    @State private var lastRemoval: (removal: ThemeRemoval, name: String)?
    @State private var errorText: String?

    var body: some View {
        if let library = environment.library {
            SectionHeader(title: "Mẫu trình bày", systemImage: "paintbrush", detail: "Thêm, sửa, nhân bản, xoá mẫu.") {
                Button {
                    newTheme(library)
                } label: {
                    Text("Mẫu mới")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Nhân bản mẫu mặc định của bài hát rồi mở cửa sổ Sửa mẫu"))
            }
            SettingsGroup {
                let themes = library.sortedThemes
                ForEach(Array(themes.enumerated()), id: \.element.id) { index, theme in
                    row(theme, library: library, last: index == themes.count - 1)
                }
            }
            if let lastRemoval {
                HStack(spacing: 8) {
                    Text(verbatim: UIText.s("Đã xoá mẫu \"%@\" vào thùng rác.", "\(lastRemoval.name)"))
                        .font(Typography.caption).foregroundStyle(Palette.text2)
                    Button {
                        undo(library)
                    } label: {
                        Text("Hoàn tác")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
            }
            if let errorText {
                Text(verbatim: errorText).font(Typography.caption).foregroundStyle(Palette.danger)
            }
        }
    }

    private func row(_ theme: Theme, library: LibraryStore, last: Bool) -> some View {
        let usage = library.themeUsage(theme.id)
        let isDefault = library.isDefaultTheme(theme.id)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: theme.name).font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Text(verbatim: usageText(usage, scriptureDefault: library.info.defaultScriptureThemeID == theme.id))
                    .font(Typography.caption).foregroundStyle(Palette.text3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if library.info.defaultThemeID == theme.id {
                Pill(
                    text: String(localized: "Mặc định bài hát"), foreground: Palette.text2, background: Palette.bgRaised
                )
            }
            if library.info.defaultScriptureThemeID == theme.id {
                Pill(
                    text: String(localized: "Mặc định Kinh Thánh"), foreground: Palette.text2,
                    background: Palette.bgRaised)
            }
            if library.isBuiltInTheme(theme.id) {
                Pill(text: String(localized: "Dựng sẵn"), foreground: Palette.text2, background: Palette.bgRaised)
            }
            Button {
                ThemeEditorWindow.open(theme.id, openWindow: openWindow)
            } label: {
                Text("Sửa")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            Menu {
                Button {
                    ThemeEditorWindow.open(theme.id, openWindow: openWindow)
                } label: {
                    Text("Sửa mẫu…")
                }
                Button {
                    duplicate(theme, library)
                } label: {
                    Text("Nhân bản")
                }
                Button {
                    rename(theme, library)
                } label: {
                    Text("Đổi tên…")
                }
                Divider()
                Button {
                    setDefault(library, presentation: theme.id, scripture: library.info.defaultScriptureThemeID)
                } label: {
                    Text("Đặt làm mặc định cho Bài hát")
                }
                Button {
                    setDefault(library, presentation: library.info.defaultThemeID, scripture: theme.id)
                } label: {
                    Text("Đặt làm mặc định cho Kinh Thánh")
                }
                if library.isBuiltInTheme(theme.id) {
                    Divider()
                    Button {
                        resetBuiltIn(theme, library)
                    } label: {
                        Text("Trả về bản dựng sẵn…")
                    }
                }
                Divider()
                Button(role: .destructive) {
                    trash(theme, library: library, usage: usage)
                } label: {
                    Text(
                        verbatim: isDefault
                            ? String(localized: "Xoá (đặt mẫu khác làm mặc định trước)")
                            : String(localized: "Xoá vào thùng rác…"))
                }
                .disabled(isDefault || library.themes.count < 2)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .menuHover()
            .accessibilityLabel(Text(verbatim: UIText.s("Thao tác với mẫu %@", "\(theme.name)")))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            if !last {
                Rectangle().fill(Palette.line).frame(height: 1)
            }
        }
    }

    private func usageText(_ usage: ThemeUsage, scriptureDefault: Bool) -> String {
        var parts: [String] = []
        parts.append(
            usage.presentationTotal == 0 ? "Chưa bài nào dùng" : UIText.s("%@ bài", "\(usage.presentationTotal)"))
        if usage.planItems > 0 { parts.append(UIText.s("%@ mục chương trình", "\(usage.planItems)")) }
        if scriptureDefault { parts.append("mọi đoạn Kinh Thánh") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Việc

    private func newTheme(_ library: LibraryStore) {
        let source = library.info.defaultThemeID ?? library.sortedThemes.first?.id
        guard let source, let copy = library.duplicateTheme(source) else { return }
        ThemeEditorWindow.open(copy.id, openWindow: openWindow)
    }

    private func duplicate(_ theme: Theme, _ library: LibraryStore) {
        library.duplicateTheme(theme.id)
    }

    private func rename(_ theme: Theme, _ library: LibraryStore) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Đổi tên mẫu")
        alert.informativeText = String(localized: "Trùng tên mẫu khác thì Hệ thống thêm số.")
        alert.addButton(withTitle: String(localized: "Đổi tên"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = theme.name
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        library.renameTheme(theme.id, to: field.stringValue)
    }

    private func resetBuiltIn(_ theme: Theme, _ library: LibraryStore) {
        let usage = library.themeUsage(theme.id).presentationTotal
        let alert = NSAlert()
        alert.messageText = UIText.s("Trả mẫu \"%@\" về bản dựng sẵn?", "\(theme.name)")
        alert.informativeText =
            UIText.s(
                "Kiểu chữ, vị trí ô, nền và cách chia trang về như lúc cài. Tên giữ nguyên. %@ bài dùng mẫu này đổi theo.",
                "\(usage)")
        alert.addButton(withTitle: String(localized: "Trả về bản dựng sẵn"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        library.resetBuiltInTheme(theme.id)
    }

    private func setDefault(_ library: LibraryStore, presentation: UUID?, scripture: UUID?) {
        Task {
            do {
                try await library.setDefaultThemes(presentation: presentation, scripture: scripture)
                errorText = nil
            } catch {
                errorText = String(describing: error)
            }
        }
    }

    /// Hỏi mẫu thay cho các bài đang dùng (mặc định là mẫu mặc định của bài hát), rồi xoá vào thùng rác.
    private func trash(_ theme: Theme, library: LibraryStore, usage: ThemeUsage) {
        let others = library.sortedThemes.filter { $0.id != theme.id }
        guard !others.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = UIText.s("Xoá mẫu \"%@\"?", "\(theme.name)")
        let used = usage.presentations + usage.planItems
        alert.informativeText =
            used == 0
            ? String(
                localized: "Chưa bài nào chọn mẫu này. Mẫu vào thùng rác thư viện, bấm Hoàn tác ngay sau đó để lấy lại."
            )
            : UIText.s(
                """
                %@ bài hoặc mục chương trình đang dùng mẫu này. Chọn mẫu thay cho chúng. Bấm Hoàn tác ngay \
                sau đó để lấy lại cả mẫu lẫn mẫu cũ của các bài.
                """, "\(used)")
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 26), pullsDown: false)
        for other in others {
            let isDefault = other.id == library.info.defaultThemeID
            // E21: `addItem(withTitle:)` gỡ mục cũ trùng tên, hai mẫu trùng tên làm chỉ số lệch mẫu. Thêm thẳng vào
            // menu thì giữ đủ mục, đúng thứ tự `others`.
            let item = NSMenuItem(
                title: isDefault ? UIText.s("%@ (mặc định bài hát)", "\(other.name)") : other.name, action: nil,
                keyEquivalent: "")
            popup.menu?.addItem(item)
        }
        if let index = others.firstIndex(where: { $0.id == library.info.defaultThemeID }) {
            popup.selectItem(at: index)
        }
        if used > 0 {
            alert.accessoryView = popup
        }
        alert.addButton(withTitle: used == 0 ? "Xoá mẫu" : UIText.s("Xoá và đổi %@ chỗ", "\(used)"))
        alert.addButton(withTitle: String(localized: "Giữ lại"))
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let replacement = others[max(0, popup.indexOfSelectedItem)].id
        do {
            let removal = try library.trashTheme(theme.id, replacement: replacement)
            lastRemoval = (removal, theme.name)
            errorText = nil
        } catch let error as LibraryStoreError {
            errorText = error.message
        } catch {
            errorText = String(describing: error)
        }
    }

    private func undo(_ library: LibraryStore) {
        guard let lastRemoval else { return }
        do {
            try library.restoreTheme(lastRemoval.removal)
            self.lastRemoval = nil
            errorText = nil
        } catch let error as LibraryStoreError {
            errorText = error.message
        } catch {
            errorText = String(describing: error)
        }
    }
}
