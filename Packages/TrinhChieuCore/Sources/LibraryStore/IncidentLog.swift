import CoreModel
import Foundation
import ZIPFoundation

/// Nhật ký sự cố cục bộ (TR.4 mục 2): mỗi sự cố một dòng JSON trong `incidents.jsonl`.
///
/// Nằm ở thư mục chẩn đoán của ứng dụng (cạnh thư mục thiết lập), **không** nằm trong thư viện nên không theo gói mang
/// đi, và **không gửi đi đâu**. Mọi việc đọc ghi chạy trên một hàng đợi nền riêng: ``record(_:)`` trả về ngay trên
/// luồng gọi (kể cả luồng canh lúc luồng chính đang treo). Mọi lỗi đĩa (đầy, mất quyền, thư mục là tệp) bị nuốt:
/// mất bản ghi đó là hết, không ném, không sập.
///
/// Tệp: `incidents.jsonl` đang ghi, xoay sang `incidents.1.jsonl`, `incidents.2.jsonl` khi quá 1 MB (giữ 3 tệp). Bản
/// ghi quá 60 ngày bị bỏ khi mở. Một sự cố `stall` có thể có hai dòng cùng `id` (dòng ghi ngay khi vượt ngưỡng chưa có
/// thời lượng, dòng khi hết); khi đọc, dòng sau thay dòng trước.
public final class IncidentLog: @unchecked Sendable {
    public static let fileName = "incidents.jsonl"
    public static let maxFileBytes = 1_048_576
    public static let keptFiles = 3
    public static let retention: TimeInterval = 60 * 24 * 60 * 60
    /// Thư mục con chứa JSON gốc của MetricKit (PR 2).
    public static let metricKitDirectory = "metrickit"
    /// Số tệp MetricKit giữ lại (mới nhất).
    public static let keptMetricKitFiles = 20

    public let directory: URL
    private let now: @Sendable () -> Date
    private let queue = DispatchQueue(label: "TrinhChieu.IncidentLog", qos: .utility)

    // Chỉ đụng trên `queue`.
    private var throttle = IncidentThrottle()
    private var currentSize: Int?
    private var failures = 0

    public init(directory: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory
        self.now = now
        queue.async { self.prepare() }
    }

    // MARK: - Ghi

    /// Ghi một sự cố ở nền, qua giới hạn tần suất. Trả về ngay.
    public func record(_ record: IncidentRecord) {
        queue.async {
            self.append(self.throttle.admit(record, now: self.now()))
        }
    }

    /// Ghi các `hitch` đã gộp xong cửa sổ 10 giây. Bộ canh gọi định kỳ; trả về ngay.
    public func writeDue() {
        queue.async {
            self.append(self.throttle.due(now: self.now()))
        }
    }

    /// Ghi mọi bản đang gộp và chờ ghi xong (khi thoát, hoặc trong test).
    public func flush() async {
        await onQueue {
            self.append(self.throttle.drain())
        }
    }

    /// Lưu JSON gốc của một báo cáo MetricKit vào `metrickit/` (giữ ``keptMetricKitFiles`` tệp mới nhất) và ghi các bản
    /// ghi tóm tắt kèm tên tệp. Tên tệp lấy từ dấu vân tay của nội dung: báo cáo đã lưu rồi (macOS giao lại) thì bỏ
    /// qua cả tệp lẫn bản ghi. Trả về ngay; lỗi đĩa bị nuốt như mọi lần ghi khác.
    public func recordMetricKitPayload(_ data: Data, records: [IncidentRecord]) {
        queue.async {
            let name = Self.metricKitFileName(for: data)
            let folder = self.url(Self.metricKitDirectory)
            let file = folder.appendingPathComponent(name)
            let manager = FileManager.default
            guard !manager.fileExists(atPath: file.path) else { return }
            do {
                try manager.createDirectory(at: folder, withIntermediateDirectories: true)
                try data.write(to: file, options: [.atomic])
            } catch {
                self.failures += 1
                return
            }
            self.pruneMetricKit(folder)
            for var record in records {
                record.attachment = name
                self.append(self.throttle.admit(record, now: self.now()))
            }
        }
    }

    /// `mx-<dấu vân tay FNV-1a 64 bit>.json`.
    public static func metricKitFileName(for data: Data) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in data {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        let hex = String(hash, radix: 16)
        return "mx-" + String(repeating: "0", count: max(0, 16 - hex.count)) + hex + ".json"
    }

    /// Số lần ghi thất bại từ lúc mở.
    public var writeFailures: Int {
        get async { await onQueue { self.failures } }
    }

    /// Số `hitch` bị bỏ vì chạm trần bản ghi của lần chạy.
    public var droppedCount: Int {
        get async { await onQueue { self.throttle.droppedCount } }
    }

    // MARK: - Đọc

    /// Mọi bản ghi đọc được, cũ trước. Dòng hỏng bị bỏ qua.
    public func records() async -> [IncidentRecord] {
        await onQueue { self.readAll() }
    }

    /// Tóm tắt các sự cố bắt đầu từ `since`.
    public func summary(since: Date) async -> IncidentSummary {
        let all = await records()
        return IncidentSummary(records: all.filter { $0.startedAt >= since })
    }

    /// Gom `incidents*.jsonl` và các tệp MetricKit thành một tệp ZIP để người dùng tự tay gửi khi muốn. Lỗi thì ném
    /// (đây là việc người dùng bấm, cần biết là không xuất được). Các `hitch` còn đang gộp được ghi ra trước để gói
    /// không thiếu lần khựng vừa xảy ra.
    public func exportBundle(to destination: URL) async throws {
        try await onQueueThrowing {
            self.append(self.throttle.drain())
            let manager = FileManager.default
            if manager.fileExists(atPath: destination.path) {
                try manager.removeItem(at: destination)
            }
            let archive = try Archive(url: destination, accessMode: .create)
            for name in self.logFileNames() where manager.fileExists(atPath: self.url(name).path) {
                try archive.addEntry(with: name, relativeTo: self.directory)
            }
            let metricKit = self.directory.appendingPathComponent(Self.metricKitDirectory)
            let names = (try? manager.contentsOfDirectory(atPath: metricKit.path)) ?? []
            for name in names.sorted() where name.hasSuffix(".json") {
                try archive.addEntry(with: "\(Self.metricKitDirectory)/\(name)", relativeTo: self.directory)
            }
        }
    }

    // MARK: - Nội bộ (trên `queue`)

    private func url(_ name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    /// Tên tệp nhật ký, mới nhất trước: `incidents.jsonl`, `incidents.1.jsonl`, `incidents.2.jsonl`.
    private func logFileNames() -> [String] {
        [Self.fileName] + (1..<Self.keptFiles).map { "incidents.\($0).jsonl" }
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// Tạo thư mục, bỏ bản ghi quá hạn.
    private func prepare() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let cutoff = now().addingTimeInterval(-Self.retention)
        let all = readAll()
        guard all.contains(where: { $0.startedAt < cutoff }) else { return }
        let kept = all.filter { $0.startedAt >= cutoff }
        var data = Data()
        for record in kept {
            guard let line = try? Self.encoder.encode(record) else { continue }
            data.append(line)
            data.append(0x0A)
        }
        let temporary = url(Self.fileName + ".tmp")
        do {
            try data.write(to: temporary)
            for name in logFileNames().dropFirst() {
                try? FileManager.default.removeItem(at: url(name))
            }
            try? FileManager.default.removeItem(at: url(Self.fileName))
            try FileManager.default.moveItem(at: temporary, to: url(Self.fileName))
            currentSize = data.count
        } catch {
            failures += 1
            try? FileManager.default.removeItem(at: temporary)
        }
    }

    /// Giữ ``keptMetricKitFiles`` tệp JSON mới nhất (theo ngày sửa), xoá phần còn lại.
    private func pruneMetricKit(_ folder: URL) {
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let files = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else {
            return
        }
        let json = files.filter { $0.pathExtension == "json" }
        guard json.count > Self.keptMetricKitFiles else { return }
        let dated = json.map { file in
            (file, (try? file.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast)
        }
        let newestFirst = dated.sorted { lhs, rhs in
            lhs.1 == rhs.1 ? lhs.0.lastPathComponent > rhs.0.lastPathComponent : lhs.1 > rhs.1
        }
        for (file, _) in newestFirst.dropFirst(Self.keptMetricKitFiles) {
            try? manager.removeItem(at: file)
        }
    }

    private func readAll() -> [IncidentRecord] {
        var order: [UUID] = []
        var byID: [UUID: IncidentRecord] = [:]
        for name in logFileNames().reversed() {
            guard let data = try? Data(contentsOf: url(name)) else { continue }
            for line in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
                guard let record = try? Self.decoder.decode(IncidentRecord.self, from: Data(line)) else { continue }
                if byID[record.id] == nil { order.append(record.id) }
                byID[record.id] = record
            }
        }
        return order.compactMap { byID[$0] }.sorted { $0.startedAt < $1.startedAt }
    }

    private func append(_ records: [IncidentRecord]) {
        guard !records.isEmpty else { return }
        var data = Data()
        for record in records {
            guard let line = try? Self.encoder.encode(record) else { continue }
            data.append(line)
            data.append(0x0A)
        }
        do {
            let manager = FileManager.default
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = url(Self.fileName)
            let attributes = try? manager.attributesOfItem(atPath: file.path)
            let size = currentSize ?? (attributes?[.size] as? NSNumber)?.intValue ?? 0
            var written = size
            if size > 0, size + data.count > Self.maxFileBytes {
                rotate()
                written = 0
            }
            if !manager.fileExists(atPath: file.path) {
                guard manager.createFile(atPath: file.path, contents: nil) else {
                    throw CocoaError(.fileWriteUnknown)
                }
            }
            let handle = try FileHandle(forUpdating: file)
            defer { try? handle.close() }
            let end = try handle.seekToEnd()
            if end > 0 {
                // Dòng cuối bị cắt dở (mất điện, tệp hỏng): xuống dòng trước, để bản ghi mới không dính vào dòng hỏng.
                try handle.seek(toOffset: end - 1)
                let last = try handle.read(upToCount: 1)
                try handle.seekToEnd()
                if last != Data([0x0A]) {
                    data.insert(0x0A, at: data.startIndex)
                }
            }
            try handle.write(contentsOf: data)
            currentSize = written + data.count
        } catch {
            failures += 1
            currentSize = nil
        }
    }

    private func rotate() {
        let manager = FileManager.default
        let names = logFileNames()
        try? manager.removeItem(at: url(names[names.count - 1]))
        for index in stride(from: names.count - 2, through: 0, by: -1) {
            try? manager.moveItem(at: url(names[index]), to: url(names[index + 1]))
        }
    }

    private func onQueue<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: body()) }
        }
    }

    private func onQueueThrowing(_ body: @escaping @Sendable () throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            queue.async {
                do {
                    try body()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
