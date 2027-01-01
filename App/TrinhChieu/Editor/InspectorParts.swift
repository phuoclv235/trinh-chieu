import SwiftUI

// Thành phần chung của bảng thuộc tính (mẫu `design/editor-modes.html`, T1.32 mục 3.5 và 3.6): mục gập được, dòng công
// tắc, chấm "đang khác mẫu" treo trong lề. Chữ mọi dòng thẳng một cột và công tắc sát lề phải, dù dòng có chấm hay không.

enum InspectorMetrics {
    /// Lề ngang chung của mọi dải và cột trong cửa sổ Soạn thảo.
    static let margin: CGFloat = 16
    /// Lề riêng cho chấm khác mẫu, nằm giữa lề cột và chữ.
    static let dotGutter: CGFloat = 10
    /// Chiều cao mọi đầu cột, để đường kẻ đáy thẳng hàng qua các cột.
    static let columnHeader: CGFloat = 40
    /// Phần thụt của lựa chọn con dưới một công tắc.
    static let subIndent: CGFloat = 14
    /// Lề quanh thân bảng thuộc tính: bên trái chừa thêm lề chấm.
    static let bodyInsets = EdgeInsets(top: 14, leading: margin + dotGutter, bottom: 16, trailing: margin)
}

/// Hình công tắc 26 × 15 dùng ở mọi công tắc của Soạn thảo.
struct SwitchKnob: View {
    let isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Capsule()
            .fill(isOn ? Palette.accent : Palette.lineStrong)
            .frame(width: 26, height: 15)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(isOn ? Palette.onAccent : Palette.text2).frame(width: 11, height: 11).padding(2)
            }
            .opacity(isEnabled ? 1 : 0.4)
            .accessibilityHidden(true)
    }
}

/// Dòng công tắc duy nhất của Soạn thảo: cao 28, chữ giãn, công tắc sát lề phải, bấm cả dòng là đổi.
struct SwitchRow: View {
    let title: LocalizedStringKey
    /// Có khi trường đang khác mẫu: chấm cam đất treo trong lề, nhấn để về theo mẫu.
    var reset: (() -> Void)?
    @Binding var isOn: Bool
    /// Lựa chọn con: thụt vào, chữ phụ.
    var isSub = false
    @State private var isHovered = false

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(isSub ? Typography.control : Typography.body)
                    .foregroundStyle(isSub ? Palette.text2 : Palette.text)
                    .lineLimit(1)
                    .padding(.leading, isSub ? InspectorMetrics.subIndent : 0)
                Spacer(minLength: 0)
                SwitchKnob(isOn: isOn)
            }
            .frame(height: 28)
            // Nền rê lấn ra lề 6 điểm để chữ và công tắc vẫn thẳng cột với các dòng khác.
            .background {
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill(isHovered ? Palette.hoverLift : .clear)
                    .padding(.horizontal, -6)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
        .accessibilityRepresentation { Toggle(title, isOn: $isOn) }
        .hangingOverrideDot(reset)
    }
}

/// Chấm "đang khác mẫu" (`.override-dot`): nhấn để trường đó về theo mẫu.
struct OverrideDot: View {
    let reset: () -> Void

    var body: some View {
        Button(action: reset) {
            Circle()
                .fill(Palette.accent)
                .frame(width: 6, height: 6)
                .padding(3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help(Text("Differs from theme. Click to reset to theme"))
        .accessibilityLabel(Text("Reset to theme"))
    }
}

extension View {
    /// Treo chấm khác mẫu vào lề bên trái, không đẩy chữ.
    func hangingOverrideDot(_ reset: (() -> Void)?) -> some View {
        overlay(alignment: .leading) {
            if let reset {
                OverrideDot(reset: reset).offset(x: -InspectorMetrics.dotGutter - 1)
            }
        }
    }
}

/// Mục gập được của bảng thuộc tính; nhớ trạng thái gập theo `key`. Các mục cách nhau bằng khoảng trống.
struct InspectorSection<Content: View>: View {
    private let title: LocalizedStringKey
    private let note: String?
    private let isFirst: Bool
    private let content: Content
    @AppStorage private var isCollapsed: Bool
    @State private var isHovered = false

    init(
        _ title: LocalizedStringKey, key: String, note: String? = nil, isFirst: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.note = note
        self.isFirst = isFirst
        self.content = content()
        _isCollapsed = AppStorage(wrappedValue: false, "editor.section.\(key).collapsed")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                isCollapsed.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                        .frame(width: 10)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.4)
                        .textCase(.uppercase)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let note {
                        Text(verbatim: note).font(Typography.numberSmall)
                    }
                }
                .foregroundStyle(isHovered ? Palette.text : Palette.text3)
                .frame(height: 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)  // tự đổi màu khi rê
            .onHover { isHovered = $0 }
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(isCollapsed ? Text("Đang gập") : Text("Expanded"))
            if !isCollapsed { content }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, isFirst ? 0 : 10)
    }
}
