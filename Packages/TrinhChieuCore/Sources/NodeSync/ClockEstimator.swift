import Foundation

/// Một lần đo đồng hồ (`POST /node/clock`), kiểu NTP.
///
/// `t1`, `t4` là đồng hồ đơn điệu của máy con (giây từ lúc máy khởi động, không nhảy khi máy chỉnh giờ); `t2`, `t3`
/// là giờ máy chủ lúc nhận và lúc trả lời.
public struct ClockSample: Sendable, Hashable {
    /// Máy con gửi.
    public var t1: TimeInterval
    /// Máy chủ nhận.
    public var t2: Date
    /// Máy chủ trả lời.
    public var t3: Date
    /// Máy con nhận trả lời.
    public var t4: TimeInterval

    public init(t1: TimeInterval, t2: Date, t3: Date, t4: TimeInterval) {
        self.t1 = t1
        self.t2 = t2
        self.t3 = t3
        self.t4 = t4
    }

    /// Thời gian trên đường đi và về, không tính lúc máy chủ xử lý.
    public var roundTrip: TimeInterval {
        (t4 - t1) - t3.timeIntervalSince(t2)
    }

    /// Giờ máy chủ (giây từ 1970) trừ đồng hồ của máy con, lấy ở trung điểm hai phía.
    public var offset: TimeInterval {
        let master = (t2.timeIntervalSince1970 + t3.timeIntervalSince1970) / 2
        let node = (t1 + t4) / 2
        return master - node
    }
}

/// Ước lượng hiện tại của `ClockEstimator`.
public struct ClockEstimate: Sendable, Hashable {
    /// Giờ máy chủ (giây từ 1970) = đồng hồ máy con + `offset`.
    public var offset: TimeInterval
    /// Sai số: nửa thời gian khứ hồi nhanh nhất.
    public var uncertainty: TimeInterval
    /// Thời gian khứ hồi nhanh nhất trong cửa sổ.
    public var roundTrip: TimeInterval
    /// Số mẫu trong cửa sổ.
    public var sampleCount: Int

    public init(offset: TimeInterval, uncertainty: TimeInterval, roundTrip: TimeInterval, sampleCount: Int) {
        self.offset = offset
        self.uncertainty = uncertainty
        self.roundTrip = roundTrip
        self.sampleCount = sampleCount
    }
}

/// Ước lượng độ lệch giữa đồng hồ máy chủ và đồng hồ đơn điệu của máy con (giai đoạn 2b, mục 4.3). Thuần: không tự
/// đọc giờ, mẫu do tầng mạng đo rồi đưa vào.
///
/// Giữ 16 mẫu gần nhất; chỉ tin mẫu có thời gian khứ hồi không quá 1,5 lần mẫu nhanh nhất (cộng 0,5 ms cho nhiễu đo);
/// lấy trung vị độ lệch của các mẫu đó. Độ lệch nhảy quá 50 ms (máy chủ vừa chỉnh giờ) chỉ được nhận khi ba mẫu liên
/// tiếp cùng nói vậy; một mẫu lệch đơn lẻ không làm video nhảy.
public struct ClockEstimator: Sendable {
    public static let windowSize = 16
    public static let maxRoundTrip: TimeInterval = 2
    public static let jumpThreshold: TimeInterval = 0.05
    public static let jumpConfirmations = 3
    public static let burstSamples = 8
    public static let burstDelay: TimeInterval = 0.05
    public static let steadyDelay: TimeInterval = 2

    private struct Measured: Sendable, Hashable {
        var offset: TimeInterval
        var roundTrip: TimeInterval
    }

    private var window: [Measured] = []
    /// Các mẫu liên tiếp lệch xa ước lượng, chờ đủ ba để nhận là đồng hồ máy chủ đã nhảy.
    private var jumpCandidates: [Measured] = []
    /// Số mẫu hợp lệ kể từ lần `reset()` gần nhất (quyết nhịp đo).
    private var validSinceReset = 0

    public init() {}

    /// Thêm một mẫu. `false` khi mẫu hỏng (số không hữu hạn, thời gian lùi, khứ hồi âm hoặc quá 2 giây) và bị bỏ.
    @discardableResult
    public mutating func add(_ sample: ClockSample) -> Bool {
        let t2 = sample.t2.timeIntervalSince1970
        let t3 = sample.t3.timeIntervalSince1970
        guard sample.t1.isFinite, sample.t4.isFinite, t2.isFinite, t3.isFinite,
            sample.t4 >= sample.t1, t3 >= t2
        else {
            return false
        }
        let roundTrip = sample.roundTrip
        let offset = sample.offset
        guard roundTrip.isFinite, offset.isFinite, roundTrip >= 0, roundTrip <= Self.maxRoundTrip else {
            return false
        }
        validSinceReset += 1
        let measured = Measured(offset: offset, roundTrip: roundTrip)
        guard let current = estimate else {
            append(measured)
            return true
        }
        // Mẫu chậm có thể lệch tới nửa khứ hồi của nó mà không phải đồng hồ nhảy: chỉ coi là nhảy khi lệch quá
        // ngưỡng cộng phần đó.
        let limit = Self.jumpThreshold + roundTrip / 2
        if abs(offset - current.offset) <= limit {
            jumpCandidates = []
            append(measured)
            return true
        }
        jumpCandidates.append(measured)
        if jumpCandidates.count > Self.jumpConfirmations {
            jumpCandidates.removeFirst(jumpCandidates.count - Self.jumpConfirmations)
        }
        if jumpCandidates.count == Self.jumpConfirmations {
            let offsets = jumpCandidates.map(\.offset)
            if let low = offsets.min(), let high = offsets.max(), high - low <= Self.jumpThreshold {
                window = jumpCandidates
                jumpCandidates = []
            }
        }
        return true
    }

    /// Bắt đầu lại (gọi khi nối lại): xoá cửa sổ, đo dồn lại từ đầu.
    public mutating func reset() {
        window = []
        jumpCandidates = []
        validSinceReset = 0
    }

    /// Chờ bao lâu rồi đo mẫu kế: 50 ms tới khi đủ 8 mẫu hợp lệ kể từ `reset()`, sau đó 2 giây.
    public func nextSampleDelay() -> TimeInterval {
        validSinceReset < Self.burstSamples ? Self.burstDelay : Self.steadyDelay
    }

    public var estimate: ClockEstimate? {
        guard let fastest = window.map(\.roundTrip).min() else {
            return nil
        }
        let limit = fastest * 1.5 + 0.0005
        let trusted = window.filter { $0.roundTrip <= limit }.map(\.offset).sorted()
        guard !trusted.isEmpty else {
            return nil
        }
        let middle = trusted.count / 2
        let median = trusted.count % 2 == 1 ? trusted[middle] : (trusted[middle - 1] + trusted[middle]) / 2
        return ClockEstimate(offset: median, uncertainty: fastest / 2, roundTrip: fastest, sampleCount: window.count)
    }

    /// Giờ máy chủ ứng với một mốc đồng hồ đơn điệu của máy con; `nil` khi chưa có ước lượng.
    public func masterDate(atNodeUptime uptime: TimeInterval) -> Date? {
        guard let estimate, uptime.isFinite else {
            return nil
        }
        return Date(timeIntervalSince1970: uptime + estimate.offset)
    }

    /// Mốc đồng hồ đơn điệu của máy con ứng với một giờ máy chủ; `nil` khi chưa có ước lượng.
    public func nodeUptime(forMasterDate date: Date) -> TimeInterval? {
        guard let estimate else {
            return nil
        }
        let value = date.timeIntervalSince1970 - estimate.offset
        return value.isFinite ? value : nil
    }

    public var report: NodeClockReport? {
        estimate.map {
            NodeClockReport(
                offset: $0.offset, roundTrip: $0.roundTrip, uncertainty: $0.uncertainty, samples: $0.sampleCount)
        }
    }

    private mutating func append(_ measured: Measured) {
        window.append(measured)
        if window.count > Self.windowSize {
            window.removeFirst(window.count - Self.windowSize)
        }
    }
}
