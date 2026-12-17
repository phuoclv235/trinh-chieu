import AppKit
import CoreModel
import os

extension AppEnvironment {
    /// "Thêm camera…" của Bảng lệnh (TV.1 PR 2, tạm trước giao diện TV.1 PR 3): xin quyền Camera nếu chưa có, liệt kê
    /// camera đang cắm, cho chọn một trong hộp thoại, thêm vào danh sách Nguồn vào. Thẻ nguồn hiện trong bộ lọc "Nguồn
    /// vào" của khung Media như nguồn bắt hình.
    func chooseCamera() async {
        let candidates = await captureSources.cameraCandidates()
        guard !candidates.isEmpty else {
            if let notice = captureSources.notice {
                Self.showCameraNotice(notice)
            }
            return
        }
        let alert = NSAlert()
        alert.messageText = "Thêm camera"
        alert.informativeText =
            "Camera luôn sẵn sàng: chạy ngay khi Hệ thống mở, bấm là lên hình. Rút ra cắm lại, Hệ thống tự nhận lại."
        alert.addButton(withTitle: "Thêm")
        alert.addButton(withTitle: "Huỷ")
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 320, height: 26), pullsDown: false)
        popup.addItems(withTitles: candidates.map(\.name))
        alert.accessoryView = popup
        let response = await Self.present(alert)
        guard response == .alertFirstButtonReturn else { return }
        let index = popup.indexOfSelectedItem
        guard candidates.indices.contains(index) else { return }
        if captureSources.addCamera(candidates[index]) != nil {
            Logger(.input, "Camera").info("Đã thêm camera")
        } else if let notice = captureSources.notice {
            Self.showCameraNotice(notice)
        }
    }

    private static func showCameraNotice(_ text: String) {
        let alert = NSAlert()
        alert.messageText = "Chưa thêm được camera"
        alert.informativeText = text
        alert.addButton(withTitle: "Đóng")
        Task { _ = await present(alert) }
    }

    private static func present(_ alert: NSAlert) async -> NSApplication.ModalResponse {
        if let window = NSApp.keyWindow ?? NSApp.mainWindow, window.attachedSheet == nil {
            return await withCheckedContinuation { continuation in
                alert.beginSheetModal(for: window) { response in
                    continuation.resume(returning: response)
                }
            }
        }
        return alert.runModal()
    }
}
