import Foundation

/// "Đổi đồng khung" (TM.7b, `plans/giai-doan-2b/TM.7b-doi-dong-khung.md`): mọi màn, cả màn của máy chủ, đổi trang
/// cùng một khung hình. Máy chủ hẹn mốc `applyAt = bây giờ + delay` cho mỗi cảnh giao cho đầu ra, gửi cảnh cho máy con
/// ngay kèm mốc, tự hoãn đầu ra của chính nó tới mốc; máy con áp ở mốc đó theo đồng hồ đã ước lượng.
public enum NodeFrameSync {
    /// Khoảng hẹn trước: đủ cho cảnh tới máy con qua mạng nội bộ (vài mili giây) kèm dư cho Wi-Fi chập chờn.
    public static let delay: TimeInterval = 0.1
    /// Mốc xa hơn chừng này (đồng hồ ước lượng sai, máy chủ chỉnh giờ) thì máy con áp ngay, không treo cảnh.
    public static let maxLead: TimeInterval = 0.5
    /// Ước lượng đồng hồ cần ít nhất chừng này mẫu mới tin để hẹn giờ; ít hơn thì áp ngay.
    public static let minClockSamples = 4
    /// Hẹn giờ thật có thể tới sớm một chút; cảnh có mốc trong khoảng này coi như đã tới mốc.
    public static let fireTolerance: TimeInterval = 0.001
}

/// Phía máy chủ: cấp mốc áp cho từng cảnh giao cho đầu ra. Thuần, đồng hồ truyền vào.
public struct NodeHostFrameSync: Sendable {
    /// Mốc đã cấp gần nhất.
    public private(set) var lastApplyAt: Date?

    public init() {}

    /// Mốc áp của cảnh vừa tới, hay `nil` (áp ngay) khi công tắc tắt hoặc không có máy con nào đang nối. Mốc không bao
    /// giờ lùi so với mốc đã cấp trước (hai lần bấm liền nhau không đảo thứ tự), trừ khi mốc cũ xa quá
    /// ``NodeFrameSync/maxLead`` (giờ máy vừa bị chỉnh lùi).
    public mutating func schedule(now: Date, enabled: Bool, hasNodes: Bool) -> Date? {
        guard enabled, hasNodes else {
            return nil
        }
        var at = now.addingTimeInterval(NodeFrameSync.delay)
        if let last = lastApplyAt, last > at, last.timeIntervalSince(now) <= NodeFrameSync.maxLead {
            at = last
        }
        lastApplyAt = at
        return at
    }
}

/// Quyết định của ``NodeApplySchedule`` cho một cảnh vừa qua cổng.
public enum NodeApplyDecision: Sendable, Equatable {
    /// Vẽ ngay.
    case presentNow
    /// Giữ tới mốc `until` (đồng hồ đơn điệu của máy con).
    case hold(until: TimeInterval)
}

/// Phía máy con: giữ cảnh có `applyAt` tới đúng mốc. Thuần, giữ nhiều nhất một cảnh chờ mỗi kênh (cảnh là giá trị đầy
/// đủ, chỉ cảnh mới nhất có nghĩa); thứ tự trong một kênh không bao giờ đảo.
///
/// Luật:
/// 1. Không có `applyAt`, đồng hồ chưa tin được (dưới ``NodeFrameSync/minClockSamples`` mẫu), mốc đã qua, hay mốc xa
///    hơn ``NodeFrameSync/maxLead``: áp ngay.
/// 2. Cảnh tới sau thắng: áp ngay thì bỏ cảnh đang giữ của kênh; có mốc thì thay cảnh đang giữ và lấy mốc sớm hơn
///    trong hai mốc (mốc sớm hơn của cảnh mới thì lấy mốc mới; mốc muộn hơn thì giữ mốc cũ, để cảnh đổi liên tục
///    nhanh hơn 100 ms, như phụ đề trực tiếp, vẫn lên màn ít nhất mỗi 100 ms thay vì bị dời mãi; máy chủ làm y như
///    vậy ở `AppSceneSink`).
/// 3. Mỗi kênh nhiều nhất một cảnh chờ.
/// 4. `resync`, `revoked`, mất máy chủ, đổi `epoch`: ``flush()`` trả các cảnh đang giữ để áp ngay (xem ghi chú ở đó).
public struct NodeApplySchedule: Sendable {
    private struct Held: Sendable {
        var scene: NodePresentedScene
        var due: TimeInterval
    }

    private var held: [NodeChannel: Held] = [:]

    public init() {}

    /// Mốc trên đồng hồ đơn điệu của máy con của một `applyAt`, hay `nil` khi phải áp ngay (luật 1).
    public static func dueTime(applyAt: Date?, clock: ClockEstimator, now: TimeInterval) -> TimeInterval? {
        guard let applyAt, let estimate = clock.estimate, estimate.sampleCount >= NodeFrameSync.minClockSamples,
            let due = clock.nodeUptime(forMasterDate: applyAt), now.isFinite
        else {
            return nil
        }
        let lead = due - now
        guard lead > NodeFrameSync.fireTolerance, lead <= NodeFrameSync.maxLead else {
            return nil
        }
        return due
    }

    /// Xét một cảnh vừa qua cổng (`NodeSceneGate` trả `.apply`).
    public mutating func admit(
        _ scene: NodePresentedScene, applyAt: Date?, clock: ClockEstimator, now: TimeInterval
    ) -> NodeApplyDecision {
        guard let due = Self.dueTime(applyAt: applyAt, clock: clock, now: now) else {
            held[scene.channel] = nil
            return .presentNow
        }
        let kept = min(due, held[scene.channel]?.due ?? due)
        held[scene.channel] = Held(scene: scene, due: kept)
        return .hold(until: kept)
    }

    /// Cổng dựng lại cảnh khi media tới (`NodeSceneGate.mediaArrived`). Cảnh đang giữ cùng kênh, cùng `epoch` và
    /// `revision` thì thay nội dung, giữ mốc, trả `true` (chưa vẽ); không thì `false` (vẽ ngay như cũ).
    public mutating func refresh(_ scene: NodePresentedScene) -> Bool {
        guard var current = held[scene.channel], current.scene.epoch == scene.epoch,
            current.scene.revision == scene.revision
        else {
            return false
        }
        current.scene = scene
        held[scene.channel] = current
        return true
    }

    /// Lấy các cảnh đã tới mốc (kể cả sớm trong ``NodeFrameSync/fireTolerance``), theo thứ tự kênh.
    public mutating func takeDue(now: TimeInterval) -> [NodePresentedScene] {
        var result: [NodePresentedScene] = []
        for channel in held.keys.sorted() {
            guard let entry = held[channel], entry.due <= now + NodeFrameSync.fireTolerance else {
                continue
            }
            held[channel] = nil
            result.append(entry.scene)
        }
        return result
    }

    /// Bỏ giữ mọi cảnh, trả chúng theo thứ tự kênh để áp ngay. Không vứt: `NodeSceneGate` đã nhận `revision` của chúng,
    /// vứt đi thì `GET /node/scene` sau `resync` (hay nối lại cùng `epoch`) trả cùng `revision`, cổng bỏ như cảnh cũ và
    /// màn kẹt ở trang trước.
    public mutating func flush() -> [NodePresentedScene] {
        let result = held.keys.sorted().compactMap { held[$0]?.scene }
        held = [:]
        return result
    }

    /// Bỏ (không vẽ) cảnh đang giữ của các kênh không còn được gán: cổng đã bỏ cảnh của chúng.
    public mutating func retain(_ channels: Set<NodeChannel>) {
        for channel in Array(held.keys) where !channels.contains(channel) {
            held[channel] = nil
        }
    }

    /// Mốc sớm nhất đang chờ.
    public var nextDue: TimeInterval? { held.values.map(\.due).min() }

    /// Các kênh đang có cảnh chờ.
    public var heldChannels: Set<NodeChannel> { Set(held.keys) }

    public var isEmpty: Bool { held.isEmpty }
}
