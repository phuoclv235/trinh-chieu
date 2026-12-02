import CoreModel
import SwiftUI

/// Mục "Hiệu ứng" trong bảng thuộc tính của trình soạn cảnh: bo góc, viền, đổ bóng mềm và bốn kiểu đặt sẵn.
/// Kéo thanh trượt chỉ xem trước trong khung vẽ (`change(_, false)`); thả tay mới lưu và áp lên LED
/// (`change(_, true)`), để đầu ra chỉ dựng lại khi thông số đã chốt.
struct LookEffectsPanel: View {
    let filters: LookFilters
    let editable: Bool
    /// Vùng này làm mờ được: không mang chữ và cảnh chưa đủ số vùng mờ (``LookEditing/maximumBlurredRegions``).
    var canBlur = true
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
            name: "Phẳng", cornerRadius: 0, borderWidth: 0, borderColor: LookFilters.defaultBorderColor,
            shadowRadius: 0, shadowOffset: 12, shadowOpacity: 0.45),
        Preset(
            name: "Kính", cornerRadius: 0.06, borderWidth: 1.5,
            borderColor: RGBA(red: 255, green: 255, blue: 255, alpha: 70),
            shadowRadius: 30, shadowOffset: 10, shadowOpacity: 0.35),
        Preset(
            name: "Viền mảnh", cornerRadius: 0.03, borderWidth: 2,
            borderColor: RGBA(red: 255, green: 255, blue: 255, alpha: 200),
            shadowRadius: 0, shadowOffset: 12, shadowOpacity: 0.45),
        Preset(
            name: "Nổi", cornerRadius: 0.05, borderWidth: 0, borderColor: LookFilters.defaultBorderColor,
            shadowRadius: 48, shadowOffset: 18, shadowOpacity: 0.6),
    ]

    /// Màu viền: trắng, đen, vàng nhạt; độ trong chỉnh riêng.
    static let borderColors: [(name: String, color: RGBA)] = [
        ("Trắng", RGBA(red: 255, green: 255, blue: 255)),
        ("Đen", RGBA(red: 0, green: 0, blue: 0)),
        ("Vàng nhạt", RGBA(red: 232, green: 201, blue: 135)),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "Hiệu ứng").font(Typography.caption).foregroundStyle(Palette.text3)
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
            slider("Bo góc", value: \.cornerRadius, in: 0...0.25) { "\(Int(($0 * 100).rounded()))%" }
            slider("Viền", value: \.borderWidth, in: 0...12) { Self.pixels($0) }
            if filters.borderWidth > 0 {
                HStack(spacing: 6) {
                    ForEach(Self.borderColors, id: \.name) { entry in
                        swatch(entry.name, color: entry.color)
                    }
                    Spacer()
                }
                slider("Độ đậm viền", value: \.borderAlpha, in: 0.05...1) { "\(Int(($0 * 100).rounded()))%" }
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
                Text(verbatim: "Đổ bóng mềm").font(Typography.body)
            }
            .toggleStyle(.checkbox)
            if filters.shadowRadius > 0 {
                slider("Độ mềm", value: \.shadowRadius, in: 4...80) { Self.pixels($0) }
                slider("Độ lệch", value: \.shadowOffset, in: 0...40) { Self.pixels($0) }
                slider("Độ đậm bóng", value: \.shadowOpacity, in: 0.1...1) { "\(Int(($0 * 100).rounded()))%" }
            }
            colorSection
        }
        .disabled(!editable)
    }

    /// Chỉnh màu: làm tối nền dưới chữ hay dưới bản video nhỏ. Chạy trong shader của lớp, gần như không tốn GPU.
    @ViewBuilder private var colorSection: some View {
        Divider()
        HStack(spacing: 6) {
            Text(verbatim: "Màu").font(Typography.caption).foregroundStyle(Palette.text3)
            Spacer()
            Button {
                var updated = filters
                updated.brightness = Self.dimmed.brightness
                updated.saturation = Self.dimmed.saturation
                change(updated, true)
            } label: {
                Text(verbatim: "Nền tối")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .help(Text(verbatim: "Làm tối và giảm màu để chữ hay video nhỏ phía trên nổi lên"))
            Button {
                var updated = filters
                updated.brightness = 0
                updated.contrast = 1
                updated.saturation = 1
                change(updated, true)
            } label: {
                Text(verbatim: "Màu gốc")
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            .disabled(filters.brightness == 0 && filters.contrast == 1 && filters.saturation == 1)
        }
        slider("Độ sáng", value: \.brightness, in: LookFilters.brightnessRange) { value in
            let percent = Int((value * 100).rounded())
            return percent > 0 ? "+\(percent)%" : "\(percent)%"
        }
        slider("Tương phản", value: \.contrast, in: LookFilters.contrastRange) { "\(Int(($0 * 100).rounded()))%" }
        slider("Bão hoà", value: \.saturation, in: LookFilters.saturationRange) { "\(Int(($0 * 100).rounded()))%" }
        if canBlur || filters.blurRadius > 0 {
            slider("Làm mờ", value: \.blurRadius, in: LookFilters.blurRange) { Self.pixels($0) }
        } else {
            Text(verbatim: "Làm mờ: mỗi cảnh tối đa \(LookEditing.maximumBlurredRegions) vùng, không áp cho chữ.")
                .font(Typography.caption).foregroundStyle(Palette.text3)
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
        .buttonStyle(.plain)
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
