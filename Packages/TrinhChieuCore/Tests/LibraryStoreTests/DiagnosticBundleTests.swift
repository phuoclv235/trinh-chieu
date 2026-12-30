import CoreModel
import Foundation
import Synchronization
import Testing
import ZIPFoundation

@testable import LibraryStore

/// TR.9 PR 3: Sổ sự kiện và số đo sức khoẻ trên đĩa, gói chẩn đoán mới.
@Suite("Chẩn đoán: sổ sự kiện, sức khoẻ, gói chẩn đoán (TR.9)")
struct DiagnosticBundleTests {
    static let utc = TimeZone(identifier: "UTC") ?? .current
    /// 2027-01-15 08:00:00 UTC.
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(_ code: EventCode, at offset: TimeInterval, role: DeviceRole? = nil) -> DiagnosticEvent {
        DiagnosticEvent(at: Self.start.addingTimeInterval(offset), code: code, role: role)
    }

    private func machine() -> DiagnosticSummary.Machine {
        .init(appVersion: "0.9.40 (140)", osVersion: "15.2.0", model: "Mac16,10", memoryGB: 16, cores: 10)
    }

    @Test("Sổ sự kiện: gộp, ghi tệp theo ngày, đọc lại; dòng thời gian mới nhất trước")
    func journalRoundTrip() async throws {
        let dir = try TemporaryDirectory()
        let journal = EventJournalStore(diagnosticsDirectory: dir.url, timeZone: Self.utc, now: { Self.start })
        journal.record(event(.audioOutputLost, at: 0, role: .audioOutput))
        journal.record(event(.audioOutputLost, at: 2, role: .audioOutput))
        journal.record(event(.diagMark, at: 3))
        // Qua nửa đêm UTC: sang tệp của ngày sau.
        journal.record(event(.diagMark, at: 16 * 3_600 + 60))
        await journal.flush()
        let names = try FileManager.default.contentsOfDirectory(atPath: journal.directory.path).sorted()
        #expect(names == ["2027-01-15.jsonl", "2027-01-16.jsonl"])
        let read = await journal.events(since: Self.start)
        #expect(read.skipped == 0)
        #expect(read.events.map(\.code) == [.audioOutputLost, .diagMark, .diagMark])
        #expect(read.events.first?.count == 2)
        let recent = await journal.recent(minimum: .warning)
        #expect(recent.map(\.code) == [.audioOutputLost])
        #expect(await journal.failureCount() == 0)
    }

    @Test("Bảng Tình trạng thấy ngay sự kiện đang gộp, không chờ hết cửa sổ 10 giây")
    func journalLive() async throws {
        let dir = try TemporaryDirectory()
        let journal = EventJournalStore(diagnosticsDirectory: dir.url, timeZone: Self.utc, now: { Self.start })
        journal.record(event(.outputDisplayLost, at: 0, role: .display))
        journal.record(event(.diagMark, at: 1))
        let live = await journal.live()
        #expect(live.map(\.code) == [.outputDisplayLost, .diagMark])
        // Đọc trực tiếp không ghi đôi: sau khi xả, sổ vẫn chỉ có hai dòng.
        await journal.flush()
        #expect(await journal.events(since: Self.start).events.count == 2)
        #expect(await journal.live().count == 2)
    }

    @Test("Sổ hỏng, dòng cụt, tệp tên lạ: bỏ dòng hỏng, giữ phần còn lại, không xoá tệp lạ")
    func journalCorrupt() async throws {
        let dir = try TemporaryDirectory()
        let folder = dir.url.appendingPathComponent(EventJournalFiles.directoryName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let good = EventJournalCodec.lines([event(.diagMark, at: 1)])
        var data = Data("{hỏng\n\u{0}\u{1}\n".utf8)
        data.append(good)
        data.append(Data("{\"at\":\"2027-01-15T08:00:09Z\",\"code\":\"diag-0".utf8))  // dòng cụt, không có \n
        try data.write(to: folder.appendingPathComponent("2027-01-15.jsonl"))
        try Data("ghi chú".utf8).write(to: folder.appendingPathComponent("ghi-chu.txt"))
        let journal = EventJournalStore(diagnosticsDirectory: dir.url, timeZone: Self.utc, now: { Self.start })
        journal.record(event(.diagHitch, at: 20))
        await journal.flush()
        let read = await journal.events(since: Self.start)
        #expect(read.events.map(\.code) == [.diagMark, .diagHitch])
        #expect(read.skipped == 3)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("ghi-chu.txt").path))
    }

    @Test("Thư mục chẩn đoán là một tệp: không ném, không sập, đếm lỗi ghi")
    func journalUnwritable() async throws {
        let dir = try TemporaryDirectory()
        let blocked = dir.url.appendingPathComponent("chan-doan")
        try Data("chắn".utf8).write(to: blocked)
        let journal = EventJournalStore(diagnosticsDirectory: blocked, timeZone: Self.utc, now: { Self.start })
        journal.record(event(.diagMark, at: 0))
        await journal.flush()
        #expect(await journal.events(since: Self.start).events.isEmpty)
        #expect(await journal.failureCount() >= 1)
        let health = HealthLog(diagnosticsDirectory: blocked, timeZone: Self.utc, now: Self.start)
        health.record(HealthSample(at: Self.start, footprintMB: 100))
        await health.flush()
        #expect(await health.failureCount() >= 1)
    }

    @Test("Dọn sổ lúc mở: bỏ tệp quá 14 ngày, giữ tệp hôm nay")
    func journalPrunes() async throws {
        let dir = try TemporaryDirectory()
        let folder = dir.url.appendingPathComponent(EventJournalFiles.directoryName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["2026-12-01.jsonl", "2027-01-02.jsonl", "2027-01-15.jsonl"] {
            try EventJournalCodec.lines([event(.diagMark, at: 0)]).write(to: folder.appendingPathComponent(name))
        }
        let journal = EventJournalStore(diagnosticsDirectory: dir.url, timeZone: Self.utc, now: { Self.start })
        await journal.flush()
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(names == ["2027-01-02.jsonl", "2027-01-15.jsonl"])
    }

    @Test("Số đo sức khoẻ: ghi, đọc lại từ mốc, giữ 7 ngày")
    func healthRoundTrip() async throws {
        let dir = try TemporaryDirectory()
        let folder = dir.url.appendingPathComponent(HealthSampleCodec.directoryName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{}\n".utf8).write(to: folder.appendingPathComponent("2027-01-01.jsonl"))
        let health = HealthLog(diagnosticsDirectory: dir.url, timeZone: Self.utc, now: Self.start)
        for index in 0..<6 {
            health.record(
                HealthSample(
                    at: Self.start.addingTimeInterval(Double(index) * 10), footprintMB: 500 + Double(index),
                    cpuPercent: 12.34, thermal: .nominal, diskFreeGB: 120.06, droppedFrames: ["led": index]))
        }
        await health.flush()
        let read = await health.samples(since: Self.start.addingTimeInterval(25))
        #expect(read.samples.map(\.footprintMB) == [503, 504, 505])
        #expect(read.samples.first?.cpuPercent == 12.3)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("2027-01-01.jsonl").path))
    }

    @Test("Gói chẩn đoán: TOM-TAT.md đứng đầu, đủ tệp, che khoá, đường dẫn, tên máy; ZIP đọc lại được")
    func bundleBuildsAndRedacts() async throws {
        let dir = try TemporaryDirectory()
        let now = Self.start.addingTimeInterval(600)
        let log = IncidentLog(directory: dir.url, now: { now })
        log.record(
            IncidentRecord(
                kind: .stall, startedAt: Self.start.addingTimeInterval(30), duration: 3.2, activity: "mở thư viện",
                recentCommands: ["next"], mode: "live", isShowing: true, appVersion: "0.9.40", osVersion: "15.2"))
        log.record(
            IncidentRecord(
                kind: .deviceLost, startedAt: Self.start.addingTimeInterval(40), duration: 2, recentCommands: [],
                isShowing: true, appVersion: "0.9.40", osVersion: "15.2", device: .audioOutput))
        let journal = EventJournalStore(diagnosticsDirectory: dir.url, timeZone: Self.utc, now: { now })
        journal.record(event(.audioOutputLost, at: 40, role: .audioOutput))
        journal.record(event(.diagMark, at: 100))
        let health = HealthLog(diagnosticsDirectory: dir.url, timeZone: Self.utc, now: now)
        for index in 0..<7 {
            health.record(
                HealthSample(
                    at: Self.start.addingTimeInterval(Double(index) * 60), footprintMB: 400 + Double(index) * 5))
        }
        await health.flush()
        // Một stack treo có đường dẫn thư mục người dùng và một khoá giả (ghép chuỗi để không lộ mẫu khoá trong repo).
        let fakeKey = "sk-" + "ant-" + String(repeating: "x", count: 30)
        try Data("Thread 0\n/Users/nguoi-trinh-chieu/Library/x.dylib\nkey=\(fakeKey)\n".utf8)
            .write(to: dir.url.appendingPathComponent("treo-2027-01-15-080030.txt"))
        try FileManager.default.setAttributes(
            [.modificationDate: Self.start.addingTimeInterval(31)],
            ofItemAtPath: dir.url.appendingPathComponent("treo-2027-01-15-080030.txt").path)
        let devices = Data(#"{"displays":[{"width":3840,"height":2160}],"host":"Phong-May.local"}"#.utf8)
        let sources = DiagnosticBundleSources(
            diagnosticsDirectory: dir.url, incidentLog: log, journal: journal, health: health, machine: machine(),
            devices: devices, settings: Data(#"{"live.clearFade":true}"#.utf8), hostNames: ["Phong-May"],
            launchedAt: Self.start)
        let bundle = await DiagnosticBundleBuilder.build(sources, range: .session, now: now, timeZone: Self.utc)

        let names = bundle.files.map(\.name)
        #expect(names.first == "TOM-TAT.md")
        #expect(
            Set(names) == [
                "TOM-TAT.md", "su-kien/2027-01-15.jsonl", "suc-khoe.jsonl", "thiet-bi.json", "cau-hinh.json",
                "incidents.jsonl", "treo-2027-01-15-080030.txt",
            ])
        let all = bundle.files.map { String(decoding: $0.data, as: UTF8.self) }.joined(separator: "\n")
        #expect(!all.contains(fakeKey))
        #expect(!all.contains("nguoi-trinh-chieu"))
        #expect(!all.contains("Phong-May"))
        #expect(bundle.redactions[.apiKey] == 1)
        #expect(bundle.redactions[.homePath] == 1)
        #expect((bundle.redactions[.hostName] ?? 0) >= 1)
        #expect(bundle.summary.contains("| Phiên bản | 0.9.40 (140) |"))
        #expect(bundle.summary.contains("thiết bị âm thanh đã chọn: 1 lần"))
        #expect(bundle.summary.contains("`diag-001`"))
        #expect(bundle.summary.contains("Đã che"))
        #expect(bundle.summary.contains("cao nhất 430 MB"))

        let destination = try TemporaryDirectory()
        let url = destination.url.appendingPathComponent("goi.zip")
        try Data("gói cũ".utf8).write(to: url)
        try bundle.write(to: url)
        let archive = try Archive(url: url, accessMode: .read)
        #expect(Set(archive.map(\.path)) == Set(names))
        var unpacked = Data()
        for entry in archive where entry.path == "TOM-TAT.md" {
            _ = try archive.extract(entry) { unpacked.append($0) }
        }
        #expect(String(decoding: unpacked, as: UTF8.self) == bundle.summary)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: destination.url.path)
        #expect(leftovers == ["goi.zip"])
    }

    @Test("Gói khi chưa có gì: vẫn có TOM-TAT.md, nói rõ là chưa có dữ liệu")
    func bundleEmpty() async throws {
        let dir = try TemporaryDirectory()
        let sources = DiagnosticBundleSources(
            diagnosticsDirectory: dir.url.appendingPathComponent("chua-co"), incidentLog: nil, journal: nil,
            health: nil, machine: machine(), launchedAt: Self.start)
        let bundle = await DiagnosticBundleBuilder.build(sources, range: .week, now: Self.start, timeZone: Self.utc)
        #expect(bundle.files.map(\.name) == ["TOM-TAT.md"])
        #expect(bundle.summary.contains("Không có."))
        #expect(bundle.summary.contains("Chưa có số đo sức khoẻ"))
        #expect(bundle.redactedTotal == 0)
    }

    @Test("Nhật ký hệ thống: đọc từ lúc mở app (khoảng 7 ngày cũng vậy), qua bộ che; đọc rỗng thì không có tệp")
    func bundleSystemLog() async throws {
        let dir = try TemporaryDirectory()
        let asked = Mutex<Date?>(nil)
        let sources = DiagnosticBundleSources(
            diagnosticsDirectory: dir.url, incidentLog: nil, journal: nil, health: nil, machine: machine(),
            hostNames: ["Phong-May"], launchedAt: Self.start,
            systemLog: { since in
                asked.withLock { $0 = since }
                return Data("2027-01-15T08:00:01Z ERROR [lib.Watch] Phong-May mở /Users/nguoi-trinh-chieu/x\n".utf8)
            })
        let bundle = await DiagnosticBundleBuilder.build(
            sources, range: .week, now: Self.start.addingTimeInterval(60), timeZone: Self.utc)
        #expect(asked.withLock { $0 } == Self.start)
        let file = bundle.files.first { $0.name == "nhat-ky-he-thong.txt" }
        let text = file.map { String(decoding: $0.data, as: UTF8.self) } ?? ""
        #expect(text.contains("ERROR [lib.Watch]"))
        #expect(!text.contains("Phong-May"))
        #expect(!text.contains("nguoi-trinh-chieu"))

        let empty = DiagnosticBundleSources(
            diagnosticsDirectory: dir.url, incidentLog: nil, journal: nil, health: nil, machine: machine(),
            launchedAt: Self.start, systemLog: { _ in nil })
        let none = await DiagnosticBundleBuilder.build(empty, range: .session, now: Self.start, timeZone: Self.utc)
        #expect(!none.files.contains { $0.name == "nhat-ky-he-thong.txt" })
    }

    @Test("Ghi gói vào thư mục không ghi được: ném lỗi, không để lại tệp tạm")
    func bundleWriteFails() async throws {
        let dir = try TemporaryDirectory()
        let sources = DiagnosticBundleSources(
            diagnosticsDirectory: dir.url, incidentLog: nil, journal: nil, health: nil, machine: machine(),
            launchedAt: Self.start)
        let bundle = await DiagnosticBundleBuilder.build(sources, range: .day, now: Self.start, timeZone: Self.utc)
        let missing = dir.url.appendingPathComponent("khong-co/goi.zip")
        #expect(throws: (any Error).self) { try bundle.write(to: missing) }
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.url.path)
        #expect(!names.contains { $0.hasSuffix(".partial") })
    }

    @Test("Tệp đính kèm quá trần bị cắt đuôi và ghi rõ đã cắt")
    func attachmentCapped() throws {
        let dir = try TemporaryDirectory()
        let big = Data(repeating: 0x41, count: DiagnosticBundleBuilder.maxAttachmentBytes + 100)
        try big.write(to: dir.url.appendingPathComponent("treo-lon.txt"))
        let files = DiagnosticBundleBuilder.attachments(in: dir.url, since: .distantPast)
        let file = try #require(files.first)
        #expect(file.data.count < big.count)
        #expect(String(decoding: file.data.suffix(80), as: UTF8.self).contains("đã cắt"))
    }
}
