import CoreModel
import Foundation
import Testing

@testable import LibraryStore

@Suite("LibraryStore: nhật ký buổi nhóm")
@MainActor
struct ServiceLogTests {
    @Test("Ghi nhật ký theo lô: chưa tới hạn thì chưa ghi, flush ghi đủ sự kiện vào logs/<ngày>-<uuid>.json")
    func writesInBatches() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let planID = UUID()
        store.beginServiceLog(planID: planID)
        let sink: any ServiceLogSink = store
        let events = [
            ServiceLogEvent(at: clock.now, type: .goLive, itemID: UUID(), presentationID: UUID(), slideID: UUID()),
            ServiceLogEvent(at: clock.now.addingTimeInterval(1.5), type: .clearLayer, layer: .slide),
        ]
        for event in events {
            sink.record(event)
        }
        #expect(store.serviceLogTask != nil)
        let logs = dir.url.appendingPathComponent("logs")
        #expect(try FileManager.default.contentsOfDirectory(atPath: logs.path).isEmpty)

        await store.flush()
        let names = try FileManager.default.contentsOfDirectory(atPath: logs.path)
        #expect(names.count == 1)
        let name = try #require(names.first)
        let day = FileTimestamp.day(from: clock.now, timeZone: TimeZone(secondsFromGMT: 7 * 3_600)!)
        #expect(name.hasPrefix(day + "-"))
        let log = try DocumentCoding.decode(ServiceLog.self, from: Data(contentsOf: logs.appendingPathComponent(name)))
        #expect(log.planID == planID)
        #expect(log.events.count == 2)
        #expect(log.events.map(\.type) == [.goLive, .clearLayer])

        // Nhật ký mới: nhật ký cũ đã ghi xong, tệp mới riêng.
        store.beginServiceLog(planID: nil)
        sink.record(ServiceLogEvent(at: clock.now, type: .freeze, enabled: true))
        await store.close()
        #expect(try FileManager.default.contentsOfDirectory(atPath: logs.path).count == 2)
    }

    @Test("Nhật ký gắn với chương trình lên màn: đổi chương trình mở nhật ký mới, nghỉ quá 6 giờ cũng vậy (T9)")
    func logFollowsActivePlan() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let sink: any ServiceLogSink = store
        let first = UUID()
        let second = UUID()
        // Sự kiện chưa có chương trình rồi chương trình lên màn: cùng một nhật ký, nhận chương trình đó.
        sink.record(ServiceLogEvent(at: clock.now, type: .freeze, enabled: true), planID: nil)
        sink.record(ServiceLogEvent(at: clock.now.addingTimeInterval(1), type: .goLive, itemID: UUID()), planID: first)
        // Sự kiện không kèm chương trình (Kinh Thánh tự do) vẫn vào nhật ký đang mở.
        sink.record(ServiceLogEvent(at: clock.now.addingTimeInterval(2), type: .clearLayer, layer: .slide), planID: nil)
        #expect(store.currentServiceLog?.planID == first)
        #expect(store.currentServiceLog?.events.count == 3)
        // Chương trình khác lên màn: nhật ký mới.
        sink.record(ServiceLogEvent(at: clock.now.addingTimeInterval(3), type: .goLive, itemID: UUID()), planID: second)
        #expect(store.currentServiceLog?.planID == second)
        #expect(store.currentServiceLog?.events.count == 1)
        // Cùng chương trình tuần sau (nghỉ quá 6 giờ): nhật ký mới, vẫn của chương trình đó.
        let later = clock.now.addingTimeInterval(7 * 24 * 3_600)
        sink.record(ServiceLogEvent(at: later, type: .goLive, itemID: UUID()), planID: second)
        #expect(store.currentServiceLog?.planID == second)
        #expect(store.currentServiceLog?.startedAt == later)
        await store.close()
        let logs = dir.url.appendingPathComponent("logs")
        #expect(try FileManager.default.contentsOfDirectory(atPath: logs.path).count == 3)
    }

    @Test("Ghi theo lô tự chạy sau chu kỳ")
    func batchTimerFires() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        var configuration = testConfiguration(clock: clock)
        configuration.serviceLogInterval = .milliseconds(10)
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: configuration)
        store.record(ServiceLogEvent(at: clock.now, type: .rehearsal, enabled: true))
        let timer = try #require(store.serviceLogTask)
        await timer.value
        #expect(store.serviceLogTask == nil)
        #expect(store.serviceLog?.hasUnwrittenEvents == false)
        await store.close()
        let logs = try FileManager.default.contentsOfDirectory(atPath: dir.url.appendingPathComponent("logs").path)
        #expect(logs.count == 1)
    }
}
