import AppKit
import CoreModel
import Observation

/// Ô ghi phím của Cài đặt > Phím tắt (giai đoạn 5, K3): bắt một tổ hợp phím vật lý bằng bộ nghe phím cục bộ. Lúc
/// đang ghi, mọi phím Trực tiếp tạm ngưng (``isRecording``, `LiveKeyMonitor` đọc); `Esc` huỷ, `⌫` gỡ phím đang sửa.
@MainActor @Observable final class KeyRecorder {
    /// Đang ghi cho dòng nào; `replacing` là phím cũ khi bấm vào một phím để đổi (`nil` là gán thêm).
    struct Target: Equatable {
        var rowID: String
        var action: ControlAction
        var context: ControlContext
        var replacing: KeyChord?
    }

    enum Outcome: Equatable {
        case chord(KeyChord)
        /// `⌫`: gỡ phím đang sửa.
        case remove
        case cancel
    }

    /// Có ô ghi phím nào đang ghi (dùng chung cho mọi cửa sổ).
    private(set) static var isRecording = false

    private(set) var target: Target?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var onFinish: ((Target, Outcome) -> Void)?
    /// Cửa sổ đang ghi (cửa sổ Cài đặt). Phím của cửa sổ khác không bị nuốt, không bị gán (dò lỗi 25/12, E11).
    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var resignObserver: NSObjectProtocol?

    func start(_ target: Target, onFinish: @escaping (Target, Outcome) -> Void) {
        stop()
        self.target = target
        self.onFinish = onFinish
        Self.isRecording = true
        let window = NSApp.keyWindow
        self.window = window
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let flags = event.modifierFlags
            let windowNumber = event.windowNumber
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                // Phím của cửa sổ khác (sang màn Trực tiếp giữa chừng): thôi ghi, để phím chạy như thường.
                if let recording = self.window, windowNumber != recording.windowNumber {
                    self.cancel()
                    return false
                }
                self.receive(keyCode: keyCode, flags: flags)
                return true
            }
            return consumed ? nil : event
        }
        if let window {
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.cancel() }
            }
        }
    }

    func cancel() {
        finish(.cancel)
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
        resignObserver = nil
        window = nil
        target = nil
        onFinish = nil
        Self.isRecording = false
    }

    private func receive(keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        let modifiers = LiveKeyMap.keyModifiers(flags.intersection([.command, .option, .control, .shift]))
        switch Self.outcome(keyCode: keyCode, modifiers: modifiers) {
        case .chord(let chord): finish(.chord(chord))
        case .remove: finish(.remove)
        case .cancel: finish(.cancel)
        }
    }

    /// Phím ghi được: `Esc` trơn là huỷ, `⌫` trơn là gỡ; còn lại là tổ hợp (kể cả `⇧⌫`, `⌥Esc`).
    nonisolated static func outcome(keyCode: UInt16, modifiers: KeyModifiers) -> Outcome {
        if modifiers.isEmpty, keyCode == KeyCode.escape { return .cancel }
        if modifiers.isEmpty, keyCode == KeyCode.backspace { return .remove }
        return .chord(KeyChord(keyCode, modifiers))
    }

    private func finish(_ outcome: Outcome) {
        guard let target, let onFinish else {
            stop()
            return
        }
        stop()
        onFinish(target, outcome)
    }
}
