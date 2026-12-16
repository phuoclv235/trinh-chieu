import Foundation

/// Máy trạng thái của bản ghi (TG.1). Thuần: lớp ghi trên Mac đưa sự kiện vào, làm theo ``Action`` trả về và gọi
/// ``Event/tick`` khi tới ``nextDeadline``. Thời gian là giây theo đồng hồ đơn điệu của bên gọi.
///
/// Quy tắc: lỗi ghi khi đang ở thư mục người dùng chọn thì chuyển sang thư mục dự phòng (một lần mỗi phiên ghi); lỗi
/// khi đã ở dự phòng thì dừng hẳn. Ổ đầy thì đóng phần rồi dừng. Quá hạn mở thì dừng; quá hạn đóng thì về nghỉ và giữ
/// sổ ghi dở (lần mở sau sẽ báo). Bấm Ghi khi đang lỗi thì thử lại từ đầu. Sự kiện lạc pha bị bỏ qua, không sập.
public struct RecordingMachine: Sendable, Equatable {
    public enum Phase: Sendable, Hashable {
        case idle
        case starting(since: Double)
        case recording(part: Int, startedAt: Double)
        /// Đang đổi sang thư mục dự phòng.
        case switching(toPart: Int, since: Double)
        case stopping(since: Double)
        case failed(Failure)
    }

    public enum Failure: Sendable, Hashable {
        /// Không có thư mục ghi được nào (kể cả dự phòng).
        case noFolder
        /// Ổ còn dưới ``RecordingSpaceGuard/floorBytes``.
        case diskFull
        /// Bộ ghi báo lỗi ở thư mục dự phòng, hoặc đổi ổ quá hạn.
        case writerFailed
        /// Mở bộ ghi quá ``startTimeoutSeconds``.
        case startTimedOut
    }

    public enum Event: Sendable, Hashable {
        case userStart
        case userStop
        case writerStarted
        case writerFinished
        /// Lỗi ghi của phần đang chạy (ổ rút, ổ lỗi, thư mục mất).
        case writerFailed
        /// Không mở được thư mục nào: báo trước khi bắt đầu.
        case noFolder
        case space(RecordingSpaceGuard.Level)
        /// Gọi theo ``nextDeadline``.
        case tick
    }

    public enum Action: Sendable, Hashable {
        /// Mở phần thứ `part` (1 là phần đầu) ở thư mục người dùng chọn hay thư mục dự phòng.
        case openPart(Int, useFallbackFolder: Bool)
        case closePart
        case writeJournal
        case clearJournal
        case warn(Warning)
        case clearWarning
    }

    public enum Warning: Sendable, Hashable {
        case lowSpace(minutesLeft: Int)
        case switchedToFallback
        case noAudio
    }

    public static let startTimeoutSeconds = 5.0
    public static let switchTimeoutSeconds = 2.0
    public static let stopTimeoutSeconds = 10.0

    public private(set) var phase: Phase = .idle
    /// Phần đang mở (hoặc đang mở dở).
    public private(set) var part = 0
    /// Phần đang chạy nằm ở thư mục dự phòng.
    public private(set) var usingFallback = false
    /// Cảnh báo đang hiện, để không báo lặp mỗi lần đọc chỗ trống.
    public private(set) var warning: Warning?

    public init() {}

    /// Đang ghi hoặc đang mở, đổi, đóng phần: thoát app thì phải hỏi.
    public var isActive: Bool {
        switch phase {
        case .starting, .recording, .switching, .stopping: return true
        case .idle, .failed: return false
        }
    }

    /// Mốc phải gọi ``Event/tick``; `nil` khi không có gì chờ.
    public var nextDeadline: Double? {
        switch phase {
        case .starting(let since): return since + Self.startTimeoutSeconds
        case .switching(_, let since): return since + Self.switchTimeoutSeconds
        case .stopping(let since): return since + Self.stopTimeoutSeconds
        case .idle, .recording, .failed: return nil
        }
    }

    public mutating func handle(_ event: Event, now: Double) -> [Action] {
        let now = now.isFinite ? now : 0
        switch event {
        case .userStart: return start(now: now)
        case .userStop: return stop(now: now)
        case .writerStarted: return started(now: now)
        case .writerFinished: return finished()
        case .writerFailed: return writerFailed(now: now)
        case .noFolder: return fail(.noFolder)
        case .space(let level): return space(level)
        case .tick: return tick(now: now)
        }
    }

    // MARK: - Từng sự kiện

    private mutating func start(now: Double) -> [Action] {
        switch phase {
        case .idle, .failed:
            phase = .starting(since: now)
            part = 1
            usingFallback = false
            var actions: [Action] = warning == nil ? [] : [.clearWarning]
            warning = nil
            actions.append(.openPart(1, useFallbackFolder: false))
            return actions
        default:
            return []
        }
    }

    private mutating func stop(now: Double) -> [Action] {
        switch phase {
        case .starting, .recording, .switching:
            phase = .stopping(since: now)
            return [.closePart]
        default:
            return []
        }
    }

    private mutating func started(now: Double) -> [Action] {
        switch phase {
        case .starting:
            phase = .recording(part: part, startedAt: now)
            return [.writeJournal]
        case .switching(let next, _):
            part = next
            phase = .recording(part: next, startedAt: now)
            warning = .switchedToFallback
            return [.writeJournal, .warn(.switchedToFallback)]
        default:
            return []
        }
    }

    private mutating func finished() -> [Action] {
        guard case .stopping = phase else {
            return []
        }
        phase = .idle
        return clearAll()
    }

    private mutating func writerFailed(now: Double) -> [Action] {
        switch phase {
        case .starting, .recording, .switching:
            guard !usingFallback else {
                return fail(.writerFailed)
            }
            usingFallback = true
            let next = part + 1
            phase = .switching(toPart: next, since: now)
            return [.closePart, .openPart(next, useFallbackFolder: true)]
        default:
            return []
        }
    }

    private mutating func space(_ level: RecordingSpaceGuard.Level) -> [Action] {
        guard isActive, stoppingSince == nil else {
            return []
        }
        switch level {
        case .full:
            return fail(.diskFull)
        case .low(let minutes):
            let next = Warning.lowSpace(minutesLeft: max(0, minutes))
            guard warning != next else {
                return []
            }
            warning = next
            return [.warn(next)]
        case .ok:
            guard case .lowSpace? = warning else {
                return []
            }
            warning = nil
            return [.clearWarning]
        }
    }

    private mutating func tick(now: Double) -> [Action] {
        guard let deadline = nextDeadline, now >= deadline else {
            return []
        }
        switch phase {
        case .starting:
            return fail(.startTimedOut)
        case .switching:
            return fail(.writerFailed)
        case .stopping:
            // Quá hạn đóng: về nghỉ, giữ sổ ghi dở để lần mở sau báo (tệp phân mảnh vẫn xem được).
            phase = .idle
            let actions: [Action] = warning == nil ? [] : [.clearWarning]
            warning = nil
            return actions
        default:
            return []
        }
    }

    // MARK: - Phụ

    private var stoppingSince: Double? {
        if case .stopping(let since) = phase {
            return since
        }
        return nil
    }

    /// Dừng hẳn: đóng phần nếu đang có, xoá sổ (người dùng được báo ngay, không cần báo lại lần mở sau).
    private mutating func fail(_ failure: Failure) -> [Action] {
        let hadPart = isActive
        phase = .failed(failure)
        var actions: [Action] = hadPart ? [.closePart] : []
        actions += clearAll()
        return actions
    }

    private mutating func clearAll() -> [Action] {
        var actions: [Action] = [.clearJournal]
        if warning != nil {
            warning = nil
            actions.append(.clearWarning)
        }
        return actions
    }
}
