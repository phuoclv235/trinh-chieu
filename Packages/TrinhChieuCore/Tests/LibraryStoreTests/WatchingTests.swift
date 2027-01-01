import CoreModel
import Foundation
import Testing

@testable import LibraryStore

@Suite("LibraryStore: theo dõi thay đổi ngoài Hệ thống")
@MainActor
struct WatchingTests {
    /// Thư viện có một bài đã ghi xuống đĩa, theo dõi bằng bộ giả.
    private func openLibrary(_ dir: borrowing TemporaryDirectory, clock: FakeClock) async throws
        -> (LibraryStore, ManualFileWatcher, Presentation)
    {
        let watcher = ManualFileWatcher()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: watcher, configuration: testConfiguration(clock: clock))
        store.save(makeSong(1))
        await store.flush()
        let song = try #require(store.presentations.values.first)
        return (store, watcher, song)
    }

    private func fileURL(_ dir: borrowing TemporaryDirectory, _ id: UUID) -> URL {
        dir.url.appendingPathComponent("presentations/\(id.uuidString).json")
    }

    @Test("Tệp đổi ngoài Hệ thống khi không có thay đổi chưa ghi: nạp lại, cập nhật chỉ mục, phát thay đổi")
    func reloadsExternalChange() async throws {
        let dir = try TemporaryDirectory()
        let (store, watcher, song) = try await openLibrary(dir, clock: FakeClock())
        let changes = store.changes
        var external = song
        external.title = "Hồng ân bao la"
        try writeDocument(external, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        watcher.send(changedFile: fileURL(dir, song.id))
        await store.waitForFileEvents(count: 1)

        #expect(store.presentations[song.id] == external)
        #expect(store.loadProblems.isEmpty)
        await store.waitForIndexing()
        #expect(await store.search("hong an", kinds: [.presentation]).map(\.id) == [song.id.uuidString])
        await store.close()
        var received: [LibraryChange] = []
        for await change in changes {
            received.append(change)
        }
        #expect(received == [LibraryChange(reason: .reloaded, documentIDs: [song.id])])
    }

    @Test("Dò lỗi T13: ba sự kiện tệp cho cùng một thay đổi ngoài chỉ cất một tệp .conflict-, một cảnh báo")
    func repeatedEventsKeepOneConflict() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let (store, watcher, song) = try await openLibrary(dir, clock: clock)
        var mine = song
        mine.title = "Bản của tôi"
        store.save(mine)
        var theirs = song
        theirs.title = "Bản từ máy khác"
        try writeDocument(theirs, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        for _ in 0..<3 {
            watcher.send(changedFile: fileURL(dir, song.id))
        }
        await store.waitForFileEvents(count: 3)
        #expect(store.loadProblems.count == 1)
        let files = try FileManager.default.contentsOfDirectory(
            atPath: dir.url.appendingPathComponent("presentations").path)
        #expect(files.filter { $0.contains(".conflict-") }.count == 1)
        await store.close()
    }

    @Test("Nghiệm thu 6: tệp đổi ngoài Hệ thống khi còn thay đổi chưa ghi: giữ bản bộ nhớ, ghi tệp .conflict-")
    func keepsUnsavedChangesOnConflict() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let (store, watcher, song) = try await openLibrary(dir, clock: clock)
        var mine = song
        mine.title = "Bản của tôi"
        store.save(mine)
        let local = try #require(store.presentations[song.id])

        var theirs = song
        theirs.title = "Bản từ máy khác"
        let path = "presentations/\(song.id.uuidString).json"
        try writeDocument(theirs, to: dir.url, path: path)
        let theirsData = try Data(contentsOf: dir.url.appendingPathComponent(path))
        watcher.send(changedFile: fileURL(dir, song.id))
        await store.waitForFileEvents(count: 1)

        #expect(store.presentations[song.id] == local)
        let problem = try #require(store.loadProblems.first)
        #expect(store.loadProblems.count == 1)
        #expect(problem.kind == .syncConflict)
        let conflictName = "\(song.id.uuidString).conflict-\(FileTimestamp.string(from: clock.now)).json"
        #expect(problem.relativePath == "presentations/\(conflictName)")
        let conflictURL = dir.url.appendingPathComponent(problem.relativePath)
        #expect(try Data(contentsOf: conflictURL) == theirsData)

        // Bản trong bộ nhớ thắng khi ghi.
        await store.flush()
        let onDisk = try DocumentCoding.decode(Presentation.self, from: Data(contentsOf: fileURL(dir, song.id)))
        #expect(onDisk == local)
        await store.close()

        // Mở lại: tệp xung đột vẫn được báo, không bị nạp như tài liệu.
        let reopened = try await LibraryStore.open(
            at: dir.url, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        #expect(reopened.presentations.count == 1)
        #expect(reopened.loadProblems.map(\.kind) == [.syncConflict])
        await reopened.close()
    }

    @Test("Sự kiện do chính Hệ thống ghi không làm nạp lại hay báo xung đột, kể cả khi đến trễ")
    func ignoresOwnWrites() async throws {
        let dir = try TemporaryDirectory()
        let (store, watcher, song) = try await openLibrary(dir, clock: FakeClock())
        var edited = song
        edited.title = "Lần sửa hai"
        store.save(edited)
        await store.flush()
        edited.title = "Lần sửa ba"
        store.save(edited)
        // Sự kiện của lần ghi trước đến khi đã có thay đổi mới chưa ghi.
        watcher.send(changedFile: fileURL(dir, song.id))
        await store.waitForFileEvents(count: 1)
        #expect(store.loadProblems.isEmpty)
        #expect(store.presentations[song.id]?.title == "Lần sửa ba")
        await store.close()
    }

    @Test("Sự kiện tệp tới khi lần ghi đầu của phiên còn dở (đĩa còn bản đã đọc): không tạo tệp xung đột giả (T22)")
    func firstWriteOfSessionKeepsLoadedFingerprint() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let (first, _, song) = try await openLibrary(dir, clock: clock)
        await first.close()
        let watcher = ManualFileWatcher()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: watcher, configuration: testConfiguration(clock: clock))
        var edited = song
        edited.title = "Sửa lần đầu của phiên"
        store.save(edited)
        // Như `writeData`: ghi nhận dấu vân tay bản mới trước khi tệp trên đĩa kịp đổi.
        let path = "presentations/\(song.id.uuidString).json"
        store.remember(FileFingerprint(try DocumentCoding.encode(edited)), at: path)
        watcher.send(changedFile: fileURL(dir, song.id))
        await store.waitForFileEvents(count: 1)
        #expect(store.loadProblems.isEmpty)
        #expect(store.presentations[song.id]?.title == "Sửa lần đầu của phiên")
        await store.close()
    }

    @Test("Tệp bị xoá ngoài Hệ thống: bỏ khỏi bộ nhớ và chỉ mục; tệp mới xuất hiện: nạp vào")
    func handlesExternalRemovalAndAddition() async throws {
        let dir = try TemporaryDirectory()
        let (store, watcher, song) = try await openLibrary(dir, clock: FakeClock())
        try FileManager.default.removeItem(at: fileURL(dir, song.id))
        let added = makeSong(2, title: "Bài mới từ Dropbox")
        try writeDocument(added, to: dir.url, path: "presentations/\(added.id.uuidString).json")
        watcher.send(FileChangeEvent(urls: [dir.url.appendingPathComponent("presentations")]))
        await store.waitForFileEvents(count: 1)
        #expect(store.presentations[song.id] == nil)
        #expect(store.presentations[added.id] == added)

        // Tệp tạm, .bak, thùng rác, tệp ngoài thư viện: bỏ qua.
        let ignored = [
            dir.url.appendingPathComponent("presentations/\(added.id.uuidString).json.tmp"),
            dir.url.appendingPathComponent(".trash/x.json"),
            dir.url.deletingLastPathComponent().appendingPathComponent("khac.json"),
        ]
        for url in ignored {
            #expect(store.classify(url) == nil)
        }
        watcher.send(FileChangeEvent(urls: [], rescanAll: true))
        await store.waitForFileEvents(count: 2)
        #expect(store.presentations.count == 1)
        await store.close()
    }

    @Test("Tệp hỏng do đồng bộ dở: báo trong loadProblems, giữ bản trong bộ nhớ; sửa xong thì hết báo")
    func corruptExternalFile() async throws {
        let dir = try TemporaryDirectory()
        let (store, watcher, song) = try await openLibrary(dir, clock: FakeClock())
        try Data("{ \"id\": ".utf8).write(to: fileURL(dir, song.id))
        watcher.send(changedFile: fileURL(dir, song.id))
        await store.waitForFileEvents(count: 1)
        #expect(store.presentations[song.id] == song)
        #expect(store.loadProblems.map(\.kind) == [.unreadable])

        var fixed = song
        fixed.title = "Đã sửa"
        try writeDocument(fixed, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        watcher.send(changedFile: fileURL(dir, song.id))
        await store.waitForFileEvents(count: 2)
        #expect(store.presentations[song.id] == fixed)
        #expect(store.loadProblems.isEmpty)
        await store.close()
    }

    @Test("Tệp Cảnh hỏng chưa nạp được bị dời đi: hết báo ngay, qua sự kiện tệp hay quét lại thư mục")
    func movedCorruptFileClearsProblem() async throws {
        let dir = try TemporaryDirectory()
        let (store, watcher, _) = try await openLibrary(dir, clock: FakeClock())
        let looks = dir.url.appendingPathComponent("looks")
        try FileManager.default.createDirectory(at: looks, withIntermediateDirectories: true)
        for (index, rescan) in [false, true].enumerated() {
            let url = looks.appendingPathComponent("\(UUID().uuidString).json")
            try Data("{ \"id\": ".utf8).write(to: url)
            watcher.send(changedFile: url)
            await store.waitForFileEvents(count: index * 2 + 1)
            #expect(store.loadProblems.map(\.kind) == [.unreadable])
            try FileManager.default.removeItem(at: url)
            watcher.send(rescan ? FileChangeEvent(urls: [looks]) : FileChangeEvent(urls: [url]))
            await store.waitForFileEvents(count: index * 2 + 2)
            #expect(store.loadProblems.isEmpty)
        }
        await store.close()
    }

    /// Dò lỗi 25/12, T3: ổ thư viện tạm không đọc được (ổ ngoài, NAS rớt) mà có sự kiện quét lại thì cả thư viện bị
    /// gỡ khỏi bộ nhớ. Nay giữ nguyên; ổ có lại thì đọc tiếp.
    @Test("Ổ thư viện tạm mất rồi có lại: thư viện trong bộ nhớ không bị xoá trắng")
    func keepsLibraryWhenVolumeDisappears() async throws {
        let dir = try TemporaryDirectory()
        let (store, watcher, song) = try await openLibrary(dir, clock: FakeClock())
        let parked = dir.url.deletingLastPathComponent().appendingPathComponent("o-roi-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: dir.url, to: parked)
        watcher.send(FileChangeEvent(urls: [], rescanAll: true))
        await store.waitForFileEvents(count: 1)
        watcher.send(changedFile: fileURL(dir, song.id))
        await store.waitForFileEvents(count: 2)
        #expect(store.presentations[song.id] == song)

        try FileManager.default.moveItem(at: parked, to: dir.url)
        watcher.send(FileChangeEvent(urls: [], rescanAll: true))
        await store.waitForFileEvents(count: 3)
        #expect(store.presentations[song.id] == song)
        await store.close()
    }

    /// Dò lỗi 25/12, T4: tệp bị xoá từ ngoài rồi đưa lại đúng nội dung cũ không được nạp lại cho tới khi mở lại app.
    @Test("Tệp bị xoá rồi đưa lại đúng nội dung cũ (Put Back): nạp lại ngay")
    func reloadsFileRestoredWithSameContent() async throws {
        let dir = try TemporaryDirectory()
        let (store, watcher, song) = try await openLibrary(dir, clock: FakeClock())
        let url = fileURL(dir, song.id)
        let original = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 1)
        #expect(store.presentations[song.id] == nil)

        try original.write(to: url)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 2)
        #expect(store.presentations[song.id] == song)
        await store.close()
    }
}

/// Dò lỗi 25/12, T11 và ổ thư viện gắn lại.
@Suite("LibraryStore: nhớ tệp media có, theo dõi lại khi gắn ổ")
@MainActor
struct MediaPresenceWatchingTests {
    @Test("Tệp media bị xoá ngoài Hệ thống: sự kiện của tệp làm quên lần kiểm, mediaURL trả nil")
    func forgetsDeletedMediaFile() async throws {
        let dir = try TemporaryDirectory()
        let watcher = ManualFileWatcher()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: watcher, configuration: testConfiguration(clock: FakeClock()))
        let source = dir.url.appendingPathComponent("../nguon-\(UUID().uuidString).png").standardizedFileURL
        try Data((0..<2_000).map { UInt8($0 % 13) }).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let info = try await store.importMedia(from: source)
        let stored = try #require(store.mediaURL(info.id))
        // Lần gọi sau dùng lần kiểm đã nhớ.
        #expect(store.mediaPresence[info.id] == true)
        try FileManager.default.removeItem(at: stored)
        let changes = store.changes
        watcher.send(changedFile: stored)
        await store.waitForFileEvents(count: 1)
        #expect(store.mediaPresence[info.id] == nil)
        #expect(store.mediaURL(info.id) == nil)
        await store.close()
        var received: [LibraryChange] = []
        for await change in changes {
            received.append(change)
        }
        #expect(received.contains(LibraryChange(reason: .reloaded, mediaIDs: [info.id])))
    }

    @Test("Theo dõi lại sau khi gắn ổ: luồng mới nhận sự kiện, quét lại cả thư viện")
    func restartWatchingRescans() async throws {
        let dir = try TemporaryDirectory()
        let watcher = ManualFileWatcher()
        let store = try await LibraryStore.open(
            at: dir.url, fileWatcher: watcher, configuration: testConfiguration(clock: FakeClock()))
        store.save(makeSong(1))
        await store.flush()
        let song = try #require(store.presentations.values.first)
        store.mediaPresence[MediaID("aaaaaaaaaaaa")] = true
        var external = song
        external.title = "Ngợi khen Chúa"
        try writeDocument(external, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        await store.restartWatching()
        #expect(store.presentations[song.id]?.title == "Ngợi khen Chúa")
        #expect(store.mediaPresence.isEmpty)
        // Luồng theo dõi mới vẫn nhận sự kiện.
        var again = external
        again.title = "Hồng ân"
        try writeDocument(again, to: dir.url, path: "presentations/\(song.id.uuidString).json")
        let before = store.processedFileEvents
        watcher.send(changedFile: dir.url.appendingPathComponent("presentations/\(song.id.uuidString).json"))
        await store.waitForFileEvents(count: before + 1)
        #expect(store.presentations[song.id]?.title == "Hồng ân")
        await store.close()
    }
}
