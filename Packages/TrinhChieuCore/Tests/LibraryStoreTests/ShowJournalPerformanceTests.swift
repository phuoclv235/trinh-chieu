import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// TR.2 mục 2.3: `record` trả về ngay trên luồng gọi; ghi đĩa được gộp. Chạy riêng (tên có "PerformanceTests").
@Suite("Sổ trạng thái: hiệu năng", .serialized)
struct ShowJournalPerformanceTests {
    @Test("record dưới 50 micro giây ở p99 với hàng chờ 50 bản")
    func recordLatency() async throws {
        let directory = try TemporaryDirectory()
        let journal = ShowJournal(directory: directory.url, appBuild: "perf")
        let states = (0..<10).map { journalState(slide: $0, queue: ShowState.maxAudioQueue) }
        let clock = ContinuousClock()
        var samples: [Duration] = []
        samples.reserveCapacity(10_000)
        for index in 0..<10_000 {
            let state = states[index % states.count]
            let start = clock.now
            journal.record(state)
            samples.append(start.duration(to: clock.now))
        }
        await journal.flush()
        samples.sort()
        let p99 = samples[samples.count * 99 / 100]
        let micro = Double(p99.components.attoseconds) / 1e12 + Double(p99.components.seconds) * 1e6
        reportMeasurement(String(format: "ShowJournal.record p99 %.1f µs", micro))
        #expect(p99 < .microseconds(50))
    }

    @Test("1.000 lần record liên tiếp: không quá 3 lần ghi đĩa mỗi giây")
    func coalescedWrites() async throws {
        let directory = try TemporaryDirectory()
        let journal = ShowJournal(directory: directory.url, appBuild: "perf")
        let clock = ContinuousClock()
        let start = clock.now
        for index in 0..<1_000 {
            journal.record(journalState(slide: index))
            try await Task.sleep(for: .milliseconds(1))
        }
        try await Task.sleep(for: .milliseconds(500))
        let elapsed = start.duration(to: clock.now)
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        let writes = await journal.writeCount
        reportMeasurement(String(format: "ShowJournal %ld lần ghi trong %.2f giây", writes, seconds))
        #expect(writes >= 1)
        #expect(Double(writes) / seconds <= 3)
        await journal.flush()
        #expect(await journal.latestSnapshot()?.live?.slideIndex == 999)
    }
}
