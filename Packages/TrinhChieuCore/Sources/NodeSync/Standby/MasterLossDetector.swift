import Foundation

/// Đồng hồ đếm xuôi cho máy dự phòng: thời gian chỉ tiến. Đồng hồ vào mà lùi thì coi như chưa trôi; nhảy tới quá
/// ``maxStep`` giữa hai lần xét (chính máy này vừa ngủ hay đứng, chưa kịp đọc nhịp đang chờ) thì chỉ tính `maxStep`, để
/// không đổ lỗi cho máy chính. Bên dùng phải xét ít nhất mỗi giây một lần.
struct StandbySteadyClock: Sendable, Hashable {
    static let maxStep: TimeInterval = 3

    private var last: TimeInterval?
    private(set) var elapsed: TimeInterval = 0

    mutating func advance(to now: TimeInterval) -> TimeInterval {
        guard now.isFinite else {
            return elapsed
        }
        if let last {
            elapsed += min(max(now - last, 0), Self.maxStep)
        }
        last = now
        return elapsed
    }
}

/// Tình trạng máy chính nhìn từ máy dự phòng (mục 5.2).
public enum MasterCondition: Sendable, Hashable {
    /// "Đang theo máy chính".
    case normal
    /// Dải vàng "Máy chính chậm phản hồi".
    case suspect
    /// "Mất liên lạc với máy chính N giây".
    case lost
    /// "Máy chính đang đứng N giây": nhịp vẫn tới nhưng luồng chính hay vòng dựng hình đứng.
    case stalled

    /// Cần hiện bảng lớn.
    public var isTrouble: Bool { self == .lost || self == .stalled }
}

/// Nhận ra máy chính mất hay đứng từ sự kiện `beat` (mục 5.2). Thuần: đồng hồ đơn điệu truyền vào, chịu được đồng hồ
/// lùi. Xét (`evaluate`) ít nhất mỗi giây một lần; nhịp đang chờ phải đưa vào trước khi xét.
public struct MasterLossDetector: Sendable, Hashable {
    /// Không có nhịp từ chừng này giây là nghi ngờ.
    public static let suspectSilence: TimeInterval = 2
    /// Không có nhịp từ chừng này giây là mất máy chính.
    public static let lostSilence: TimeInterval = 4
    /// `uiAge` từ chừng này mili giây là nghi ngờ.
    public static let suspectUIAge = 2_000
    /// `uiAge` từ chừng này mili giây là máy chính đứng.
    public static let stalledUIAge = 5_000
    /// `frameAge` từ chừng này mili giây khi đang LIVE là máy chính đứng.
    public static let stalledFrameAge = 5_000
    /// Kết nối bị từ chối liên tiếp chừng này lần là mất máy chính (máy tắt hẳn), không chờ hết `lostSilence`.
    public static let refusalsForLost = 3
    /// Số nhịp tốt liên tiếp để về bình thường.
    public static let beatsForNormal = 3

    public private(set) var condition: MasterCondition = .normal
    private var clock = StandbySteadyClock()
    private var lastBeat: StandbyBeat?
    private var lastBeatAt: TimeInterval?
    private var refusals = 0
    private var goodBeats = 0
    /// Lúc sự cố bắt đầu (đồng hồ của bộ này), để đếm "N giây".
    private var troubleSince: TimeInterval = 0

    public init() {}

    /// Bắt đầu (lại) theo một máy chính: đếm im lặng từ bây giờ.
    public mutating func reset(now: TimeInterval) {
        let t = clock.advance(to: now)
        condition = .normal
        lastBeat = nil
        lastBeatAt = t
        refusals = 0
        goodBeats = 0
        troubleSince = t
    }

    /// Một nhịp vừa tới.
    public mutating func beat(_ beat: StandbyBeat, now: TimeInterval) {
        let t = clock.advance(to: now)
        // Im lặng đã qua ngưỡng trước nhịp này mà chưa ai xét: vẫn phải tính là mất nhịp.
        update(t)
        lastBeat = beat
        lastBeatAt = t
        refusals = 0
        goodBeats = Self.isGood(beat) ? goodBeats + 1 : 0
        update(t)
    }

    /// Kết nối tới máy chính bị từ chối ngay (cổng đóng, máy không có trên mạng). Hết giờ chờ thì không tính.
    public mutating func connectionRefused(now: TimeInterval) {
        let t = clock.advance(to: now)
        refusals += 1
        update(t)
    }

    /// Mở được kết nối tới máy chính.
    public mutating func connected(now: TimeInterval) {
        let t = clock.advance(to: now)
        refusals = 0
        update(t)
    }

    @discardableResult
    public mutating func evaluate(now: TimeInterval) -> MasterCondition {
        update(clock.advance(to: now))
        return condition
    }

    /// Số giây của sự cố đang có; 0 khi bình thường.
    public var troubleSeconds: TimeInterval {
        condition == .normal ? 0 : max(clock.elapsed - troubleSince, 0)
    }

    static func isGood(_ beat: StandbyBeat) -> Bool {
        beat.uiAge < suspectUIAge && !(beat.live && beat.frameAge >= stalledFrameAge)
    }

    /// Tình trạng theo số liệu hiện có, chưa kể luật "3 nhịp tốt".
    private func measured(_ t: TimeInterval) -> MasterCondition {
        guard let lastBeatAt else {
            return .normal
        }
        let silence = t - lastBeatAt
        if silence >= Self.lostSilence || refusals >= Self.refusalsForLost {
            return .lost
        }
        if let beat = lastBeat {
            if beat.uiAge >= Self.stalledUIAge || (beat.live && beat.frameAge >= Self.stalledFrameAge) {
                return .stalled
            }
            if beat.uiAge >= Self.suspectUIAge {
                return .suspect
            }
        }
        return silence >= Self.suspectSilence ? .suspect : .normal
    }

    private mutating func update(_ t: TimeInterval) {
        var next = measured(t)
        if next != .normal {
            goodBeats = 0
        } else if condition != .normal, goodBeats < Self.beatsForNormal {
            // Vừa có nhịp lại: hạ xuống "nghi ngờ" cho tới khi đủ nhịp tốt liên tiếp.
            next = .suspect
        }
        guard next != condition else {
            return
        }
        if next.isTrouble, !condition.isTrouble {
            troubleSince = next == .lost ? (lastBeatAt ?? t) : t - Double(stallAge) / 1000
        } else if next == .suspect, condition == .normal {
            troubleSince = lastBeatAt ?? t
        }
        condition = next
    }

    private var stallAge: Int {
        guard let beat = lastBeat else {
            return 0
        }
        return max(
            beat.uiAge >= Self.suspectUIAge ? beat.uiAge : 0,
            beat.live && beat.frameAge >= Self.stalledFrameAge ? beat.frameAge : 0)
    }
}
