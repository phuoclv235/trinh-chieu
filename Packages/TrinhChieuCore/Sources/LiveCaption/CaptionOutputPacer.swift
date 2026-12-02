import Foundation

/// Nhịp đưa khung phụ đề ra đầu ra (TP.5): gộp các khung tới dồn dập để mỗi đầu ra đổi cảnh tối đa
/// ``maxUpdatesPerSecond`` lần mỗi giây. Mắt đọc không kịp hơn thế, còn vòng dựng hình thì đỡ vẽ lại chữ.
///
/// Quy tắc:
/// 1. Khung có dòng mới (mã dòng chưa có ở khung đã phát) hoặc khung rỗng (Tắt, Tạm dừng, tự xoá) đi ngay.
/// 2. Khung chỉ sửa chữ hoặc bớt dòng của khung đã phát thì đi khi đã qua đủ một nhịp kể từ lần phát trước; chưa đủ
///    thì giữ làm khung chờ, khung sau thay khung chờ.
/// 3. Khung chờ luôn được phát ở ``tick(at:)`` khi tới nhịp: dòng cuối không bao giờ kẹt ở bản cũ.
///
/// Kiểu giá trị, thuần: nhận thời gian qua tham số. Một đầu ra một bộ.
public struct CaptionOutputPacer: Sendable {
    public static let defaultRate: Double = 4
    public static let rateRange: ClosedRange<Double> = 2...8

    public private(set) var maxUpdatesPerSecond: Double
    /// Khung đã phát gần nhất.
    public private(set) var current: CaptionFrame?
    /// Khung đang chờ tới nhịp.
    public private(set) var pending: CaptionFrame?
    private var emittedAt: Date?
    private var currentIDs: Set<UUID> = []

    public init(maxUpdatesPerSecond: Double = CaptionOutputPacer.defaultRate) {
        self.maxUpdatesPerSecond = Self.clamped(maxUpdatesPerSecond)
    }

    public mutating func update(maxUpdatesPerSecond: Double) {
        self.maxUpdatesPerSecond = Self.clamped(maxUpdatesPerSecond)
    }

    /// Khoảng tối thiểu giữa hai lần phát khung chỉ có sửa.
    public var interval: TimeInterval { 1 / maxUpdatesPerSecond }

    /// Đưa khung mới tới; trả khung cần phát ngay, hoặc `nil` khi không đổi hay phải chờ nhịp.
    public mutating func offer(_ frame: CaptionFrame, at now: Date) -> CaptionFrame? {
        if frame == current {
            pending = nil
            return nil
        }
        let ids = Self.ids(frame)
        if current == nil || frame.isEmpty || !ids.isSubset(of: currentIDs) || isDue(now) {
            return emit(frame, ids: ids, at: now)
        }
        pending = frame
        return nil
    }

    /// Gọi theo nhịp của phiên: phát khung chờ khi đã tới nhịp.
    public mutating func tick(at now: Date) -> CaptionFrame? {
        guard let pending, isDue(now) else { return nil }
        return emit(pending, ids: Self.ids(pending), at: now)
    }

    /// Quên khung đã phát (đầu ra mới gắn lại, đổi ngôn ngữ): khung sau đi ngay.
    public mutating func reset() {
        current = nil
        pending = nil
        emittedAt = nil
        currentIDs = []
    }

    private func isDue(_ now: Date) -> Bool {
        guard let emittedAt else { return true }
        let elapsed = now.timeIntervalSince(emittedAt)
        // Đồng hồ lùi (đổi giờ hệ thống) thì coi như đã tới nhịp, không kẹt. Sai số 1 µs: `Date` xa mốc chỉ chính
        // xác tới khoảng 0,1 µs.
        return elapsed < 0 || elapsed >= interval - 1e-6
    }

    private mutating func emit(_ frame: CaptionFrame, ids: Set<UUID>, at now: Date) -> CaptionFrame {
        current = frame
        currentIDs = ids
        emittedAt = now
        pending = nil
        return frame
    }

    static func ids(_ frame: CaptionFrame) -> Set<UUID> {
        Set(frame.lines.values.joined().map(\.id))
    }

    static func clamped(_ rate: Double) -> Double {
        guard rate.isFinite else { return defaultRate }
        return min(max(rate, rateRange.lowerBound), rateRange.upperBound)
    }
}
