import AppKit
import CoreModel
import SwiftUI

/// Thanh đáy của khung giữa chế độ Trực tiếp: chọn "Trang chiếu" hay "Bảng Zoom" (`⌥S`). Từ 2026-12-30 là phần dưới
/// của khay khung giữa (khay Trang chiếu, hay khay Bảng Zoom khi Bảng đang mở), không còn dải chung bắc qua khung Media;
/// nhóm nút Media nằm ở thanh đáy riêng của khay Media (Phuoc 2026-12-30 "Dải dưới cùng của chọn Trang chiếu, Bàn Zoom &
/// các công cụ Media cần tách ra làm 2, gắn với khung tương ứng", mẫu tổng màn Trực tiếp ý 27, 28). Cùng khoá
/// `live.stageBoard` với nút Bảng ở ô Zoom, khung Sân khấu thu nhỏ ở ô Zoom và phím `⌥S`.
///
/// Chấm cạnh "Trang chiếu" là màu nguồn của khung trang (cam Chương trình, tím Thư viện); tên nguồn ở chú thích khi rê.
/// Tự trả về Trang chiếu khi bấm khung Chương trình, Thư viện, xem trước LED hay Màn nhắc (``View/returnsToSlidesOnTap()``).
struct LiveCenterDrawer: View {
    /// Cao bằng thanh đáy khay Media để hai đáy thẳng hàng.
    static let height: CGFloat = 34

    @Environment(AppEnvironment.self) private var environment
    @AppStorage(LiveCenterPane.storageKey) private var showsStageBoard = false

    var body: some View {
        let meeting = environment.zoomMeeting
        let isLive = environment.show?.state.pinnedInput?.id == .zoomFeed(.stage)
        let origin = environment.browseOrigin
        HStack(spacing: 8) {
            SegmentedChoice(
                options: [
                    .init(value: false, title: String(localized: "Trang chiếu")),
                    .init(value: true, title: String(localized: "Bảng Zoom")),
                ],
                selection: Binding(get: { showsStageBoard }, set: { LiveCenterPane.set(boardOpen: $0) }),
                accessibilityTitle: Text("Bảng Zoom"),
                small: true,
                marks: origin.map { [false: $0.color] } ?? [:]
            )
            .help(Text(verbatim: helpText(origin: origin)))
            KeyCap(keys: "⌥S", bare: true)
            if let status = LiveCenterPane.zoomStatus(
                inRoom: meeting.currentRoom != nil, guests: meeting.guests.count, isLive: isLive)
            {
                // Không đủ chỗ thì bỏ hẳn dòng trạng thái, không cắt chữ.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Lamp(style: isLive ? .breathing(Palette.ok) : .steady(Palette.ok))
                        Text(verbatim: status)
                            .font(Typography.small).foregroundStyle(Palette.text3).lineLimit(1).fixedSize()
                    }
                    .padding(.leading, 4)
                    Color.clear.frame(width: 0)
                }
                .allowsHitTesting(false)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    private func helpText(origin: BrowseOrigin?) -> String {
        guard let origin else { return String(localized: "Trang chiếu") }
        let source = origin.title(planPosition: environment.planPosition(of: origin))
        return String(localized: "Trang chiếu") + " · " + source
    }
}

/// Ô tìm mọi thứ của khung Media, nằm ở thanh đáy khay Media, giữ `FocusState` riêng. `focusTick` tăng là xin con trỏ
/// (khung tăng sau khi ô đã dựng). Mất con trỏ thì báo `onBlur` để khung thu ô về biểu tượng khi ô trống.
struct MediaDrawerSearch: View {
    @Binding var query: String
    let focusTick: Int
    let onBlur: () -> Void
    let onMove: (Int) -> KeyPress.Result
    let onReturn: (Bool) -> KeyPress.Result
    /// Chữ bộ gõ tiếng Việt đang ghép (gạch chân) cộng phần đã gõ; `nil` khi không ghép (``MarkedTextProbe``).
    var onComposing: (String?) -> Void = { _ in }
    @FocusState private var focused: Bool

    var body: some View {
        SearchField(text: $query, prompt: "Search everything", isFocused: $focused)
            .frame(height: Metrics.controlHeightSmall)
            .background(MarkedTextProbe(active: focused, onChange: onComposing))
            .onKeyPress(.upArrow) { onMove(-1) }
            .onKeyPress(.downArrow) { onMove(1) }
            .onKeyPress(.return, phases: .down) { press in onReturn(press.modifiers.contains(.command)) }
            .onKeyPress(.escape) {
                guard !query.isEmpty else { return .ignored }
                query = ""
                return .handled
            }
            .onChange(of: focused) { _, now in if !now { onBlur() } }
            // Chỉ lấy con trỏ khi được xin, không lấy khi ô hiện lại (đóng Bảng Zoom còn chữ tìm): phím mũi tên khi
            // chiếu không được rơi vào ô tìm.
            .onChange(of: focusTick) { focused = true }
    }
}

/// Ngăn đang hiện ở vùng giữa: Trang chiếu & Media hay Bảng Zoom. Lưu ở `UserDefaults` (khoá cũ `live.stageBoard`, giữ
/// để bản trước mở lại đúng ngăn).
enum LiveCenterPane {
    static let storageKey = "live.stageBoard"

    @MainActor
    static func set(boardOpen: Bool) {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: storageKey) != boardOpen else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            defaults.set(boardOpen, forKey: storageKey)
        }
    }

    /// Dòng trạng thái cạnh ngăn Bảng Zoom: chưa vào phòng thì không hiện gì.
    static func zoomStatus(inRoom: Bool, guests: Int, isLive: Bool) -> String? {
        guard inRoom else { return nil }
        return UIText.s("%@ người dự · ", "\(guests)")
            + (isLive ? String(localized: "Sân khấu đang trên LED") : String(localized: "Sân khấu chưa lên màn"))
    }
}

extension View {
    /// Bấm vào khung này thì vùng giữa trả về Trang chiếu & Media (đóng Bảng Zoom). Cử chỉ chạy song song, không chặn
    /// nút, bấm đúp hay kéo thả của khung.
    func returnsToSlidesOnTap() -> some View {
        simultaneousGesture(TapGesture().onEnded { LiveCenterPane.set(boardOpen: false) })
    }
}

/// Đọc chữ đang ghép của bộ gõ tiếng Việt trong ô đang có con trỏ. `TextField` của SwiftUI chỉ đổi giá trị khi chữ đã
/// chốt, nên gõ "mở đầu" mà chưa nhấn dấu cách thì ô tìm chưa thấy chữ "đầu" (Mac Studio 01/01). Nghe thông báo đổi chữ
/// của trình soạn chữ dùng chung trong cửa sổ, chỉ khi trình soạn đó đang là first responder và có chữ gạch chân.
struct MarkedTextProbe: NSViewRepresentable {
    let active: Bool
    let onChange: (String?) -> Void

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.update(active: active, onChange: onChange)
        return view
    }

    func updateNSView(_ view: ProbeView, context: Context) {
        view.update(active: active, onChange: onChange)
    }

    final class ProbeView: NSView {
        private var active = false
        private var onChange: (String?) -> Void = { _ in }
        private var composing = false

        func update(active: Bool, onChange: @escaping (String?) -> Void) {
            self.onChange = onChange
            guard active != self.active else { return }
            self.active = active
            if active {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(textChanged(_:)), name: NSText.didChangeNotification, object: nil)
            } else {
                NotificationCenter.default.removeObserver(self, name: NSText.didChangeNotification, object: nil)
                finishComposing()
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        @objc private func textChanged(_ note: Notification) {
            guard active, let editor = note.object as? NSTextView, let window, editor.window === window,
                window.firstResponder === editor
            else { return }
            if editor.hasMarkedText() {
                composing = true
                onChange(editor.string)
            } else {
                finishComposing()
            }
        }

        private func finishComposing() {
            guard composing else { return }
            composing = false
            onChange(nil)
        }
    }
}
