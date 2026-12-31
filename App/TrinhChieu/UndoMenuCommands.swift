import AppKit
import CoreModel
import SwiftUI

/// Ngăn hoàn tác của cửa sổ đang dùng, cho mục Hoàn tác, Làm lại ở menu Sửa (đề xuất 57). Mỗi cửa sổ có ngăn riêng
/// (cửa sổ chính, Soạn thảo, Sửa mẫu, Cảnh đầu ra) đặt giá trị này bằng `.focusedSceneValue(\.undoMenu, …)`.
/// `perform(false)` hoàn tác, `perform(true)` làm lại, đúng như bấm `⌘Z`, `⇧⌘Z` trong cửa sổ đó.
struct UndoMenuTarget {
    var undoName: String?
    var redoName: String?
    var canUndo: Bool
    var canRedo: Bool
    var perform: @MainActor (_ redo: Bool) -> Void
}

extension FocusedValues {
    @Entry var undoMenu: UndoMenuTarget?
}

/// Thay hai mục Hoàn tác, Làm lại mặc định của menu Sửa. Mục mặc định chỉ đi theo chuỗi phản hồi của AppKit nên luôn
/// mờ (các ngăn của Hệ thống không nằm ở đó, Phuoc thấy khi thử tay 27/12).
///
/// Thứ tự khi bấm mục trên menu:
/// 1. Đang gõ trong ô chữ: hoàn tác chữ trong ô, như chuẩn macOS; không đụng ngăn của cửa sổ.
/// 2. Cửa sổ có ngăn riêng (không phải hộp thoại trượt xuống): hoàn tác bước của ngăn đó.
/// 3. Còn lại: gửi `undo:` theo chuỗi phản hồi như mục mặc định.
///
/// Phím `⌘Z` gõ trên bàn phím vẫn đi đường cũ: nút có phím tắt trong cửa sổ và bộ nghe phím màn Trực tiếp nhận
/// trước menu, nên phím chỉ tới mục này khi cửa sổ không tự nhận (vd đang gõ chữ ở màn Trực tiếp, ô chữ ở Cài đặt).
struct UndoMenuCommands: Commands {
    @FocusedValue(\.undoMenu) private var target

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button(UndoMenuTitle.undo(target?.undoName)) {
                UndoMenuAction.run(redo: false, target: target)
            }
            .keyboardShortcut("z", modifiers: .command)
            Button(UndoMenuTitle.redo(target?.redoName)) {
                UndoMenuAction.run(redo: true, target: target)
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }
    }
}

/// Tên hai mục trên menu: có tên việc thì "Hoàn tác Xoá trang", không thì "Hoàn tác".
enum UndoMenuTitle {
    static func undo(_ name: String?) -> String {
        guard let name, !name.isEmpty else { return String(localized: "Hoàn tác") }
        return String(format: String(localized: "Hoàn tác %@"), name)
    }

    static func redo(_ name: String?) -> String {
        guard let name, !name.isEmpty else { return String(localized: "Làm lại") }
        return String(format: String(localized: "Làm lại %@"), name)
    }
}

@MainActor
enum UndoMenuAction {
    static func run(redo: Bool, target: UndoMenuTarget?) {
        let window = NSApp.keyWindow
        if let text = window?.firstResponder as? NSTextView, text.isEditable {
            _ = TextFieldUndo.perform(redo: redo)
            return
        }
        if let target, window?.sheetParent == nil, redo ? target.canRedo : target.canUndo {
            target.perform(redo)
            return
        }
        NSApp.sendAction(redo ? Selector(("redo:")) : Selector(("undo:")), to: nil, from: nil)
    }
}
