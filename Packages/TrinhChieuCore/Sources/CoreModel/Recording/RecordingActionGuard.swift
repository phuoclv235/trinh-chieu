import Foundation

/// Nơi nhận hành động ghi hình (TG.2), cùng kiểu ``DeviceCommandSink``: ``ShowController`` gọi khi hành động Bắt đầu,
/// Dừng ghi hình chạy. Ghi hình nằm ngoài `ShowState` (TG.1): nơi nhận không đổi trạng thái trình chiếu và trả ngay,
/// không chờ bộ ghi trên đường đổi trang. App nối vào bộ ghi, kèm một ``RecordingActionGuard``.
@MainActor public protocol RecordingActionSink: AnyObject {
    /// Hành động Bắt đầu ghi hình; `maxMinutes` đã kẹp. `itemID`: mục chương trình đang chạy hành động (nếu có).
    func startRecordingByAction(maxMinutes: Int, itemID: UUID?)
    /// Hành động Dừng ghi hình.
    func stopRecordingByAction()
}

/// Bản ghi lại lời gọi, dùng trong test.
@MainActor public final class CapturingRecordingActionSink: RecordingActionSink {
    public enum Call: Hashable, Sendable {
        case start(maxMinutes: Int, itemID: UUID?)
        case stop
    }

    public private(set) var calls: [Call] = []

    public init() {}

    public func startRecordingByAction(maxMinutes: Int, itemID: UUID?) {
        calls.append(.start(maxMinutes: maxMinutes, itemID: itemID))
    }

    public func stopRecordingByAction() {
        calls.append(.stop)
    }
}

/// Bộ canh lần ghi do hành động mở (TG.2 mục 4). Thuần: bên gọi đưa sự kiện vào và làm theo ``Decision``,
/// ``Effect`` trả về; thời gian là giây theo đồng hồ đơn điệu của bên gọi.
///
/// Quy tắc:
/// - Bắt đầu khi đang ghi (tay hay do hành động) thì không làm gì, không mở tệp mới.
/// - Dừng chỉ dừng bản ghi do hành động mở; bản ghi bấm tay giữ nguyên.
/// - Tới trần thì dừng sạch, không hỏi lại; còn ``warnSeconds`` thì báo trước một lần, "Ghi thêm" lùi trần
///   ``extendMinutes`` phút (tổng không quá ``maxTotalMinutes``) và cho báo lại.
/// - Bản ghi kết thúc vì lý do nào khác (bấm Dừng tay, lỗi ổ) thì quên lần ghi đó.
/// - Sự kiện lạc pha bị bỏ qua, không sập.
public struct RecordingActionGuard: Sendable, Equatable {
    /// Lần ghi do hành động mở.
    public struct Run: Sendable, Hashable {
        /// Mục chạy hành động Bắt đầu.
        public var itemID: UUID?
        public var startedAt: Double
        /// Mốc tự dừng.
        public var stopAt: Double
        /// Đã báo trước lần này (đặt lại khi Ghi thêm).
        public var warned: Bool
    }

    public enum Owner: Sendable, Hashable {
        /// Người điều khiển bấm Ghi.
        case manual
        case action(Run)
    }

    public enum Decision: Sendable, Hashable {
        /// Bên gọi mở bản ghi.
        case start
        /// Bên gọi dừng bản ghi, không hỏi lại.
        case stop
        case ignore(Ignored)
    }

    public enum Ignored: Sendable, Hashable {
        /// Bắt đầu khi đang ghi.
        case alreadyRecording
        /// Dừng khi bản ghi là bấm tay.
        case manualRecording
        /// Dừng khi không ghi.
        case notRecording
    }

    public enum Effect: Sendable, Hashable {
        /// Còn ít phút tới trần: hiện cảnh báo có nút "Ghi thêm".
        case warn(minutesLeft: Int)
        /// Chạm trần: dừng bản ghi, không hỏi lại, báo một dòng.
        case stopAtCap
    }

    /// Báo trước khi còn chừng này giây tới trần.
    public static let warnSeconds = 5.0 * 60
    /// Mỗi lần "Ghi thêm" lùi trần chừng này phút.
    public static let extendMinutes = 30
    /// Tổng thời lượng tối đa của một lần ghi do hành động mở, tính cả Ghi thêm.
    public static let maxTotalMinutes = 720

    public private(set) var owner: Owner?

    public init() {}

    /// Bản ghi đang chạy do hành động mở.
    public var run: Run? {
        if case .action(let run)? = owner {
            return run
        }
        return nil
    }

    /// Mốc kế tiếp bên gọi cần gọi ``tick(now:)``; `nil` khi không có lần ghi do hành động mở.
    public var nextDeadline: Double? {
        guard let run else {
            return nil
        }
        return run.warned ? run.stopAt : max(run.startedAt, run.stopAt - Self.warnSeconds)
    }

    /// Hành động Bắt đầu ghi hình.
    public mutating func actionStart(maxMinutes: Int, itemID: UUID?, now: Double) -> Decision {
        guard owner == nil else {
            return .ignore(.alreadyRecording)
        }
        let minutes = SlideAction.validatedRecordingMinutes(maxMinutes)
        let stopAt = now + Double(minutes) * 60
        owner = .action(Run(itemID: itemID, startedAt: now, stopAt: stopAt, warned: false))
        return .start
    }

    /// Hành động Dừng ghi hình.
    public mutating func actionStop() -> Decision {
        switch owner {
        case nil:
            return .ignore(.notRecording)
        case .manual:
            return .ignore(.manualRecording)
        case .action:
            owner = nil
            return .stop
        }
    }

    /// Người điều khiển bấm Ghi và bản ghi đã mở. Đang có lần ghi do hành động thì giữ nguyên (bấm Ghi khi đang ghi
    /// không mở tệp mới).
    public mutating func manualStarted() {
        if owner == nil {
            owner = .manual
        }
    }

    /// Bản ghi đã kết thúc vì bất kỳ lý do gì (bấm Dừng, lỗi, không mở được).
    public mutating func recordingEnded() {
        owner = nil
    }

    /// "Ghi thêm": lùi trần ``extendMinutes`` phút tính từ trần cũ (hoặc từ lúc này nếu đã quá). `false` khi không có
    /// lần ghi do hành động hay đã chạm tổng tối đa.
    @discardableResult public mutating func extend(now: Double) -> Bool {
        guard var run else {
            return false
        }
        let limit = run.startedAt + Double(Self.maxTotalMinutes) * 60
        let target = min(max(run.stopAt, now) + Double(Self.extendMinutes) * 60, limit)
        guard target > run.stopAt else {
            return false
        }
        run.stopAt = target
        run.warned = false
        owner = .action(run)
        return true
    }

    /// Gọi theo ``nextDeadline`` (gọi sớm, gọi thừa đều được).
    public mutating func tick(now: Double) -> Effect? {
        guard var run else {
            return nil
        }
        if now >= run.stopAt {
            owner = nil
            return .stopAtCap
        }
        guard !run.warned, now >= run.stopAt - Self.warnSeconds else {
            return nil
        }
        run.warned = true
        owner = .action(run)
        let minutes = Int(((run.stopAt - now) / 60).rounded(.up))
        return .warn(minutesLeft: max(1, minutes))
    }
}
