import AppKit
import CoreModel
import SwiftUI

/// Đặt sẵn của chế độ Chỉnh vị trí (mẫu `design/layer-placement.html`). Toạ độ đơn vị theo vùng xem chính.
enum LivePlacementPreset: CaseIterable, Identifiable {
    case zoomRightCorner, zoomLeftCorner, zoomRightHalf, zoomTopBand, zoomLargeCenter, zoomFull
    case captionsTop, captionsAboveText, captionsTopSmall, captionsLeft, captionsRight, captionsLarge
    case ribbonBottom, ribbonTop, ribbonNarrowBottom, ribbonBottomLeft, ribbonBottomRight, ribbonTopRight

    var id: Self { self }

    var layer: PlacedLayer {
        switch self {
        case .zoomRightCorner, .zoomLeftCorner, .zoomRightHalf, .zoomTopBand, .zoomLargeCenter, .zoomFull: .zoom
        case .ribbonBottom, .ribbonTop, .ribbonNarrowBottom, .ribbonBottomLeft, .ribbonBottomRight, .ribbonTopRight:
            .ribbon
        default: .captions
        }
    }

    var title: String {
        switch self {
        case .zoomRightCorner: String(localized: "Góc phải")
        case .zoomLeftCorner: String(localized: "Góc trái")
        case .zoomRightHalf: String(localized: "Bên phải")
        case .zoomTopBand: String(localized: "Dải trên")
        case .zoomLargeCenter: String(localized: "Giữa lớn")
        case .zoomFull: String(localized: "Phủ kín")
        case .captionsTop: String(localized: "Mép trên")
        case .captionsAboveText: String(localized: "Trên chữ")
        case .captionsTopSmall: String(localized: "Trên, nhỏ")
        case .captionsLeft: String(localized: "Trái")
        case .captionsRight: String(localized: "Phải")
        case .captionsLarge: String(localized: "Lớn")
        case .ribbonBottom: String(localized: "Đáy")
        case .ribbonTop: String(localized: "Đỉnh")
        case .ribbonNarrowBottom: String(localized: "Giữa hẹp")
        case .ribbonBottomLeft: String(localized: "Dưới trái")
        case .ribbonBottomRight: String(localized: "Dưới phải")
        case .ribbonTopRight: String(localized: "Đỉnh phải")
        }
    }

    var frame: UnitRect {
        switch self {
        case .zoomRightCorner: UnitRect(x: 0.66, y: 0.05, width: 0.3, height: 0.4)
        case .zoomLeftCorner: UnitRect(x: 0.04, y: 0.05, width: 0.3, height: 0.4)
        case .zoomRightHalf: UnitRect(x: 0.52, y: 0.05, width: 0.44, height: 0.9)
        case .zoomTopBand: UnitRect(x: 0.04, y: 0.03, width: 0.92, height: 0.3)
        case .zoomLargeCenter: UnitRect(x: 0.12, y: 0.05, width: 0.76, height: 0.9)
        case .zoomFull: .full
        case .captionsTop: UnitRect(x: 0.05, y: 0.03, width: 0.9, height: 0.2)
        case .captionsAboveText: UnitRect(x: 0.05, y: 0.56, width: 0.9, height: 0.18)
        case .captionsTopSmall: UnitRect(x: 0.2, y: 0.03, width: 0.6, height: 0.14)
        case .captionsLeft: UnitRect(x: 0.03, y: 0.25, width: 0.4, height: 0.45)
        case .captionsRight: UnitRect(x: 0.57, y: 0.25, width: 0.4, height: 0.45)
        case .captionsLarge: UnitRect(x: 0.03, y: 0.03, width: 0.94, height: 0.32)
        // Dải: cao như cỡ khung mặc định (13,5% màn ≈ 16% vùng xem chính), sát trên phần khuất hay sát mép trên.
        case .ribbonBottom: UnitRect(x: 0.02, y: 0.81, width: 0.96, height: 0.16)
        case .ribbonTop: UnitRect(x: 0.02, y: 0.03, width: 0.96, height: 0.16)
        case .ribbonNarrowBottom: UnitRect(x: 0.22, y: 0.81, width: 0.56, height: 0.16)
        case .ribbonBottomLeft: UnitRect(x: 0.02, y: 0.81, width: 0.42, height: 0.16)
        case .ribbonBottomRight: UnitRect(x: 0.56, y: 0.81, width: 0.42, height: 0.16)
        case .ribbonTopRight: UnitRect(x: 0.56, y: 0.03, width: 0.42, height: 0.16)
        }
    }

    static func presets(for layer: PlacedLayer) -> [Self] { allCases.filter { $0.layer == layer } }
}

extension PlacedLayer {
    var title: String {
        switch self {
        case .zoom: "Zoom"
        case .captions: String(localized: "Phụ đề")
        case .ribbon: String(localized: "Dải Zoom")
        }
    }
}

/// Lớp kéo thả trên khung xem trước LED khi đang Chỉnh vị trí: hộp của khối Zoom và khối phụ đề, tám tay nắm ở khối
/// đang chọn, vạch dóng khi hút. Phím mũi tên dời 0,5% (Shift 5%), Esc thoát. Chỉ vẽ trên màn điều khiển, không ra LED.
struct LivePlacementOverlay: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var dragStart: UnitRect?
    @FocusState private var focused: Bool

    var body: some View {
        let editor = environment.livePlacementEditor
        GeometryReader { proxy in
            let blocks = PlacedLayer.editable.compactMap { layer in
                environment.livePlacementGeometry(layer).map { (layer, $0) }
            }
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.18).allowsHitTesting(false)
                if let area = blocks.first?.1 {
                    guideLines(area, size: proxy.size)
                }
                ForEach(blocks, id: \.0) { layer, geometry in
                    block(layer, geometry, selected: layer == editor.layer, size: proxy.size, others: blocks)
                        // Khối đang chọn nằm trên cùng để nhận chuột ở chỗ chồng khối khác (thử tay PR 700).
                        .zIndex(layer == editor.layer ? 1 : 0)
                }
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear {
            focused = true
            environment.livePlacementOverlayVisible(true)
        }
        .onDisappear { environment.livePlacementOverlayVisible(false) }
        .onKeyPress(.escape) {
            environment.endLivePlacementEditing()
            return .handled
        }
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
            let large = press.modifiers.contains(.shift)
            switch press.key {
            case .upArrow: environment.nudgeLivePlacement(dx: 0, dy: -1, large: large)
            case .downArrow: environment.nudgeLivePlacement(dx: 0, dy: 1, large: large)
            case .leftArrow: environment.nudgeLivePlacement(dx: -1, dy: 0, large: large)
            default: environment.nudgeLivePlacement(dx: 1, dy: 0, large: large)
            }
            return .handled
        }
        .onKeyPress(characters: ["z"]) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            environment.undoLivePlacement()
            return .handled
        }
    }

    // MARK: Hình học

    /// Khung vẽ đặt vừa khung xem trước, giữ tỉ lệ (như ``CaptionOverlay``).
    private func fit(_ canvas: PixelSize, _ size: CGSize) -> (scale: CGFloat, origin: CGPoint) {
        guard canvas.width > 0, canvas.height > 0 else { return (0, .zero) }
        let scale = min(size.width / canvas.width, size.height / canvas.height)
        return (
            scale, CGPoint(x: (size.width - canvas.width * scale) / 2, y: (size.height - canvas.height * scale) / 2)
        )
    }

    private func viewRect(_ geometry: LivePlacementGeometry, _ frame: UnitRect, _ size: CGSize) -> CGRect {
        var shown = geometry
        shown.frame = frame
        let pixels = shown.pixelFrame
        let (scale, origin) = fit(geometry.canvas, size)
        return CGRect(
            x: origin.x + pixels.x * scale, y: origin.y + pixels.y * scale, width: pixels.width * scale,
            height: pixels.height * scale)
    }

    /// Một điểm của khung xem trước bằng bao nhiêu đơn vị của vùng xem chính.
    private func unitsPerPoint(_ geometry: LivePlacementGeometry, _ size: CGSize) -> CGSize {
        let (scale, _) = fit(geometry.canvas, size)
        guard scale > 0, geometry.area.width > 0, geometry.area.height > 0 else { return .zero }
        return CGSize(width: 1 / (geometry.area.width * scale), height: 1 / (geometry.area.height * scale))
    }

    // MARK: Vẽ

    @ViewBuilder
    private func guideLines(_ geometry: LivePlacementGeometry, size: CGSize) -> some View {
        let guides = environment.livePlacementEditor.guides
        let area = viewRect(geometry, .full, size)
        Path { path in
            for x in guides.vertical {
                let px = area.minX + x * area.width
                path.move(to: CGPoint(x: px, y: area.minY))
                path.addLine(to: CGPoint(x: px, y: area.maxY))
            }
            for y in guides.horizontal {
                let py = area.minY + y * area.height
                path.move(to: CGPoint(x: area.minX, y: py))
                path.addLine(to: CGPoint(x: area.maxX, y: py))
            }
        }
        .stroke(Palette.freeze, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func block(
        _ layer: PlacedLayer, _ geometry: LivePlacementGeometry, selected: Bool, size: CGSize,
        others: [(PlacedLayer, LivePlacementGeometry)]
    ) -> some View {
        let rect = viewRect(geometry, geometry.frame, size)
        let tint = selected ? Palette.accent : Palette.text2
        let otherFrames = others.filter { $0.0 != layer }.map(\.1.frame)
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(tint.opacity(selected ? 0.12 : 0.06))
                .overlay(
                    Rectangle().strokeBorder(
                        tint, style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: selected ? [] : [4, 3]))
                )
                .overlay(alignment: .topLeading) {
                    Text(verbatim: environment.placementTitle(layer))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(selected ? Palette.onAccent : Palette.text)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Rectangle().fill(selected ? Palette.accent : Palette.bgRaised))
                }
                .contentShape(Rectangle())
                .gesture(dragGesture(layer, geometry, edges: .move, size: size, others: otherFrames))
                .simultaneousGesture(TapGesture().onEnded { environment.livePlacementEditor.layer = layer })
                .frame(width: max(rect.width, 1), height: max(rect.height, 1))
            if selected {
                ForEach(Handle.allCases, id: \.self) { handle in
                    Rectangle()
                        .fill(Palette.accent)
                        .frame(width: 8, height: 8)
                        .overlay(Rectangle().strokeBorder(Palette.bgStage, lineWidth: 1))
                        .contentShape(Rectangle().inset(by: -4))
                        .position(handle.point(in: CGRect(origin: .zero, size: rect.size)))
                        .gesture(dragGesture(layer, geometry, edges: handle.edges, size: size, others: otherFrames))
                }
            }
        }
        .frame(width: max(rect.width, 1), height: max(rect.height, 1))
        .offset(x: rect.minX, y: rect.minY)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: UIText.s("Khối %@", environment.placementTitle(layer))))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dragGesture(
        _ layer: PlacedLayer, _ geometry: LivePlacementGeometry, edges: LivePlacementSnap.Edges, size: CGSize,
        others: [UnitRect]
    ) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                let editor = environment.livePlacementEditor
                editor.layer = layer
                let start = dragStart ?? geometry.frame
                if dragStart == nil { dragStart = start }
                let unit = unitsPerPoint(geometry, size)
                let dx = value.translation.width * unit.width
                let dy = value.translation.height * unit.height
                var frame = start
                if edges == .move {
                    frame.x += dx
                    frame.y += dy
                } else {
                    if edges.contains(.left) {
                        frame.x += dx
                        frame.width -= dx
                    }
                    if edges.contains(.right) { frame.width += dx }
                    if edges.contains(.top) {
                        frame.y += dy
                        frame.height -= dy
                    }
                    if edges.contains(.bottom) { frame.height += dy }
                    frame = Self.keepingMinimum(frame, edges: edges)
                }
                if edges == .move {
                    frame.x = min(max(frame.x, 0), 1 - frame.width)
                    frame.y = min(max(frame.y, 0), 1 - frame.height)
                }
                let snapped = LivePlacementSnap.snap(frame, edges: edges, others: others)
                editor.guides = (snapped.verticalGuides, snapped.horizontalGuides)
                environment.dragLivePlacement(
                    snapped.frame, layer: layer, lookID: geometry.lookID, bleed: geometry.bleed)
            }
            .onEnded { _ in
                dragStart = nil
                environment.commitLivePlacementDraft()
            }
    }

    /// Kéo mép quá cỡ tối thiểu: giữ mép đối diện đứng yên.
    static func keepingMinimum(_ frame: UnitRect, edges: LivePlacementSnap.Edges) -> UnitRect {
        var result = frame
        let side = LivePlacement.minimumSide
        if result.width < side {
            if edges.contains(.left) { result.x -= side - result.width }
            result.width = side
        }
        if result.height < side {
            if edges.contains(.top) { result.y -= side - result.height }
            result.height = side
        }
        if result.x < 0 {
            result.width += result.x
            result.x = 0
        }
        if result.y < 0 {
            result.height += result.y
            result.y = 0
        }
        result.width = min(result.width, 1 - result.x)
        result.height = min(result.height, 1 - result.y)
        return result
    }

    /// Tám tay nắm: bốn góc và giữa bốn cạnh.
    private enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

        var edges: LivePlacementSnap.Edges {
            switch self {
            case .topLeft: [.top, .left]
            case .top: .top
            case .topRight: [.top, .right]
            case .right: .right
            case .bottomRight: [.bottom, .right]
            case .bottom: .bottom
            case .bottomLeft: [.bottom, .left]
            case .left: .left
            }
        }

        func point(in rect: CGRect) -> CGPoint {
            let x: CGFloat = edges.contains(.left) ? rect.minX : edges.contains(.right) ? rect.maxX : rect.midX
            let y: CGFloat = edges.contains(.top) ? rect.minY : edges.contains(.bottom) ? rect.maxY : rect.midY
            return CGPoint(x: x, y: y)
        }
    }
}

/// Nút "Chỉnh vị trí" ở đầu khung LED (`⌃⌘K`).
struct LivePlacementButton: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        IconButton(
            systemImage: "rectangle.dashed", label: "Chỉnh vị trí khối Zoom và phụ đề trên LED",
            shortcutHint: "⌃⌘K", isOn: environment.livePlacementEditor.isEditing, small: true
        ) {
            environment.toggleLivePlacementEditing()
        }
    }
}

/// Hàng điều khiển dưới đầu khung LED khi đang Chỉnh vị trí: chọn khối, đặt sẵn, ô số, Cho tràn, Đặt lại theo Cảnh,
/// Lưu vào Cảnh…, Hoàn tác, Xong; dòng cảnh báo bên dưới.
struct LivePlacementToolbar: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let editor = environment.livePlacementEditor
        let layer = editor.layer
        let geometry = environment.livePlacementGeometry(layer)
        let ribbon = environment.storedPlacementLayer(layer) == .ribbon
        VStack(alignment: .leading, spacing: 6) {
            // Thẻ đủ rộng: một hàng. Thẻ hẹp (khung LED chưa phóng, cửa sổ nhỏ): ô số xuống hàng riêng, không tràn đè
            // ô bên cạnh (Phuoc 2026-12-28 "Giao diện bể tùm lum").
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    selection(layer: layer, geometry: geometry)
                    numbers(layer: layer, geometry: geometry)
                    Spacer(minLength: 4)
                    actions(editor)
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        selection(layer: layer, geometry: geometry)
                        Spacer(minLength: 4)
                        actions(editor)
                    }
                    HStack(spacing: 8) {
                        numbers(layer: layer, geometry: geometry)
                    }
                }
            }
            HStack(spacing: 8) {
                if let geometry {
                    Button {
                        environment.setLivePlacement(nil, layer: layer, lookID: geometry.lookID)
                    } label: {
                        Text("Đặt lại theo Cảnh")
                    }
                    .disabled(!geometry.isPlaced)
                    Button {
                        confirmSave(layer)
                    } label: {
                        Text("Lưu vào Cảnh…")
                    }
                    .disabled(!geometry.isPlaced || geometry.isBuiltIn || ribbon)
                    .help(
                        Text(
                            verbatim: ribbon
                                ? String(localized: "Dải Zoom nhớ theo từng Cảnh trên máy này, không ghi vào tệp Cảnh")
                                : geometry.isBuiltIn
                                    ? String(
                                        localized: "Cảnh dựng sẵn không sửa được: nhân bản Cảnh rồi chỉnh trên bản sao")
                                    : String(localized: "Ghi vị trí này vào tệp Cảnh, dùng cho mọi buổi sau")))
                }
                Text(verbatim: warning(layer, geometry) ?? status(geometry))
                    .help(Text(verbatim: warning(layer, geometry) ?? status(geometry)))
                    .font(Typography.small)
                    .foregroundStyle(warning(layer, geometry) == nil ? Palette.text3 : Palette.late)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .font(Typography.control)
        .controlSize(.small)
    }

    @ViewBuilder
    private func selection(layer: PlacedLayer, geometry: LivePlacementGeometry?) -> some View {
        let editor = environment.livePlacementEditor
        Picker(selection: Binding(get: { editor.layer }, set: { editor.layer = $0 })) {
            ForEach(PlacedLayer.editable, id: \.self) { layer in
                Text(verbatim: environment.placementTitle(layer)).tag(layer)
            }
        } label: {
            EmptyView()
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 170)
        Menu {
            ForEach(LivePlacementPreset.presets(for: environment.storedPlacementLayer(layer))) { preset in
                Button {
                    apply(preset.frame, geometry)
                } label: {
                    Text(verbatim: preset.title)
                }
            }
        } label: {
            Text("Đặt sẵn")
        }
        .fixedSize()
        .menuHover()
        .disabled(geometry == nil)
    }

    @ViewBuilder
    private func numbers(layer: PlacedLayer, geometry: LivePlacementGeometry?) -> some View {
        if let geometry {
            field("X", \.x, geometry)
            field("Y", \.y, geometry)
            field("R", \.width, geometry)
            field("C", \.height, geometry)
            if layer == .zoom {
                Toggle(
                    isOn: Binding(
                        get: { geometry.bleed },
                        set: { on in
                            environment.setLivePlacement(
                                LivePlacement(frame: geometry.frame, bleed: on), layer: layer,
                                lookID: geometry.lookID)
                        })
                ) {
                    Text("Cho tràn")
                }
                .toggleStyle(.checkbox)
                .help(Text("Khối chạm đáy vùng xem chính thì kéo tới đáy màn, vào phần khuất"))
            }
        }
    }

    @ViewBuilder
    private func actions(_ editor: LivePlacementEditor) -> some View {
        Button {
            environment.undoLivePlacement()
        } label: {
            Image(systemName: "arrow.uturn.backward")
        }
        .help(Text("Hoàn tác (⌘Z khi khung LED đang chọn)"))
        .disabled(!editor.canUndo)
        Button {
            environment.endLivePlacementEditing()
        } label: {
            Text(verbatim: "Xong")
        }
        .keyboardShortcut(.defaultAction)
    }

    /// Dòng trạng thái: vị trí gắn vào Cảnh nào, và vì sao "Lưu vào Cảnh…" mờ (trước chỉ hiện khi rê chuột).
    private func status(_ geometry: LivePlacementGeometry?) -> String {
        guard let geometry else { return String(localized: "Vị trí nhớ theo từng Cảnh, không sửa tệp Cảnh.") }
        let id = geometry.lookID
        let name =
            environment.content?.look(id)?.name ?? OutputLook.builtIn(id: id, canvas: .fullHD)?.name ?? ""
        if !geometry.isPlaced {
            return UIText.s("Khối đang ở chỗ gốc của Cảnh %@. Kéo khối để đổi.", name)
        }
        if geometry.isBuiltIn {
            return UIText.s(
                "Đã gắn vào Cảnh %@ trên máy này. Cảnh dựng sẵn không ghi vào tệp được: nhân bản Cảnh nếu cần.", name)
        }
        return UIText.s("Đã gắn vào Cảnh %@ trên máy này: chọn lại Cảnh là về đúng chỗ.", name)
    }

    private func apply(_ frame: UnitRect, _ geometry: LivePlacementGeometry?) {
        guard let geometry else { return }
        environment.setLivePlacement(
            LivePlacement(frame: frame, bleed: geometry.bleed), layer: environment.livePlacementEditor.layer,
            lookID: geometry.lookID)
    }

    /// Ô số theo phần trăm của vùng xem chính.
    private func field(
        _ title: String, _ key: WritableKeyPath<UnitRect, Double>, _ geometry: LivePlacementGeometry
    ) -> some View {
        HStack(spacing: 3) {
            Text(verbatim: title).foregroundStyle(Palette.text3)
            TextField(
                value: Binding(
                    get: { (geometry.frame[keyPath: key] * 1000).rounded() / 10 },
                    set: { percent in
                        var frame = geometry.frame
                        frame[keyPath: key] = percent / 100
                        apply(frame, geometry)
                    }),
                format: .number.precision(.fractionLength(0...1))
            ) {
                Text(verbatim: title)
            }
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .frame(width: 46)
            .accessibilityLabel(Text(verbatim: "\(title) (%)"))
        }
    }

    private func warning(_ layer: PlacedLayer, _ geometry: LivePlacementGeometry?) -> String? {
        if environment.storedPlacementLayer(layer) == .ribbon {
            // Dải luôn nằm đè, chữ giữ nguyên cỡ (Phuoc 2026-12-31): chỉ nhắc khi dải đang che chữ.
            return environment.zoomRibbonCoversText
                ? String(localized: "Dải đang che chữ trang chiếu: kéo dải lên đỉnh hay thu hẹp sang góc.") : nil
        }
        guard let geometry else {
            return layer == .zoom
                ? String(localized: "Chưa có hình Zoom trên LED (hoặc đang ở kiểu Dải Zoom): bật Zoom để chỉnh.")
                : String(localized: "Cảnh này không hiện phụ đề trên LED.")
        }
        let frame = geometry.frame
        if layer == .zoom, frame.width * frame.height < 0.09 {
            return String(localized: "Khối Zoom nhỏ: khuôn mặt người dự khó nhận ra trên LED.")
        }
        if layer == .captions, frame.width < 0.4 {
            return "Khối phụ đề hẹp hơn 40% bề rộng: mỗi dòng ít chữ, đổi dòng nhanh."
        }
        let other: PlacedLayer = layer == .zoom ? .captions : .zoom
        if let second = environment.livePlacementGeometry(other), Self.overlaps(frame, second.frame) {
            return String(localized: "Khối Zoom và khối phụ đề đang chồng lên nhau.")
        }
        return nil
    }

    static func overlaps(_ a: UnitRect, _ b: UnitRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    private func confirmSave(_ layer: PlacedLayer) {
        let alert = NSAlert()
        alert.messageText = UIText.s("Lưu vị trí khối %@ vào Cảnh?", environment.placementTitle(layer))
        alert.informativeText =
            String(
                localized: "Cảnh đang chiếu sẽ dùng vị trí này cho mọi buổi sau. Vị trí trực tiếp được bỏ sau khi lưu.")
        alert.addButton(withTitle: String(localized: "Lưu vào Cảnh"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        environment.saveLivePlacementToLook(layer)
    }
}
