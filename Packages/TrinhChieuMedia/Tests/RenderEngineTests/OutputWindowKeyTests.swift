import AppKit
import Testing

@testable import RenderEngine

/// Cửa sổ đầu ra không lấy phím của màn điều khiển (dò lỗi 25/12, M2): bấm chuột lạc sang màn LED trước đây làm phím
/// sang trang chết tới khi bấm lại màn điều khiển.
@Suite("Cửa sổ đầu ra không nhận phím")
@MainActor
struct OutputWindowKeyTests {
    private func window(acceptsKeys: Bool) -> OutputNSWindow {
        let window = OutputNSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 64, height: 36), styleMask: .borderless, backing: .buffered,
            defer: true)
        window.acceptsKeys = acceptsKeys
        return window
    }

    @Test("Mặc định: không thành cửa sổ nhận phím, không thành cửa sổ chính")
    func outputNeverTakesKeys() {
        let output = window(acceptsKeys: false)
        #expect(!output.canBecomeKey)
        #expect(!output.canBecomeMain)
    }

    @Test("Công cụ đo bật nhận phím để bấm Esc dừng sớm")
    func probeTakesKeys() {
        #expect(window(acceptsKeys: true).canBecomeKey)
    }
}
