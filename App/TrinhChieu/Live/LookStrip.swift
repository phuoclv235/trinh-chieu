import AppKit
import CoreModel
import SwiftUI

/// Ô Cảnh ở dải màn hình (T1.20, thu gọn 20/12 theo phương án B Phuoc chọn): lưới hai cột, ô nằm ngang có hình thu nhỏ
/// vẽ từ các vùng của cảnh (``LookThumbnail``) bên trái, tên tới hai dòng bên phải, số phím ở góc; ô rộng ra (ô khác
/// gập) thì thêm cột. Dải trên cùng phương án B (Phuoc 2026-12-20): hình thu nhỏ 50 × 28 cao bằng hai dòng tên, mỗi
/// vùng tô màu theo loại (``LookThumbnail/Tint``), số phím ở góc trên phải, cột tự thêm theo bề rộng tối thiểu 130.
/// Bấm một ô là LED đổi cảnh ngay; chín cảnh đầu có `⌃⌥1` đến `⌃⌥9`. Chuột phải trên ô để
/// nhân bản, đổi tên, xoá, ẩn hoặc mở trình soạn cảnh. Nút "Chọn cảnh" tick các cảnh hiện ở đây; cảnh đang lên LED mà
/// đã ẩn vẫn hiện cuối lưới (không số) để bạn luôn thấy màn đang chiếu. Nhiều cảnh hơn chỗ chứa thì ô cuộn dọc.
struct LookStrip: View {
    /// Ô thấp (cửa sổ hẹp hơn 1700).
    var compact = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    /// Ô rộng tối thiểu 130 (hình 50 + tên hai dòng): hai cột ở ô ~300, thêm cột khi ô rộng ra.
    private let columns = [GridItem(.adaptive(minimum: 130), spacing: 4)]

    var body: some View {
        let all = environment.availableLooks(for: .program)
        let shown = environment.stripLooks()
        let current = environment.currentLookID(for: .program)
        let awaiting = environment.lookAwaitingReturn
        // Cảnh đang lên LED luôn hiện, kể cả Cảnh dựng sẵn đã xoá mà một trang hay mục đã gắn vẫn đưa lên.
        let extra =
            shown.contains { $0.id == current }
            ? [] : environment.availableLooks(for: .program, includingRemoved: true).filter { $0.id == current }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                BandFoldButton()
                Text("Cảnh").blockTitleStyle()
                    // Không gãy chữ (English 1180: "LOO / K"); nút bên cạnh co lại trước.
                    .lineLimit(1)
                    .fixedSize()
                    .layoutPriority(1)
                Spacer(minLength: 8)
                visibilityMenu(all)
                Button {
                    openWindow(id: OutputLookEditorWindow.windowID)
                } label: {
                    Text("Soạn cảnh…")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .help(Text("Mở trình soạn cảnh (⌥⌘L)"))
            }
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
                    ForEach(Array((shown + extra).enumerated()), id: \.element.id) { index, look in
                        LookTile(
                            look: look, number: index < min(9, shown.count) ? index + 1 : nil,
                            isOnAir: look.id == current, returnsHere: look.id == awaiting, compact: compact,
                            select: {
                                // T1.28: giữ ⌥ bấm là Xem thử Cảnh trên LED, LED chưa đổi.
                                if NSEvent.modifierFlags.contains(.option) {
                                    environment.openPreviewTrial(.look(look.id))
                                } else {
                                    environment.setOutputLook(.program, lookID: look.id)
                                }
                            },
                            edit: {
                                // Chỉ mở cảnh để soạn, LED giữ nguyên.
                                UserDefaults.standard.set(
                                    look.id.uuidString, forKey: OutputLookEditorWindow.selectionKey)
                                openWindow(id: OutputLookEditorWindow.windowID)
                            },
                            duplicate: { environment.duplicateLook(look) },
                            rename: { rename(look) },
                            hide: { environment.setLookOnStrip(look.id, visible: false) },
                            delete: { delete(look) })
                    }
                }
            }
            .scrollIndicators(.never)
        }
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
                    Text("Hiện tất cả")
                }
            }
            RestoreBuiltInLooksMenu()
        } label: {
            // Biểu tượng tick cho dễ thấy: cột phải hẹp, chữ trơn dễ bị bỏ qua (Phuoc 2026-12-03).
            Label {
                Text("Chọn cảnh")
            } icon: {
                Image(systemName: "checklist")
            }
            .labelStyle(.titleAndIcon)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .menuHover()
        .font(Typography.control)
        .foregroundStyle(Palette.text2)
        .help(Text("Tick các cảnh hiện trên dải này"))
    }

    private func rename(_ look: OutputLook) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Đổi tên cảnh")
        alert.addButton(withTitle: String(localized: "Đổi tên"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = look.name
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        environment.renameLook(look, to: field.stringValue)
    }

    private func delete(_ look: OutputLook) {
        if look.builtIn {
            LookDeletion.confirmRemoveBuiltIn(look, environment: environment)
            return
        }
        let alert = NSAlert()
        alert.messageText = UIText.s("Xoá cảnh \u{201C}%@\u{201D}?", "\(look.name)")
        let users = environment.library?.attachedLookUsers(of: look.id)
        let notes: [String?] = [
            String(localized: "Cảnh vào thùng rác của thư viện. Nếu cảnh đang lên LED, màn chuyển về Toàn màn."),
            users.flatMap(AttachedLookText.deleteNote),
        ]
        alert.informativeText = notes.compactMap { $0 }.joined(separator: "\n\n")
        alert.addButton(withTitle: String(localized: "Xoá cảnh"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if !environment.deleteLook(look) {
            let failed = NSAlert()
            failed.messageText = String(localized: "Hệ thống chưa xoá được cảnh này")
            failed.informativeText = String(localized: "Cảnh vẫn giữ nguyên trên màn.")
            failed.runModal()
        }
    }
}

/// Một ô cảnh nằm ngang: hình thu nhỏ của bố cục bên trái, tên tới hai dòng bên phải, số phím ở góc trên phải. Cảnh
/// đang lên LED: viền 2 px cam đất, nền `accentSoft`.
private struct LookTile: View {
    let look: OutputLook
    let number: Int?
    let isOnAir: Bool
    /// Bài hay clip đang mượn Màn LED rời màn thì về Cảnh này (T1.31): viền đứt.
    let returnsHere: Bool
    let compact: Bool
    let select: () -> Void
    let edit: () -> Void
    let duplicate: () -> Void
    let rename: () -> Void
    let hide: () -> Void
    let delete: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    /// Phím của ô theo bảng phím (`⌃⌥1` mặc định); đã gỡ thì không có.
    private var keyLabel: String? {
        number.flatMap { environment.keyLabel(.look($0 - 1)) }
    }

    private var helpText: String {
        let name = keyLabel.map { "\(look.name) (\($0))" } ?? look.name
        return returnsHere ? name + "\n" + String(localized: "Màn LED sẽ trả về Cảnh này") : name
    }

    var body: some View {
        // Không dùng `Button`: trên macOS nút nuốt thao tác kéo nên `draggable` không bắt đầu được (T1.31).
        HStack(spacing: 6) {
            LookThumbnailView(shapes: LookThumbnail.shapes(for: look), isOnAir: isOnAir)
                .frame(width: compact ? 43 : 50, height: compact ? 24 : 28)
            Text(verbatim: look.name)
                .font(.system(size: 11, weight: isOnAir ? .semibold : .regular))
                .foregroundStyle(isOnAir ? Palette.text : Palette.text2)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, minHeight: compact ? 38 : 40, maxHeight: compact ? 38 : 40)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .fill(isOnAir ? Palette.accentSoft : (isHovered ? Palette.bgRaised : Palette.bgStage))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(
                    isOnAir ? Palette.accent : (returnsHere ? Palette.text3 : Palette.lineStrong),
                    style: StrokeStyle(lineWidth: isOnAir ? 2 : 1, dash: returnsHere && !isOnAir ? [4, 3] : []))
        )
        .overlay(alignment: .topTrailing) {
            if let number {
                Text(verbatim: "\(number)")
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(Palette.text3)
                    .padding(.trailing, 4)
                    .padding(.top, 2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { isHovered = $0 }
        .popover(isPresented: environment.previewTrialBinding(.look(look.id)), arrowEdge: .bottom) {
            PreviewTrialPopover().environment(environment)
        }
        .help(Text(verbatim: helpText))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: UIText.s("Cảnh %@", "\(look.name)")))
        .accessibilityAddTraits(isOnAir ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select() }
        // TD.9 PR 2b: kéo thẻ Cảnh thả lên dòng mục là Cảnh Màn LED khi vào mục.
        // T1.31: thả lên thẻ media, dòng bài là Cảnh đi kèm; ngược lại, nút này nhận thẻ media, dòng bài, thẻ trang.
        .draggable(AppEnvironment.lookDragPrefix + look.id.uuidString) {
            LookDragPreview(look: look)
        }
        .lookTileDrop(look, environment: environment)
        .contextMenu {
            AttachToItemMenuItem(attachment: .look(look.id))
            AttachToSlideMenuItems(attachment: .look(look.id))
            ZoomLookMenuItem(lookID: look.id)
            Button(action: edit) { Text("Sửa trong trình soạn cảnh") }
            Button(action: duplicate) { Text("Nhân bản") }
            Button(action: hide) { Text("Ẩn khỏi ô Cảnh") }
            if let number {
                AssignShortcutMenuItem(action: .look(number - 1))
            }
            if !look.builtIn {
                Button(action: rename) { Text("Đổi tên…") }
            }
            if !look.builtIn || AppEnvironment.canRemoveBuiltIn(look) {
                Divider()
                Button(role: .destructive, action: delete) { Text("Xoá cảnh…") }
            }
        }
    }
}

/// Hình thu nhỏ của một cảnh: nền là mảng mờ, vùng hình là mảng đặc, vùng chữ là vài vạch ngang, mỗi vùng tô màu theo
/// loại (Phuoc 2026-12-20 "Có hình preview layout khung"): chữ trắng, phụ đề vàng, camera xanh dương, nguồn vào khác
/// xám, clip xanh lá, Zoom xanh đậm, nền tím, lớp phủ cam nhạt. Vẽ bằng `Canvas`, không giải mã media nào.
struct LookThumbnailView: View {
    let shapes: [LookThumbnail.Shape]
    var isOnAir = false

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.bgWindow))
            for shape in shapes {
                let rect = CGRect(
                    x: shape.frame.x * size.width, y: shape.frame.y * size.height,
                    width: shape.frame.width * size.width, height: shape.frame.height * size.height)
                let color = Self.color(shape.tint)
                switch shape.kind {
                case .backdrop:
                    context.fill(Path(rect), with: .color(color.opacity(shape.opacity)))
                case .picture:
                    let box = Path(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 1.5)
                    context.fill(box, with: .color(color.opacity(0.55 * shape.opacity)))
                    context.stroke(box, with: .color(color.opacity(0.9 * shape.opacity)), lineWidth: 0.75)
                case .fill:
                    context.fill(Path(rect), with: .color(Color.black.opacity(shape.opacity)))
                case .text:
                    Self.drawLines(in: rect, context: context, color: color.opacity(shape.opacity))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(
            RoundedRectangle(cornerRadius: 3).strokeBorder(isOnAir ? Palette.accent : Palette.lineStrong, lineWidth: 1)
        )
        .accessibilityHidden(true)
    }

    /// Màu của từng loại vùng, dịu để không lấn tên cảnh (mẫu `design/top-band-layout.html`).
    static func color(_ tint: LookThumbnail.Tint) -> Color {
        switch tint {
        case .background: Color(red: 0.49, green: 0.40, blue: 0.78)
        case .slide: Color(white: 0.92)
        case .caption: Color(red: 0.95, green: 0.80, blue: 0.30)
        case .camera: Color(red: 0.36, green: 0.60, blue: 0.95)
        case .zoom: Color(red: 0.20, green: 0.36, blue: 0.80)
        case .input: Color(white: 0.58)
        case .clip: Color(red: 0.36, green: 0.78, blue: 0.50)
        case .overlay: Color(red: 0.92, green: 0.62, blue: 0.40)
        case .fill: Color.black
        }
    }

    /// Hai hoặc ba vạch chữ căn giữa trong vùng.
    private static func drawLines(in rect: CGRect, context: GraphicsContext, color: Color) {
        let count = rect.height > 14 ? 3 : (rect.height > 6 ? 2 : 1)
        let thickness = max(1.5, min(3, rect.height / 7))
        let gap = thickness * 1.2
        let block = CGFloat(count) * thickness + CGFloat(count - 1) * gap
        var y = rect.midY - block / 2
        for index in 0..<count {
            let width = rect.width * (index == count - 1 && count > 1 ? 0.55 : 0.8)
            let line = CGRect(x: rect.midX - width / 2, y: y, width: width, height: thickness)
            context.fill(Path(roundedRect: line, cornerRadius: thickness / 2), with: .color(color))
            y += thickness + gap
        }
    }
}

/// Chuột phải thẻ Cảnh › "Dùng khi bật Zoom" (có dấu tick khi đang chọn; bấm lại là bỏ).
private struct ZoomLookMenuItem: View {
    let lookID: UUID
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let isOn = environment.settings.value.zoomLookID == lookID
        Toggle(
            isOn: Binding(
                get: { isOn },
                set: { environment.setZoomLook($0 ? lookID : nil) })
        ) {
            Text("Dùng khi bật Zoom")
        }
        Divider()
    }
}

/// Xoá và khôi phục Cảnh dựng sẵn (Phuoc 2026-12-29 "Cho phép xóa các cảnh dựng sẵn"), dùng chung cho ô Cảnh và trình
/// soạn cảnh.
@MainActor enum LookDeletion {
    /// Hỏi rồi xoá một cảnh dựng sẵn khỏi các danh sách chọn Cảnh. Trả `true` khi đã xoá.
    @discardableResult static func confirmRemoveBuiltIn(_ look: OutputLook, environment: AppEnvironment) -> Bool {
        guard AppEnvironment.canRemoveBuiltIn(look) else { return false }
        let alert = NSAlert()
        alert.messageText = UIText.s("Xoá cảnh dựng sẵn \u{201C}%@\u{201D}?", "\(look.name)")
        alert.informativeText = String(
            localized:
                "Cảnh không còn hiện ở các danh sách chọn Cảnh trên máy này. Nếu cảnh đang lên màn, màn chuyển về Toàn màn. Trang, mục đã gắn cảnh này vẫn đổi được sang nó khi chiếu. Khôi phục ở menu Chọn cảnh của ô Cảnh."
        )
        alert.addButton(withTitle: String(localized: "Xoá cảnh"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        return environment.removeBuiltInLook(look)
    }
}

/// Mục "Khôi phục cảnh dựng sẵn" trong menu: chỉ hiện khi đã xoá ít nhất một cảnh dựng sẵn.
struct RestoreBuiltInLooksMenu: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let removed = environment.removedBuiltInLooks()
        if !removed.isEmpty {
            Divider()
            Menu {
                ForEach(removed) { look in
                    Button {
                        environment.restoreBuiltInLook(look.id)
                    } label: {
                        Text(verbatim: look.name)
                    }
                }
                if removed.count > 1 {
                    Divider()
                    Button {
                        environment.restoreBuiltInLook(nil)
                    } label: {
                        Text("Khôi phục tất cả")
                    }
                }
            } label: {
                Text("Khôi phục cảnh dựng sẵn")
            }
        }
    }
}
