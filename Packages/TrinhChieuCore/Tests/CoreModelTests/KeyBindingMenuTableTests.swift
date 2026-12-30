import Foundation
import Testing

@testable import CoreModel

/// Dò lỗi 25/12, R13: bảng phím menu (`ReservedChords.menu`) phải khớp phím thật của app. Gán trùng một phím menu làm
/// lệnh menu mất tác dụng, nên mọi `.keyboardShortcut("x", modifiers: …)` ở menu và cửa sổ chính phải có trong bảng.
@Suite("Phím tắt: bảng phím menu khớp mã của app (R13)")
struct KeyBindingMenuTableTests {
    /// Tệp có phím chỉ chạy trong cửa sổ hay tấm riêng (Soạn thảo, Thư viện, hộp sửa…), không đụng phím của màn
    /// Trực tiếp: không cần giữ trong bảng.
    static let localFiles: Set<String> = [
        "ComposeAssistant/ComposeAssistantWindow.swift", "Editor/DraftBar.swift", "Editor/EditorToolbar.swift",
        "Editor/LyricsPanel.swift", "Editor/PageTimingSection.swift", "Editor/SectionList.swift",
        "Editor/ThemeEditorWindow.swift", "Inputs/WebPageControlWindow.swift", "Library/BundleOpenSheet.swift",
        "Library/MediaCleanupPane.swift", "Library/ServiceLogPane.swift", "Live/AudioOffsetEditor.swift",
        "Live/ItemActionsSheet.swift",
        "Live/MacroManagerSheet.swift", "Live/PreviewTrialCommands.swift", "Outputs/OutputLookEditorWindow.swift",
        "Settings/OutputLookQuickEditor.swift",
    ]

    /// Phím của nút ẩn trong khung Media mà Bảng Sân khấu cũng dùng (⌥L: Lặp ở khung Media, Khoá ở Bảng Sân khấu):
    /// giữ trong bảng menu thì không gán lại được cho Bảng Sân khấu.
    static let sharedWithStageBoard: Set<KeyChord> = [KeyChord(KeyCode.l, .option)]

    static var appRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("App/TrinhChieu")
    }

    /// Đổi một phím SwiftUI ("x", modifiers: [...]) ra tổ hợp theo mã phím vật lý; `nil` khi không đổi được.
    static func chord(character: String, modifiers: String) -> KeyChord? {
        var mods: KeyModifiers = []
        if modifiers.contains(".command") { mods.insert(.command) }
        if modifiers.contains(".option") { mods.insert(.option) }
        if modifiers.contains(".control") { mods.insert(.control) }
        if modifiers.contains(".shift") { mods.insert(.shift) }
        var key = character.uppercased()
        // Ký tự cần Shift trên bàn phím ANSI.
        if key == "+" {
            key = "="
            mods.insert(.shift)
        } else if key == "?" {
            key = "/"
            mods.insert(.shift)
        }
        guard let code = KeyCode.characters.first(where: { $0.value == key })?.key else { return nil }
        return KeyChord(code, mods)
    }

    @Test("Mọi phím chữ ở menu và cửa sổ chính đều có trong bảng phím menu hoặc phím của macOS")
    func menuTableCoversAppShortcuts() throws {
        let root = Self.appRoot
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        let pattern = try Regex(#"\.keyboardShortcut\("([^"]+)", modifiers: (\[[^\]]*\]|\.[a-z]+)\)"#)
        var checked = 0
        for case let url as URL in files where url.pathExtension == "swift" {
            let relative = String(url.path.dropFirst(root.path.count + 1))
            guard !Self.localFiles.contains(relative) else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            for match in text.matches(of: pattern) {
                let character = String(match.output[1].substring ?? "")
                let modifiers = String(match.output[2].substring ?? "")
                let chord = try #require(
                    Self.chord(character: character, modifiers: modifiers), "\(relative): \(character)")
                checked += 1
                let known =
                    ReservedChords.menu[chord] != nil || ReservedChords.system.contains(chord)
                    || Self.sharedWithStageBoard.contains(chord)
                #expect(known, "\(relative): \(chord.displayText) chưa có trong ReservedChords.menu")
            }
        }
        #expect(checked > 20)
    }

    @Test("Phím mặc định của bảng Phím tắt không trùng phím menu")
    func defaultsDoNotShadowMenu() {
        for binding in KeyBindingDefaults.table {
            guard let chord = binding.trigger.chord else { continue }
            #expect(ReservedChords.menu[chord] == nil, "\(binding.action) mặc định \(chord.displayText) là phím menu")
        }
    }
}
