import Foundation

/// Đồng hồ của mảng đèn, giây, đơn điệu (TL.3 mục 6). Bộ điều phối đặt `ActiveSource.activatedAt` theo đồng hồ này và
/// vòng gửi dùng CHÍNH đồng hồ này cho `LightingEngine.render(at:)`; hai đồng hồ khác nhau là quãng mờ lệch.
public protocol LightingClock: Sendable {
    func now() -> Double
}

/// Nơi nhận ảnh chụp của bộ điều phối (vòng gửi `LightingRunner` ở `LightingIO`, hoặc bộ ghi trong test).
public protocol LightingSnapshotSink: Sendable {
    func submit(_ snapshot: LightingSnapshot)
}

/// Đồng hồ đơn điệu của hệ thống (không lùi khi đổi giờ máy).
public struct MonotonicLightingClock: LightingClock {
    public init() {}

    public func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
}

/// Đồng hồ chỉnh tay cho test.
public final class ManualLightingClock: LightingClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Double

    public init(_ start: Double = 0) { current = start }

    public func now() -> Double {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    public func set(_ value: Double) {
        lock.lock()
        current = value
        lock.unlock()
    }

    public func advance(_ seconds: Double) {
        lock.lock()
        current += seconds
        lock.unlock()
    }
}
