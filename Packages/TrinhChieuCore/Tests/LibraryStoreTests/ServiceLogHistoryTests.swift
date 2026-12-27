import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import LibraryStore

/// TS.1: liệt kê, đọc lại, xoá nhật ký buổi nhóm cũ.
@Suite("LibraryStore: xem lại nhật ký buổi nhóm")
@MainActor
struct ServiceLogHistoryTests {
    func writeLog(_ log: ServiceLog, day: String, in dir: URL) throws -> String {
        let name = "\(day)-\(UUID().uuidString).json"
        let logs = dir.appendingPathComponent("logs")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        try DocumentCoding.encode(log).write(to: logs.appendingPathComponent(name))
        return name
    }

    @Test("Liệt kê mới nhất trước, nhật ký đang ghi đứng đầu, đọc lại và dựng báo cáo có tên bài")
    func listAndLoad() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let song = makeSong(1, title: "Bài thử")
        try writeDocument(song, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        let old = ServiceLog(
            startedAt: clock.now.addingTimeInterval(-14 * 86_400),
            events: [
                .init(at: clock.now.addingTimeInterval(-14 * 86_400), type: .goLive, presentationID: song.id),
                .init(at: clock.now.addingTimeInterval(-14 * 86_400 + 60), type: .clearAll),
            ])
        let newer = ServiceLog(startedAt: clock.now.addingTimeInterval(-7 * 86_400))
        _ = try writeLog(old, day: "2026-11-04", in: dir.url)
        _ = try writeLog(newer, day: "2026-11-11", in: dir.url)
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        store.record(ServiceLogEvent(at: clock.now, type: .rehearsal, enabled: true))

        let list = await store.serviceLogSummaries()
        #expect(list.count == 3)
        #expect(list[0].isCurrent)
        #expect(list[1].startedAt == newer.startedAt)
        #expect(list[2].startedAt == old.startedAt)
        #expect(list[2].eventCount == 2)
        #expect(list.allSatisfy { $0.problem == nil })

        let loaded = try #require(await store.loadServiceLog(list[2]))
        let report = store.serviceLogReport(for: loaded)
        #expect(report.segments.first?.title == "Bài thử")
        #expect(report.songs.count == 1)
        let current = try #require(await store.loadServiceLog(list[0]))
        #expect(current.events.count == 1)
        #expect(await store.serviceLogSummaries(limit: 1).count == 1)
        await store.close()
    }

    @Test("Dò lỗi T31: giới hạn số buổi chỉ đọc đủ các ngày mới nhất, ngày cuối đọc trọn, tên lạ không chen lên trước")
    func limitReadsNewestDaysOnly() throws {
        let dir = try TemporaryDirectory()
        let base = Date(timeIntervalSince1970: 1_790_000_000)
        for (index, day) in ["2026-11-01", "2026-11-02", "2026-11-03", "2026-11-03"].enumerated() {
            _ = try writeLog(
                ServiceLog(startedAt: base.addingTimeInterval(Double(index) * 86_400)), day: day, in: dir.url)
        }
        try Data("{}".utf8).write(to: dir.url.appendingPathComponent("logs/ghi-chu.json"))
        let logs = dir.url.appendingPathComponent("logs")
        let two = LibraryStore.scanServiceLogs(in: logs, skipping: nil, maxBytes: 1_024 * 1_024, limit: 2)
        #expect(two.count == 2)
        #expect(two.allSatisfy { $0.relativePath.contains("2026-11-03") })
        let three = LibraryStore.scanServiceLogs(in: logs, skipping: nil, maxBytes: 1_024 * 1_024, limit: 3)
        #expect(three.count == 3)
        #expect(three.contains { $0.relativePath.contains("2026-11-02") })
        #expect(LibraryStore.scanServiceLogs(in: logs, skipping: nil, maxBytes: 1_024 * 1_024).count == 4)
    }

    @Test("Không có thư mục logs/: danh sách rỗng")
    func noLogs() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        try? FileManager.default.removeItem(at: dir.url.appendingPathComponent("logs"))
        #expect(await store.serviceLogSummaries().isEmpty)
        await store.close()
    }

    @Test("Tệp hỏng (cắt cụt, rỗng, không phải JSON, quá 8 MB): danh sách đủ dòng, có lời báo, không sập")
    func corruptFiles() async throws {
        let dir = try TemporaryDirectory()
        let sample = try DocumentCoding.encode(
            ServiceLog(
                startedAt: Date(timeIntervalSince1970: 1_790_000_000),
                events: [
                    .init(at: Date(timeIntervalSince1970: 1_790_000_000), type: .clearAll)
                ]))
        let variants = CorruptCorpus.variants(of: sample)
        let logs = dir.url.appendingPathComponent("logs")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        for variant in variants {
            try variant.data.write(to: logs.appendingPathComponent("2026-11-01-\(UUID().uuidString).json"))
        }
        try Data().write(to: logs.appendingPathComponent("2026-11-02-\(UUID().uuidString).json"))
        let huge = Data(repeating: 0x20, count: 9 * 1_024 * 1_024)
        try huge.write(to: logs.appendingPathComponent("2026-11-03-\(UUID().uuidString).json"))
        // Tên lạ, không phải JSON: bỏ qua lặng lẽ.
        try Data("rác".utf8).write(to: logs.appendingPathComponent("ghi-chu.json"))
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let list = await store.serviceLogSummaries()
        #expect(list.count == variants.count + 2)
        #expect(list.contains { $0.problem == "Tệp nhật ký quá lớn" })
        #expect(list.filter { $0.problem == nil }.allSatisfy { $0.startedAt != nil })
        for summary in list where summary.problem != nil {
            #expect(await store.loadServiceLog(summary) == nil)
        }
        await store.close()
    }

    @Test("Xoá một buổi vào thùng rác rồi hoàn tác; không xoá được nhật ký đang ghi")
    func trashAndRestore() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let name = try writeLog(ServiceLog(startedAt: clock.now), day: "2026-11-04", in: dir.url)
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let summary = try #require(await store.serviceLogSummaries().first)
        let ticket = try store.trashServiceLog(summary)
        #expect(!fileExists(dir.url.appendingPathComponent("logs/\(name)")))
        #expect(fileExists(dir.url.appendingPathComponent(".trash/\(ticket.trashFileName)")))
        #expect(await store.serviceLogSummaries().isEmpty)
        try store.restoreServiceLog(ticket)
        #expect(await store.serviceLogSummaries().count == 1)

        store.record(ServiceLogEvent(at: clock.now, type: .clearAll))
        let current = try #require(await store.serviceLogSummaries().first { $0.isCurrent })
        #expect(throws: LibraryStoreError.self) { try store.trashServiceLog(current) }
        await store.close()
    }
}

/// TS.1: quét 200 tệp nhật ký dưới 1 giây. Chạy riêng (tên có "PerformanceTests").
@Suite("LibraryStore: quét nhật ký buổi nhóm, hiệu năng", .serialized)
@MainActor
struct ServiceLogHistoryPerformanceTests {
    @Test("Quét 200 tệp nhật ký dưới 1 giây")
    func twoHundredFiles() async throws {
        let dir = try TemporaryDirectory()
        let logs = dir.url.appendingPathComponent("logs")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        let t0 = Date(timeIntervalSince1970: 1_790_000_000)
        let events = (0..<200).map {
            ServiceLogEvent(at: t0.addingTimeInterval(Double($0)), type: .goLive, presentationID: UUID())
        }
        for index in 0..<200 {
            let log = ServiceLog(startedAt: t0.addingTimeInterval(Double(index) * 86_400), events: events)
            try DocumentCoding.encode(log).write(
                to: logs.appendingPathComponent("2026-01-01-\(UUID().uuidString).json"))
        }
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let clock = ContinuousClock()
        let start = clock.now
        let list = await store.serviceLogSummaries()
        let elapsed = start.duration(to: clock.now)
        reportMeasurement("quét 200 nhật ký \(elapsed)")
        #expect(list.count == 200)
        #expect(elapsed < .seconds(1))
        await store.close()
    }
}
