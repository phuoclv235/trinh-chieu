import AppKit
import CoreModel
import SwiftUI

/// Phím của chế độ Trực tiếp (đặc tả T1.8 mục 3, 4).
enum LiveKey: Equatable, Sendable {
    /// `→`, `Space`, `↓`, `PageDown`.
    case next
    /// `←`, `↑`, `PageUp`.
    case previous
    /// `Home`: trang đầu của nguồn đang xem.
    case first
    // Phím lớp đi từ lớp dưới lên, đúng thứ tự hàng của ô Lớp (T1.25, Phuoc 2026-12-15): F1 Xoá tất cả, F2 Nền,
    // F3 Trang chiếu, F4 Zoom, F5 Clip, F6 Lớp phủ, F7 Âm thanh.

    /// `F1`.
    case clearAll
    /// `F3`.
    case clearText
    /// `F2`.
    case clearBackground
    /// `F7`.
    case clearAudio
    /// `⇧F7`: cắt nhạc ngay, không mờ.
    case cutAudio
    /// `⌥Space`: tạm dừng hoặc phát tiếp lớp Âm thanh.
    case toggleAudioPause
    /// `⌘Z` ngoài ô nhập chữ.
    case undo
    /// `⇧⌘Z` ngoài ô nhập chữ.
    case redo
    /// `⌫`, `⌦`: bỏ mục đang chọn khỏi chương trình buổi nhóm.
    case delete
    /// `F4`: bật, tắt lớp Zoom (TZ.3, T1.25).
    case toggleZoomSource
    /// `F6`: xoá lớp phủ (T1.17).
    case clearOverlay
    /// `F5`: xoá lớp Clip.
    case clearClip
    /// `⇧F2`: nền trở về theo trang (bỏ ghim).
    case unpinBackground
    /// `⇧F3`, `⇧F4`, `⇧F5`, `⇧F6`: xoá lớp cắt ngay, không mờ dần (TD.3). `⇧F2` đã là bỏ ghim nền nên nền cắt ngay
    /// bằng `⇧` bấm nút xoá ở ô Lớp.
    case cutLayer(LayerKind)
    /// `⌃1` đến `⌃9`: ô của Bảng bấm nhanh, 0 là `⌃1`.
    case quickSlot(Int)
    /// `⌥⌘M`: hiện, ẩn khung Media.
    case toggleMediaPanel
    /// `⌥⌘B`: gập, mở khung Thư viện ở cột trái để khung Chương trình cao trọn cột (Phuoc 2026-12-20).
    case toggleLibrary
    /// `⌃⌥1` đến `⌃⌥9`: đổi sang cảnh thứ mấy của dải nút Cảnh, 0 là `⌃⌥1`.
    case look(Int)
    /// `/`: đưa con trỏ vào ô tìm của Thư viện (T1.25 mục 5 điểm 4).
    case focusLibrarySearch
    /// `⌥S`: hiện, ẩn Bảng Sân khấu Zoom ở vùng giữa (TZ.12).
    case toggleStageBoard
    /// `1` đến `4` khi Bảng Sân khấu đang mở: Lưới, Tiêu điểm, Cạnh nhau, Chia sẻ kèm người nói; 0 là `1`.
    case stageLayout(Int)
    /// `⌥L` khi Bảng Sân khấu đang mở: khoá, mở khoá Sân khấu.
    case stageLock
    /// `⌥1` đến `⌥9` khi Bảng Sân khấu đang mở: gọi Bố cục sân khấu đã lưu thứ mấy; 0 là `⌥1`.
    case stagePreset(Int)
    /// `⌥←`, `⌥→` khi Bảng Sân khấu đang mở: lướt trang Sân khấu. Phím mũi tên trơn vẫn để sang trang chiếu (bấm
    /// chuyển trang không dây gửi mũi tên), nên trang Sân khấu dùng thêm `⌥`.
    case stagePage(Int)
    /// `J`, `L` (`⇧`: dài hơn): tua lớp ở dải tua dưới khung LED lùi, tới bấy nhiêu giây (T1.24).
    case nudgeTransport(Double)
    /// `K`: tạm dừng hoặc phát tiếp lớp ở dải tua (T1.24).
    case toggleTransportPause
    /// Hành động chỉ có khi bạn gán phím ở Cài đặt > Phím tắt (Thao tác nhanh, Đóng băng, Khoá...; giai đoạn 5, K3):
    /// chạy qua ``AppEnvironment/perform(_:origin:)``.
    case action(ControlAction)

    /// Phím vẫn chạy khi con trỏ gõ đang ở ô chữ (ô địa chỉ câu, ô tìm): phím đổi cảnh và phím xoá lớp.
    var worksWhileTyping: Bool {
        if case .look = self { return true }
        if case .action(let action) = self { return action.isSafeWhileTyping }
        return clearsLayer
    }

    /// Phím xoá lớp (`F1` đến `F3`, `F5` đến `F7`, kèm `⇧`): chạy ở mọi cửa sổ của Hệ thống, kể cả Cửa sổ Soạn thảo và
    /// Cảnh đầu ra, kể cả khi đang gõ (T1.14 mục Phím; không ô chữ nào dùng các phím này). Phím sang trang thì chỉ
    /// chạy ở cửa sổ chính.
    var clearsLayer: Bool {
        switch self {
        case .clearAll, .clearText, .clearBackground, .clearAudio, .cutAudio, .clearOverlay, .clearClip, .cutLayer:
            return true
        case .action(let action):
            return action.clearsLayer
        default:
            return false
        }
    }
}

enum LiveKeyMap {
    // Mã phím vật lý của bàn phím Mac (Carbon `kVK_*`).
    static let rightArrow: UInt16 = 124
    static let leftArrow: UInt16 = 123
    static let downArrow: UInt16 = 125
    static let upArrow: UInt16 = 126
    static let space: UInt16 = 49
    static let pageDown: UInt16 = 121
    static let pageUp: UInt16 = 116
    static let home: UInt16 = 115
    static let f1: UInt16 = 122
    static let f2: UInt16 = 120
    static let f3: UInt16 = 99
    static let f4: UInt16 = 118
    static let f5: UInt16 = 96
    static let f6: UInt16 = 97
    static let f7: UInt16 = 98
    static let m: UInt16 = 46
    static let b: UInt16 = 11
    static let s: UInt16 = 1
    static let l: UInt16 = 37
    static let j: UInt16 = 38
    static let k: UInt16 = 40
    /// Phím số 1 đến 9 ở hàng trên (không phải bàn phím số).
    static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    static let z: UInt16 = 6
    static let backspace: UInt16 = 51
    static let forwardDelete: UInt16 = 117
    static let slash: UInt16 = 44

    /// Phím ứng với một lần bấm. Bỏ qua cờ `fn` và bàn phím số: `F2` gõ thẳng hay giữ `fn` đều là `F2`
    /// (máy đặt phím F làm phím đặc biệt thì phải giữ `fn`).
    ///
    /// Giai đoạn 5, K2: phím của hành động điều khiển đọc từ bảng phím `bindings` (mặc định ``KeyBindingDefaults``,
    /// hoặc bảng bạn đã đổi ở Cài đặt) qua ``KeyBindingResolver``; chỉ phím thuần giao diện (hoàn tác, xoá mục, khung
    /// Media, ô tìm) cố định ở đây. Phím của Bảng Sân khấu luôn được trả (như trước K2); bên xử lý bỏ qua khi Bảng
    /// đóng.
    static func key(
        keyCode: UInt16, modifiers: NSEvent.ModifierFlags, bindings: [ControlBinding] = KeyBindingDefaults.table
    ) -> LiveKey? {
        let relevant = modifiers.intersection([.command, .option, .control, .shift])
        if let ui = uiKey(keyCode: keyCode, modifiers: relevant) {
            return ui
        }
        let chord = KeyChord(keyCode, keyModifiers(relevant))
        guard let action = KeyBindingResolver.action(for: chord, stageBoardOpen: true, in: bindings) else {
            return nil
        }
        return LiveKey(action)
    }

    /// Phím thuần giao diện, không gán lại được (kế hoạch giai đoạn 5 mục 3.5, `LiveUIKey`).
    static func uiKey(keyCode: UInt16, modifiers relevant: NSEvent.ModifierFlags) -> LiveKey? {
        if relevant == .command, keyCode == z {
            return .undo
        }
        if relevant == [.command, .shift], keyCode == z {
            return .redo
        }
        if relevant == [.command, .option], keyCode == m {
            return .toggleMediaPanel
        }
        if relevant == [.command, .option], keyCode == b {
            return .toggleLibrary
        }
        guard relevant.isEmpty else { return nil }
        switch keyCode {
        case backspace, forwardDelete: return .delete
        case slash: return .focusLibrarySearch
        default: return nil
        }
    }

    static func keyModifiers(_ flags: NSEvent.ModifierFlags) -> KeyModifiers {
        var result: KeyModifiers = []
        if flags.contains(.command) { result.insert(.command) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.shift) { result.insert(.shift) }
        return result
    }
}

extension LiveKey {
    /// Phím của chế độ Trực tiếp ứng với một hành động điều khiển. Hành động không có phím riêng thì thành
    /// ``LiveKey/action(_:)`` (K3); `palette` chưa chạy được bằng phím nên `nil`.
    init?(_ action: ControlAction) {
        switch action {
        case .next: self = .next
        case .previous: self = .previous
        case .firstSlide: self = .first
        case .clearAll: self = .clearAll
        case .clearLayer(.background): self = .clearBackground
        case .clearLayer(.slide): self = .clearText
        case .clearLayer(.clip): self = .clearClip
        case .clearLayer(.overlay): self = .clearOverlay
        case .clearAudio: self = .clearAudio
        case .cutAudio: self = .cutAudio
        case .toggleAudioPause: self = .toggleAudioPause
        case .toggleZoomSource: self = .toggleZoomSource
        case .unpinBackground: self = .unpinBackground
        case .cutLayer(let layer): self = .cutLayer(layer)
        case .quickSlot(let index): self = .quickSlot(index)
        case .look(let index): self = .look(index)
        case .toggleStageBoard: self = .toggleStageBoard
        case .stageLayout(let index): self = .stageLayout(index)
        case .stageLock: self = .stageLock
        case .stagePreset(let index): self = .stagePreset(index)
        case .stagePage(let step): self = .stagePage(step)
        case .nudgeTransport(let seconds): self = .nudgeTransport(seconds)
        case .toggleTransportPause: self = .toggleTransportPause
        case .palette: return nil
        default: self = .action(action)
        }
    }
}

/// Phím theo khung đang nhận phím ở màn Trực tiếp (T1.17 mục 3 điểm 9, T1.23; mẫu `design/live.html` trạng thái
/// `m-focus`, Phuoc duyệt bố trí A 2026-12-02): `Tab` đổi khung nhận phím giữa Trang chiếu và Media. Khi khung Media
/// nhận phím: `B`, `C`, `O`, `A` mở ngăn Nền, Clip, Lớp phủ, Âm thanh; mũi tên chỉ dời ô chọn, `↩` mới lên màn; `Esc`
/// trả phím về khung Trang chiếu. `Space`, `PageDown`, `PageUp` vẫn đổi trang dù khung nào nhận phím.
enum LivePaneKey: Equatable, Sendable {
    case switchPane
    case role(MediaRoleTab)
    /// Dời ô chọn: `dx` theo hàng, `dy` theo cột.
    case move(dx: Int, dy: Int)
    case activate
    /// `⌥↩`: mở Xem thử cho ô đang chọn (T1.28), LED không đổi.
    case preview
    case leave

    static let tab: UInt16 = 48
    static let returnKey: UInt16 = 36
    static let enter: UInt16 = 76
    static let escape: UInt16 = 53
    static let roleKeys: [UInt16: MediaRoleTab] = [11: .background, 8: .clip, 31: .overlay, 0: .audio]

    /// Phím của khung nhận phím, hoặc `nil` để phím đi tiếp theo bảng phím thường. Chỉ phím trơn (không `⌘ ⌥ ⌃ ⇧`).
    static func key(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, mediaHasKeys: Bool) -> LivePaneKey? {
        let held = modifiers.intersection([.command, .option, .control, .shift])
        if held == .option {
            return mediaHasKeys && (keyCode == returnKey || keyCode == enter) ? .preview : nil
        }
        guard held.isEmpty else { return nil }
        if keyCode == tab { return .switchPane }
        guard mediaHasKeys else { return nil }
        if let role = roleKeys[keyCode] { return .role(role) }
        switch keyCode {
        case LiveKeyMap.leftArrow: return .move(dx: -1, dy: 0)
        case LiveKeyMap.rightArrow: return .move(dx: 1, dy: 0)
        case LiveKeyMap.upArrow: return .move(dx: 0, dy: -1)
        case LiveKeyMap.downArrow: return .move(dx: 0, dy: 1)
        case returnKey, enter: return .activate
        case escape: return .leave
        default: return nil
        }
    }
}

extension Notification.Name {
    /// Phím cho khung Media khi khung nhận phím (`object` là ``LivePaneKey``).
    static let mediaPaneKey = Notification.Name("TrinhChieu.mediaPaneKey")
}

/// Nghe phím cho cả cửa sổ chính khi đang ở chế độ Trực tiếp. Phím chỉ có tác dụng khi cửa sổ chính đang nhận
/// phím và con trỏ gõ không nằm trong ô nhập chữ; phím đã dùng thì không đi tiếp (không kêu "bíp").
struct LiveKeyMonitor: NSViewRepresentable {
    /// Bảng phím đang có hiệu lực (``AppSettings/effectiveKeyBindings``).
    var bindings: [ControlBinding] = KeyBindingDefaults.table
    /// Khung Media đang nhận phím (``LivePaneKey``).
    var mediaHasKeys = false
    /// Phím của khung nhận phím; trả `true` khi đã xử lý. Chạy trước bảng phím thường.
    var paneKey: (@MainActor (LivePaneKey) -> Bool)?
    /// Ô gõ số trang đang mở (``SlideNumberEntry``): `↩`, `Esc`, `⌫` thuộc ô.
    var numberEntryActive = false
    /// Phím của ô gõ số trang; trả `true` khi đã xử lý. Chạy trước cả phím của khung nhận phím.
    var numberKey: (@MainActor (SlideNumberKey) -> Bool)?
    /// Trả `true` khi đã xử lý phím.
    let handler: @MainActor (LiveKey) -> Bool

    func makeNSView(context: Context) -> KeyMonitorView {
        let view = KeyMonitorView()
        configure(view)
        return view
    }

    func updateNSView(_ view: KeyMonitorView, context: Context) {
        configure(view)
    }

    private func configure(_ view: KeyMonitorView) {
        view.handler = handler
        view.bindings = bindings
        if let numberKey {
            let active = numberEntryActive
            view.numberHandler = { keyCode, flags in
                guard let key = SlideNumberKey.key(keyCode: keyCode, modifiers: flags, entryActive: active)
                else { return false }
                return numberKey(key)
            }
        } else {
            view.numberHandler = nil
        }
        if let paneKey {
            let mediaHasKeys = mediaHasKeys
            view.paneHandler = { keyCode, flags in
                guard let key = LivePaneKey.key(keyCode: keyCode, modifiers: flags, mediaHasKeys: mediaHasKeys)
                else { return false }
                return paneKey(key)
            }
        } else {
            view.paneHandler = nil
        }
    }

    static func dismantleNSView(_ view: KeyMonitorView, coordinator: ()) {
        view.stopMonitoring()
    }
}

final class KeyMonitorView: NSView {
    var handler: (@MainActor (LiveKey) -> Bool)?
    var bindings: [ControlBinding] = KeyBindingDefaults.table
    /// Phím của khung nhận phím (``LivePaneKey``), chỉ ở cửa sổ chính, khi không gõ chữ.
    var paneHandler: (@MainActor (UInt16, NSEvent.ModifierFlags) -> Bool)?
    /// Phím của ô gõ số trang (``SlideNumberKey``), chỉ ở cửa sổ chính, khi không gõ chữ.
    var numberHandler: (@MainActor (UInt16, NSEvent.ModifierFlags) -> Bool)?
    private var monitor: Any?
    private var clickMonitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopMonitoring()
        guard window != nil else { return }
        // Bấm ra ngoài ô chữ (thẻ trang, chỗ trống, nút) thì nhả con trỏ gõ để phím sang trang chạy lại. Cú bấm vẫn đi
        // tiếp tới chỗ được bấm.
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            let point = event.locationInWindow
            let windowNumber = event.windowNumber
            MainActor.assumeIsolated {
                self?.releaseTyping(at: point, windowNumber: windowNumber)
            }
            return event
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let flags = event.modifierFlags
            let windowNumber = event.windowNumber
            let consumed = MainActor.assumeIsolated {
                self?.handle(keyCode: keyCode, flags: flags, windowNumber: windowNumber) ?? false
            }
            return consumed ? nil : event
        }
    }

    func stopMonitoring() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
        }
        monitor = nil
        clickMonitor = nil
    }

    /// Nhả con trỏ gõ của ô chữ một dòng khi cú bấm rơi ngoài mọi ô chữ.
    private func releaseTyping(at point: NSPoint, windowNumber: Int) {
        guard let window, window.windowNumber == windowNumber,
            let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
            let content = window.contentView
        else { return }
        let local = content.superview?.convert(point, from: nil) ?? point
        var view = content.hitTest(local)
        while let current = view {
            if current is NSTextField || current is NSTextView { return }
            view = current.superview
        }
        window.makeFirstResponder(nil)
    }

    private func handle(keyCode: UInt16, flags: NSEvent.ModifierFlags, windowNumber: Int) -> Bool {
        // Đang ghi phím ở Cài đặt > Phím tắt: mọi phím Trực tiếp tạm ngưng (K3).
        guard !KeyRecorder.isRecording else { return false }
        // Đang kéo thanh tua: Esc huỷ lần kéo (G13), không làm việc khác.
        if keyCode == 53, let cancel = SeekDragCancel.handler {
            SeekDragCancel.handler = nil
            cancel()
            return true
        }
        // Chọn nhiều thẻ ở khung Media (2026-12-30): Esc thoát, ⌫ ⌦ xoá thẻ đã chọn, ⌘A chọn hết; chỉ khi đang chọn,
        // cửa sổ chính nhận phím và không gõ chữ. Ngoài chế độ chọn `handler` là `nil`: ⌫ vẫn bỏ mục chương trình.
        if let selectionKeys = MediaSelectionKeys.handler, let window, window.isKeyWindow,
            window.windowNumber == windowNumber, window.attachedSheet == nil, !Self.isTyping(in: window),
            selectionKeys(keyCode, flags)
        {
            return true
        }
        // Chỉnh vị trí khối trên LED (TB.8): mũi tên dời khối, Esc thoát, ⌘Z hoàn tác; không sang trang, không xoá lớp.
        // Bộ nghe tự đưa phím cho chế độ này (G12): khung xem trước bị gập hay mất tiêu điểm thì phím vẫn chạy, không
        // rơi vào khoảng không (mũi tên không sang trang mà cũng không dời khối).
        // P2: phím ở cửa sổ khác (màn nhắc, Soạn thảo…) hay đang gõ chữ thì không bị nuốt: đi tiếp đường thường.
        if LivePlacementEditor.capturesKeys, LivePlacementEditor.capturedKeyCodes.contains(keyCode),
            let window, window.isKeyWindow, window.windowNumber == windowNumber, window.attachedSheet == nil,
            !Self.isTyping(in: window)
        {
            return LivePlacementEditor.keyHandler?(keyCode, flags) ?? false
        }
        // Gõ số trang (Phuoc 2026-12-23): chỉ khi cửa sổ chính nhận phím và không gõ chữ, nên số gõ trong ô tìm, ô
        // ghi chú, Bảng lệnh không bao giờ chiếu nhầm.
        if let window, let numberHandler, window.isKeyWindow, window.windowNumber == windowNumber,
            window.attachedSheet == nil, !Self.isTyping(in: window), numberHandler(keyCode, flags)
        {
            return true
        }
        if let window, let paneHandler, window.isKeyWindow, window.windowNumber == windowNumber,
            window.attachedSheet == nil, !Self.isTyping(in: window), paneHandler(keyCode, flags)
        {
            return true
        }
        guard let window, let key = LiveKeyMap.key(keyCode: keyCode, modifiers: flags, bindings: bindings), let handler
        else {
            return false
        }
        guard window.isKeyWindow, window.windowNumber == windowNumber, window.attachedSheet == nil else {
            // Cửa sổ khác của Hệ thống (Soạn thảo, Cảnh đầu ra, Trợ lý soạn) đang nhận phím: chỉ phím xoá lớp.
            guard key.clearsLayer, Self.acceptsLayerKeys(windowNumber: windowNumber, main: window) else { return false }
            return handler(key)
        }
        // Đang gõ trong ô chữ: chỉ phím đổi cảnh `⌃⌥1` đến `⌃⌥9` vẫn chạy (không ô chữ nào dùng tổ hợp này).
        if let text = window.firstResponder as? NSTextView, text.isEditable, !key.worksWhileTyping {
            return false
        }
        return handler(key)
    }

    private static func isTyping(in window: NSWindow) -> Bool {
        (window.firstResponder as? NSTextView)?.isEditable == true
    }

    /// Cửa sổ `windowNumber` là một cửa sổ có thanh tiêu đề của Hệ thống, đang nhận phím, không phải hộp thoại hay
    /// tấm trượt, không phải cửa sổ đầu ra (không viền).
    private static func acceptsLayerKeys(windowNumber: Int, main: NSWindow) -> Bool {
        guard let other = NSApp.keyWindow, other !== main, other.windowNumber == windowNumber else { return false }
        return other.styleMask.contains(.titled) && other.sheetParent == nil && other.attachedSheet == nil
            && NSApp.modalWindow == nil
    }
}
