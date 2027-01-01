import CoreModel
import Foundation
import LibraryStore
import OSLog

private let macroLog = Logger(.live, "Macro")

/// Yêu cầu mở hộp Quản lý Thao tác nhanh (TD.4 PR 2b).
struct MacroManagerRequest: Identifiable, Equatable {
    let id = UUID()
    /// Thao tác nhanh chọn sẵn; `nil`: cái đầu danh sách.
    var selection: UUID?
}

/// Quản lý Thao tác nhanh (TD.4 PR 2b, mẫu `design/service-flow.html?state=macros`, Phuoc duyệt 2026-12-15): tạo, đổi
/// tên, sửa bước, nhân bản, xoá vào thùng rác. Sửa bị chặn khi đang Khoá (TD.2); chạy thì vẫn được.
extension AppEnvironment {
    /// `⌃⌥⌘M`, `⌘K`, chuột phải ô Thao tác nhanh trên Bảng bấm nhanh.
    func openMacroManager(selecting id: UUID? = nil) {
        guard library != nil else { return }
        macroManager = MacroManagerRequest(selection: id)
    }

    /// Thao tác nhanh theo tên (không phân biệt hoa thường, theo thứ tự tự nhiên).
    var sortedMacros: [Macro] {
        quickMacroChoices
    }

    var canEditMacros: Bool {
        library != nil && show?.state.isLocked != true
    }

    /// Tạo Thao tác nhanh rỗng tên "Thao tác nhanh mới" (trùng thì thêm số). Đang Khoá: `nil`.
    @discardableResult func createMacro(name: String = String(localized: "Thao tác nhanh mới")) -> UUID? {
        guard canEditMacros, let library else { return nil }
        let macro = Macro(name: Self.uniqueMacroName(name, existing: library.macros.values.map(\.name)))
        library.save(macro)
        return macro.id
    }

    /// Đổi tên; tên rỗng giữ tên cũ. Tối đa 80 ký tự.
    func renameMacro(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        editMacro(id) { $0.name = String(trimmed.prefix(80)) }
    }

    /// Đặt lại các bước (bỏ bước không cho phép, cắt còn ``Macro/maxSteps``).
    func setMacroSteps(_ id: UUID, _ steps: [SlideAction]) {
        editMacro(id) { _ = $0.setSteps(steps) }
    }

    /// Bản sao tên "<tên> (bản sao)", đặt ngay sau trong danh sách theo tên.
    @discardableResult func duplicateMacro(_ id: UUID) -> UUID? {
        guard canEditMacros, let library, let source = library.macros[id] else { return nil }
        let name = Self.uniqueMacroName(
            UIText.s("%@ (bản sao)", "\(source.name)"), existing: library.macros.values.map(\.name))
        let copy = Macro(name: name, steps: source.steps)
        library.save(copy)
        return copy.id
    }

    /// Xoá vào thùng rác. Ô ghim và hành động theo trang trỏ tới nó thành "mất đích" cho tới khi Hoàn tác.
    func deleteMacro(_ id: UUID) {
        guard canEditMacros, let library, library.macros[id] != nil else { return }
        do {
            macroUndo = try library.moveToTrash([id])
        } catch {
            macroLog.error(
                "Không xoá được Thao tác nhanh: \(String(describing: error), privacy: .public)")
        }
    }

    /// Hoàn tác lần xoá gần nhất. Không có gì để hoàn tác: `false`.
    @discardableResult func undoMacroDelete() -> Bool {
        guard let library, let ticket = macroUndo else { return false }
        macroUndo = nil
        do {
            try library.restore(ticket)
            return true
        } catch {
            macroLog.error(
                "Không khôi phục được Thao tác nhanh: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Chạy thử: đi qua đúng đường lệnh như bấm thật (Tập dượt, Đóng băng như nhau).
    func runMacroNow(_ id: UUID) {
        guard library?.macros[id] != nil else { return }
        send(.runMacro(id))
    }

    /// Vị trí ô ghim của Thao tác nhanh trên Bảng bấm nhanh 4 trang (0 là `⌃1` trang 1, 9 là `⌃1` trang 2); chưa
    /// ghim: `nil`.
    func quickSlotIndex(ofMacro id: UUID) -> Int? {
        library?.quickBoard.pinned.first { $0.target == .macro(id) }?.position
    }

    // MARK: - Bảng lệnh

    /// "Chạy Thao tác nhanh: <tên>" cho `⌘K`, mỗi Thao tác nhanh một dòng.
    func paletteMacroCommands() -> [PaletteCommand] {
        sortedMacros.map { macro in
            // Phím chỉ đúng khi ô nằm ở trang Bảng bấm nhanh đang mở.
            let slot = quickSlotIndex(ofMacro: macro.id).flatMap {
                QuickBoard.page(of: $0) == quickBoardPage ? $0 % QuickBoard.pageSize : nil
            }
            return PaletteCommand(
                id: .runMacro, title: UIText.s("Chạy Thao tác nhanh: %@", "\(macro.name)"),
                keywords: ["thao tac nhanh", "macro \(macro.name)"],
                shortcut: slot.flatMap { keyLabel(.quickSlot($0)) },
                macroID: macro.id)
        }
    }

    // MARK: - Phần thuần

    /// Tên không trùng: thêm " 2", " 3"… khi đã có (so không phân biệt hoa thường).
    nonisolated static func uniqueMacroName(_ name: String, existing: [String]) -> String {
        let taken = Set(existing.map { $0.lowercased() })
        guard taken.contains(name.lowercased()) else { return name }
        var number = 2
        while taken.contains("\(name) \(number)".lowercased()) {
            number += 1
        }
        return "\(name) \(number)"
    }

    /// Dòng phụ trong danh sách: "4 bước · ⌃3 · 1 bước mất đích".
    nonisolated static func macroSubtitle(steps: Int, slot: Int?, missing: Int) -> String {
        var parts = [UIText.s("%@ bước", "\(steps)")]
        if let slot, let page = QuickBoard.page(of: slot) {
            let key = "⌃\(slot % QuickBoard.pageSize + 1)"
            parts.append(page == 0 ? key : UIText.s("Trang %@ · %@", "\(page + 1)", key))
        }
        if missing > 0 {
            parts.append(UIText.s("%@ bước mất đích", "\(missing)"))
        }
        return parts.joined(separator: " · ")
    }

    private func editMacro(_ id: UUID, _ change: (inout Macro) -> Void) {
        guard canEditMacros, let library, var macro = library.macros[id] else { return }
        change(&macro)
        guard macro != library.macros[id] else { return }
        library.save(macro)
    }
}
