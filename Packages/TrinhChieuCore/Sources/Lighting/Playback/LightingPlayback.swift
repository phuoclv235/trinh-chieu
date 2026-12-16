import Foundation

/// Một lượt chạy Cảnh đèn (TL.3 mục 5.1). `id` cũng là `ActiveSource.id`.
public struct RunningScene: Sendable, Hashable, Identifiable {
    public var id: UUID
    public var sceneID: UUID
    /// Chép lúc chạy: cảnh bị xoá vẫn hiện được tên.
    public var name: String
    /// Giá trị của chính cảnh (từ ``SceneResolver``).
    public var own: [AttributeKey: LightValue]
    /// Chỉ cảnh nền: giá trị kế thừa của các cảnh nền trước mà cảnh này không đặt (nhóm không nhắc tới giữ nguyên).
    public var carried: [AttributeKey: LightValue]
    /// Giây theo ``LightingClock``.
    public var startedAt: Double
    public var fadeIn: Double
    public var releasingSince: Double?
    public var fadeOut: Double

    public init(
        id: UUID = UUID(), sceneID: UUID, name: String, own: [AttributeKey: LightValue],
        carried: [AttributeKey: LightValue] = [:], startedAt: Double, fadeIn: Double, releasingSince: Double? = nil,
        fadeOut: Double = 0
    ) {
        self.id = id
        self.sceneID = sceneID
        self.name = name
        self.own = own
        self.carried = carried
        self.startedAt = startedAt
        self.fadeIn = fadeIn
        self.releasingSince = releasingSince
        self.fadeOut = fadeOut
    }

    /// `carried` gộp `own` (own thắng).
    public var values: [AttributeKey: LightValue] { carried.merging(own) { _, mine in mine } }

    public var isReleasing: Bool { releasingSince != nil }

    func source(priority: Int) -> ActiveSource {
        ActiveSource(
            id: id, priority: priority, activatedAt: startedAt, values: values, fadeIn: fadeIn,
            releasingSince: releasingSince, fadeOut: fadeOut)
    }

    func isFinished(at now: Double) -> Bool { source(priority: 0).isFinished(at: now) }

    /// Mức có mặt lúc `now`.
    func presence(at now: Double) -> Double { source(priority: 0).presence(at: now) }

    /// Nhả từ lúc `now`; giữ liền mạch mức có mặt.
    mutating func release(at now: Double, fade: Double) {
        guard releasingSince == nil else { return }
        releasingSince = now
        fadeOut = fade
    }
}

/// Lượt Tắt đèn đang chạy.
public struct BlackoutRun: Sendable, Hashable {
    public var startedAt: Double
    public var fadeIn: Double
    public var releasingSince: Double?
    public var fadeOut: Double

    public init(startedAt: Double, fadeIn: Double, releasingSince: Double? = nil, fadeOut: Double = 0) {
        self.startedAt = startedAt
        self.fadeIn = fadeIn
        self.releasingSince = releasingSince
        self.fadeOut = fadeOut
    }

    func source(values: [AttributeKey: LightValue]) -> ActiveSource {
        ActiveSource(
            id: LightingSnapshotBuilder.blackoutSourceID, priority: LightingSnapshotBuilder.blackoutPriority,
            activatedAt: startedAt, values: values, fadeIn: fadeIn, releasingSince: releasingSince, fadeOut: fadeOut)
    }

    func presence(at now: Double) -> Double { source(values: [:]).presence(at: now) }
    func isFinished(at now: Double) -> Bool { source(values: [:]).isFinished(at: now) }
}

/// Trạng thái phát của mảng đèn (TL.3 mục 5.1).
public struct LightingPlayback: Sendable, Hashable {
    public static let maxOutgoing = 8
    public static let maxOverlays = 8

    public var base: RunningScene?
    /// Cảnh nền đang bị thay, cũ trước; tối đa 8.
    public var outgoing: [RunningScene]
    /// Cảnh đèn chồng, kể cả lượt đang nhả; tối đa 8.
    public var overlays: [RunningScene]
    /// Xem thử trên đèn.
    public var preview: RunningScene?
    /// Bản xem thử cũ đang nhả (lệch đặc tả: đặc tả không có chỗ cho lượt cũ đang nhả 0,3 giây).
    public var releasingPreviews: [RunningScene]
    public var blackout: BlackoutRun?
    /// 0...1.
    public var grandMaster: Double

    public init(
        base: RunningScene? = nil, outgoing: [RunningScene] = [], overlays: [RunningScene] = [],
        preview: RunningScene? = nil, releasingPreviews: [RunningScene] = [], blackout: BlackoutRun? = nil,
        grandMaster: Double = 1
    ) {
        self.base = base
        self.outgoing = outgoing
        self.overlays = overlays
        self.preview = preview
        self.releasingPreviews = releasingPreviews
        self.blackout = blackout
        self.grandMaster = grandMaster
    }

    /// Có ít nhất một nguồn (quy tắc an toàn 2: chưa có nguồn thì không giao ảnh chụp).
    public var hasSources: Bool {
        base != nil || !outgoing.isEmpty || !overlays.isEmpty || preview != nil || !releasingPreviews.isEmpty
            || blackout != nil
    }

    /// Tắt đèn đang bật (chưa nhả).
    public var isBlackout: Bool { blackout.map { $0.releasingSince == nil } ?? false }

    /// Các lượt (không gồm Tắt đèn) để so tập nguồn.
    var runs: [RunningScene] { outgoing + [base, preview].compactMap { $0 } + overlays + releasingPreviews }
}
