import Foundation
import Testing

@testable import CoreModel

@Suite("Kiểu đếm ngược của máy (TB.5 PR 2)")
struct CountdownStyleLibraryTests {
    @Test("Mặc định ba kiểu dựng sẵn, khe chưa chọn dùng kiểu đầu")
    func defaults() {
        let library = CountdownStyleLibrary()
        #expect(library.styles.map(\.id) == CountdownStyle.builtIns.map(\.id))
        #expect(library.style(forSlot: 2).id == CountdownStyle.center.id)
    }

    @Test("Sửa, nhân bản, chọn cho khe, xoá kiểu tự thêm")
    func editing() throws {
        var library = CountdownStyleLibrary()
        var corner = CountdownStyle.corner
        corner.size = 12
        let updated = library.update(corner)
        #expect(updated)
        #expect(library.style(CountdownStyle.corner.id)?.size == 12)
        let duplicated = library.duplicate(CountdownStyle.band.id, name: "  Trước giờ nhóm  ")
        let copy = try #require(duplicated)
        #expect(copy.name == "Trước giờ nhóm")
        #expect(copy.id != CountdownStyle.band.id)
        library.setStyle(copy.id, forSlot: 3)
        #expect(library.style(forSlot: 3).id == copy.id)
        library.setStyle(UUID(), forSlot: 1)
        library.setStyle(copy.id, forSlot: 9)
        #expect(library.slotStyles.count == 1)
        let removedBuiltIn = library.remove(CountdownStyle.center.id)
        let removedCopy = library.remove(copy.id)
        #expect(!removedBuiltIn)
        #expect(removedCopy)
        #expect(library.style(forSlot: 3).id == CountdownStyle.center.id)
    }

    @Test("Đủ số kiểu tối đa thì không thêm nữa")
    func limit() {
        var library = CountdownStyleLibrary()
        for index in 0..<40 {
            _ = library.duplicate(CountdownStyle.center.id, name: "Kiểu \(index)")
        }
        #expect(library.styles.count == CountdownStyleLibrary.maxStyles)
        var extra = CountdownStyle.center
        extra.id = UUID()
        let added = library.update(extra)
        #expect(!added)
    }

    @Test("Mã hoá đi về; tệp thiếu kiểu dựng sẵn thì thêm lại, kiểu hỏng và khe lạ bị bỏ")
    func coding() throws {
        var library = CountdownStyleLibrary()
        let duplicated = library.duplicate(CountdownStyle.center.id, name: "A")
        let copy = try #require(duplicated)
        library.setStyle(copy.id, forSlot: 4)
        let data = try JSONEncoder().encode(library)
        #expect(try JSONDecoder().decode(CountdownStyleLibrary.self, from: data) == library)

        let style = String(decoding: try JSONEncoder().encode(copy), as: UTF8.self)
        let json = """
            {"styles":[\(style),"rác",17],"slotStyles":{"4":"\(copy.id.uuidString)","7":"\(copy.id.uuidString)",
            "x":"\(copy.id.uuidString)","2":"\(UUID().uuidString)"}}
            """
        let decoded = try JSONDecoder().decode(CountdownStyleLibrary.self, from: Data(json.utf8))
        #expect(decoded.styles.prefix(3).map(\.id) == CountdownStyle.builtIns.map(\.id))
        #expect(decoded.styles.count == 4)
        #expect(decoded.slotStyles == [4: copy.id])
        let empty = try JSONDecoder().decode(CountdownStyleLibrary.self, from: Data("{}".utf8))
        #expect(empty == CountdownStyleLibrary())
    }

    @Test("Chép vào thiết lập của lõi điều phối")
    func apply() throws {
        var library = CountdownStyleLibrary()
        let duplicated = library.duplicate(CountdownStyle.corner.id, name: "B")
        let copy = try #require(duplicated)
        library.setStyle(copy.id, forSlot: 1)
        var settings = ShowSettings()
        library.apply(to: &settings)
        #expect(settings.countdownStyles.count == 4)
        #expect(settings.resolvedCountdownStyle(settings.countdownSlotStyles[1]).id == copy.id)
    }

    @Test("Phím ⌃⌘D mặc định là đếm ngược lên LED; hành động mã hoá đi về, không cho remote")
    func controlAction() throws {
        let chord = KeyChord(KeyCode.d, [.control, .command])
        #expect(KeyBindingResolver.action(for: chord) == .toggleLedCountdown)
        let data = try JSONEncoder().encode(ControlAction.toggleLedCountdown)
        #expect(String(decoding: data, as: UTF8.self) == #"{"type":"toggleLedCountdown"}"#)
        #expect(try JSONDecoder().decode(ControlAction.self, from: data) == .toggleLedCountdown)
        #expect(!ControlAction.toggleLedCountdown.isRemoteSafe)
        let binding = ControlBinding.key(KeyCode.d, [.control, .command], .toggleLedCountdown)
        #expect(KeyBindingConflicts.check(binding, in: KeyBindingDefaults.table).isEmpty)
    }
}
