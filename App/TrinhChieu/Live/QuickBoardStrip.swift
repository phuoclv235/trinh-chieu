import CoreModel
import SwiftUI

/// Dải Bảng bấm nhanh dưới đầu khung Media (TD.7; T1.23 thành dải gọn chung cho mọi ngăn): chín ô cùng cỡ, `⌃1` đến
/// `⌃9`, tên ô ở chú giải khi rê chuột. Nút "Mở rộng · N ô" mở thêm tới hai hàng nữa (tối đa 27 ô); từ ô 10 có dải
/// phân cách "chưa có phím" (mẫu `design/live.html`, Phuoc duyệt 2026-12-02).
struct QuickBoardStrip: View {
    @Environment(AppEnvironment.self) private var environment
    @AppStorage("live.quickBoard.expanded") private var isExpanded = false

    var body: some View {
        let all = environment.quickBoardAllSlots
        let slots = isExpanded ? all : all.filter { $0.index < QuickBoardResolver.rowSize }
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Quick board").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                Text("⌃1 to ⌃9").font(Typography.caption).foregroundStyle(Palette.text3)
                if all.count > QuickBoardResolver.rowSize || isExpanded {
                    Button {
                        isExpanded.toggle()
                    } label: {
                        Text(verbatim: QuickBoardEdit.expandTitle(expanded: isExpanded, count: all.count))
                            .font(Typography.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.accent)
                    .padding(.top, 4)
                    .help(Text(verbatim: isExpanded ? "Chỉ hiện hàng ⌃1 đến ⌃9" : "Hiện thêm tới 27 ô"))
                }
            }
            .fixedSize()
            .contextMenu { QuickBoardAddMenu(index: nil) }
            if slots.isEmpty {
                Text("Media in today's service plan appears here. Right-click a media card to pin it.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                    .contextMenu { QuickBoardAddMenu(index: nil) }
                    .dropDestination(for: String.self) { values, _ in
                        guard let value = values.first else { return false }
                        return environment.dropOnQuickBoard(value, at: 0)
                    }
            } else {
                grid(slots)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Palette.bgWindow)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func grid(_ slots: [QuickBoardResolver.Slot]) -> some View {
        let rowCount = isExpanded ? max(1, QuickBoardEdit.rows(slots).count) : 1
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(0..<rowCount, id: \.self) { row in
                if row == 1 {
                    HStack(spacing: 8) {
                        Text(verbatim: "Ô 10 trở đi: chưa có phím")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text3)
                        Rectangle().fill(Palette.line).frame(height: 1)
                    }
                }
                HStack(spacing: 6) {
                    ForEach(0..<QuickBoardResolver.rowSize, id: \.self) { column in
                        let index = row * QuickBoardResolver.rowSize + column
                        if let slot = slots.first(where: { $0.index == index }) {
                            QuickSlotCard(slot: slot)
                        } else {
                            EmptyQuickSlot(index: index)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 760)
    }
}

/// Ô trống: thả media vào để ghim, chuột phải để ghim Thao tác nhanh.
private struct EmptyQuickSlot: View {
    let index: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var isTargeted = false

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .strokeBorder(isTargeted ? Palette.accent : Palette.line, lineWidth: 1)
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .help(Text(verbatim: "Ô trống: kéo media vào, hoặc chuột phải thẻ media, trang, bài hát để ghim"))
            .contextMenu { QuickBoardAddMenu(index: index) }
            .dropDestination(for: String.self) { values, _ in
                guard let value = values.first else { return false }
                return environment.dropOnQuickBoard(value, at: index)
            } isTargeted: {
                isTargeted = $0
            }
    }
}

/// Trình đơn ghim Thao tác nhanh vào bảng (ô trống, nhãn của dải).
private struct QuickBoardAddMenu: View {
    /// Vị trí ghim; `nil` là cuối các ô ghim.
    let index: Int?
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let macros = environment.quickMacroChoices
        Menu {
            if macros.isEmpty {
                Text(verbatim: "Thư viện chưa có Thao tác nhanh nào")
            }
            ForEach(macros) { macro in
                Button {
                    environment.pinQuickTarget(.macro(macro.id), at: index ?? QuickBoard.maxPinned)
                } label: {
                    Text(verbatim: macro.name)
                }
                .disabled(environment.isQuickPinned(.macro(macro.id)))
            }
        } label: {
            Text(verbatim: "Ghim Thao tác nhanh")
        }
        .disabled(!environment.canEditQuickBoard)
        Button {
            environment.openMacroManager()
        } label: {
            Text(verbatim: "Quản lý Thao tác nhanh… (⌥⌘M)")
        }
    }
}

/// Một ô của Bảng bấm nhanh: bấm là chạy; chuột phải để đổi tên, đổi lớp đích, dời, gỡ; kéo để sắp lại.
struct QuickSlotCard: View {
    let slot: QuickBoardResolver.Slot
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false
    @State private var isTargeted = false
    @State private var isRenaming = false
    @State private var draftTitle = ""

    var body: some View {
        let title = QuickBoardEdit.title(for: slot, environment: environment)
        ZStack {
            Palette.bgStage
            content(title: title)
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(borderColor, lineWidth: slot.isActive || isTargeted ? 2 : 1)
        )
        .overlay(alignment: .topLeading) {
            if slot.index < QuickBoardResolver.rowSize {
                badge(Text(verbatim: "⌃\(slot.index + 1)").font(Typography.numberSmall))
                    .padding(4)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !slot.isAvailable {
                badge(Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 8)))
                    .foregroundStyle(Palette.late)
                    .padding(4)
                    .accessibilityLabel(Text(verbatim: "Mất đích"))
            } else if slot.isPinned {
                // Ô ghim phân biệt với ô tự lấp chỉ bằng biểu tượng ghim nhỏ (Phuoc duyệt 2026-12-02).
                badge(Image(systemName: "pin.fill").font(.system(size: 7)))
                    .padding(4)
                    .accessibilityLabel(Text(verbatim: "Đã ghim"))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let role = slotRole {
                badge(LayerGlyph(role: role)).padding(3)
            } else if let kind = QuickBoardEdit.kindLabel(slot.item.target) {
                badge(Text(verbatim: kind).font(.system(size: 9, weight: .medium))).padding(3)
            }
        }
        .frame(maxWidth: .infinity)
        .opacity(slot.isAvailable ? 1 : 0.55)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { environment.runQuickSlot(slot.index) }
        // Ô media kéo được lên hàng Lớp phủ, Clip, Nền như thẻ media (thử trên Mac 2026-12-03), và sang ô khác của
        // bảng để sắp lại; ô trang, bài, thao tác kéo bằng mã ô.
        .draggableMedia(dragValue)
        .dropDestination(for: String.self) { values, _ in
            guard let value = values.first else { return false }
            return environment.dropOnQuickBoard(value, at: slot.index)
        } isTargeted: {
            isTargeted = $0
        }
        .contextMenu { menu }
        .help(Text(verbatim: helpText(title)))
        .alert(Text(verbatim: "Đổi tên ô"), isPresented: $isRenaming) {
            TextField(text: $draftTitle) { Text(verbatim: "Tên ô") }
            Button {
                environment.renameQuickItem(slot.item.id, to: draftTitle)
            } label: {
                Text(verbatim: "Đổi tên")
            }
            Button(role: .cancel) {
                isRenaming = false
            } label: {
                Text(verbatim: "Huỷ")
            }
        } message: {
            Text(verbatim: "Để trống thì dùng lại tên của đích.")
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(slot.isActive ? [.isButton, .isSelected] : .isButton)
    }

    private var borderColor: Color {
        if slot.isActive || isTargeted { return Palette.accent }
        return isHovered ? Palette.text3 : Palette.lineStrong
    }

    private func helpText(_ title: String) -> String {
        var parts = [title]
        if slot.index < QuickBoardResolver.rowSize { parts.append("⌃\(slot.index + 1)") }
        if !slot.isAvailable { parts.append("đích đã xoá") }
        if slot.isPinned { parts.append("đã ghim") }
        return parts.joined(separator: " · ")
    }

    private func badge(_ content: some View) -> some View {
        content
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 4)
            .frame(height: 15)
            .background(RoundedRectangle(cornerRadius: 3).fill(Palette.bgStage.opacity(0.85)))
    }

    /// Ô media: mã media (kéo lên hàng Lớp như thẻ media). Ô ghim khác: `quick:<mã ô>`. Ô tự lấp khác: không kéo.
    private var dragValue: String? {
        if case .media(let id, _) = slot.item.target { return id.rawValue }
        return slot.isPinned ? QuickBoardEdit.dragValue(for: slot.item.id) : nil
    }

    /// Ngăn của media trong ô (biểu tượng tầng ở góc). Ô âm thanh, trang, bài, Thao tác nhanh: `nil`.
    private var slotRole: MediaRole? {
        guard case .media(let id, let layer) = slot.item.target, layer != .audio,
            let info = environment.library?.media[id]
        else { return nil }
        if info.role == nil && layer == .overlay { return .overlay }
        return environment.mediaRole(of: info)
    }

    @ViewBuilder private func content(title: String) -> some View {
        switch slot.item.target {
        case .media(let id, let layer):
            if let info = environment.library?.media[id] {
                if layer == .audio || info.kind == .audio {
                    symbol("waveform", title: title)
                } else {
                    MediaThumbnailView(info: info, isMissing: !slot.isAvailable)
                        .onAppear {
                            environment.mediaThumbnails.request(
                                info, file: environment.content?.mediaURL(id), libraryRoot: environment.library?.root)
                        }
                }
            } else {
                symbol("exclamationmark.triangle", title: title)
            }
        case .slide, .document:
            symbol("text.alignleft", title: title)
        case .macro:
            symbol("bolt", title: title)
        }
    }

    /// Ô không có ảnh thu nhỏ: biểu tượng và tên (không chặn bấm).
    private func symbol(_ name: String, title: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: name).font(.system(size: 12, weight: .light))
            Text(verbatim: title).font(.system(size: 9)).lineLimit(2).multilineTextAlignment(.center)
        }
        .foregroundStyle(Palette.text2)
        .padding(.horizontal, 4)
    }

    @ViewBuilder private var menu: some View {
        let editable = environment.canEditQuickBoard
        if slot.isPinned {
            Button {
                draftTitle = slot.item.title ?? ""
                isRenaming = true
            } label: {
                Text(verbatim: "Đổi tên…")
            }
            .disabled(!editable)
            if case .media(let id, let layer) = slot.item.target, layer != .audio {
                let followsRole = environment.library?.media[id]?.role != nil
                Picker(
                    selection: Binding(
                        get: { layer }, set: { environment.setQuickLayer(slot.item.id, layer: $0) })
                ) {
                    Text(verbatim: "Nền").tag(QuickMediaLayer.background)
                    Text(verbatim: "Lớp phủ").tag(QuickMediaLayer.overlay)
                } label: {
                    Text(verbatim: followsRole ? "Đổi lớp đích (đang theo ngăn của media)" : "Đổi lớp đích")
                }
                .disabled(!editable || followsRole)
            }
            let pinnedCount = environment.library?.quickBoard.pinned.count ?? 0
            Button {
                environment.moveQuickItem(slot.item.id, to: slot.index - 1)
            } label: {
                Text(verbatim: "Dời sang trái")
            }
            .disabled(!editable || slot.index == 0)
            Button {
                environment.moveQuickItem(slot.item.id, to: slot.index + 1)
            } label: {
                Text(verbatim: "Dời sang phải")
            }
            .disabled(!editable || slot.index >= pinnedCount - 1)
            Divider()
            Button {
                environment.unpinQuickItem(slot.item.id)
            } label: {
                Text(verbatim: "Gỡ khỏi Bảng bấm nhanh")
            }
            .disabled(!editable)
        } else {
            Button {
                environment.toggleQuickPin(slot.item.target)
            } label: {
                Text(verbatim: "Ghim vào Bảng bấm nhanh")
            }
            .disabled(!editable)
        }
        if case .macro(let id) = slot.item.target {
            Divider()
            Button {
                environment.openMacroManager(selecting: id)
            } label: {
                Text(verbatim: "Sửa Thao tác nhanh…")
            }
        }
    }
}

/// Nút "Ghim vào Bảng bấm nhanh" / "Gỡ khỏi Bảng bấm nhanh" cho trình đơn chuột phải (bài hát, bộ trình chiếu).
struct QuickPinButton: View {
    let target: QuickTarget
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Button {
            environment.toggleQuickPin(target)
        } label: {
            Text(verbatim: environment.isQuickPinned(target) ? "Gỡ khỏi Bảng bấm nhanh" : "Ghim vào Bảng bấm nhanh")
        }
        .disabled(!environment.canEditQuickBoard)
    }
}
