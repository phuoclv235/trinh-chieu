import CoreModel
import Foundation
import Testing

@testable import LibraryStore

@Suite("Nhịp trang trong thư viện (TA.6)")
@MainActor
struct PageTimingStoreTests {
    private func timing(for song: Presentation, media: MediaID, at: [Double]) -> PageTimingTrack {
        let slides = song.groups.flatMap(\.slides)
        return PageTimingTrack(
            presentationID: song.id, mediaID: media, mediaDuration: 60,
            cues: at.enumerated().map { index, at in
                PageTimingTrack.Cue(at: at, slideID: slides[index % slides.count].id)
            },
            recordedAt: Date(timeIntervalSince1970: 1_790_000_000), name: "Bản thu")
    }

    @Test("Lưu, nạp lại, xoá bài thì nhịp vào thùng rác cùng, hoàn tác lấy lại cả hai; bản nhạc tính là đang dùng")
    func saveReloadTrashRestore() async throws {
        let dir = try TemporaryDirectory()
        let root = try dir.child("thu-vien")
        let clock = FakeClock()
        let store = try await LibraryStore.open(
            at: root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let audioURL = try dir.child("tep").appendingPathComponent("nhac.m4a")
        try Data((0..<2_048).map { UInt8($0 % 251) }).write(to: audioURL)
        let audio = try await store.importMedia(from: audioURL)
        let song = makeSong(1, title: "Bài có nhạc")
        store.save(song)
        let track = timing(for: song, media: audio.id, at: [0, 10])
        store.save(track)
        #expect(store.pageTimings(for: song.id) == [track])
        #expect(store.pageTimingHasMedia(track))
        await store.flush()
        // Đóng bản đầu trước khi mở lại: hai bản cùng ghi một tệp chỉ mục SQLite thì máy bận dễ gặp "database is
        // locked" (SQLite error 5).
        await store.close()

        let reopened = try await LibraryStore.open(
            at: root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        #expect(reopened.pageTimings[track.id] == track)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("timings").path))

        let usage = try await reopened.scanMediaUsage(graceDays: 0)
        #expect(usage.used[audio.id]?.contains { $0.owner == .pageTiming } == true)

        let ticket = try reopened.moveToTrash([song.id])
        #expect(Set(ticket.entries.map(\.id)) == [song.id, track.id])
        #expect(reopened.pageTimings.isEmpty)
        try reopened.restore(ticket)
        #expect(reopened.pageTimings[track.id] == track)
        #expect(reopened.presentations[song.id] != nil)
    }

    @Test("Tệp nhịp hỏng: báo vấn đề khi mở, các tài liệu khác vẫn nạp")
    func corruptFileReported() async throws {
        let dir = try TemporaryDirectory()
        let root = try dir.child("thu-vien")
        let id = UUID()
        let path = root.appendingPathComponent("timings/\(id.uuidString).json")
        try FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{\"schemaVersion\": 1, \"id\":".utf8).write(to: path)
        let song = makeSong(2)
        try writeDocument(song, to: root, path: "presentations/\(song.id.uuidString).json")
        let store = try await LibraryStore.open(
            at: root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        #expect(store.pageTimings.isEmpty)
        #expect(store.loadProblems.contains { $0.relativePath == "timings/\(id.uuidString).json" })
        #expect(store.presentations.count == 1)
    }

    @Test("Gói mang đi kèm nhịp và bản nhạc; nhập vào thư viện trống thì có nhịp")
    func bundleCarriesTimings() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let source = try await LibraryStore.open(
            at: try dir.child("nguon"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let audioURL = try dir.child("tep").appendingPathComponent("nhac.m4a")
        try Data((0..<2_048).map { UInt8($0 % 241) }).write(to: audioURL)
        let audio = try await source.importMedia(from: audioURL)
        let song = makeSong(1, title: "Bài có nhạc")
        source.save(song)
        let track = timing(for: song, media: audio.id, at: [0, 8])
        source.save(track)
        let other = makeSong(2)
        source.save(other)
        source.save(timing(for: other, media: audio.id, at: [1]))
        await source.flush()

        let bundle = dir.url.appendingPathComponent("bai.tcbundle")
        try await source.exportBundle(presentationIDs: [song.id], to: bundle)
        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        try await target.importBundle(at: bundle, resolutions: [:])
        #expect(Array(target.pageTimings.values) == [track])
        #expect(target.media[audio.id] != nil)
        // Nhập lại lần nữa: nhịp giống hệt thì không nhân đôi.
        try await target.importBundle(at: bundle, resolutions: [:])
        #expect(target.pageTimings.count == 1)
    }
}
