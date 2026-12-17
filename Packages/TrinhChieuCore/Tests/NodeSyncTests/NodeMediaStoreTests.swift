import CoreModel
import Foundation
import Testing

@testable import NodeSync

private typealias F = NodeFixtures

@Suite("TM.3: bộ đệm media của máy con", .serialized)
struct NodeMediaStoreTests {
    private func download(_ id: String, _ data: Data, etag: String = "e1", ext: String = "mp4") -> MediaDownload {
        MediaDownload(id: MediaID(id), fileExtension: ext, etag: etag, expectedBytes: data.count)
    }

    private func write(_ text: String, to url: URL) {
        try? Data(text.utf8).write(to: url)
    }

    @Test("Tải trọn: begin, append từng khối, finish; url(for:) chỉ có khi đủ")
    func fullDownload() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let store = NodeMediaStore(root: dir.cache, now: F.t0)
        let data = F.payload(1_000)
        #expect(await store.beginDownload(download("abc123", data)) == 0)
        #expect(await store.url(for: "abc123") == nil)
        for start in stride(from: 0, to: data.count, by: 300) {
            let chunk = data.subdata(in: start..<min(start + 300, data.count))
            let result = await store.append(chunk, to: "abc123")
            #expect(result == .written(bytesOnDisk: min(start + 300, data.count)))
            #expect(await store.url(for: "abc123") == nil)
            #expect(await store.has("abc123") == false)
        }
        #expect(await store.finish("abc123", now: F.t0 + 5) == .finished)
        let url = try #require(await store.url(for: "abc123"))
        #expect(url.lastPathComponent == "abc123.mp4")
        #expect(try Data(contentsOf: url) == data)
        let snapshot = await store.snapshot()
        #expect(snapshot.complete == [F.cached("abc123", bytes: 1_000, etag: "e1", used: 5)])
        #expect(snapshot.partial.isEmpty)
        #expect(dir.allFiles() == ["cache/abc123.mp4", "cache/index.json"])
    }

    @Test("Đứt giữa chừng rồi nối tiếp ở store mới trên cùng thư mục; lệch chỉ mục thì theo đĩa")
    func resumeAcrossRestart() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let data = F.payload(900)
        do {
            let store = NodeMediaStore(root: dir.cache, now: F.t0)
            #expect(await store.beginDownload(download("vid", data)) == 0)
            _ = await store.append(data.prefix(400), to: "vid")
            // Sập ở đây: không finish.
        }
        let reopened = NodeMediaStore(root: dir.cache, now: F.t0)
        let snapshot = await reopened.snapshot()
        #expect(snapshot.partial == [MediaPartialEntry(id: "vid", etag: "e1", bytesOnDisk: 400)])
        #expect(await reopened.url(for: "vid") == nil)
        // Planner bảo nối từ 400; đĩa cũng 400.
        let plan = MediaSyncPlanner.plan(
            manifest: MediaManifest(version: 1, items: [F.item("vid", bytes: 900, etag: "e1")]), cache: snapshot)
        #expect(plan.downloads.first?.resumeOffset == 400)
        // Bên gọi đưa vị trí sai: vẫn theo đĩa.
        var wrong = download("vid", data)
        wrong.resumeOffset = 123
        #expect(await reopened.beginDownload(wrong) == 400)
        _ = await reopened.append(data.suffix(from: 400), to: "vid")
        #expect(await reopened.finish("vid", now: F.t0) == .finished)
        let url = try #require(await reopened.url(for: "vid"))
        #expect(try Data(contentsOf: url) == data)
    }

    @Test("Ghi vượt số byte: huỷ tệp dở; finish thiếu byte giữ tệp dở")
    func overflowAndIncomplete() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let store = NodeMediaStore(root: dir.cache, now: F.t0)
        let data = F.payload(100)
        #expect(await store.beginDownload(download("a", data)) == 0)
        #expect(await store.append(data.prefix(60), to: "a") == .written(bytesOnDisk: 60))
        #expect(await store.finish("a", now: F.t0) == .incomplete(bytesOnDisk: 60))
        #expect(await store.url(for: "a") == nil)
        #expect(await store.snapshot().partial.first?.bytesOnDisk == 60)
        #expect(await store.append(data, to: "a") == .overflow)
        #expect(await store.snapshot().partial.isEmpty)
        #expect(await store.append(data, to: "a") == .notStarted)
        #expect(await store.finish("a", now: F.t0) == .notStarted)
        #expect(dir.allFiles() == ["cache/index.json"])
    }

    @Test("Tệp dở bị ghi thêm ngoài store (dài hơn) thì finish huỷ; .part khác etag thì begin xoá, trả 0")
    func foreignPartial() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let store = NodeMediaStore(root: dir.cache, now: F.t0)
        let data = F.payload(50)
        #expect(await store.beginDownload(download("a", data)) == 0)
        _ = await store.append(data.prefix(30), to: "a")
        #expect(await store.beginDownload(download("a", data, etag: "e2")) == 0)
        #expect(await store.snapshot().partial == [MediaPartialEntry(id: "a", etag: "e2", bytesOnDisk: 0)])
        try F.payload(80).write(to: dir.cache.appendingPathComponent("a.part"))
        #expect(await store.finish("a", now: F.t0) == .overflow)
        #expect(await store.beginDownload(download("a", data, etag: "e2")) == 0)
    }

    @Test("Thay bản cũ khi etag đổi, kể cả khi phần mở rộng đổi; bản cũ phát được tới lúc thay")
    func replace() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let store = NodeMediaStore(root: dir.cache, now: F.t0)
        let old = F.payload(40, seed: 1)
        _ = await store.beginDownload(download("clip", old, etag: "v1", ext: "mov"))
        _ = await store.append(old, to: "clip")
        #expect(await store.finish("clip", now: F.t0) == .finished)

        let new = F.payload(70, seed: 2)
        _ = await store.beginDownload(download("clip", new, etag: "v2", ext: "mp4"))
        _ = await store.append(new.prefix(10), to: "clip")
        let during = try #require(await store.url(for: "clip"))
        #expect(during.lastPathComponent == "clip.mov")
        #expect(try Data(contentsOf: during) == old)
        _ = await store.append(new.suffix(from: 10), to: "clip")
        #expect(await store.finish("clip", now: F.t0) == .finished)
        let after = try #require(await store.url(for: "clip"))
        #expect(after.lastPathComponent == "clip.mp4")
        #expect(try Data(contentsOf: after) == new)
        #expect(dir.allFiles() == ["cache/clip.mp4", "cache/index.json"])

        // Cùng phần mở rộng: rename đè lên.
        let third = F.payload(5, seed: 3)
        _ = await store.beginDownload(download("clip", third, etag: "v3"))
        _ = await store.append(third, to: "clip")
        #expect(await store.finish("clip", now: F.t0) == .finished)
        #expect(try Data(contentsOf: try #require(await store.url(for: "clip"))) == third)
        #expect(await store.snapshot().complete.map(\.etag) == ["v3"])
    }

    @Test("Chỉ mục hỏng, cụt, không phải JSON, phiên bản lạ, thiếu: dựng lại từ thư mục")
    func rebuildIndex() async throws {
        let bodies = [
            "không phải JSON", "{\"version\":1,\"entries\":[{\"id\":",
            "{\"version\":99,\"entries\":[],\"partials\":[],"
                + "\"retries\":[]}", "", "[]", nil,
        ]
        for body in bodies {
            let dir = TemporaryDirectory()
            defer { dir.remove() }
            do {
                let store = NodeMediaStore(root: dir.cache, now: F.t0)
                let data = F.payload(64)
                _ = await store.beginDownload(download("good", data))
                _ = await store.append(data, to: "good")
                _ = await store.finish("good", now: F.t0)
                _ = await store.beginDownload(download("half", F.payload(10)))
                _ = await store.append(F.payload(4), to: "half")
            }
            let indexURL = dir.cache.appendingPathComponent(NodeMediaStore.indexFileName)
            if let body {
                write(body, to: indexURL)
            } else {
                try? FileManager.default.removeItem(at: indexURL)
            }
            write("tệp lạ", to: dir.cache.appendingPathComponent("ghi chú.txt"))
            let reopened = NodeMediaStore(root: dir.cache, now: F.t0 + 9)
            #expect(await reopened.rebuiltIndex, "\(body ?? "nil")")
            let snapshot = await reopened.snapshot()
            #expect(snapshot.complete == [F.cached("good", bytes: 64, etag: "", used: 9)])
            #expect(snapshot.partial == [MediaPartialEntry(id: "half", etag: "", bytesOnDisk: 4)])
            #expect(await reopened.url(for: "good") != nil)
            // Etag rỗng + cùng số byte: planner chấp nhận, reconcile điền etag; tệp dở không rõ phiên bản bị bỏ.
            let manifest = MediaManifest(
                version: 1, items: [F.item("good", bytes: 64, etag: "e1"), F.item("half", bytes: 10, etag: "e1")])
            let plan = MediaSyncPlanner.plan(manifest: manifest, cache: snapshot)
            #expect(plan.downloads.map(\.id.rawValue) == ["half"])
            #expect(plan.discardPartials == [MediaID("half")])
            #expect(await reopened.reconcile(with: manifest) == 1)
            #expect(await reopened.snapshot().complete.first?.etag == "e1")
            // Tệp lạ không bị xoá.
            #expect(dir.allFiles().contains("cache/ghi chú.txt"))
        }
    }

    @Test("Mục chỉ mục trỏ tệp đã mất bị bỏ; tệp đủ bị cụt thì quên etag")
    func missingFiles() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        do {
            let store = NodeMediaStore(root: dir.cache, now: F.t0)
            for id in ["a", "b", "c"] {
                let data = F.payload(20)
                _ = await store.beginDownload(download(id, data))
                _ = await store.append(data, to: MediaID(id))
                _ = await store.finish(MediaID(id), now: F.t0)
            }
        }
        try FileManager.default.removeItem(at: dir.cache.appendingPathComponent("a.mp4"))
        try F.payload(7).write(to: dir.cache.appendingPathComponent("b.mp4"))
        let reopened = NodeMediaStore(root: dir.cache, now: F.t0)
        #expect(await reopened.rebuiltIndex == false)
        #expect(await reopened.droppedIndexEntries == 1)
        let complete = await reopened.snapshot().complete
        #expect(complete.map(\.id.rawValue) == ["b", "c"])
        #expect(complete[0].byteCount == 7)
        #expect(complete[0].etag == "")
        #expect(complete[1].etag == "e1")
        let plan = MediaSyncPlanner.plan(
            manifest: MediaManifest(
                version: 1,
                items: [
                    F.item("a", bytes: 20, etag: "e1"), F.item("b", bytes: 20, etag: "e1"),
                    F.item("c", bytes: 20, etag: "e1"),
                ]),
            cache: await reopened.snapshot())
        #expect(plan.downloads.map(\.id.rawValue) == ["a", "b"])
    }

    @Test("Mã hay phần mở rộng độc hại bị từ chối, không có tệp nào ngoài thư mục gốc")
    func maliciousNames() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let store = NodeMediaStore(root: dir.cache, now: F.t0)
        let data = F.payload(3)
        let badIDs = ["../x", "a/b", "", String(repeating: "a", count: 500), "..", ".", "a\0b", "/etc/passwd", "ả"]
        for id in badIDs {
            #expect(await store.beginDownload(download(id, data)) == nil, "\(id)")
            #expect(await store.append(data, to: MediaID(id)) == .notStarted)
            #expect(await store.finish(MediaID(id), now: F.t0) == .notStarted)
            #expect(await store.url(for: MediaID(id)) == nil)
            await store.remove([MediaID(id)])
            await store.discardPartials([MediaID(id)])
            #expect(await store.quarantine(MediaID(id)) == false)
        }
        for ext in ["../mp4", "a/b", "", "part", "tmp", "m p4", "abcdefghijk"] {
            #expect(await store.beginDownload(download("ok", data, ext: ext)) == nil, "\(ext)")
        }
        #expect(await store.beginDownload(download("index", data, ext: "json")) == nil)
        #expect(
            await store.beginDownload(MediaDownload(id: "ok", fileExtension: "mp4", etag: "e", expectedBytes: -1))
                == nil)
        await store.flush()
        let files = dir.allFiles()
        #expect(files.allSatisfy { $0.hasPrefix("cache/") }, "\(files)")
        #expect(files.filter { $0 != "cache/index.json" }.isEmpty, "\(files)")
    }

    @Test("quarantine: lần đầu xoá và cho tải lại; lần hai cùng etag thì chặn; etag mới thì hết chặn")
    func quarantineTwice() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let store = NodeMediaStore(root: dir.cache, now: F.t0)
        let data = F.payload(10)
        func fetch(_ etag: String) async {
            _ = await store.beginDownload(download("bad", data, etag: etag))
            _ = await store.append(data, to: "bad")
            _ = await store.finish("bad", now: F.t0)
        }
        await fetch("e1")
        #expect(await store.quarantine("bad") == true)
        #expect(await store.has("bad") == false)
        await fetch("e1")
        #expect(await store.quarantine("bad") == false)
        #expect(await store.quarantine("bad") == false)
        let manifest = MediaManifest(version: 1, items: [F.item("bad", bytes: 10, etag: "e1")])
        #expect(await store.blocked(in: manifest) == [MediaID("bad")])
        // Chặn còn nguyên sau khi mở lại.
        let reopened = NodeMediaStore(root: dir.cache, now: F.t0)
        #expect(await reopened.blocked(in: manifest) == [MediaID("bad")])
        let plan = MediaSyncPlanner.plan(
            manifest: manifest, cache: await reopened.snapshot(), blocked: await reopened.blocked(in: manifest))
        #expect(plan.downloads.isEmpty)
        #expect(plan.missingCount == 1)
        let updated = MediaManifest(version: 2, items: [F.item("bad", bytes: 10, etag: "e2")])
        #expect(await reopened.blocked(in: updated).isEmpty)
    }

    @Test("markUsed, remove, discardPartials; markUsed chỉ ghi chỉ mục khi flush")
    func housekeeping() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let store = NodeMediaStore(root: dir.cache, now: F.t0)
        for id in ["a", "b"] {
            let data = F.payload(5)
            _ = await store.beginDownload(download(id, data))
            _ = await store.append(data, to: MediaID(id))
            _ = await store.finish(MediaID(id), now: F.t0)
        }
        _ = await store.beginDownload(download("c", F.payload(5)))
        await store.markUsed(["a", "khác"], now: F.t0 + 100)
        #expect(await store.snapshot().complete.first?.lastUsed == F.t0 + 100)
        await store.flush()
        #expect(await NodeMediaStore(root: dir.cache, now: F.t0).snapshot().complete.first?.lastUsed == F.t0 + 100)
        await store.remove(["b"])
        await store.discardPartials(["c"])
        #expect(await store.availableIDs == [MediaID("a")])
        #expect(dir.allFiles() == ["cache/a.mp4", "cache/index.json"])
    }

    @Test("Tệp rỗng (0 byte) tải xong ngay")
    func emptyFile() async throws {
        let dir = TemporaryDirectory()
        defer { dir.remove() }
        let store = NodeMediaStore(root: dir.cache, now: F.t0)
        #expect(await store.beginDownload(download("zero", Data())) == 0)
        #expect(await store.finish("zero", now: F.t0) == .finished)
        #expect(await store.url(for: "zero") != nil)
    }
}
