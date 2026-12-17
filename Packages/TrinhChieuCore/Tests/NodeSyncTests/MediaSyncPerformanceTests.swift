import CoreModel
import CorruptCorpus
import Foundation
import Testing

@testable import NodeSync

private typealias F = NodeFixtures

/// TM.3: lập kế hoạch cho 10 000 mục dưới 50 ms. Tên có "PerformanceTests" nên `scripts/check.sh` chạy riêng, tuần
/// tự, và bỏ khi chạy dưới TSan.
@Suite("Máy con: hiệu năng lập kế hoạch media", .serialized)
struct MediaSyncPerformanceTests {
    @Test("10 000 mục, bộ đệm 10 000 tệp và 500 tệp dở: dưới 50 ms")
    func planBudget() {
        let priorities: [MediaSyncPriority] = [.onAir, .next, .rest]
        var items: [MediaManifestItem] = []
        var complete: [MediaCacheEntry] = []
        var partial: [MediaPartialEntry] = []
        for index in 0..<10_000 {
            let id = String(format: "%012x", index)
            items.append(F.item(id, bytes: 1_000_000 + index, priority: priorities[index % 3]))
            if index % 2 == 0 {
                complete.append(F.cached(id, bytes: 1_000_000 + index, etag: index % 4 == 0 ? nil : "cũ"))
            } else if index % 20 == 1 {
                partial.append(MediaPartialEntry(id: MediaID(id), etag: "\(1_000_000 + index)-1", bytesOnDisk: 10))
            }
            complete.append(F.cached("x" + id, bytes: 2_000_000, used: Double(index)))
        }
        let manifest = MediaManifest(version: 1, items: items)
        let cache = MediaCacheSnapshot(complete: complete, partial: partial)
        let urgent = (0..<50).map { MediaID(String(format: "%012x", $0 * 7)) }
        let limits = MediaSyncLimits(maxCacheBytes: 15_000_000_000)
        // Một lượt làm nóng.
        _ = MediaSyncPlanner.plan(manifest: manifest, cache: cache, urgent: urgent, limits: limits)
        let clock = ContinuousClock()
        var best = Duration.seconds(100)
        var plan = MediaSyncPlan()
        for _ in 0..<5 {
            let elapsed = clock.measure {
                plan = MediaSyncPlanner.plan(manifest: manifest, cache: cache, urgent: urgent, limits: limits)
            }
            best = min(best, elapsed)
        }
        let milliseconds = Double(best.components.attoseconds) / 1e15 + Double(best.components.seconds) * 1e3
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: lập kế hoạch 10 000 mục \(milliseconds) ms\n".utf8))
        #expect(!plan.downloads.isEmpty)
        #expect(!plan.evictions.isEmpty)
        #expect(milliseconds < 50 * CorpusBudget.timeFactor, "\(milliseconds) ms")
    }
}
