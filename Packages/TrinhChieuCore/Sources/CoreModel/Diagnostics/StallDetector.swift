import Foundation

/// Sự kiện của bộ phát hiện nghẽn. Mốc thời gian là giây theo một đồng hồ đơn điệu bất kỳ do bên gọi chọn.
public enum StallEvent: Sendable, Equatable {
    /// Nghẽn đã vượt ngưỡng `stall` và **vẫn đang** diễn ra: ghi ngay, phòng khi không bao giờ hết.
    case began(kind: IncidentKind, startedAt: TimeInterval)
    /// Nghẽn đã hết.
    case ended(kind: IncidentKind, startedAt: TimeInterval, duration: TimeInterval)
}

/// Ngưỡng của bộ phát hiện nghẽn (TR.4 mục 2).
public struct StallLimits: Sendable, Equatable {
    /// Luồng chính bận từ ngưỡng này là `hitch` (giây).
    public var hitch: TimeInterval
    /// Luồng chính bận từ ngưỡng này là `stall` (giây).
    public var stall: TimeInterval
    /// Đầu ra không ra khung mới từ ngưỡng này là `renderStall` (giây).
    public var renderStall: TimeInterval

    public init(hitch: TimeInterval = 0.1, stall: TimeInterval = 2, renderStall: TimeInterval = 0.5) {
        self.hitch = hitch
        self.stall = stall
        self.renderStall = renderStall
    }

    public static let standard = StallLimits()
}

/// Phát hiện luồng chính nghẽn từ các mốc do bộ canh đọc (TR.4 mục 2).
///
/// Kiểu giá trị, không có đồng hồ thật: bộ canh (PR 2, `CFRunLoopObserver` cộng một luồng thức mỗi 50 ms) đưa vào
/// mốc luồng chính bắt đầu bận (`busySince`, `nil` khi đang nghỉ) và mốc lần bận gần nhất kết thúc. Nghẽn dưới
/// ngưỡng `hitch` không phát gì; từ `hitch` tới dưới `stall` chỉ phát `ended` khi hết; từ `stall` phát `began` một lần
/// ngay khi vượt ngưỡng rồi `ended` khi hết.
public struct StallDetector: Sendable {
    public var limits: StallLimits

    /// Lần bận đang theo dõi: mốc bắt đầu, đã phát `began` chưa.
    private var episode: (start: TimeInterval, announced: Bool)?

    public init(limits: StallLimits = .standard) {
        self.limits = limits
    }

    /// Đưa một mẫu vào.
    ///
    /// - Parameters:
    ///   - busySince: mốc luồng chính bắt đầu lần bận hiện tại, `nil` khi đang nghỉ.
    ///   - lastBusyEnded: mốc lần bận gần nhất kết thúc (bộ quan sát ghi lúc vòng chạy về nghỉ). Dùng để tính đúng
    ///     thời lượng; không có thì lấy `now`, sai số tối đa bằng một chu kỳ lấy mẫu.
    ///   - now: mốc lấy mẫu.
    public mutating func observe(
        busySince: TimeInterval?, lastBusyEnded: TimeInterval? = nil, now: TimeInterval
    ) -> [StallEvent] {
        var events: [StallEvent] = []
        if let current = episode, busySince != current.start {
            // Lần bận đang theo dõi đã hết (đang nghỉ, hoặc đã sang lần bận khác).
            var end = now
            if let lastBusyEnded, lastBusyEnded >= current.start, lastBusyEnded <= now {
                end = lastBusyEnded
            }
            if let next = busySince, next >= current.start, next < end {
                end = next
            }
            let duration = max(0, end - current.start)
            if let kind = kind(forDuration: duration) {
                events.append(.ended(kind: kind, startedAt: current.start, duration: duration))
            } else if current.announced {
                // Đã báo `began` thì luôn báo hết, kể cả khi mốc kết thúc đọc được sớm hơn ngưỡng.
                events.append(.ended(kind: .stall, startedAt: current.start, duration: duration))
            }
            episode = nil
        }
        guard let busySince, busySince <= now else { return events }
        if episode == nil {
            episode = (busySince, false)
        }
        if let current = episode, !current.announced, now - current.start + Self.tolerance >= limits.stall {
            events.append(.began(kind: .stall, startedAt: current.start))
            episode = (current.start, true)
        }
        return events
    }

    /// Sai số làm tròn số thực khi so ngưỡng (0,1 giây tính bằng hiệu hai mốc có thể ra 0,0999...).
    static let tolerance: TimeInterval = 1e-9

    private func kind(forDuration duration: TimeInterval) -> IncidentKind? {
        if duration + Self.tolerance >= limits.stall { return .stall }
        if duration + Self.tolerance >= limits.hitch { return .hitch }
        return nil
    }
}

/// Phát hiện một đầu ra không ra khung mới quá ngưỡng `renderStall` khi đang cần vẽ (TR.4 mục 3, vòng dựng hình).
public struct RenderStallDetector: Sendable {
    public var limits: StallLimits
    private var stalledSince: TimeInterval?

    public init(limits: StallLimits = .standard) {
        self.limits = limits
    }

    /// Đưa một mẫu vào.
    ///
    /// - Parameters:
    ///   - lastFrameAt: mốc khung cuối của đầu ra.
    ///   - isExpectingFrames: đầu ra đang cần vẽ (có video, chuyển cảnh...). Cảnh tĩnh không vẽ lại thì không tính.
    ///   - now: mốc lấy mẫu.
    public mutating func observe(lastFrameAt: TimeInterval, isExpectingFrames: Bool, now: TimeInterval)
        -> [StallEvent]
    {
        if let since = stalledSince {
            if lastFrameAt > since || !isExpectingFrames {
                stalledSince = nil
                let end = lastFrameAt > since ? lastFrameAt : now
                return [.ended(kind: .renderStall, startedAt: since, duration: max(0, end - since))]
            }
            return []
        }
        guard isExpectingFrames, now - lastFrameAt >= limits.renderStall else { return [] }
        stalledSince = lastFrameAt
        return [.began(kind: .renderStall, startedAt: lastFrameAt)]
    }
}
