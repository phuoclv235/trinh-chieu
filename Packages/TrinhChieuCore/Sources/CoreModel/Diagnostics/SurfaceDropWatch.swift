import Foundation

/// Theo dõi một đầu ra bề mặt (ghi hình, camera ảo gửi Zoom, Hình chia sẻ) bỏ nhịp vì bên nhận chậm, để hình đứng
/// không im lặng (dò lỗi 25/12, M19).
///
/// Vòng vẽ báo mỗi nhịp đã giao hay đã bỏ. Bỏ liên tục từ ``threshold`` thì trả ``Change/started`` một lần; giao lại
/// được thì trả ``Change/recovered`` kèm thời lượng. Mỗi đầu ra báo "đang bỏ" tối đa một lần mỗi ``cooldown``; đợt
/// ngắn hơn ngưỡng không báo gì. Thuần, không khoá: chỉ gọi trên hàng đợi của vòng vẽ.
public struct SurfaceDropWatch: Sendable {
    public enum Change: Sendable, Equatable {
        /// Bắt đầu một đợt bỏ nhịp dài; `dropped` là số nhịp đã bỏ tới lúc báo.
        case started(dropped: Int)
        /// Hết đợt đã báo; `duration` tính từ nhịp bỏ đầu tiên, `dropped` là tổng số nhịp bỏ.
        case recovered(duration: TimeInterval, dropped: Int)
    }

    public static let defaultThreshold: TimeInterval = 1
    public static let defaultCooldown: TimeInterval = 60

    public let threshold: TimeInterval
    public let cooldown: TimeInterval
    private var firstDrop: TimeInterval?
    private var dropped = 0
    private var reported = false
    private var lastReport: TimeInterval?

    public init(threshold: TimeInterval = defaultThreshold, cooldown: TimeInterval = defaultCooldown) {
        self.threshold = threshold
        self.cooldown = cooldown
    }

    /// Một nhịp bị bỏ lúc `now` (giây đơn điệu).
    public mutating func drop(at now: TimeInterval) -> Change? {
        let start = firstDrop ?? now
        firstDrop = start
        dropped += 1
        guard !reported, now - start >= threshold else { return nil }
        if let lastReport, now - lastReport < cooldown { return nil }
        reported = true
        lastReport = now
        return .started(dropped: dropped)
    }

    /// Một nhịp đã giao lúc `now`.
    public mutating func delivered(at now: TimeInterval) -> Change? {
        defer {
            firstDrop = nil
            dropped = 0
            reported = false
        }
        guard reported, let firstDrop else { return nil }
        return .recovered(duration: now - firstDrop, dropped: dropped)
    }
}
