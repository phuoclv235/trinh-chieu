import AppKit
import CoreModel
import RenderEngine
import SwiftUI

/// Bảng "Kéo góc và mặt nạ" của một màn (N8.3, mẫu `design/settings-outputs.html` trạng thái `warp`, `warp-drag`,
/// `warp-repaired`, `warp-confirm`). Kéo bốn tay nắm cho khớp mép màn thật, che mép, ô che, mép mềm. Mỗi thay đổi đẩy
/// ngay ra màn (vòng vẽ của màn đó) và lưu theo màn trên máy này; hình gửi Zoom và bản ghi không bị kéo góc.
struct OutputWarpEditor: View {
    let display: DisplayDescriptor
    let role: OutputRole
    let onDone: () -> Void
    @Environment(AppEnvironment.self) private var environment

    @State private var warp = OutputWarp.identity
    @State private var selected: OutputWarp.Corner?
    @State private var dragStart: OutputWarp.Point?
    @State private var blockDrag: (index: Int, start: UnitRect, resize: Bool)?
    @State private var repairedNotice = false
    @State private var showsGrid = true
    @State private var askedGrid = false
    @State private var loaded = false
    @FocusState private var canvasFocused: Bool

    private var canvas: PixelSize {
        PixelSize(width: Double(max(display.pixelWidth, 1)), height: Double(max(display.pixelHeight, 1)))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    WarpCanvas(
                        warp: warp, selected: selected, aspect: canvas.width / canvas.height,
                        onCornerDrag: dragCorner, onCornerEnd: endCornerDrag,
                        onBlockDrag: dragBlock,
                        onBlockEnd: {
                            blockDrag = nil
                            commit()
                        }
                    )
                    .focusable()
                    .focused($canvasFocused)
                    .focusEffectDisabled()
                    .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                        nudge(press)
                    }
                    hint
                    if repairedNotice {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late)
                            (Text("Bốn góc vừa nhập làm hình bị lộn. ").foregroundStyle(Palette.text)
                                + Text(
                                    "Hệ thống đã đưa về khung đầy để màn không mất hình. Kéo lại từng góc, mỗi lần một ít."
                                ))
                                .font(Typography.caption)
                                .foregroundStyle(Palette.text2)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
                .background(Palette.bgWindow)
                .overlay(alignment: .trailing) { Rectangle().fill(Palette.line).frame(width: 1) }
                side
                    .frame(width: 250)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
            }
            Hairline()
            footer
        }
        .frame(width: 940)
        .background(Palette.bgOverlay)
        .onAppear(perform: load)
        .onDisappear(perform: stopGrid)
    }

    // MARK: - Khối

    private var header: some View {
        HStack(spacing: 12) {
            Text("Kéo góc và mặt nạ").font(Typography.blockTitle).foregroundStyle(Palette.text)
            Text(verbatim: "\(display.name) · \(display.pixelWidth) × \(display.pixelHeight)")
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
            Spacer(minLength: 8)
            Toggle(
                isOn: Binding(
                    get: { warp.enabled },
                    set: {
                        warp.enabled = $0
                        commit()
                    })
            ) {
                Text("Bật kéo góc").font(Typography.caption).foregroundStyle(Palette.text2)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var hint: some View {
        Group {
            if let corner = selected, let start = dragStart {
                let point = warp.corners[corner]
                let x = Int((point.x * canvas.width).rounded())
                let y = Int((point.y * canvas.height).rounded())
                let dx = Int(((point.x - start.x) * canvas.width).rounded())
                let dy = Int(((point.y - start.y) * canvas.height).rounded())
                Text(
                    verbatim: "\(Self.cornerName(corner)) · \(x), \(y) (\(Self.signed(dx)), \(Self.signed(dy))). "
                        + String(localized: "Thả chuột là xong. Màn thật đổi theo khi đang kéo."))
            } else {
                Text(
                    verbatim:
                        String(
                            localized: """
                                Kéo bốn chấm trắng cho khớp mép màn thật. Chọn một góc rồi dùng ← → ↑ ↓ dịch 1 điểm \
                                ảnh, \
                                giữ ⇧ dịch 10.
                                """))
            }
        }
        .font(Typography.caption)
        .foregroundStyle(Palette.text3)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var side: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                label(String(localized: "Che mép"), note: String(localized: "phần trăm khung"))
                HStack(spacing: 6) {
                    edgeField(String(localized: "Trên"), \.top)
                    edgeField(String(localized: "Dưới"), \.bottom)
                    edgeField(String(localized: "Trái"), \.left)
                    edgeField(String(localized: "Phải"), \.right)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                label(String(localized: "Ô che"), note: "\(warp.blocks.count) / \(OutputWarp.maxBlocks)")
                ForEach(Array(warp.blocks.enumerated()), id: \.offset) { index, block in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Palette.accent.opacity(0.5))
                            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Palette.accent, lineWidth: 1))
                            .frame(width: 10, height: 10)
                        Text(verbatim: UIText.s("Ô che %@", "\(index + 1)")).font(Typography.caption).foregroundStyle(
                            Palette.text2)
                        Spacer(minLength: 4)
                        Text(verbatim: "\(Self.percent(block.width)) × \(Self.percent(block.height))%")
                            .font(Typography.numberSmall)
                            .foregroundStyle(Palette.text2)
                        Button {
                            warp.blocks.remove(at: index)
                            commit()
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.hoverPlain)
                        .foregroundStyle(Palette.text3)
                        .help(Text("Bỏ ô che"))
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 6)
                    .frame(height: 28)
                    .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line))
                }
                Button {
                    warp.blocks.append(UnitRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2))
                    commit()
                } label: {
                    Label {
                        Text("Thêm ô che")
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .disabled(warp.blocks.count >= OutputWarp.maxBlocks)
            }
            VStack(alignment: .leading, spacing: 4) {
                label(String(localized: "Mép mềm"), note: "\(Self.percent(warp.feather))%")
                Slider(
                    value: Binding(get: { warp.feather }, set: { warp.feather = $0 }),
                    in: 0...OutputWarp.maxFeather,
                    onEditingChanged: { editing in if !editing { commit() } }
                )
                .tint(Palette.accent)
                .controlSize(.small)
            }
            HStack(alignment: .top, spacing: 12) {
                Text("Hiện Ảnh thử Lưới trên màn này khi đang chỉnh")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Toggle(isOn: Binding(get: { showsGrid }, set: { setGrid($0) })) {
                    Text("Hiện Ảnh thử Lưới")
                }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(
                verbatim:
                    "Lưu theo màn này trên máy này · không đi theo thư viện · hình gửi Zoom và bản ghi không bị kéo góc"
            )
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
            .lineLimit(2)
            Spacer(minLength: 8)
            Button {
                let enabled = warp.enabled
                warp = OutputWarp(enabled: enabled)
                repairedNotice = false
                commit()
            } label: {
                Text("Về mặc định")
            }
            .buttonStyle(ControlButtonStyle())
            Button {
                commit()
                onDone()
            } label: {
                Text(verbatim: "Xong")
            }
            .buttonStyle(ControlButtonStyle(kind: .primary))
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func label(_ title: String, note: String) -> some View {
        HStack {
            Text(verbatim: title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
            Spacer()
            Text(verbatim: note).font(Typography.caption).foregroundStyle(Palette.text3)
        }
    }

    private func edgeField(_ title: String, _ key: WritableKeyPath<CoreModel.EdgeInsets, Double>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: title).font(Typography.small).foregroundStyle(Palette.text3)
            TextField(
                "",
                value: Binding(
                    get: { (warp.edgeMask[keyPath: key] * 100).rounded() },
                    set: { value in
                        let clamped = value.isFinite ? min(max(value, 0), OutputWarp.maxEdgeMask * 100) : 0
                        warp.edgeMask[keyPath: key] = clamped / 100
                        commit()
                    }),
                format: .number.precision(.fractionLength(0))
            )
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .font(Typography.number)
            .accessibilityLabel(Text(verbatim: UIText.s("Che mép %@", "\(title.lowercased())")))
        }
    }

    // MARK: - Thao tác

    private func load() {
        guard !loaded else { return }
        loaded = true
        let stored = environment.settings.value.outputAssignments.first { $0.displayUUID == display.uuid }?.warp
        warp = environment.outputWarp(forDisplay: display.uuid)
        repairedNotice = stored.map { $0.corners != warp.corners } ?? false
        if repairedNotice { commit() }
        startGrid()
    }

    /// Ảnh thử Lưới khi mở bảng; màn LED đang chiếu chương trình thì hỏi trước (mẫu `warp-confirm`).
    private func startGrid() {
        guard environment.outputs.testPatterns[role] == nil else {
            showsGrid = environment.outputs.testPatterns[role] == .grid
            return
        }
        let onAir = environment.outputs.attached[role] != nil && !(role == .program && environment.outputs.isMainHeld)
        if role == .program, onAir {
            Task { @MainActor in
                showsGrid = WarpGridPrompt.confirm()
                if showsGrid { environment.outputs.setTestPattern(.grid, for: role, viewingArea: .full) }
                askedGrid = true
            }
        } else {
            environment.outputs.setTestPattern(.grid, for: role, viewingArea: .full)
            askedGrid = true
        }
    }

    private func setGrid(_ on: Bool) {
        showsGrid = on
        environment.outputs.setTestPattern(on ? .grid : nil, for: role, viewingArea: .full)
    }

    /// Đóng bảng: tắt Ảnh thử Lưới do bảng bật.
    private func stopGrid() {
        if askedGrid, environment.outputs.testPatterns[role] == .grid {
            environment.outputs.setTestPattern(nil, for: role, viewingArea: .full)
        }
    }

    private func dragCorner(_ corner: OutputWarp.Corner, _ point: OutputWarp.Point) {
        if selected != corner || dragStart == nil {
            selected = corner
            dragStart = warp.corners[corner]
        }
        var moved = warp
        moved.corners[corner] = OutputWarp.Point(min(max(point.x, 0), 1), min(max(point.y, 0), 1))
        // Góc làm hình lộn (lõm, tự cắt) thì giữ vị trí cũ: màn không bao giờ mất hình giữa lúc kéo.
        guard moved.repaired().corners == moved.corners else { return }
        warp = moved
        if !warp.enabled { warp.enabled = true }
        repairedNotice = false
        environment.outputs.previewWarp(warp, forDisplay: display.uuid)
    }

    private func endCornerDrag() {
        dragStart = nil
        canvasFocused = true
        commit()
    }

    private func dragBlock(_ index: Int, _ translation: CGSize, _ resize: Bool, _ size: CGSize) {
        guard warp.blocks.indices.contains(index), size.width > 0, size.height > 0 else { return }
        if blockDrag?.index != index || blockDrag?.resize != resize {
            blockDrag = (index, warp.blocks[index], resize)
        }
        guard let start = blockDrag?.start else { return }
        let dx = translation.width / size.width
        let dy = translation.height / size.height
        var block = start
        if resize {
            block.width = min(max(start.width + dx, 0.02), 1 - start.x)
            block.height = min(max(start.height + dy, 0.02), 1 - start.y)
        } else {
            block.x = min(max(start.x + dx, 0), 1 - start.width)
            block.y = min(max(start.y + dy, 0), 1 - start.height)
        }
        warp.blocks[index] = block
        environment.outputs.previewWarp(warp, forDisplay: display.uuid)
    }

    private func nudge(_ press: KeyPress) -> KeyPress.Result {
        guard let corner = selected else { return .ignored }
        let step = press.modifiers.contains(.shift) ? 10.0 : 1.0
        var dx = 0.0
        var dy = 0.0
        switch press.key {
        case .leftArrow: dx = -step
        case .rightArrow: dx = step
        case .upArrow: dy = -step
        case .downArrow: dy = step
        default: return .ignored
        }
        warp = warp.nudged(corner, dx: dx, dy: dy, canvas: canvas)
        if !warp.enabled { warp.enabled = true }
        commit()
        return .handled
    }

    private func commit() {
        environment.saveOutputWarp(warp, forDisplay: display.uuid)
        environment.outputs.previewWarp(warp, forDisplay: display.uuid)
    }

    static func cornerName(_ corner: OutputWarp.Corner) -> String {
        switch corner {
        case .topLeft: String(localized: "Góc trên trái")
        case .topRight: String(localized: "Góc trên phải")
        case .bottomRight: String(localized: "Góc dưới phải")
        case .bottomLeft: String(localized: "Góc dưới trái")
        }
    }

    static func signed(_ value: Int) -> String {
        value > 0 ? "+\(value)" : value < 0 ? "−\(-value)" : "0"
    }

    static func percent(_ value: Double) -> String {
        let number = value * 100
        return number.rounded() == number ? "\(Int(number))" : String(format: "%.1f", number)
    }
}

/// Hộp hỏi khi mở bảng kéo góc trên màn LED đang chiếu (mẫu `warp-confirm`).
@MainActor enum WarpGridPrompt {
    static func confirm() -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Màn LED đang chiếu chương trình")
        alert.informativeText =
            String(
                localized: """
                    Bật Ảnh thử Lưới sẽ thay hình đang chiếu cho tới khi bạn bấm Xong. Có thể chỉnh mà không hiện \
                    ảnh thử, \
                    nhưng khó khớp mép hơn.
                    """)
        alert.addButton(withTitle: String(localized: "Hiện ảnh thử"))
        alert.addButton(withTitle: String(localized: "Chỉnh trên hình đang chiếu"))
        return alert.runModal() == .alertFirstButtonReturn
    }
}

/// Khung vẽ tứ giác, lưới, che mép, ô che và bốn tay nắm theo tỉ lệ màn.
private struct WarpCanvas: View {
    let warp: OutputWarp
    let selected: OutputWarp.Corner?
    let aspect: Double
    let onCornerDrag: (OutputWarp.Corner, OutputWarp.Point) -> Void
    let onCornerEnd: () -> Void
    let onBlockDrag: (Int, CGSize, Bool, CGSize) -> Void
    let onBlockEnd: () -> Void

    static let space = "warpCanvas"

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                Canvas { context, size in draw(in: &context, size: size) }
                    .allowsHitTesting(false)
                ForEach(Array(warp.blocks.enumerated()), id: \.offset) { index, block in
                    blockHandle(index: index, block: block, size: size)
                }
                ForEach(OutputWarp.Corner.allCases, id: \.self) { corner in
                    cornerHandle(corner, size: size)
                }
            }
            .coordinateSpace(name: Self.space)
        }
        .aspectRatio(aspect.isFinite && aspect > 0 ? aspect : 16 / 9, contentMode: .fit)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Color(white: 0.02)))
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Khung kéo góc"))
    }

    private func point(_ p: OutputWarp.Point, _ size: CGSize) -> CGPoint {
        CGPoint(x: p.x * size.width, y: p.y * size.height)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let c = warp.corners.points.map { point($0, size) }
        var quad = Path()
        quad.addLines(c)
        quad.closeSubpath()
        context.fill(quad, with: .color(Color(red: 0.08, green: 0.086, blue: 0.106)))
        let lerp = { (a: CGPoint, b: CGPoint, t: CGFloat) in CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        var grid = Path()
        for i in 1..<8 {
            let t = CGFloat(i) / 8
            grid.move(to: lerp(c[0], c[1], t))
            grid.addLine(to: lerp(c[3], c[2], t))
        }
        for i in 1..<6 {
            let t = CGFloat(i) / 6
            grid.move(to: lerp(c[0], c[3], t))
            grid.addLine(to: lerp(c[1], c[2], t))
        }
        context.stroke(grid, with: .color(.white.opacity(0.4)), lineWidth: 1)
        context.stroke(quad, with: .color(.white), lineWidth: 1)
        let edge = warp.edgeMask
        let shade = GraphicsContext.Shading.color(.black.opacity(0.92))
        context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: edge.top * size.height)), with: shade)
        context.fill(
            Path(
                CGRect(x: 0, y: size.height * (1 - edge.bottom), width: size.width, height: edge.bottom * size.height)),
            with: shade)
        context.fill(Path(CGRect(x: 0, y: 0, width: edge.left * size.width, height: size.height)), with: shade)
        context.fill(
            Path(CGRect(x: size.width * (1 - edge.right), y: 0, width: edge.right * size.width, height: size.height)),
            with: shade)
    }

    private func blockHandle(index: Int, block: UnitRect, size: CGSize) -> some View {
        let rect = CGRect(
            x: block.x * size.width, y: block.y * size.height, width: block.width * size.width,
            height: block.height * size.height)
        return ZStack(alignment: .bottomTrailing) {
            Rectangle()
                .fill(Color.black.opacity(0.9))
                .overlay(Rectangle().strokeBorder(Palette.accent, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { onBlockDrag(index, $0.translation, false, size) }
                        .onEnded { _ in onBlockEnd() })
            Rectangle()
                .fill(Palette.accent)
                .frame(width: 8, height: 8)
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { onBlockDrag(index, $0.translation, true, size) }
                        .onEnded { _ in onBlockEnd() }
                )
                .help(Text("Kéo để đổi cỡ ô che"))
        }
        .frame(width: max(rect.width, 8), height: max(rect.height, 8))
        .offset(x: rect.minX, y: rect.minY)
        .accessibilityLabel(Text(verbatim: UIText.s("Ô che %@", "\(index + 1)")))
    }

    private func cornerHandle(_ corner: OutputWarp.Corner, size: CGSize) -> some View {
        let isOn = selected == corner
        let diameter: CGFloat = isOn ? 16 : 12
        let center = point(warp.corners[corner], size)
        return Circle()
            .fill(isOn ? Palette.accent : Color.white)
            .overlay(Circle().strokeBorder(Color.black, lineWidth: 1.5))
            .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
            .frame(width: diameter, height: diameter)
            .contentShape(Circle().inset(by: -8))
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        onCornerDrag(
                            corner,
                            OutputWarp.Point(
                                value.location.x / max(size.width, 1), value.location.y / max(size.height, 1)))
                    }
                    .onEnded { _ in onCornerEnd() }
            )
            .position(center)
            .accessibilityLabel(Text(verbatim: OutputWarpEditor.cornerName(corner)))
    }
}
