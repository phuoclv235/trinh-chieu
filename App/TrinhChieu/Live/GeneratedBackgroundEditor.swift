import AppKit
import CoreModel
import LibraryStore
import RenderEngine
import SwiftUI
import os

/// Yêu cầu mở hộp sửa Nền chuyển động (N7.3). `media` là `nil` khi tạo nền mới.
struct GeneratedBackgroundEditRequest: Identifiable, Equatable {
    let id = UUID()
    let media: MediaID?
}

/// Bộ màu dựng sẵn của hộp sửa (mẫu `design/generated-backgrounds.html`): tông trầm để chữ trắng dễ đọc.
enum GeneratedBackgroundPalettes {
    static let all: [(name: String, colors: [RGBA])] = [
        (String(localized: "Biển đêm"), ["0b1f3a", "12466b", "1d6f8c"].compactMap(color)),
        (String(localized: "Hoàng hôn"), ["2a1030", "6b2140", "a14a2f"].compactMap(color)),
        (String(localized: "Rừng sớm"), ["0d2219", "1f4d36", "4d6b2f"].compactMap(color)),
        (String(localized: "Than ấm"), ["17120f", "3a2418", "6b4a2a"].compactMap(color)),
        (String(localized: "Tím lặng"), ["160f2e", "33215e", "5b3a7a"].compactMap(color)),
        (String(localized: "Bạc"), ["121417", "2a3038", "4a5361"].compactMap(color)),
    ]

    private static func color(_ hex: String) -> RGBA? {
        try? RGBA(hex: "#" + hex)
    }
}

extension AppEnvironment {
    /// Mở hộp sửa cho Nền chuyển động `media`, hay hộp tạo nền mới khi `nil`.
    func editGeneratedBackground(_ media: MediaID?) {
        generatedBackgroundEdit = GeneratedBackgroundEditRequest(media: media)
    }

    /// Nhân bản một Nền chuyển động thành tệp mới "<tên> (bản sao)" trong ngăn Nền.
    func duplicateGeneratedBackground(_ info: MediaAssetInfo) async {
        guard let library, let spec = content?.generatedBackground(info.id) else { return }
        do {
            try await library.addGeneratedBackground(spec, name: UIText.s("%@ (bản sao)", "\(info.originalName)"))
        } catch {
            Logger(.media, "GeneratedBackground").error(
                "Không nhân bản được Nền chuyển động: \(String(describing: error), privacy: .public)")
        }
    }
}

/// Hộp sửa Nền chuyển động (N7.3, mẫu `design/generated-backgrounds.html` trạng thái `edit`, `live`, `builtin`,
/// `warn`). Ô xem sống bên trái vẽ bằng đúng shader của bộ trộn, chữ mẫu đè lên để thấy độ dễ đọc; bên phải là kiểu,
/// bộ màu, ba màu tự chọn, Tốc độ, Độ tối, Hạt mịn và "Đứng yên trên hình gửi Zoom". Nền đang lên LED thì mỗi lần
/// chỉnh LED đổi theo ngay; Huỷ trả lại thông số cũ. Nền dựng sẵn không bị sửa: Lưu tạo bản sao.
struct GeneratedBackgroundEditor: View {
    let request: GeneratedBackgroundEditRequest
    let onClose: () -> Void
    @Environment(AppEnvironment.self) private var environment

    @State private var spec = GeneratedBackground(palette: GeneratedBackgroundPalettes.all[0].colors)
    @State private var original: GeneratedBackground?
    @State private var name = String(localized: "Nền chuyển động mới")
    @State private var showsText = true
    @State private var preview: GeneratedBackgroundPreview?
    @State private var saving = false
    @State private var failure: String?
    @State private var loaded = false

    private var builtIn: GeneratedBackground.BuiltIn? {
        request.media.flatMap { GeneratedBackground.builtIn($0) }
    }

    /// Nền đang trên lớp Nền của LED: chỉnh là đẩy thẳng vào bộ trộn.
    private var isLive: Bool {
        guard let media = request.media, builtIn == nil else { return false }
        return environment.show?.state.backgroundOverride == media
    }

    var body: some View {
        VStack(spacing: 0) {
            head
            Hairline()
            HStack(alignment: .top, spacing: 0) {
                view
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .overlay(alignment: .trailing) { Rectangle().fill(Palette.line).frame(width: 1) }
                controls
                    .frame(width: 320)
                    .padding(20)
            }
            Hairline()
            foot
        }
        .frame(width: 1000)
        .background(Palette.bgOverlay)
        .onAppear(perform: load)
        .onDisappear { preview?.stop() }
        .onChange(of: spec) { _, value in
            preview?.show(value)
            if isLive, let media = request.media { environment.engine?.updateGeneratedBackground(media, value) }
        }
    }

    // MARK: - Khối

    private var head: some View {
        HStack(spacing: 12) {
            Text("Nền chuyển động").font(Typography.blockTitle).foregroundStyle(Palette.text)
            TextField("", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 320)
                .accessibilityLabel(Text("Tên"))
            if isLive {
                Pill(text: String(localized: "Đang lên LED"), foreground: Palette.onAccent, background: Palette.accent)
            } else if builtIn != nil {
                Pill(
                    text: String(localized: "Bản sao của nền dựng sẵn"), foreground: Palette.text2,
                    background: Palette.bgRaised)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var view: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                if let preview {
                    OutputPreview(layer: preview.layer)
                } else {
                    Palette.bgStage
                }
                if showsText {
                    VStack(spacing: 8) {
                        Text("Hãy hát cho Đức Giê-hô-va một bài ca mới")
                            .font(.system(size: 26, weight: .semibold))
                        Text("Thi Thiên 96:1").font(.system(size: 14))
                    }
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .padding(24)
                    .allowsHitTesting(false)
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong))
            HStack(spacing: 8) {
                Image(systemName: "eye").font(.system(size: 11)).foregroundStyle(Palette.text3)
                Text("Chữ mẫu trắng như trên trang chiếu").font(Typography.caption).foregroundStyle(
                    Palette.text3)
                Spacer(minLength: 8)
                Picker(selection: $showsText) {
                    Text("Có chữ").tag(true)
                    Text("Chỉ nền").tag(false)
                } label: {
                    Text("Chữ mẫu")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
            }
            if spec.isHardToRead(text: .white) {
                message(
                    icon: "exclamationmark.triangle", tint: Palette.late,
                    bold: String(localized: "Chữ khó đọc trên nền này."),
                    text: UIText.s(
                        """
                        Chỗ sáng nhất của nền chỉ đạt tương phản %@:1 với chữ trắng (cần 4,5:1). Tăng Độ tối \
                        hay chọn màu trầm hơn.
                        """,
                        spec.contrast(with: .white).formatted(.number.precision(.fractionLength(1)))))
            }
            if isLive {
                message(
                    icon: "dot.radiowaves.left.and.right", tint: Palette.accent, bold: nil,
                    text: String(localized: "Nền này đang lên LED. Mỗi lần chỉnh, LED đổi theo ngay."))
            }
            if let builtIn {
                message(
                    icon: "square.on.square", tint: Palette.text3, bold: nil,
                    text: UIText.s(
                        "Nền dựng sẵn không bị sửa. Lưu sẽ tạo tệp mới “%@ (bản sao)” trong thư viện.",
                        "\(builtIn.name)"))
            }
            if let failure {
                message(icon: "exclamationmark.triangle", tint: Palette.danger, bold: nil, text: failure)
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                label(String(localized: "Kiểu"))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(GeneratedBackground.Style.allCases, id: \.self) { style in
                        Button {
                            spec.style = style
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                GeneratedSwatch(palette: spec.palette)
                                    .frame(height: 34)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                Text(verbatim: style.displayName).font(Typography.caption)
                            }
                            .padding(5)
                            .background(
                                RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(
                                    spec.style == style ? Palette.accent : Palette.line,
                                    lineWidth: spec.style == style ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(spec.style == style ? Palette.text : Palette.text2)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                label(String(localized: "Bộ màu"))
                HStack(spacing: 6) {
                    ForEach(GeneratedBackgroundPalettes.all.indices, id: \.self) { index in
                        let palette = GeneratedBackgroundPalettes.all[index]
                        Button {
                            spec.palette = palette.colors
                        } label: {
                            GeneratedSwatch(palette: palette.colors)
                                .frame(height: 22)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4).strokeBorder(
                                        spec.palette == palette.colors ? Palette.accent : Palette.line,
                                        lineWidth: spec.palette == palette.colors ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                        .help(Text(verbatim: palette.name))
                        .accessibilityLabel(Text(verbatim: palette.name))
                    }
                }
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { index in
                        ColorPicker(
                            selection: Binding(
                                get: {
                                    let colors =
                                        spec.palette.isEmpty ? GeneratedBackground.defaultPalette : spec.palette
                                    return Self.color(colors[min(index, colors.count - 1)])
                                },
                                set: { value in
                                    guard let rgba = Self.rgba(value) else { return }
                                    var palette =
                                        spec.palette.isEmpty ? GeneratedBackground.defaultPalette : spec.palette
                                    while palette.count < 3 { palette.append(palette.last ?? rgba) }
                                    palette[index] = rgba
                                    spec.palette = palette
                                }),
                            supportsOpacity: false
                        ) {
                            Text(verbatim: UIText.s("Màu %@", "\(index + 1)"))
                        }
                        .labelsHidden()
                    }
                    Spacer(minLength: 8)
                    // G7: bộ màu theo Mẫu trình bày đang chiếu (hoặc mẫu mặc định của thư viện), hạ sáng tới khi chữ
                    // thân đủ tương phản. Không có mẫu nào thì nút mờ.
                    let theme = paletteTheme
                    Button {
                        if let theme { spec.palette = GeneratedPalette.derived(from: theme, dim: spec.dim) }
                    } label: {
                        Label("Lấy màu theo Mẫu trình bày", systemImage: "paintpalette")
                    }
                    .controlSize(.small)
                    .disabled(theme == nil)
                    .help(
                        Text(
                            verbatim: theme.map {
                                UIText.s("Lấy tông màu từ Mẫu trình bày “%@”, đủ tối cho chữ dễ đọc", "\($0.name)")
                            }
                                ?? String(localized: "Thư viện chưa có Mẫu trình bày")))
                }
            }
            VStack(spacing: 10) {
                sliderRow(
                    String(localized: "Tốc độ"), value: $spec.speed, range: GeneratedBackground.speedRange,
                    text: String(format: "%.1f×", spec.speed).replacingOccurrences(of: ".", with: ","))
                sliderRow(
                    String(localized: "Độ tối"), value: $spec.dim, range: GeneratedBackground.dimRange,
                    text: "\(Int((spec.dim * 100).rounded()))%")
                sliderRow(
                    String(localized: "Hạt mịn"), value: $spec.grain, range: GeneratedBackground.grainRange,
                    text: "\(Int((spec.grain * 100).rounded()))%")
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Đứng yên trên hình gửi Zoom").font(Typography.bodyStrong).foregroundStyle(
                        Palette.text)
                    Text(
                        verbatim:
                            "Zoom nén hình chuyển động kém, nên hình gửi Zoom giữ một khung đứng yên. LED vẫn chuyển động."
                    )
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Toggle(isOn: $spec.stillOnBroadcast) { Text("Đứng yên trên hình gửi Zoom") }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
        }
    }

    private var foot: some View {
        HStack(spacing: 8) {
            Text("Lặp mỗi 2 phút, không thấy mối nối · chạy trên GPU")
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
            Spacer(minLength: 8)
            Button {
                cancel()
            } label: {
                Text("Huỷ")
            }
            .buttonStyle(ControlButtonStyle())
            .keyboardShortcut(.cancelAction)
            Button {
                Task { await save() }
            } label: {
                Text(verbatim: builtIn != nil ? "Lưu bản sao" : "Lưu")
            }
            .buttonStyle(ControlButtonStyle(kind: .primary))
            .keyboardShortcut(.defaultAction)
            .disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func label(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String)
        -> some View
    {
        HStack(spacing: 10) {
            Text(verbatim: title).font(Typography.caption).foregroundStyle(Palette.text2).frame(
                width: 56, alignment: .leading)
            Slider(value: value, in: range).controlSize(.small)
            Text(verbatim: text).font(Typography.numberSmall).foregroundStyle(Palette.text2).frame(
                width: 40, alignment: .trailing)
        }
    }

    private func message(icon: String, tint: Color, bold: String?, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(tint).font(.system(size: 12))
            (Text(verbatim: bold.map { $0 + " " } ?? "").foregroundStyle(Palette.text) + Text(verbatim: text))
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(tint.opacity(0.6)))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Thao tác

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let media = request.media, let stored = environment.content?.generatedBackground(media) {
            spec = stored
            original = stored
            let infoName = environment.content?.mediaInfo(media)?.originalName ?? name
            name = builtIn != nil ? UIText.s("%@ (bản sao)", "\(infoName)") : infoName
        } else if let media = request.media, let builtIn = GeneratedBackground.builtIn(media) {
            spec = builtIn.background
            name = UIText.s("%@ (bản sao)", "\(builtIn.name)")
        }
        if let engine = environment.engine {
            let preview = engine.makeGeneratedBackgroundPreview()
            preview.show(spec)
            preview.start()
            self.preview = preview
        }
    }

    private func cancel() {
        if isLive, let media = request.media, let original {
            environment.engine?.updateGeneratedBackground(media, original)
        }
        preview?.stop()
        onClose()
    }

    private func save() async {
        guard let library = environment.library else { return }
        saving = true
        defer { saving = false }
        let title = name.trimmingCharacters(in: .whitespaces)
        do {
            if let media = request.media, builtIn == nil {
                try await library.updateGeneratedBackground(id: media, spec)
                try await library.renameGeneratedBackground(id: media, to: title)
                environment.engine?.updateGeneratedBackground(media, spec)
            } else {
                try await library.addGeneratedBackground(spec, name: title)
            }
            preview?.stop()
            onClose()
        } catch {
            Logger(.media, "GeneratedBackground").error(
                "Không lưu được Nền chuyển động: \(String(describing: error), privacy: .public)")
            failure = String(
                localized: "Hệ thống chưa lưu được nền này. Bạn kiểm tra ổ chứa thư viện còn chỗ trống rồi thử lại.")
        }
    }

    static func color(_ rgba: RGBA) -> Color {
        Color(.sRGB, red: Double(rgba.red) / 255, green: Double(rgba.green) / 255, blue: Double(rgba.blue) / 255)
    }

    static func rgba(_ color: Color) -> RGBA? {
        guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }
        return RGBA(red: byte(srgb.redComponent), green: byte(srgb.greenComponent), blue: byte(srgb.blueComponent))
    }
}

/// Dải màu theo bộ màu của Nền chuyển động: ảnh nhỏ của thẻ và ô chọn kiểu, bộ màu (không cần GPU).
extension GeneratedBackgroundEditor {
    /// Mẫu trình bày để lấy màu: mẫu của trang đang lên LED, rồi mẫu mặc định của thư viện, rồi mẫu đầu tiên.
    var paletteTheme: Theme? {
        if let live = environment.show?.state.live, let sequence = environment.sequence(for: live.source),
            let theme = environment.theme(for: sequence)
        {
            return theme
        }
        guard let library = environment.library else { return nil }
        if let id = library.info.defaultThemeID, let theme = library.themes[id] { return theme }
        return library.sortedThemes.first
    }
}

struct GeneratedSwatch: View {
    let palette: [RGBA]

    var body: some View {
        LinearGradient(
            colors: (palette.isEmpty ? GeneratedBackground.defaultPalette : palette).map(
                GeneratedBackgroundEditor.color),
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Ô "Nền chuyển động mới" cuối lưới ngăn Nền (N7.3, mẫu trạng thái `panel`): bấm mở hộp tạo nền mới.
struct NewGeneratedBackgroundTile: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        Button {
            environment.editGeneratedBackground(nil)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .strokeBorder(
                            isHovered ? Palette.text3 : Palette.lineStrong,
                            style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    VStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .light))
                        Text("Nền chuyển động mới")
                            .font(Typography.caption)
                    }
                    .foregroundStyle(isHovered ? Palette.text : Palette.text3)
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                Text(verbatim: " ")
                    .font(Typography.control)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(Text("Tạo nền chuyển động nhẹ máy, vẽ thẳng trên GPU"))
    }
}
