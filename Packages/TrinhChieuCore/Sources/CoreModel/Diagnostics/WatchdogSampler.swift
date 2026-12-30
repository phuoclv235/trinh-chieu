import Foundation

/// Một phát hiện của bộ canh luồng chính, sẵn để thành ``IncidentRecord``.
public struct WatchdogFinding: Sendable, Equatable {
    /// Mã bản ghi: `stall` ghi lúc vượt ngưỡng và lúc hết dùng chung một mã, để nhật ký giữ dòng sau.
    public var id: UUID
    public var kind: IncidentKind
    /// Mốc bắt đầu, theo đồng hồ thức của bên gọi (giây).
    public var startedAt: TimeInterval
    /// Giây; `nil` khi nghẽn còn đang diễn ra.
    public var duration: Double?

    public init(id: UUID, kind: IncidentKind, startedAt: TimeInterval, duration: Double?) {
        self.id = id
        self.kind = kind
        self.startedAt = startedAt
        self.duration = duration
    }

    /// Nghẽn đã hết (có thời lượng).
    public var hasEnded: Bool { duration != nil }
}

/// Phần thuần của bộ canh luồng chính (TR.4 PR 2): nhận mẫu mốc bận, rảnh do luồng canh đọc mỗi 50 ms, bỏ mẫu khi
/// máy vừa ngủ hoặc chính luồng canh bị dừng (trình gỡ lỗi, máy quá tải), rồi đưa vào ``StallDetector``.
///
/// - Hai đồng hồ: `uptime` không chạy khi máy ngủ, `continuous` chạy cả khi ngủ. Chênh giữa hai đồng hồ từ mẫu trước
///   tới mẫu này vượt ``sleepTolerance`` là máy vừa ngủ.
/// - Hai mẫu cách nhau quá ``maxGap`` (đo bằng `uptime`): luồng canh đã bị dừng (trình gỡ lỗi dừng chương trình), không
///   biết được luồng chính có thật sự nghẽn không.
/// - Cả hai trường hợp: bỏ lần bận đang theo dõi, không ghi gì cho lần bận đó.
public struct WatchdogSampler: Sendable {
    /// Chu kỳ lấy mẫu của luồng canh.
    public static let interval: TimeInterval = 0.05
    /// Hai mẫu cách nhau quá chừng này: bỏ mẫu.
    public static let maxGap: TimeInterval = 1
    /// Chênh giữa hai đồng hồ quá chừng này: máy vừa ngủ.
    public static let sleepTolerance: TimeInterval = 0.25

    private var detector: StallDetector
    private var previous: (uptime: TimeInterval, continuous: TimeInterval)?
    /// Lần bận bị bỏ (vì khoảng hở): còn thấy mốc này thì coi như đang nghỉ.
    private var ignoredBusySince: TimeInterval?
    /// `stall` đã ghi lúc vượt ngưỡng, chờ ghi lúc hết.
    private var announced: (start: TimeInterval, id: UUID, kind: IncidentKind)?
    /// Số mẫu đã bỏ (cho test và số đo).
    public private(set) var discardedSamples = 0

    public init(limits: StallLimits = .standard) {
        detector = StallDetector(limits: limits)
    }

    /// Đưa một mẫu vào; trả các phát hiện cần ghi. Không cấp phát khi không có gì.
    ///
    /// - Parameters:
    ///   - busySince: mốc luồng chính bắt đầu bận, `nil` khi đang nghỉ (đồng hồ `uptime`).
    ///   - lastBusyEnded: mốc lần bận gần nhất kết thúc (đồng hồ `uptime`).
    ///   - uptime: mốc lấy mẫu theo đồng hồ không chạy khi ngủ.
    ///   - continuous: mốc lấy mẫu theo đồng hồ chạy cả khi ngủ.
    public mutating func sample(
        busySince: TimeInterval?, lastBusyEnded: TimeInterval?, uptime: TimeInterval, continuous: TimeInterval
    ) -> [WatchdogFinding] {
        defer { previous = (uptime, continuous) }
        if let previous {
            let awake = uptime - previous.uptime
            let total = continuous - previous.continuous
            if awake > Self.maxGap || awake < 0 || total - awake > Self.sleepTolerance {
                discardedSamples += 1
                detector = StallDetector(limits: detector.limits)
                ignoredBusySince = busySince
                // Dò lỗi 25/12, R10: lần nghẽn đã ghi dòng "bắt đầu" được đóng tại mẫu hợp lệ cuối, để lần mở sau không
                // đọc nó thành lần treo không chạy lại được.
                guard let open = announced else { return [] }
                announced = nil
                let duration = max(previous.uptime - open.start, 0)
                return [WatchdogFinding(id: open.id, kind: open.kind, startedAt: open.start, duration: duration)]
            }
        }
        var busy = busySince
        if let ignored = ignoredBusySince {
            if busy == ignored {
                busy = nil
            } else {
                ignoredBusySince = nil
            }
        }
        let events = detector.observe(busySince: busy, lastBusyEnded: lastBusyEnded, now: uptime)
        guard !events.isEmpty else { return [] }
        var findings: [WatchdogFinding] = []
        for event in events {
            switch event {
            case .began(let kind, let start):
                let id = UUID()
                announced = (start, id, kind)
                findings.append(WatchdogFinding(id: id, kind: kind, startedAt: start, duration: nil))
            case .ended(let kind, let start, let duration):
                var id = UUID()
                if let current = announced, current.start == start {
                    id = current.id
                    announced = nil
                }
                findings.append(WatchdogFinding(id: id, kind: kind, startedAt: start, duration: duration))
            }
        }
        return findings
    }
}
