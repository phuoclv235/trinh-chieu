import Foundation

// Tệp nguy hiểm: định dạng tệp (trường `actions` của trang, `entryActions` của mục chương trình, tệp
// `macros/<uuid>.json`; docs/dinh-dang-tep.md mục 14).

/// Sau khi tự sang trang hết giờ thì đi đâu (TD.4).
public enum AdvanceTarget: String, Sendable, Hashable, Codable, CaseIterable {
    /// Trang bật kế tiếp, như bấm Trang sau.
    case next
    /// Trang bật đầu tiên của mục đang chiếu: vòng lặp thông báo.
    case firstSlideOfItem
    /// Mục kế tiếp của chương trình (bỏ qua mục không lên màn được), dù cài đặt "Hết trang thì sang mục kế" đang tắt.
    /// Chỉ Hệ thống đặt, cho mục media "Sang mục kế khi phát hết" (T1.19 PR 3b); không có trong trình soạn trang.
    case nextItem
}

/// Một việc trang chiếu làm khi nó lên màn (TD.4). Danh sách đóng: không có lệnh điều hướng (`goLive`, `next`,
/// `previous`, `loadPlan`, `selectItem`), nên hành động không tạo được vòng lặp. Tự sang trang là hẹn giờ riêng.
/// Mã hoá JSON với khoá phân biệt `"type"`.
public enum SlideAction: Sendable, Hashable, Codable {
    case setLook(OutputTarget, lookID: UUID)
    case clearLayer(LayerKind)
    /// Ghim media vào nền hoặc lớp phủ (T1.17); `nil` bỏ ghim.
    case setLayerMedia(LayerKind, MediaID?)
    /// Phát ở lớp Âm thanh (T1.18).
    case playAudio(MediaID, loop: Bool)
    case stopAudio(fade: Double)
    /// Đồng hồ (TD.5).
    case setTimer(Int, TimerSetup)
    case startTimer(Int)
    case pauseTimer(Int)
    case resetTimer(Int)
    /// Chạy một Thao tác nhanh. Không có trong bước của Thao tác nhanh (không lồng nhau).
    case runMacro(UUID)
    /// Tự sang trang sau `after` giây (kẹp ``autoAdvanceRange``). Tối đa một cái mỗi trang; không có trong Thao tác
    /// nhanh. `onMediaEnd` (T1.19): sang trang khi video của trang phát hết; `after` thành trần chờ (không có tín
    /// hiệu thì tới `after` giây vẫn sang). JSON chỉ ghi `onMediaEnd` khi là `true`.
    case autoAdvance(after: Double, then: AdvanceTarget, onMediaEnd: Bool = false)
    /// Đưa nguồn vào (Zoom) lên lớp nền hoặc hạ xuống (TD.9). Thứ tự lớp giữ nguyên: trên nền, dưới chữ.
    case setInputLive(InputSourceID, Bool)
    /// Hiện hoặc ẩn phụ đề dịch trên một đầu ra (TD.9). Không bật, tắt phiên dịch (tốn tiền API).
    case setCaptionsVisible(OutputTarget, Bool)
    /// Hiện thông báo trên màn hình nhắc; `nil` xoá (TD.9).
    case setStageMessage(String?)
    /// Tắt hoặc mở tiếng media (TD.9).
    case setMediaMuted(Bool)
    /// Đặt khe Đồng hồ đếm ngược bằng thời lượng dự kiến của mục đang chiếu rồi chạy (TD.9). Mục không có thời lượng
    /// thì bỏ qua.
    case startItemCountdown(Int)
    /// Gửi một lệnh tới thiết bị ngoài (N11, ĐC14): máy chiếu PJLink, OSC cho bàn trộn hay bàn đèn, MIDI. Không đổi
    /// trạng thái trình chiếu; thiết bị không có trên máy này thì bỏ và ghi `failedActions`.
    case sendDeviceCommand(device: UUID, DeviceCommand)
    /// Chạy một Cảnh đèn (TL.8). `fade` giây; `nil` là theo thời gian mờ của chính cảnh. Không đổi trạng thái trình
    /// chiếu: đi qua ``LightingSink``; điều khiển đèn tắt thì bỏ im lặng.
    case runLightScene(UUID, fade: Double?)
    /// Nhả một Cảnh đèn chồng (TL.8). `fade` `nil` là theo cảnh. Trỏ tới Cảnh đèn nền thì ghi `failedActions`.
    case releaseLightScene(UUID, fade: Double?)
    /// Đưa khối đếm ngược của khe Đồng hồ `slot` lên LED (TB.5 PR 3); `nil` gỡ khối đang lên. `style` `nil` là kiểu
    /// máy đang chọn cho khe; kiểu không có trên máy này thì lõi bỏ hành động.
    case setLedCountdown(slot: Int?, style: UUID?)
    /// Bắt đầu ghi hình (TG.2). `maxMinutes` là trần của lần ghi do hành động này mở (kẹp ``recordingMinutesRange``);
    /// tới trần thì Hệ thống dừng sạch. Đang ghi thì không làm gì. Không đổi trạng thái trình chiếu: đi qua
    /// ``RecordingActionSink``; không chạy khi Tập dượt.
    case startRecording(maxMinutes: Int)
    /// Dừng bản ghi do hành động Bắt đầu ghi hình mở (TG.2). Không dừng bản ghi người điều khiển bấm tay.
    case stopRecording
    /// Đưa một trang của bài hát hay tài liệu trong Thư viện lên màn (TD.10), như bấm trang đó. Chỉ có trong bước Thao
    /// tác nhanh: hành động theo trang, theo mục bỏ bước này (không tạo vòng lặp). `runActions`: chạy cả hành động riêng
    /// của trang, trừ "Chạy Thao tác nhanh" (không lồng). Trang hay bài đã xoá thì ghi `failedActions`.
    case showSlide(document: UUID, slideID: UUID, runActions: Bool = true)

    /// Khoảng nhận của thời gian tự sang trang, giây.
    public static let autoAdvanceRange: ClosedRange<Double> = 1...3_600
    /// Thời gian mờ dần tối đa khi dừng nhạc, giây.
    public static let maxFade: Double = 30
    /// Khoảng nhận của thời gian mờ hành động đèn, giây; bằng `LightScene.fadeRange` của target `Lighting` (test ứng
    /// dụng so hai hằng vì hai target không thấy nhau).
    public static let lightFadeRange: ClosedRange<Double> = 0...300
    /// Khoảng nhận của trần ghi hình, phút (TG.2).
    public static let recordingMinutesRange: ClosedRange<Int> = 10...480
    /// Trần ghi hình khi tệp thiếu hoặc sai giá trị, phút.
    public static let defaultRecordingMinutes = 180

    /// Lệnh bộ điều khiển tương ứng. `runMacro`, `autoAdvance` do bộ điều khiển tự xử lý: `nil`.
    public func command() -> ShowCommand? {
        switch self {
        case .setLook(let target, let lookID):
            return .setLook(target, lookID: lookID)
        case .clearLayer(let layer):
            return .clearLayer(layer)
        case .setLayerMedia(let layer, let media):
            return .setLayerMedia(layer, media)
        case .playAudio(let media, let loop):
            return .playAudio(media, loop: loop)
        case .stopAudio(let fade):
            return .stopAudio(fade: fade)
        case .setTimer(let slot, let setup):
            return .setTimer(slot, setup)
        case .startTimer(let slot):
            return .startTimer(slot)
        case .pauseTimer(let slot):
            return .pauseTimer(slot)
        case .resetTimer(let slot):
            return .resetTimer(slot)
        case .setInputLive(let id, let enabled):
            return .setInputLive(id, enabled)
        case .setCaptionsVisible(let target, let visible):
            return .setCaptionsVisible(target, visible)
        case .setStageMessage(let text):
            return .setStageMessage(text)
        case .setMediaMuted(let enabled):
            return .setMediaMuted(enabled)
        case .setLedCountdown(let slot, let style):
            return .setLedCountdown(slot: slot, style: style)
        case .runMacro, .autoAdvance, .startItemCountdown, .sendDeviceCommand, .runLightScene, .releaseLightScene,
            .startRecording, .stopRecording, .showSlide:
            return nil
        }
    }

    /// Bản dùng được: thời gian tự sang trang và mờ dần kẹp vào khoảng nhận, thiết lập Đồng hồ kẹp như lệnh. `nil` khi
    /// giá trị không hữu hạn, khe Đồng hồ ngoài 1...4, hay ghim media vào lớp không phải nền hoặc lớp phủ: bỏ ngay khi
    /// đọc để không chiếm chỗ trong giới hạn 16 của việc dùng được. Lớp Clip nhận ghim từ TD.10 (Thao tác nhanh lưu từ
    /// đang chiếu).
    public var validated: SlideAction? {
        switch self {
        case .setTimer(let slot, let setup):
            guard TimerState.slots.contains(slot), let valid = setup.validated else {
                return nil
            }
            return .setTimer(slot, valid)
        case .startTimer(let slot), .pauseTimer(let slot), .resetTimer(let slot), .startItemCountdown(let slot):
            return TimerState.slots.contains(slot) ? self : nil
        case .setLedCountdown(let slot, let style):
            guard let slot else { return .setLedCountdown(slot: nil, style: nil) }
            return TimerState.slots.contains(slot) ? .setLedCountdown(slot: slot, style: style) : nil
        case .setStageMessage(let text):
            // Cắt như lệnh (``ShowState/maxStageMessage``); chuỗi rỗng là xoá thông báo.
            let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return .setStageMessage(trimmed.isEmpty ? nil : String(trimmed.prefix(ShowState.maxStageMessage)))
        case .setLayerMedia(let layer, _):
            return layer == .background || layer == .overlay || layer == .clip ? self : nil
        case .sendDeviceCommand(let device, let command):
            return command.validated.map { .sendDeviceCommand(device: device, $0) }
        case .runLightScene(let scene, let fade):
            return .runLightScene(scene, fade: Self.validatedLightFade(fade))
        case .releaseLightScene(let scene, let fade):
            return .releaseLightScene(scene, fade: Self.validatedLightFade(fade))
        case .autoAdvance(let after, let then, let onMediaEnd):
            guard after.isFinite else {
                return nil
            }
            let range = Self.autoAdvanceRange
            let seconds = min(max(after, range.lowerBound), range.upperBound)
            return .autoAdvance(after: seconds, then: then, onMediaEnd: onMediaEnd)
        case .stopAudio(let fade):
            guard fade.isFinite else {
                return nil
            }
            return .stopAudio(fade: min(max(fade, 0), Self.maxFade))
        case .startRecording(let minutes):
            return .startRecording(maxMinutes: Self.validatedRecordingMinutes(minutes))
        default:
            return self
        }
    }

    /// Thời gian mờ của hành động đèn: không hữu hạn là theo cảnh (`nil`); kẹp ``lightFadeRange``.
    static func validatedLightFade(_ fade: Double?) -> Double? {
        guard let fade, fade.isFinite else {
            return nil
        }
        return min(max(fade, lightFadeRange.lowerBound), lightFadeRange.upperBound)
    }

    /// Trần ghi hình dùng được: kẹp ``recordingMinutesRange``.
    static func validatedRecordingMinutes(_ minutes: Int) -> Int {
        min(max(minutes, recordingMinutesRange.lowerBound), recordingMinutesRange.upperBound)
    }

    /// Hành động ghi hình (TG.2): `true` là Bắt đầu, `false` là Dừng, `nil` là hành động khác.
    public var recordingMark: Bool? {
        switch self {
        case .startRecording: return true
        case .stopRecording: return false
        default: return nil
        }
    }

    /// Cảnh đèn mà hành động trỏ tới (`nil` khi không phải hành động đèn).
    public var lightSceneID: UUID? {
        switch self {
        case .runLightScene(let id, _), .releaseLightScene(let id, _):
            return id
        default:
            return nil
        }
    }

    var isAutoAdvance: Bool {
        if case .autoAdvance = self {
            return true
        }
        return false
    }

    var isMacro: Bool {
        if case .runMacro = self {
            return true
        }
        return false
    }

    /// Bước chỉ Thao tác nhanh có (TD.10): đưa trang lên.
    public var isMacroOnly: Bool {
        if case .showSlide = self {
            return true
        }
        return false
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case target
        case look
        case layer
        case media
        case loop
        case fade
        case slot
        case setup
        case macro
        case after
        case then
        case onMediaEnd
        case input
        case enabled
        case text
        case device
        case command
        case scene
        case style
        case maxMinutes
        case document
        case slide
        case runActions
    }

    private enum Kind: String, Codable {
        case setLook
        case clearLayer
        case setLayerMedia
        case playAudio
        case stopAudio
        case setTimer
        case startTimer
        case pauseTimer
        case resetTimer
        case runMacro
        case autoAdvance
        case setInputLive
        case setCaptionsVisible
        case setStageMessage
        case setMediaMuted
        case startItemCountdown
        case sendDeviceCommand
        case runLightScene
        case releaseLightScene
        case setLedCountdown
        case startRecording
        case stopRecording
        case showSlide
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .setLook:
            let target = try container.decode(OutputTarget.self, forKey: .target)
            self = .setLook(target, lookID: try container.decode(UUID.self, forKey: .look))
        case .clearLayer:
            self = .clearLayer(try container.decode(LayerKind.self, forKey: .layer))
        case .setLayerMedia:
            let layer = try container.decode(LayerKind.self, forKey: .layer)
            self = .setLayerMedia(layer, try container.decodeIfPresent(MediaID.self, forKey: .media))
        case .playAudio:
            let media = try container.decode(MediaID.self, forKey: .media)
            self = .playAudio(media, loop: try container.decodeIfPresent(Bool.self, forKey: .loop) ?? false)
        case .stopAudio:
            self = .stopAudio(fade: try container.decodeIfPresent(Double.self, forKey: .fade) ?? 0)
        case .setTimer:
            let slot = try container.decode(Int.self, forKey: .slot)
            self = .setTimer(slot, try container.decode(TimerSetup.self, forKey: .setup))
        case .startTimer:
            self = .startTimer(try container.decode(Int.self, forKey: .slot))
        case .pauseTimer:
            self = .pauseTimer(try container.decode(Int.self, forKey: .slot))
        case .resetTimer:
            self = .resetTimer(try container.decode(Int.self, forKey: .slot))
        case .runMacro:
            self = .runMacro(try container.decode(UUID.self, forKey: .macro))
        case .autoAdvance:
            let after = try container.decode(Double.self, forKey: .after)
            let then = try container.decodeIfPresent(AdvanceTarget.self, forKey: .then) ?? .next
            let onMediaEnd = (try? container.decodeIfPresent(Bool.self, forKey: .onMediaEnd)) ?? nil
            self = .autoAdvance(after: after, then: then, onMediaEnd: onMediaEnd ?? false)
        case .setInputLive:
            let id = try container.decode(InputSourceID.self, forKey: .input)
            self = .setInputLive(id, try container.decode(Bool.self, forKey: .enabled))
        case .setCaptionsVisible:
            let target = try container.decode(OutputTarget.self, forKey: .target)
            self = .setCaptionsVisible(target, try container.decode(Bool.self, forKey: .enabled))
        case .setStageMessage:
            self = .setStageMessage(try container.decodeIfPresent(String.self, forKey: .text))
        case .setMediaMuted:
            self = .setMediaMuted(try container.decode(Bool.self, forKey: .enabled))
        case .startItemCountdown:
            self = .startItemCountdown(try container.decode(Int.self, forKey: .slot))
        case .sendDeviceCommand:
            let device = try container.decode(UUID.self, forKey: .device)
            self = .sendDeviceCommand(device: device, try container.decode(DeviceCommand.self, forKey: .command))
        case .runLightScene:
            let scene = try container.decode(UUID.self, forKey: .scene)
            self = .runLightScene(scene, fade: try container.decodeIfPresent(Double.self, forKey: .fade))
        case .releaseLightScene:
            let scene = try container.decode(UUID.self, forKey: .scene)
            self = .releaseLightScene(scene, fade: try container.decodeIfPresent(Double.self, forKey: .fade))
        case .setLedCountdown:
            self = .setLedCountdown(
                slot: try container.decodeIfPresent(Int.self, forKey: .slot),
                style: try container.decodeIfPresent(UUID.self, forKey: .style))
        case .startRecording:
            // Khoan dung: thiếu, sai kiểu là trần mặc định; ngoài khoảng thì kẹp ở `validated`.
            let minutes = (try? container.decodeIfPresent(Int.self, forKey: .maxMinutes)) ?? nil
            self = .startRecording(maxMinutes: minutes ?? Self.defaultRecordingMinutes)
        case .stopRecording:
            self = .stopRecording
        case .showSlide:
            let document = try container.decode(UUID.self, forKey: .document)
            let slide = try container.decode(UUID.self, forKey: .slide)
            let runActions = (try? container.decodeIfPresent(Bool.self, forKey: .runActions)) ?? nil
            self = .showSlide(document: document, slideID: slide, runActions: runActions ?? true)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .setLook(let target, let lookID):
            try container.encode(Kind.setLook, forKey: .type)
            try container.encode(target, forKey: .target)
            try container.encode(lookID, forKey: .look)
        case .clearLayer(let layer):
            try container.encode(Kind.clearLayer, forKey: .type)
            try container.encode(layer, forKey: .layer)
        case .setLayerMedia(let layer, let media):
            try container.encode(Kind.setLayerMedia, forKey: .type)
            try container.encode(layer, forKey: .layer)
            try container.encodeIfPresent(media, forKey: .media)
        case .playAudio(let media, let loop):
            try container.encode(Kind.playAudio, forKey: .type)
            try container.encode(media, forKey: .media)
            try container.encode(loop, forKey: .loop)
        case .stopAudio(let fade):
            try container.encode(Kind.stopAudio, forKey: .type)
            try container.encode(fade, forKey: .fade)
        case .setTimer(let slot, let setup):
            try container.encode(Kind.setTimer, forKey: .type)
            try container.encode(slot, forKey: .slot)
            try container.encode(setup, forKey: .setup)
        case .startTimer(let slot):
            try container.encode(Kind.startTimer, forKey: .type)
            try container.encode(slot, forKey: .slot)
        case .pauseTimer(let slot):
            try container.encode(Kind.pauseTimer, forKey: .type)
            try container.encode(slot, forKey: .slot)
        case .resetTimer(let slot):
            try container.encode(Kind.resetTimer, forKey: .type)
            try container.encode(slot, forKey: .slot)
        case .runMacro(let id):
            try container.encode(Kind.runMacro, forKey: .type)
            try container.encode(id, forKey: .macro)
        case .autoAdvance(let after, let then, let onMediaEnd):
            try container.encode(Kind.autoAdvance, forKey: .type)
            try container.encode(after, forKey: .after)
            try container.encode(then, forKey: .then)
            if onMediaEnd {
                // Chỉ ghi khi bật: tệp có tự sang trang thường giữ y như trước T1.19.
                try container.encode(onMediaEnd, forKey: .onMediaEnd)
            }
        case .setInputLive(let id, let enabled):
            try container.encode(Kind.setInputLive, forKey: .type)
            try container.encode(id, forKey: .input)
            try container.encode(enabled, forKey: .enabled)
        case .setCaptionsVisible(let target, let visible):
            try container.encode(Kind.setCaptionsVisible, forKey: .type)
            try container.encode(target, forKey: .target)
            try container.encode(visible, forKey: .enabled)
        case .setStageMessage(let text):
            try container.encode(Kind.setStageMessage, forKey: .type)
            try container.encodeIfPresent(text, forKey: .text)
        case .setMediaMuted(let enabled):
            try container.encode(Kind.setMediaMuted, forKey: .type)
            try container.encode(enabled, forKey: .enabled)
        case .startItemCountdown(let slot):
            try container.encode(Kind.startItemCountdown, forKey: .type)
            try container.encode(slot, forKey: .slot)
        case .sendDeviceCommand(let device, let command):
            try container.encode(Kind.sendDeviceCommand, forKey: .type)
            try container.encode(device, forKey: .device)
            try container.encode(command, forKey: .command)
        case .runLightScene(let scene, let fade):
            try container.encode(Kind.runLightScene, forKey: .type)
            try container.encode(scene, forKey: .scene)
            try container.encodeIfPresent(fade, forKey: .fade)
        case .releaseLightScene(let scene, let fade):
            try container.encode(Kind.releaseLightScene, forKey: .type)
            try container.encode(scene, forKey: .scene)
            try container.encodeIfPresent(fade, forKey: .fade)
        case .setLedCountdown(let slot, let style):
            try container.encode(Kind.setLedCountdown, forKey: .type)
            try container.encodeIfPresent(slot, forKey: .slot)
            try container.encodeIfPresent(style, forKey: .style)
        case .startRecording(let minutes):
            try container.encode(Kind.startRecording, forKey: .type)
            try container.encode(minutes, forKey: .maxMinutes)
        case .stopRecording:
            try container.encode(Kind.stopRecording, forKey: .type)
        case .showSlide(let document, let slide, let runActions):
            try container.encode(Kind.showSlide, forKey: .type)
            try container.encode(document, forKey: .document)
            try container.encode(slide, forKey: .slide)
            // Chỉ ghi khi tắt: mặc định là chạy hành động của trang.
            if !runActions {
                try container.encode(false, forKey: .runActions)
            }
        }
    }
}

extension SlideAction {
    /// Tối đa hành động mỗi trang.
    public static let maxPerSlide = 16

    /// Danh sách hành động của trang như Hệ thống dùng: bỏ phần tử không dùng được, giữ một tự sang trang đầu tiên,
    /// cắt còn ``maxPerSlide``. `dropped` là số phần tử bị bỏ, để cảnh báo.
    public static func normalizedForSlide(_ actions: [SlideAction]) -> (actions: [SlideAction], dropped: Int) {
        var kept: [SlideAction] = []
        var hasAdvance = false
        for action in actions {
            guard let valid = action.validated, !valid.isMacroOnly else {
                continue
            }
            if valid.isAutoAdvance {
                guard !hasAdvance else {
                    continue
                }
                hasAdvance = true
            }
            kept.append(valid)
        }
        let capped = Array(kept.prefix(maxPerSlide))
        return (capped, actions.count - capped.count)
    }
}

extension SlideAction {
    /// Tối đa hành động mỗi mục chương trình (TD.9).
    public static let maxPerItem = 16

    /// Danh sách hành động khi vào mục như Hệ thống dùng (TD.9): bỏ phần tử không dùng được và tự sang trang (mục tự
    /// sang mục kế bằng `atPlannedStart`), cắt còn ``maxPerItem``. `dropped` là số phần tử bị bỏ.
    public static func normalizedForItem(_ actions: [SlideAction]) -> (actions: [SlideAction], dropped: Int) {
        let kept = actions.compactMap(\.validated).filter { !$0.isAutoAdvance && !$0.isMacroOnly }
        let capped = Array(kept.prefix(maxPerItem))
        return (capped, actions.count - capped.count)
    }
}

/// Phần tử hỏng hoặc loại lạ (bản Hệ thống mới hơn ghi) thì bỏ, phần còn lại vẫn đọc.
struct LossyAction: Decodable {
    var value: SlideAction?

    init(from decoder: any Decoder) throws {
        value = try? SlideAction(from: decoder)
    }
}

/// Thao tác nhanh (TD.4): chuỗi hành động có tên, dùng lại được ở hành động theo trang, Bảng lệnh, Bảng bấm nhanh.
/// Tệp `macros/<uuid>.json`. Bước không lồng Thao tác nhanh khác và không tự sang trang (bị bỏ khi đọc); được đưa một
/// trang lên (TD.10, ``SlideAction/showSlide(document:slideID:runActions:)``).
public struct Macro: Sendable, Hashable, Codable, Identifiable {
    /// Tối đa bước mỗi Thao tác nhanh.
    public static let maxSteps = 32

    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    public private(set) var steps: [SlideAction]

    public init(
        schemaVersion: Int = DocumentMigration.currentSchemaVersion, id: UUID = UUID(), name: String,
        steps: [SlideAction] = []
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.steps = Self.normalized(steps).steps
    }

    /// Đặt lại các bước (bỏ bước không cho phép, cắt còn ``maxSteps``). Trả số bước bị bỏ.
    @discardableResult
    public mutating func setSteps(_ steps: [SlideAction]) -> Int {
        let result = Self.normalized(steps)
        self.steps = result.steps
        return result.dropped
    }

    /// Bỏ `runMacro`, `autoAdvance`, bước không dùng được; cắt còn ``maxSteps``.
    public static func normalized(_ steps: [SlideAction]) -> (steps: [SlideAction], dropped: Int) {
        let allowed = steps.compactMap { $0.validated }.filter { !$0.isMacro && !$0.isAutoAdvance }
        let capped = Array(allowed.prefix(maxSteps))
        return (capped, steps.count - capped.count)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case name
        case steps
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Trường `steps` sai kiểu: Thao tác nhanh rỗng, vẫn đọc được tên để người dùng sửa.
        let raw = (try? container.decodeIfPresent([LossyAction].self, forKey: .steps)) ?? []
        self.init(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion),
            id: try container.decode(UUID.self, forKey: .id),
            name: (try? container.decodeIfPresent(String.self, forKey: .name)) ?? "",
            steps: raw.compactMap(\.value))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(steps, forKey: .steps)
    }
}
