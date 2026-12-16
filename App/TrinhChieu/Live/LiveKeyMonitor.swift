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

    /// Phím vẫn chạy khi con trỏ gõ đang ở ô chữ (ô địa chỉ câu, ô tìm): phím đổi cảnh và phím xoá lớp.
    var worksWhileTyping: Bool {
        if case .look = self { return true }
        return clearsLayer
    }

    /// Phím xoá lớp (`F1` đến `F3`, `F5` đến `F7`, kèm `⇧`): chạy ở mọi cửa sổ của Hệ thống, kể cả Cửa sổ Soạn thảo và
    /// Cảnh đầu ra, kể cả khi đang gõ (T1.14 mục Phím; không ô chữ nào dùng các phím này). Phím sang trang thì chỉ
    /// chạy ở cửa sổ chính.
    var clearsLayer: Bool {
        switch self {
        case .clearAll, .clearText, .clearBackground, .clearAudio, .cutAudio, .clearOverlay, .clearClip, .cutLayer:
            return true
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
    static func key(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> LiveKey? {
        let relevant = modifiers.intersection([.command, .option, .control, .shift])
        if relevant == .command, keyCode == z {
            return .undo
        }
        if relevant == [.command, .shift], keyCode == z {
            return .redo
        }
        if relevant == [.command, .option], keyCode == m {
            return .toggleMediaPanel
        }
        if relevant == [.control, .option], let index = digits.firstIndex(of: keyCode) {
            return .look(index)
        }
        if relevant == .control, let index = digits.firstIndex(of: keyCode) {
            return .quickSlot(index)
        }
        if relevant == .option {
            switch keyCode {
            case s: return .toggleStageBoard
            case l: return .stageLock
            case leftArrow: return .stagePage(-1)
            case rightArrow: return .stagePage(1)
            default:
                if let index = digits.firstIndex(of: keyCode) { return .stagePreset(index) }
            }
        }
        if relevant == .shift {
            switch keyCode {
            case j: return .nudgeTransport(-AppEnvironment.transportLongStep)
            case l: return .nudgeTransport(AppEnvironment.transportLongStep)
            case f2: return .unpinBackground
            case f3: return .cutLayer(.slide)
            case f4: return .cutLayer(.zoom)
            case f5: return .cutLayer(.clip)
            case f6: return .cutLayer(.overlay)
            case f7: return .cutAudio
            default: break
            }
        }
        if relevant == .option, keyCode == space {
            return .toggleAudioPause
        }
        guard relevant.isEmpty else { return nil }
        switch keyCode {
        case rightArrow, space, downArrow, pageDown: return .next
        case leftArrow, upArrow, pageUp: return .previous
        case home: return .first
        case f1: return .clearAll
        case f2: return .clearBackground
        case f3: return .clearText
        case f4: return .toggleZoomSource
        case f5: return .clearClip
        case f6: return .clearOverlay
        case f7: return .clearAudio
        case backspace, forwardDelete: return .delete
        case j: return .nudgeTransport(-AppEnvironment.transportStep)
        case k: return .toggleTransportPause
        case l: return .nudgeTransport(AppEnvironment.transportStep)
        case slash: return .focusLibrarySearch
        default:
            if let index = digits.prefix(4).firstIndex(of: keyCode) { return .stageLayout(index) }
            return nil
        }
    }
}

/// Nghe phím cho cả cửa sổ chính khi đang ở chế độ Trực tiếp. Phím chỉ có tác dụng khi cửa sổ chính đang nhận
/// phím và con trỏ gõ không nằm trong ô nhập chữ; phím đã dùng thì không đi tiếp (không kêu "bíp").
struct LiveKeyMonitor: NSViewRepresentable {
    /// Trả `true` khi đã xử lý phím.
    let handler: @MainActor (LiveKey) -> Bool

    func makeNSView(context: Context) -> KeyMonitorView {
        let view = KeyMonitorView()
        view.handler = handler
        return view
    }

    func updateNSView(_ view: KeyMonitorView, context: Context) {
        view.handler = handler
    }

    static func dismantleNSView(_ view: KeyMonitorView, coordinator: ()) {
        view.stopMonitoring()
    }
}

final class KeyMonitorView: NSView {
    var handler: (@MainActor (LiveKey) -> Bool)?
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
        guard let window, let key = LiveKeyMap.key(keyCode: keyCode, modifiers: flags), let handler else {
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

    /// Cửa sổ `windowNumber` là một cửa sổ có thanh tiêu đề của Hệ thống, đang nhận phím, không phải hộp thoại hay
    /// tấm trượt, không phải cửa sổ đầu ra (không viền).
    private static func acceptsLayerKeys(windowNumber: Int, main: NSWindow) -> Bool {
        guard let other = NSApp.keyWindow, other !== main, other.windowNumber == windowNumber else { return false }
        return other.styleMask.contains(.titled) && other.sheetParent == nil && other.attachedSheet == nil
            && NSApp.modalWindow == nil
    }
}
