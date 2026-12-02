import Foundation

/// Trạng thái của bảng Phiên dịch ở màn điều khiển (TP.4). Một hàm thuần tính ra từ ``InterpretationInputs``; giao diện
/// chỉ vẽ. `inputLost`, `offline`, `blocked` dùng chung thành phần "Mất kết nối" của mẫu, chỉ khác câu chữ.
public enum InterpretationPanelState: String, Sendable, Codable, CaseIterable {
    /// Chưa đủ thiết lập để chạy.
    case setup
    case off
    case listening
    /// Có dòng đang giữ lại chờ lên màn.
    case holding
    case paused
    /// Tự nghỉ vì mục đang chiếu là bài hát.
    case resting
    /// Mất kết nối nhận dạng hoặc dịch, đang nối lại.
    case offline
    /// Mất thiết bị thu tiếng.
    case inputLost
    /// Khoá sai hoặc hết hạn mức: cần người trực vào Cài đặt.
    case blocked
}

/// Một thứ còn thiếu để chạy phiên dịch.
public enum SetupItem: String, Sendable, Codable, CaseIterable, Comparable {
    case inputDevice
    case speechKey
    case translationKey
    case languages

    public static func < (lhs: SetupItem, rhs: SetupItem) -> Bool {
        let order = allCases
        return (order.firstIndex(of: lhs) ?? 0) < (order.firstIndex(of: rhs) ?? 0)
    }
}

/// Các thứ còn thiếu, để trạng thái `setup` nói đúng việc cần làm ("Chưa có khoá dịch").
public struct SetupCheck: Sendable, Hashable {
    public var missing: Set<SetupItem>

    public init(missing: Set<SetupItem> = []) {
        self.missing = missing
    }

    public init(hasInputDevice: Bool, hasSpeechKey: Bool, hasTranslationKey: Bool, hasLanguages: Bool) {
        var missing = Set<SetupItem>()
        if !hasInputDevice { missing.insert(.inputDevice) }
        if !hasSpeechKey { missing.insert(.speechKey) }
        if !hasTranslationKey { missing.insert(.translationKey) }
        if !hasLanguages { missing.insert(.languages) }
        self.missing = missing
    }

    public var isComplete: Bool { missing.isEmpty }
    /// Thứ tự cố định để câu chữ không nhảy.
    public var ordered: [SetupItem] { missing.sorted() }
}

/// Tình trạng tiếng vào.
public enum InputHealth: Sendable, Hashable {
    case ok
    /// Im lặng tuyệt đối đã ngần này giây (dây rớt, kênh sai ở bàn trộn).
    case silent(seconds: TimeInterval)
    /// Tiếng vào vỡ.
    case clipping
    /// Mất thiết bị thu tiếng; cắm lại là tự thu tiếp.
    case lost
}

/// Tình trạng một dịch vụ (nhận dạng hoặc dịch).
public enum ServiceHealth: Sendable, Hashable {
    case ok
    /// Đang nối lại: lần thứ `attempt`, thử lại sau `retryIn` giây.
    case reconnecting(attempt: Int, retryIn: TimeInterval)
    /// Dịch vụ từ chối khoá hoặc hết hạn mức.
    case rejected
}

/// Dịch vụ nào gây trạng thái.
public enum InterpretationService: String, Sendable, Codable {
    case speech
    case translation
}

public struct InterpretationInputs: Sendable, Hashable {
    public var setup: SetupCheck
    public var running: Bool
    public var paused: Bool
    /// Từ `ShowController.captionsShouldRest`.
    public var shouldRest: Bool
    public var autoRestEnabled: Bool
    public var input: InputHealth
    public var speech: ServiceHealth
    public var translation: ServiceHealth
    public var pendingLines: Int

    public init(
        setup: SetupCheck = SetupCheck(), running: Bool = true, paused: Bool = false, shouldRest: Bool = false,
        autoRestEnabled: Bool = true, input: InputHealth = .ok, speech: ServiceHealth = .ok,
        translation: ServiceHealth = .ok, pendingLines: Int = 0
    ) {
        self.setup = setup
        self.running = running
        self.paused = paused
        self.shouldRest = shouldRest
        self.autoRestEnabled = autoRestEnabled
        self.input = input
        self.speech = speech
        self.translation = translation
        self.pendingLines = pendingLines
    }
}

/// Mã câu ghi chú dưới đèn; chuỗi tiếng Việt (kèm tên thiết bị, tên kênh) nằm ở tầng ứng dụng.
public enum InterpretationNote: Sendable, Hashable {
    /// Còn thiếu các thứ này (thứ tự cố định).
    case setupMissing([SetupItem])
    /// "Không thấy *thiết bị*. Cắm lại là Hệ thống tự thu tiếp."
    case inputLost
    /// "Thử lại sau N giây, lần thứ M. Phụ đề trên màn giữ dòng cuối rồi tự xoá."
    case offline(service: InterpretationService, attempt: Int, retryIn: Int)
    /// "Dịch vụ từ chối khoá API. Mở Cài đặt để kiểm tra." kèm nút "Mở Cài đặt".
    case keyRejected(InterpretationService)
    /// "Chưa thấy tiếng ở *kênh*. Kiểm tra kênh ở bàn trộn."
    case silentInput
    /// "Tiếng vào quá lớn, chữ có thể sai. Giảm mức gửi ở bàn trộn."
    case clipping
}

public enum InterpretationStatus {
    /// Thứ tự ưu tiên khi nhiều điều kiện cùng đúng: phần tử đứng trước thắng.
    public static let priority: [InterpretationPanelState] = [
        .setup, .off, .blocked, .inputLost, .paused, .resting, .offline, .holding, .listening,
    ]
    /// Im lặng tuyệt đối quá ngần này giây khi đang nghe thì nhắc kiểm kênh.
    public static let silentNoteAfter: TimeInterval = 10

    /// Các trạng thái đang đúng với `inputs` (chưa xét ưu tiên); `listening` luôn đúng.
    public static func conditions(_ inputs: InterpretationInputs) -> Set<InterpretationPanelState> {
        var result: Set<InterpretationPanelState> = [.listening]
        if !inputs.setup.isComplete { result.insert(.setup) }
        if !inputs.running { result.insert(.off) }
        if inputs.speech == .rejected || inputs.translation == .rejected { result.insert(.blocked) }
        if inputs.input == .lost { result.insert(.inputLost) }
        if inputs.paused { result.insert(.paused) }
        if inputs.shouldRest, inputs.autoRestEnabled { result.insert(.resting) }
        if reconnecting(inputs) != nil { result.insert(.offline) }
        if inputs.pendingLines > 0 { result.insert(.holding) }
        return result
    }

    public static func resolve(_ inputs: InterpretationInputs) -> InterpretationPanelState {
        let active = conditions(inputs)
        return priority.first(where: active.contains) ?? .listening
    }

    /// Dòng ghi chú cho `state`; `nil` khi mọi thứ ổn (bảng không đòi chú ý).
    public static func note(
        for state: InterpretationPanelState, inputs: InterpretationInputs
    ) -> InterpretationNote? {
        switch state {
        case .setup:
            let missing = inputs.setup.ordered
            return missing.isEmpty ? nil : .setupMissing(missing)
        case .inputLost:
            return .inputLost
        case .offline:
            guard let found = reconnecting(inputs) else { return nil }
            let retryIn = found.retryIn.isFinite ? min(max(found.retryIn, 0), 3_600) : 0
            return .offline(service: found.service, attempt: max(found.attempt, 1), retryIn: Int(retryIn.rounded(.up)))
        case .blocked:
            return .keyRejected(inputs.speech == .rejected ? .speech : .translation)
        case .listening, .holding:
            switch inputs.input {
            case .silent(let seconds) where seconds >= silentNoteAfter: return .silentInput
            case .clipping: return .clipping
            default: return nil
            }
        case .off, .paused, .resting:
            return nil
        }
    }

    /// Dịch vụ đang nối lại (nhận dạng trước).
    private static func reconnecting(
        _ inputs: InterpretationInputs
    ) -> (service: InterpretationService, attempt: Int, retryIn: TimeInterval)? {
        if case .reconnecting(let attempt, let retryIn) = inputs.speech { return (.speech, attempt, retryIn) }
        if case .reconnecting(let attempt, let retryIn) = inputs.translation {
            return (.translation, attempt, retryIn)
        }
        return nil
    }
}
