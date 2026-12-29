import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// Ngăn Thùng rác ở khung Media (Phuoc chọn A 2026-12-29): liệt kê, khôi phục từng media, xoá hẳn.
@Suite("LibraryStore: thùng rác media")
@MainActor
struct MediaTrashTests {
    func importMedia(
        _ store: LibraryStore, clock: FakeClock, dir: borrowing TemporaryDirectory, name: String, seed: Int
    ) async throws -> MediaAssetInfo {
        let url = try dir.child("tep").appendingPathComponent(name)
        try Data((0..<64).map { UInt8(($0 &* seed &+ seed) % 256) }).write(to: url)
        return try await store.importMedia(from: url)
    }

    func open(_ dir: borrowing TemporaryDirectory, clock: FakeClock) async throws -> LibraryStore {
        try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock)
        )
    }

    // MARK: Ngăn Thùng rác ở khung Media (Phuoc chọn A 2026-12-29)

    @Test("Thùng rác liệt kê từng media kèm tên, loại, ngày tự xoá hẳn")
    func listsTrashedItems() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await open(dir, clock: clock)
        let first = try await importMedia(store, clock: clock, dir: dir, name: "nen-song.png", seed: 3)
        let second = try await importMedia(store, clock: clock, dir: dir, name: "khung-ten.png", seed: 5)
        let ticket = try await store.deleteMedia([first.id, second.id], liveState: nil)

        let items = await store.trashedMediaItems()
        #expect(Set(items.map(\.id)) == [first.id, second.id])
        let item = try #require(items.first { $0.id == first.id })
        #expect(item.info.originalName == "nen-song.png")
        #expect(item.folder == ticket.folder)
        #expect(item.daysLeft(now: ticket.deletedAt) == 30)
        #expect(item.daysLeft(now: ticket.deletedAt.addingTimeInterval(29.5 * 86_400)) == 1)
        let file = try #require(item.fileURL)
        #expect(FileManager.default.fileExists(atPath: file.path))
        await store.close()
    }

    @Test("Khôi phục một media trong lần xoá hai media: media kia vẫn ở thùng rác")
    func restoresOneOfTwo() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await open(dir, clock: clock)
        let first = try await importMedia(store, clock: clock, dir: dir, name: "a.png", seed: 3)
        let second = try await importMedia(store, clock: clock, dir: dir, name: "b.png", seed: 5)
        let ticket = try await store.deleteMedia([first.id, second.id], liveState: nil)

        let restored = try await store.restoreMedia([first.id], from: ticket.folder)
        #expect(restored == [first.id])
        #expect(store.media[first.id] == first)
        #expect(store.media[second.id] == nil)
        #expect(store.mediaURL(first.id) != nil)
        #expect(await store.trashedMediaItems().map(\.id) == [second.id])
        #expect(await store.trashedMedia().first?.ids == [second.id])

        try await store.restoreMedia([second.id], from: ticket.folder)
        #expect(store.media[second.id] == second)
        #expect(await store.trashedMedia().isEmpty)
        await store.close()
    }

    @Test("Hoàn tác cả lần xoá sau khi đã khôi phục lẻ một media vẫn trả đủ")
    func undoAfterPartialRestore() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await open(dir, clock: clock)
        let first = try await importMedia(store, clock: clock, dir: dir, name: "a.png", seed: 3)
        let second = try await importMedia(store, clock: clock, dir: dir, name: "b.png", seed: 5)
        let ticket = try await store.deleteMedia([first.id, second.id], liveState: nil)
        try await store.restoreMedia([first.id], from: ticket.folder)
        try await store.restoreMedia(ticket)
        #expect(store.media[first.id] == first)
        #expect(store.media[second.id] == second)
        #expect(await store.trashedMedia().isEmpty)
        await store.close()
    }

    @Test("Xoá hẳn một media: không khôi phục được, ảnh đại diện bỏ đi, media kia còn")
    func purgesOne() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await open(dir, clock: clock)
        let first = try await importMedia(store, clock: clock, dir: dir, name: "a.png", seed: 3)
        let second = try await importMedia(store, clock: clock, dir: dir, name: "b.png", seed: 5)
        let root = try dir.child("thu-vien")
        let thumb = LibraryStore.thumbnailURL(first.id, root: root)
        try FileManager.default.createDirectory(
            at: thumb.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("anh".utf8).write(to: thumb)
        let ticket = try await store.deleteMedia([first.id, second.id], liveState: nil)

        try store.purgeTrashedMedia([first.id], from: ticket.folder)
        #expect(!FileManager.default.fileExists(atPath: thumb.path))
        #expect(await store.trashedMediaItems().map(\.id) == [second.id])
        let restored = try await store.restoreMedia([first.id, second.id], from: ticket.folder)
        #expect(restored == [second.id])
        #expect(store.media[first.id] == nil)
        await store.close()
    }

    @Test("Xoá hẳn tất cả làm trống thùng rác; lần xoá không còn thì báo lỗi rõ")
    func purgesAll() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await open(dir, clock: clock)
        let first = try await importMedia(store, clock: clock, dir: dir, name: "a.png", seed: 3)
        let second = try await importMedia(store, clock: clock, dir: dir, name: "b.png", seed: 5)
        let ticket = try await store.deleteMedia([first.id], liveState: nil)
        clock.advance(by: 60)
        _ = try await store.deleteMedia([second.id], liveState: nil)

        await store.purgeAllTrashedMedia()
        #expect(await store.trashedMediaItems().isEmpty)
        await #expect(throws: MediaCleanupError.ticketMissing(ticket.folder)) {
            try await store.restoreMedia([first.id], from: ticket.folder)
        }
        await #expect(throws: MediaCleanupError.self) {
            try await store.restoreMedia([first.id], from: "../media")
        }
        await store.close()
    }

    @Test("Tệp thông tin hỏng trong thùng rác: bỏ qua mã đó, không làm hỏng danh sách")
    func skipsBrokenInfo() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await open(dir, clock: clock)
        let first = try await importMedia(store, clock: clock, dir: dir, name: "a.png", seed: 3)
        let second = try await importMedia(store, clock: clock, dir: dir, name: "b.png", seed: 5)
        let ticket = try await store.deleteMedia([first.id, second.id], liveState: nil)
        let json = try dir.child("thu-vien").appendingPathComponent(
            ".trash/media/\(ticket.folder)/media/\(first.id.rawValue).json")
        try Data("{hong".utf8).write(to: json)
        #expect(await store.trashedMediaItems().map(\.id) == [second.id])
        await store.close()
    }
}
