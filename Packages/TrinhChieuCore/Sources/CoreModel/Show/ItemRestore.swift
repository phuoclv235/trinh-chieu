import Foundation

/// Một thứ mà hành động khi vào mục (TD.9) đổi được và trả lại được khi rời mục. Nhạc của mục mờ dần theo đường riêng
/// (T1.18); Đồng hồ không trả.
public enum ItemRestoreKey: Sendable, Hashable, Codable {
    /// Cảnh đầu ra của một đầu ra.
    case look(OutputTarget)
    /// Media ghim ở lớp Nền, Clip hoặc Lớp phủ.
    case layerMedia(LayerKind)
    /// Nguồn vào (Zoom) đang ghim ở lớp nền.
    case input
    /// Phụ đề dịch hiện trên một đầu ra.
    case captions(OutputTarget)
    /// Thông báo trên màn hình nhắc.
    case stageMessage
    /// Tiếng media đang tắt.
    case mediaMuted

    /// Mọi khoá, theo thứ tự ghi và trả lại: Cảnh, media từng lớp, nguồn vào, phụ đề, thông báo, tiếng.
    public static let all: [ItemRestoreKey] =
        OutputTarget.allCases.map { .look($0) } + LayerKind.pinnable.map { .layerMedia($0) } + [.input]
        + OutputTarget.allCases.map { .captions($0) } + [.stageMessage, .mediaMuted]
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

    public init(planID: UUID, itemID: UUID, changes: [Change]) {
        self.planID = planID
        self.itemID = itemID
        self.changes = changes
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
        }
    }

    /// Giá trị của mọi khoá trả lại.
    func restoreValues() -> [ItemRestoreKey: ItemRestoreValue] {
        Dictionary(uniqueKeysWithValues: ItemRestoreKey.all.map { ($0, restoreValue($0)) })
    }

    /// Media ghim ở `layer`. Lớp nền đang ghim nguồn vào thì là media nằm dưới nguồn (vẫn trở lại khi gỡ nguồn).
    func pinnedMedia(_ layer: LayerKind) -> MediaID? {
        if case .media(let id, _)? = layers[layer] {
            return id
        }
        if layer == .background, case .input? = layers[.background], case .media(let id, _)? = backgroundUnderInput {
            return id
        }
        return nil
    }
}

extension SlideAction {
    /// Khoá trả lại mà hành động này có thể đổi (TD.9). `macro` tra bước của Thao tác nhanh.
    func restoreKeys(macro: (UUID) -> Macro?) -> Set<ItemRestoreKey> {
        switch self {
        case .setLook(let target, _):
            return [.look(target)]
        case .clearLayer(let layer):
            guard LayerKind.pinnable.contains(layer) else {
                return []
            }
            // Xoá nền cũng gỡ nguồn vào và trả tiếng media về mặc định.
            return layer == .background ? [.layerMedia(layer), .input, .mediaMuted] : [.layerMedia(layer)]
        case .setLayerMedia(let layer, _):
            // Ghim media vào nền thì gỡ nguồn vào.
            return layer == .background ? [.layerMedia(layer), .input] : [.layerMedia(layer)]
        case .setInputLive:
            return [.input]
        case .setCaptionsVisible(let target, _):
            return [.captions(target)]
        case .setStageMessage:
            return [.stageMessage]
        case .setMediaMuted:
            return [.mediaMuted]
        case .runMacro(let id):
            var keys: Set<ItemRestoreKey> = []
            for step in macro(id)?.steps ?? [] where !step.isMacro {
                keys.formUnion(step.restoreKeys(macro: { _ in nil }))
            }
            return keys
        case .playAudio, .stopAudio, .setTimer, .startTimer, .pauseTimer, .resetTimer, .autoAdvance,
            .startItemCountdown:
            return []
        }
    }
}
