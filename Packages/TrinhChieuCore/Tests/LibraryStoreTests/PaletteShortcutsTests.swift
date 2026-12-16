import CoreModel
import Foundation
import Testing

@testable import LibraryStore

@Suite("Giai đoạn 5 K3b: chữ phím ở Bảng lệnh theo bảng phím")
struct PaletteShortcutsTests {
    private func command(_ id: PaletteCommandID, _ shortcut: String?, macro: UUID? = nil) -> PaletteCommand {
        PaletteCommand(id: id, title: "\(id)", keywords: [], shortcut: shortcut, macroID: macro)
    }

    @Test("Bảng mặc định: F1, F2, F3, F4 như cũ; phím menu giữ nguyên")
    func defaults() {
        let input = [
            command(.clearAll, nil), command(.clearBackground, nil), command(.clearText, nil),
            command(.toggleZoomSource, nil), command(.toggleLock, "⌘L"), command(.toggleClipVideoPause, nil),
        ]
        let out = PaletteShortcuts.resolve(input, bindings: KeyBindingDefaults.table).map(\.shortcut)
        #expect(out == ["F1", "F2", "F3", "F4", "⌘L", nil])
    }

    @Test("Đổi F3 sang F9, gỡ F1, gán phím cho Thao tác nhanh: Bảng lệnh hiện đúng")
    func customized() {
        let macro = UUID()
        var set = KeyBindingSet()
        set.unassign(.key(KeyCode.f3, [], .clearLayer(.slide)))
        set.assign(.key(KeyCode.f9, [], .clearLayer(.slide)))
        set.unassign(.key(KeyCode.f1, [], .clearAll))
        set.assign(.key(KeyCode.f8, .shift, .runMacro(macro)))
        let bindings = set.effective()
        let input = [
            command(.clearText, nil), command(.clearAll, nil), command(.runMacro, "⌃2", macro: macro),
            command(.runMacro, "⌃3", macro: UUID()),
        ]
        let out = PaletteShortcuts.resolve(input, bindings: bindings).map(\.shortcut)
        #expect(out == ["F9", nil, "⇧F8", "⌃3"])
    }

    @Test("Chữ phím của ô Bảng bấm nhanh và Cảnh đọc từ bảng")
    func labels() {
        #expect(KeyBindingResolver.label(for: .quickSlot(0)) == "⌃1")
        #expect(KeyBindingResolver.label(for: .look(2)) == "⌃⌥3")
        #expect(KeyBindingResolver.label(for: .stageLock) == nil)
        #expect(KeyBindingResolver.label(for: .toggleLock) == nil)
    }
}
