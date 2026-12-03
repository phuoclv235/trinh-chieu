import AppKit
import CoreModel
import SwiftUI

/// Dải nút Cảnh ở cột phải của chế độ Trực tiếp: bấm một nút là LED đổi cảnh ngay; chín cảnh đầu có `⌃⌥1` đến `⌃⌥9`.
/// Chuột phải trên nút để nhân bản, đổi tên, xoá, ẩn hoặc mở trình soạn cảnh. Nút "Chọn cảnh" tick các cảnh hiện trên
/// dải; cảnh đang lên LED mà đã ẩn vẫn hiện cuối dải (không số) để bạn luôn thấy màn đang chiếu.
struct LookStrip: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        let all = environment.availableLooks(for: .program)
        let shown = environment.stripLooks()
        let current = environment.currentLookID(for: .program)
        let extra = shown.contains { $0.id == current } ? [] : all.filter { $0.id == current }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "Cảnh").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                Spacer(minLength: 8)
                visibilityMenu(all)
                Button {
                    openWindow(id: OutputLookEditorWindow.windowID)
                } label: {
                    Text(verbatim: "Soạn cảnh…")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .help(Text(verbatim: "Mở trình soạn cảnh (⌥⌘L)"))
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                ForEach(Array((shown + extra).enumerated()), id: \.element.id) { index, look in
                    LookChip(
                        look: look, number: index < min(9, shown.count) ? index + 1 : nil, isOnAir: look.id == current,
                        select: { environment.setOutputLook(.program, lookID: look.id) },
                        edit: {
                            // Chỉ mở cảnh để soạn, LED giữ nguyên.
                            UserDefaults.standard.set(look.id.uuidString, forKey: OutputLookEditorWindow.selectionKey)
                            openWindow(id: OutputLookEditorWindow.windowID)
                        },
                        duplicate: { environment.duplicateLook(look) },
                        rename: { rename(look) },
                        hide: { environment.setLookOnStrip(look.id, visible: false) },
                        delete: { delete(look) })
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Tick các cảnh hiện trên dải; phím `⌃⌥1` đến `⌃⌥9` theo thứ tự các cảnh đã tick.
    private func visibilityMenu(_ looks: [OutputLook]) -> some View {
        let hidden = environment.settings.value.hiddenStripLooks
        return Menu {
            ForEach(looks) { look in
                Toggle(
                    isOn: Binding(
                        get: { !hidden.contains(look.id) },
                        set: { environment.setLookOnStrip(look.id, visible: $0) }
                    )
                ) {
                    Text(verbatim: look.name)
                }
            }
            if !hidden.isEmpty {
                Divider()
                Button {
                    environment.settings.value.hiddenStripLooks = []
                } label: {
                    Text(verbatim: "Hiện tất cả")
                }
            }
        } label: {
            // Biểu tượng tick cho dễ thấy: cột phải hẹp, chữ trơn dễ bị bỏ qua (Phuoc 2026-12-03).
            Label {
                Text(verbatim: "Chọn cảnh")
            } icon: {
                Image(systemName: "checklist")
            }
            .labelStyle(.titleAndIcon)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .font(Typography.control)
        .foregroundStyle(Palette.text2)
        .help(Text(verbatim: "Tick các cảnh hiện trên dải này"))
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
    let hide: () -> Void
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
            Button(action: hide) { Text(verbatim: "Ẩn khỏi dải Cảnh") }
            if !look.builtIn {
                Button(action: rename) { Text(verbatim: "Đổi tên…") }
                Divider()
                Button(role: .destructive, action: delete) { Text(verbatim: "Xoá cảnh…") }
            }
        }
    }
}
