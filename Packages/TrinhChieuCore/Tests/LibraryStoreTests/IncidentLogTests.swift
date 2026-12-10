import CoreModel
import CorruptCorpus
import Foundation
import Testing
import ZIPFoundation

@testable import LibraryStore

/// TR.4 PR 1: nhật ký sự cố cục bộ.
@Suite("Nhật ký sự cố (TR.4)")
struct IncidentLogTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func stall(at offset: TimeInterval, duration: Double? = 3, activity: String? = "lưu bài hát")
        -> IncidentRecord
    {
        IncidentRecord(
            kind: .stall, startedAt: Self.start.addingTimeInterval(offset), duration: duration, activity: activity,
            recentCommands: ["goLive", "next"], mode: "live", isShowing: true, appVersion: "1.0", osVersion: "15.1")
    }

    @Test("Ghi rồi đọc lại đúng; mỗi bản ghi một dòng JSON")
    func roundTrip() async throws {
        let dir = try TemporaryDirectory()
        let log = IncidentLog(directory: dir.url, now: { Self.start })
        let records = [stall(at: 0), stall(at: 5, duration: 2.5)]
        for record in records {
            log.record(record)
        }
        await log.flush()
        #expect(await log.records() == records)
        let text = try String(contentsOf: dir.url.appendingPathComponent(IncidentLog.fileName), encoding: .utf8)
        #expect(text.split(separator: "\n").count == 2)
        #expect(await log.writeFailures == 0)
    }

    @Test("stall ghi hai dòng cùng mã (lúc vượt ngưỡng và lúc hết): đọc ra một bản ghi, bản sau")
    func laterLineWins() async throws {
        let dir = try TemporaryDirectory()
        let log = IncidentLog(directory: dir.url, now: { Self.start })
        var ongoing = stall(at: 0, duration: nil)
        log.record(ongoing)
        ongoing.duration = 4.2
        log.record(ongoing)
        await log.flush()
        #expect(await log.records() == [ongoing])
    }

    @Test("Xoay tệp khi quá 1 MB, giữ 3 tệp")
    func rotates() async throws {
        let dir = try TemporaryDirectory()
        let log = IncidentLog(directory: dir.url, now: { Self.start })
        let padding = String(repeating: "x", count: 20_000)
        for index in 0..<200 {
            var record = stall(at: Double(index))
            // Nhãn dài chỉ để tệp đầy nhanh trong test; nhãn thật là chuỗi hằng ngắn.
            record.activity = padding
            log.record(record)
        }
        await log.flush()
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.url.path).sorted()
        #expect(names == ["incidents.1.jsonl", "incidents.2.jsonl", "incidents.jsonl"])
        for name in names {
            let size = try Data(contentsOf: dir.url.appendingPathComponent(name)).count
            #expect(size <= IncidentLog.maxFileBytes)
        }
        let kept = await log.records()
        #expect(!kept.isEmpty && kept.count < 200)
        #expect(kept.last?.startedAt == Self.start.addingTimeInterval(199))
    }

    @Test("Bản ghi quá 60 ngày bị bỏ khi mở")
    func prunesOldRecords() async throws {
        let dir = try TemporaryDirectory()
        let old = IncidentLog(directory: dir.url, now: { Self.start })
        old.record(stall(at: 0))
        old.record(stall(at: 50 * 86_400))
        await old.flush()
        let later = Self.start.addingTimeInterval(61 * 86_400)
        let reopened = IncidentLog(directory: dir.url, now: { later })
        let records = await reopened.records()
        #expect(records.map(\.startedAt) == [Self.start.addingTimeInterval(50 * 86_400)])
        let summary = await reopened.summary(since: Self.start)
        #expect(summary.counts == [.stall: 1])
    }

    // Không đặt ngưỡng thời gian tường cho từng tệp: mỗi vòng có ba lần chuyển sang hàng đợi của nhật ký, trên máy CI
    // đang tải một lần chuyển có thể trễ quá 2 giây dù việc đọc chỉ mất vài mili giây. Treo thật thì `timeLimit` bắt.
    @Test("Tệp nhật ký hỏng mọi kiểu: đọc khoan dung, ghi tiếp được, không sập", .timeLimit(.minutes(1)))
    func corruptFiles() async throws {
        let sampleDir = try TemporaryDirectory()
        let sampleLog = IncidentLog(directory: sampleDir.url, now: { Self.start })
        sampleLog.record(stall(at: 0))
        sampleLog.record(stall(at: 1))
        await sampleLog.flush()
        let sample = try Data(contentsOf: sampleDir.url.appendingPathComponent(IncidentLog.fileName))
        var violations: [String] = []
        for variant in CorruptCorpus.all(for: sample, kind: .json) {
            let dir = try TemporaryDirectory()
            try variant.data.write(to: dir.url.appendingPathComponent(IncidentLog.fileName))
            let stopwatch = CorpusBudget.Stopwatch()
            let log = IncidentLog(directory: dir.url, now: { Self.start })
            _ = await log.records()
            log.record(stall(at: 10))
            await log.flush()
            let after = await log.records()
            let measurement = stopwatch.stop()
            if !after.contains(where: { $0.startedAt == Self.start.addingTimeInterval(10) }) {
                violations.append("\(variant): bản ghi mới không đọc lại được")
            }
            if measurement.peakGrowthBytes > CorpusBudget.memoryGrowthBytes {
                violations.append("\(variant): \(measurement)")
            }
        }
        #expect(violations.isEmpty, "\(violations.joined(separator: "\n"))")
    }

    @Test("Thư mục chẩn đoán là một tệp, hoặc incidents.jsonl là thư mục: không ném, không sập, đếm lỗi ghi")
    func unwritableDirectory() async throws {
        let dir = try TemporaryDirectory()
        let blocked = dir.url.appendingPathComponent("chan-doan")
        try Data("tệp chắn chỗ".utf8).write(to: blocked)
        let log = IncidentLog(directory: blocked, now: { Self.start })
        log.record(stall(at: 0))
        await log.flush()
        #expect(await log.records().isEmpty)
        #expect(await log.writeFailures >= 1)

        let other = try TemporaryDirectory()
        try FileManager.default.createDirectory(
            at: other.url.appendingPathComponent(IncidentLog.fileName), withIntermediateDirectories: true)
        let second = IncidentLog(directory: other.url, now: { Self.start })
        second.record(stall(at: 0))
        await second.flush()
        #expect(await second.writeFailures >= 1)
    }

    @Test("8 luồng ghi cùng lúc: đủ bản ghi, không hỏng dòng")
    func concurrentWriters() async throws {
        let dir = try TemporaryDirectory()
        let log = IncidentLog(directory: dir.url, now: { Self.start })
        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<8 {
                group.addTask {
                    for index in 0..<20 {
                        let record = IncidentRecord(
                            kind: .renderStall, startedAt: Self.start.addingTimeInterval(Double(worker * 100 + index)),
                            duration: 0.6)
                        log.record(record)
                    }
                }
            }
        }
        await log.flush()
        #expect(await log.records().count == 160)
    }

    @Test("hitch đi qua giới hạn tần suất trước khi ghi")
    func throttlesHitches() async throws {
        let dir = try TemporaryDirectory()
        let log = IncidentLog(directory: dir.url, now: { Self.start })
        for index in 0..<5 {
            log.record(
                IncidentRecord(
                    kind: .hitch, startedAt: Self.start.addingTimeInterval(Double(index)), duration: 0.3,
                    activity: "lưu bài hát"))
        }
        await log.flush()
        let records = await log.records()
        #expect(records.count == 1)
        #expect(records.first?.count == 5)
    }

    @Test("Riêng tư: chạy một phiên với nội dung mang chuỗi đánh dấu, nhật ký và gói xuất không chứa chuỗi đó")
    @MainActor func privacy() async throws {
        let marker = "DAUVET-RIENG-TU-7F3A"
        let dir = try TemporaryDirectory()
        let provider = InMemoryContentProvider()
        let element = TextElement(slot: .body, text: "Lời bài hát \(marker)")
        let song = Presentation(
            id: fixedID(100), kind: .song, title: "Bài \(marker)", createdAt: Self.start, modifiedAt: Self.start,
            groups: [
                SlideGroup(
                    label: GroupLabel(kind: .verse, number: 1),
                    slides: [Slide(id: fixedID(1), elements: [.text(element)])])
            ])
        provider.presentations[song.id] = song
        let crumbs = CommandBreadcrumbs()
        let activity = ActivityMarker()
        let controller = ShowController(
            provider: provider, sink: LastSceneSink(), resolver: SceneResolver(), log: InMemoryServiceLog(),
            clock: ManualShowClock(now: Self.start), commandObserver: crumbs)
        let token = activity.begin("lưu bài hát")
        controller.send(.goLive(.presentation(id: song.id, arrangementID: nil), slideIndex: 0))
        controller.send(.setMediaMuted(true))
        controller.send(.next)

        let log = IncidentLog(directory: dir.url, now: { Self.start })
        log.record(
            IncidentRecord(
                kind: .stall, startedAt: Self.start, duration: 3, activity: activity.current,
                recentCommands: crumbs.names(), mode: "live", isShowing: true, appVersion: "1.0", osVersion: "15"))
        activity.end(token)
        await log.flush()
        let bundle = dir.url.appendingPathComponent("chan-doan.zip")
        try await log.exportBundle(to: bundle)

        let text = try String(contentsOf: dir.url.appendingPathComponent(IncidentLog.fileName), encoding: .utf8)
        #expect(!text.contains(marker))
        #expect(text.contains("goLive"))
        #expect(!text.contains(song.id.uuidString))
        let archive = try Archive(url: bundle, accessMode: .read)
        var unpacked = Data()
        for entry in archive {
            _ = try archive.extract(entry) { unpacked.append($0) }
        }
        #expect(!unpacked.isEmpty)
        #expect(unpacked.range(of: Data(marker.utf8)) == nil)
    }

    @Test("Xuất gói chẩn đoán: có các tệp nhật ký và tệp MetricKit, ghi đè gói cũ")
    func exportBundle() async throws {
        let dir = try TemporaryDirectory()
        let log = IncidentLog(directory: dir.url, now: { Self.start })
        log.record(stall(at: 0))
        await log.flush()
        let metricKit = dir.url.appendingPathComponent(IncidentLog.metricKitDirectory)
        try FileManager.default.createDirectory(at: metricKit, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: metricKit.appendingPathComponent("crash-1.json"))
        let destination = try TemporaryDirectory()
        let bundle = destination.url.appendingPathComponent("goi.zip")
        try Data("cũ".utf8).write(to: bundle)
        try await log.exportBundle(to: bundle)
        let archive = try Archive(url: bundle, accessMode: .read)
        let paths = archive.map(\.path).sorted()
        #expect(paths == ["incidents.jsonl", "metrickit/crash-1.json"])
    }

    @Test("Xuất gói ngay sau một lần khựng (còn trong cửa sổ gộp): gói vẫn có lần khựng đó")
    func exportIncludesPendingHitch() async throws {
        let dir = try TemporaryDirectory()
        let log = IncidentLog(directory: dir.url, now: { Self.start })
        let hitch = IncidentRecord(
            kind: .hitch, startedAt: Self.start, duration: 0.2, activity: "đổi slide",
            recentCommands: ["next"], mode: "live", isShowing: true, appVersion: "1.0", osVersion: "15.1")
        log.record(hitch)
        let destination = try TemporaryDirectory()
        let bundle = destination.url.appendingPathComponent("goi.zip")
        try await log.exportBundle(to: bundle)
        let archive = try Archive(url: bundle, accessMode: .read)
        var unpacked = Data()
        for entry in archive {
            _ = try archive.extract(entry) { unpacked.append($0) }
        }
        #expect(unpacked.range(of: Data("đổi slide".utf8)) != nil)
        #expect(await log.records() == [hitch])
    }
}

/// TR.4 PR 2: báo cáo MetricKit lưu cạnh nhật ký.
@Suite("Nhật ký sự cố: báo cáo MetricKit (TR.4)")
struct IncidentLogMetricKitTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Lưu JSON gốc vào metrickit/, bản ghi tóm tắt kèm tên tệp; macOS giao lại cùng báo cáo thì bỏ qua")
    func storesPayloadOnce() async throws {
        let dir = try TemporaryDirectory()
        let log = IncidentLog(directory: dir.url, now: { Self.start })
        let payload = Data(#"{"crashDiagnostics":[{"x":1}]}"#.utf8)
        let crash = IncidentRecord(kind: .crashReport, startedAt: Self.start)
        log.recordMetricKitPayload(payload, records: [crash])
        log.recordMetricKitPayload(payload, records: [crash])
        await log.flush()
        let name = IncidentLog.metricKitFileName(for: payload)
        #expect(name.hasPrefix("mx-") && name.hasSuffix(".json") && name.count == 24)
        let stored = dir.url.appendingPathComponent(IncidentLog.metricKitDirectory).appendingPathComponent(name)
        #expect(try Data(contentsOf: stored) == payload)
        let records = await log.records()
        #expect(records.count == 1)
        #expect(records.first?.attachment == name)
        #expect(records.first?.kind == .crashReport)
    }

    @Test("Giữ 20 tệp MetricKit mới nhất")
    func keepsNewest() async throws {
        let dir = try TemporaryDirectory()
        let log = IncidentLog(directory: dir.url, now: { Self.start })
        for index in 0..<25 {
            log.recordMetricKitPayload(Data("{\"n\":\(index)}".utf8), records: [])
        }
        await log.flush()
        let folder = dir.url.appendingPathComponent(IncidentLog.metricKitDirectory)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.count == IncidentLog.keptMetricKitFiles)
    }

    @Test("Thư mục metrickit là một tệp: không ghi được, không sập, không có bản ghi")
    func unwritable() async throws {
        let dir = try TemporaryDirectory()
        try Data("chặn".utf8).write(to: dir.url.appendingPathComponent(IncidentLog.metricKitDirectory))
        let log = IncidentLog(directory: dir.url, now: { Self.start })
        log.recordMetricKitPayload(Data("{}".utf8), records: [IncidentRecord(kind: .hangReport, startedAt: Self.start)])
        await log.flush()
        #expect(await log.records().isEmpty)
        #expect(await log.writeFailures == 1)
    }
}
