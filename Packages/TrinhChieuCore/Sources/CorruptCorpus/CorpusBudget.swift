import Foundation

#if canImport(Darwin)
    import Darwin
#endif

/// Thời hạn và trần bộ nhớ khi chạy một biến thể qua bên được thử (TR.6 mục 2).
public enum CorpusBudget {
    /// Thời hạn cho một tệp ở bộ đọc lõi (TR.6: 2 giây mỗi tệp).
    public static let coreFileSeconds = 2.0
    /// Thời hạn cho một tệp media (TR.6: 5 giây, bằng thời hạn mở tệp khi chiếu).
    public static let mediaFileSeconds = 5.0
    /// Trần bộ nhớ thêm cho một tệp (TR.6: 200 MB).
    public static let memoryGrowthBytes = 200 * 1_024 * 1_024

    /// Hệ số nhân thời hạn: 1 khi chạy thường; Thread Sanitizer chậm 5 đến 15 lần nên `scripts/check.sh --tsan`
    /// đặt `TRINHCHIEU_TIME_FACTOR=10`.
    public static var timeFactor: Double {
        let raw = ProcessInfo.processInfo.environment["TRINHCHIEU_TIME_FACTOR"] ?? ""
        guard let value = Double(raw), value >= 1 else { return 1 }
        return value
    }

    /// Số vòng của một bộ thử ngẫu nhiên: `full` khi chạy thường, `tsan` khi chạy dưới Thread Sanitizer
    /// (`scripts/check.sh --tsan` đặt `TRINHCHIEU_FUZZ_LIMIT`). Dưới TSan, runtime Swift trên Linux lấy khoá ở mọi lần
    /// tra metadata kiểu generic, nên một vòng lặp nóng ở bản debug làm cả bể luồng async của bộ test đứng chờ
    /// (docs/nhat-ky-loi-ci.md CI-71). CI thường vẫn chạy đủ `full` vòng.
    public static func rounds(_ full: Int, tsan: Int) -> Int {
        ProcessInfo.processInfo.environment["TRINHCHIEU_FUZZ_LIMIT"] == nil ? full : min(full, max(1, tsan))
    }

    /// Đỉnh bộ nhớ thường trú của tiến trình tới giờ, theo byte (`nil` khi hệ điều hành không cho đọc).
    public static func peakResidentBytes() -> Int? {
        #if canImport(Darwin)
            var usage = rusage()
            guard getrusage(RUSAGE_SELF, &usage) == 0 else { return nil }
            // macOS ghi ru_maxrss theo byte.
            return Int(usage.ru_maxrss)
        #else
            // Linux: dòng "VmHWM:   12345 kB" của /proc/self/status là đỉnh bộ nhớ thường trú.
            guard let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return nil }
            for line in status.split(separator: "\n") where line.hasPrefix("VmHWM:") {
                let digits = line.filter(\.isNumber)
                return Int(digits).map { $0 * 1_024 }
            }
            return nil
        #endif
    }

    /// Kết quả đo một lần chạy.
    public struct Measurement: Sendable, CustomStringConvertible {
        public var seconds: Double
        /// Đỉnh bộ nhớ của tiến trình tăng thêm bao nhiêu byte trong lúc chạy. Đỉnh chỉ tăng, nên số này là cận dưới
        /// của bộ nhớ lần chạy dùng thêm; đủ để bắt bộ đọc cấp phát theo kích thước khai báo trong phần đầu tệp.
        public var peakGrowthBytes: Int

        public var description: String {
            let milliseconds = Int((seconds * 1_000).rounded())
            return "\(milliseconds) ms, đỉnh bộ nhớ tăng \(peakGrowthBytes / 1_048_576) MB"
        }

        /// Trong thời hạn `limitSeconds` (đã nhân ``CorpusBudget/timeFactor``) và trần bộ nhớ.
        public func isWithin(limitSeconds: Double) -> Bool {
            seconds <= limitSeconds * CorpusBudget.timeFactor && peakGrowthBytes <= CorpusBudget.memoryGrowthBytes
        }
    }

    /// Chạy `body`, đo thời gian và đỉnh bộ nhớ tăng thêm.
    public static func measure<T>(_ body: () throws -> T) rethrows -> (value: T, measurement: Measurement) {
        let stopwatch = Stopwatch()
        let value = try body()
        return (value, stopwatch.stop())
    }

    /// Đồng hồ bấm cho việc bất đồng bộ (tạo trước, ``stop()`` sau), để không phải chuyển một bao đóng giữa các
    /// vùng cô lập của Swift 6.
    public struct Stopwatch: Sendable {
        private let start: ContinuousClock.Instant
        private let peakBefore: Int

        public init() {
            peakBefore = CorpusBudget.peakResidentBytes() ?? 0
            start = ContinuousClock.now
        }

        public func stop() -> Measurement {
            let elapsed = start.duration(to: ContinuousClock.now)
            let peakAfter = CorpusBudget.peakResidentBytes() ?? peakBefore
            let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
            return Measurement(seconds: seconds, peakGrowthBytes: max(0, peakAfter - peakBefore))
        }
    }
}
