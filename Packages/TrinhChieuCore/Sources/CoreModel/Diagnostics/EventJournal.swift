import Foundation

/// Phần thuần của Sổ sự kiện (TR.9 mục 3.2): gộp sự kiện lặp, giữ dòng thời gian gần đây, trần mỗi lần chạy.
///
/// Bên ghi tệp (PR 3, ở nền) gọi ``admit(_:)`` cho mỗi sự kiện mới và ``due(now:)`` theo nhịp gộp 250 ms, rồi ghi các
/// dòng trả về bằng ``EventJournalCodec``. Không đọc đồng hồ, không đụng tệp: test được trên Linux.
///
/// - Cùng mã, cùng vai trong 10 giây thì gộp: `count` cộng dồn, `duration` lấy lớn nhất, `status`, `value` lấy mới
///   nhất. Bản gộp được giữ tới khi hết cửa sổ (giống ``IncidentThrottle``).
/// - Mỗi lần chạy tối đa ``maxEventsPerRun`` sự kiện; quá trần thì chỉ giữ "cảnh báo" và "lỗi", ghi một sự kiện
///   ``EventCode/diagJournalCapped`` một lần.
public struct EventJournalMerger: Sendable {
    public static let mergeWindow: TimeInterval = 10
    public static let maxEventsPerRun = 5_000

    private struct Key: Hashable {
        let code: EventCode
        let role: DeviceRole?
    }

    private var pending: [Key: DiagnosticEvent] = [:]
    public private(set) var emittedCount = 0
    public private(set) var droppedCount = 0
    private var cappedNoticeSent = false

    public init() {}

    /// Nhận một sự kiện; trả các sự kiện cần ghi ngay (gồm bản gộp đã hết cửa sổ).
    public mutating func admit(_ event: DiagnosticEvent) -> [DiagnosticEvent] {
        var output = due(now: event.at)
        let key = Key(code: event.code, role: event.role)
        if var merged = pending[key], event.at.timeIntervalSince(merged.at) < Self.mergeWindow {
            let (sum, overflow) = merged.count.addingReportingOverflow(event.count)
            merged.count = overflow ? .max : sum
            if let duration = event.duration { merged.duration = max(merged.duration ?? 0, duration) }
            merged.status = event.status ?? merged.status
            merged.value = event.value ?? merged.value
            pending[key] = merged
        } else {
            if let old = pending[key] { output += emit([old]) }
            pending[key] = event
        }
        return output
    }

    /// Các bản gộp đã hết cửa sổ tính tới `now`.
    public mutating func due(now: Date) -> [DiagnosticEvent] {
        let expired = pending.filter { now.timeIntervalSince($0.value.at) >= Self.mergeWindow }
        guard !expired.isEmpty else { return [] }
        for key in expired.keys { pending[key] = nil }
        return emit(expired.values.sorted(by: Self.order))
    }

    /// Các bản đang gộp, chưa ghi (cũ trước), để Bảng Tình trạng thấy ngay thiết bị vừa rớt mà không chờ hết cửa sổ.
    public var pendingEvents: [DiagnosticEvent] {
        pending.values.sorted(by: Self.order)
    }

    /// Mọi bản gộp còn giữ (khi thoát, khi xuất gói chẩn đoán).
    public mutating func drain() -> [DiagnosticEvent] {
        let all = pending.values.sorted(by: Self.order)
        pending.removeAll()
        return emit(all)
    }

    private static func order(_ lhs: DiagnosticEvent, _ rhs: DiagnosticEvent) -> Bool {
        lhs.at == rhs.at ? lhs.code < rhs.code : lhs.at < rhs.at
    }

    private mutating func emit(_ events: [DiagnosticEvent]) -> [DiagnosticEvent] {
        var result: [DiagnosticEvent] = []
        for event in events {
            if emittedCount >= Self.maxEventsPerRun, event.severity == .info {
                droppedCount += 1
                if !cappedNoticeSent {
                    cappedNoticeSent = true
                    result.append(DiagnosticEvent(at: event.at, code: .diagJournalCapped))
                }
                continue
            }
            emittedCount += 1
            result.append(event)
        }
        return result
    }
}

/// Dòng thời gian gần đây cho Bảng Tình trạng (TR.9 mục 2.2 ý 3): vòng giữ tối đa ``capacity`` sự kiện mới nhất.
public struct EventTimeline: Sendable {
    public let capacity: Int
    public private(set) var events: [DiagnosticEvent] = []

    public init(capacity: Int = 2_000) {
        self.capacity = max(1, capacity)
    }

    public mutating func append(_ newEvents: [DiagnosticEvent]) {
        events += newEvents
        if events.count > capacity { events.removeFirst(events.count - capacity) }
    }

    /// Lọc theo mức tối thiểu và module (`nil` là mọi module), mới nhất trước.
    public func filtered(minimum: EventSeverity = .info, module: LogModule? = nil) -> [DiagnosticEvent] {
        events.reversed().filter { $0.severity >= minimum && (module == nil || $0.code.module == module) }
    }
}

/// Đọc, ghi dòng JSON của Sổ sự kiện (TR.9 mục 3.2). Đọc khoan dung như `incidents.jsonl`: dòng hỏng thì bỏ dòng,
/// không bỏ cả tệp.
public enum EventJournalCodec {
    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Một dòng, có `\n` ở cuối. Lỗi mã hoá (không xảy ra với kiểu này) thì `nil`.
    public static func line(_ event: DiagnosticEvent) -> Data? {
        guard var data = try? encoder().encode(event) else { return nil }
        data.append(0x0A)
        return data
    }

    /// Nhiều dòng nối liền.
    public static func lines(_ events: [DiagnosticEvent]) -> Data {
        let encoder = encoder()
        var data = Data()
        for event in events {
            guard let encoded = try? encoder.encode(event) else { continue }
            data.append(encoded)
            data.append(0x0A)
        }
        return data
    }

    /// Đọc cả tệp; trả các sự kiện đọc được và số dòng hỏng (dòng trống không tính). Dòng cuối bị cụt (app sập lúc
    /// đang ghi) là một dòng hỏng.
    public static func decode(_ data: Data) -> (events: [DiagnosticEvent], skipped: Int) {
        let decoder = decoder()
        var events: [DiagnosticEvent] = []
        var skipped = 0
        for slice in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            if slice.allSatisfy({ $0 == 0x20 || $0 == 0x0D || $0 == 0x09 }) { continue }
            if let event = try? decoder.decode(DiagnosticEvent.self, from: Data(slice)) {
                events.append(event)
            } else {
                skipped += 1
            }
        }
        return (events, skipped)
    }
}

/// Tên tệp theo ngày và luật giữ của Sổ sự kiện (TR.9 mục 3.2): `su-kien/<yyyy-MM-dd>.jsonl`, giữ 14 ngày hoặc 20 MB.
public enum EventJournalFiles {
    public static let directoryName = "su-kien"
    public static let keepDays = 14
    public static let maxTotalBytes: Int64 = 20 * 1_024 * 1_024

    /// Một tệp đang có trong thư mục sổ.
    public struct Entry: Sendable, Hashable {
        public var name: String
        public var bytes: Int64

        public init(name: String, bytes: Int64) {
            self.name = name
            self.bytes = bytes
        }
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// Tên tệp của ngày chứa `date`, theo giờ máy.
    public static func fileName(for date: Date, timeZone: TimeZone = .current) -> String {
        let parts = calendar(timeZone).dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 1970
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        func pad(_ value: Int, _ width: Int) -> String {
            let text = String(value)
            return String(repeating: "0", count: max(0, width - text.count)) + text
        }
        return "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2)).jsonl"
    }

    /// Ngày của một tên tệp (đầu ngày, theo giờ máy); tên lạ thì `nil` (không bao giờ bị xoá).
    public static func day(of name: String, timeZone: TimeZone = .current) -> Date? {
        guard name.hasSuffix(".jsonl") else { return nil }
        let stem = name.dropLast(".jsonl".count).split(separator: "-")
        guard stem.count == 3, stem[0].count == 4, stem[1].count == 2, stem[2].count == 2,
            let year = Int(stem[0]), let month = Int(stem[1]), let day = Int(stem[2])
        else { return nil }
        return calendar(timeZone).date(from: DateComponents(year: year, month: month, day: day))
    }

    /// Các tệp cần xoá: cũ hơn ``keepDays`` ngày, rồi tệp cũ nhất cho tới khi tổng dưới ``maxTotalBytes``. Tệp của
    /// hôm nay và tệp tên lạ không bao giờ bị xoá.
    public static func filesToDelete(
        _ entries: [Entry], now: Date, timeZone: TimeZone = .current, keepDays: Int = keepDays,
        maxTotalBytes: Int64 = maxTotalBytes
    ) -> [String] {
        let calendar = calendar(timeZone)
        let today = calendar.startOfDay(for: now)
        guard let cutoff = calendar.date(byAdding: .day, value: -(max(1, keepDays) - 1), to: today) else { return [] }
        let dated = entries.compactMap { entry in day(of: entry.name, timeZone: timeZone).map { (entry, $0) } }
            .sorted { $0.1 < $1.1 }
        var delete: [String] = []
        var kept: [(Entry, Date)] = []
        for item in dated {
            if item.1 < cutoff { delete.append(item.0.name) } else { kept.append(item) }
        }
        var total = entries.filter { !delete.contains($0.name) }.reduce(Int64(0)) { $0 + max(0, $1.bytes) }
        for item in kept where total > maxTotalBytes && item.1 < today {
            delete.append(item.0.name)
            total -= max(0, item.0.bytes)
        }
        return delete
    }
}
