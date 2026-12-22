import Foundation
import Synchronization

/// Mức tiếng trái, phải cho thanh mức trên giao diện (TM.15 PR 3). Một luồng ghi (luồng kéo mẫu của loa ở máy con, hàng
/// đợi nén ở máy chủ), một nơi đọc (giao diện, tối đa 15 lần mỗi giây). Bên ghi không khoá, không cấp phát: chỉ so và ghi
/// một số nguyên tử.
public final class NodeAudioLevelMeter: Sendable {
    public struct Levels: Sendable, Equatable {
        /// Đỉnh mẫu, 0...1.
        public var left: Float
        public var right: Float

        public static let silent = Levels(left: 0, right: 0)

        public init(left: Float, right: Float) {
            self.left = left
            self.right = right
        }
    }

    /// Mỗi lần đọc không có tiếng mới, mức cũ còn lại chừng này phần: thanh tụt êm, không nhấp nháy.
    static let decay: Float = 0.7
    /// Dưới mức này coi như im.
    static let floor: Float = 0.001

    private let left = Atomic<UInt32>(0)
    private let right = Atomic<UInt32>(0)
    private let shownLeft = Atomic<UInt32>(0)
    private let shownRight = Atomic<UInt32>(0)

    public init() {}

    /// Ghi đỉnh của một khối; giữ số lớn nhất tới lần đọc kế.
    public func note(left peakLeft: Float, right peakRight: Float) {
        Self.raise(left, to: peakLeft)
        Self.raise(right, to: peakRight)
    }

    /// Đo đỉnh của một khối rồi ghi.
    public func note(left samplesLeft: UnsafePointer<Float>, right samplesRight: UnsafePointer<Float>, frames: Int) {
        var peakLeft: Float = 0
        var peakRight: Float = 0
        var index = 0
        while index < frames {
            peakLeft = max(peakLeft, abs(samplesLeft[index]))
            peakRight = max(peakRight, abs(samplesRight[index]))
            index += 1
        }
        note(left: peakLeft, right: peakRight)
    }

    /// Mức cao nhất từ lần đọc trước, tụt dần khi không còn tiếng.
    public func read() -> Levels {
        Levels(left: Self.take(left, shown: shownLeft), right: Self.take(right, shown: shownRight))
    }

    /// Đóng thiết bị: thanh mức về 0 ngay.
    public func reset() {
        left.store(0, ordering: .relaxed)
        right.store(0, ordering: .relaxed)
        shownLeft.store(0, ordering: .relaxed)
        shownRight.store(0, ordering: .relaxed)
    }

    private static func raise(_ cell: borrowing Atomic<UInt32>, to peak: Float) {
        let value = peak.isFinite ? min(max(peak, 0), 1) : 0
        guard value > Float(bitPattern: cell.load(ordering: .relaxed)) else {
            return
        }
        cell.store(value.bitPattern, ordering: .relaxed)
    }

    private static func take(_ cell: borrowing Atomic<UInt32>, shown: borrowing Atomic<UInt32>) -> Float {
        let fresh = Float(bitPattern: cell.exchange(0, ordering: .relaxed))
        let held = Float(bitPattern: shown.load(ordering: .relaxed)) * decay
        let level = max(fresh, held)
        let next = level < floor ? 0 : level
        shown.store(next.bitPattern, ordering: .relaxed)
        return next
    }

    /// Phần thanh được tô (0...1) theo thang dB từ -48 tới 0, và có sát trần không (từ -3 dB).
    public static func bar(_ level: Float) -> (fraction: Double, isHot: Bool) {
        guard level.isFinite, level > 0 else {
            return (0, false)
        }
        let decibels = 20 * log10(Double(min(level, 1)))
        return (min(max((decibels + 48) / 48, 0), 1), decibels >= -3)
    }
}

/// Số lần hụt tiếng trong 30 phút gần nhất cho dòng "Tiếng của máy này" ở cửa sổ máy con. Nhận số đếm cộng dồn mỗi giây;
/// chỉ nhớ phút nào có hụt nên không phình.
public struct NodeUnderrunHistory: Sendable, Equatable {
    public static let window: TimeInterval = 1_800
    static let bucket: TimeInterval = 60

    private struct Entry: Sendable, Equatable {
        var at: TimeInterval
        var count: Int
    }

    private var startedAt: TimeInterval?
    private var last = 0
    private var entries: [Entry] = []

    public init() {}

    /// `total` nhỏ đi (bộ phát dựng lại) thì tính lại từ 0.
    public mutating func sample(total: Int, now: TimeInterval) {
        guard now.isFinite else {
            return
        }
        if startedAt == nil {
            startedAt = now
            last = max(total, 0)
        }
        let change = total >= last ? total - last : max(total, 0)
        last = max(total, 0)
        entries.removeAll { now - $0.at > Self.window }
        guard change > 0 else {
            return
        }
        if let index = entries.indices.last, now - entries[index].at < Self.bucket {
            entries[index].count += change
        } else {
            entries.append(Entry(at: now, count: change))
        }
    }

    /// Số lần hụt và số phút đã theo dõi (1...30); `nil` khi chưa theo dõi lần nào.
    public func summary(now: TimeInterval) -> (count: Int, minutes: Int)? {
        guard let startedAt, now.isFinite else {
            return nil
        }
        let elapsed = min(max(now - startedAt, 0), Self.window)
        let count = entries.filter { now - $0.at <= Self.window }.reduce(0) { $0 + $1.count }
        return (count, max(Int(elapsed / 60), 1))
    }
}
