import CoreModel
import Foundation

/// Hành động theo trang đọc bằng lời (TD.4 PR 2): một câu tiếng Việt cho mỗi hành động, dùng ở dấu trên thẻ trang
/// (di chuột lên), ở mục "Hành động" của trình soạn và ở Bảng lệnh. Thứ hành động trỏ tới mà không còn thì câu báo
/// "sẽ bỏ qua" (bộ điều khiển bỏ qua đúng hành động đó, các hành động khác vẫn chạy).
@MainActor enum SlideActionText {
    struct Line: Equatable {
        var text: String
        var icon: String
        /// Thứ được trỏ tới không còn: sẽ bỏ qua.
        var isMissing = false
        /// Hành động còn đó nhưng không chạy trên máy này (điều khiển đèn đang tắt, TL.8 mục 7): chữ mờ, không cảnh báo.
        var isDimmed = false
    }

    static func line(_ action: SlideAction, environment: AppEnvironment) -> Line {
        switch action {
        case .setLook(let target, let lookID):
            let name = environment.availableLooks(for: target).first { $0.id == lookID }?.name
            guard let name else {
                return Line(
                    text: "Đổi Cảnh đầu ra của \(outputName(target)): cảnh không còn, sẽ bỏ qua",
                    icon: "rectangle.3.group", isMissing: true)
            }
            return Line(text: "Đổi Cảnh đầu ra của \(outputName(target)) thành “\(name)”", icon: "rectangle.3.group")
        case .clearLayer(let layer):
            return Line(text: "Xoá \(layerName(layer))", icon: "eraser")
        case .setLayerMedia(let layer, let media):
            guard let media else {
                return Line(text: "Bỏ ghim \(layerName(layer))", icon: "pin.slash")
            }
            let verb =
                switch layer {
                case .background: String(localized: "Đổi nền thành")
                case .clip: String(localized: "Đổi lớp Clip/Ảnh thành")
                default: String(localized: "Đổi lớp phủ thành")
                }
            guard let name = environment.library?.media[media]?.originalName else {
                return Line(text: "\(verb) media đã xoá: sẽ bỏ qua", icon: "photo", isMissing: true)
            }
            return Line(text: "\(verb) “\(name)”", icon: "photo")
        case .playAudio(let media, let loop):
            guard let name = environment.library?.media[media]?.originalName else {
                return Line(
                    text: String(localized: "Phát nhạc đã xoá: sẽ bỏ qua"), icon: "speaker.wave.2", isMissing: true)
            }
            return Line(text: "Phát nhạc “\(name)”" + (loop ? String(localized: " (lặp)") : ""), icon: "speaker.wave.2")
        case .stopAudio(let fade):
            let tail = fade > 0 ? ", mờ dần \(Int(fade.rounded())) giây" : ""
            return Line(text: "Dừng nhạc\(tail)", icon: "speaker.slash")
        case .setTimer(let slot, let setup):
            return Line(text: "Đặt \(TimerNames.title(slot)): \(setupText(setup))", icon: "stopwatch")
        case .startTimer(let slot):
            return Line(text: "Chạy \(TimerNames.title(slot))", icon: "stopwatch")
        case .pauseTimer(let slot):
            return Line(text: "Dừng \(TimerNames.title(slot))", icon: "stopwatch")
        case .resetTimer(let slot):
            return Line(text: "Đặt lại \(TimerNames.title(slot))", icon: "stopwatch")
        case .runMacro(let id):
            guard let name = environment.library?.macros[id]?.name else {
                return Line(
                    text: String(localized: "Chạy Thao tác nhanh đã xoá: sẽ bỏ qua"), icon: "bolt", isMissing: true)
            }
            return Line(text: "Chạy Thao tác nhanh “\(name)”", icon: "bolt")
        case .autoAdvance(let after, let then, let onMediaEnd):
            let target = then == .next ? "" : ", về trang đầu của mục"
            let seconds = Int(after.rounded())
            if onMediaEnd {
                return Line(text: "Tự sang trang khi video hết (chậm nhất \(seconds) giây)\(target)", icon: "timer")
            }
            return Line(text: "Tự sang trang sau \(seconds) giây\(target)", icon: "timer")
        case .setInputLive(let id, let enabled):
            let name = id == .zoomWindow ? "Zoom" : "nguồn “\(id.rawValue)”"
            return Line(text: enabled ? "Đưa \(name) lên Màn LED" : "Hạ \(name) khỏi Màn LED", icon: "video")
        case .setCaptionsVisible(let target, let visible):
            return Line(
                text: "\(visible ? "Hiện" : "Ẩn") phụ đề dịch trên \(outputName(target))", icon: "captions.bubble")
        case .setStageMessage(let text):
            guard let text else {
                return Line(text: String(localized: "Xoá thông báo trên màn hình nhắc"), icon: "text.bubble")
            }
            return Line(text: "Thông báo trên màn hình nhắc: “\(text)”", icon: "text.bubble")
        case .setMediaMuted(let muted):
            return Line(
                text: muted ? String(localized: "Tắt tiếng media") : String(localized: "Mở tiếng media"),
                icon: muted ? "speaker.slash" : "speaker")
        case .startItemCountdown(let slot):
            return Line(text: "Đếm ngược \(TimerNames.title(slot)) bằng thời lượng dự kiến của mục", icon: "stopwatch")
        case .sendDeviceCommand(let id, let command):
            let device = environment.settings.value.externalDevices.first { $0.id == id }
            let usable = device?.link.accepts(command) == true
            return Line(
                text: ExternalDeviceText.actionLine(command, deviceName: usable ? device?.name : nil),
                icon: "antenna.radiowaves.left.and.right", isMissing: !usable)
        case .setLedCountdown(let slot, let style):
            guard let slot else {
                return Line(text: String(localized: "Gỡ đếm ngược khỏi LED"), icon: "stopwatch")
            }
            let library = environment.settings.value.countdown
            if let style, library.style(style) == nil {
                return Line(
                    text: "Đếm ngược \(TimerNames.title(slot)) lên LED: kiểu không còn trên máy này, sẽ bỏ qua",
                    icon: "stopwatch", isMissing: true)
            }
            let name = style.flatMap(library.style)?.name ?? library.style(forSlot: slot).name
            return Line(text: "Đếm ngược \(TimerNames.title(slot)) lên LED, kiểu “\(name)”", icon: "stopwatch")
        case .runLightScene(let id, let fade), .releaseLightScene(let id, let fade):
            return lightLine(action, sceneID: id, fade: fade, directory: environment.lighting.sceneDirectory)
        case .startRecording, .stopRecording:
            return recordingLine(action)
        }
    }

    /// Dòng của hành động ghi hình (TG.2, mẫu `design/recording.html` trạng thái "actions"). Trần phút hiện ở ô riêng
    /// cạnh dòng (``RecordingMinutesAccessory``).
    static func recordingLine(_ action: SlideAction) -> Line {
        guard case .startRecording = action else {
            return Line(text: String(localized: "Dừng ghi hình"), icon: "stop.circle")
        }
        return Line(text: String(localized: "Bắt đầu ghi hình"), icon: "record.circle")
    }

    /// Dòng của hành động đèn (TL.8 mục 6.2).
    static func lightLine(_ action: SlideAction, sceneID: UUID, fade: Double?, directory: LightSceneDirectory) -> Line {
        guard directory.isAvailable else {
            return Line(
                text: String(localized: "Đèn: Cảnh đèn (điều khiển đèn đang tắt)"), icon: "lightbulb", isDimmed: true)
        }
        guard let scene = directory.scene(sceneID) else {
            return Line(text: String(localized: "Đèn: Cảnh đèn đã xoá"), icon: "lightbulb", isMissing: true)
        }
        var text: String
        if case .releaseLightScene = action {
            text = "Đèn: nhả Cảnh “\(scene.name)”"
        } else {
            text = "Đèn: chạy Cảnh “\(scene.name)”"
        }
        if let fade, fade.isFinite {
            let seconds = fade.rounded() == fade ? String(Int(fade)) : String(format: "%.1f", fade)
            text += " · mờ \(seconds) giây"
        }
        return Line(text: text, icon: "lightbulb")
    }

    /// Câu đọc của hành động đèn ở dấu trên dòng mục và ô "Sắp đổi" (TL.8 mục 7.4, 7.5): "Đèn sang Cảnh …", "Bật đèn
    /// chồng …", "Nhả đèn chồng …". Công tắc Đèn tắt: `nil` (không hiện gì).
    static func lightEntryLine(_ action: SlideAction, directory: LightSceneDirectory) -> Line? {
        guard directory.isAvailable else { return nil }
        let id: UUID
        let release: Bool
        switch action {
        case .runLightScene(let scene, _): (id, release) = (scene, false)
        case .releaseLightScene(let scene, _): (id, release) = (scene, true)
        default: return nil
        }
        guard let scene = directory.scene(id) else {
            return Line(text: String(localized: "Cảnh đèn đã xoá: sẽ bỏ qua"), icon: "lightbulb", isMissing: true)
        }
        let text =
            release
            ? "Nhả đèn chồng \(scene.name)"
            : scene.isOverlay ? "Bật đèn chồng \(scene.name)" : "Đèn sang Cảnh \(scene.name)"
        return Line(text: text, icon: "lightbulb")
    }

    /// Các dòng của một trang, để hiện khi di chuột lên dấu trên thẻ.
    static func tooltip(_ actions: [SlideAction], environment: AppEnvironment) -> String {
        ([String(localized: "KHI TRANG NÀY LÊN MÀN")] + actions.map { "• " + line($0, environment: environment).text })
            .joined(separator: "\n")
    }

    static func outputName(_ target: OutputTarget) -> String {
        switch target {
        case .program: return String(localized: "Màn LED")
        case .stage: return String(localized: "màn hình nhắc")
        case .broadcast: return String(localized: "cửa sổ phát")
        }
    }

    static func layerName(_ layer: LayerKind) -> String {
        switch layer {
        case .background: return String(localized: "lớp Nền")
        case .slide: return String(localized: "chữ")
        case .zoom: return String(localized: "lớp Zoom")
        case .clip: return String(localized: "lớp Clip/Ảnh")
        case .overlay: return String(localized: "lớp phủ")
        case .message: return String(localized: "thông báo")
        case .mask: return String(localized: "mặt nạ")
        }
    }

    static func setupText(_ setup: TimerSetup) -> String {
        switch setup {
        case .countdown(let duration): return "đếm ngược \(DynamicText.duration(duration, roundingUp: true))"
        case .countdownTo(let hour, let minute): return String(format: "đếm ngược tới %02ld:%02ld", hour, minute)
        case .countUp: return String(localized: "đếm lên")
        }
    }
}
