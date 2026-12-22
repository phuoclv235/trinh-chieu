import Foundation

/// Nhịp thử nối lại của máy con khi mất kết nối với máy chủ (giai đoạn 2b, mục 6): 0,5, 1, 2, 4 giây rồi 5 giây một
/// lần mãi. Máy con không bao giờ thôi thử; màn của nó giữ cảnh đang chiếu trong lúc chờ.
public struct NodeReconnectPolicy: Sendable, Hashable {
    public static let delays: [TimeInterval] = [0.5, 1, 2, 4]
    public static let steadyDelay: TimeInterval = 5

    private var attempt = 0

    public init() {}

    /// Thời gian chờ trước lần thử kế tiếp.
    public mutating func nextDelay() -> TimeInterval {
        defer { attempt = min(attempt + 1, Self.delays.count) }
        return attempt < Self.delays.count ? Self.delays[attempt] : Self.steadyDelay
    }

    /// Nối được rồi: lần mất kết nối sau bắt đầu lại từ 0,5 giây.
    public mutating func reset() {
        attempt = 0
    }
}

/// Tình trạng đường nối tới một máy con, theo lần cuối nghe được nó (chấm trên máy chủ).
public enum NodeLinkHealth: String, Sendable, Hashable, CaseIterable {
    /// Xanh: nghe được dưới 3 giây trước (đường xa: 5).
    case online
    /// Vàng: 3 đến dưới 10 giây (đường xa: 5 đến dưới 15).
    case lagging
    /// Đỏ: từ 10 giây (đường xa: 15).
    case offline

    public static let laggingAfter: TimeInterval = 3
    public static let offlineAfter: TimeInterval = 10

    /// Ngưỡng theo đường nối (TM.14, mục 5.4).
    public static func laggingAfter(_ link: NodeLink) -> TimeInterval {
        link == .far ? 5 : laggingAfter
    }

    public static func offlineAfter(_ link: NodeLink) -> TimeInterval {
        link == .far ? 15 : offlineAfter
    }

    /// Số âm (đồng hồ lùi, vừa nghe xong) coi như vừa nghe: `online`. Số không hữu hạn (NaN, vô cực: chưa từng nghe)
    /// coi như `offline`.
    public static func health(secondsSinceLastHeard seconds: TimeInterval, link: NodeLink = .lan) -> NodeLinkHealth {
        guard seconds.isFinite else {
            return .offline
        }
        if seconds < laggingAfter(link) {
            return .online
        }
        return seconds < offlineAfter(link) ? .lagging : .offline
    }
}
