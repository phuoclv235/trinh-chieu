import CoreModel
import CoreText
import RenderEngine
import SwiftUI

/// Bảng "Kiểu đếm ngược" (TB.5 PR 2, mẫu `design/countdown-led.html` cột phải): chọn kiểu cho một khe Đồng hồ, sửa
/// chữ, vị trí, chuyển động, khi hết giờ. Mỗi lần chỉnh ghi ngay vào cài đặt máy, LED và ô xem trước đổi theo.
struct CountdownStylePanel: View {
    @Environment(AppEnvironment.self) private var environment
    let slot: Int

    @State private var fonts: [String] = []
    /// G16: kiểu đang chờ hỏi lại trước khi xoá.
    @State private var removingStyle: UUID?
    @State private var preview: CGImage?
    @State private var renderTask: Task<Void, Never>?

    /// Năm màu của mẫu: trắng, kem, vàng, cam đất, đen.
    static let swatches: [(name: String, color: RGBA)] = [
        (String(localized: "Trắng"), .white),
        ("Kem", RGBA(red: 0xF5, green: 0xE6, blue: 0xC8)),
        (String(localized: "Vàng"), RGBA(red: 0xE8, green: 0xCF, blue: 0x55)),
        (String(localized: "Cam đất"), RGBA(red: 0xF0, green: 0x81, blue: 0x4A)),
        (String(localized: "Đen"), RGBA(red: 0x15, green: 0x16, blue: 0x1A)),
    ]

    var body: some View {
        let style = environment.countdownStyle(forSlot: slot)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                previewView
                    .padding(.bottom, 12)
                presets(selected: style.id)
                group(String(localized: "Chữ")) { textControls(style) }
                group(String(localized: "Vị trí")) { positionControls(style) }
                group(String(localized: "Chuyển động")) { motionControls(style) }
                group(String(localized: "Khi hết giờ")) { endControls(style) }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
        .frame(width: 380, height: 640)
        .background(Palette.bgPanel)
        .task { await loadFonts() }
        .onAppear { renderPreview(style) }
        .onChange(of: style) { _, next in renderPreview(next) }
        .onDisappear { renderTask?.cancel() }
    }

    // MARK: - Đầu bảng, xem trước, kiểu

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: UIText.s("Kiểu đếm ngược · %@", "\(TimerNames.title(slot))"))
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            Text("Lưu theo máy và theo tệp cấu hình xuất ra. Mỗi khe Đồng hồ chọn một kiểu.")
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 12)
    }

    /// Ảnh dựng bằng đúng lõi dựng hình (`renderOffscreen`), khối ở 05:00 trên nền tối.
    private var previewView: some View {
        ZStack {
            Rectangle().fill(Color.black)
            if let preview {
                Image(decorative: preview, scale: 1)
                    .resizable()
                    .interpolation(.high)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
        .accessibilityLabel(Text("Xem trước khối đếm ngược"))
    }

    private func presets(selected: UUID) -> some View {
        let library = environment.settings.value.countdown
        return VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(library.styles, id: \.id) { item in
                    presetButton(item, isOn: item.id == selected)
                }
            }
            HStack(spacing: 6) {
                smallButton(String(localized: "Nhân bản kiểu này")) {
                    environment.duplicateCountdownStyle(selected, forSlot: slot)
                }
                .disabled(library.styles.count >= CountdownStyleLibrary.maxStyles)
                if !CountdownStyleLibrary.isBuiltIn(selected) {
                    smallButton(String(localized: "Xoá kiểu")) { removingStyle = selected }
                }
            }
        }
        .padding(.bottom, 12)
        .confirmingDelete(
            $removingStyle,
            title: { id in UIText.s("Xoá kiểu “%@”?", "\(library.style(id)?.name ?? "")") },
            message: String(localized: "Đồng hồ đang dùng kiểu này về kiểu mặc định. Không hoàn tác được."),
            perform: { id in environment.removeCountdownStyle(id) })
    }

    private func presetButton(_ item: CountdownStyle, isOn: Bool) -> some View {
        Button {
            environment.setCountdownStyle(item.id, forSlot: slot)
        } label: {
            VStack(spacing: 4) {
                AnchorGlyph(anchor: item.anchor)
                Text(verbatim: item.name)
                    .font(Typography.caption)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(isOn ? Palette.accent : Palette.text2)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius).fill(isOn ? Palette.accentSoft : Palette.bgRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isOn ? Palette.accentLine : Palette.lineStrong, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Nhóm điều khiển

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Palette.text3)
            content()
        }
        .padding(.top, 14)
        .padding(.bottom, 4)
        .overlay(alignment: .top) { Hairline() }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(verbatim: label)
                .font(Typography.control)
                .foregroundStyle(Palette.text2)
                .frame(width: 96, alignment: .leading)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
            .padding(.leading, 106)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Chữ

    @ViewBuilder private func textControls(_ style: CountdownStyle) -> some View {
        field(String(localized: "Phông")) {
            Picker(selection: binding(style, \.fontFamily)) {
                Text("Phông hệ thống").tag("system")
                if !fonts.isEmpty { Divider() }
                ForEach(fonts, id: \.self) { family in
                    Text(verbatim: family).tag(family)
                }
                if style.fontFamily != "system", !fonts.contains(style.fontFamily) {
                    Text(verbatim: UIText.s("%@ (không có trên máy này)", "\(style.fontFamily)")).tag(style.fontFamily)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
        }
        hint(String(localized: "Mọi phông đã cài trên máy. Phông không có thì dùng phông hệ thống."))
        field(String(localized: "Độ đậm")) {
            SegmentRow(
                options: [
                    (200, String(localized: "Mảnh")), (400, String(localized: "Vừa")), (600, String(localized: "Đậm")),
                    (800, String(localized: "Rất đậm")),
                ],
                selection: binding(style, \.fontWeight))
        }
        field(String(localized: "Cỡ")) {
            HStack(spacing: 8) {
                Slider(value: binding(style, \.size), in: CountdownStyle.sizeRange, step: 1)
                Text(verbatim: "\(Int(style.size.rounded()))%")
                    .font(Typography.number)
                    .foregroundStyle(Palette.text2)
                    .frame(width: 40, alignment: .trailing)
            }
        }
        hint(String(localized: "Tính theo chiều cao màn, nên LED nào cũng ra đúng tỉ lệ."))
        field(String(localized: "Màu")) {
            HStack(spacing: 6) {
                ForEach(Self.swatches, id: \.name) { swatch in
                    swatchButton(swatch.name, swatch.color, isOn: style.color == swatch.color, style: style)
                }
            }
        }
        field(String(localized: "Dòng chữ")) {
            TextField(text: binding(style, \.label)) { Text("Không có dòng chữ") }
                .textFieldStyle(.roundedBorder)
        }
        field(String(localized: "Nền chữ")) {
            SegmentRow(
                options: [
                    (CountdownBox.none, String(localized: "Không")), (.glass, String(localized: "Kính mờ")),
                    (.solid, String(localized: "Đặc")),
                ],
                selection: binding(style, \.box))
        }
    }

    private func swatchButton(_ name: String, _ color: RGBA, isOn: Bool, style: CountdownStyle) -> some View {
        Button {
            var next = style
            next.color = color
            environment.updateCountdownStyle(next)
        } label: {
            Circle()
                .fill(
                    Color(
                        .sRGB, red: Double(color.red) / 255, green: Double(color.green) / 255,
                        blue: Double(color.blue) / 255)
                )
                .frame(width: 24, height: 24)
                .overlay(Circle().strokeBorder(Palette.lineStrong, lineWidth: 1))
                .padding(3)
                .overlay(Circle().strokeBorder(isOn ? Palette.accent : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: name))
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Vị trí

    @ViewBuilder private func positionControls(_ style: CountdownStyle) -> some View {
        field("Neo") {
            Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                ForEach(0..<3, id: \.self) { row in
                    GridRow {
                        ForEach(0..<3, id: \.self) { column in
                            anchorCell(CountdownAnchor.allCases[row * 3 + column], style: style)
                        }
                    }
                }
            }
        }
        hint(String(localized: "Hàng dưới tự nằm trên phần dễ bị khuất của LED (Cài đặt › Màn hình)."))
    }

    private func anchorCell(_ anchor: CountdownAnchor, style: CountdownStyle) -> some View {
        let isOn = style.anchor == anchor
        return Button {
            var next = style
            next.anchor = anchor
            environment.updateCountdownStyle(next)
        } label: {
            RoundedRectangle(cornerRadius: 3)
                .fill(isOn ? Palette.accent : Palette.bgRaised)
                .overlay(
                    RoundedRectangle(cornerRadius: 3).strokeBorder(isOn ? Palette.accent : Palette.lineStrong)
                )
                .frame(width: 26, height: 18)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            Text(verbatim: "Neo \(CountdownAnchor.allCases.firstIndex(of: anchor).map { $0 + 1 } ?? 0)")
        )
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Chuyển động

    @ViewBuilder private func motionControls(_ style: CountdownStyle) -> some View {
        field(String(localized: "Số đổi")) {
            SegmentRow(
                options: [
                    (CountdownTick.cut, String(localized: "Cắt")), (.fade, String(localized: "Mờ")),
                    (.roll, String(localized: "Cuộn")), (.pop, String(localized: "Nảy")),
                ],
                selection: binding(style, \.tick))
        }
        field(String(localized: "Hiện, ẩn")) {
            SegmentRow(
                options: [
                    (CountdownShow.fade, String(localized: "Mờ")), (.zoom, String(localized: "Phóng")),
                    (.rise, String(localized: "Trượt lên")),
                ],
                selection: binding(style, \.show))
        }
        field(String(localized: "10 giây cuối")) {
            SegmentRow(
                options: [
                    (CountdownLastSeconds.none, String(localized: "Không")), (.beat, String(localized: "Nhịp đập")),
                    (.big, String(localized: "Số lớn")),
                ],
                selection: binding(style, \.lastSeconds))
        }
        hint(String(localized: "Số lớn: chỉ còn số giây, to giữa màn, mỗi giây nảy một lần."))
        field(String(localized: "Đổi màu")) {
            SegmentRow(
                options: [(false, String(localized: "Không")), (true, String(localized: "Vàng 1 phút cuối"))],
                selection: binding(style, \.warnColor))
        }
    }

    // MARK: - Khi hết giờ

    private enum EndKind: Hashable {
        case hide, hold, text, overrun
    }

    @ViewBuilder private func endControls(_ style: CountdownStyle) -> some View {
        let kind: EndKind = {
            switch style.end {
            case .hide: return .hide
            case .hold: return .hold
            case .text: return .text
            case .overrun: return .overrun
            }
        }()
        field(String(localized: "Hành động")) {
            Picker(
                selection: Binding(
                    get: { kind },
                    set: { next in
                        var updated = style
                        switch next {
                        case .hide: updated.end = .hide
                        case .hold: updated.end = .hold
                        case .text: updated.end = .text(Self.endText(style.end))
                        case .overrun: updated.end = .overrun
                        }
                        environment.updateCountdownStyle(updated)
                    })
            ) {
                Text("Tự ẩn khỏi LED").tag(EndKind.hide)
                Text("Giữ 00:00").tag(EndKind.hold)
                Text("Hiện dòng chữ").tag(EndKind.text)
                Text("Đếm âm (quá giờ, màu đỏ)").tag(EndKind.overrun)
            } label: {
                EmptyView()
            }
            .labelsHidden()
        }
        if kind == .text {
            field(String(localized: "Chữ khi hết")) {
                TextField(
                    // G42: ô hiện đúng chữ đã lưu (kể cả trống) như LED; không tự điền lại chữ mặc định khi xoá.
                    text: Binding(
                        get: { Self.storedEndText(style.end) },
                        set: { text in
                            var updated = style
                            updated.end = .text(String(text.prefix(CountdownEnd.maxText)))
                            environment.updateCountdownStyle(updated)
                        })
                ) { Text("Để trống thì LED không hiện chữ") }
                .textFieldStyle(.roundedBorder)
            }
        }
    }

    private static func storedEndText(_ end: CountdownEnd) -> String {
        if case .text(let text) = end { return text }
        return ""
    }

    private static func endText(_ end: CountdownEnd) -> String {
        if case .text(let text) = end, !text.isEmpty { return text }
        return String(localized: "Chúng ta cùng bắt đầu")
    }

    // MARK: - Hỗ trợ

    /// Ràng một trường của kiểu: đổi là ghi ngay (lõi kẹp giá trị ngoài khoảng).
    private func binding<Value>(_ style: CountdownStyle, _ path: WritableKeyPath<CountdownStyle, Value>) -> Binding<
        Value
    > {
        Binding(
            get: { style[keyPath: path] },
            set: { value in
                var next = style
                next[keyPath: path] = value
                environment.updateCountdownStyle(next)
            })
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
                .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Danh sách phông đọc ở nền (Core Text), không chặn luồng chính; lỗi thì chỉ còn phông hệ thống.
    private func loadFonts() async {
        let families = await Task.detached(priority: .utility) { () -> [String] in
            let names = (CTFontManagerCopyAvailableFontFamilyNames() as? [String]) ?? []
            return names.filter { !$0.hasPrefix(".") }.sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }
        }.value
        fonts = families
    }

    /// Dựng lại ô xem trước sau 120 ms không chỉnh (kéo thanh Cỡ không dựng từng bước).
    private func renderPreview(_ style: CountdownStyle) {
        renderTask?.cancel()
        let scene = Self.previewScene(style)
        renderTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let image = await Self.render(scene)
            guard !Task.isCancelled, let image else { return }
            preview = image.image
        }
    }

    static let previewCanvas = PixelSize(width: 1920, height: 1080)

    /// Cảnh xem trước: nền tối, khối ở 05:00 đứng yên.
    static func previewScene(_ style: CountdownStyle) -> RenderScene {
        let canvas = previewCanvas
        let now = Date()
        let timer = TimerState(setup: .countdown(duration: 300), startedAt: nil)
        let background = RenderLayer(
            kind: .background, contentID: UUID(hashing: "countdown-preview:background"),
            items: [
                .color(
                    RGBA(red: 0x1B, green: 0x1F, blue: 0x2A),
                    frame: PixelRect(x: 0, y: 0, width: canvas.width, height: canvas.height))
            ])
        let layers = LedCountdownLayout.layers(
            style: style, timer: timer, finishedText: false, canvas: canvas, area: .full, now: now)
        return RenderScene(canvasSize: canvas, layers: [background] + layers)
    }

    nonisolated private static func render(_ scene: RenderScene) async -> PreviewImage? {
        do {
            let image = try await RenderEngine.renderOffscreen(
                scene, size: PixelSize(width: 640, height: 360), at: 0.5)
            return PreviewImage(image: image)
        } catch {
            return nil
        }
    }
}

/// Ảnh vừa dựng, chuyển từ luồng dựng về luồng chính. `CGImage` không đổi sau khi tạo nên chuyển an toàn.
private final class PreviewImage: @unchecked Sendable {
    let image: CGImage

    init(image: CGImage) {
        self.image = image
    }
}

/// Hình nhỏ khung màn có khối ở vị trí neo (ô kiểu của mẫu).
private struct AnchorGlyph: View {
    let anchor: CountdownAnchor

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .strokeBorder(lineWidth: 1)
            .frame(width: 34, height: 19)
            .overlay(alignment: alignment) {
                RoundedRectangle(cornerRadius: 1)
                    .frame(width: anchor == .center ? 20 : 10, height: anchor == .center ? 9 : 5)
                    .padding(2)
            }
            .opacity(0.8)
    }

    private var alignment: Alignment {
        switch anchor {
        case .topLeft: .topLeading
        case .top: .top
        case .topRight: .topTrailing
        case .left: .leading
        case .center: .center
        case .right: .trailing
        case .bottomLeft: .bottomLeading
        case .bottom: .bottom
        case .bottomRight: .bottomTrailing
        }
    }
}

/// Hàng nút chọn một (mẫu: `.seg`): ô đang chọn nền cam nhạt, chữ cam đất.
struct SegmentRow<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                let isOn = option.0 == selection
                Button {
                    selection = option.0
                } label: {
                    Text(verbatim: option.1)
                        .font(isOn ? Typography.controlStrong : Typography.control)
                        .foregroundStyle(isOn ? Palette.accent : Palette.text)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(isOn ? Palette.accentSoft : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                if index < options.count - 1 {
                    Rectangle().fill(Palette.lineStrong).frame(width: 1, height: 28)
                }
            }
        }
        .background(Palette.bgRaised)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
    }
}
