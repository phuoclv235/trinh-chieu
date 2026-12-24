import AppKit
import CoreModel

extension AppEnvironment {
    /// "Thêm camera…" (Bảng lệnh, ô "Thêm camera" của khung Media): mở hộp Thêm camera (TV.1 PR 3). Xin quyền Camera
    /// nếu chưa có; chưa được phép hay không thấy camera nào thì báo một dòng trong hộp thoại.
    func chooseCamera() async {
        await captureSources.openCameraSetup()
        if captureSources.cameraSetup == nil, let notice = captureSources.notice {
            Self.showCameraNotice(notice)
        }
    }

    private static func showCameraNotice(_ text: String) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Chưa thêm được camera")
        alert.informativeText = text
        alert.addButton(withTitle: String(localized: "Đóng"))
        if let window = NSApp.keyWindow ?? NSApp.mainWindow, window.attachedSheet == nil {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}
