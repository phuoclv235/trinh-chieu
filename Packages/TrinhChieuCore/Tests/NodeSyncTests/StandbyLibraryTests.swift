import Foundation
import Testing

@testable import NodeSync

@Suite("TM.11: danh sách tệp thư viện và kế hoạch đồng bộ bản sao")
struct StandbyLibraryTests {
    private func item(_ path: String, _ bytes: Int = 10, etag: String = "e") -> LibraryManifestItem {
        LibraryManifestItem(path: path, byteCount: bytes, modifiedAt: 0, etag: etag)
    }

    private func file(_ path: String, _ bytes: Int = 10, etag: String = "e") -> LibraryReplicaFile {
        LibraryReplicaFile(path: path, byteCount: bytes, etag: etag)
    }

    @Test("Đường dẫn độc hại bị từ chối, đường dẫn thật được nhận")
    func paths() {
        let bad = [
            "", "/", "/etc/passwd", "..", ".", "../a", "a/..", "a/../b", "a/./b", "a//b", "a/", "a\u{0}b", "a\nb",
            "a\u{7F}", "a\u{85}b", String(repeating: "a", count: 513), String(repeating: "ế", count: 400),
        ]
        for path in bad {
            #expect(!LibraryPath.isSafe(path), "\(path)")
        }
        let good = [
            "songs/Thánh ca 12.json", "media/ab/cd.mp4", "...", "a/...b", ".cache/media/x", "a b%2F..c",
            String(repeating: "a", count: 512),
        ]
        for path in good {
            #expect(LibraryPath.isSafe(path), "\(path)")
            #expect(LibraryPath.encoded(path).removingPercentEncoding == path)
        }
    }

    @Test("Luật loại trừ, danh sách tất định, số phiên bản chỉ tăng khi nội dung đổi")
    func builder() {
        func facts(_ path: String, _ bytes: Int = 5) -> LibraryFileFacts {
            LibraryFileFacts(path: path, byteCount: bytes, modifiedAt: NodeFixtures.t0)
        }
        let files = [
            "songs/b.json", "songs/a.json", "media/x.mp4", ".cache/media/thu.jpg", ".cache/index.db", ".trash/a.json",
            "songs/a.json.bak", "songs/a.conflict-2026.json", "x.tmp", "m.mp4.part", ".DS_Store",
        ].map { facts($0) }
        let first = LibraryManifestBuilder.build(files: files + [facts("../ra-ngoai"), facts("am.mp4", -1)])
        #expect(
            first.manifest.items.map(\.path)
                == [".cache/media/thu.jpg", "media/x.mp4", "songs/a.json", "songs/b.json"])
        #expect(first.excludedCount == 7 && first.rejectedCount == 2)
        #expect(first.manifest.version == 1)
        let same = LibraryManifestBuilder.build(files: files.reversed(), previous: first.manifest)
        #expect(same.manifest == first.manifest)
        let changed = LibraryManifestBuilder.build(files: files + [facts("songs/c.json")], previous: first.manifest)
        #expect(changed.manifest.version == 2)
        #expect(changed.manifest.item("songs/c.json")?.byteCount == 5)
        #expect(changed.manifest.item("songs/d.json") == nil)
    }

    @Test("Đọc danh sách: mục hỏng bị bỏ và đếm; hỏng cả danh sách thì không đọc")
    func lenientManifest() throws {
        let manifest = LibraryManifest(version: 3, items: [item("a.json"), item("b.mp4")])
        let line = try #require(NodeCoding.encodeLine(manifest))
        #expect(NodeCoding.decode(LibraryManifest.self, from: line) == manifest)
        let mixed = line.replacingOccurrences(of: "\"a.json\"", with: "\"../a.json\"")
        let read = try #require(NodeCoding.decode(LibraryManifest.self, from: mixed))
        #expect(read.items.map(\.path) == ["b.mp4"])
        #expect(read.droppedItems == 1 && !read.isComplete)
        for broken in [String(line.dropLast(5)), "{\"version\":3}", "{\"version\":3,\"items\":{}}", "[]", ""] {
            #expect(NodeCoding.decode(LibraryManifest.self, from: broken) == nil, "\(broken)")
        }
    }

    @Test("Kế hoạch: đúng bản thì giữ, dở thì nối tiếp, tài liệu trước, media đang lên màn trước phần còn lại")
    func plan() {
        let manifest = LibraryManifest(
            version: 1,
            items: [
                item("media/a.mp4", 100), item("media/b.mp4", 100), item("media/c.mp4", 100), item("songs/1.json", 10),
                item("songs/2.json", 10),
            ])
        let replica = LibraryReplicaSnapshot(
            files: [
                file("songs/1.json"), file("songs/2.json", 10, etag: ""), file("media/a.mp4", 90, etag: "cũ"),
                file("songs/thua.json"),
            ],
            partials: [
                LibraryPartialFile(path: "media/b.mp4", etag: "e", bytesOnDisk: 40),
                LibraryPartialFile(path: "media/c.mp4", etag: "cũ", bytesOnDisk: 40),
                LibraryPartialFile(path: "media/la.mp4", etag: "e", bytesOnDisk: 1),
            ])
        let plan = LibrarySyncPlanner.plan(manifest: manifest, replica: replica, urgent: ["media/c.mp4"])
        #expect(
            plan.downloads.map(\.item.path) == ["songs/2.json", "media/c.mp4", "media/a.mp4", "media/b.mp4"])
        #expect(plan.downloads.map(\.resumeOffset) == [0, 0, 0, 40])
        #expect(plan.downloads.map(\.replaces) == [true, false, true, false])
        #expect(plan.trash == ["songs/thua.json"])
        #expect(plan.discardPartials == ["media/c.mp4", "media/la.mp4"])
        #expect(plan.have == 1 && plan.need == 5 && plan.bytesLeft == 270)
        #expect(plan.progress == StandbyAck.Library(have: 1, need: 5, bytesLeft: 270))
    }

    @Test("Danh sách rỗng, bị cắt hay có mục hỏng không làm rỗng bản sao")
    func neverEmptiesReplica() throws {
        let replica = LibraryReplicaSnapshot(files: [file("songs/1.json"), file("songs/2.json")])
        let suspicious = [
            LibraryManifest(version: 1, items: []),
            LibraryManifest(version: 1, items: [item("songs/1.json")], truncated: true),
            try #require(
                NodeCoding.decode(
                    LibraryManifest.self,
                    from: NodeCoding.encodeLine(LibraryManifest(version: 1, items: [item("songs/1.json")]))?
                        .replacingOccurrences(of: "[{", with: "[7,{") ?? "")),
        ]
        for manifest in suspicious {
            let plan = LibrarySyncPlanner.plan(manifest: manifest, replica: replica)
            #expect(plan.trash.isEmpty && plan.heldTrash > 0, "\(manifest)")
        }
        // Chỉ đổi hoa thường: trên ổ của máy Mac là cùng một tệp, không được chuyển bản vừa tải vào thùng rác.
        let renamed = LibrarySyncPlanner.plan(
            manifest: LibraryManifest(version: 1, items: [item("songs/BÀI.json")]),
            replica: LibraryReplicaSnapshot(files: [file("songs/bài.json")]))
        #expect(renamed.trash.isEmpty && renamed.downloads.count == 1)
    }
}
