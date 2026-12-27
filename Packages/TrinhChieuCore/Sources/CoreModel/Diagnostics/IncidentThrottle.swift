import Foundation

/// Giới hạn tần suất của nhật ký sự cố (TR.4 mục 2): nhật ký không được tự trở thành nguồn gây khựng.
///
/// - `hitch` cùng nhãn việc trong 10 giây gộp vào một bản ghi: `count` cộng dồn, `duration` giữ giá trị lớn nhất. Bản
///   gộp được giữ lại tới khi hết cửa sổ rồi mới ghi.
/// - Tối đa 200 bản ghi mỗi lần chạy; sau đó chỉ ghi các loại nghiêm trọng (`stall` trở lên): `hitch` và `deviceLost`
///   (dây cáp lỏng làm thiết bị rớt liên tục) bị bỏ.
public struct IncidentThrottle: Sendable {
    public static let mergeWindow: TimeInterval = 10
    public static let maxRecordsPerRun = 200

    /// `hitch` đang gộp, theo nhãn việc (`""` là không rõ).
    private var pending: [String: IncidentRecord] = [:]
    /// Số bản ghi đã cho ghi trong lần chạy này.
    public private(set) var emittedCount = 0
    /// Số bản ghi không nghiêm trọng (`hitch`, `deviceLost`) bị bỏ vì đã chạm trần.
    public private(set) var droppedCount = 0
    /// Bản ghi không nghiêm trọng đã ghi dòng mở đầu (thiết bị rớt, chưa có thời lượng): dòng đóng cùng mã luôn được
    /// ghi, kể cả sau trần (dò lỗi 25/12, R17), để gói chẩn đoán không đọc thành thiết bị mất tới hết buổi.
    private var openIDs: Set<UUID> = []

    public init() {}

    /// Nhận một bản ghi mới; trả các bản ghi cần ghi ngay (gồm cả các bản gộp đã hết cửa sổ).
    public mutating func admit(_ record: IncidentRecord, now: Date) -> [IncidentRecord] {
        var output = due(now: now)
        guard record.kind == .hitch else {
            output += emit([record])
            return output
        }
        let key = record.activity ?? ""
        if var merged = pending[key], record.startedAt.timeIntervalSince(merged.startedAt) < Self.mergeWindow {
            merged.count += record.count
            merged.duration = max(merged.duration ?? 0, record.duration ?? 0)
            merged.recentCommands = record.recentCommands
            merged.isShowing = merged.isShowing || record.isShowing
            pending[key] = merged
        } else {
            if let old = pending[key] {
                output += emit([old])
            }
            pending[key] = record
        }
        return output
    }

    /// Các bản gộp đã hết cửa sổ tính tới `now`.
    public mutating func due(now: Date) -> [IncidentRecord] {
        let expired = pending.filter { now.timeIntervalSince($0.value.startedAt) >= Self.mergeWindow }
        guard !expired.isEmpty else { return [] }
        for key in expired.keys {
            pending[key] = nil
        }
        return emit(expired.values.sorted { $0.startedAt < $1.startedAt })
    }

    /// Mọi bản gộp còn giữ (khi thoát hoặc khi cần ghi ngay).
    public mutating func drain() -> [IncidentRecord] {
        let all = pending.values.sorted { $0.startedAt < $1.startedAt }
        pending.removeAll()
        return emit(all)
    }

    private mutating func emit(_ records: [IncidentRecord]) -> [IncidentRecord] {
        var result: [IncidentRecord] = []
        for record in records {
            let closesOpen = record.duration != nil && openIDs.contains(record.id)
            if !record.kind.isSerious, !closesOpen, emittedCount >= Self.maxRecordsPerRun {
                droppedCount += 1
                continue
            }
            if !record.kind.isSerious && record.kind != .hitch {
                if record.duration == nil {
                    openIDs.insert(record.id)
                } else {
                    openIDs.remove(record.id)
                }
            }
            emittedCount += 1
            result.append(record)
        }
        return result
    }
}
