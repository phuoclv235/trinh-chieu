import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// Tìm lại tệp media bị thiếu theo nội dung (Phuoc 2026-12-30).
@Suite("LibraryStore: tìm lại tệp media thiếu")
@MainActor
struct MediaRelinkTests {
    func bytes(_ seed: Int, count: Int = 64) -> Data {
        Data((0..<count).map { UInt8(($0 &* seed &+ seed) % 256) })
    }

    func open(_ dir: borrowing TemporaryDirectory) async throws -> LibraryStore {
        try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
    }

    /// Nhập rồi xoá tệp nội dung trong thư viện: thẻ còn, tệp thiếu.
    func importThenLose(_ store: LibraryStore, dir: borrowing TemporaryDirectory, name: String, seed: Int)
        async throws -> MediaAssetInfo
    {
        let url = try dir.child("goc").appendingPathComponent(name)
        try bytes(seed).write(to: url)
        let info = try await store.importMedia(from: url)
        try FileManager.default.removeItem(at: store.root.appendingPathComponent("media/\(info.id.rawValue).png"))
        store.forgetMediaPresence()
        return info
    }

    @Test("Gắn lại bằng tệp cùng nội dung (đổi tên): giữ ngăn, tệp có lại")
    func relinkSameContent() async throws {
        let dir = try TemporaryDirectory()
        let store = try await open(dir)
        var info = try await importThenLose(store, dir: dir, name: "a.png", seed: 3)
        info.role = .overlay
        try await store.addMediaInfo(info)
        #expect(store.missingMedia([info.id]) == [info.id])

        let moved = try dir.child("o-khac").appendingPathComponent("doi-ten.png")
        try bytes(3).write(to: moved)
        try await store.relinkMedia(info.id, from: moved)
        #expect(store.mediaURL(info.id) != nil)
        #expect(store.media[info.id]?.role == .overlay)
        #expect(store.missingMedia([info.id]).isEmpty)
        await store.close()
    }

    @Test("Tệp khác nội dung: báo lỗi, không đổi gì, không để tệp tạm")
    func relinkMismatch() async throws {
        let dir = try TemporaryDirectory()
        let store = try await open(dir)
        let info = try await importThenLose(store, dir: dir, name: "a.png", seed: 3)
        let other = try dir.child("o-khac").appendingPathComponent("khac.png")
        try bytes(7).write(to: other)

        await #expect(throws: MediaRelinkError.contentMismatch(info.id)) {
            try await store.relinkMedia(info.id, from: other)
        }
        #expect(store.mediaURL(info.id) == nil)
        let leftovers = try FileManager.default.contentsOfDirectory(
            atPath: store.root.appendingPathComponent("media").path
        )
        .filter { $0.hasPrefix(".relink-") }
        #expect(leftovers.isEmpty)
        await store.close()
    }

    @Test("Khác loại tệp: báo lỗi loại tệp")
    func relinkWrongKind() async throws {
        let dir = try TemporaryDirectory()
        let store = try await open(dir)
        let info = try await importThenLose(store, dir: dir, name: "a.png", seed: 3)
        let audio = try dir.child("o-khac").appendingPathComponent("a.mp3")
        try bytes(3).write(to: audio)
        await #expect(throws: MediaRelinkError.unsupportedType("mp3")) {
            try await store.relinkMedia(info.id, from: audio)
        }
        await store.close()
    }

    @Test("Tìm trong thư mục (cả thư mục con): gắn lại tệp khớp, báo tệp không thấy")
    func findInFolder() async throws {
        let dir = try TemporaryDirectory()
        let store = try await open(dir)
        let found = try await importThenLose(store, dir: dir, name: "a.png", seed: 3)
        let lost = try await importThenLose(store, dir: dir, name: "b.png", seed: 5)
        let folder = try dir.child("o-ngoai")
        let nested = folder.appendingPathComponent("con/chau")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try bytes(3).write(to: nested.appendingPathComponent("anh-nen.png"))
        try bytes(9).write(to: folder.appendingPathComponent("cung-co.png"))
        try bytes(5, count: 32).write(to: folder.appendingPathComponent("khac-co.png"))
        try bytes(5).write(to: folder.appendingPathComponent(".an.png"))

        let report = await store.findMissingMedia([found.id, lost.id], in: folder)
        #expect(Set(report.relinked.keys) == [found.id])
        #expect(report.relinked[found.id]?.lastPathComponent == "anh-nen.png")
        #expect(report.notFound == [lost.id])
        #expect(report.scannedFiles == 3)
        #expect(!report.stopped)
        #expect(store.mediaURL(found.id) != nil)
        await store.close()
    }

    @Test("Giới hạn số tệp: dừng và báo dừng")
    func findStopsAtLimit() async throws {
        let dir = try TemporaryDirectory()
        let store = try await open(dir)
        let info = try await importThenLose(store, dir: dir, name: "a.png", seed: 3)
        let folder = try dir.child("o-ngoai")
        for index in 0..<5 { try bytes(11 + index).write(to: folder.appendingPathComponent("\(index).png")) }

        let report = await store.findMissingMedia([info.id], in: folder, fileLimit: 2)
        #expect(report.stopped)
        #expect(report.notFound == [info.id])
        await store.close()
    }

    @Test("Không có tệp thiếu: không duyệt thư mục")
    func findNothingMissing() async throws {
        let dir = try TemporaryDirectory()
        let store = try await open(dir)
        let url = try dir.child("goc").appendingPathComponent("a.png")
        try bytes(3).write(to: url)
        let info = try await store.importMedia(from: url)
        let report = await store.findMissingMedia([info.id], in: try dir.child("o-ngoai"))
        #expect(report == MediaRelinkReport())
        await store.close()
    }
}
