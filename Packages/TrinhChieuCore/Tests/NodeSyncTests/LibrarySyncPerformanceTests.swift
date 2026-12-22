import CorruptCorpus
import Foundation
import Testing

@testable import NodeSync

/// TM.11: lập kế hoạch cho thư viện 100 000 tệp dưới 200 ms. Tên có "PerformanceTests" nên `scripts/check.sh` chạy
/// riêng, tuần tự.
@Suite("Máy dự phòng: hiệu năng lập kế hoạch đồng bộ thư viện", .serialized)
struct LibrarySyncPerformanceTests {
    @Test("100 000 tệp, một phần tư khác bản, 500 tệp dở: dưới 200 ms")
    func planBudget() {
        var items: [LibraryManifestItem] = []
        var files: [LibraryReplicaFile] = []
        var partials: [LibraryPartialFile] = []
        for index in 0..<100_000 {
            let name = String(format: "%06x", index)
            let path = index % 5 == 0 ? "songs/\(name).json" : "media/\(name.prefix(2))/\(name).mp4"
            items.append(LibraryManifestItem(path: path, byteCount: 1000 + index, modifiedAt: 0, etag: "e\(index)"))
            if index % 4 != 0 {
                files.append(LibraryReplicaFile(path: path, byteCount: 1000 + index, etag: "e\(index)"))
            } else if index % 200 == 0 {
                partials.append(LibraryPartialFile(path: path, etag: "e\(index)", bytesOnDisk: 100))
            }
            if index % 100 == 0 {
                files.append(LibraryReplicaFile(path: "thừa/\(name).json", byteCount: 1, etag: ""))
            }
        }
        // Thứ tự liệt kê của ổ đĩa không xếp sẵn.
        var generator = SeededGenerator(seed: 5)
        files.shuffle(using: &generator)
        let manifest = LibraryManifest(version: 1, items: items)
        let replica = LibraryReplicaSnapshot(files: files, partials: partials)
        _ = LibrarySyncPlanner.plan(manifest: manifest, replica: replica)
        let clock = ContinuousClock()
        var best = Duration.seconds(100)
        var plan = LibrarySyncPlan()
        for _ in 0..<5 {
            best = min(best, clock.measure { plan = LibrarySyncPlanner.plan(manifest: manifest, replica: replica) })
        }
        let milliseconds = Double(best.components.attoseconds) / 1e15 + Double(best.components.seconds) * 1e3
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: đồng bộ thư viện 100 000 tệp \(milliseconds) ms\n".utf8))
        #expect(plan.have == 75_000 && plan.downloads.count == 25_000 && plan.trash.count == 1_000)
        #expect(milliseconds < 200 * CorpusBudget.timeFactor, "\(milliseconds) ms")
    }
}
