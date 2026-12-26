import CoreModel
import Foundation
import ZIPFoundation

/// Gói chẩn đoán mới (TR.9 mục 2.3): dựng trong bộ nhớ để xem trước, rồi mới ghi ZIP.
///
/// Gói theo danh sách cho phép: chỉ các tệp dưới đây, cài đặt và thiết bị do bên gọi đã lọc qua
/// ``DiagnosticAllowlist``. Trước khi ghi, ``DiagnosticRedactor`` quét lại mọi tệp (khoá, token, email, đường dẫn thư
/// mục người dùng, tên máy, địa chỉ IP, số phòng Zoom). Gói chỉ lưu ra máy; Hệ thống không gửi đi đâu.
public struct DiagnosticBundle: Sendable {
    public struct File: Sendable, Hashable {
        /// Đường dẫn trong ZIP.
        public var name: String
        public var data: Data
        /// Câu ngắn cho hộp xem trước.
        public var purpose: String

        public init(name: String, data: Data, purpose: String) {
            self.name = name
            self.data = data
            self.purpose = purpose
        }
    }

    public var range: DiagnosticBundleRange
    public var start: Date
    public var end: Date
    /// `TOM-TAT.md` đứng đầu.
    public var files: [File]
    public var redactions: [DiagnosticRedactor.Kind: Int]
    /// Chữ của `TOM-TAT.md` (cho nút "Xem tóm tắt").
    public var summary: String

    public var totalBytes: Int { files.reduce(0) { $0 + $1.data.count } }
    public var redactedTotal: Int { redactions.values.reduce(0, +) }

    /// Ghi ZIP ra `destination` qua tệp tạm cùng thư mục rồi đổi tên, để lỗi giữa chừng không để lại gói dở. Lỗi thì
    /// ném (đây là việc người dùng bấm, cần biết là không xuất được).
    public func write(to destination: URL) throws {
        let manager = FileManager.default
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).partial")
        do {
            let archive = try Archive(url: temporary, accessMode: .create)
            for file in files {
                let data = file.data
                try archive.addEntry(
                    with: file.name, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .deflate
                ) { position, size in
                    let start = Int(position)
                    return data.subdata(in: start..<min(data.count, start + size))
                }
            }
            // `rename` thay tệp cũ trong một bước (cùng ổ), không có lúc nào mất cả gói cũ lẫn gói mới.
            guard rename(temporary.path, destination.path) == 0 else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: destination.path])
            }
        } catch {
            try? manager.removeItem(at: temporary)  // im-lang: dọn tệp tạm, lỗi gốc được ném tiếp ngay dưới
            throw error
        }
    }
}

/// Nguồn dữ liệu của gói, do tầng ứng dụng gom.
public struct DiagnosticBundleSources: Sendable {
    public var diagnosticsDirectory: URL
    public var incidentLog: IncidentLog?
    public var journal: EventJournalStore?
    public var health: HealthLog?
    public var machine: DiagnosticSummary.Machine
    /// `thiet-bi.json` đã lọc (không tên, không số máy).
    public var devices: Data?
    /// `cau-hinh.json` đã lọc theo danh sách cho phép.
    public var settings: Data?
    /// Tên máy này (và máy con đã biết), để bộ che đổi thành `máy-N`.
    public var hostNames: [String]
    /// Lúc mở app lần này (khoảng "Buổi này").
    public var launchedAt: Date
    /// Đọc nhật ký hệ thống của tiến trình này từ một lúc (`nhat-ky-he-thong.txt`, TR.9 PR 8); chạy ở nền, tự có trần
    /// dòng và thời gian. `nil` (Linux, test) thì không có tệp.
    public var systemLog: (@Sendable (Date) -> Data?)?

    public init(
        diagnosticsDirectory: URL, incidentLog: IncidentLog?, journal: EventJournalStore?, health: HealthLog?,
        machine: DiagnosticSummary.Machine, devices: Data? = nil, settings: Data? = nil, hostNames: [String] = [],
        launchedAt: Date, systemLog: (@Sendable (Date) -> Data?)? = nil
    ) {
        self.diagnosticsDirectory = diagnosticsDirectory
        self.incidentLog = incidentLog
        self.journal = journal
        self.health = health
        self.machine = machine
        self.devices = devices
        self.settings = settings
        self.hostNames = hostNames
        self.launchedAt = launchedAt
        self.systemLog = systemLog
    }
}

public enum DiagnosticBundleBuilder {
    /// Trần mỗi tệp chữ đính kèm (stack treo, báo cáo MetricKit): tệp lớn hơn bị cắt đuôi, ghi rõ đã cắt.
    public static let maxAttachmentBytes = 4 * 1_024 * 1_024
    static let hangPrefix = "treo-"

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    /// Dựng gói cho khoảng `range`, chạy ở nền (đọc đĩa qua hàng đợi của từng sổ). Không ném: tệp đọc hỏng thì bỏ.
    public static func build(
        _ sources: DiagnosticBundleSources, range: DiagnosticBundleRange, now: Date = Date(),
        timeZone: TimeZone = .current
    ) async -> DiagnosticBundle {
        let start = range.start(now: now, launchedAt: sources.launchedAt)
        if let log = sources.incidentLog { await log.flush() }
        let incidents = await sources.incidentLog?.records().filter { $0.startedAt >= start } ?? []
        let journal: (events: [DiagnosticEvent], skipped: Int) = await sources.journal?.events(since: start) ?? ([], 0)
        let health: (samples: [HealthSample], skipped: Int) = await sources.health?.samples(since: start) ?? ([], 0)

        var raw: [DiagnosticBundle.File] = []
        func add(_ name: String, _ data: Data?, _ purpose: String) {
            guard let data, !data.isEmpty else { return }
            raw.append(DiagnosticBundle.File(name: name, data: data, purpose: purpose))
        }
        // Sổ sự kiện, mỗi ngày một tệp như trên đĩa.
        var byDay: [String: [DiagnosticEvent]] = [:]
        for event in journal.events {
            byDay[EventJournalFiles.fileName(for: event.at, timeZone: timeZone), default: []].append(event)
        }
        for name in byDay.keys.sorted() {
            add("su-kien/\(name)", EventJournalCodec.lines(byDay[name] ?? []), "Sổ sự kiện, mỗi dòng một mã")
        }
        var healthData = Data()
        for sample in health.samples { if let line = HealthSampleCodec.line(sample) { healthData.append(line) } }
        add("suc-khoe.jsonl", healthData, "Số đo mỗi 10 giây: bộ nhớ, CPU, khung rớt, nhiệt, đĩa trống")
        add("thiet-bi.json", sources.devices, "Màn, âm thanh đang gắn (không tên, không số máy)")
        add("cau-hinh.json", sources.settings, "Cài đặt theo danh sách cho phép")
        var incidentData = Data()
        for record in incidents {
            guard let line = try? encoder.encode(record) else { continue }
            incidentData.append(line)
            incidentData.append(0x0A)
        }
        add("incidents.jsonl", incidentData, "Nhật ký sự cố")
        add(
            "nhat-ky-he-thong.txt", sources.systemLog?(max(start, sources.launchedAt)),
            "Nhật ký hệ thống của lần chạy này (chỉ dòng của app)")
        for file in attachments(in: sources.diagnosticsDirectory, since: start) {
            add(file.name, file.data, file.purpose)
        }

        var redactor = DiagnosticRedactor(hostNames: sources.hostNames)
        var files = raw.map { file in
            var file = file
            file.data = Data(redactor.redact(String(decoding: file.data, as: UTF8.self)).utf8)
            return file
        }
        let counts = redactor.counts
        let summary = DiagnosticSummary(
            machine: sources.machine, range: range, start: start, end: now, incidents: incidents,
            events: journal.events, samples: health.samples, redactions: counts,
            skippedLines: journal.skipped + health.skipped)
        // Che cả bản tóm tắt (cùng nhãn máy), nhưng số chỗ đã che giữ như đã báo trong tóm tắt.
        let text = redactor.redact(summary.markdown(timeZone: timeZone))
        files.insert(
            DiagnosticBundle.File(name: "TOM-TAT.md", data: Data(text.utf8), purpose: "Tóm tắt đọc được ngay"),
            at: 0)
        return DiagnosticBundle(
            range: range, start: start, end: now, files: files, redactions: counts, summary: text)
    }

    /// `treo-*.txt` và `metrickit/*.json` sửa từ `start`, mới nhất tối đa 20 tệp mỗi loại.
    static func attachments(in directory: URL, since start: Date) -> [DiagnosticBundle.File] {
        let manager = FileManager.default
        func recent(_ folder: URL, prefix: String?, suffix: String) -> [URL] {
            let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
            guard let urls = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else {
                return []
            }
            return urls.compactMap { url -> (URL, Date)? in
                let name = url.lastPathComponent
                guard name.hasSuffix(suffix), prefix.map({ name.hasPrefix($0) }) ?? true else { return nil }
                let values = try? url.resourceValues(forKeys: Set(keys))
                guard values?.isRegularFile ?? false, let date = values?.contentModificationDate, date >= start else {
                    return nil
                }
                return (url, date)
            }
            .sorted { $0.1 > $1.1 }.prefix(20).map(\.0).sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
        var files: [DiagnosticBundle.File] = []
        for url in recent(directory, prefix: hangPrefix, suffix: ".txt") {
            if let data = boundedRead(url) {
                files.append(.init(name: url.lastPathComponent, data: data, purpose: "Stack lúc luồng chính đứng"))
            }
        }
        let metricKit = directory.appendingPathComponent(IncidentLog.metricKitDirectory, isDirectory: true)
        for url in recent(metricKit, prefix: nil, suffix: ".json") {
            if let data = boundedRead(url) {
                files.append(
                    .init(
                        name: "\(IncidentLog.metricKitDirectory)/\(url.lastPathComponent)", data: data,
                        purpose: "Báo cáo của macOS (MetricKit)"))
            }
        }
        return files
    }

    private static func boundedRead(_ url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }  // im-lang: chỉ đọc, lỗi đóng không ảnh hưởng dữ liệu đã đọc
        guard var data = try? handle.read(upToCount: maxAttachmentBytes + 1) else { return nil }
        if data.count > maxAttachmentBytes {
            data = data.prefix(maxAttachmentBytes)
            data.append(Data("\n[Hệ thống đã cắt phần sau của tệp này]\n".utf8))
        }
        return data
    }
}
