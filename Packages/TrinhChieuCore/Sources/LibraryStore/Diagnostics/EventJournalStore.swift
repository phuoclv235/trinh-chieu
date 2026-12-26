import CoreModel
import Foundation

/// Sổ sự kiện trên đĩa (TR.9 mục 3.2): `Diagnostics/su-kien/yyyy-MM-dd.jsonl`, giữ 14 ngày hoặc 20 MB.
///
/// ``record(_:)`` trả về ngay trên luồng gọi (kể cả luồng canh khi luồng chính đang treo); gộp, ghi và dọn chạy trên
/// một hàng đợi nền riêng qua ``EventJournalMerger``. Bên sở hữu gọi ``writeDue()`` theo nhịp (250 ms đến vài giây) để
/// bản gộp hết cửa sổ 10 giây được ghi. Lỗi đĩa bị nuốt và đếm ở ``failureCount()``; không ném, không sập.
public final class EventJournalStore: @unchecked Sendable {
    public let directory: URL
    private let now: @Sendable () -> Date
    private let queue = DispatchQueue(label: "TrinhChieu.EventJournal", qos: .utility)

    // Chỉ đụng trên `queue`.
    private var merger = EventJournalMerger()
    private var timeline = EventTimeline()
    private var files: DailyJSONLFiles

    /// - Parameter diagnosticsDirectory: thư mục chẩn đoán; sổ nằm ở thư mục con ``EventJournalFiles/directoryName``.
    public init(
        diagnosticsDirectory: URL, timeZone: TimeZone = .current, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        directory = diagnosticsDirectory.appendingPathComponent(EventJournalFiles.directoryName, isDirectory: true)
        self.now = now
        files = DailyJSONLFiles(
            directory: directory, keepDays: EventJournalFiles.keepDays, maxTotalBytes: EventJournalFiles.maxTotalBytes,
            timeZone: timeZone)
        queue.async { self.files.prune(now: self.now()) }
    }

    /// Ghi một sự kiện ở nền. Trả về ngay.
    public func record(_ event: DiagnosticEvent) {
        queue.async {
            self.write(self.merger.admit(event))
        }
    }

    /// Ghi các bản gộp đã hết cửa sổ. Trả về ngay.
    public func writeDue() {
        queue.async {
            self.write(self.merger.due(now: self.now()))
        }
    }

    /// Ghi mọi bản đang gộp và chờ ghi xong (khi thoát, trước khi xuất gói, trong test).
    public func flush() async {
        await onQueue { self.write(self.merger.drain()) }
    }

    /// Dòng thời gian đã ghi của lần chạy này, mới nhất trước, lọc theo mức và module (cho Bảng Tình trạng).
    public func recent(minimum: EventSeverity = .info, module: LogModule? = nil) async -> [DiagnosticEvent] {
        await onQueue { self.timeline.filtered(minimum: minimum, module: module) }
    }

    /// Sự kiện của lần chạy này, cũ trước, gồm cả bản đang gộp chưa ghi (Bảng Tình trạng đọc mỗi 2 giây; không đọc đĩa).
    public func live() async -> [DiagnosticEvent] {
        await onQueue {
            self.write(self.merger.due(now: self.now()))
            return self.timeline.events + self.merger.pendingEvents
        }
    }

    /// Sự kiện trên đĩa từ `start`, cũ trước, kèm số dòng hỏng đã bỏ. Ghi các bản đang gộp trước.
    public func events(since start: Date) async -> (events: [DiagnosticEvent], skipped: Int) {
        await onQueue {
            self.write(self.merger.drain())
            var events: [DiagnosticEvent] = []
            var skipped = 0
            for file in self.files.read(since: start) {
                let decoded = EventJournalCodec.decode(file.data)
                events += decoded.events.filter { $0.at >= start }
                skipped += decoded.skipped
            }
            return (events.sorted { $0.at < $1.at }, skipped)
        }
    }

    /// Số lần ghi hay dọn tệp hỏng từ lúc mở.
    public func failureCount() async -> Int {
        await onQueue { self.files.failures }
    }

    // MARK: - Nội bộ (trên `queue`)

    private func write(_ events: [DiagnosticEvent]) {
        guard !events.isEmpty else { return }
        timeline.append(events)
        // Mỗi ngày một tệp: sự kiện gộp quanh nửa đêm vào tệp của ngày sự kiện.
        var byDay: [String: [DiagnosticEvent]] = [:]
        var order: [String] = []
        for event in events {
            let name = EventJournalFiles.fileName(for: event.at, timeZone: files.timeZone)
            if byDay[name] == nil { order.append(name) }
            byDay[name, default: []].append(event)
        }
        for name in order {
            guard let group = byDay[name], let first = group.first else { continue }
            files.append(EventJournalCodec.lines(group), now: first.at)
        }
    }

    private func onQueue<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: body()) }
        }
    }
}

/// Số đo sức khoẻ trên đĩa (TR.9 mục 3.4): `Diagnostics/suc-khoe/yyyy-MM-dd.jsonl`, mỗi 10 giây một dòng, giữ 7 ngày.
///
/// Như ``EventJournalStore``: ghi ở hàng đợi nền, trả về ngay, lỗi đĩa bị nuốt và đếm.
public final class HealthLog: @unchecked Sendable {
    public static let maxTotalBytes: Int64 = 20 * 1_024 * 1_024

    public let directory: URL
    private let queue = DispatchQueue(label: "TrinhChieu.HealthLog", qos: .utility)
    private var files: DailyJSONLFiles

    public init(diagnosticsDirectory: URL, timeZone: TimeZone = .current, now: Date = Date()) {
        directory = diagnosticsDirectory.appendingPathComponent(HealthSampleCodec.directoryName, isDirectory: true)
        files = DailyJSONLFiles(
            directory: directory, keepDays: HealthSampleCodec.keepDays, maxTotalBytes: Self.maxTotalBytes,
            timeZone: timeZone)
        queue.async { self.files.prune(now: now) }
    }

    public func record(_ sample: HealthSample) {
        queue.async {
            guard let line = HealthSampleCodec.line(sample) else { return }
            self.files.append(line, now: sample.at)
        }
    }

    /// Mẫu trên đĩa từ `start`, cũ trước, kèm số dòng hỏng đã bỏ.
    public func samples(since start: Date) async -> (samples: [HealthSample], skipped: Int) {
        await onQueue {
            var samples: [HealthSample] = []
            var skipped = 0
            for file in self.files.read(since: start) {
                let decoded = HealthSampleCodec.decode(file.data)
                samples += decoded.samples.filter { $0.at >= start }
                skipped += decoded.skipped
            }
            return (samples.sorted { $0.at < $1.at }, skipped)
        }
    }

    /// Chờ mọi lần ghi đang xếp hàng xong.
    public func flush() async {
        await onQueue {}
    }

    public func failureCount() async -> Int {
        await onQueue { self.files.failures }
    }

    private func onQueue<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: body()) }
        }
    }
}
