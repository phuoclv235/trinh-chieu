import Foundation

/// Kết luận của ``MemoryTrendDetector``.
public enum MemoryTrendFinding: Sendable, Hashable {
    /// Bộ nhớ tăng đều quá ngưỡng suốt cửa sổ quan sát; `megabytesPerMinute` là độ dốc đo được.
    case steadyGrowth(megabytesPerMinute: Double)
    /// Bộ nhớ của app vượt ngưỡng so với bộ nhớ máy; `fraction` là tỉ lệ 0...1.
    case highUsage(fraction: Double)

    /// Sự kiện tương ứng của Sổ sự kiện.
    public func event(at date: Date) -> DiagnosticEvent {
        switch self {
        case .steadyGrowth(let rate):
            return DiagnosticEvent(at: date, code: .diagMemoryGrowth, value: (rate * 10).rounded() / 10)
        case .highUsage(let fraction):
            return DiagnosticEvent(at: date, code: .diagMemoryHigh, value: (fraction * 1_000).rounded() / 10)
        }
    }
}

/// Bộ dò bộ nhớ tăng đều (TR.9 mục 3.4): bắt rò rỉ chậm như vụ 5,3 MB mỗi phút ngày 25/12 trước khi app chậm hay văng.
///
/// Bộ đo sức khoẻ đưa mẫu `phys_footprint` mỗi 10 giây. Bộ dò khớp đường thẳng (bình phương tối thiểu) qua các mẫu của
/// 20 phút gần nhất: dốc quá 2 MB mỗi phút và các mẫu bám sát đường thẳng (R² từ 0,6) thì báo "tăng đều" một lần cho
/// mỗi đợt; dốc xuống dưới nửa ngưỡng mới cho báo lại. Quá 80% bộ nhớ máy thì báo mạnh hơn, một lần cho tới khi xuống
/// dưới 70%. Mẫu cách nhau quá 60 giây (máy ngủ, app bị treo) thì bắt đầu lại cửa sổ. Ngưỡng là đề xuất, chỉnh sau
/// lần chạy thử dài TR.5.
public struct MemoryTrendDetector: Sendable {
    public struct Limits: Sendable, Hashable {
        public var window: TimeInterval
        public var growthMegabytesPerMinute: Double
        public var minimumFit: Double
        public var highFraction: Double
        public var highClearFraction: Double
        public var maxGap: TimeInterval

        public init(
            window: TimeInterval = 20 * 60, growthMegabytesPerMinute: Double = 2, minimumFit: Double = 0.6,
            highFraction: Double = 0.8, highClearFraction: Double = 0.7, maxGap: TimeInterval = 60
        ) {
            self.window = window
            self.growthMegabytesPerMinute = growthMegabytesPerMinute
            self.minimumFit = minimumFit
            self.highFraction = highFraction
            self.highClearFraction = highClearFraction
            self.maxGap = maxGap
        }

        public static let standard = Limits()
    }

    public let limits: Limits
    /// Bộ nhớ vật lý của máy (byte); 0 là không biết, bỏ phép kiểm "gần hết bộ nhớ".
    public let physicalMemory: UInt64
    private var samples: [(time: Date, megabytes: Double)] = []
    private var growthReported = false
    private var highReported = false

    public init(physicalMemory: UInt64, limits: Limits = .standard) {
        self.physicalMemory = physicalMemory
        self.limits = limits
    }

    /// Độ dốc gần nhất (MB mỗi phút) khi cửa sổ đã đủ dài; cho Bảng Tình trạng.
    public private(set) var currentSlope: Double?

    /// Nhận một mẫu; trả các kết luận mới (thường là rỗng).
    public mutating func observe(footprint bytes: UInt64, at time: Date) -> [MemoryTrendFinding] {
        var findings: [MemoryTrendFinding] = []
        let megabytes = Double(bytes) / 1_048_576
        if let last = samples.last {
            let gap = time.timeIntervalSince(last.time)
            if gap <= 0 { return [] }  // mẫu lùi giờ hay trùng: bỏ
            if gap > limits.maxGap { samples.removeAll() }
        }
        samples.append((time, megabytes))
        let cutoff = time.addingTimeInterval(-limits.window)
        if let firstKept = samples.firstIndex(where: { $0.time >= cutoff }), firstKept > 0 {
            // Giữ một mẫu ngay trước mốc cắt để cửa sổ phủ đủ 20 phút.
            samples.removeFirst(firstKept - 1)
        }

        if physicalMemory > 0 {
            let fraction = Double(bytes) / Double(physicalMemory)
            if fraction >= limits.highFraction, !highReported {
                highReported = true
                findings.append(.highUsage(fraction: fraction))
            } else if fraction < limits.highClearFraction {
                highReported = false
            }
        }

        guard let first = samples.first, time.timeIntervalSince(first.time) >= limits.window, samples.count >= 3,
            let fit = Self.fit(samples)
        else {
            currentSlope = nil
            return findings
        }
        currentSlope = fit.slope
        if fit.slope >= limits.growthMegabytesPerMinute, fit.r2 >= limits.minimumFit {
            if !growthReported {
                growthReported = true
                findings.append(.steadyGrowth(megabytesPerMinute: fit.slope))
            }
        } else if fit.slope < limits.growthMegabytesPerMinute / 2 {
            growthReported = false
        }
        return findings
    }

    /// Đường thẳng bình phương tối thiểu: dốc (MB mỗi phút) và R².
    private static func fit(_ samples: [(time: Date, megabytes: Double)]) -> (slope: Double, r2: Double)? {
        guard let origin = samples.first?.time else { return nil }
        let xs = samples.map { $0.time.timeIntervalSince(origin) / 60 }
        let ys = samples.map(\.megabytes)
        let n = Double(samples.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        var sxx = 0.0
        var sxy = 0.0
        var syy = 0.0
        for (x, y) in zip(xs, ys) {
            sxx += (x - meanX) * (x - meanX)
            sxy += (x - meanX) * (y - meanY)
            syy += (y - meanY) * (y - meanY)
        }
        guard sxx > 0 else { return nil }
        let slope = sxy / sxx
        let r2 = syy > 0 ? (sxy * sxy) / (sxx * syy) : 0
        guard slope.isFinite, r2.isFinite else { return nil }
        return (slope, r2)
    }
}
