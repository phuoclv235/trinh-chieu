import Foundation

/// Cách chạy của một Đồng hồ (TD.5).
public enum TimerSetup: Sendable, Hashable, Codable {
    /// Đếm ngược `duration` giây (kẹp 1...86.400). Hết giờ thì sang số âm.
    case countdown(duration: Double)
    /// Đếm ngược tới một giờ trong ngày, theo múi giờ của máy. Giờ đã qua trong ngày thì là số âm.
    case countdownTo(hour: Int, minute: Int)
    /// Đếm lên từ 0.
    case countUp

    /// Khoảng nhận của thời lượng đếm ngược.
    public static let durationRange: ClosedRange<Double> = 1...86_400

    /// Thiết lập dùng được: thời lượng hữu hạn (kẹp vào khoảng), giờ và phút hợp lệ. `nil` khi không dùng được.
    public var validated: TimerSetup? {
        switch self {
        case .countdown(let duration):
            guard duration.isFinite else {
                return nil
            }
            let clamped = min(max(duration, Self.durationRange.lowerBound), Self.durationRange.upperBound)
            return .countdown(duration: clamped)
        case .countdownTo(let hour, let minute):
            guard (0..<24).contains(hour), (0..<60).contains(minute) else {
                return nil
            }
            return self
        case .countUp:
            return self
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case duration
        case hour
        case minute
    }

    private enum Kind: String, Codable {
        case countdown
        case countdownTo
        case countUp
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .countdown:
            self = .countdown(duration: try container.decode(Double.self, forKey: .duration))
        case .countdownTo:
            let hour = try container.decode(Int.self, forKey: .hour)
            self = .countdownTo(hour: hour, minute: try container.decode(Int.self, forKey: .minute))
        case .countUp:
            self = .countUp
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .countdown(let duration):
            try container.encode(Kind.countdown, forKey: .type)
            try container.encode(duration, forKey: .duration)
        case .countdownTo(let hour, let minute):
            try container.encode(Kind.countdownTo, forKey: .type)
            try container.encode(hour, forKey: .hour)
            try container.encode(minute, forKey: .minute)
        case .countUp:
            try container.encode(Kind.countUp, forKey: .type)
        }
    }
}

/// Một Đồng hồ (TD.5). Không lưu giá trị theo từng giây: chỉ lưu mốc, giá trị tính từ `now`. Nhờ vậy khôi phục sau
/// crash (TR.2) cho đồng hồ chạy đúng.
public struct TimerState: Sendable, Hashable, Codable {
    /// Các khe đồng hồ.
    public static let slots: ClosedRange<Int> = 1...4

    public var setup: TimerSetup
    /// `nil`: đang dừng.
    public var startedAt: Date?
    /// Giây đã chạy trước lần chạy này.
    public var accumulated: Double

    public init(setup: TimerSetup, startedAt: Date? = nil, accumulated: Double = 0) {
        self.setup = setup
        self.startedAt = startedAt
        self.accumulated = accumulated
    }

    public var isRunning: Bool { startedAt != nil }

    /// Giây đã chạy tới `now`. Đồng hồ hệ thống lùi thì phần đang chạy tính 0, không âm.
    public func elapsed(at now: Date) -> Double {
        guard let startedAt else {
            return accumulated
        }
        return accumulated + max(0, now.timeIntervalSince(startedAt))
    }

    /// Giây còn lại (đếm ngược, có thể âm) hoặc giây đã đếm (đếm lên) lúc `now`. Đếm ngược tới giờ theo đồng hồ máy:
    /// Chạy, Dừng không làm nó đứng, như đồng hồ treo tường.
    public func value(at now: Date, timeZone: TimeZone = .current) -> Double {
        switch setup {
        case .countdown(let duration):
            return duration - elapsed(at: now)
        case .countUp:
            return elapsed(at: now)
        case .countdownTo(let hour, let minute):
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            guard let target = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) else {
                return 0
            }
            return target.timeIntervalSince(now)
        }
    }

    /// Đồng hồ đếm ngược (giá trị âm nghĩa là quá giờ).
    public var countsDown: Bool {
        if case .countUp = setup {
            return false
        }
        return true
    }
}
