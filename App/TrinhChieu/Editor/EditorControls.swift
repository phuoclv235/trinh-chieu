import SwiftUI

// Nút và thanh kéo riêng của Soạn thảo (mẫu `design/editor-lean.html`, Phuoc duyệt 2026-12-31): không viền, không vạch;
// rê thì nền sáng một bậc. Nút đang bật và thanh kéo có màu cam (bản "Kết hợp", Phuoc chọn 2027-01-01).

/// Nút biểu tượng vuông có trạng thái bật (gập khung) hoặc mở menu (Mới, Ảnh, Video, menu đoạn); `showsTitle` thì thêm
/// tên cạnh biểu tượng.
struct EditorPlateStyle: ButtonStyle {
    var isOn = false
    var small = false
    /// Không nền khi đứng yên: nút phụ trong danh sách.
    var isQuiet = false
    var showsTitle = false

    func makeBody(configuration: Configuration) -> some View {
        EditorPlateBody(
            configuration: configuration, isOn: isOn, small: small, isQuiet: isQuiet, showsTitle: showsTitle)
    }
}

private struct EditorPlateBody: View {
    let configuration: ButtonStyleConfiguration
    let isOn: Bool
    let small: Bool
    let isQuiet: Bool
    let showsTitle: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        let side = small ? Metrics.controlHeightSmall : Metrics.controlHeight
        label
            .font(.system(size: small ? 11 : 13, weight: .medium))
            .foregroundStyle(ink)
            .frame(width: showsTitle ? nil : side, height: side)
            .background {
                RoundedRectangle(cornerRadius: Metrics.radiusControl).fill(background)
                if isOn, isEnabled {
                    RoundedRectangle(cornerRadius: Metrics.radiusControl).fill(Palette.accentSoft)
                }
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
    }

    @ViewBuilder private var label: some View {
        if showsTitle {
            configuration.label
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .padding(.horizontal, 10)
        } else {
            configuration.label.labelStyle(.iconOnly)
        }
    }

    private var ink: Color {
        guard isEnabled else { return Palette.textDisabled }
        if isOn { return Palette.accent }
        return isHovered || showsTitle ? Palette.text : Palette.text2
    }

    private var background: Color {
        guard isEnabled else { return isQuiet ? .clear : Palette.bgRaised.opacity(0.5) }
        if configuration.isPressed { return Palette.bgPressed }
        if isHovered { return Palette.bgHover }
        return isQuiet ? .clear : Palette.bgRaised
    }
}

/// Cỡ slide: nút −, thanh kéo cam, nút +, phím `⌘−` `⌘+` như màn Trực tiếp. Dùng ở đáy lưới trang (Lời) và đáy cột
/// Trang (Thiết kế).
struct SlideSizeControl: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// Một lần bấm nút hay phím.
    let step: Double
    /// Bề rộng thanh; `nil` là lấp chỗ còn lại của hàng.
    var sliderWidth: CGFloat?
    /// Bề rộng thanh lúc bắt đầu kéo. Thanh ở đáy cột Trang làm chính cột đó rộng ra: để thanh giãn theo thì núm chạy
    /// khỏi con trỏ và rung, nên giữ nguyên bề rộng tới khi thả.
    @State private var heldWidth: CGFloat?
    @State private var measured: CGFloat = 0

    var body: some View {
        HStack(spacing: 4) {
            button("minus", label: "Slide nhỏ hơn", hint: "⌘−", delta: -step)
                .keyboardShortcut("-", modifiers: .command)
                .disabled(value <= range.lowerBound)
            // Một nấc duy nhất thì không có gì để kéo (và `Slider` không nhận khoảng rỗng).
            if range.lowerBound < range.upperBound {
                Slider(value: $value, in: range) {
                    EmptyView()
                } onEditingChanged: { editing in
                    heldWidth = editing && sliderWidth == nil ? measured : nil
                }
                .labelsHidden()
                .controlSize(.small)
                .tint(Palette.accent)
                .frame(width: sliderWidth ?? heldWidth)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: {
                    measured = $0
                }
                .help(Text("Cỡ slide"))
                .accessibilityLabel(Text("Cỡ slide"))
            }
            button("plus", label: "Slide lớn hơn", hint: "⌘+", delta: step)
                .keyboardShortcut("=", modifiers: .command)
                .disabled(value >= range.upperBound)
                .background {
                    // ⌘+ trên bàn phím cần giữ Shift: nhận cả hai dạng.
                    Button("") { change(by: step) }
                        .keyboardShortcut("+", modifiers: .command)
                        .opacity(0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            if heldWidth != nil { Spacer(minLength: 0) }
        }
    }

    private func button(
        _ systemImage: String, label: LocalizedStringKey, hint: String, delta: Double
    ) -> some View {
        Button {
            change(by: delta)
        } label: {
            Image(systemName: systemImage)
        }
        .buttonStyle(EditorPlateStyle(small: true))
        .help(Text(label) + Text(verbatim: " (\(hint))"))
        .accessibilityLabel(Text(label))
    }

    private func change(by delta: Double) {
        value = min(max(value + delta, range.lowerBound), range.upperBound)
    }
}

/// Dùng `ViewModifier` thay vì `TextFieldStyle`: `_body` của giao thức đó không gắn luồng chính nên Swift 6 từ chối
/// chuyển nội dung sang View (CI-83).
private struct EditorFieldPlate: ViewModifier {
    @FocusState private var isFocused: Bool
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .focused($isFocused)
            .padding(.horizontal, 7)
            .frame(minHeight: Metrics.controlHeightSmall)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radiusControl)
                    .fill(isHovered && !isFocused ? Palette.bgHover : Palette.bgRaised)
            )
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: Metrics.radiusControl).strokeBorder(Palette.accentLine, lineWidth: 1)
                }
            }
            .onHover { isHovered = $0 }
    }
}

extension View {
    /// Ô nhập của bảng thuộc tính: nền xám không viền, có viền cam chỉ khi đang gõ.
    func editorField() -> some View {
        modifier(EditorFieldPlate())
    }
}
