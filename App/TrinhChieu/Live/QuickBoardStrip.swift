import CoreModel
import SwiftUI

/// Dải Bảng bấm nhanh dưới đầu khung Media (TD.7; T1.23 dải gọn chung cho mọi ngăn; T1.25 "nhỏ vừa đủ thấy"): tên
/// bảng một dòng ở trên, lưới chín ô một hàng rộng hết khung (tối đa 1080), `⌃1` đến `⌃9`. Hai cỡ đổi ở đầu bảng, nhớ
/// theo máy: Nhỏ (chỉ hình), Vừa (tên một dòng dưới hình kèm nhãn lớp, mặc định). Nút "Mở rộng · N ô" mở thêm tới hai
/// hàng nữa (tối đa 27 ô); từ ô 10 có dải phân cách "chưa có phím".
struct QuickBoardStrip: View {
    @Environment(AppEnvironment.self) private var environment
    @AppStorage("live.quickBoard.expanded") private var isExpanded = false
    @AppStorage(QuickBoardSize.storageKey) private var sizeRaw = QuickBoardSize.medium.rawValue

    /// Bề rộng lưới chín ô, đo để biết khung Media có hẹp không.
    @State private var gridWidth: CGFloat = 1080
    /// Ô đang rê chuột, để dòng tên dưới hàng đổi theo khi khung hẹp.
    @State private var hoveredIndex: Int?

    /// Ô hẹp hơn mức này thì tên dưới hình bị cắt còn vài chữ: bảng tự về cỡ Nhỏ và in tên ở một dòng dưới hàng
    /// (mẫu "cắt chữ cửa sổ hẹp" phương án 2A, Phuoc chọn 2026-12-30).
    static let nameMinSlotWidth: CGFloat = 64

    private var chosenSize: QuickBoardSize { QuickBoardSize(rawValue: sizeRaw) ?? .medium }
    private var isNarrow: Bool {
        (gridWidth - CGFloat(QuickBoardResolver.rowSize - 1) * 6) / CGFloat(QuickBoardResolver.rowSize)
            < Self.nameMinSlotWidth
    }
    private var size: QuickBoardSize { isNarrow ? .small : chosenSize }

    var body: some View {
        let all = environment.quickBoardAllSlots
        let slots = isExpanded ? all : all.filter { $0.index < QuickBoardResolver.rowSize }
        VStack(alignment: .leading, spacing: 6) {
            header(all: all)
            if slots.isEmpty {
                Text("Chưa có ô nào")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
                    .help(Text("Media in today's service plan appears here. Right-click a media card to pin it."))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contextMenu { QuickBoardAddMenu(index: nil) }
                    .dropDestination(for: String.self) { values, _ in
                        guard let value = values.first else { return false }
                        return environment.dropOnQuickBoard(value, at: 0)
                    }
            } else {
                grid(slots)
                if isNarrow && chosenSize.showsName {
                    nameLine(slots)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Palette.bgWindow)
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// "Bảng bấm nhanh · Mở rộng · N ô · N V". Phím ⌃1 đến ⌃9 đã in trên từng ô nên không ghi lại ở đây (Phuoc 2026-12-20 "Bỏ text").
    private func header(all: [QuickBoardResolver.Slot]) -> some View {
        HStack(spacing: 8) {
            Text("Quick board").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
            Spacer(minLength: 8)
            if all.count > QuickBoardResolver.rowSize || isExpanded {
                Button {
                    isExpanded.toggle()
                } label: {
                    Text(verbatim: QuickBoardEdit.expandTitle(expanded: isExpanded, count: all.count))
                        .font(.system(size: 11))
                }
                .buttonStyle(.hoverPlain)
                .foregroundStyle(Palette.accent)
                .help(
                    Text(
                        verbatim: isExpanded
                            ? String(localized: "Chỉ hiện hàng ⌃1 đến ⌃9") : String(localized: "Hiện thêm tới 27 ô")))
            }
            sizeSwitch
        }
        .lineLimit(1)
        .frame(height: 22)
        .contentShape(Rectangle())
        .contextMenu { QuickBoardAddMenu(index: nil) }
    }

    /// Nút cỡ ô N · V.
    private var sizeSwitch: some View {
        HStack(spacing: 0) {
            ForEach(QuickBoardSize.allCases, id: \.self) { value in
                let selected = value == size
                Button {
                    sizeRaw = value.rawValue
                } label: {
                    Text(verbatim: value.letter)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(selected ? Palette.text : Palette.text3)
                        .frame(width: 20, height: 18)
                        .background(selected ? Palette.bgPressed : .clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .disabled(isNarrow && value.showsName)
                .help(
                    Text(
                        verbatim: isNarrow && value.showsName
                            ? String(localized: "Khung hẹp: tên ô hiện ở dòng dưới hàng") : value.help)
                )
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Cỡ ô Bảng bấm nhanh"))
    }

    private func grid(_ slots: [QuickBoardResolver.Slot]) -> some View {
        let rowCount = isExpanded ? max(1, QuickBoardEdit.rows(slots).count) : 1
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(0..<rowCount, id: \.self) { row in
                if row == 1 {
                    HStack(spacing: 8) {
                        Text("Ô 10 trở đi: chưa có phím")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text3)
                        Rectangle().fill(Palette.line).frame(height: 1)
                    }
                }
                HStack(alignment: .top, spacing: 6) {
                    ForEach(0..<QuickBoardResolver.rowSize, id: \.self) { column in
                        let index = row * QuickBoardResolver.rowSize + column
                        if let slot = slots.first(where: { $0.index == index }) {
                            QuickSlotCard(slot: slot, size: size)
                                .onHover { inside in
                                    if inside {
                                        hoveredIndex = index
                                    } else if hoveredIndex == index {
                                        hoveredIndex = nil
                                    }
                                }
                        } else {
                            EmptyQuickSlot(index: index, size: size)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 1080, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            gridWidth = $0
        }
    }

    /// Dòng tên khi khung hẹp: "⌃n · tên" của ô đang rê, không rê thì ô đang lên màn. Luôn giữ chỗ một dòng để hàng
    /// bên dưới không nhảy khi rê qua lại.
    private func nameLine(_ slots: [QuickBoardResolver.Slot]) -> some View {
        let slot =
            hoveredIndex.flatMap { index in slots.first { $0.index == index } }
            ?? slots.first { $0.isActive }
        return HStack(spacing: 6) {
            if let slot {
                if slot.index < QuickBoardResolver.rowSize {
                    Text(verbatim: "⌃\(slot.index + 1)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Palette.text3)
                }
                Text(verbatim: QuickBoardEdit.title(for: slot, environment: environment))
                    .font(.system(size: 11, weight: slot.isActive ? .semibold : .regular))
                    .foregroundStyle(slot.isActive ? Palette.accent : Palette.text2)
                    .truncationMode(.tail)
                if slot.isActive {
                    Text("đang lên màn").font(.system(size: 11)).foregroundStyle(Palette.text3)
                }
            } else {
                Text(verbatim: " ").font(.system(size: 11))
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }
}

/// Cỡ ô Bảng bấm nhanh (T1.25): hai cỡ, cùng một hàng chín ô.
enum QuickBoardSize: String, CaseIterable, Sendable {
    /// Chỉ hình.
    case small
    /// Tên một dòng dưới hình, kèm nhãn lớp (mặc định).
    case medium

    static let storageKey = "live.quickBoard.size"

    var letter: String { self == .small ? "N" : "V" }
    var help: String { self == .small ? "Cỡ Nhỏ: chỉ hình" : "Cỡ Vừa: có tên dưới hình" }
    var showsName: Bool { self == .medium }
}

/// Ô trống: khung gạch đứt mang phím; thả media vào để ghim, chuột phải để ghim Thao tác nhanh.
private struct EmptyQuickSlot: View {
    let index: Int
    var size: QuickBoardSize = .medium
    @Environment(AppEnvironment.self) private var environment
    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(
                    isTargeted ? Palette.accent : Palette.lineStrong,
                    style: StrokeStyle(lineWidth: 1, dash: isTargeted ? [] : [3, 2])
                )
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    Text(verbatim: environment.keyLabel(.quickSlot(index)) ?? "")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Palette.textDisabled)
                }
            if size.showsName {
                // Ô trống chỉ in phím (Phuoc 2026-12-20); giữ một dòng ẩn để cao bằng ô có tên.
                Text(verbatim: " ").font(.system(size: 11)).hidden()
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .help(Text("Ô trống: kéo media vào, hoặc chuột phải thẻ media, trang, bài hát để ghim"))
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
                Text("Thư viện chưa có Thao tác nhanh nào")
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
            Text("Ghim Thao tác nhanh")
        }
        .disabled(!environment.canEditQuickBoard)
        Button {
            environment.openMacroManager()
        } label: {
            Text("Quản lý Thao tác nhanh… (⌃⌥⌘M)")
        }
        if environment.quickHiddenCount > 0 {
            Divider()
            Button {
                environment.showHiddenQuickMedia()
            } label: {
                Text(verbatim: UIText.s("Hiện lại ô đã ẩn (%@)", "\(environment.quickHiddenCount)"))
            }
            .disabled(!environment.canEditQuickBoard)
        }
    }
}

/// Một ô của Bảng bấm nhanh: bấm là chạy; chuột phải để đổi tên, đổi lớp đích, dời, gỡ; kéo để sắp lại.
struct QuickSlotCard: View {
    let slot: QuickBoardResolver.Slot
    var size: QuickBoardSize = .medium
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false
    @State private var isTargeted = false
    @State private var isRenaming = false
    @State private var draftTitle = ""
    /// Bề rộng hình của ô. Khung Media hẹp (cửa sổ 1180) chia chín ô còn ~45 điểm: nhãn phím, thời lượng, dấu ghim
    /// chồng lên nhau (Phuoc 2026-12-28 "Giao diện bị cắt, bể, chồng lấn") nên ô hẹp chỉ giữ nhãn phím.
    @State private var pictureWidth: CGFloat = 100

    /// Ô dưới bề rộng này chỉ in nhãn phím; thời lượng và dấu ghim xem ở `help`.
    static let tightWidth: CGFloat = 78

    private var isTight: Bool { pictureWidth < Self.tightWidth }

    var body: some View {
        let title = QuickBoardEdit.title(for: slot, environment: environment)
        VStack(alignment: .leading, spacing: 4) {
            picture(title: title)
            if size.showsName {
                HStack(spacing: 5) {
                    if let kind = layerKind {
                        LayerTag(kind: kind, size: 12)
                    }
                    Text(verbatim: title)
                        .font(.system(size: 11, weight: slot.isActive ? .semibold : .regular))
                        .foregroundStyle(slot.isActive ? Palette.accent : Palette.text2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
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
        .alert(Text("Đổi tên ô"), isPresented: $isRenaming) {
            TextField(text: $draftTitle) { Text("Tên ô") }
            Button {
                environment.renameQuickItem(slot.item.id, to: draftTitle)
            } label: {
                Text("Đổi tên")
            }
            Button(role: .cancel) {
                isRenaming = false
            } label: {
                Text("Huỷ")
            }
        } message: {
            Text("Để trống thì dùng lại tên của đích.")
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(slot.isActive ? [.isButton, .isSelected] : .isButton)
    }

    /// Hình 16:9 của ô: phím góc trên trái, dấu ghim hay mất đích góc trên phải, thời lượng góc dưới phải; ô đang lên
    /// màn viền cam 2 px kèm quầng và vạch tiến độ.
    private func picture(title: String) -> some View {
        ZStack {
            Palette.bgStage
            content(title: title)
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            pictureWidth = $0
        }
        .overlay(alignment: .bottom) {
            if slot.isActive, let playback = activePlayback {
                QuickProgress(playback: playback)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(borderColor, lineWidth: slot.isActive || isTargeted ? 2 : 1)
        )
        .shadow(color: slot.isActive ? Palette.glow : .clear, radius: 7)
        .overlay(alignment: .topLeading) {
            if let key = environment.keyLabel(.quickSlot(slot.index)) {
                badge(Text(verbatim: key).font(.system(size: 10, weight: .medium, design: .monospaced)))
                    .padding(4)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !slot.isAvailable {
                badge(Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 8)))
                    .foregroundStyle(Palette.late)
                    .padding(4)
                    .accessibilityLabel(Text("Mất đích"))
            } else if slot.isPinned && !isTight {
                // Ô ghim phân biệt với ô tự lấp chỉ bằng biểu tượng ghim nhỏ (Phuoc duyệt 2026-12-02).
                badge(Image(systemName: "pin.fill").font(.system(size: 7)))
                    .padding(4)
                    .accessibilityLabel(Text("Đã ghim"))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if isTight {
                EmptyView()
            } else if let duration {
                badge(Text(verbatim: duration).font(.system(size: 10, design: .monospaced))).padding(4)
            } else if !size.showsName, let kind = layerKind {
                badge(LayerTag(kind: kind, size: 11)).padding(4)
            }
        }
    }

    /// Nhãn lớp của ô: media theo lớp đích hay ngăn, trang và bài là Trang chiếu; Thao tác nhanh không có.
    private var layerKind: LayerTagKind? {
        switch slot.item.target {
        case .media(let id, let layer):
            if layer == .audio || environment.library?.media[id]?.kind == .audio { return .audio }
            switch slotRole {
            case .clip?: return .clip
            case .overlay?: return .overlay
            case .background?: return .background
            case nil: return layer == .overlay ? .overlay : .background
            }
        case .slide, .document: return .slide
        case .macro, .ledCountdown, .zoomRibbon: return nil
        case .input(_, let layer):
            switch layer {
            case .zoom: return .zoom
            case .background: return .background
            case .overlay: return .overlay
            }
        }
    }

    /// Thời lượng video, âm thanh ("4:10").
    private var duration: String? {
        guard case .media(let id, _) = slot.item.target, let seconds = environment.library?.media[id]?.duration,
            seconds.isFinite, seconds > 0
        else { return nil }
        return LayerRow.clock(seconds)
    }

    /// Mốc phát của media trong ô khi đang lên màn, để vẽ vạch tiến độ.
    private var activePlayback: LayerItem.Playback? {
        guard case .media(let id, _) = slot.item.target else { return nil }
        let summary = LayerBarSummary(environment: environment)
        let items = [summary.clip, summary.overlay, summary.background, summary.audio]
        return items.compactMap { $0 }.first { $0.thumb == .media(id) && $0.playback != nil }?.playback
    }

    private var borderColor: Color {
        if slot.isActive || isTargeted { return Palette.accent }
        return isHovered ? Palette.text3 : Palette.lineStrong
    }

    private func helpText(_ title: String) -> String {
        var parts = [title]
        if let kind = QuickBoardEdit.kindLabel(slot.item.target) { parts.append(kind) }
        if let key = environment.keyLabel(.quickSlot(slot.index)) { parts.append(key) }
        if isTight, let duration { parts.append(duration) }
        if !slot.isAvailable { parts.append("đích đã xoá") }
        if slot.isPinned { parts.append("đã ghim") }
        return parts.joined(separator: " · ")
    }

    private func badge(_ content: some View) -> some View {
        content
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .frame(height: 15)
            .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.72)))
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
        case .ledCountdown:
            symbol("stopwatch", title: title)
        case .zoomRibbon:
            symbol("rectangle.split.3x1", title: title)
        case .input:
            symbol("video", title: title)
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
                Text("Đổi tên…")
            }
            .disabled(!editable)
            if case .media(let id, let layer) = slot.item.target, layer != .audio {
                let followsRole = environment.library?.media[id]?.role != nil
                Picker(
                    selection: Binding(
                        get: { layer }, set: { environment.setQuickLayer(slot.item.id, layer: $0) })
                ) {
                    Text("Nền").tag(QuickMediaLayer.background)
                    Text("Lớp phủ").tag(QuickMediaLayer.overlay)
                } label: {
                    Text(
                        verbatim: followsRole
                            ? String(localized: "Đổi lớp đích (đang theo ngăn của media)")
                            : String(localized: "Đổi lớp đích"))
                }
                .disabled(!editable || followsRole)
            }
            let pinnedCount = environment.library?.quickBoard.pinned.count ?? 0
            Button {
                environment.moveQuickItem(slot.item.id, to: slot.index - 1)
            } label: {
                Text("Dời sang trái")
            }
            .disabled(!editable || slot.index == 0)
            Button {
                environment.moveQuickItem(slot.item.id, to: slot.index + 1)
            } label: {
                Text("Dời sang phải")
            }
            .disabled(!editable || slot.index >= pinnedCount - 1)
            Divider()
            Button {
                environment.unpinQuickItem(slot.item.id)
            } label: {
                Text("Gỡ khỏi Bảng bấm nhanh")
            }
            .disabled(!editable)
        } else {
            Button {
                environment.toggleQuickPin(slot.item.target)
            } label: {
                Text("Ghim vào Bảng bấm nhanh")
            }
            .disabled(!editable)
            // Ô tự lấp từ media của chương trình: ẩn khỏi bảng (Phuoc 2026-12-20), media vẫn ở chương trình.
            if case .media(let id, _) = slot.item.target {
                Button {
                    environment.hideQuickAutoMedia(id)
                } label: {
                    Text("Ẩn khỏi Bảng bấm nhanh")
                }
                .disabled(!editable)
            }
        }
        if case .macro(let id) = slot.item.target {
            Divider()
            Button {
                environment.openMacroManager(selecting: id)
            } label: {
                Text("Sửa Thao tác nhanh…")
            }
        }
        if slot.index < QuickBoardResolver.rowSize {
            Divider()
            AssignShortcutMenuItem(action: .quickSlot(slot.index))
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
            Text(
                verbatim: environment.isQuickPinned(target)
                    ? String(localized: "Gỡ khỏi Bảng bấm nhanh") : String(localized: "Ghim vào Bảng bấm nhanh"))
        }
        .disabled(!environment.canEditQuickBoard)
    }
}

/// Vạch tiến độ 3 px ở đáy ô đang phát; cập nhật mỗi giây.
private struct QuickProgress: View {
    let playback: LayerItem.Playback

    var body: some View {
        // Vẽ ngoài SwiftUI theo nhịp (``TickingProgressStripe``): không dàn lại cửa sổ chính mỗi giây.
        TickingProgressStripe(
            interval: 1, track: .clear, fill: playback.pausedAt == nil ? Palette.accent : Palette.late
        ) { date in
            playback.progress(at: date).fraction
        }
        .frame(height: 3)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
