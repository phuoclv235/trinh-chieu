import AppKit
import CoreModel
import SwiftUI

/// Khay Bảng bấm nhanh riêng, nằm trên khay Media (Phuoc chốt 2027-01-02 phương án D: "Khay nằm trên Media, vẫn theo
/// kiểu co giãn ô bấm nhanh, thêm mới hiện ô giống như hiện tại"; trước đó là dải trong đầu khung Media). TD.7, làm
/// lại 2027-01-01 theo mẫu `design/quick-board-pages.html`: bốn trang chín ô, đổi trang ở các nút 1 đến 4 cạnh tên
/// bảng (`⌃⇧1` đến `⌃⇧4`), `⌃1` đến `⌃9` bấm ô của trang đang mở. Một hàng: chỉ các ô đã có, nối tiếp từ `⌃1`, thêm một ô "+" khi trang còn chỗ. Chiều cao ô cố định
/// theo nấc ở thanh trượt (2:1 mặc định, 16:9, 4:3, 1:1); thêm ô thì ô hẹp lại và hình cắt hai bên. Nhãn in hoa canh
/// giữa nằm thẳng trên hình, số phím lớn dập chìm giữa ô; ô đang lên màn thở: số sáng lên, hình tối lại.
struct QuickBoardStrip: View {
    @Environment(AppEnvironment.self) private var environment
    @AppStorage(QuickBoardShape.storageKey) private var shapeRaw = QuickBoardShape.wide.rawValue
    /// Khay gập còn đầu khay (tên, nút trang); `⌃1`–`⌃9` vẫn chạy.
    @AppStorage(Self.foldedKey) private var isFolded = false

    static let foldedKey = "live.quickBoard.folded"

    /// Bề rộng hàng ô, đo để chia ô khi khung Media hẹp.
    @State private var rowWidth: CGFloat = 760

    private var shape: QuickBoardShape { QuickBoardShape(rawValue: shapeRaw) ?? .wide }

    var body: some View {
        let all = environment.quickBoardAllSlots
        let page = environment.quickBoardPage
        let slots = all.filter { QuickBoard.page(of: $0.index) == page }
        VStack(alignment: .leading, spacing: 6) {
            header(all: all, page: page)
            if !isFolded {
                row(slots, page: page)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, isFolded ? 4 : 8)
        .padding(.bottom, isFolded ? 4 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Chiều cao khay theo nấc ô (để khay không giãn theo khung Media): đầu 28 + khe 6 + hàng ô + đệm 18; gập: 36.
    static func trayHeight(shape: QuickBoardShape, folded: Bool) -> CGFloat {
        folded ? 36 : 28 + 6 + shape.height + 18
    }

    // MARK: - Đầu bảng

    private var title: some View {
        Text("Quick board").blockTitleStyle()
    }

    /// Nút gập ở cuối đầu khay.
    private var foldButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) { isFolded.toggle() }
        } label: {
            Image(systemName: isFolded ? "chevron.down" : "chevron.up")
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.hoverPlain)
        .foregroundStyle(Palette.text2)
        .help(isFolded ? Text("Mở Bảng bấm nhanh") : Text("Gập Bảng bấm nhanh"))
        .accessibilityLabel(isFolded ? Text("Mở Bảng bấm nhanh") : Text("Gập Bảng bấm nhanh"))
    }

    /// "Bảng bấm nhanh · 1 2 3 4 ··· ▭ ─○─ ▯". Phím `⌃1` đến `⌃9` in trên từng ô nên không ghi lại ở đây.
    private func header(all: [QuickBoardResolver.Slot], page: Int) -> some View {
        // Khung Media hẹp (vách giữa kéo sát, vùng dưới 680 điểm thì chia đôi, có khi chỉ ~300 điểm): bỏ dần thanh nấc rồi
        // tên bảng, để hàng đầu không đẩy cả khung Media tràn ra (Mac Studio 02/01, split 0.73).
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                title
                pageTabs(all: all, page: page)
                Spacer(minLength: 8)
                if !isFolded { shapeSlider }
                foldButton
            }
            HStack(spacing: 8) {
                title
                pageTabs(all: all, page: page)
                Spacer(minLength: 0)
                foldButton
            }
            HStack(spacing: 8) {
                pageTabs(all: all, page: page)
                Spacer(minLength: 0)
                foldButton
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .lineLimit(1)
        .frame(height: 28)
        .contentShape(Rectangle())
        .contextMenu {
            QuickBoardAddMenu(index: nil)
            Divider()
            Toggle(
                isOn: Binding(
                    get: { environment.library?.quickBoard.autoFill ?? true },
                    set: { environment.setQuickAutoFill($0) })
            ) {
                Text("Tự lấp ô trống trang 1 bằng media của chương trình")
            }
            .disabled(!environment.canEditQuickBoard)
        }
    }

    /// Nút trang 1 đến 4: chấm xám dưới số khi trang có ô, chấm cam khi trang có ô đang lên màn. Kéo ô thả vào nút
    /// trang là chuyển ô sang cuối trang đó.
    private func pageTabs(all: [QuickBoardResolver.Slot], page: Int) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<QuickBoard.pageCount, id: \.self) { index in
                QuickPageTab(
                    page: index, isSelected: index == page,
                    count: all.filter { QuickBoard.page(of: $0.index) == index }.count,
                    hasLive: all.contains { $0.isActive && QuickBoard.page(of: $0.index) == index })
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 5).fill(Palette.bgStage))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Trang Bảng bấm nhanh"))
    }

    /// Thanh nấc chiều cao ô: ô thấp, thanh trượt bốn nấc, ô cao. Ô trượt xám, không cam (cam chỉ nghĩa "đang lên").
    private var shapeSlider: some View {
        HStack(spacing: 5) {
            Button {
                shapeRaw = shape.shorter.rawValue
            } label: {
                Image(systemName: "rectangle").font(.system(size: 9))
            }
            .buttonStyle(.hoverPlain)
            .help(Text("Ô thấp hơn"))
            Slider(
                value: Binding(
                    get: { Double(shape.step) },
                    set: { shapeRaw = QuickBoardShape(step: Int(saturating: $0.rounded())).rawValue }),
                in: 0...Double(QuickBoardShape.allCases.count - 1), step: 1
            )
            .controlSize(.mini)
            .tint(Palette.text3)
            .frame(width: 64)
            .accessibilityLabel(Text("Chiều cao ô Bảng bấm nhanh"))
            .accessibilityValue(Text(verbatim: shape.ratioLabel))
            Button {
                shapeRaw = shape.taller.rawValue
            } label: {
                Image(systemName: "rectangle.portrait").font(.system(size: 11))
            }
            .buttonStyle(.hoverPlain)
            .help(Text("Ô cao hơn"))
        }
        .foregroundStyle(Palette.text3)
        .fixedSize()
        .help(Text(verbatim: UIText.s("Chiều cao ô: %@. Ô cao thì hình cắt bớt hai bên.", shape.ratioLabel)))
    }

    // MARK: - Hàng ô

    private func row(_ slots: [QuickBoardResolver.Slot], page: Int) -> some View {
        let showsPlus = slots.count < QuickBoard.pageSize
        let count = slots.count + (showsPlus ? 1 : 0)
        let width = QuickBoardShape.cellWidth(rowWidth: rowWidth, count: count)
        let height = shape.height
        return HStack(spacing: QuickBoardShape.gap) {
            ForEach(slots, id: \.index) { slot in
                QuickSlotCard(slot: slot, width: width, height: height)
            }
            if showsPlus {
                QuickAddCell(position: page * QuickBoard.pageSize + slots.count, width: width, height: height)
            }
        }
        // `minWidth: 0`: khung theo bề rộng được đưa xuống, không theo tổng bề rộng ô. Thiếu nó, khung không bao giờ hẹp
        // hơn hàng ô vừa dựng, nên giãn khung Media ra rồi thu lại thì bề rộng đo được vẫn giữ số lớn, ô không co và ô cuối
        // bị đẩy ra ngoài (Phuoc 02/01 19:00).
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .frame(height: height)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            rowWidth = $0
        }
    }
}

/// Nấc chiều cao ô Bảng bấm nhanh (mẫu 2027-01-01): tỉ lệ của ô ở bề rộng tự nhiên 144 điểm. Chiều cao giữ nguyên khi
/// thêm ô; chỉ bề rộng co lại.
enum QuickBoardShape: String, CaseIterable, Sendable {
    /// 2:1, cao 72 (mặc định, Phuoc 2027-01-01 "ô mặc định theo tỉ lệ 2:1").
    case wide
    /// 16:9, cao 81.
    case video
    /// 4:3, cao 108.
    case classic
    /// 1:1, cao 144.
    case square

    static let storageKey = "live.quickBoard.shape"
    /// Bề rộng tự nhiên của ô khi hàng còn chỗ.
    static let naturalWidth: CGFloat = 144
    /// Khe giữa hai ô.
    static let gap: CGFloat = 6
    /// Ô hẹp nhất (cửa sổ 1180, đủ 9 ô).
    static let minimumWidth: CGFloat = 30

    init(step: Int) {
        let cases = Self.allCases
        self = cases[min(max(step, 0), cases.count - 1)]
    }

    var step: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    var shorter: QuickBoardShape { QuickBoardShape(step: step - 1) }
    var taller: QuickBoardShape { QuickBoardShape(step: step + 1) }

    /// Tỉ lệ rộng : cao.
    var ratio: (width: CGFloat, height: CGFloat) {
        switch self {
        case .wide: return (2, 1)
        case .video: return (16, 9)
        case .classic: return (4, 3)
        case .square: return (1, 1)
        }
    }

    var ratioLabel: String {
        let (width, height) = ratio
        return "\(Int(width)):\(Int(height))"
    }

    var height: CGFloat {
        (Self.naturalWidth * ratio.height / ratio.width).rounded()
    }

    /// Nấc có chiều cao ô gần `height` nhất (kéo vạch dưới khay Bảng bấm nhanh).
    static func nearest(height: CGFloat) -> QuickBoardShape {
        guard height.isFinite else { return .wide }
        return allCases.min { abs($0.height - height) < abs($1.height - height) } ?? .wide
    }

    /// Bề rộng mỗi ô khi hàng có `count` ô (kể cả ô "+") trong bề rộng `rowWidth`: tự nhiên nếu đủ chỗ, không thì chia
    /// đều.
    static func cellWidth(rowWidth: CGFloat, count: Int) -> CGFloat {
        guard count > 0, rowWidth.isFinite, rowWidth > 0 else { return naturalWidth }
        let shared = (rowWidth - CGFloat(count - 1) * gap) / CGFloat(count)
        return max(minimumWidth, min(naturalWidth, shared.rounded(.down)))
    }
}

/// Nút một trang của Bảng bấm nhanh.
private struct QuickPageTab: View {
    let page: Int
    let isSelected: Bool
    let count: Int
    let hasLive: Bool
    @Environment(AppEnvironment.self) private var environment
    @State private var isTargeted = false

    var body: some View {
        Button {
            environment.showQuickBoardPage(page)
        } label: {
            VStack(spacing: 1) {
                Text(verbatim: "\(page + 1)")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(isSelected ? Palette.text : Palette.text3)
                Circle()
                    .fill(hasLive ? Palette.accent : (count > 0 ? Palette.text3 : Color.clear))
                    .frame(width: 4, height: 4)
            }
            // 28 × 24: Phuoc 02/01 19:03 "số bấm 4 trang nhỏ quá" (trước 20 × 18, chữ 10,5).
            .frame(width: 28, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 3)
                    .fill(isTargeted ? Palette.accent.opacity(0.25) : (isSelected ? Palette.bgPressed : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help(Text(verbatim: UIText.s("Trang %@ · %@ ô · ⌃⇧%@", "\(page + 1)", "\(count)", "\(page + 1)")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .dropDestination(for: String.self) { values, _ in
            guard let value = values.first else { return false }
            let end = environment.library?.quickBoard.items(onPage: page).count ?? 0
            let dropped = environment.dropOnQuickBoard(value, at: page * QuickBoard.pageSize + end)
            if dropped { environment.showQuickBoardPage(page) }
            return dropped
        } isTargeted: {
            isTargeted = $0
        }
    }
}

/// Ô "+" cuối hàng: bấm để ghim Thao tác nhanh, thả media, trang, bài hát vào để ghim vào cuối trang.
private struct QuickAddCell: View {
    let position: Int
    let width: CGFloat
    let height: CGFloat
    @Environment(AppEnvironment.self) private var environment
    @State private var isTargeted = false
    @State private var isHovered = false
    @State private var isAdding = false

    var body: some View {
        // Cả ô là một nút (Phuoc 01/01: "chỉ cho click vào dấu +, chứ chưa cho click vào ô có dấu +"): `Menu` kiểu nút
        // của macOS chỉ nhận bấm trên nhãn, nên ô mở bảng nổi chọn nội dung; chuột phải vẫn có menu cũ.
        Button {
            isAdding = true
        } label: {
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(
                    // `lineStrong` trùng màu nút (#2A2C33) nên gần như mất trên nền khung: dùng chữ mờ cho nét đứt.
                    isTargeted || isAdding
                        ? Palette.accent : (isHovered ? Palette.text3 : Palette.text3.opacity(0.5)),
                    style: StrokeStyle(lineWidth: 1, dash: isTargeted ? [] : [3, 2])
                )
                .background(
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .fill(isHovered || isAdding ? Palette.bgHover.opacity(0.55) : Color.clear)
                )
                .overlay {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .light))
                        .foregroundStyle(isHovered || isTargeted || isAdding ? Palette.text2 : Palette.text3)
                }
                .frame(width: width, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .contextMenu { QuickBoardAddMenu(index: position) }
        .popover(isPresented: $isAdding, arrowEdge: .bottom) {
            QuickAddPanel(position: position) { isAdding = false }
        }
        .onChange(of: isAdding) { _, open in
            if !open { QuickPopoverFocus.release() }
        }
        .onHover { isHovered = $0 }
        .help(
            Text(
                verbatim: UIText.s(
                    "Thêm ô ⌃%@: kéo media, trang, bài hát vào đây, hoặc bấm để ghim Thao tác nhanh",
                    "\(position % QuickBoard.pageSize + 1)"))
        )
        .accessibilityLabel(Text("Thêm ô"))
        .dropDestination(for: String.self) { values, _ in
            guard let value = values.first else { return false }
            return environment.dropOnQuickBoard(value, at: position)
        } isTargeted: {
            isTargeted = $0
        }
    }
}

/// Trình đơn ghim Thao tác nhanh vào bảng (ô "+", đầu bảng).
private struct QuickBoardAddMenu: View {
    /// Vị trí tuyệt đối; `nil` là cuối trang đang mở.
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
                    if let index {
                        environment.pinQuickTarget(.macro(macro.id), at: index)
                    } else {
                        environment.toggleQuickPin(.macro(macro.id))
                    }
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
            environment.openMacroCapture(pinAt: index)
        } label: {
            Text("Lưu đang chiếu thành ô… (⌃⌥⌘S)")
        }
        .disabled(environment.library == nil)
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

/// Một ô của Bảng bấm nhanh: bấm là chạy; chuột phải để đổi tên, đổi hình, đổi lớp đích, dời, gỡ; kéo để sắp lại hay
/// thả vào nút trang để chuyển trang.
struct QuickSlotCard: View {
    let slot: QuickBoardResolver.Slot
    let width: CGFloat
    let height: CGFloat
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false
    @State private var isTargeted = false
    @State private var isEditing = false

    /// Ô thấp hơn mức này thì không in nhãn (nhãn đè số).
    static let labelMinHeight: CGFloat = 34
    /// Ô hẹp hơn mức này thì ẩn nhãn (phương án D: ô co giãn, ô hẹp chỉ còn số).
    static let labelMinWidth: CGFloat = 56
    /// Ô hẹp hơn mức này thì bỏ biểu tượng lớp ở góc.
    static let tagMinWidth: CGFloat = 52

    private var keyNumber: Int { slot.index % QuickBoard.pageSize + 1 }

    /// Bảng Sửa ô mở từ chuột phải hay từ `⌘K` ("Sửa ô ⌃n: …").
    private var editorShown: Binding<Bool> {
        Binding(
            get: { isEditing || environment.editingQuickItemID == slot.item.id },
            set: { shown in
                guard !shown else { return }
                isEditing = false
                if environment.editingQuickItemID == slot.item.id { environment.editingQuickItemID = nil }
            })
    }
    private var appearance: QuickAppearance? { slot.item.appearance }
    private var tones: QuickTones { QuickTones(hex: appearance?.color) }

    var body: some View {
        let title = QuickBoardEdit.title(for: slot, environment: environment)
        // Mỗi lớp đóng khung đúng cỡ ô: ảnh phủ kín (`.fill`) rộng hơn ô không được đẩy ZStack rộng ra, kẻo nhãn canh
        // giữa theo bề rộng ảnh và mất phần đầu (Mac Studio 01/01: ô 1:1 hiện "ĐẦU BUỔI NHÓM…" thay vì "VIDEO MỞ…").
        ZStack {
            picture(title: title)
                .frame(width: width, height: height)
                .clipped()
            if let symbol = appearance?.symbol {
                Image(systemName: symbol)
                    .font(.system(size: min(height, width) * 0.22, weight: .regular))
                    .foregroundStyle(tones.label)
                    .padding(5)
                    .frame(width: width, height: height, alignment: .topLeading)
                    .accessibilityHidden(true)
            }
            number
            if slot.isActive {
                QuickPulse(animates: !reduceMotion && activePlayback?.pausedAt == nil) {
                    pulseFace
                }
                .allowsHitTesting(false)
            }
            if height >= Self.labelMinHeight, width >= Self.labelMinWidth {
                Text(verbatim: title.uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .kerning(0.2)
                    .foregroundStyle(tones.label)
                    .shadow(color: .black.opacity(0.55), radius: 0, x: 0, y: -1)
                    .shadow(color: tones.highlight, radius: 0, x: 0, y: 1)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 4)
                    .frame(width: width, height: height, alignment: .bottom)
            }
        }
        .frame(width: width, height: height)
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
        .overlay(alignment: .topTrailing) { cornerBadge }
        .opacity(slot.isAvailable ? 1 : 0.55)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { environment.runQuickPosition(slot.index) }
        // Ô media kéo được lên hàng Lớp phủ, Clip, Nền như thẻ media (thử trên Mac 2026-12-03), sang ô khác của bảng để
        // sắp lại, hay vào nút trang để chuyển trang; ô trang, bài, thao tác kéo bằng mã ô.
        .draggableMedia(dragValue)
        .dropDestination(for: String.self) { values, _ in
            guard let value = values.first else { return false }
            return environment.dropOnQuickBoard(value, at: slot.index)
        } isTargeted: {
            isTargeted = $0
        }
        .contextMenu { menu }
        .help(Text(verbatim: helpText(title)))
        .popover(isPresented: editorShown, arrowEdge: .bottom) {
            QuickCellEditor(itemID: slot.item.id) { editorShown.wrappedValue = false }
        }
        .onChange(of: editorShown.wrappedValue) { _, open in
            if !open { QuickPopoverFocus.release() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "⌃\(keyNumber) \(title)"))
        .accessibilityAddTraits(slot.isActive ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Hình

    /// Nền của ô: ảnh riêng, màu riêng, hay hình của đích; luôn phủ kín và cắt hai bên khi ô cao.
    @ViewBuilder private func picture(title: String) -> some View {
        if let image = appearance?.image, let info = environment.library?.media[image] {
            QuickPressedThumbnail(info: info)
                .onAppear { requestThumbnail(info) }
        } else if let rgb = appearance?.color.flatMap(QuickTones.rgb) {
            QuickPressedImages.tone(rgb)
        } else {
            content(title: title)
        }
    }

    /// Số phím lớn dập giữa ô, kiểu Ép tối (Phuoc chọn 2027-01-02, mẫu `so-dap-moi` hướng 1): hình ô đã ép về dải
    /// tối, số sáng ngả theo sắc chủ đạo của hình. Dập chìm theo ``QuickDeboss``. Ô đang lên: số thường mờ đi để nhịp
    /// thở (số trắng, hình tối) khác hẳn các ô khác.
    private var number: some View {
        let style = QuickDeboss.style(forKey: keyNumber)
        let face = numberFace(maxDarkening: style.gradient)
        return Text(verbatim: "\(keyNumber)")
            .font(.system(size: numberSize, weight: .heavy))
            .foregroundStyle(style.fill(top: face.top, bottom: face.bottom, size: numberSize))
            .shadow(color: .black.opacity(style.outerShadow), radius: 0, x: 0, y: -1)
            .shadow(color: style.rimColor(face.bottom), radius: 0, x: 0, y: 1)
            .opacity(slot.isActive ? 0.45 : 1)
            .offset(y: -height * 0.06)
            .accessibilityHidden(true)
    }

    /// Mặt sáng của nhịp thở: hình tối lại, số trắng phát quang cam, viền cam sáng hơn.
    private var pulseFace: some View {
        ZStack {
            Color.black.opacity(0.7)
            Text(verbatim: "\(keyNumber)")
                .font(.system(size: numberSize, weight: .heavy))
                .foregroundStyle(.white)
                .shadow(color: Palette.accent, radius: 6)
                .shadow(color: Palette.accent.opacity(0.7), radius: 14)
                .offset(y: -height * 0.06)
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(Palette.accent, lineWidth: 2)
                .shadow(color: Palette.accent, radius: 4)
        }
    }

    /// Mặt số (đỉnh, đáy): theo sắc chủ đạo và điểm sáng nhất của hình ô (ảnh đã ép xong), của màu riêng, hay của ô
    /// biểu tượng. Đỉnh tối đi tới `maxDarkening` nhưng không dưới 4,5:1 (``QuickPressedTone/face``).
    private func numberFace(maxDarkening: Double) -> (top: Color, bottom: Color) {
        if let rgb = appearance?.color.flatMap(QuickTones.rgb), appearance?.image == nil {
            return QuickPressedImages.face(dominant: rgb, brightest: rgb, maxDarkening: maxDarkening)
        }
        guard let media = pictureMedia else {
            return QuickPressedImages.face(
                dominant: QuickTones.raised, brightest: QuickTones.raised, maxDarkening: maxDarkening)
        }
        let thumbs = environment.mediaThumbnails
        let _ = thumbs.revision
        guard let source = thumbs.image(for: media),
            let pressed = QuickPressedImages.shared.pressed(media, source: source)
        else { return QuickPressedImages.neutralFace(maxDarkening: maxDarkening) }
        return QuickPressedImages.face(
            dominant: pressed.dominant, brightest: pressed.brightest, maxDarkening: maxDarkening)
    }

    /// Media có ảnh làm hình ô: ảnh riêng của ô, không thì media đích (trừ âm thanh).
    private var pictureMedia: MediaID? {
        if let image = appearance?.image, environment.library?.media[image] != nil { return image }
        guard appearance?.color == nil, case .media(let id, let layer) = slot.item.target, layer != .audio,
            let info = environment.library?.media[id], info.kind != .audio, !info.isGeneratedBackground
        else { return nil }
        return id
    }

    private var numberSize: CGFloat {
        min(height * 0.72, width * 1.1)
    }

    /// Góc trên phải: dấu mất đích, không thì dấu Gói (ô Gói, cách 1 của mẫu `goi-loi-tat`: biểu tượng chồng lớp trên
    /// nền xám sáng, không cam vì cam là "đang lên"), không thì biểu tượng lớp của ô (khi ô đủ rộng).
    @ViewBuilder private var cornerBadge: some View {
        if !slot.isAvailable {
            badge(Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 8)))
                .foregroundStyle(Palette.late)
                .padding(3)
                .accessibilityLabel(Text("Mất đích"))
        } else if slot.item.isPackage {
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(Palette.text)
                .frame(width: 14, height: 14)
                .background(RoundedRectangle(cornerRadius: 3).fill(QuickTones.packageChip))
                .padding(3)
                .help(Text("Gói"))
        } else if width >= Self.tagMinWidth, let kind = layerKind {
            badge(LayerTag(kind: kind, size: 10)).padding(3)
        }
    }

    private func badge(_ content: some View) -> some View {
        content
            .foregroundStyle(.white)
            .padding(.horizontal, 2)
            .frame(minWidth: 14, minHeight: 14)
            .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.62)))
    }

    private func requestThumbnail(_ info: MediaAssetInfo) {
        environment.mediaThumbnails.request(
            info, file: environment.content?.mediaURL(info.id), libraryRoot: environment.library?.root)
    }

    /// Hình của đích: ảnh thu nhỏ của media (phủ kín), không thì biểu tượng trên nền tối.
    @ViewBuilder private func content(title: String) -> some View {
        switch slot.item.target {
        case .media(let id, let layer):
            if let info = environment.library?.media[id] {
                if layer == .audio || info.kind == .audio {
                    symbol("waveform")
                } else {
                    QuickPressedThumbnail(info: info, isMissing: !slot.isAvailable)
                        .onAppear { requestThumbnail(info) }
                }
            } else {
                symbol("exclamationmark.triangle")
            }
        case .slide, .document:
            symbol("text.alignleft")
        case .macro:
            symbol("bolt")
        case .ledCountdown:
            symbol("stopwatch")
        case .zoomRibbon:
            symbol("rectangle.split.3x1")
        case .input:
            symbol("video")
        }
    }

    /// Ô không có ảnh thu nhỏ: biểu tượng nhỏ ở góc trên trái trên nền tối (số giữa ô vẫn rõ).
    private func symbol(_ name: String) -> some View {
        ZStack(alignment: .topLeading) {
            QuickPressedImages.tone(QuickTones.raised)
            if appearance?.symbol == nil {
                Image(systemName: name)
                    .font(.system(size: 11, weight: .light))
                    .foregroundStyle(Palette.text2)
                    .padding(5)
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

    /// Thời lượng video, âm thanh ("4:10"), cho chú giải.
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
        return isHovered ? Palette.text3 : .clear
    }

    private func helpText(_ title: String) -> String {
        var parts = [title]
        if let kind = QuickBoardEdit.kindLabel(slot.item.target) { parts.append(kind) }
        if let key = environment.keyLabel(.quickSlot(slot.index % QuickBoard.pageSize)) { parts.append(key) }
        if let duration { parts.append(duration) }
        if !slot.isAvailable { parts.append(String(localized: "đích đã xoá")) }
        if slot.isPinned { parts.append(String(localized: "đã ghim")) }
        return parts.joined(separator: " · ")
    }

    /// Ô media: mã media (kéo lên hàng Lớp như thẻ media). Ô ghim khác: `quick:<mã ô>`. Ô tự lấp khác: không kéo.
    private var dragValue: String? {
        if case .media(let id, _) = slot.item.target { return id.rawValue }
        return slot.isPinned ? QuickBoardEdit.dragValue(for: slot.item.id) : nil
    }

    /// Ngăn của media trong ô. Ô âm thanh, trang, bài, Thao tác nhanh: `nil`.
    private var slotRole: MediaRole? {
        guard case .media(let id, let layer) = slot.item.target, layer != .audio,
            let info = environment.library?.media[id]
        else { return nil }
        if info.role == nil && layer == .overlay { return .overlay }
        return environment.mediaRole(of: info)
    }

    // MARK: - Trình đơn

    @ViewBuilder private var menu: some View {
        let editable = environment.canEditQuickBoard
        if slot.isPinned {
            Button {
                isEditing = true
            } label: {
                Text("Sửa ô…")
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
            Divider()
            let column = slot.index % QuickBoard.pageSize
            let hasNext = environment.library?.quickBoard.item(at: slot.index + 1) != nil
            Button {
                environment.moveQuickItem(slot.item.id, to: slot.index - 1)
            } label: {
                Text("Dời sang trái")
            }
            .disabled(!editable || column == 0)
            Button {
                environment.moveQuickItem(slot.item.id, to: slot.index + 1)
            } label: {
                Text("Dời sang phải")
            }
            .disabled(!editable || column == QuickBoard.pageSize - 1 || !hasNext)
            Menu {
                ForEach(0..<QuickBoard.pageCount, id: \.self) { page in
                    let count = environment.library?.quickBoard.items(onPage: page).count ?? 0
                    Button {
                        environment.moveQuickItem(slot.item.id, to: page * QuickBoard.pageSize + count)
                    } label: {
                        Text(verbatim: UIText.s("Trang %@", "\(page + 1)"))
                    }
                    .disabled(page == QuickBoard.page(of: slot.index) || count >= QuickBoard.pageSize)
                }
            } label: {
                Text("Chuyển sang trang")
            }
            .disabled(!editable)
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
        Divider()
        AssignShortcutMenuItem(action: .quickSlot(slot.index % QuickBoard.pageSize))
    }
}

/// Màu nhãn của ô có màu riêng (mẫu: `tones()`): nhãn trộn trắng 78%, đường sáng trộn trắng 55%. Ô không có màu
/// riêng: nhãn trắng. Nền và số của ô theo Ép tối (``QuickPressedImages``).
struct QuickTones {
    /// Màu gốc (ô chọn màu trong Hình ô); trên ô thì nền là bản ép tối của màu này.
    let base: Color
    let label: Color
    let highlight: Color

    init(hex: String?) {
        guard let hex, let rgb = Self.rgb(hex) else {
            base = Palette.bgRaised
            label = Color.white.opacity(0.94)
            highlight = Color.white.opacity(0.22)
            return
        }
        base = Self.color(rgb)
        label = Self.color(Self.mix(rgb, toward: 1, by: 0.78))
        highlight = Self.color(Self.mix(rgb, toward: 1, by: 0.55), opacity: 0.35)
    }

    /// "#RRGGBB" → ba kênh 0...1; sai dạng: `nil`.
    static func rgb(_ hex: String) -> (Double, Double, Double)? {
        guard let valid = QuickAppearance.validColor(hex), let value = UInt32(valid.dropFirst(), radix: 16) else {
            return nil
        }
        return (
            Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255
        )
    }

    typealias RGB = (Double, Double, Double)

    /// `Palette.bgRaised` (#2A2C33), nền của ô không có hình, trước khi ép tối.
    static let raised: RGB = (0x2A / 255.0, 0x2C / 255.0, 0x33 / 255.0)
    /// Nền dấu Gói ở góc ô (#4A4D57, một tầng trên nền bấm).
    static let packageChip = Color(red: 0x4A / 255.0, green: 0x4D / 255.0, blue: 0x57 / 255.0)

    static func mix(_ rgb: RGB, toward target: Double, by amount: Double) -> RGB {
        (
            rgb.0 + (target - rgb.0) * amount, rgb.1 + (target - rgb.1) * amount,
            rgb.2 + (target - rgb.2) * amount
        )
    }

    private static func color(_ rgb: (Double, Double, Double), opacity: Double = 1) -> Color {
        Color(.sRGB, red: rgb.0, green: rgb.1, blue: rgb.2, opacity: opacity)
    }
}

/// Bảng "Hình ô" (chuột phải ô › Hình ô…): Media (hình của đích), Biểu tượng (màu + biểu tượng), Ảnh (ảnh trong thư
/// viện). Đổi là lưu ngay.
struct QuickAppearanceSection: View {
    let itemID: UUID
    @Environment(AppEnvironment.self) private var environment
    /// Chế độ vừa chọn ở thanh phân đoạn (thư viện chưa có ảnh thì chọn Ảnh chưa lưu gì).
    @State private var picked: Mode?

    enum Mode: Hashable {
        case media
        case symbol
        case image
    }

    /// Tám màu của mẫu.
    static let colors = ["#C0392B", "#D35400", "#B7950B", "#1E8449", "#148F77", "#1F618D", "#6C3483", "#5D6D7E"]
    /// Mười hai biểu tượng của mẫu.
    static let symbols = [
        "mic", "music.note", "cross", "clock", "heart", "book", "bell", "video", "star", "gift", "person.2",
        "sun.max",
    ]

    private var item: QuickItem? {
        environment.library?.quickBoard.pinned.first { $0.id == itemID }
    }

    private var mode: Mode {
        if let picked { return picked }
        guard let appearance = item?.appearance else { return .media }
        return appearance.image != nil ? .image : .symbol
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Thanh phân đoạn của app (vạch cam), giãn đúng bề ngang bảng. `Picker(.segmented)` của hệ thống đòi bề
            // ngang riêng lớn hơn bảng nổi nên đẩy cả bảng tràn, cắt mép trái, và tô xanh dương hệ thống (ảnh Phuoc 01/01).
            SegmentedChoice(
                options: [
                    .init(value: Mode.media, title: UIText.s("Media")),
                    .init(value: Mode.symbol, title: UIText.s("Biểu tượng")),
                    .init(value: Mode.image, title: UIText.s("Ảnh")),
                ],
                selection: Binding(get: { mode }, set: { choose($0) }),
                accessibilityTitle: Text("Hình ô"),
                small: true,
                fills: true
            )
            .frame(maxWidth: .infinity)
            switch mode {
            case .media:
                Text("Ô dùng hình của media, trang hay bài đã ghim.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            case .symbol:
                symbolPicker
            case .image:
                imagePicker
            }
        }
    }

    private var symbolPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(Self.colors, id: \.self) { hex in
                    let selected = item?.appearance?.color == hex
                    Button {
                        update { $0.color = hex }
                    } label: {
                        Circle()
                            .fill(QuickTones(hex: hex).base)
                            .frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: selected ? 2 : 0))
                    }
                    .buttonStyle(.hoverPlain)
                    .accessibilityLabel(Text(verbatim: hex))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 6), count: 6), spacing: 6) {
                ForEach(Self.symbols, id: \.self) { name in
                    let selected = item?.appearance?.symbol == name
                    Button {
                        update { $0.symbol = name }
                    } label: {
                        Image(systemName: name)
                            .font(.system(size: 13))
                            .frame(width: 30, height: 26)
                            .background(
                                RoundedRectangle(cornerRadius: 4).fill(selected ? Palette.bgPressed : Palette.bgRaised))
                    }
                    .buttonStyle(.hoverPlain)
                    .accessibilityLabel(Text(verbatim: name))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    /// Ảnh tĩnh trong thư viện, xếp theo tên.
    private var imagePicker: some View {
        let images =
            (environment.library?.media.values).map { values in
                values.filter { $0.kind == .image }
                    .sorted { $0.originalName.localizedStandardCompare($1.originalName) == .orderedAscending }
            } ?? []
        return Group {
            if images.isEmpty {
                Text("Thư viện chưa có ảnh nào.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(72), spacing: 6), count: 3), spacing: 6) {
                        ForEach(images, id: \.id) { info in
                            let selected = item?.appearance?.image == info.id
                            Button {
                                update { $0.image = info.id }
                            } label: {
                                MediaThumbnailView(info: info, bare: true)
                                    .frame(width: 72, height: 40)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4)
                                            .strokeBorder(Palette.accent, lineWidth: selected ? 2 : 0))
                            }
                            .buttonStyle(.hoverPlain)
                            .help(Text(verbatim: info.originalName))
                            .onAppear {
                                environment.mediaThumbnails.request(
                                    info, file: environment.content?.mediaURL(info.id),
                                    libraryRoot: environment.library?.root)
                            }
                        }
                    }
                }
                .frame(height: 140)
                .thinScrollers()
            }
        }
    }

    private func choose(_ mode: Mode) {
        picked = mode
        switch mode {
        case .media:
            environment.setQuickAppearance(itemID, nil)
        case .symbol:
            if item?.appearance?.image != nil || item?.appearance == nil {
                environment.setQuickAppearance(itemID, QuickAppearance(color: Self.colors[5], symbol: "star"))
            }
        case .image:
            // Ảnh và màu, biểu tượng không dùng chung: chọn ảnh đầu tiên của thư viện, chưa có ảnh thì chưa lưu gì.
            if item?.appearance?.image == nil, let first = firstImage {
                environment.setQuickAppearance(itemID, QuickAppearance(image: first))
            }
        }
    }

    private var firstImage: MediaID? {
        environment.library?.media.values
            .filter { $0.kind == .image }
            .min { $0.originalName.localizedStandardCompare($1.originalName) == .orderedAscending }?.id
    }

    /// Sửa màu, biểu tượng hay ảnh. Ảnh riêng thay cho màu và biểu tượng, và ngược lại.
    private func update(_ change: (inout QuickAppearance) -> Void) {
        var appearance = item?.appearance ?? QuickAppearance()
        let before = appearance
        change(&appearance)
        if appearance.image != before.image, appearance.image != nil {
            appearance.color = nil
            appearance.symbol = nil
        } else if appearance.color != before.color || appearance.symbol != before.symbol {
            appearance.image = nil
        }
        environment.setQuickAppearance(itemID, appearance)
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

/// Nhịp thở của ô đang lên màn: mặt sáng (`content`) mờ rõ 0 ↔ 1, nhịp 1,6 giây như mẫu. Chạy bằng Core Animation như
/// ``LiveBreathView``: SwiftUI không vẽ lại mỗi khung. Giảm chuyển động hay media tạm dừng: mặt sáng đứng yên.
private struct QuickPulse<Content: View>: NSViewRepresentable {
    var animates: Bool
    @ViewBuilder var content: Content

    func makeNSView(context: Context) -> QuickPulseView {
        QuickPulseView(rootView: AnyView(content))
    }

    func updateNSView(_ view: QuickPulseView, context: Context) {
        view.update(rootView: AnyView(content), animates: animates)
    }
}

final class QuickPulseView: NSView {
    static let period: CFTimeInterval = 1.6
    private static let pulseKey = "pulse"
    private let plate = NSView()
    private let host: NSHostingView<AnyView>
    private var animates = true

    init(rootView: AnyView) {
        host = NSHostingView(rootView: rootView)
        super.init(frame: .zero)
        wantsLayer = true
        plate.wantsLayer = true
        addSubview(plate)
        plate.addSubview(host)
        restartPulse()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(rootView: AnyView, animates: Bool) {
        host.rootView = rootView
        guard animates != self.animates else { return }
        self.animates = animates
        restartPulse()
    }

    override func layout() {
        super.layout()
        plate.frame = bounds
        host.frame = plate.bounds
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        restartPulse()
    }

    private func restartPulse() {
        guard let layer = plate.layer else { return }
        layer.removeAnimation(forKey: Self.pulseKey)
        layer.opacity = 1
        guard animates, window != nil else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 0
        pulse.toValue = 1
        pulse.duration = Self.period / 2
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(pulse, forKey: Self.pulseKey)
    }
}

/// Bảng nổi của Bảng bấm nhanh đóng thì không để con trỏ gõ rơi vào ô chữ nào của cửa sổ (Mac Studio 02/01: sau `↩`
/// con trỏ nhảy vào ô "Thông báo cho người đứng trên bục", phím tắt khi đang nhóm thành chữ). Trả về cửa sổ, để phím
/// Trực tiếp chạy như trước khi mở bảng.
enum QuickPopoverFocus {
    @MainActor static func release() {
        DispatchQueue.main.async {
            guard let window = NSApp.keyWindow, window.firstResponder is NSText
            else { return }
            window.makeFirstResponder(nil)
        }
    }
}

/// Độ dập chìm của số phím (coordinator 2027-01-02 sau ảnh Mac Studio: bản bóng trong cứng gãy nét số 4, 5, 6).
///
/// Mặc định là mức ``deeper``: chiều sâu đến từ thân số chuyển sắc dọc (trên tối, dưới sáng, như mặt lõm hứng sáng từ
/// trên) và bóng trong mềm lệch 1,3 điểm, nhoè 2, không dày theo cỡ số. Vùng tối chỉ rộng chừng 2 đến 3 điểm và nhạt
/// dần, nên không cắt ngang nét ngang của số 5 (dày khoảng 6 điểm ở cỡ ô 2:1) hay tạo bậc trong khe số 4, 6 như bóng
/// cứng nhoè 0,4 lệch 8 % cỡ số. Mép dưới ngoài là đường sáng 1 điểm cùng sắc với số (lấy từ màu ô), không phải trắng.
///
/// Bản Debug so các mức trong một lần chụp: `TC_DIAG_QUICK_DEBOSS=cycle` (ô ⌃1 mức 0, ⌃2 mức 1, ⌃3 mức 2, ⌃4 mức 3,
/// ⌃5 lại mức 0…), hay `TC_DIAG_QUICK_DEBOSS=0…3` cho mọi ô một mức.
struct QuickDeboss {
    /// Đậm của bóng trong mép trên.
    var inner: Double
    /// Nhoè và lệch của bóng trong; `grow` là phần lệch thêm theo cỡ số (chỉ mức cứng cũ).
    var blur: CGFloat
    var offset: CGFloat
    var grow: CGFloat = 0
    /// Đỉnh thân số tối đi tối đa bao nhiêu (0: không chuyển sắc); hình sáng thì ít hơn để còn 4,5:1.
    var gradient: Double
    var outerShadow: Double
    /// Đường sáng mép dưới: đục bao nhiêu; `white` thì trắng như bản cũ, không thì cùng sắc với số.
    var rim: Double
    var whiteRim = false

    /// Mức 0: bản 98fdfa8d (bóng cứng nhẹ, trông phẳng ở màn 1x).
    static let flat = QuickDeboss(
        inner: 0.8, blur: 0.8, offset: 1.2, grow: 0.045, gradient: 0, outerShadow: 0.35, rim: 0.22, whiteRim: true)
    /// Mức 1: mềm, thân chuyển sắc (ảnh Mac Studio 02/01: vẫn hơi phẳng).
    static let soft = QuickDeboss(inner: 0.5, blur: 1.75, offset: 1, gradient: 0.2, outerShadow: 0.3, rim: 0.35)
    /// Mức 2, mặc định (coordinator chọn 2027-01-02 sau ảnh Mac Studio, giả định chờ Phuoc, dễ đổi): sâu hơn mức 1
    /// một bậc, vẫn mềm.
    static let deeper = QuickDeboss(inner: 0.58, blur: 2, offset: 1.3, gradient: 0.3, outerShadow: 0.4, rim: 0.42)
    /// Mức 3: bản ad713256 (quá tay, gãy nét), chỉ để so.
    static let hard = QuickDeboss(
        inner: 0.95, blur: 0.4, offset: 2, grow: 0.08, gradient: 0, outerShadow: 0.5, rim: 0.3, whiteRim: true)

    static let levels = [flat, soft, deeper, hard]

    static func style(forKey key: Int) -> QuickDeboss {
        #if DEBUG
            switch diagnostic {
            case "cycle": return levels[(max(key, 1) - 1) % levels.count]
            case let value?: if let level = Int(value), levels.indices.contains(level) { return levels[level] }
            case nil: break
            }
        #endif
        return deeper
    }

    #if DEBUG
        private static let diagnostic = ProcessInfo.processInfo.environment["TC_DIAG_QUICK_DEBOSS"]
    #endif

    /// Mặt số: đỉnh tối, đáy là màu số (``QuickPressedTone/face`` đã chặn đỉnh ở 4,5:1 theo nền từng ô), kèm bóng
    /// trong ở mép trên.
    func fill(top: Color, bottom: Color, size: CGFloat) -> some ShapeStyle {
        LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
            .shadow(.inner(color: .black.opacity(inner), radius: blur, x: 0, y: max(offset, size * grow)))
    }

    func rimColor(_ color: Color) -> Color {
        whiteRim ? .white.opacity(rim) : color.opacity(rim)
    }
}
