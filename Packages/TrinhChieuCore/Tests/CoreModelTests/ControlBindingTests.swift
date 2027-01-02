import CorruptCorpus
import Foundation
import Testing

@testable import CoreModel

/// Lõi hành động và phím tắt gán được (giai đoạn 5, PR K1).
@Suite("ControlBinding: hành động và phím tắt gán được")
struct ControlBindingTests {
    typealias K = KeyCode

    /// Bảng mẫu chụp từ `LiveKeyMap` của App lúc lập K1: mã phím, bổ trợ, Bảng Sân khấu mở, hành động mong đợi.
    static let golden: [(UInt16, KeyModifiers, Bool, ControlAction?)] = {
        var rows: [(UInt16, KeyModifiers, Bool, ControlAction?)] = [
            (K.rightArrow, [], false, .next), (K.space, [], false, .next), (K.downArrow, [], false, .next),
            (K.pageDown, [], false, .next), (K.leftArrow, [], false, .previous), (K.upArrow, [], false, .previous),
            (K.pageUp, [], false, .previous), (K.home, [], false, .firstSlide),
            (K.f1, [], false, .clearAll), (K.f2, [], false, .clearLayer(.background)),
            (K.f3, [], false, .clearLayer(.slide)), (K.f4, [], false, .toggleZoomSource),
            (K.f5, [], false, .clearLayer(.clip)), (K.f6, [], false, .clearLayer(.overlay)),
            (K.f7, [], false, .clearAudio), (K.f2, .shift, false, .unpinBackground),
            (K.f3, .shift, false, .cutLayer(.slide)), (K.f4, .shift, false, .cutLayer(.zoom)),
            (K.f5, .shift, false, .cutLayer(.clip)), (K.f6, .shift, false, .cutLayer(.overlay)),
            (K.f7, .shift, false, .cutAudio), (K.space, .option, false, .toggleAudioPause),
            // Phím J, K, L đã bỏ (Phuoc 2026-12-30): không còn chạy gì.
            (K.j, [], false, nil), (K.k, [], false, nil), (K.l, [], false, nil), (K.j, .shift, false, nil),
            (K.l, .shift, false, nil), (K.s, .option, false, .toggleStageBoard),
            (K.s, .option, true, .toggleStageBoard),
            // Bảng Sân khấu mở: phím của Bảng.
            (K.digits[0], [], true, .stageLayout(0)), (K.digits[3], [], true, .stageLayout(3)),
            (K.l, .option, true, .stageLock), (K.leftArrow, .option, true, .stagePage(-1)),
            (K.rightArrow, .option, true, .stagePage(1)), (K.digits[8], .option, true, .stagePreset(8)),
            // Bảng mở vẫn sang trang bằng mũi tên trơn.
            (K.rightArrow, [], true, .next),
            // Bảng đóng: phím của Bảng không chạy.
            (K.digits[0], [], false, nil), (K.l, .option, false, nil), (K.leftArrow, .option, false, nil),
            (K.digits[4], [], true, nil),
            // Phím thuần giao diện không nằm trong bảng gán.
            (K.z, .command, false, nil), (K.z, [.command, .shift], false, nil), (K.backspace, [], false, nil),
            (K.slash, [], false, nil), (K.m, [.command, .option], false, nil),
            // Phím bổ trợ thừa thì không khớp.
            (K.f1, .command, false, nil), (K.rightArrow, .shift, false, nil),
        ]
        for (index, digit) in K.digits.enumerated() {
            rows.append((digit, .control, false, .quickSlot(index)))
            rows.append((digit, [.control, .option], false, .look(index)))
            // Trang Bảng bấm nhanh (2027-01-01): ⌃⇧1 đến ⌃⇧4; ⌃⇧5 trở đi không gán.
            rows.append((digit, [.control, .shift], false, index < QuickBoard.pageCount ? .quickPage(index) : nil))
        }
        return rows
    }()

    @Test("Bảng mặc định trả đúng từng dòng của LiveKeyMap")
    func defaultsMatchLiveKeyMap() {
        for (code, modifiers, open, expected) in Self.golden {
            let chord = KeyChord(code, modifiers)
            #expect(
                KeyBindingResolver.action(for: chord, stageBoardOpen: open) == expected,
                "\(chord.displayText) Bảng mở: \(open)")
        }
        #expect(KeyBindingSet().effective() == KeyBindingDefaults.table)
    }

    @Test("Bảng mặc định: một tổ hợp một việc trong mỗi ngữ cảnh")
    func defaultsHaveNoDuplicates() throws {
        let slots = KeyBindingDefaults.table.map(TriggerSlot.init)
        #expect(Set(slots).count == slots.count)
        for binding in KeyBindingDefaults.table {
            let chord = try #require(binding.trigger.chord)
            #expect(ReservedChords.system.contains(chord) == false)
            #expect(ReservedChords.menu[chord] == nil, "\(chord.displayText)")
        }
    }

    @Test("Luật khi đang gõ chữ: chỉ xoá lớp và đổi Cảnh, tổ hợp không sinh ký tự")
    func typingRule() {
        #expect(KeyBindingResolver.action(for: KeyChord(K.f1), typing: true) == .clearAll)
        #expect(KeyBindingResolver.action(for: KeyChord(K.f7, .shift), typing: true) == .cutAudio)
        #expect(KeyBindingResolver.action(for: KeyChord(K.digits[1], [.control, .option]), typing: true) == .look(1))
        #expect(KeyBindingResolver.action(for: KeyChord(K.rightArrow), typing: true) == nil)
        #expect(KeyBindingResolver.action(for: KeyChord(K.space), typing: true) == nil)
        #expect(KeyBindingResolver.action(for: KeyChord(K.f4), typing: true) == nil)
        // Phím chữ gán cho xoá lớp vẫn không chạy khi đang gõ.
        let custom = [ControlBinding.key(K.a, [], .clearAll)]
        #expect(KeyBindingResolver.action(for: KeyChord(K.a), typing: true, in: custom) == nil)
        #expect(KeyBindingResolver.action(for: KeyChord(K.a), typing: false, in: custom) == .clearAll)
    }

    @Test("Chữ hiện của phím")
    func displayText() {
        #expect(KeyChord(K.f7, .shift).displayText == "⇧F7")
        #expect(KeyChord(K.digits[2], [.control, .option]).displayText == "⌃⌥3")
        #expect(KeyChord(K.space).displayText == "Space")
        #expect(KeyChord(K.z, [.command, .shift]).displayText == "⇧⌘Z")
        #expect(KeyChord(500).displayText == "Phím 500")
        #expect(KeyBindingResolver.chords(for: .next).first == KeyChord(K.rightArrow))
    }

    // MARK: - Gán, gỡ

    @Test("Gán phím mới: phím mặc định cùng tổ hợp bị thay, một phím một việc")
    func assignReplacesDefault() {
        var set = KeyBindingSet()
        let binding = ControlBinding.key(K.f1, [], .toggleFreeze)
        set.assign(binding)
        let effective = set.effective()
        #expect(KeyBindingResolver.action(for: KeyChord(K.f1), in: effective) == .toggleFreeze)
        #expect(!effective.contains(.key(K.f1, [], .clearAll)))
        #expect(effective.filter { TriggerSlot($0) == TriggerSlot(binding) }.count == 1)
        // Gán lại đúng phím mặc định: trở về như chưa sửa.
        set.assign(.key(K.f1, [], .clearAll))
        #expect(set.effective() == KeyBindingDefaults.table)
        #expect(set.isEmpty)
    }

    @Test("Gán thêm phím phụ, gỡ phím mặc định, trả về mặc định")
    func addRemoveReset() {
        var set = KeyBindingSet()
        set.assign(.key(K.f8, [], .next))
        set.unassign(.key(K.space, [], .next))
        var effective = set.effective()
        #expect(KeyBindingResolver.action(for: KeyChord(K.f8), in: effective) == .next)
        #expect(KeyBindingResolver.action(for: KeyChord(K.space), in: effective) == nil)
        set.reset(.next)
        #expect(set.isEmpty)
        effective = set.effective()
        #expect(effective == KeyBindingDefaults.table)
    }

    @Test("Phím mặc định mới của bản sau vẫn hiện ở máy đã tuỳ biến, trừ tổ hợp bạn đã dùng")
    func newDefaultsStillApply() {
        var set = KeyBindingSet()
        set.assign(.key(K.f9, [], .toggleFreeze))
        let newer = KeyBindingDefaults.table + [.key(K.f9, [], .toggleRehearsal), .key(K.f10, [], .toggleLock)]
        let effective = set.effective(defaults: newer)
        #expect(KeyBindingResolver.action(for: KeyChord(K.f9), in: effective) == .toggleFreeze)
        #expect(KeyBindingResolver.action(for: KeyChord(K.f10), in: effective) == .toggleLock)
    }

    // MARK: - Xung đột

    @Test("Đủ sáu loại vấn đề khi gán, gỡ")
    func conflicts() {
        let table = KeyBindingDefaults.table
        #expect(KeyBindingConflicts.check(.key(K.f1, [], .toggleFreeze), in: table) == [.duplicate(with: .clearAll)])
        #expect(
            KeyBindingConflicts.check(.key(K.digits[0], [], .toggleFreeze), in: table)
                == [.shadowsStageBoard(.stageLayout(0)), .typesText])
        #expect(KeyBindingConflicts.check(.key(K.q, .command, .toggleFreeze), in: table) == [.reservedSystem])
        #expect(
            KeyBindingConflicts.check(.key(K.slash, [], .toggleFreeze), in: table)
                == [.reservedMenu(title: "Tìm trong Thư viện")])
        #expect(KeyBindingConflicts.check(.key(K.a, [], .toggleFreeze), in: table) == [.typesText])
        #expect(KeyBindingConflicts.check(.key(K.f8, [], .toggleFreeze), in: table).isEmpty)
        // Gán lại đúng việc cũ không báo trùng.
        #expect(KeyBindingConflicts.check(.key(K.f1, [], .clearAll), in: table).isEmpty)
        #expect(KeyBindingIssue.reservedSystem.blocks && !KeyBindingIssue.typesText.blocks)

        var set = KeyBindingSet()
        let right = ControlBinding.key(K.rightArrow, [], .next)
        let pageDown = ControlBinding.key(K.pageDown, [], .next)
        #expect(KeyBindingConflicts.checkRemoval(right, in: set.effective()).isEmpty)
        set.unassign(right)
        #expect(KeyBindingConflicts.checkRemoval(pageDown, in: set.effective()) == [.clickerKey])
        #expect(KeyBindingConflicts.checkRemoval(.key(K.space, [], .next), in: set.effective()).isEmpty)
    }

    // MARK: - Remote

    @Test("Danh sách cho phép của remote")
    func remoteSafe() {
        #expect(ControlAction.next.isRemoteSafe && ControlAction.next.isAdvance)
        #expect(ControlAction.clearLayer(.slide).isRemoteSafe)
        #expect(!ControlAction.clearLayer(.mask).isRemoteSafe)
        #expect(!ControlAction.toggleLock.isRemoteSafe)
        // Remote bấm ô theo mã ô (không lệch khi màn điều khiển đổi trang) và đổi trang Bảng bấm nhanh.
        #expect(ControlAction.runQuickItem(UUID(hashing: "test:quick")).isRemoteSafe)
        #expect(ControlAction.quickPage(1).isRemoteSafe)
        #expect(!ControlAction.toggleRehearsal.isRemoteSafe)
        #expect(!ControlAction.cutLayer(.slide).isRemoteSafe)
        #expect(!ControlAction.nudgeTransport(seconds: 10).isRemoteSafe)
        #expect(!ControlAction.palette("settings").isRemoteSafe)
        #expect(ControlAction.setStageMessage("Mời hội chúng đứng").isRemoteSafe)
        #expect(!ControlAction.setStageMessage(String(repeating: "a", count: 201)).isRemoteSafe)
        #expect(!ControlAction.goToSlide(index: 2).isAdvance)
    }

    // MARK: - Mã hoá

    static let everyAction: [ControlAction] = [
        .next, .previous, .firstSlide, .goToSlide(index: 3), .goToPlanItem(id: UUID(hashing: "test:item")),
        .clearAll, .clearLayer(.overlay), .cutLayer(.zoom), .unpinBackground, .clearAudio, .cutAudio,
        .toggleAudioPause, .toggleZoomSource, .toggleLayerMediaPause(.clip), .nudgeTransport(seconds: -30),
        .toggleTransportPause, .quickSlot(4), .look(2), .runMacro(UUID(hashing: "test:macro")),
        .runQuickItem(UUID(hashing: "test:quick")), .toggleFreeze, .toggleLock, .toggleRehearsal,
        .toggleTimer(slot: 1), .toggleAutoAdvancePause, .setStageMessage("Hết giờ"), .setStageMessage(nil),
        .toggleStageBoard, .stageLayout(1), .stageLock, .stagePreset(5), .stagePage(-1), .palette("preflight"),
        .quickPage(2),
    ]

    @Test("Mã hoá khứ hồi mọi hành động và bảng phím")
    func roundTrip() throws {
        for action in Self.everyAction {
            let data = try JSONEncoder().encode(action)
            #expect(try JSONDecoder().decode(ControlAction.self, from: data) == action)
        }
        var set = KeyBindingSet()
        for (index, action) in Self.everyAction.enumerated() {
            set.assign(.key(K.digits[index % 9], [.control, .option, .shift, .command], action))
        }
        set.assign(.key(K.f8, [], .next, context: .stageBoard))
        set.unassign(.key(K.f1, [], .clearAll))
        let data = try JSONEncoder().encode(set)
        #expect(try JSONDecoder().decode(KeyBindingSet.self, from: data) == set)
    }

    @Test("Phím bổ trợ ghi thành tên đọc được")
    func modifierNames() throws {
        let data = try JSONEncoder().encode(KeyChord(K.f7, [.shift, .command]))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["modifiers"] as? [String] == ["shift", "command"])
    }

    @Test("Giải mã khoan dung: mục lạ chỉ bỏ riêng mục đó")
    func lenientDecoding() throws {
        let json = """
            {"schemaVersion": 2, "added": [
              {"trigger": {"type": "key", "chord": {"keyCode": 100, "modifiers": ["shift", "hyper"]}},
               "action": {"type": "toggleFreeze"}, "context": "live"},
              {"trigger": {"type": "midi", "note": 60}, "action": {"type": "next"}, "context": "live"},
              {"trigger": {"type": "key", "chord": {"keyCode": 101, "modifiers": []}},
               "action": {"type": "launchRocket"}, "context": "live"},
              {"trigger": {"type": "key", "chord": {"keyCode": 109, "modifiers": []}},
               "action": {"type": "nudgeTransport", "seconds": "abc"}, "context": "live"}
            ], "removed": "hỏng"}
            """
        let set = try JSONDecoder().decode(KeyBindingSet.self, from: Data(json.utf8))
        #expect(set.schemaVersion == 2)
        #expect(set.added == [.key(K.f8, .shift, .toggleFreeze)])
        #expect(set.removed.isEmpty)
    }

    @Test("Tệp bảng phím hỏng: báo lỗi có kiểu hoặc giải mã được, không sập")
    func corruptFiles() throws {
        var set = KeyBindingSet()
        set.assign(.key(K.f8, [], .toggleFreeze))
        set.unassign(.key(K.space, [], .next))
        let sample = try JSONEncoder().encode(set)
        for variant in CorruptCorpus.all(for: sample, kind: .json) {
            _ = try? JSONDecoder().decode(KeyBindingSet.self, from: variant.data)
        }
    }

    @Test("Mờ nền khi bật Zoom (31/12): mã hoá đi về, mặc định không gán phím, không cho remote, có dòng ở bảng phím")
    func zoomBackdropAction() throws {
        let data = try JSONEncoder().encode(ControlAction.toggleZoomBackdrop)
        #expect(String(decoding: data, as: UTF8.self) == #"{"type":"toggleZoomBackdrop"}"#)
        #expect(try JSONDecoder().decode(ControlAction.self, from: data) == .toggleZoomBackdrop)
        #expect(!ControlAction.toggleZoomBackdrop.isRemoteSafe)
        #expect(!ControlAction.toggleZoomBackdrop.isSafeWhileTyping)
        #expect(KeyBindingResolver.label(for: .toggleZoomBackdrop, in: KeyBindingDefaults.table) == nil)
        let rows = KeyBindingCatalog.groups(macros: [], bindings: KeyBindingDefaults.table).flatMap(\.rows)
        #expect(rows.contains { $0.action == .toggleZoomBackdrop })
    }
}
