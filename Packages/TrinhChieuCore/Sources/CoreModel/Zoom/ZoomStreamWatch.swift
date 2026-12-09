import Foundation

/// Theo dõi từng luồng đã đăng ký (TZ.6, theo bản thử TZ.5): luồng im quá lâu thì đăng ký lại, luồng vừa huỷ thì chưa
/// đăng ký lại được ngay, ô mất hình giữ khung cuối rồi thành thẻ tên. Không đọc đồng hồ thật.
public struct ZoomStreamWatch: Sendable, Equatable {
    /// Luồng không có khung mới quá ngần này thì đăng ký lại (một người đăng ký lúc chưa bật hình đôi khi không tự có
    /// hình khi bật).
    public static let staleAfter: Duration = .seconds(6)
    /// Huỷ đăng ký chạy không đồng bộ: đăng ký lại ngay thì Zoom trả `WrongUsage`; đợi ngần này.
    public static let resubscribeCooldown: Duration = .seconds(5)
    /// Khung cuối mới hơn ngần này thì ô coi là đang sống.
    public static let liveWithin: Duration = .seconds(1)
    /// Mất hình thì giữ khung cuối ngần này rồi mới hiện thẻ tên.
    public static let holdLastFrame: Duration = .seconds(5)

    /// Ô nên hiện gì lúc này.
    public enum Display: Sendable, Equatable {
        /// Có khung mới gần đây.
        case live
        /// Mất hình chưa quá ``holdLastFrame``: giữ khung cuối.
        case holdingLastFrame
        /// Chưa có khung nào hoặc mất quá lâu: thẻ tên trên nền tối.
        case nameCard
    }

    private struct Entry: Sendable, Equatable {
        var subscribedAt: Duration
        var lastFrameAt: Duration?
    }

    private var active: [ZoomStreamKey: Entry] = [:]
    private var released: [ZoomStreamKey: Duration] = [:]

    public init() {}

    /// Cầu nối vừa đăng ký (hoặc đăng ký lại) luồng `key`.
    public mutating func subscribed(_ key: ZoomStreamKey, at now: Duration) {
        let lastFrame = active[key]?.lastFrameAt
        active[key] = Entry(subscribedAt: now, lastFrameAt: lastFrame)
        released[key] = nil
    }

    /// Có khung mới của luồng `key`. Luồng chưa đăng ký (khung tới muộn sau khi huỷ): bỏ qua.
    public mutating func frameArrived(_ key: ZoomStreamKey, at now: Duration) {
        guard active[key] != nil else {
            return
        }
        active[key]?.lastFrameAt = now
    }

    /// Cầu nối vừa huỷ luồng `key`.
    public mutating func unsubscribed(_ key: ZoomStreamKey, at now: Duration) {
        guard active.removeValue(forKey: key) != nil else {
            return
        }
        released[key] = now
    }

    /// Cầu nối chết hoặc vào lại phòng: mọi luồng của nó coi như đã huỷ, không có thời gian chờ (tiến trình mới).
    public mutating func bridgeRestarted(_ bridge: ZoomBridgeRole) {
        active = active.filter { $0.key.bridge != bridge }
        released = released.filter { $0.key.bridge != bridge }
    }

    /// Cặp vừa huỷ chưa hết thời gian chờ; đưa vào tham số `cooling` của ``ZoomSubscriptionPlanner``.
    public func cooling(at now: Duration) -> Set<ZoomStreamKey> {
        Set(released.filter { now - $0.value < Self.resubscribeCooldown }.map(\.key))
    }

    /// Bỏ mốc huỷ đã hết thời gian chờ (gọi định kỳ để bảng không lớn mãi).
    public mutating func prune(at now: Duration) {
        released = released.filter { now - $0.value < Self.resubscribeCooldown }
    }

    /// Luồng phải đăng ký lại: không có khung mới (hoặc chưa có khung nào) quá ``staleAfter`` kể từ khung cuối và kể từ
    /// lần đăng ký gần nhất. Theo thứ tự ổn định.
    public func stale(at now: Duration) -> [ZoomStreamKey] {
        active.filter { _, entry in
            let since = max(entry.subscribedAt, entry.lastFrameAt ?? entry.subscribedAt)
            return now - since > Self.staleAfter
        }
        .map(\.key)
        .sorted { ($0.bridge, $0.target) < ($1.bridge, $1.target) }
    }

    /// Ô của luồng `key` nên hiện gì.
    public func display(for key: ZoomStreamKey, at now: Duration) -> Display {
        guard let last = active[key]?.lastFrameAt else {
            return .nameCard
        }
        let age = now - last
        if age <= Self.liveWithin {
            return .live
        }
        return age <= Self.holdLastFrame ? .holdingLastFrame : .nameCard
    }
}

/// Nhịp mở lại một Cầu nối chết (`TZ.5-tach-luong-zoom-meeting-sdk.md` mục 5.4): sau 1, 2, 5 giây rồi mỗi 5 giây; quá
/// ``maxCrashes`` lần trong ``crashWindow`` thì dừng, mời dùng chụp cửa sổ. Mỗi Cầu nối giữ một bản riêng.
public struct ZoomBridgeRestartPolicy: Sendable, Equatable {
    public static let delays: [Duration] = [.seconds(1), .seconds(2), .seconds(5)]
    public static let maxCrashes = 3
    public static let crashWindow: Duration = .seconds(60)

    public enum Decision: Sendable, Equatable {
        case restart(after: Duration)
        case giveUp
    }

    private var crashes: [Duration] = []
    private var attempt = 0

    public init() {}

    /// Số lần thử nối lại liên tiếp (cho lời báo "Đang nối lại (lần N)").
    public var attempts: Int {
        attempt
    }

    /// Cầu nối chết lúc `now`.
    public mutating func crashed(at now: Duration) -> Decision {
        crashes = crashes.filter { now - $0 < Self.crashWindow } + [now]
        guard crashes.count <= Self.maxCrashes else {
            return .giveUp
        }
        let delay = Self.delays[min(attempt, Self.delays.count - 1)]
        attempt += 1
        return .restart(after: delay)
    }

    /// Cầu nối đã vào lại phòng và nhận được: nhịp chờ về đầu (số lần chết trong cửa sổ vẫn giữ).
    public mutating func recovered() {
        attempt = 0
    }

    /// Người trực bấm nối lại bằng tay sau khi đã dừng.
    public mutating func reset() {
        crashes = []
        attempt = 0
    }
}
