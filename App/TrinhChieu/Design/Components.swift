import SwiftUI

/// Nút khối (`.btn`): không viền, không bóng, bo 3 px, nền `--bg-raised` xám sáng hơn khay (mẫu `design/khong-vien/`,
/// Phuoc duyệt 2026-12-30).
struct ControlButtonStyle: ButtonStyle {
    enum Kind {
        case standard
        /// Nút chính duy nhất của một màn (cam đất).
        case primary
        case danger
        /// Không viền, chữ phụ.
        case quiet
    }

    var kind: Kind = .standard
    var small = false
    /// Cao riêng cho nút to hai dòng (nút Bảng ở ô Zoom cao 46); `nil` là cao chuẩn theo `small`.
    var height: CGFloat?

    func makeBody(configuration: Configuration) -> some View {
        ControlButtonBody(configuration: configuration, kind: kind, small: small, height: height)
    }
}

private struct ControlButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: ControlButtonStyle.Kind
    let small: Bool
    let height: CGFloat?
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(small ? Typography.control : Typography.bodyStrong)
            .lineLimit(1)
            .padding(.horizontal, small ? 8 : 12)
            .frame(height: height ?? (small ? Metrics.controlHeightSmall : Metrics.controlHeight))
            .foregroundStyle(foreground)
            // Nút tô màu (cam, đỏ): ô phím bên trong lấy màu chữ của nút thay vì xám `text3`, không chìm vào nền.
            .environment(\.keyCapInk, hasFill && isEnabled ? foreground : nil)
            .background(RoundedRectangle(cornerRadius: Metrics.radiusControl).fill(background))
            .contentShape(RoundedRectangle(cornerRadius: Metrics.radiusControl))
            .brightness(hasFill && isEnabled ? (configuration.isPressed ? -0.04 : (isHovered ? 0.08 : 0)) : 0)
            .onHover { isHovered = $0 }
    }

    private var hasFill: Bool { kind == .primary || kind == .danger }

    private var foreground: Color {
        guard isEnabled else { return Palette.textDisabled }
        switch kind {
        case .standard: return Palette.text
        case .primary: return Palette.onAccent
        case .danger: return Palette.onDanger
        case .quiet: return isHovered ? Palette.text : Palette.text2
        }
    }

    private var background: Color {
        // Nút tắt vẫn giữ hình khối (nền mờ) vì không còn viền để nhận ra nút.
        guard isEnabled else { return kind == .quiet ? .clear : Palette.bgRaised.opacity(0.5) }
        switch kind {
        case .standard:
            return configuration.isPressed ? Palette.bgPressed : (isHovered ? Palette.bgHover : Palette.bgRaised)
        case .primary: return Palette.accent
        case .danger: return Palette.dangerFill
        case .quiet: return configuration.isPressed ? Palette.bgPressed : (isHovered ? Palette.bgHover : .clear)
        }
    }
}

/// Nút tự vẽ (thay `.plain`): rê chuột thì phủ lớp sáng `Palette.hoverLift` lên đúng khối nút, bấm thì mờ như `.plain`
/// (Phuoc 2026-12-31: "Tất cả các nút bấm phải có chuyển màu hover"). Nút nào đã tự đổi màu khi rê thì giữ `.plain`;
/// `scripts/kiem-nut-re.py` chặn `.plain` mới không có xử lý rê.
struct HoverPlainButtonStyle: ButtonStyle {
    var radius: CGFloat = Metrics.radiusControl

    func makeBody(configuration: Configuration) -> some View {
        HoverPlainBody(configuration: configuration, radius: radius)
    }
}

private struct HoverPlainBody: View {
    let configuration: ButtonStyleConfiguration
    let radius: CGFloat
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .overlay {
                if isEnabled && isHovered {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Palette.hoverLift)
                        .allowsHitTesting(false)
                }
            }
            .opacity(configuration.isPressed ? 0.8 : 1)
            .onHover { isHovered = $0 }
    }
}

extension ButtonStyle where Self == HoverPlainButtonStyle {
    /// Như `.plain` nhưng đổi màu khi rê.
    static var hoverPlain: HoverPlainButtonStyle { HoverPlainButtonStyle() }
}

/// Màu rê cho `Menu` hiện như nút (Phuoc 2026-12-31 "Tất cả các nút bấm phải có chuyển màu hover"). Trên macOS `Menu`
/// không chạy thân `ButtonStyle` tự viết khi rê, nên phủ `Palette.hoverLift` từ bên ngoài. Đặt ngay sau `.fixedSize()`
/// của menu để lớp phủ ôm đúng khối nút; `scripts/kiem-nut-re.py` chặn `.menuStyle` thiếu dòng này.
struct MenuHoverModifier: ViewModifier {
    var radius: CGFloat
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isEnabled && isHovered {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Palette.hoverLift)
                        .allowsHitTesting(false)
                }
            }
            .onHover { isHovered = $0 }
    }
}

extension View {
    /// Xem `MenuHoverModifier`.
    func menuHover(radius: CGFloat = Metrics.radiusControl) -> some View {
        modifier(MenuHoverModifier(radius: radius))
    }
}

/// Nút biểu tượng vuông 30 px (`.ibtn`): nền xám không viền, bật thì nền cam nhạt. Luôn có chú giải kèm phím tắt
/// và nhãn trợ năng.
struct IconButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    var shortcutHint: String?
    var isOn = false
    var small = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: small ? 11 : 13, weight: .medium))
                .frame(
                    width: small ? Metrics.controlHeightSmall : Metrics.controlHeight,
                    height: small ? Metrics.controlHeightSmall : Metrics.controlHeight
                )
                .foregroundStyle(isOn ? Palette.accent : (isHovered ? Palette.text : Palette.text2))
                .background(
                    RoundedRectangle(cornerRadius: Metrics.radiusControl)
                        .fill(isOn ? Palette.accentSoft : (isHovered ? Palette.bgHover : Palette.bgRaised))
                )
                .overlay {
                    if isOn && isHovered {
                        RoundedRectangle(cornerRadius: Metrics.radiusControl).fill(Palette.hoverLift)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
        .help(helpText)
        .accessibilityLabel(Text(label))
    }

    private var helpText: Text {
        guard let shortcutHint else { return Text(label) }
        return Text(label) + Text(verbatim: " (\(shortcutHint))")
    }
}

extension EnvironmentValues {
    /// Màu chữ của nút tô màu chứa `KeyCap` (`ControlButtonStyle` .primary/.danger); `nil` ở nền thường.
    @Entry var keyCapInk: Color?
}

/// Phím tắt hiển thị (`.kbd`): chữ số đều cột, nền rất nhạt, không viền.
/// Trong nút tô màu thì theo màu chữ của nút, độ đậm 82% (`.btn--primary .kbd` của `design/ui.css`):
/// xám `text3` trên nền cam chỉ đạt ~1,2:1 nên chữ "Space" của nút Kế tiếp bị chìm (Phuoc 30/12).
struct KeyCap: View {
    let keys: String
    var bare = false
    @Environment(\.keyCapInk) private var ink

    var body: some View {
        Text(verbatim: keys)
            .font(Typography.numberSmall)
            .foregroundStyle(ink.map { $0.opacity(0.82) } ?? Palette.text3)
            .padding(.horizontal, bare ? 0 : 5)
            .frame(minWidth: bare ? 0 : 18, minHeight: 18)
            .background {
                if !bare {
                    RoundedRectangle(cornerRadius: Metrics.radiusControl)
                        .fill(ink.map { $0.opacity(0.16) } ?? Color.white.opacity(0.07))
                }
            }
            .accessibilityHidden(true)
    }
}

/// Tiêu đề khối trong cột: tên bên trái (15, đậm vừa), ghi chú phụ bên phải.
struct SectionHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    /// Biểu tượng SF Symbols trước tiêu đề (khuôn trang Cài đặt, mẫu `design/settings-pages.html`).
    var systemImage: String?
    /// Một câu nói khối này để làm gì, dưới tiêu đề.
    var detail: LocalizedStringKey?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .frame(width: 16)
                        .accessibilityHidden(true)
                }
                Text(title).font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                trailing.font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1)
            }
            if let detail {
                Text(detail)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // Trang Cài đặt tách khối tại mỗi tiêu đề để xếp hai cột; ngoài Cài đặt giá trị này không có tác dụng.
        .containerValue(\.settingsSectionStart, true)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: LocalizedStringKey, systemImage: String? = nil, detail: LocalizedStringKey? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.detail = detail
        trailing = EmptyView()
    }
}

/// Trạng thái rỗng có hướng đi tiếp.
struct EmptyStateView<Actions: View>: View {
    let systemImage: String
    let title: LocalizedStringKey
    /// Bỏ trống (`nil`) khi nút hay tiêu đề đã đủ nghĩa (quy tắc bớt chữ, `docs/ui-rules.md` mục Chữ).
    var message: LocalizedStringKey?
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Palette.text3)
                .accessibilityHidden(true)
            Text(title).font(Typography.blockTitle).foregroundStyle(Palette.text)
            if let message {
                Text(message)
                    .font(Typography.control)
                    .foregroundStyle(Palette.text3)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
            actions.padding(.top, 4)
        }
        .padding(24)
    }
}

extension EmptyStateView where Actions == EmptyView {
    init(systemImage: String, title: LocalizedStringKey, message: LocalizedStringKey? = nil) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        actions = EmptyView()
    }
}

/// Đường chia vùng 1 px `--line`.
struct Hairline: View {
    var vertical = false

    var body: some View {
        Rectangle()
            .fill(Palette.line)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// Tên vùng toạ độ của rãnh `SegmentedChoice` (hằng toàn tệp vì kiểu chung không có thuộc tính tĩnh lưu trữ).
private let segmentedChoiceSpace = "segmented-choice"

/// Cách `SegmentedChoice` báo mục đang chọn. Phuoc 2027-01-01: "Vì indicator các nút bấm có màu cam nên dễ nhìn hơn".
enum ChoiceIndicator {
    /// Rãnh chìm, phiến xám.
    case plate
    /// Nhóm nền xám nút, mục đang chọn sáng hơn và có vạch cam 2 px ở đáy (bảng thuộc tính Soạn thảo).
    case underline
    /// Nhóm nền xám nút, mục đang chọn nền cam nhạt chữ cam (Lời / Thiết kế trên thanh công cụ).
    case tinted
}

extension EnvironmentValues {
    /// Kiểu báo mục đang chọn của mọi `SegmentedChoice` trong khung.
    @Entry var choiceIndicator: ChoiceIndicator = .plate
}

/// Điều khiển phân đoạn (`.seg`): rãnh chìm `--bg-stage`, mục đang chọn là phiến xám `--bg-pressed` trượt "kéo giãn"
/// sang mục mới như Slate (cạnh đi trước 230 ms, cạnh theo sau 430 ms; mẫu `design/khong-vien/`, Phuoc duyệt
/// 2026-12-30). Kiểu có màu cam chọn bằng `choiceIndicator` của môi trường. Mọi mục cùng độ đậm chữ để bề ngang không nhảy khi chọn.
struct SegmentedChoice<Value: Hashable>: View {
    struct Option {
        let value: Value
        let title: String
        /// Có thì mục hiện biểu tượng này, `title` thành chú giải và nhãn trợ năng.
        var systemImage: String?
    }

    let options: [Option]
    @Binding var selection: Value
    var accessibilityTitle: Text
    /// Màu rãnh: thanh công cụ đứng trên mặt bàn đen dùng màu khay cho rãnh thấy được.
    var track: Color = Palette.bgStage
    /// Cao 24 như nút nhỏ (`ControlButtonStyle(small:)`), để đứng chung hàng với nút nhỏ không lệch.
    var small = false
    /// Giãn đủ bề ngang hàng, các mục chia đều (ô Zoom 20/12).
    var fills = false
    /// Mục không chọn được (mờ 40%, như `.seg button:disabled`), kèm câu giải thích khi rê chuột.
    var disabled: Set<Value> = []
    var disabledHelp: String?
    /// Chấm màu 6 điểm sau tên mục (thanh đáy khung giữa: màu nguồn của khung trang cạnh "Trang chiếu").
    var marks: [Value: Color] = [:]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.choiceIndicator) private var style
    /// Khung từng mục trong rãnh (toạ độ `space`).
    @State private var frames: [Int: CGRect] = [:]
    /// Hai cạnh của phiến, tính từ mép trái rãnh; hoạt cảnh riêng từng cạnh để phiến kéo giãn.
    @State private var leading: CGFloat = 0
    @State private var trailing: CGFloat = 0
    @State private var placedIndex: Int?

    /// Phiến xám nằm lọt trong rãnh; hai kiểu cam lấp kín chiều cao nhóm.
    private var inset: CGFloat { style == .plate ? 2 : 0 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                let selected = option.value == selection
                let isDisabled = disabled.contains(option.value)
                Button {
                    selection = option.value
                } label: {
                    HStack(spacing: 5) {
                        Group {
                            if let systemImage = option.systemImage {
                                Image(systemName: systemImage)
                                    .font(.system(size: 12, weight: .medium))
                                    .accessibilityLabel(Text(verbatim: option.title))
                            } else {
                                Text(verbatim: option.title)
                                    .font(Typography.controlStrong)
                                    .lineLimit(1)
                            }
                        }
                        .foregroundStyle(
                            selected ? (style == .tinted ? Palette.accent : Palette.text) : Palette.text2)
                        if let mark = marks[option.value] {
                            Circle().fill(mark).frame(width: 6, height: 6)
                        }
                    }
                    .padding(.horizontal, fills ? 4 : (small ? 9 : 11))
                    .frame(maxWidth: fills ? .infinity : nil, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .overlay(alignment: .leading) {
                    if style != .plate, index > 0 {
                        Rectangle().fill(Palette.bgPanel).frame(width: 1).allowsHitTesting(false)
                    }
                }
                .disabled(isDisabled)
                .opacity(isDisabled ? 0.4 : 1)
                .help(isDisabled ? (disabledHelp ?? "") : (option.systemImage == nil ? "" : option.title))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named(segmentedChoiceSpace))
                } action: { frame in
                    frames[index] = frame
                    if index == selectedIndex { place(animated: false) }
                }
            }
        }
        .padding(inset)
        .background(alignment: .leading) { indicator }
        .coordinateSpace(.named(segmentedChoiceSpace))
        .frame(height: small ? Metrics.controlHeightSmall : Metrics.controlHeight)
        .background(style == .plate ? track : Palette.bgRaised)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusControl + 1))
        .fixedSize(horizontal: !fills, vertical: true)
        .onChange(of: selection) { place(animated: !reduceMotion) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityTitle)
    }

    private var selectedIndex: Int? {
        options.firstIndex { $0.value == selection }
    }

    /// Phiến chọn: lề trái là cạnh trái, lề phải là phần còn lại sau cạnh phải; hai lề đổi trong hai hoạt cảnh khác
    /// thời lượng nên phiến giãn ra ở hướng đi rồi co lại ở đuôi.
    private var indicator: some View {
        GeometryReader { proxy in
            RoundedRectangle(cornerRadius: style == .plate ? Metrics.radiusControl - 1 : 0)
                .fill(style == .tinted ? Palette.accentSoft : Palette.bgPressed)
                .overlay(alignment: .bottom) {
                    if style == .underline {
                        Rectangle().fill(Palette.accent).frame(height: 2)
                    }
                }
                .padding(.leading, leading)
                .padding(.trailing, max(0, proxy.size.width - trailing))
                .padding(.vertical, inset)
                .opacity(placedIndex == nil ? 0 : 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func place(animated: Bool) {
        guard let index = selectedIndex, let frame = frames[index] else {
            placedIndex = nil
            return
        }
        guard animated, placedIndex != nil, placedIndex != index else {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                leading = frame.minX
                trailing = frame.maxX
                placedIndex = index
            }
            return
        }
        let forward = frame.minX > leading
        placedIndex = index
        withAnimation(Motion.indicatorLead) {
            if forward { trailing = frame.maxX } else { leading = frame.minX }
        }
        withAnimation(Motion.indicatorTrail) {
            if forward { leading = frame.minX } else { trailing = frame.maxX }
        }
    }
}

/// Nhãn trạng thái nhỏ (`.pill`): cao 20, bo 4, chữ 11 đậm vừa.
struct Pill: View {
    let text: String
    let foreground: Color
    let background: Color

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 4).fill(background))
    }
}

extension EnvironmentValues {
    /// Khung đang nhận phím (khi Trang chiếu và Media cùng hiện): `PaneKeyDot` trong tên khung đọc giá trị này.
    @Entry var paneHasKeys = false
}

/// Chấm cam 6 điểm cạnh tên khung đang nhận phím, thay vạch cam ngang trên đầu khung (Phuoc 2026-12-30: vạch
/// "nhìn nó bị lạc lõng", mẫu `design/khong-vien/`). `active` để trống thì theo `paneHasKeys`.
struct PaneKeyDot: View {
    var active: Bool?
    @Environment(\.paneHasKeys) private var paneHasKeys

    var body: some View {
        Circle()
            .fill(Palette.accent)
            .frame(width: 6, height: 6)
            .opacity((active ?? paneHasKeys) ? 1 : 0)
            .animation(.easeOut(duration: 0.12), value: active ?? paneHasKeys)
            .help(Text("Khung này đang nhận phím"))
            .accessibilityHidden(true)
    }
}

// MARK: - Vạch tab trượt

/// Khung từng tab gửi lên hàng tab (`tabIndicatorAnchor`), để `slidingTabIndicator` vẽ một vạch duy nhất trượt giữa
/// các tab thay cho vạch riêng của từng tab.
struct TabAnchorKey: PreferenceKey {
    static var defaultValue: [AnyHashable: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [AnyHashable: Anchor<CGRect>], nextValue: () -> [AnyHashable: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Đánh dấu một tab cho vạch trượt của hàng tab chứa nó.
    func tabIndicatorAnchor<ID: Hashable>(_ id: ID) -> some View {
        let key = AnyHashable(id)
        return anchorPreference(key: TabAnchorKey.self, value: .bounds) { [key: $0] }
    }

    /// Vạch gạch chân dày `thickness` ở đáy tab đang chọn, trượt "kéo giãn" sang tab mới như Slate (cạnh đi trước
    /// 230 ms, cạnh theo sau 430 ms; mẫu `design/khong-vien/`, Phuoc duyệt 2026-12-30). `inset` thụt hai đầu vạch.
    func slidingTabIndicator<ID: Hashable>(
        selected: ID?, color: Color, thickness: CGFloat = 2.5, inset: CGFloat = 0
    ) -> some View {
        let key = selected.map { AnyHashable($0) }
        return overlayPreferenceValue(TabAnchorKey.self) { anchors in
            GeometryReader { proxy in
                SlidingTabBar(
                    selection: key,
                    target: key.flatMap { anchors[$0] }.map { proxy[$0].insetBy(dx: inset, dy: 0) },
                    width: proxy.size.width, color: color, thickness: thickness)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

private struct SlidingTabBar: View {
    let selection: AnyHashable?
    let target: CGRect?
    let width: CGFloat
    let color: Color
    let thickness: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var leading: CGFloat = 0
    @State private var trailing: CGFloat = 0
    @State private var bottom: CGFloat = 0
    @State private var placed: AnyHashable?

    var body: some View {
        RoundedRectangle(cornerRadius: thickness / 2)
            .fill(color)
            .frame(height: thickness)
            .padding(.leading, leading)
            .padding(.trailing, max(0, width - trailing))
            .offset(y: bottom - thickness)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .opacity(placed == nil || target == nil ? 0 : 1)
            .onAppear { place() }
            .onChange(of: target) { place() }
    }

    private func place() {
        guard let target, let selection else {
            placed = nil
            return
        }
        let moving = placed != nil && placed != selection && !reduceMotion
        guard moving else {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                leading = target.minX
                trailing = target.maxX
                bottom = target.maxY
                placed = selection
            }
            return
        }
        let forward = target.minX > leading
        placed = selection
        bottom = target.maxY
        withAnimation(Motion.indicatorLead) {
            if forward { trailing = target.maxX } else { leading = target.minX }
        }
        withAnimation(Motion.indicatorTrail) {
            if forward { leading = target.minX } else { trailing = target.maxX }
        }
    }
}

// MARK: - Thanh cuộn mảnh

extension View {
    /// Thanh cuộn mảnh chỉ hiện khi cuộn hay rê (mẫu `design/khong-vien/`, Phuoc duyệt 2026-12-30 "thanh cuộn cho nó
    /// mảnh thôi"): đổi `NSScrollView` chứa nội dung sang kiểu nổi (overlay), không chiếm chỗ nên lưới co giãn không
    /// đổi số cột khi thanh cuộn ẩn hiện. Đặt trên nội dung bên trong `ScrollView`, giữ `.scrollIndicators(.visible)`:
    /// nếu macOS trả về kiểu cũ thì vẫn là thanh luôn giữ chỗ như trước (tránh vòng lặp bố cục 2026-12-10).
    func thinScrollers() -> some View {
        background(OverlayScrollerStyle().frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

private struct OverlayScrollerStyle: NSViewRepresentable {
    func makeNSView(context: Context) -> OverlayScrollerProbe { OverlayScrollerProbe() }
    func updateNSView(_ view: OverlayScrollerProbe, context: Context) { view.apply() }
}

/// Dò `NSScrollView` bao ngoài rồi đặt kiểu thanh cuộn nổi; đặt lại khi người dùng đổi cài đặt thanh cuộn của macOS.
final class OverlayScrollerProbe: NSView {
    private var isObserving = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Đăng ký kiểu selector: NotificationCenter tự gỡ khi view mất, không phải giữ token hay dọn trong `deinit`
        // (deinit không cách ly, Swift 6.2+ không cho đụng thuộc tính non-Sendable trong đó).
        if window != nil, !isObserving {
            isObserving = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(scrollerStyleChanged),
                name: NSScroller.preferredScrollerStyleDidChangeNotification,
                object: nil)
        }
        apply()
    }

    @objc private func scrollerStyleChanged() {
        // SwiftUI đặt lại kiểu theo cài đặt mới trước; đặt kiểu nổi sau nó một nhịp.
        Task { @MainActor [weak self] in self?.apply() }
    }

    func apply() {
        guard let scroll = enclosingScrollView, scroll.scrollerStyle != .overlay else { return }
        scroll.scrollerStyle = .overlay
    }
}

extension Text {
    /// Tên khối, tên khay: in hoa đậm 11, giãn chữ nhẹ, `--text-2` (docs/ui-rules.md mục Chữ, Phuoc chấp nhận
    /// 2026-12-30 "Cho in hoa hoặc đổi màu để biết là title").
    func blockTitleStyle() -> some View {
        font(.system(size: 11, weight: .bold)).tracking(0.6).textCase(.uppercase).foregroundStyle(Palette.text2)
    }
}

// MARK: - Bánh xe dọc cuộn hàng ngang

extension View {
    /// Hàng cuộn ngang (chip thứ tự hát, chip lọc Thư viện) cuộn được bằng bánh xe chuột thường: lăn dọc trên hàng thì
    /// hàng chạy ngang (Phuoc 2026-12-30 "Chuột không có khả năng vuốt ngang"). Đặt trên nội dung bên trong
    /// `ScrollView(.horizontal)`. Hàng vừa đủ chỗ thì để sự kiện đi tiếp như thường.
    func wheelScrollsHorizontally() -> some View {
        background(HorizontalWheelBridge().frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

private struct HorizontalWheelBridge: NSViewRepresentable {
    func makeNSView(context: Context) -> HorizontalWheelProbe { HorizontalWheelProbe() }
    func updateNSView(_ view: HorizontalWheelProbe, context: Context) {}
}

final class HorizontalWheelProbe: NSView {
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            // NSEvent không Sendable (Swift 6.2+ báo lỗi khi đưa vào `assumeIsolated`): lấy số ra trước, trong đó chỉ
            // trả Bool "đã cuộn" (CI-77).
            let wheel = Wheel(
                deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY,
                precise: event.hasPreciseScrollingDeltas, location: event.locationInWindow,
                windowNumber: event.windowNumber)
            let handled = MainActor.assumeIsolated { self?.handle(wheel) ?? false }
            return handled ? nil : event
        }
    }

    private struct Wheel: Sendable {
        var deltaX: CGFloat
        var deltaY: CGFloat
        var precise: Bool
        var location: CGPoint
        var windowNumber: Int
    }

    /// `true` khi đã cuộn ngang hàng (nuốt sự kiện), `false` để sự kiện đi tiếp như thường.
    private func handle(_ wheel: Wheel) -> Bool {
        guard let scroll = enclosingScrollView, let window, wheel.windowNumber == window.windowNumber,
            abs(wheel.deltaY) > abs(wheel.deltaX),
            let document = scroll.documentView
        else { return false }
        let point = scroll.convert(wheel.location, from: nil)
        guard scroll.bounds.contains(point) else { return false }
        let clip = scroll.contentView
        let maxX = document.frame.width - clip.bounds.width
        guard maxX > 0.5 else { return false }
        let step = wheel.precise ? wheel.deltaY : wheel.deltaY * 12
        var origin = clip.bounds.origin
        origin.x = min(max(0, origin.x - step), maxX)
        clip.scroll(to: origin)
        scroll.reflectScrolledClipView(clip)
        return true
    }

    override func removeFromSuperview() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        super.removeFromSuperview()
    }
}
