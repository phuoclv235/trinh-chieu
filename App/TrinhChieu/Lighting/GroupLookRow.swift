import AppKit
import CoreModel
import Lighting
import SwiftUI

/// Một hàng "Nhóm đèn" của cửa sổ Cảnh đèn (mẫu `design/lighting.html?view=scenes`, `.sc-row`): tên nhóm, số đèn và
/// kiểu, công tắc "Đổi nhóm này"; bật thì có điều khiển theo kiểu nhóm, tắt thì dòng "Giữ nguyên".
struct GroupLookRow: View {
    let group: FixtureGroup
    let kind: LightSceneEditing.GroupKind
    let stacking: LightScene.Stacking
    /// `nil` hoặc rỗng: nhóm giữ nguyên.
    let look: LightLook?
    /// Hàng khi bật lại "Đổi nhóm này" (hàng trước khi tắt, không có thì hàng gợi ý).
    let restoreLook: LightLook
    let showsDivider: Bool
    let onChange: (LightLook) -> Void

    var body: some View {
        let isOn = !(look?.isEmpty ?? true)
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: group.name).font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Text(verbatim: LightSceneEditing.groupSubtitle(count: group.members.count, kind: kind))
                    .font(Typography.small).foregroundStyle(Palette.text3)
                Toggle(
                    isOn: Binding(
                        get: { isOn },
                        set: { onChange($0 ? restoreLook : LightLook()) })
                ) {
                    Text("Đổi nhóm này").font(Typography.caption).foregroundStyle(Palette.text2)
                }
                .toggleStyle(.switch).controlSize(.mini)
                .padding(.top, 4)
            }
            .frame(width: 170, alignment: .leading)
            if let look, isOn {
                LookControls(kind: kind, look: look, subject: group.name, onChange: onChange)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "lock").accessibilityHidden(true)
                    Text(verbatim: LightSceneEditing.keepLine(group: group.name, stacking: stacking))
                }
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            if showsDivider { Hairline() }
        }
    }
}

/// Điều khiển của một hàng (nhóm hoặc sửa riêng): Độ sáng; Màu (bảng tám màu và "Chọn màu khác") cho đèn đổi màu;
/// Sắc trắng (Ấm, Trung tính, Lạnh) cho đèn trắng ấm, trắng lạnh.
struct LookControls: View {
    let kind: LightSceneEditing.GroupKind
    let look: LightLook
    /// Tên nhóm hay đèn, cho nhãn trợ năng.
    let subject: String
    let onChange: (LightLook) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            line(String(localized: "Độ sáng"), value: LightSceneEditing.percent(look.intensity ?? 1)) {
                Slider(value: binding(\.intensityValue), in: 0...1)
                    .tint(Palette.accent)
                    .accessibilityLabel(Text(verbatim: UIText.s("Độ sáng %@", "\(subject)")))
            }
            switch kind {
            case .color:
                line(String(localized: "Màu"), value: "") { colorRow }
            case .white:
                let balance = look.whiteBalance ?? 0.5
                line(String(localized: "Sắc trắng"), value: LightSceneEditing.whiteLabel(balance)) {
                    VStack(spacing: 2) {
                        Slider(value: binding(\.whiteValue), in: 0...1)
                            .tint(Color(red: 0.75, green: 0.85, blue: 1))
                            .accessibilityLabel(Text(verbatim: UIText.s("Sắc trắng %@", "\(subject)")))
                        HStack {
                            Text("Ấm")
                            Spacer()
                            Text("Trung tính")
                            Spacer()
                            Text("Lạnh")
                        }
                        .font(Typography.small).foregroundStyle(Palette.text3)
                    }
                }
            case .dimmer:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var colorRow: some View {
        let current = look.color
        return HStack(spacing: 6) {
            ForEach(Array(LightSceneEditing.palette.enumerated()), id: \.offset) { _, color in
                let selected = current.map { LightSceneEditing.isSame($0, color) } ?? false
                Button {
                    var next = look
                    next.tone = .color(color)
                    onChange(next)
                } label: {
                    Circle().fill(Color(red: color.red, green: color.green, blue: color.blue))
                        .frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(selected ? Palette.text : Palette.lineStrong, lineWidth: 1.5))
                }
                .buttonStyle(.hoverPlain)
                .accessibilityLabel(
                    Text(
                        verbatim: UIText.s(
                            "Màu %@, %@, %@", "\(Int(color.red * 255))", "\(Int(color.green * 255))",
                            "\(Int(color.blue * 255))"))
                )
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            ColorPicker(selection: colorBinding, supportsOpacity: false) { EmptyView() }
                .labelsHidden()
                .help(Text("Chọn màu khác"))
                .accessibilityLabel(Text("Chọn màu khác"))
        }
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: {
                let color = look.color ?? LightSceneEditing.palette[1]
                return Color(red: color.red, green: color.green, blue: color.blue)
            },
            set: { newValue in
                guard let rgb = NSColor(newValue).usingColorSpace(.sRGB) else { return }
                var next = look
                next.tone = .color(
                    LightColor(
                        red: Double(rgb.redComponent), green: Double(rgb.greenComponent),
                        blue: Double(rgb.blueComponent)))
                onChange(next)
            })
    }

    private func binding(_ path: WritableKeyPath<LightLook, Double>) -> Binding<Double> {
        Binding(
            get: { look[keyPath: path] },
            set: { value in
                var next = look
                next[keyPath: path] = value
                onChange(next)
            })
    }

    private func line<Content: View>(_ title: String, value: String, @ViewBuilder content: () -> Content)
        -> some View
    {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: title).font(Typography.caption).foregroundStyle(Palette.text2).frame(
                width: 64, alignment: .leading)
            content().frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: value).font(Typography.number).foregroundStyle(Palette.text2)
                .frame(width: 72, alignment: .trailing)
        }
    }
}

extension LightLook {
    /// Màu đang đặt (`nil` khi không phải màu).
    var color: LightColor? {
        if case .color(let color) = tone { return color }
        return nil
    }

    /// Sắc trắng đang đặt (`nil` khi không phải Sắc trắng).
    var whiteBalance: Double? {
        if case .white(let balance) = tone { return balance }
        return nil
    }

    /// Độ sáng cho thanh kéo (chưa đặt là 100%).
    var intensityValue: Double {
        get { intensity ?? 1 }
        set { intensity = min(max(newValue, 0), 1) }
    }

    /// Sắc trắng cho thanh kéo (chưa đặt là trung tính).
    var whiteValue: Double {
        get { whiteBalance ?? 0.5 }
        set { tone = .white(balance: min(max(newValue, 0), 1)) }
    }
}
