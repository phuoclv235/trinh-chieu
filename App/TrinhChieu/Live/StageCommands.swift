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
            Button(
                environment.show?.state.stageMessageFlashStart == nil
                    ? String(localized: "Nhấp nháy thông báo") : String(localized: "Dừng nhấp nháy thông báo")
            ) { environment.toggleStageMessageFlash() }
            .keyboardShortcut("m", modifiers: [.command, .control, .shift])
            .disabled(environment.show?.state.stageMessage == nil)
            Button("Xoá thông báo") { environment.send(.setStageMessage(nil)) }
                .disabled(environment.show?.state.stageMessage == nil)
            if let message = environment.show?.state.stageMessage {
                Text(verbatim: UIText.s("Đang hiện: %@", "\(message)"))
            }
            Divider()
            Button("Chữ màn hình nhắc to hơn") { environment.adjustStageText(by: 0.1) }
                .keyboardShortcut("=", modifiers: [.command, .control])
            Button("Chữ màn hình nhắc nhỏ hơn") { environment.adjustStageText(by: -0.1) }
                .keyboardShortcut("-", modifiers: [.command, .control])
            Button("Cỡ chữ màn hình nhắc mặc định") { environment.adjustStageText(by: nil) }
                .keyboardShortcut("0", modifiers: [.command, .control])
            Text(verbatim: UIText.s("Cỡ chữ: %@%%", "\(Int((AppEnvironment.storedStageTextScale * 100).rounded()))"))
            Divider()
            Button(StageInputTitles.toggle(environment.show?.state.stageInput ?? .off)) {
                Task { await environment.cycleStageZoom() }
            }
            .keyboardShortcut("z", modifiers: [.command, .control])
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
                    // Tính bằng Double: số phút rất lớn (gõ nhầm) không tràn Int làm văng app (G39).
                    value = Double(minutes) * 60 + Double(seconds)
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
        // Giá trị cũ đọc từ cài đặt có thể hỏng: kẹp trước khi đổi sang Int (G39).
        let safe = seconds.isFinite ? min(max(seconds, 0), TimerSetup.durationRange.upperBound) : 0
        let total = Int(safe.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

/// Chữ của công tắc hình Zoom.
enum StageInputTitles {
    static func toggle(_ mode: StageInputMode) -> String {
        switch mode {
        case .off: String(localized: "Hình Zoom trên màn hình nhắc: Tắt (bấm: khung góc)")
        case .corner: String(localized: "Hình Zoom trên màn hình nhắc: Khung góc (bấm: cạnh chữ)")
        case .side: String(localized: "Hình Zoom trên màn hình nhắc: Cạnh chữ (bấm: toàn màn)")
        case .full: String(localized: "Hình Zoom trên màn hình nhắc: Toàn màn (bấm: tắt)")
        }
    }
}

extension AppEnvironment {
    /// Khoá cài đặt máy; Xuất / Nhập cấu hình (TC.1) cũng đọc, ghi hai khoá này.
    static let lastCountdownKey = "stage.countdown.last"
    static let stageTextScaleKey = "stage.textScale"
    /// Tuỳ chỉnh khối của màn hình nhắc (``StageDisplayOptions``, JSON), Cài đặt › Màn hình nhắc.
    static let stageDisplayKey = "stage.display"

    /// Tuỳ chỉnh khối máy này nhớ; chưa có hoặc hỏng thì mặc định.
    static var storedStageDisplay: StageDisplayOptions {
        guard let data = UserDefaults.standard.data(forKey: stageDisplayKey),
            let value = try? JSONDecoder().decode(StageDisplayOptions.self, from: data)
        else {
            return StageDisplayOptions()
        }
        return value
    }

    /// Lưu tuỳ chỉnh khối của màn hình nhắc; có hiệu lực ngay trên màn nhắc và bản xem trước.
    func setStageDisplay(_ options: StageDisplayOptions) {
        if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: Self.stageDisplayKey)
        }
        show?.updateSettings(showSettings)
        show?.tick()
    }

    /// Đặt cỡ chữ trang (thanh "Chữ trang" ở Cài đặt › Màn hình nhắc), cùng giá trị với ⌃⌘+, ⌃⌘−.
    func setStageTextScale(_ value: Double) {
        let range = ShowSettings.stageTextScaleRange
        let next = value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : 1
        UserDefaults.standard.set((next * 20).rounded() / 20, forKey: Self.stageTextScaleKey)
        show?.updateSettings(showSettings)
        show?.tick()
    }

    /// Cỡ chữ màn hình nhắc máy này nhớ, mặc định 1.
    static var storedStageTextScale: Double {
        let value = UserDefaults.standard.double(forKey: stageTextScaleKey)
        return value > 0 ? value : 1
    }

    /// Tăng, giảm cỡ chữ trang trên màn hình nhắc (`nil`: về mặc định). Có hiệu lực ngay, nhớ cho lần sau.
    func adjustStageText(by step: Double?) {
        let range = ShowSettings.stageTextScaleRange
        let next = step.map { min(max(Self.storedStageTextScale + $0, range.lowerBound), range.upperBound) } ?? 1
        UserDefaults.standard.set((next * 10).rounded() / 10, forKey: Self.stageTextScaleKey)
        show?.updateSettings(showSettings)
        show?.tick()
    }

    /// Xoay vòng Tắt, Khung góc, Toàn màn. Đã vào phòng bằng Cầu nối thì hiện Sân khấu Zoom (như F5, cùng bố cục
    /// với ô Zoom); chưa thì chuẩn bị nguồn chụp cửa sổ Zoom như F5 (cùng lần chụp).
    func cycleStageZoom() async {
        let next = (show?.state.stageInput ?? .off).next
        if next != .off {
            if zoomMeeting.isInMeeting {
                let feed = InputSourceID.zoomFeed(zoomMeeting.stage.isAvailable ? .stage : .speaker)
                content?.inputs[.zoomFeed(.stage)] = nil
                content?.inputs[.zoomFeed(.speaker)] = nil
                content?.inputs[feed] = InputRef(id: feed)
            } else {
                guard await zoomSource.prepare() else { return }
                // Phòng đã rời: bỏ ref của Cầu nối để màn nhắc quay về hình chụp cửa sổ.
                content?.inputs[.zoomFeed(.stage)] = nil
                content?.inputs[.zoomFeed(.speaker)] = nil
                content?.inputs[.zoomWindow] = zoomSource.inputRef
            }
        }
        send(.setStageInput(next))
    }

    /// Hộp nhập phút giây. Gắn vào cửa sổ chính (không chặn luồng chính nên đầu ra vẫn chạy).
    func askCountdown() {
        let stored = UserDefaults.standard.double(forKey: Self.lastCountdownKey)
        let alert = NSAlert()
        alert.messageText = String(localized: "Đếm ngược trên màn hình nhắc")
        alert.informativeText =
            String(
                localized:
                    "Gõ phút hoặc phút:giây, ví dụ 5 hay 4:30. Dưới 2 phút chữ chuyển vàng, hết giờ chuyển đỏ và đếm âm."
            )
        alert.addButton(withTitle: String(localized: "Bắt đầu"))
        alert.addButton(withTitle: String(localized: "Chỉ đặt"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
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

    /// Nhấp nháy lời nhắn đang hiện (10 giây rồi đứng yên); đang chớp thì dừng. Chỉ màn hình nhắc chớp.
    func toggleStageMessageFlash() {
        guard let state = show?.state, state.stageMessage != nil else { return }
        send(.flashStageMessage(state.stageMessageFlashStart == nil))
    }

    /// Gửi lời nhắn rồi nhấp nháy ngay (⌥↩ ở ô lời nhắn).
    func sendStageMessageFlashing(_ text: String) {
        guard send(.setStageMessage(text)) == .applied, show?.state.stageMessage != nil else { return }
        send(.flashStageMessage(true))
    }

    /// Ô gõ một dòng, nút Gửi và Xoá.
    func askStageMessage() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Thông báo lên màn hình nhắc")
        alert.informativeText = String(localized: "Chỉ hiện trên màn hình nhắc, không lên LED hay Zoom.")
        alert.addButton(withTitle: String(localized: "Gửi"))
        alert.addButton(withTitle: String(localized: "Xoá"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        let field = NSTextField(string: show?.state.stageMessage ?? "")
        field.placeholderString = String(localized: "Ví dụ: Còn 5 phút")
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

    /// Hiện hộp thoại gắn vào cửa sổ chính (không chặn vòng dựng hình); không có cửa sổ thì hiện riêng.
    func present(_ alert: NSAlert, completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void) {
        if let window = NSApp.keyWindow ?? NSApp.mainWindow, window.attachedSheet == nil {
            alert.beginSheetModal(for: window) { response in
                MainActor.assumeIsolated { completion(response) }
            }
        } else {
            completion(alert.runModal())
        }
    }
}
