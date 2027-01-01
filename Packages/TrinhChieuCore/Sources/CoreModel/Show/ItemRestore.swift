import Foundation

/// Một thứ mà hành động khi vào mục (TD.9) đổi được và trả lại được khi rời mục. Nhạc của mục mờ dần theo đường riêng
/// (T1.18); Đồng hồ không trả.
public enum ItemRestoreKey: Sendable, Hashable, Codable {
    /// Cảnh đầu ra của một đầu ra.
    case look(OutputTarget)
    /// Media ghim ở lớp Nền, Clip hoặc Lớp phủ.
    case layerMedia(LayerKind)
    /// Nguồn vào (Zoom) đang ghim ở lớp Zoom (T1.25).
    case input
    /// Phụ đề dịch hiện trên một đầu ra.
    case captions(OutputTarget)
    /// Thông báo trên màn hình nhắc.
    case stageMessage
    /// Tiếng media đang tắt.
    case mediaMuted
    /// Khối đếm ngược trên LED (TB.5 PR 3).
    case ledCountdown
    /// Lớp Zoom đang là Dải Zoom (TB.6) hay toàn màn (L2): trả lại nguồn vào thôi thì dải thành Sân khấu toàn màn.
    case zoomRibbon
    /// Nguồn vào ghim ở Nền hoặc Lớp phủ (T1.27, L2): hành động đưa nguồn lên lớp Zoom gỡ nó khỏi lớp đó.
    case layerInput(LayerKind)

    /// Lớp hình nhận nguồn vào ngoài lớp Zoom.
    static let inputLayers: [LayerKind] = [.background, .overlay]

    /// Mọi khoá, theo thứ tự ghi và trả lại: Cảnh, media từng lớp, nguồn vào (lớp Zoom, dải, Nền, Lớp phủ), phụ đề,
    /// thông báo, tiếng. Nguồn vào ở lớp Zoom trả trước để Dải và nguồn ở Nền, Lớp phủ trả sau thắng.
    public static let all: [ItemRestoreKey] =
        OutputTarget.allCases.map { .look($0) } + LayerKind.pinnable.map { .layerMedia($0) } + [.input, .zoomRibbon]
        + inputLayers.map { .layerInput($0) } + OutputTarget.allCases.map { .captions($0) }
        + [.stageMessage, .mediaMuted, .ledCountdown]
}

/// Giá trị của một ``ItemRestoreKey``.
public enum ItemRestoreValue: Sendable, Hashable, Codable {
    /// Cảnh đầu ra; `nil` là bố cục mặc định của đầu ra.
    case look(UUID?)
    /// Media ghim; `nil` là lớp không ghim media.
    case media(MediaID?)
    /// Nguồn vào ghim; `nil` là không ghim.
    case input(InputSourceID?)
    case flag(Bool)
    case text(String?)
    /// Khối đếm ngược: khe và kiểu; `slot` `nil` là không có khối. Không tính dòng chữ khi hết giờ (Hệ thống tự đổi).
    case countdown(slot: Int?, style: UUID?)
}

/// Bản ghi trả lại khi rời mục (TD.9): những gì lúc vào mục đã đổi, giá trị trước và giá trị mục đặt. Rời mục thì chỉ
/// trả thứ còn đúng giá trị mục đặt: người trực đã tự tay đổi thì tay người thắng máy. Nằm trong ``ShowState`` để mở
/// lại sau crash (TR.2) vẫn trả lại được; khôi phục không chạy lại hành động.
public struct ItemRestore: Sendable, Equatable, Codable {
    public struct Change: Sendable, Equatable, Codable {
        public var key: ItemRestoreKey
        public var before: ItemRestoreValue
        public var after: ItemRestoreValue

        public init(key: ItemRestoreKey, before: ItemRestoreValue, after: ItemRestoreValue) {
            self.key = key
            self.before = before
            self.after = after
        }
    }

    public var planID: UUID
    public var itemID: UUID
    public var changes: [Change]
    /// Đèn mục đã đổi (TL.8 mục 5.4); `nil` khi mục không có hành động đèn. Thiếu trong sổ cũ là `nil`.
    public var light: LightRestore?

    public init(planID: UUID, itemID: UUID, changes: [Change], light: LightRestore? = nil) {
        self.planID = planID
        self.itemID = itemID
        self.changes = changes
        self.light = light
    }
}

/// Đèn lúc vào mục và thứ mục đã bật (TL.8 mục 5.4). Trạng thái đèn không nằm trong ``ShowState`` nên không dùng phép
/// so ``ItemRestoreKey``: rời mục thì hỏi ``LightingSink`` đèn đang sáng rồi mới trả.
public struct LightRestore: Sendable, Equatable, Codable {
    /// Cảnh đèn nền lúc vào mục; `nil` là chưa có cảnh nền (rời mục thì giữ nguyên, không đưa hội trường về tối).
    public var baseBefore: UUID?
    /// Cảnh đèn nền mục đã đặt; `nil` là mục không đặt nền.
    public var baseSet: UUID?
    /// Cảnh đèn chồng mục đã bật mà trước đó chưa chạy.
    public var overlaysStarted: [UUID]

    public init(baseBefore: UUID?, baseSet: UUID?, overlaysStarted: [UUID]) {
        self.baseBefore = baseBefore
        self.baseSet = baseSet
        self.overlaysStarted = overlaysStarted
    }
}

extension ShowState {
    /// Giá trị hiện tại của một khoá trả lại (TD.9).
    public func restoreValue(_ key: ItemRestoreKey) -> ItemRestoreValue {
        switch key {
        case .look(let target):
            return .look(looks[target])
        case .layerMedia(let layer):
            return .media(pinnedMedia(layer))
        case .input:
            return .input(pinnedInput?.id)
        case .captions(let target):
            return .flag(captions.visible.contains(target))
        case .stageMessage:
            return .text(stageMessage)
        case .mediaMuted:
            return .flag(mediaMuted)
        case .ledCountdown:
            return .countdown(slot: ledCountdown?.slot, style: ledCountdown?.styleID)
        case .zoomRibbon:
            return .flag(zoomRibbon)
        case .layerInput(let layer):
            if case .input(let ref)? = layers[layer] { return .input(ref.id) }
            return .input(nil)
        }
    }

    /// Giá trị của mọi khoá trả lại.
    func restoreValues() -> [ItemRestoreKey: ItemRestoreValue] {
        Dictionary(ItemRestoreKey.all.map { ($0, restoreValue($0)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Media ghim ở `layer`.
    func pinnedMedia(_ layer: LayerKind) -> MediaID? {
        if case .media(let id, _)? = layers[layer] {
            return id
        }
        return nil
    }
}

extension ServicePlanItem {
    /// Mục tự đặt Cảnh Màn LED (Cảnh của mục hoặc hành động khi vào mục): Cảnh đi kèm của nội dung bị bỏ qua (T1.31).
    public func setsProgramLook(macro: (UUID) -> Macro?) -> Bool {
        lookID != nil || entryActions.contains { $0.restoreKeys(macro: macro).contains(.look(.program)) }
    }
}

extension SlideAction {
    /// Khoá trả lại mà hành động này có thể đổi (TD.9). `macro` tra bước của Thao tác nhanh.
    func restoreKeys(macro: (UUID) -> Macro?) -> Set<ItemRestoreKey> {
        switch self {
        case .setLook(let target, _):
            return [.look(target)]
        case .clearLayer(let layer):
            if layer == .zoom {
                // Xoá lớp Zoom là gỡ nguồn vào (T1.25).
                return [.input]
            }
            guard LayerKind.pinnable.contains(layer) else {
                return []
            }
            // Xoá nền trả tiếng media về mặc định. Lớp Zoom riêng nên không bị gỡ (T1.25).
            return layer == .background ? [.layerMedia(layer), .mediaMuted] : [.layerMedia(layer)]
        case .setLayerMedia(let layer, _):
            return [.layerMedia(layer)]
        case .setInputLive:
            return Set<ItemRestoreKey>([.input, .zoomRibbon]).union(ItemRestoreKey.inputLayers.map { .layerInput($0) })
        case .setCaptionsVisible(let target, _):
            return [.captions(target)]
        case .setStageMessage:
            return [.stageMessage]
        case .setMediaMuted:
            return [.mediaMuted]
        case .setLedCountdown:
            return [.ledCountdown]
        case .runMacro(let id):
            var keys: Set<ItemRestoreKey> = []
            for step in macro(id)?.steps ?? [] where !step.isMacro {
                keys.formUnion(step.restoreKeys(macro: { _ in nil }))
            }
            return keys
        case .playAudio, .stopAudio, .setTimer, .startTimer, .pauseTimer, .resetTimer, .autoAdvance,
            .startItemCountdown, .sendDeviceCommand, .runLightScene, .releaseLightScene, .startRecording,
            .stopRecording, .showSlide:
            // Đưa trang lên (TD.10) chỉ chạy khi Thao tác nhanh được bấm trực tiếp, không trong hành động của mục.
            // Đèn đi đường riêng (``LightRestore``, TL.8 mục 5.4). Ghi hình không trả lại khi rời mục (TG.2 mục 3):
            // dừng ghi không đảo ngược được.
            return []
        }
    }
}
