import CoreModel
import Foundation
import Testing

@testable import NodeSync

private typealias F = NodeFixtures

@Suite("TM.3: lập kế hoạch đồng bộ media")
struct MediaSyncPlannerTests {
    private func manifest(_ items: [MediaManifestItem]) -> MediaManifest {
        MediaManifest(version: 1, items: items)
    }

    @Test("Tệp đủ cùng etag, cùng số byte thì không tải; etag rỗng cùng số byte thì chấp nhận")
    func satisfied() {
        let list = manifest([F.item("a", bytes: 10), F.item("b", bytes: 20)])
        let cache = MediaCacheSnapshot(complete: [F.cached("a", bytes: 10), F.cached("b", bytes: 20, etag: "")])
        let plan = MediaSyncPlanner.plan(manifest: list, cache: cache)
        #expect(plan.downloads.isEmpty)
        #expect(plan.missingCount == 0)
        #expect(plan.bytesRemaining == 0)
        #expect(plan.evictions.isEmpty)
    }

    @Test("Khác etag, khác số byte, khác phần mở rộng: tải lại từ 0")
    func changed() {
        let list = manifest([
            F.item("a", bytes: 10, etag: "new"), F.item("b", bytes: 20), F.item("c", bytes: 5, ext: "mov"),
            F.item("d", bytes: 7, etag: "7-1"),
        ])
        let cache = MediaCacheSnapshot(complete: [
            F.cached("a", bytes: 10, etag: "old"), F.cached("b", bytes: 21), F.cached("c", bytes: 5, etag: "5-1"),
            F.cached("d", bytes: 8, etag: ""),
        ])
        let plan = MediaSyncPlanner.plan(manifest: list, cache: cache)
        #expect(plan.downloads.map(\.id.rawValue) == ["a", "b", "c", "d"])
        #expect(plan.downloads.allSatisfy { $0.resumeOffset == 0 })
        #expect(plan.missingCount == 4)
        #expect(plan.bytesRemaining == 42)
        // Bản cũ không bị dọn: vẫn phát được tới khi bản mới đủ.
        #expect(plan.evictions.isEmpty)
    }

    @Test("Tệp dở: cùng etag thì nối tiếp; khác etag, dài hơn, etag rỗng thì bỏ; không còn trong danh sách thì bỏ")
    func partials() {
        let list = manifest([
            F.item("a", bytes: 100), F.item("b", bytes: 100), F.item("c", bytes: 100), F.item("d", bytes: 100),
            F.item("e", bytes: 100), F.item("f", bytes: 100),
        ])
        let cache = MediaCacheSnapshot(
            complete: [F.cached("f", bytes: 100)],
            partial: [
                MediaPartialEntry(id: "a", etag: "100-1", bytesOnDisk: 40),
                MediaPartialEntry(id: "b", etag: "khác", bytesOnDisk: 40),
                MediaPartialEntry(id: "c", etag: "100-1", bytesOnDisk: 140),
                MediaPartialEntry(id: "d", etag: "", bytesOnDisk: 10),
                MediaPartialEntry(id: "e", etag: "100-1", bytesOnDisk: 100),
                MediaPartialEntry(id: "f", etag: "100-1", bytesOnDisk: 10),
                MediaPartialEntry(id: "z", etag: "1-1", bytesOnDisk: 1),
            ])
        let plan = MediaSyncPlanner.plan(manifest: list, cache: cache)
        let offsets = Dictionary(uniqueKeysWithValues: plan.downloads.map { ($0.id.rawValue, $0.resumeOffset) })
        #expect(offsets == ["a": 40, "b": 0, "c": 0, "d": 0, "e": 100])
        #expect(plan.discardPartials == [MediaID("b"), MediaID("c"), MediaID("d"), MediaID("f"), MediaID("z")])
        #expect(plan.bytesRemaining == 60 + 100 + 100 + 100 + 0)
    }

    @Test("Thứ tự: urgent theo thứ tự cho, rồi onAir, next, rest; trong nhóm giữ thứ tự danh sách")
    func order() {
        let list = manifest([
            F.item("r1", bytes: 1), F.item("n1", bytes: 1, priority: .next), F.item("o1", bytes: 1, priority: .onAir),
            F.item("r2", bytes: 1), F.item("o2", bytes: 1, priority: .onAir), F.item("n2", bytes: 1, priority: .next),
        ])
        let plan = MediaSyncPlanner.plan(
            manifest: list, cache: MediaCacheSnapshot(), urgent: ["r2", "ngoài-danh-sách", "n2", "r2"])
        #expect(plan.downloads.map(\.id.rawValue) == ["r2", "n2", "o1", "o2", "n1", "r1"])
    }

    @Test("Dọn: chỉ bỏ tệp không cần, cũ nhất trước, tới khi vừa; không bao giờ bỏ tệp cần")
    func eviction() {
        let list = manifest([F.item("need1", bytes: 40), F.item("need2", bytes: 30)])
        let cache = MediaCacheSnapshot(complete: [
            F.cached("need1", bytes: 40, used: -1_000),
            F.cached("old", bytes: 20, used: -500),
            F.cached("older", bytes: 20, used: -900),
            F.cached("fresh", bytes: 20, used: 0),
        ])
        // Cần 40 + 30 = 70; trần 100: còn chỗ cho 30 byte tệp không cần → giữ "fresh" (20), bỏ "older", "old".
        let plan = MediaSyncPlanner.plan(
            manifest: list, cache: cache, limits: MediaSyncLimits(maxCacheBytes: 100))
        #expect(plan.evictions == [MediaID("older"), MediaID("old")])
        #expect(plan.downloads.map(\.id.rawValue) == ["need2"])

        // Không có gì phải tải và còn vừa: không dọn.
        let fits = MediaSyncPlanner.plan(manifest: list, cache: cache, limits: MediaSyncLimits(maxCacheBytes: 1_000))
        #expect(fits.evictions.isEmpty)
    }

    @Test("Riêng danh sách vượt trần: urgent, onAir, next vẫn tải; rest không vừa thì để lại và đếm")
    func overBudget() {
        let list = manifest([
            F.item("o", bytes: 60, priority: .onAir), F.item("n", bytes: 30, priority: .next),
            F.item("r1", bytes: 30), F.item("r2", bytes: 5), F.item("r3", bytes: 50), F.item("u", bytes: 40),
        ])
        let cache = MediaCacheSnapshot(complete: [F.cached("cũ", bytes: 10)])
        let plan = MediaSyncPlanner.plan(
            manifest: list, cache: cache, urgent: ["u"], limits: MediaSyncLimits(maxCacheBytes: 100))
        #expect(plan.downloads.map(\.id.rawValue) == ["u", "o", "n"])
        #expect(plan.overBudgetCount == 3)
        #expect(plan.missingCount == 6)
        #expect(plan.evictions == [MediaID("cũ")])
        #expect(plan.bytesRemaining == 130)

        // Không có urgent: r1 không vừa nhưng r2 (5 byte) vẫn vừa.
        let roomy = MediaSyncPlanner.plan(manifest: list, cache: cache, limits: MediaSyncLimits(maxCacheBytes: 95))
        #expect(roomy.downloads.map(\.id.rawValue) == ["o", "n", "r2"])
        #expect(roomy.overBudgetCount == 3)
    }

    @Test("Mã bị chặn (hỏng hai lần) không tải, vẫn đếm thiếu")
    func blocked() {
        let list = manifest([F.item("a", bytes: 1), F.item("b", bytes: 1)])
        let plan = MediaSyncPlanner.plan(
            manifest: list,
            cache: MediaCacheSnapshot(partial: [MediaPartialEntry(id: "a", etag: "1-1", bytesOnDisk: 0)]),
            blocked: ["a"])
        #expect(plan.downloads.map(\.id.rawValue) == ["b"])
        #expect(plan.blockedCount == 1)
        #expect(plan.missingCount == 2)
        #expect(plan.discardPartials == [MediaID("a")])
    }

    @Test("Số byte cực lớn không tràn số")
    func saturating() {
        let list = manifest([F.item("a", bytes: Int.max, priority: .onAir), F.item("b", bytes: Int.max)])
        let plan = MediaSyncPlanner.plan(manifest: list, cache: MediaCacheSnapshot(complete: [F.cached("x", bytes: 5)]))
        #expect(plan.downloads.map(\.id.rawValue) == ["a"])
        #expect(plan.overBudgetCount == 1)
        #expect(plan.evictions == [MediaID("x")])
    }

    @Test("Tất định: xáo thứ tự bộ đệm với 20 hạt giống cho cùng kế hoạch")
    func deterministic() {
        var items: [MediaManifestItem] = []
        var complete: [MediaCacheEntry] = []
        var partial: [MediaPartialEntry] = []
        let priorities: [MediaSyncPriority] = [.onAir, .next, .rest]
        for index in 0..<300 {
            let id = "m\(index)"
            items.append(F.item(id, bytes: 100 + index, priority: priorities[index % 3]))
            switch index % 5 {
            case 0: complete.append(F.cached(id, bytes: 100 + index))
            case 1: complete.append(F.cached(id, bytes: 100 + index, etag: "cũ"))
            case 2: partial.append(MediaPartialEntry(id: MediaID(id), etag: "\(100 + index)-1", bytesOnDisk: index))
            default: break
            }
        }
        for index in 0..<200 {
            // Nhiều tệp cùng lastUsed để kiểm luật hoà theo mã.
            complete.append(F.cached("x\(index)", bytes: 500, used: Double(index % 7)))
            partial.append(MediaPartialEntry(id: MediaID("p\(index)"), etag: "e", bytesOnDisk: 3))
        }
        let list = manifest(items)
        let limits = MediaSyncLimits(maxCacheBytes: 60_000)
        let urgent: [MediaID] = ["m299", "m7", "m100"]
        let reference = MediaSyncPlanner.plan(
            manifest: list, cache: MediaCacheSnapshot(complete: complete, partial: partial), urgent: urgent,
            limits: limits)
        #expect(!reference.evictions.isEmpty)
        #expect(reference.overBudgetCount > 0)
        for seed in 1...20 {
            var generator = SeededGenerator(seed: UInt64(seed))
            let cache = MediaCacheSnapshot(
                complete: complete.shuffled(using: &generator), partial: partial.shuffled(using: &generator))
            let plan = MediaSyncPlanner.plan(manifest: list, cache: cache, urgent: urgent, limits: limits)
            #expect(plan == reference, "hạt giống \(seed)")
        }
        let needed = Set(items.map(\.id))
        #expect(reference.evictions.allSatisfy { !needed.contains($0) })
    }
}
