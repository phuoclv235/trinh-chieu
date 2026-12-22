import Foundation

extension NodeMediaThrottle.Limits {
    /// Đường xa, nút LIVE bật: 1 lượt, 2 Mb/s (nhường đường lên của hội trường cho tiếng và hình).
    public static let farLive = NodeMediaThrottle.Limits(maxConcurrent: 1, bytesPerSecond: 250_000)

    /// Đường xa, không chiếu: 1 lượt, tốc độ theo "Tốc độ chép media tối đa" (`nil` là Không giới hạn).
    public static func farIdle(megabitsPerSecond: Int?) -> NodeMediaThrottle.Limits {
        NodeMediaThrottle.Limits(
            maxConcurrent: 1, bytesPerSecond: megabitsPerSecond.map { Double(max($0, 1)) * 125_000 })
    }
}

/// Hãm việc chép media sang các máy con ở đường xa (TM.14, mục 6): mỗi máy con một ``NodeMediaThrottle`` riêng, không
/// chung với máy nội bộ. Khi nút LIVE bật mà đường của máy con đang yếu thì dừng hẳn (`503`, chờ
/// ``weakRetryAfter`` giây); lượt đang chép dừng sau khúc hiện tại, máy con nối tiếp sau bằng `Range`.
public actor NodeFarMediaThrottle {
    /// Các mức của "Tốc độ chép media tối đa" (Mb/s), ngoài Không giới hạn.
    public static let megabitChoices = [4, 8, 16, 32]
    public static let defaultMegabits = 16
    /// Giây máy con chờ trước khi hỏi lại khi đường yếu.
    public static let weakRetryAfter = 30
    /// Khúc gửi nhỏ hơn mạng nội bộ: một khúc 256 KB chiếm đường lên hẹp đủ lâu để làm khựng tiếng.
    static let chunkSize = 32 * 1024

    private let clock: @Sendable () -> Date
    private var isLive: Bool
    private var weak: Set<NodeID> = []
    /// Máy con vừa bị giảm trần tốc độ (TM.17).
    private var yielding: Set<NodeID> = []
    /// Mức riêng của từng máy con; không có là ``defaultMegabits``.
    private var idleLimits: [NodeID: NodeMediaThrottle.Limits] = [:]
    private var throttles: [NodeID: NodeMediaThrottle] = [:]

    public init(isLive: Bool = false, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.isLive = isLive
        self.clock = clock
    }

    public func setLive(_ value: Bool) async {
        isLive = value
        for (nodeID, throttle) in throttles {
            await throttle.setLimits(limits(for: nodeID))
        }
    }

    /// "Tốc độ chép media tối đa" của một máy con khi không chiếu; `nil` là Không giới hạn.
    public func setIdleRate(megabitsPerSecond: Int?, for nodeID: NodeID) async {
        idleLimits[nodeID] = .farIdle(megabitsPerSecond: megabitsPerSecond)
        await throttles[nodeID]?.setLimits(limits(for: nodeID))
    }

    /// Các máy con đang "Đường yếu" (``NodeStatus/linkGrade``), thay cả danh sách.
    public func setWeak(_ nodes: Set<NodeID>) {
        weak = nodes
    }

    /// Các máy con vừa bị giảm trần tốc độ (``NodeFarInputPlanner/Plan/yielding``, TM.17), thay cả danh sách: dừng chép kể
    /// cả khi không LIVE, nhường đường cho hình đang gửi.
    public func setYielding(_ nodes: Set<NodeID>) {
        yielding = nodes
    }

    /// Máy con bị gỡ.
    public func forget(_ nodeID: NodeID) {
        weak.remove(nodeID)
        yielding.remove(nodeID)
        idleLimits[nodeID] = nil
        throttles[nodeID] = nil
    }

    /// Được chép lúc này không.
    public func admits(_ nodeID: NodeID) -> Bool {
        !(isLive && weak.contains(nodeID)) && !yielding.contains(nodeID)
    }

    public func throttle(for nodeID: NodeID) -> NodeMediaThrottle {
        if let throttle = throttles[nodeID] {
            return throttle
        }
        let throttle = NodeMediaThrottle(limits: limits(for: nodeID), clock: clock)
        throttles[nodeID] = throttle
        return throttle
    }

    private func limits(for nodeID: NodeID) -> NodeMediaThrottle.Limits {
        isLive ? .farLive : idleLimits[nodeID] ?? .farIdle(megabitsPerSecond: Self.defaultMegabits)
    }
}
