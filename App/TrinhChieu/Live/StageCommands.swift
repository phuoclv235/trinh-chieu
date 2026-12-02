import AppKit
import CoreModel
import SwiftUI

/// Menu "Đồng hồ": đếm ngược lớn và thông báo một dòng trên màn hình nhắc. Cả hai chỉ lên màn hình nhắc, không bao
/// giờ lên LED hay cửa sổ phát.
struct StageCommands: Commands {
    let environment: AppEnvironment

    var body: some Commands {
        CommandMenu("Đồng hồ") {
            let timer = environment.show?.state.timers[StageLayout.countdownSlot]
            Button("Đặt đếm ngược…") { environment.askCountdown() }
            Button(timer?.isRunning == true ? "Tạm dừng đếm ngược" : "Bắt đầu đếm ngược") {
                environment.toggleCountdown()
            }
            .keyboardShortcut("t", modifiers: [.command, .control])
            Button("Đặt lại đếm ngược") { environment.send(.resetTimer(StageLayout.countdownSlot)) }
                .disabled(timer == nil)
            Divider()
            Button("Gửi thông báo lên màn hình nhắc…") { environment.askStageMessage() }
                .keyboardShortcut("m", modifiers: [.command, .control])
            Button("Xoá thông báo") { environment.send(.setStageMessage(nil)) }
                .disabled(environment.show?.state.stageMessage == nil)
            if let message = environment.show?.state.stageMessage {
                Text(verbatim: "Đang hiện: \(message)")
            }
        }
    }
}

/// Đọc thời lượng đếm ngược người trực gõ.
enum CountdownInput {
    /// "5" là 5 phút, "5:30" hay "5.30" là 5 phút 30 giây, "90s" là 90 giây. `nil` khi không đọc được hoặc ngoài
    /// 1 giây đến 24 giờ.
    static func seconds(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).lowercased()
        var value: Double?
        if trimmed.hasSuffix("s"), let seconds = Int(trimmed.dropLast().trimmingCharacters(in: .whitespaces)) {
            value = Double(seconds)
        } else {
            let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false).flatMap {
                $0.split(separator: ".", omittingEmptySubsequences: false)
            }
            let numbers = parts.map { Int($0.trimmingCharacters(in: .whitespaces)) }
            switch numbers.count {
            case 1:
                value = numbers[0].map { Double($0) * 60 }
            case 2:
                if let minutes = numbers[0], let seconds = numbers[1], (0..<60).contains(seconds) {
                    value = Double(minutes * 60 + seconds)
                }
            default:
                value = nil
            }
        }
        guard let value, TimerSetup.durationRange.contains(value) else { return nil }
        return value
    }

    /// "05:00".
    static func text(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

extension AppEnvironment {
    private static let lastCountdownKey = "stage.countdown.last"

    /// Hộp nhập phút giây. Gắn vào cửa sổ chính (không chặn luồng chính nên đầu ra vẫn chạy).
    func askCountdown() {
        let stored = UserDefaults.standard.double(forKey: Self.lastCountdownKey)
        let alert = NSAlert()
        alert.messageText = "Đếm ngược trên màn hình nhắc"
        alert.informativeText =
            "Gõ phút hoặc phút:giây, ví dụ 5 hay 4:30. Dưới 2 phút chữ chuyển vàng, hết giờ chuyển đỏ và đếm âm."
        alert.addButton(withTitle: "Bắt đầu")
        alert.addButton(withTitle: "Chỉ đặt")
        alert.addButton(withTitle: "Huỷ")
        let field = NSTextField(string: CountdownInput.text(stored > 0 ? stored : 300))
        field.frame = NSRect(x: 0, y: 0, width: 200, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        present(alert) { [weak self] response in
            guard let self, response != .alertThirdButtonReturn else { return }
            guard let seconds = CountdownInput.seconds(field.stringValue) else {
                NSSound.beep()
                return
            }
            UserDefaults.standard.set(seconds, forKey: Self.lastCountdownKey)
            self.send(.setTimer(StageLayout.countdownSlot, .countdown(duration: seconds)))
            if response == .alertFirstButtonReturn {
                self.send(.startTimer(StageLayout.countdownSlot))
            }
        }
    }

    /// Đang chạy thì tạm dừng; đã đặt thì chạy; chưa đặt thì hỏi.
    func toggleCountdown() {
        let slot = StageLayout.countdownSlot
        guard let timer = show?.state.timers[slot], timer.countsDown else {
            askCountdown()
            return
        }
        send(timer.isRunning ? .pauseTimer(slot) : .startTimer(slot))
    }

    /// Ô gõ một dòng, nút Gửi và Xoá.
    func askStageMessage() {
        let alert = NSAlert()
        alert.messageText = "Thông báo lên màn hình nhắc"
        alert.informativeText = "Chỉ hiện trên màn hình nhắc, không lên LED hay Zoom."
        alert.addButton(withTitle: "Gửi")
        alert.addButton(withTitle: "Xoá")
        alert.addButton(withTitle: "Huỷ")
        let field = NSTextField(string: show?.state.stageMessage ?? "")
        field.placeholderString = "Ví dụ: Còn 5 phút"
        field.frame = NSRect(x: 0, y: 0, width: 420, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        present(alert) { [weak self] response in
            switch response {
            case .alertFirstButtonReturn: self?.send(.setStageMessage(field.stringValue))
            case .alertSecondButtonReturn: self?.send(.setStageMessage(nil))
            default: break
            }
        }
    }

    private func present(_ alert: NSAlert, completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void) {
        if let window = NSApp.keyWindow ?? NSApp.mainWindow, window.attachedSheet == nil {
            alert.beginSheetModal(for: window) { response in
                MainActor.assumeIsolated { completion(response) }
            }
        } else {
            completion(alert.runModal())
        }
    }
}
