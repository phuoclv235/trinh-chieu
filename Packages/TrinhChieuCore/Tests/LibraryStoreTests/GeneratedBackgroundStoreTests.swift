import CoreModel
import Foundation
import Testing

@testable import LibraryStore

@Suite("LibraryStore: Nền chuyển động (N7)")
@MainActor
struct GeneratedBackgroundStoreTests {
    @Test("Thêm bộ dựng sẵn: 6 media loại video, đuôi tcbg, ngăn Nền, không tiếng; mở lại vẫn đọc được thông số")
    func seedsBuiltInsAndReloads() async throws {
        let dir = try TemporaryDirectory()
        let library = try dir.child("thu-vien")
        let clock = FakeClock()
        let store = try await LibraryStore.open(
            at: library, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let created = try await store.seedBuiltInGeneratedBackgrounds()
        #expect(created.count == 6)
        for builtIn in GeneratedBackground.builtIns {
            let info = try #require(store.media[builtIn.id])
            #expect(info.kind == .video)
            #expect(info.fileExtension == "tcbg")
            #expect(info.hasAudio == false)
            #expect(info.role == .background)
            #expect(info.effectiveEndAction == .loop)
            #expect(store.generatedBackgrounds[builtIn.id] == builtIn.background)
            #expect(store.mediaURL(builtIn.id) != nil)
        }
        // Gọi lại: không tạo thêm.
        #expect(try await store.seedBuiltInGeneratedBackgrounds().isEmpty)
        // close, không chỉ flush: chỉ mục còn ghi SQLite thì bản mở lại gặp "database is locked" (CI-35).
        await store.close()

        let reopened = try await LibraryStore.open(
            at: library, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        #expect(reopened.generatedBackgrounds.count == 6)
        let provider = LibraryContentProvider(store: reopened)
        let first = GeneratedBackground.builtIns[0]
        #expect(provider.generatedBackground(first.id) == first.background)
    }

    @Test("Bộ dựng sẵn không ghi đè nền người dùng đã sửa")
    func seedDoesNotOverwriteEdits() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        try await store.seedBuiltInGeneratedBackgrounds()
        let id = GeneratedBackground.builtIns[1].id
        var edited = try #require(store.generatedBackgrounds[id])
        edited.speed = 1.5
        edited.style = .dust
        try await store.updateGeneratedBackground(id: id, edited)
        try await store.seedBuiltInGeneratedBackgrounds()
        #expect(store.generatedBackgrounds[id]?.speed == 1.5)
        #expect(store.generatedBackgrounds[id]?.style == .dust)
    }

    @Test("Tạo mới, sửa: kẹp giá trị, mã hợp lệ, tệp trên đĩa khớp bộ nhớ đệm")
    func addsAndUpdates() async throws {
        let dir = try TemporaryDirectory()
        let library = try dir.child("thu-vien")
        let store = try await LibraryStore.open(
            at: library, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        var spec = GeneratedBackground(style: .silk)
        spec.speed = 9
        let info = try await store.addGeneratedBackground(spec, name: "Nền Chúa Nhật")
        #expect(LibraryLayout.isValidMediaID(info.id.rawValue))
        #expect(info.originalName == "Nền Chúa Nhật")
        #expect(store.generatedBackgrounds[info.id]?.speed == 2)
        let url = try #require(store.mediaURL(info.id))
        #expect(try GeneratedBackground.decode(Data(contentsOf: url)) == store.generatedBackgrounds[info.id])

        var changed = try #require(store.generatedBackgrounds[info.id])
        changed.dim = 0.6
        try await store.updateGeneratedBackground(id: info.id, changed)
        #expect(try GeneratedBackground.decode(Data(contentsOf: url)).dim == 0.6)

        try await store.renameGeneratedBackground(id: info.id, to: "  Nền Giáng Sinh ")
        #expect(store.media[info.id]?.originalName == "Nền Giáng Sinh")
        try await store.renameGeneratedBackground(id: info.id, to: "   ")
        #expect(store.media[info.id]?.originalName == "Nền Giáng Sinh")
    }

    @Test("Sửa media không phải Nền chuyển động: báo lỗi, không ghi gì")
    func updateRejectsOtherMedia() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        let source = try dir.child("nguon").appendingPathComponent("nen.mp4")
        try Data(repeating: 7, count: 100).write(to: source)
        let video = try await store.importMedia(from: source)
        await #expect(throws: LibraryStoreError.self) {
            try await store.updateGeneratedBackground(id: video.id, GeneratedBackground())
        }
        await #expect(throws: LibraryStoreError.self) {
            try await store.updateGeneratedBackground(id: MediaID("000000000000"), GeneratedBackground())
        }
        #expect(store.generatedBackgrounds.isEmpty)
    }

    @Test("Tệp .tcbg hỏng (0 byte, rác, cụt, quá lớn): thư viện vẫn mở, nền đó không có thông số, nền khác còn")
    func corruptFilesAreSkipped() async throws {
        let dir = try TemporaryDirectory()
        let library = try dir.child("thu-vien")
        let clock = FakeClock()
        let store = try await LibraryStore.open(
            at: library, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        try await store.seedBuiltInGeneratedBackgrounds()
        await store.flush()
        // Đóng trước khi mở lại: hai kho cùng chỉ mục SQLite thì lần mở sau có lúc "database is locked" (CI-35).
        await store.close()
        let bad: [Data] = [
            Data(), Data("rác không phải json".utf8), Data("{\"style\":\"glow\",\"pal".utf8),
            Data(repeating: 0x20, count: LibraryStore.generatedBackgroundMaxBytes + 1),
        ]
        for (index, data) in bad.enumerated() {
            let id = GeneratedBackground.builtIns[index].id
            try data.write(to: library.appendingPathComponent("media/\(id.rawValue).tcbg"))
        }
        let reopened = try await LibraryStore.open(
            at: library, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        #expect(reopened.media.count == 6)
        #expect(reopened.generatedBackgrounds.count == 2)
        #expect(reopened.generatedBackgrounds[GeneratedBackground.builtIns[5].id] != nil)
    }

    @Test("Nhập tệp .tcbg chép từ thư viện khác: nạp thông số ngay")
    func importsTcbgFile() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        let source = try dir.child("nguon").appendingPathComponent("Vầng sáng.tcbg")
        let spec = GeneratedBackground(style: .glow, speed: 0.8, seed: 42)
        try spec.encodedFile().write(to: source)
        let info = try await store.importMedia(from: source)
        #expect(info.kind == .video)
        #expect(info.isGeneratedBackground)
        #expect(store.generatedBackgrounds[info.id] == spec)
    }

    /// Thư viện khác có một Nền chuyển động; trả mã và thông số.
    private func makeElsewhere(_ dir: borrowing TemporaryDirectory, style: GeneratedBackground.Style) async throws
        -> (URL, MediaID, GeneratedBackground)
    {
        let library = try dir.child("thu-vien-khac")
        let other = try await LibraryStore.open(
            at: library, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let info = try await other.addGeneratedBackground(GeneratedBackground(style: style), name: "Nền đồng bộ")
        let spec = try #require(other.generatedBackgrounds[info.id])
        await other.close()
        return (library, info.id, spec)
    }

    @Test("Nền tới qua đồng bộ (tệp .tcbg trước, thông tin sau, hay ngược lại): thông số vào bộ nhớ ngay (T12)")
    func syncedBackgroundLoads() async throws {
        let dir = try TemporaryDirectory()
        let (source, id, spec) = try await makeElsewhere(dir, style: .silk)
        let watcher = ManualFileWatcher()
        let library = try dir.child("thu-vien")
        let store = try await LibraryStore.open(
            at: library, fileWatcher: watcher, configuration: testConfiguration(clock: FakeClock()))
        let media = library.appendingPathComponent("media")
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        let content = media.appendingPathComponent("\(id.rawValue).tcbg")
        let infoFile = media.appendingPathComponent("\(id.rawValue).json")
        // Tệp nội dung tới trước: chưa có thông tin thì chưa nạp.
        try FileManager.default.copyItem(
            at: source.appendingPathComponent("media/\(id.rawValue).tcbg"), to: content)
        watcher.send(changedFile: content)
        await store.waitForFileEvents(count: 1)
        #expect(store.generatedBackgrounds[id] == nil)
        // Thông tin tới sau: nạp thông số.
        try FileManager.default.copyItem(
            at: source.appendingPathComponent("media/\(id.rawValue).json"), to: infoFile)
        watcher.send(changedFile: infoFile)
        await store.waitForFileEvents(count: 2)
        #expect(store.media[id] != nil)
        #expect(store.generatedBackgrounds[id] == spec)
        #expect(LibraryContentProvider(store: store).generatedBackground(id) == spec)

        // Máy khác sửa thông số: tệp .tcbg đổi thì bộ nhớ đổi theo.
        var edited = spec
        edited.style = .dust
        edited.speed = 1.5
        try edited.normalized.encodedFile().write(to: content)
        watcher.send(changedFile: content)
        await store.waitForFileEvents(count: 3)
        #expect(store.generatedBackgrounds[id] == edited.normalized)

        // Tệp hỏng giữa chừng (đồng bộ dở): giữ thông số đang chiếu.
        try Data("{".utf8).write(to: content)
        watcher.send(changedFile: content)
        await store.waitForFileEvents(count: 4)
        #expect(store.generatedBackgrounds[id] == edited.normalized)

        // Thông tin bị xoá từ ngoài: bỏ thông số.
        try FileManager.default.removeItem(at: infoFile)
        watcher.send(changedFile: infoFile)
        await store.waitForFileEvents(count: 5)
        #expect(store.media[id] == nil)
        #expect(store.generatedBackgrounds[id] == nil)
        await store.close()
    }

    @Test("Khôi phục Nền chuyển động sau Dọn media (kể cả sau khi mở lại app): thông số vào bộ nhớ (T12)")
    func restoredBackgroundLoads() async throws {
        let dir = try TemporaryDirectory()
        let library = try dir.child("thu-vien")
        let store = try await LibraryStore.open(
            at: library, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let info = try await store.addGeneratedBackground(GeneratedBackground(style: .silk), name: "Nền")
        let spec = try #require(store.generatedBackgrounds[info.id])
        let ticket = try await store.moveMediaToTrash([info.id], liveState: nil, graceDays: 0)
        #expect(ticket.ids == [info.id])
        await store.close()

        let reopened = try await LibraryStore.open(
            at: library, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        #expect(reopened.generatedBackgrounds[info.id] == nil)
        try await reopened.restoreMedia(ticket)
        #expect(reopened.media[info.id] != nil)
        #expect(reopened.generatedBackgrounds[info.id] == spec)
        await reopened.close()
    }
}
