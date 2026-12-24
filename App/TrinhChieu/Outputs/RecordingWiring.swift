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
        // TG.2: tự ghi theo mục.
        recording.activePlanID = { [weak self] in self?.activePlan?.id }
        recording.itemTitle = { [weak self] id in
            guard let self, let item = self.activePlan?.items.first(where: { $0.id == id }) else { return nil }
            return PlanItemInfo(item: item, environment: self).title
        }
        recording.stopItemTitle = { [weak self] id in self?.recordingStopItemTitle(after: id) }
    }

    /// Mục đầu tiên từ `id` trở đi có hành động Dừng ghi hình khi vào mục (kể cả trong Thao tác nhanh).
    private func recordingStopItemTitle(after id: UUID?) -> String? {
        guard let plan = activePlan else { return nil }
        let start = id.flatMap { id in plan.items.firstIndex { $0.id == id } } ?? 0
        let macros = library?.macros ?? [:]
        for item in plan.items[start...] {
            let marks = item.entryActions.flatMap { action -> [Bool] in
                if case .runMacro(let macro) = action { return macros[macro]?.steps.compactMap(\.recordingMark) ?? [] }
                return action.recordingMark.map { [$0] } ?? []
            }
            if marks.contains(false) { return PlanItemInfo(item: item, environment: self).title }
        }
        return nil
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
        if RecordingPrompts.confirmStop(recording) { recording.stopRecording() }
    }
}

/// Hộp hỏi lại của ghi hình (mẫu `design/recording.html` trạng thái "stop", "quit"): nút mặc định là ở lại.
@MainActor enum RecordingPrompts {
    static func confirmStop(_ recording: RecordingController) -> Bool {
        ask(
            title: String(localized: "Dừng ghi hình?"),
            detail: String(localized: "Bản ghi đóng lại và xem được ngay. Bấm Ghi lần nữa sẽ thành tệp mới.\n\n")
                + fileLines(recording)
                + String(localized: "\nMốc chương: tệp .chapters.txt cạnh bản ghi, theo mục chương trình."),
            confirm: String(localized: "Dừng ghi"), cancel: String(localized: "Ghi tiếp"))
    }

    static func confirmQuitWhileRecording(_ recording: RecordingController) -> Bool {
        ask(
            title: String(localized: "Đang ghi hình. Thoát Hệ thống?"),
            detail: String(
                localized:
                    "Hệ thống đóng bản ghi trước khi thoát (tối đa 10 giây). Màn LED và hình gửi Zoom sẽ tắt.\n\n")
                + fileLines(recording),
            confirm: String(localized: "Dừng ghi và thoát"), cancel: String(localized: "Ở lại"))
    }

    private static func fileLines(_ recording: RecordingController) -> String {
        let name = recording.currentURL?.lastPathComponent ?? String(localized: "đang mở tệp")
        let elapsed = recording.startedAt.map { RecordingFormat.elapsed(Date().timeIntervalSince($0)) } ?? "0:00:00"
        return UIText.s("Tệp: %@\nĐã ghi: %@", "\(name)", "\(elapsed)")
    }

    private static func ask(title: String, detail: String, confirm: String, cancel: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: cancel)
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[0].hasDestructiveAction = true
        alert.buttons[1].keyEquivalent = "\r"
        return alert.runModal() == .alertFirstButtonReturn
    }
}
