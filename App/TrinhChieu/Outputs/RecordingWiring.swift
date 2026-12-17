import AppKit
import CoreModel
import Foundation
import RenderEngine

/// Nối bộ ghi hình (TG.1) với cài đặt, đường tiếng gửi Zoom và chương trình buổi nhóm.
extension AppEnvironment {
    func startRecording(engine: RenderEngine) {
        recording.start(
            engine: engine,
            settings: { [weak self] in self?.settings.value.recording ?? RecordingSettings() },
            audioRoute: { [weak self] in self?.recordingAudioRoute },
            planTitle: { [weak self] in self?.activePlan?.title },
            currentItem: { [weak self] in self?.recordingCurrentItem })
    }

    /// Thiết bị và kênh đầu (đếm từ 0) của tiếng ghi. "Như tiếng gửi Zoom" dùng đúng đường của Cài đặt › Âm thanh.
    private var recordingAudioRoute: (uid: String, firstChannel: Int)? {
        switch settings.value.recording.audio {
        case .sameAsZoomSend:
            let route = zoomSend.audioCapture.route
            guard let uid = route.deviceUID else { return nil }
            return (uid, max(0, route.firstChannel))
        case .device(let uid, let firstChannel):
            // Cài đặt ghi kênh đếm từ 1 như trên bàn trộn.
            return (uid, max(0, firstChannel - 1))
        case .none:
            return nil
        }
    }

    /// Mục đang lên màn của chương trình, để ghi chương.
    private var recordingCurrentItem: (title: String, index: Int)? {
        guard let plan = activePlan, let id = livePlanItemID,
            let index = plan.items.firstIndex(where: { $0.id == id })
        else { return nil }
        return (PlanItemInfo(item: plan.items[index], environment: self).title, index)
    }
}

extension AppEnvironment {
    /// Dừng ghi luôn hỏi lại; "Ghi tiếp" là nút mặc định để lỡ tay bấm Enter không dừng.
    func confirmStopRecording() {
        guard recording.isActive else { return }
        if RecordingPrompts.confirmStop() { recording.stopRecording() }
    }
}

/// Hộp hỏi lại của ghi hình. Tạm dùng NSAlert; TG.1 PR 3 thay bằng hộp theo mẫu `design/recording.html`.
@MainActor enum RecordingPrompts {
    static func confirmStop() -> Bool {
        ask(
            title: "Dừng ghi hình?",
            detail: "Tệp đang ghi sẽ được đóng lại. Bấm Ghi để bắt đầu một tệp mới.",
            confirm: "Dừng ghi", cancel: "Ghi tiếp")
    }

    static func confirmQuitWhileRecording() -> Bool {
        ask(
            title: "Đang ghi hình. Thoát Hệ thống?",
            detail: "Hệ thống sẽ đóng tệp ghi cho xong rồi mới thoát.",
            confirm: "Dừng ghi và thoát", cancel: "Ở lại")
    }

    private static func ask(title: String, detail: String, confirm: String, cancel: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: cancel)
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        return alert.runModal() == .alertFirstButtonReturn
    }
}
