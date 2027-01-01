import AppKit
import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

/// Giai đoạn 5 K2: phím đọc từ bảng phím phải chạy y như bảng viết cứng trước K2.
@Suite("Phím tắt gán được: bảng mặc định khớp phím cũ (K2)")
@MainActor
struct KeyBindingParityTests {
    /// Bản sao `LiveKeyMap.key` trước K2 (T1.25, TD.3 PR 2, T1.24), giữ để so. Phím J, K, L đã bỏ (Phuoc 2026-12-30).
    static func legacyKey(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> LiveKey? {
        typealias K = LiveKeyMap
        let relevant = modifiers.intersection([.command, .option, .control, .shift])
        if relevant == .command, keyCode == K.z { return .undo }
        if relevant == [.command, .shift], keyCode == K.z { return .redo }
        if relevant == [.command, .option], keyCode == K.m { return .toggleMediaPanel }
        // 2026-12-20: ⌥⌘B gập, mở khung Thư viện (phím mới, thuần giao diện).
        if relevant == [.command, .option], keyCode == K.b { return .toggleLibrary }
        // TB.5 PR 2: ⌃⌘D đưa đếm ngược lên LED (phím mới, không có trước K2).
        if relevant == [.control, .command], keyCode == KeyCode.d { return .action(.toggleLedCountdown) }
        // TB.6 PR 2: ⌃⌘U đưa Dải Zoom lên dưới LED (phím mới).
        if relevant == [.control, .command], keyCode == KeyCode.u { return .action(.toggleZoomRibbon) }
        // Về đang chiếu (2026-12-20): ⌃⌘L (phím mới).
        if relevant == [.control, .command], keyCode == KeyCode.l { return .action(.revealLive) }
        // G7 (N3b): M thêm mốc ở vị trí đang chạy của clip (phím mới).
        if relevant.isEmpty, keyCode == KeyCode.m { return .action(.addMediaCue) }
        // T1.30 (Phuoc 2026-12-23): C V P B I E tới đoạn của bài đang xem (phím mới).
        if relevant.isEmpty, let hit = KeyBindingDefaults.groupKeys.first(where: { $0.key == keyCode }) {
            return .action(.goToGroup(hit.kind))
        }
        // TM.15 PR 3: ⌃⌘G bật tắt gửi tiếng chương trình tới máy con (phím mới).
        if relevant == [.control, .command], keyCode == KeyCode.g { return .action(.toggleProgramAudio) }
        // Bảng bấm nhanh 4 trang (2027-01-01): ⌃⇧1 đến ⌃⇧4 đổi trang (phím mới).
        if relevant == [.control, .shift], let index = K.digits.firstIndex(of: keyCode), index < QuickBoard.pageCount {
            return .action(.quickPage(index))
        }
        if relevant == [.control, .option], let index = K.digits.firstIndex(of: keyCode) { return .look(index) }
        if relevant == .control, let index = K.digits.firstIndex(of: keyCode) { return .quickSlot(index) }
        if relevant == .option {
            switch keyCode {
            case K.s: return .toggleStageBoard
            case K.l: return .stageLock
            case K.leftArrow: return .stagePage(-1)
            case K.rightArrow: return .stagePage(1)
            default:
                if let index = K.digits.firstIndex(of: keyCode) { return .stagePreset(index) }
            }
        }
        if relevant == .shift {
            switch keyCode {
            case K.f2: return .unpinBackground
            case K.f3: return .cutLayer(.slide)
            case K.f4: return .cutLayer(.zoom)
            case K.f5: return .cutLayer(.clip)
            case K.f6: return .cutLayer(.overlay)
            case K.f7: return .cutAudio
            default: break
            }
        }
        if relevant == .option, keyCode == K.space { return .toggleAudioPause }
        guard relevant.isEmpty else { return nil }
        switch keyCode {
        case K.rightArrow, K.space, K.downArrow, K.pageDown: return .next
        case K.leftArrow, K.upArrow, K.pageUp: return .previous
        case K.home: return .first
        case K.f1: return .clearAll
        case K.f2: return .clearBackground
        case K.f3: return .clearText
        case K.f4: return .toggleZoomSource
        case K.f5: return .clearClip
        case K.f6: return .clearOverlay
        case K.f7: return .clearAudio
        case K.backspace, K.forwardDelete: return .delete
        case K.slash: return .focusLibrarySearch
        default:
            if let index = K.digits.prefix(4).firstIndex(of: keyCode) { return .stageLayout(index) }
            return nil
        }
    }

    @Test("Mọi mã phím 0 đến 127 với mọi tổ hợp ⌘ ⌥ ⌃ ⇧ (và fn): bảng mặc định cho đúng phím cũ")
    func parity() {
        let flags: [NSEvent.ModifierFlags] = [.command, .option, .control, .shift]
        var mismatches: [String] = []
        for keyCode in UInt16(0)..<128 {
            for mask in 0..<16 {
                var modifiers: NSEvent.ModifierFlags = []
                for (bit, flag) in flags.enumerated() where mask & (1 << bit) != 0 {
                    modifiers.insert(flag)
                }
                for extra in [NSEvent.ModifierFlags(), .function] {
                    let all = modifiers.union(extra)
                    let old = Self.legacyKey(keyCode: keyCode, modifiers: all)
                    let new = LiveKeyMap.key(keyCode: keyCode, modifiers: all)
                    if old != new {
                        mismatches.append(
                            "\(keyCode) \(mask): cũ \(String(describing: old)), mới \(String(describing: new))")
                    }
                }
            }
        }
        #expect(mismatches.isEmpty, "\(mismatches.prefix(10))")
    }

    @Test("Bảng đã đổi: gán F8 cho Xoá tất cả thì F8 chạy, F1 bỏ gán thì không còn")
    func customBindings() {
        var set = KeyBindingSet()
        set.assign(.key(KeyCode.f8, [], .clearAll))
        set.unassign(.key(KeyCode.f1, [], .clearAll))
        let bindings = set.effective()
        #expect(LiveKeyMap.key(keyCode: KeyCode.f8, modifiers: [], bindings: bindings) == .clearAll)
        #expect(LiveKeyMap.key(keyCode: KeyCode.f1, modifiers: [], bindings: bindings) == nil)
        // Phím thuần giao diện không đổi theo bảng.
        #expect(LiveKeyMap.key(keyCode: KeyCode.z, modifiers: .command, bindings: []) == .undo)
    }

    @Test("keyBindings hỏng trong cài đặt: Hệ thống mở với phím mặc định, các trường khác giữ nguyên")
    func corruptSettings() throws {
        let json = #"{"advanceToNextItem": false, "keyBindings": {"added": 42, "removed": "rác"}}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.advanceToNextItem == false)
        #expect(settings.effectiveKeyBindings == KeyBindingDefaults.table)
        let garbage = #"{"keyBindings": "không phải bảng phím"}"#
        let fallback = try JSONDecoder().decode(AppSettings.self, from: Data(garbage.utf8))
        #expect(fallback.keyBindings == nil)
    }
}
