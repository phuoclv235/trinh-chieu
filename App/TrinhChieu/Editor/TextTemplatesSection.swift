import AppKit
import CoreModel
import SwiftUI

/// Mục "Mẫu chữ" của thẻ Chữ: lưu kiểu chữ đang thấy thành mẫu có tên, áp mẫu cho ô đang chọn hoặc cho mọi ô cùng vị
/// trong bài (cùng ô mẫu: lời chính, tiêu đề…), xoá mẫu. Lưu trùng tên là cập nhật mẫu đó. Mỗi lần áp là một bước hoàn
/// tác. Mẫu lưu trong cài đặt của máy này.
struct TextTemplatesSection: View {
    let text: TextElement
    let theme: Theme
    @Environment(AppEnvironment.self) private var environment

    private var templates: [TextTemplate] { environment.settings.value.textTemplates }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mẫu chữ").font(Typography.caption).foregroundStyle(Palette.text3)
            HStack(spacing: 6) {
                Menu {
                    ForEach(templates) { template in
                        Button {
                            apply(template, everywhere: false)
                        } label: {
                            Text(verbatim: template.name)
                        }
                    }
                    Divider()
                    Menu {
                        ForEach(templates) { template in
                            Button {
                                apply(template, everywhere: true)
                            } label: {
                                Text(verbatim: template.name)
                            }
                        }
                    } label: {
                        Text("Áp cho mọi ô cùng vị trí trong bài")
                    }
                    Menu {
                        ForEach(templates) { template in
                            Button(role: .destructive) {
                                delete(template)
                            } label: {
                                Text(verbatim: template.name)
                            }
                        }
                    } label: {
                        Text("Xoá mẫu")
                    }
                } label: {
                    Text(
                        verbatim: templates.isEmpty ? String(localized: "Chưa có mẫu") : String(localized: "Áp mẫu chữ")
                    )
                }
                .disabled(templates.isEmpty)
                .fixedSize()
                Button {
                    saveCurrent()
                } label: {
                    Text("Lưu thành mẫu…")
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        }
    }

    // MARK: - Việc

    /// Áp mẫu: ô đang chọn, hoặc mọi ô chữ của bài gắn cùng ô mẫu với ô đang chọn (ô tự do: mọi ô tự do).
    private func apply(_ template: TextTemplate, everywhere: Bool) {
        let action = UIText.s("Áp mẫu chữ %@", "\(template.name)")
        guard everywhere else {
            let base = text.baseSlot(in: theme).style
            environment.editTextElement(action) { element in
                let override = TextStyleOverride(matching: template.style, base: base)
                element.style = override.isEmpty ? nil : override
            }
            return
        }
        let slot = text.slot
        let theme = theme
        environment.editPresentation(action) { presentation in
            let slideIDs = presentation.groups.flatMap(\.slides).map(\.id)
            for slideID in slideIDs {
                presentation.updateSlide(slideID) { slide in
                    for index in slide.elements.indices {
                        guard case .text(var element) = slide.elements[index], element.slot == slot else { continue }
                        let override = TextStyleOverride(
                            matching: template.style, base: element.baseSlot(in: theme).style)
                        element.style = override.isEmpty ? nil : override
                        slide.elements[index] = .text(element)
                    }
                }
            }
        }
    }

    /// Hỏi tên rồi lưu kiểu chữ đang thấy. Trùng tên (không phân biệt hoa thường) thì cập nhật mẫu cũ.
    private func saveCurrent() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Lưu kiểu chữ thành mẫu")
        alert.informativeText = String(localized: "Đặt tên trùng một mẫu đã có để cập nhật mẫu đó.")
        alert.addButton(withTitle: String(localized: "Lưu"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = String(localized: "Ví dụ: Lời bài hát LED")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let style = text.resolvedStyle(in: theme)
        var list = templates
        if let index = list.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            list[index].style = style
        } else {
            list.append(TextTemplate(id: UUID(), name: name, style: style))
        }
        environment.settings.value.textTemplates = list
        environment.applyLiveTextStyle()
    }

    private func delete(_ template: TextTemplate) {
        environment.settings.value.textTemplates.removeAll { $0.id == template.id }
        environment.applyLiveTextStyle()
    }
}

/// Menu "Mẫu chữ" cho cả bài: áp một mẫu cho mọi ô lời chính (ô mẫu Lời) của bài. Có ở đầu trình soạn và khi chuột
/// phải tiêu đề lưới trang ở màn Trực tiếp (Phuoc 2026-12-03).
struct TextTemplateMenu: View {
    let presentationID: UUID
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let templates = environment.settings.value.textTemplates
        Menu {
            if templates.isEmpty {
                Text("Chưa có mẫu: chọn một ô chữ trong trình soạn, bấm Lưu mẫu")
            }
            ForEach(templates) { template in
                Button {
                    environment.applyTextTemplateToBody(template, presentationID: presentationID)
                } label: {
                    Text(verbatim: template.name)
                }
            }
        } label: {
            Label {
                Text("Mẫu chữ")
            } icon: {
                Image(systemName: "textformat")
            }
        }
        .help(Text("Áp mẫu chữ cho lời của cả bài"))
    }
}

extension AppEnvironment {
    /// Áp `template` cho mọi ô chữ gắn ô mẫu Lời (`.body`) của bài. Bài đang mở trong trình soạn thì đi qua trình soạn
    /// (hoàn tác được, theo công tắc Live); không thì lưu thẳng vào thư viện.
    func applyTextTemplateToBody(_ template: TextTemplate, presentationID: UUID) {
        guard let stored = library?.presentations[presentationID], let theme = content?.theme(stored.themeID) else {
            return
        }
        let change: (inout Presentation) -> Void = { presentation in
            let slideIDs = presentation.groups.flatMap(\.slides).map(\.id)
            for slideID in slideIDs {
                presentation.updateSlide(slideID) { slide in
                    for index in slide.elements.indices {
                        guard case .text(var element) = slide.elements[index], element.slot == .body else { continue }
                        let override = TextStyleOverride(
                            matching: template.style, base: element.baseSlot(in: theme).style)
                        element.style = override.isEmpty ? nil : override
                        slide.elements[index] = .text(element)
                    }
                }
            }
        }
        if presentationEditing.editor?.document.id == presentationID {
            editPresentation(UIText.s("Áp mẫu chữ %@", "\(template.name)"), change)
        } else {
            var updated = stored
            change(&updated)
            library?.save(updated)
        }
    }
}
