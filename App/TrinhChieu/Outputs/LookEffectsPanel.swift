import CoreModel
import SwiftUI

/// Mục "Bộ lọc" trong bảng thuộc tính của trình soạn cảnh (TB.3 PR 3, mẫu `design/looks.html`, một mục theo khuyến
/// nghị Phuoc duyệt 2026-12-17): số bộ lọc đang bật và Đặt lại, bốn kiểu đặt sẵn, bo góc, viền, đổ bóng mềm, cắt bốn
/// cạnh, màu, làm mờ (chữ không làm mờ; mỗi cảnh tối đa 2 vùng), lật ngang.
/// Kéo thanh trượt chỉ xem trước trong khung vẽ (`change(_, false)`); thả tay mới lưu và áp lên LED
/// (`change(_, true)`), để đầu ra chỉ dựng lại khi thông số đã chốt.
struct LookEffectsPanel: View {
    let filters: LookFilters
    let editable: Bool
    /// Vùng mang chữ (trang chiếu, phụ đề): không làm mờ, không lật.
    var carriesText = false
    /// Vùng này làm mờ được: không mang chữ và cảnh chưa đủ số vùng mờ (``LookEditing/maximumBlurredRegions``).
    var canBlur = true
    /// Tên các vùng khác đang làm mờ, để nêu khi đã đủ giới hạn.
    var blurredNames: [String] = []
    let change: (LookFilters, _ committed: Bool) -> Void
    /// Thông số lúc đang kéo. `onEditingChanged` của `Slider` giữ closure của lần vẽ khi bắt đầu kéo, nên thả tay mà
    /// lưu `filters` thì lưu số cũ và thanh trượt nhảy về; lưu số này mới đúng.
    @State private var dragged: LookFilters?

    /// Kiểu đặt sẵn: chỉ đổi bo góc, viền, bóng; giữ cắt và chỉnh màu.
    struct Preset: Identifiable {
        let name: String
        let cornerRadius: Double
        let borderWidth: Double
        let borderColor: RGBA
        let shadowRadius: Double
        let shadowOffset: Double
        let shadowOpacity: Double

        var id: String { name }

        func applied(to filters: LookFilters) -> LookFilters {
            var result = filters
            result.cornerRadius = cornerRadius
            result.borderWidth = borderWidth
            result.borderColor = borderColor
            result.shadowRadius = shadowRadius
            result.shadowOffset = shadowOffset
            result.shadowOpacity = shadowOpacity
            return result
        }

        func matches(_ filters: LookFilters) -> Bool {
            applied(to: filters) == filters
        }
    }

    static let presets: [Preset] = [
        Preset(
            name: String(localized: "Phẳng"), cornerRadius: 0, borderWidth: 0,
            borderColor: LookFilters.defaultBorderColor,
            shadowRadius: 0, shadowOffset: 12, shadowOpacity: 0.45),
        Preset(
            name: String(localized: "Kính"), cornerRadius: 0.06, borderWidth: 1.5,
            borderColor: RGBA(red: 255, green: 255, blue: 255, alpha: 70),
            shadowRadius: 30, shadowOffset: 10, shadowOpacity: 0.35),
        Preset(
            name: String(localized: "Viền mảnh"), cornerRadius: 0.03, borderWidth: 2,
            borderColor: RGBA(red: 255, green: 255, blue: 255, alpha: 200),
            shadowRadius: 0, shadowOffset: 12, shadowOpacity: 0.45),
        Preset(
            name: String(localized: "Nổi"), cornerRadius: 0.05, borderWidth: 0,
            borderColor: LookFilters.defaultBorderColor,
            shadowRadius: 48, shadowOffset: 18, shadowOpacity: 0.6),
    ]

    /// Màu viền: trắng, đen, vàng nhạt; độ trong chỉnh riêng.
    static let borderColors: [(name: String, color: RGBA)] = [
        (String(localized: "Trắng"), RGBA(red: 255, green: 255, blue: 255)),
        (String(localized: "Đen"), RGBA(red: 0, green: 0, blue: 0)),
        (String(localized: "Vàng nhạt"), RGBA(red: 232, green: 201, blue: 135)),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Bộ lọc").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text)
                Spacer()
                let count = filters.activeCount
                Text(verbatim: count > 0 ? UIText.s("%@ đang bật", "\(count)") : String(localized: "chưa bật"))
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                Button {
                    change(.none, true)
                } label: {
                    Text("Đặt lại")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(count == 0)
            }
            HStack(spacing: 6) {
                ForEach(Self.presets) { preset in
                    let active = preset.matches(filters)
                    Button {
                        change(preset.applied(to: filters), true)
                    } label: {
                        Text(verbatim: preset.name)
                    }
                    .buttonStyle(ControlButtonStyle(kind: active ? .primary : .standard, small: true))
                }
            }
            slider(String(localized: "Bo góc"), value: \.cornerRadius, in: 0...0.25) { "\(Int(($0 * 100).rounded()))%" }
            slider(String(localized: "Viền"), value: \.borderWidth, in: 0...12) { Self.pixels($0) }
            if filters.borderWidth > 0 {
                HStack(spacing: 6) {
                    ForEach(Self.borderColors, id: \.name) { entry in
                        swatch(entry.name, color: entry.color)
                    }
                    Spacer()
                }
                slider(String(localized: "Độ đậm viền"), value: \.borderAlpha, in: 0.05...1) {
                    "\(Int(($0 * 100).rounded()))%"
                }
            }
            Toggle(
                isOn: Binding(
                    get: { filters.shadowRadius > 0 },
                    set: { on in
                        var updated = filters
                        updated.shadowRadius = on ? 30 : 0
                        change(updated, true)
                    })
            ) {
                Text("Đổ bóng mềm").font(Typography.body)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            if filters.shadowRadius > 0 {
                slider(String(localized: "Độ mềm"), value: \.shadowRadius, in: 4...80) { Self.pixels($0) }
                slider(String(localized: "Độ lệch"), value: \.shadowOffset, in: 0...40) { Self.pixels($0) }
                slider(String(localized: "Độ đậm bóng"), value: \.shadowOpacity, in: 0.1...1) {
                    "\(Int(($0 * 100).rounded()))%"
                }
            }
            cropSection
            colorSection
            blurSection
            Toggle(
                isOn: Binding(
                    get: { filters.flipHorizontal },
                    set: { on in
                        var updated = filters
                        updated.flipHorizontal = on
                        change(updated, true)
                    })
            ) {
                Text("Lật ngang").font(Typography.body)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(carriesText)
            Text(verbatim: carriesText ? LookLayerText.textOnlyNote : LookLayerText.previewNote)
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(!editable)
    }

    /// Cắt bốn cạnh, phần trăm cạnh tương ứng (0...45%).
    private var cropSection: some View {
        let edges: [(String, WritableKeyPath<CoreModel.EdgeInsets, Double>)] = [
            (String(localized: "Trên"), \.top), (String(localized: "Phải"), \.right),
            (String(localized: "Dưới"), \.bottom), (String(localized: "Trái"), \.left),
        ]
        return VStack(alignment: .leading, spacing: 4) {
            Text("Cắt").font(Typography.caption).foregroundStyle(Palette.text3)
            HStack(spacing: 6) {
                ForEach(edges, id: \.0) { edge in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: edge.0).font(Typography.caption).foregroundStyle(Palette.text2)
                        LookPercentField(value: filters.crop[keyPath: edge.1], maximum: LookFilters.maximumCrop) {
                            value in
                            var updated = filters
                            updated.crop[keyPath: edge.1] = value
                            change(updated, true)
                        }
                    }
                }
            }
        }
    }

    /// Làm mờ: chữ không làm mờ; đã đủ vùng mờ thì mờ thanh trượt và nêu tên hai vùng đang mờ.
    @ViewBuilder private var blurSection: some View {
        if carriesText {
            EmptyView()
        } else if canBlur || filters.blurRadius > 0 {
            slider(String(localized: "Làm mờ"), value: \.blurRadius, in: LookFilters.blurRange) { Self.pixels($0) }
        } else {
            slider(String(localized: "Làm mờ"), value: \.blurRadius, in: LookFilters.blurRange) { Self.pixels($0) }
                .disabled(true)
            Label {
                Text(verbatim: LookLayerText.blurFull(blurredNames))
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(Typography.caption).foregroundStyle(Palette.warn)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Chỉnh màu: làm tối nền dưới chữ hay dưới bản video nhỏ. Chạy trong shader của lớp, gần như không tốn GPU.
    @ViewBuilder private var colorSection: some View {
        HStack(spacing: 6) {
            Text("Màu").font(Typography.caption).foregroundStyle(Palette.text3)
            Spacer()
            Button {
                var updated = filters
                updated.brightness = Self.dimmed.brightness
                updated.saturation = Self.dimmed.saturation
                change(updated, true)
            } label: {
                Text("Nền tối")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .help(Text("Làm tối và giảm màu để chữ hay video nhỏ phía trên nổi lên"))
            Button {
                var updated = filters
                updated.brightness = 0
                updated.contrast = 1
                updated.saturation = 1
                change(updated, true)
            } label: {
                Text("Màu gốc")
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            .disabled(filters.brightness == 0 && filters.contrast == 1 && filters.saturation == 1)
        }
        slider(String(localized: "Độ sáng"), value: \.brightness, in: LookFilters.brightnessRange) { value in
            let percent = Int((value * 100).rounded())
            return percent > 0 ? "+\(percent)%" : "\(percent)%"
        }
        slider(String(localized: "Tương phản"), value: \.contrast, in: LookFilters.contrastRange) {
            "\(Int(($0 * 100).rounded()))%"
        }
        slider(String(localized: "Bão hoà"), value: \.saturation, in: LookFilters.saturationRange) {
            "\(Int(($0 * 100).rounded()))%"
        }
    }

    /// Kiểu "Nền tối": tối 45%, màu còn 80%.
    static let dimmed = (brightness: -0.45, saturation: 0.8)

    private func slider(
        _ title: String, value: WritableKeyPath<LookFilters, Double>, in range: ClosedRange<Double>,
        format: @escaping (Double) -> String
    ) -> some View {
        let current = filters[keyPath: value]
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(verbatim: title).font(Typography.caption).foregroundStyle(Palette.text2)
                Spacer()
                Text(verbatim: format(current)).font(Typography.number).foregroundStyle(Palette.text3)
            }
            Slider(
                value: Binding(
                    get: { min(max(current, range.lowerBound), range.upperBound) },
                    set: { newValue in
                        var updated = dragged ?? filters
                        updated[keyPath: value] = newValue
                        dragged = updated
                        change(updated, false)
                    }),
                in: range
            ) {
                Text(verbatim: title)
            } onEditingChanged: { editing in
                if editing {
                    dragged = nil
                } else {
                    change(dragged ?? filters, true)
                    dragged = nil
                }
            }
            .tint(Palette.accent)
            .labelsHidden()
            .controlSize(.small)
        }
    }

    private func swatch(_ name: String, color: RGBA) -> some View {
        let selected =
            filters.borderColor.red == color.red && filters.borderColor.green == color.green
            && filters.borderColor.blue == color.blue
        return Button {
            var updated = filters
            updated.borderColor = RGBA(
                red: color.red, green: color.green, blue: color.blue, alpha: filters.borderColor.alpha)
            change(updated, true)
        } label: {
            Circle()
                .fill(Self.swiftUIColor(color))
                .frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(selected ? Palette.accent : Palette.lineStrong, lineWidth: 2))
        }
        .buttonStyle(.hoverPlain)
        .help(Text(verbatim: name))
    }

    static func swiftUIColor(_ color: RGBA) -> Color {
        Color(red: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255)
    }

    private static func pixels(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(value)) px" : String(format: "%.1f px", value)
    }
}

extension LookFilters {
    /// Độ trong của viền, 0...1, để trình soạn dùng chung thanh trượt.
    var borderAlpha: Double {
        get { Double(borderColor.alpha) / 255 }
        set { borderColor.alpha = UInt8((min(max(newValue, 0), 1) * 255).rounded()) }
    }
}

/// Ô phần trăm của phần cắt: gõ 0...45, `↩` hoặc rời ô thì áp; chữ không phải số thì trả về giá trị cũ.
struct LookPercentField: View {
    /// 0...`maximum`, tỉ lệ.
    let value: Double
    let maximum: Double
    let commit: (Double) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 2) {
            TextField(text: $text) {
                Text(verbatim: "%")
            }
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .font(Typography.number)
            .multilineTextAlignment(.trailing)
            .frame(width: 42)
            .focused($focused)
            .onSubmit(apply)
            Text(verbatim: "%").font(Typography.caption).foregroundStyle(Palette.text3)
        }
        .onAppear { text = Self.format(value) }
        .onChange(of: value) { _, newValue in
            if !focused { text = Self.format(newValue) }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { apply() }
        }
    }

    private func apply() {
        guard let parsed = Self.parse(text, maximum: maximum), abs(parsed - value) > 1e-9 else {
            text = Self.format(value)
            return
        }
        commit(parsed)
    }

    /// "12" → 0,12; kẹp trong 0...`maximum`; không phải số thì `nil`.
    static func parse(_ text: String, maximum: Double) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let number = Double(cleaned), number.isFinite else { return nil }
        return min(max(number / 100, 0), maximum)
    }

    static func format(_ value: Double) -> String {
        String(Int((value * 100).rounded()))
    }
}

/// Thanh "Độ mờ" của vùng (0...100%): kéo chỉ xem trước trong khung vẽ, thả tay mới lưu, như ``LookEffectsPanel``.
struct LookOpacitySlider: View {
    let opacity: Double
    let enabled: Bool
    let change: (Double, _ committed: Bool) -> Void
    @State private var dragged: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Độ mờ").font(Typography.caption).foregroundStyle(Palette.text2)
                Spacer()
                Text(verbatim: "\(Int(((dragged ?? opacity) * 100).rounded()))%")
                    .font(Typography.number).foregroundStyle(Palette.text3)
            }
            Slider(
                value: Binding(
                    get: { min(max(dragged ?? opacity, 0), 1) },
                    set: { newValue in
                        dragged = newValue
                        change(newValue, false)
                    }),
                in: 0...1
            ) {
                Text("Độ mờ")
            } onEditingChanged: { editing in
                if !editing {
                    change(dragged ?? opacity, true)
                    dragged = nil
                }
            }
            .tint(Palette.accent)
            .labelsHidden()
            .controlSize(.small)
            .disabled(!enabled)
        }
    }
}
