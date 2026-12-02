import AppKit
import CoreModel
import SwiftUI

/// Dải nút Cảnh ở cột phải của chế độ Trực tiếp: bấm một nút là LED đổi cảnh ngay; chín cảnh đầu có `⌃⌥1` đến `⌃⌥9`.
/// Chuột phải trên nút để nhân bản, đổi tên, xoá hoặc mở trình soạn cảnh.
struct LookStrip: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        let looks = environment.availableLooks(for: .program)
        let current = environment.currentLookID(for: .program)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "Cảnh").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                Spacer(minLength: 8)
                Button {
                    openWindow(id: OutputLookEditorWindow.windowID)
                } label: {
                    Text(verbatim: "Soạn cảnh…")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .help(Text(verbatim: "Mở trình soạn cảnh (⌥⌘L)"))
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                ForEach(Array(looks.enumerated()), id: \.element.id) { index, look in
                    LookChip(
                        look: look, number: index < 9 ? index + 1 : nil, isOnAir: look.id == current,
                        select: { environment.setOutputLook(.program, lookID: look.id) },
                        edit: {
                            environment.setOutputLook(.program, lookID: look.id)
                            openWindow(id: OutputLookEditorWindow.windowID)
                        },
                        duplicate: { environment.duplicateLook(look) },
                        rename: { rename(look) },
                        delete: { delete(look) })
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func rename(_ look: OutputLook) {
        let alert = NSAlert()
        alert.messageText = "Đổi tên cảnh"
        alert.addButton(withTitle: "Đổi tên")
        alert.addButton(withTitle: "Huỷ")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = look.name
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        environment.renameLook(look, to: field.stringValue)
    }

    private func delete(_ look: OutputLook) {
        let alert = NSAlert()
        alert.messageText = "Xoá cảnh \u{201C}\(look.name)\u{201D}?"
        alert.informativeText = "Cảnh vào thùng rác của thư viện. Nếu cảnh đang lên LED, màn chuyển về Toàn màn."
        alert.addButton(withTitle: "Xoá cảnh")
        alert.addButton(withTitle: "Huỷ")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if !environment.deleteLook(look) {
            let failed = NSAlert()
            failed.messageText = "Hệ thống chưa xoá được cảnh này"
            failed.informativeText = "Cảnh vẫn giữ nguyên trên màn."
            failed.runModal()
        }
    }
}

/// Một nút cảnh: chấm cam khi đang lên LED, tên, phím tắt mờ bên phải.
private struct LookChip: View {
    let look: OutputLook
    let number: Int?
    let isOnAir: Bool
    let select: () -> Void
    let edit: () -> Void
    let duplicate: () -> Void
    let rename: () -> Void
    let delete: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: select) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isOnAir ? Palette.accent : Palette.lineStrong)
                    .frame(width: 6, height: 6)
                Text(verbatim: look.name)
                    .font(Typography.control)
                    .foregroundStyle(isOnAir ? Palette.text : Palette.text2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
                if let number {
                    Text(verbatim: "⌃⌥\(number)")
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text3)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill(isOnAir ? Palette.accent.opacity(0.14) : (isHovered ? Palette.bgStage : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isOnAir ? Palette.accent : Palette.lineStrong, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(Text(verbatim: number.map { "\(look.name) (⌃⌥\($0))" } ?? look.name))
        .accessibilityLabel(Text(verbatim: "Cảnh \(look.name)"))
        .accessibilityAddTraits(isOnAir ? .isSelected : [])
        .contextMenu {
            Button(action: edit) { Text(verbatim: "Sửa trong trình soạn cảnh") }
            Button(action: duplicate) { Text(verbatim: "Nhân bản") }
            if !look.builtIn {
                Button(action: rename) { Text(verbatim: "Đổi tên…") }
                Divider()
                Button(role: .destructive, action: delete) { Text(verbatim: "Xoá cảnh…") }
            }
        }
    }
}
