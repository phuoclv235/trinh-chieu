import AppKit
import CoreModel
import RenderEngine
import SwiftUI

/// Gắn lớp xem trước của lõi dựng hình (`RenderEngine.previewLayer`) vào cây lớp của giao diện.
///
/// Lớp này kiêm "lớp giữ nhịp" cho màn điều khiển (`docs/kien-truc.md` mục 4.1): vẽ đều 15 khung/giây để bộ ghép hình
/// không làm lỡ nhịp đầu ra trên màn khác. Một lớp chỉ nằm ở một chỗ; gắn vào chỗ mới thì tự rời chỗ cũ.
struct OutputPreview: NSViewRepresentable {
    let layer: CALayer

    func makeNSView(context: Context) -> PreviewHostView {
        let view = PreviewHostView()
        view.host(layer)
        return view
    }

    func updateNSView(_ view: PreviewHostView, context: Context) {
        view.host(layer)
    }

    static func dismantleNSView(_ view: PreviewHostView, coordinator: ()) {
        view.releaseHostedLayer()
    }
}

final class PreviewHostView: NSView {
    private var hosted: CALayer?
    /// Lớp chỗ này muốn giữ, còn nhớ sau khi trả lớp lúc đóng cửa sổ để nhận lại khi cửa sổ mở lại.
    private weak var wanted: CALayer?

    /// Các chỗ đang muốn giữ từng lớp xem trước, theo thứ tự gắn: chỗ gắn sau cùng giữ lớp. Khi chỗ đó bị huỷ, lớp
    /// về lại chỗ còn sống gắn ngay trước nó. Cần vì SwiftUI có thể gọi `updateNSView` của chỗ cũ (đang rời màn hình)
    /// sau khi chỗ mới đã nhận lớp: nếu chỗ cũ giật lại lớp rồi bị huỷ, lớp rơi khỏi cây và ô xem trước đen
    /// (T1.12: qua Soạn thảo rồi về Trực tiếp, ô Đầu ra chính đen dù đầu ra vẫn chiếu).
    private static var claims: [ObjectIdentifier: [WeakHost]] = [:]

    private struct WeakHost {
        weak var view: PreviewHostView?
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    func host(_ preview: CALayer) {
        if let previous = hosted, previous !== preview {
            releaseHostedLayer()
        }
        hosted = preview
        wanted = preview
        let key = ObjectIdentifier(preview)
        var hosts = Self.claims[key, default: []].filter { $0.view != nil }
        if !hosts.contains(where: { $0.view === self }) {
            hosts.append(WeakHost(view: self))
        }
        Self.claims[key] = hosts
        // Chỉ chỗ gắn sau cùng giữ lớp; lần gọi lại từ chỗ cũ không giật lớp về.
        guard hosts.last?.view === self, preview.superlayer !== layer else { return }
        layer?.addSublayer(preview)
        needsLayout = true
    }

    /// Rời lớp. Nếu lớp đang nằm ở đây thì trả về chỗ còn sống gắn gần nhất.
    func releaseHostedLayer() {
        guard let hosted else { return }
        self.hosted = nil
        let key = ObjectIdentifier(hosted)
        let hosts = Self.claims[key, default: []].filter { $0.view != nil && $0.view !== self }
        Self.claims[key] = hosts.isEmpty ? nil : hosts
        guard hosted.superlayer === layer else { return }
        hosted.removeFromSuperlayer()
        if let next = hosts.last?.view, let nextLayer = next.layer {
            nextLayer.addSublayer(hosted)
            next.needsLayout = true
        }
    }

    // Cửa sổ đóng mà SwiftUI chưa huỷ view (cửa sổ Cài đặt chỉ ẩn đi khi đóng): chỗ này vẫn là chỗ gắn sau cùng nên giữ
    // lớp trong cửa sổ khuất, ô cùng vai ở màn Trực tiếp đen, lúc lên lúc không (0.9.15, thẻ Cài đặt › Màn hình nhắc).
    // Đóng hay rời cửa sổ thì trả lớp; mở lại thì SwiftUI gọi `updateNSView`, `host` nhận lại lớp.
    private var windowObservers: [NSObjectProtocol] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for observer in windowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        windowObservers = []
        guard let window else {
            releaseHostedLayer()
            return
        }
        reclaimIfReleased()
        windowObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.releaseHostedLayer() }
            })
        windowObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reclaimIfReleased() }
            })
    }

    /// Cửa sổ mở lại sau khi đã trả lớp: nhận lại lớp (chỗ đang giữ lớp thì không làm gì).
    private func reclaimIfReleased() {
        guard hosted == nil, let wanted else { return }
        host(wanted)
    }

    /// Chỉ để xem: bấm, bấm đúp đi qua tới giao diện bên trên (bấm đúp khung LED để phóng to, T1.20).
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        // G44: khung chỉ xin lớp (lớp đang nằm ở khung khác) không đổi cỡ lớp của khung kia.
        guard let hosted, hosted.superlayer === layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hosted.frame = bounds
        CATransaction.commit()
    }
}

/// Một khối xem trước ở dải màn hình (T1.20): đèn, tên vai, màn đang gán, hình 16:9 lớn nhất vừa chỗ.
struct OutputPreviewCard: View {
    let role: OutputRole
    var inset: CGFloat = 16
    var showsHeader = true
    /// Chỗ đặt hình khi khung rộng hơn hình 16:9: phóng khung LED thì đặt giữa, không dồn trái.
    var frameAlignment: Alignment = .topLeading
    /// Thanh tua nổi trên đáy khung (khung Đầu ra chính ở dải màn hình, Phuoc 2026-12-29).
    var showsTransport = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(BlindZoneGuide.storageKey) private var showsBlindZoneGuide = true
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsHeader {
                header
                if role == .program && environment.livePlacementEditor.isEditing {
                    LivePlacementToolbar()
                }
            }
            if let engine = environment.engine {
                OutputPreview(layer: engine.previewLayer(for: role))
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        if role == .program {
                            BlindZoneGuide()
                        }
                    }
                    .overlay {
                        // Chế độ Chỉnh vị trí (TB.8): hộp kéo thả chỉ vẽ trên màn điều khiển, không ra LED.
                        if role == .program && showsHeader && environment.livePlacementEditor.isEditing {
                            LivePlacementOverlay()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
                    .overlay(
                        RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(
                            testPattern != nil ? Palette.danger : frameTint,
                            style: StrokeStyle(lineWidth: testPattern != nil ? 2 : 1, dash: isHeld ? [5, 4] : []))
                    )
                    .overlay(alignment: .topLeading) {
                        if let testPattern {
                            TestPatternTag(pattern: testPattern) {
                                environment.requestTestPattern(nil, for: role)
                            }
                            .padding(8)
                        } else if isHeld {
                            // Nút LIVE tắt (T1.25): hình vẫn chạy ở đây nhưng không ra màn LED.
                            Text("Chưa gắn màn LED · chỉ là xem trước")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.74)))
                                .padding(8)
                                .allowsHitTesting(false)
                        }
                    }
                    .contextMenu {
                        if role == .program {
                            Toggle(isOn: $showsBlindZoneGuide) {
                                Text("Hiện vạch phần khuất")
                            }
                        }
                    }
                    .overlay(alignment: .bottom) {
                        // Chỉ vẽ trên màn điều khiển; ẩn khi đang Chỉnh vị trí để không vướng hộp kéo.
                        if transportVisible {
                            LEDTransportOverlay(isHovered: isHovered)
                        }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if let badge {
                            Pill(text: badge.text, foreground: badge.tint, background: badge.soft)
                                .padding(6)
                                .padding(.bottom, transportShown ? ClipTransportStrip.height + 6 : 0)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: transportShown)
                        }
                    }
                    .onHover { isHovered = $0 }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlignment)
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: role.localizedName))
                    .accessibilityValue(
                        Text(
                            verbatim: isHeld
                                ? String(localized: "Chưa gắn màn LED, chỉ là xem trước") : (badge?.text ?? "")))
            }
        }
        .padding(inset)
    }

    /// Thanh tua đang thật sự hiện (rê chuột lên khung hay đang gộp phím tua): lúc ẩn huy hiệu nằm sát đáy.
    private var transportShown: Bool {
        transportVisible && LEDTransportOverlay.isShown(hovered: isHovered, environment: environment)
    }

    private var transportVisible: Bool {
        showsTransport && role == .program && !environment.livePlacementEditor.isEditing
            && environment.activeTransport != nil
    }

    /// Đầu khung. Khung LED hẹp (cửa sổ dưới 1700: khung ~400 điểm) không đủ chỗ cho hai ô "Mẫu chữ: …",
    /// "Hiệu ứng: …" đầy đủ nên đầu khung tràn hai bên, đè sang ô Lớp và mất nút ⚙ (Phuoc 2026-12-28 "Giao diện bị
    /// cắt, bể, chồng lấn"). Thiếu chỗ thì hai ô về nhãn gọn trước, rồi chữ màn hình đang gắn rút gọn, rồi chỉ còn
    /// biểu tượng.
    ///
    /// Nút Chỉnh vị trí và ⚙ nằm ngoài phần co giãn, luôn giữ chỗ ở mép phải: ô Menu của macOS báo bề rộng lý tưởng
    /// thiếu phần mũi tên nên `ViewThatFits` từng chọn hàng "vừa" mà vẽ ra rộng hơn, đẩy ⚙ ra khỏi khay ở cả bốn cỡ
    /// cửa sổ (chụp app thật 2026-12-30). Phần co giãn lỡ rộng hơn chỗ còn lại thì bị cắt ở mép phải của chính nó.
    private var header: some View {
        HStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                headerRow(menus: .full, status: .full)
                headerRow(menus: .compact, status: .full)
                headerRow(menus: .compact, status: .short)
                headerRow(menus: .compact, status: .icon)
                headerRow(menus: .icon, status: .icon)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            if role == .program {
                LivePlacementButton()
                // Bảng "Màn LED" (Phuoc 2026-12-20 "Thêm nút setting màn LED").
                LEDOutputSettingsButton()
            }
        }
        .frame(height: 24)
    }

    /// Dòng trạng thái màn ở đầu khung: đủ chữ, chữ gọn, rồi chỉ biểu tượng. Không cắt "…" giữa chữ nữa (Phuoc
    /// 2026-12-30 "Tối ưu phần hiển thị text trên màn preview", ảnh "Màn đ…ị rút ra"); câu đủ luôn ở tooltip.
    private enum StatusFit { case full, short, icon }

    private func headerRow(menus: LiveHeaderMenuFit, status: StatusFit) -> some View {
        HStack(spacing: menus == .full ? 8 : 6) {
            Lamp(style: isReceiving ? .breathing(Palette.accent) : .idle)
            Text(verbatim: role.localizedName)
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 8)
            if role == .program {
                LiveTextStyleMenu(fit: menus)
                LiveTextMotionMenu(fit: menus)
            }
            screenStatus(status)
                .help(Text(verbatim: screenDescription))
        }
    }

    @ViewBuilder
    private func screenStatus(_ fit: StatusFit) -> some View {
        let tint = screenProblem ? Palette.warn : Palette.text3
        switch fit {
        case .full, .short:
            HStack(spacing: 4) {
                if screenProblem {
                    Image(systemName: screenSymbol).font(.system(size: 11, weight: .medium))
                }
                Text(verbatim: fit == .full ? screenDescription : screenShort)
                    .font(Typography.caption)
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .fixedSize()
        case .icon:
            Image(systemName: screenSymbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 18, height: 18)
                .accessibilityLabel(Text(verbatim: screenDescription))
        }
    }

    private struct Badge {
        let text: String
        let tint: Color
        let soft: Color
    }

    /// Nhãn trên bản xem trước đầu ra chính: tập dượt (đầu ra không đổi) hoặc đóng băng.
    private var badge: Badge? {
        guard role == .program, let state = environment.show?.state else { return nil }
        if state.isRehearsal {
            return Badge(
                text: String(localized: "Rehearsing, output unchanged"), tint: Palette.warn, soft: Palette.warnSoft)
        }
        if state.isFrozen {
            return Badge(text: String(localized: "Frozen"), tint: Palette.freeze, soft: Palette.freezeSoft)
        }
        return nil
    }

    private var frameTint: Color {
        guard let state = environment.show?.state, role == .program else { return Palette.lineStrong }
        if state.isRehearsal { return Palette.warn }
        if state.isFrozen { return Palette.freeze }
        return Palette.lineStrong
    }

    /// Ảnh thử đang thay hình của đầu ra này (N6 PR 2).
    private var testPattern: TestPattern? {
        environment.outputs.testPatterns[role]
    }

    private var isReceiving: Bool {
        environment.outputs.attached[role] != nil
    }

    /// Đầu ra chính đang gỡ khỏi màn LED bằng nút LIVE.
    private var isHeld: Bool {
        role == .program && environment.outputs.isMainHeld
    }

    private var screenDescription: String {
        if isHeld {
            guard let display = environment.outputs.heldDisplay else {
                return String(localized: "Live tắt · chưa gắn màn LED")
            }
            return UIText.s("%@ đang cắm · chưa gắn", "\(display.name)")
        }
        if let display = environment.outputs.attached[role] {
            return "\(display.name) · \(display.pixelWidth)×\(display.pixelHeight)"
        }
        if environment.outputs.missing.contains(where: { $0.role == role }) {
            return String(localized: "Screen disconnected")
        }
        if environment.outputs.blocked.contains(where: { $0.role == role }) {
            return String(localized: "Waiting for main window to move")
        }
        return String(localized: "No screen assigned")
    }

    /// Bản gọn của ``screenDescription`` khi đầu khung chật.
    private var screenShort: String {
        if isHeld {
            return environment.outputs.heldDisplay == nil
                ? String(localized: "Live tắt") : String(localized: "Chưa gắn LED")
        }
        if let display = environment.outputs.attached[role] {
            return "\(display.pixelWidth)×\(display.pixelHeight)"
        }
        if environment.outputs.missing.contains(where: { $0.role == role }) {
            return String(localized: "Mất màn")
        }
        if environment.outputs.blocked.contains(where: { $0.role == role }) {
            return String(localized: "Chờ cửa sổ")
        }
        return String(localized: "No screen assigned")
    }

    /// Màn đã gán mà không chiếu được (rút ra, chờ cửa sổ chính): tô vàng cảnh báo cho dễ thấy.
    private var screenProblem: Bool {
        guard !isHeld, environment.outputs.attached[role] == nil else { return false }
        return environment.outputs.missing.contains(where: { $0.role == role })
            || environment.outputs.blocked.contains(where: { $0.role == role })
    }

    private var screenSymbol: String {
        if screenProblem { return "exclamationmark.triangle" }
        if isHeld { return "pause.rectangle" }
        return environment.outputs.attached[role] != nil ? "display" : "display.trianglebadge.exclamationmark"
    }
}

/// Nhãn đỏ "Ảnh thử · Lưới" kèm nút Tắt trên ô xem trước (mẫu `design/test-patterns.html` trạng thái "on").
struct TestPatternTag: View {
    let pattern: TestPattern
    let turnOff: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: UIText.s("Ảnh thử · %@", "\(pattern.title)"))
                .font(.system(size: 12, weight: .semibold))
            Button(action: turnOff) {
                Text("Tắt")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.25)))
            }
            .buttonStyle(.hoverPlain)
            .help(Text("Tắt ảnh thử, trở lại hình đang chiếu"))
        }
        .foregroundStyle(.white)
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.dangerFill))
        .accessibilityElement(children: .combine)
    }
}

/// Bản xem trước nhỏ ở góc dưới phải khi dải màn hình ẩn (240 × 135, T1.20 mục 3.3c: không bao giờ mất bản xem
/// trước LED) hoặc ở chế độ Soạn thảo (64 × 36): lớp giữ nhịp không bao giờ biến mất.
struct MiniOutputPreview: View {
    var large = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let engine = environment.engine {
            OutputPreview(layer: engine.previewLayer(for: .program))
                .overlay {
                    if large {
                        BlindZoneGuide()
                    }
                }
                .frame(width: large ? 240 : 64, height: large ? 135 : 36)
                .clipShape(RoundedRectangle(cornerRadius: large ? Metrics.radius : 4))
                .overlay(
                    RoundedRectangle(cornerRadius: large ? Metrics.radius : 4).strokeBorder(
                        Palette.lineStrong, lineWidth: 1)
                )
                .shadow(color: .black.opacity(large ? 0.4 : 0), radius: large ? 12 : 0)
                .help(Text(verbatim: OutputRole.program.localizedName))
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: OutputRole.program.localizedName))
                .padding(12)
        }
    }
}

/// Vạch nét đứt mảnh ở mép phần khuất của đầu ra chính (TB.4), vẽ trên lớp giao diện của ô xem trước: hình gửi ra
/// màn không bao giờ có vạch. Bật tắt ở menu chuột phải ô xem trước, mặc định bật; đầu ra không khuất thì không vẽ.
struct BlindZoneGuide: View {
    static let storageKey = "live.showsBlindZoneGuide"
    @Environment(AppEnvironment.self) private var environment
    @AppStorage(BlindZoneGuide.storageKey) private var shows = true

    var body: some View {
        let inset = environment.viewingArea(for: .program).bottomInset
        if shows && inset > 0 {
            GeometryReader { proxy in
                let y = (proxy.size.height * (1 - inset)).rounded() + 0.5
                Path { path in
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: proxy.size.width, y: y))
                }
                .stroke(Palette.accent.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            .allowsHitTesting(false)
        }
    }
}

/// Góc đặt khung LED nổi khi ẩn dải màn hình (⌥⌘0).
enum FloatingPreviewCorner: String, CaseIterable, Sendable {
    case topLeading
    case topTrailing
    case bottomLeading
    case bottomTrailing

    var alignment: Alignment {
        switch self {
        case .topLeading: .topLeading
        case .topTrailing: .topTrailing
        case .bottomLeading: .bottomLeading
        case .bottomTrailing: .bottomTrailing
        }
    }

    var isLeading: Bool { self == .topLeading || self == .bottomLeading }
    var isTop: Bool { self == .topLeading || self == .topTrailing }

    /// Góc gần nhất với tâm khung (cỡ `item`) sau khi kéo từ góc `self` một đoạn `translation` trong vùng `area`.
    func snapped(translation: CGSize, item: CGSize, area: CGSize) -> FloatingPreviewCorner {
        let startX = isLeading ? item.width / 2 : area.width - item.width / 2
        let startY = isTop ? item.height / 2 : area.height - item.height / 2
        let leading = startX + translation.width < area.width / 2
        let top = startY + translation.height < area.height / 2
        switch (top, leading) {
        case (true, true): return .topLeading
        case (true, false): return .topTrailing
        case (false, true): return .bottomLeading
        case (false, false): return .bottomTrailing
        }
    }
}

/// Khung LED nổi ở chế độ Trực tiếp khi ẩn dải: kéo thả về một trong bốn góc, nhớ theo máy. Mặc định góc dưới trái,
/// không che khung Media (thử trên Mac 2026-12-03: góc dưới phải che một phần Media).
struct FloatingOutputPreview: View {
    @AppStorage("live.floatingPreviewCorner") private var cornerRaw = FloatingPreviewCorner.bottomLeading.rawValue
    @State private var drag: CGSize = .zero

    /// Khung 240 × 135 cộng lề 12 mỗi bên.
    private static let item = CGSize(width: 264, height: 159)

    var body: some View {
        GeometryReader { proxy in
            let corner = FloatingPreviewCorner(rawValue: cornerRaw) ?? .bottomLeading
            MiniOutputPreview(large: true)
                .offset(drag)
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { drag = $0.translation }
                        .onEnded { value in
                            let next = corner.snapped(translation: value.translation, item: Self.item, area: proxy.size)
                            cornerRaw = next.rawValue
                            drag = .zero
                        }
                )
                .help(Text("Kéo để đổi góc"))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
        }
    }
}
