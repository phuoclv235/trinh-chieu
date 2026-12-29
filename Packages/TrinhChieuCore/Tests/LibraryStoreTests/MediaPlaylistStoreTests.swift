import CoreModel
import Foundation
import Testing
import ZIPFoundation

@testable import LibraryStore

/// Danh sách phát trong thư viện (`media-playlists/<uuid>.json`, T1.21 PR 1): đọc, ghi, chuyển Nhóm cũ, thùng rác,
/// theo dõi, gói, tệp hỏng, mục thiếu tệp.
@Suite("LibraryStore: danh sách phát")
@MainActor
struct MediaPlaylistStoreTests {
    nonisolated static let a: MediaID = "aaaaaaaaaaaa"
    nonisolated static let b: MediaID = "bbbbbbbbbbbb"
    nonisolated static let c: MediaID = "cccccccccccc"

    static func path(_ id: UUID) -> String {
        "media-playlists/\(id.uuidString).json"
    }

    static func makePlaylist(_ name: String = "Nền thờ phượng") -> MediaPlaylist {
        MediaPlaylist(name: name, defaultLayer: .background, items: [a, b])
    }

    static func open(_ root: URL, watcher: any FileWatching = NoFileWatching()) async throws -> LibraryStore {
        try await LibraryStore.open(
            at: root, fileWatcher: watcher, configuration: testConfiguration(clock: FakeClock()))
    }

    /// Ghi thẳng một media (thông tin và tệp nội dung) như thư viện cũ đã có.
    static func writeMedia(
        _ id: MediaID, name: String, kind: MediaKind = .video, tags: [String] = [], withFile: Bool = true,
        to root: URL
    ) throws {
        let info = MediaAssetInfo(
            id: id, kind: kind, originalName: name, fileExtension: "bin", byteCount: 4, tags: tags,
            importedAt: Date(timeIntervalSince1970: 1_790_000_000))
        try writeDocument(info, to: root, path: "media/\(id.rawValue).json")
        if withFile {
            try Data([1, 2, 3, 4]).write(to: root.appendingPathComponent("media/\(id.rawValue).bin"))
        }
    }

    @Test("Lưu, đóng, mở lại: giống hệt, ở media-playlists/<uuid>.json")
    func roundTrip() async throws {
        let dir = try TemporaryDirectory()
        let store = try await Self.open(dir.url)
        #expect(fileExists(dir.url.appendingPathComponent("media-playlists")))
        let playlist = Self.makePlaylist()
        store.save(playlist)
        #expect(store.mediaPlaylists[playlist.id] == playlist)
        #expect(store.documentKind(of: playlist.id) == .mediaPlaylist)
        await store.close()
        #expect(fileExists(dir.url.appendingPathComponent(Self.path(playlist.id))))

        let reopened = try await Self.open(dir.url)
        #expect(reopened.mediaPlaylists == [playlist.id: playlist])
        #expect(reopened.loadProblems.isEmpty)
        await reopened.close()
    }

    @Test("Tạo, đổi tên, nhân bản: tên trùng thêm số, sắp theo tên như Finder")
    func createRenameDuplicate() async throws {
        let dir = try TemporaryDirectory()
        let store = try await Self.open(dir.url)
        let first = store.createMediaPlaylist(name: "Nền", defaultLayer: .background, items: [Self.a])
        let second = store.createMediaPlaylist(name: " nền ")
        #expect(second.name == "nền 2")
        let empty = store.createMediaPlaylist(name: "   ")
        #expect(empty.name == "Danh sách mới")
        #expect(store.renameMediaPlaylist(second.id, to: "Nền 10"))
        #expect(!store.renameMediaPlaylist(second.id, to: "  "))
        #expect(!store.renameMediaPlaylist(UUID(), to: "Lạ"))
        #expect(store.renameMediaPlaylist(empty.id, to: "nền"))
        #expect(store.mediaPlaylists[empty.id]?.name == "nền 2")

        let copy = try #require(store.duplicateMediaPlaylist(first.id))
        #expect(copy.id != first.id)
        #expect(copy.name == "Nền (bản sao)")
        #expect(copy.items == first.items)
        #expect(copy.defaultLayer == .background)
        #expect(store.duplicateMediaPlaylist(UUID()) == nil)
        let numbered = store.sortedMediaPlaylists.map(\.name).filter { !$0.contains("(") }
        #expect(numbered == ["Nền", "nền 2", "Nền 10"])
        #expect(store.mediaPlaylists.count == 4)
        await store.close()
    }

    @Test("Thêm, bớt, kéo đổi thứ tự, đặt lớp và Khi phát hết; media trong thư viện không bị đụng")
    func editItems() async throws {
        let dir = try TemporaryDirectory()
        let root = try dir.child("thu-vien")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("media"), withIntermediateDirectories: true)
        for (id, name) in [(Self.a, "a.mp4"), (Self.b, "b.mp4"), (Self.c, "c.mp4")] {
            try Self.writeMedia(id, name: name, to: root)
        }
        let store = try await Self.open(root)
        let playlist = store.createMediaPlaylist(name: "Clip Mùa Vọng", defaultLayer: .clip)
        #expect(store.addMedia([Self.a, Self.b], toPlaylist: playlist.id) == 2)
        #expect(store.addMedia([Self.c, Self.a], toPlaylist: playlist.id, at: 0) == 1)
        #expect(store.mediaPlaylists[playlist.id]?.items == [Self.c, Self.a, Self.b])
        store.moveMedia([Self.c], inPlaylist: playlist.id, to: 3)
        #expect(store.mediaPlaylists[playlist.id]?.items == [Self.a, Self.b, Self.c])
        #expect(store.removeMedia([Self.b], fromPlaylist: playlist.id) == 1)
        #expect(store.media[Self.b] != nil)
        store.setDefaultLayer(nil, ofPlaylist: playlist.id)
        store.setEndBehavior(.loopAll, ofPlaylist: playlist.id)
        #expect(store.addMedia([Self.a], toPlaylist: UUID()) == 0)

        let other = store.createMediaPlaylist(name: "Chung", items: [Self.a])
        #expect(store.mediaPlaylists(containing: Self.a).map(\.id) == [other.id, playlist.id])
        #expect(store.mediaPlaylists(containing: Self.b).isEmpty)
        await store.close()

        let reopened = try await Self.open(root)
        let saved = try #require(reopened.mediaPlaylists[playlist.id])
        #expect(saved.items == [Self.a, Self.c])
        #expect(saved.defaultLayer == nil)
        #expect(saved.endBehavior == .loopAll)
        await reopened.close()
    }

    @Test("Mục thiếu tệp, media đã xoá: hiện đúng tình trạng, phát tiếp bỏ qua, không dừng cả danh sách")
    func missingEntries() async throws {
        let dir = try TemporaryDirectory()
        let root = try dir.child("thu-vien")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("media"), withIntermediateDirectories: true)
        try Self.writeMedia(Self.a, name: "a.mp3", kind: .audio, to: root)
        try Self.writeMedia(Self.b, name: "b.mp3", kind: .audio, withFile: false, to: root)
        let store = try await Self.open(root)
        let gone: MediaID = "dddddddddddd"
        let playlist = store.createMediaPlaylist(name: "Nhạc dạo", defaultLayer: .audio, items: [Self.a, Self.b, gone])
        #expect(playlist.endBehavior == .playNext)

        let entries = await store.mediaPlaylistEntries(playlist.id)
        #expect(entries.map(\.status) == [.ready, .missingFile, .notInLibrary])
        #expect(entries[2].info == nil)
        #expect(await store.mediaPlaylistEntries(UUID()).isEmpty)

        #expect(await store.nextMedia(inPlaylist: playlist.id, after: Self.a) == nil)
        try Self.writeMedia(Self.c, name: "c.mp3", kind: .audio, to: root)
        await store.refreshMediaInfo(Self.c)
        store.addMedia([Self.c], toPlaylist: playlist.id)
        #expect(await store.nextMedia(inPlaylist: playlist.id, after: Self.a) == Self.c)
        store.setEndBehavior(.loopAll, ofPlaylist: playlist.id)
        #expect(await store.nextMedia(inPlaylist: playlist.id, after: Self.c) == Self.a)
        store.setEndBehavior(.perMedia, ofPlaylist: playlist.id)
        #expect(await store.nextMedia(inPlaylist: playlist.id, after: Self.a) == nil)
        await store.close()
    }

    @Test("Thư viện cũ có Nhóm: mở lần đầu thành danh sách phát cùng tên, thẻ giữ nguyên, xoá rồi không chuyển lại")
    func convertsLegacyGroups() async throws {
        let dir = try TemporaryDirectory()
        let root = try dir.child("thu-vien")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("media"), withIntermediateDirectories: true)
        try Self.writeMedia(Self.a, name: "Nen 10.mp4", tags: ["Nền thờ phượng"], to: root)
        try Self.writeMedia(Self.b, name: "Nen 2.mp4", tags: ["Nền thờ phượng", "Thông báo"], to: root)
        try Self.writeMedia(Self.c, name: "Bai 1.mp3", kind: .audio, tags: ["Nhạc dạo"], to: root)
        let mediaFile = root.appendingPathComponent("media/\(Self.a.rawValue).json")
        let mediaBefore = try Data(contentsOf: mediaFile)

        let store = try await Self.open(root)
        #expect(store.loadProblems.isEmpty)
        let playlists = store.sortedMediaPlaylists
        #expect(Set(playlists.map(\.name)) == ["Nền thờ phượng", "Nhạc dạo", "Thông báo"])
        let worship = try #require(playlists.first { $0.name == "Nền thờ phượng" })
        #expect(worship.items == [Self.b, Self.a])
        let music = try #require(playlists.first { $0.name == "Nhạc dạo" })
        #expect(music.defaultLayer == .audio)
        let notices = try #require(playlists.first { $0.name == "Thông báo" })
        #expect(store.media[Self.b]?.tags == ["Nền thờ phượng", "Thông báo"])
        #expect(try Data(contentsOf: mediaFile) == mediaBefore)
        for playlist in playlists {
            #expect(fileExists(root.appendingPathComponent(Self.path(playlist.id))))
        }
        _ = try store.moveToTrash([notices.id])
        await store.close()

        let reopened = try await Self.open(root)
        #expect(Set(reopened.mediaPlaylists.values.map(\.name)) == ["Nền thờ phượng", "Nhạc dạo"])
        await reopened.close()
    }

    @Test("Lần mở đầu bị ngắt giữa lúc chuyển Nhóm cũ: lần mở sau chuyển lại đủ, dọn thư mục tạm")
    func interruptedConversionRetries() async throws {
        let dir = try TemporaryDirectory()
        let root = try dir.child("thu-vien")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("media"), withIntermediateDirectories: true)
        try Self.writeMedia(Self.a, name: "a.mp4", tags: ["Nền"], to: root)
        try Self.writeMedia(Self.b, name: "b.mp4", tags: ["Thông báo"], to: root)
        // Giả lập lần mở trước sập khi mới ghi được một tệp vào thư mục tạm.
        let staging = root.appendingPathComponent(LibraryLoader.convertingPlaylistsDirectory)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try Data("{ dở".utf8).write(to: staging.appendingPathComponent("\(UUID().uuidString).json"))

        let store = try await Self.open(root)
        #expect(store.loadProblems.isEmpty)
        #expect(Set(store.mediaPlaylists.values.map(\.name)) == ["Nền", "Thông báo"])
        #expect(!fileExists(staging))
        #expect(fileExists(root.appendingPathComponent("media-playlists")))
        await store.close()
    }

    @Test("Chuyển Nhóm cũ trên hai máy cùng thư viện đồng bộ: ra cùng tệp, không nhân đôi")
    func conversionIsDeterministic() async throws {
        let dir = try TemporaryDirectory()
        let first = try dir.child("may-1")
        try FileManager.default.createDirectory(
            at: first.appendingPathComponent("media"), withIntermediateDirectories: true)
        try Self.writeMedia(Self.a, name: "a.mp4", tags: ["Nền"], to: first)
        let info = try await Self.open(first)
        let libraryJSON = try Data(contentsOf: first.appendingPathComponent("library.json"))
        let converted = info.sortedMediaPlaylists
        await info.close()

        let second = try dir.child("may-2")
        try FileManager.default.createDirectory(
            at: second.appendingPathComponent("media"), withIntermediateDirectories: true)
        try libraryJSON.write(to: second.appendingPathComponent("library.json"))
        try Self.writeMedia(Self.a, name: "a.mp4", tags: ["Nền"], to: second)
        let other = try await Self.open(second)
        #expect(other.sortedMediaPlaylists == converted)
        let name = Self.path(try #require(converted.first).id)
        #expect(
            try Data(contentsOf: first.appendingPathComponent(name))
                == Data(contentsOf: second.appendingPathComponent(name)))
        await other.close()
    }

    @Test("Xoá vào thùng rác rồi Hoàn tác; media không bị xoá")
    func trashAndRestore() async throws {
        let dir = try TemporaryDirectory()
        let store = try await Self.open(dir.url)
        let playlist = Self.makePlaylist()
        store.save(playlist)
        await store.flush()
        let ticket = try store.moveToTrash([playlist.id])
        #expect(ticket.entries.map(\.kind) == [.mediaPlaylist])
        #expect(store.mediaPlaylists[playlist.id] == nil)
        #expect(!fileExists(dir.url.appendingPathComponent(Self.path(playlist.id))))
        try store.restore(ticket)
        #expect(store.mediaPlaylists[playlist.id] == playlist)
        await store.close()
    }

    @Test("Tệp hỏng vào danh sách vấn đề, khung Media vẫn có các danh sách lành; mã khác tên tệp thì bỏ qua")
    func corruptFiles() async throws {
        let dir = try TemporaryDirectory()
        let folder = try dir.child("media-playlists")
        let good = Self.makePlaylist()
        try writeDocument(good, to: dir.url, path: Self.path(good.id))
        try Data("{ không phải JSON".utf8).write(to: folder.appendingPathComponent("\(UUID().uuidString).json"))
        try Data().write(to: folder.appendingPathComponent("\(UUID().uuidString).json"))
        let newer = #"{"schemaVersion":99,"id":"\#(UUID().uuidString)","name":"Mới","items":[]}"#
        try Data(newer.utf8).write(to: folder.appendingPathComponent("\(UUID().uuidString).json"))
        try writeDocument(Self.makePlaylist("Lệch mã"), to: dir.url, path: Self.path(UUID()))
        let store = try await Self.open(dir.url)
        #expect(store.mediaPlaylists == [good.id: good])
        #expect(store.loadProblems.count == 4)
        #expect(Set(store.loadProblems.map(\.kind)) == [.unreadable, .newerSchema, .idMismatch])
        await store.close()
    }

    @Test("Tệp đổi ngoài Hệ thống: nạp lại; tệp bị xoá thì bỏ khỏi bộ nhớ")
    func watchesExternalChanges() async throws {
        let dir = try TemporaryDirectory()
        let watcher = ManualFileWatcher()
        let store = try await Self.open(dir.url, watcher: watcher)
        let playlist = Self.makePlaylist()
        store.save(playlist)
        await store.flush()
        let url = dir.url.appendingPathComponent(Self.path(playlist.id))

        var external = playlist
        external.name = "Nền thờ phượng (máy khác sửa)"
        external.setItems([Self.c])
        try writeDocument(external, to: dir.url, path: Self.path(playlist.id))
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 1)
        #expect(store.mediaPlaylists[playlist.id] == external)

        try FileManager.default.removeItem(at: url)
        watcher.send(changedFile: url)
        await store.waitForFileEvents(count: 2)
        #expect(store.mediaPlaylists[playlist.id] == nil)
        await store.close()
    }

    @Test("Gói chương trình không mang danh sách phát")
    func bundleSkipsPlaylists() async throws {
        let dir = try TemporaryDirectory()
        let store = try await Self.open(try dir.child("nguon"))
        store.save(Self.makePlaylist())
        let plan = ServicePlan(title: "Chúa Nhật", date: "2026-12-06")
        store.save(plan)
        let bundle = try dir.child("xuat").appendingPathComponent("chua-nhat.tcbundle")
        try await store.exportBundle(planID: plan.id, to: bundle)
        let paths = Set(try Archive(url: bundle, accessMode: .read).map(\.path))
        #expect(!paths.contains { $0.hasPrefix("media-playlists/") })
        await store.close()
    }
    @Test(
        "Tách theo ngăn lần đầu: giữ bản .json.bak của danh sách cũ, không mất mục, mở lại vẫn vậy, chạy lại không đổi")
    func splitsByLayerWithBackup() async throws {
        let dir = try TemporaryDirectory()
        let root = try dir.child("thu-vien")
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("media"), withIntermediateDirectories: true)
        try Self.writeMedia(Self.a, name: "a.mp4", to: root)
        try Self.writeMedia(Self.b, name: "b.mp4", to: root)
        try Self.writeMedia(Self.c, name: "c.mp3", kind: .audio, to: root)
        let store = try await Self.open(root)
        let mixed = store.createMediaPlaylist(name: "Christmas", items: [Self.a, Self.c, Self.b])
        await store.flush()
        let before = try Data(contentsOf: root.appendingPathComponent(Self.path(mixed.id)))
        let layerOf: (MediaID) -> PlaylistLayer? = { id in
            store.media[id].flatMap { PlaylistLayer.of($0, hasAlpha: nil) }
        }
        let count = try await store.splitMediaPlaylistsByLayer(backup: true, layerOf: layerOf)
        #expect(count == 2)
        let backup = root.appendingPathComponent(Self.path(mixed.id) + ".bak")
        #expect(fileExists(backup))
        let saved = try DocumentCoding.decode(MediaPlaylist.self, from: Data(contentsOf: backup))
        #expect(saved.items == [Self.a, Self.c, Self.b])
        #expect(saved == (try DocumentCoding.decode(MediaPlaylist.self, from: before)))
        #expect(try await store.splitMediaPlaylistsByLayer(backup: true, layerOf: layerOf) == 0)
        await store.close()

        let reopened = try await Self.open(root)
        #expect(reopened.loadProblems.isEmpty)
        let lists = reopened.sortedMediaPlaylists
        #expect(lists.count == 2)
        #expect(lists.allSatisfy { $0.name == "Christmas" })
        #expect(reopened.mediaPlaylists[mixed.id]?.items == [Self.a, Self.b])
        #expect(reopened.mediaPlaylists[mixed.id]?.defaultLayer == .background)
        #expect(lists.first { $0.defaultLayer == .audio }?.items == [Self.c])
        await reopened.close()
    }

    @Test("Tên trùng chỉ tính trong cùng ngăn; danh sách chưa có ngăn nhận ngăn khi thêm media đầu tiên")
    func perLayerNamesAndAdoption() async throws {
        let dir = try TemporaryDirectory()
        let store = try await Self.open(dir.url)
        let background = store.createMediaPlaylist(name: "Christmas", defaultLayer: .background)
        let audio = store.createMediaPlaylist(name: "christmas", defaultLayer: .audio)
        #expect(audio.name == "christmas")
        #expect(store.createMediaPlaylist(name: "Christmas", defaultLayer: .background).name == "Christmas 2")
        let loose = store.createMediaPlaylist(name: "Cầu nguyện")
        #expect(store.addMedia([Self.c], toPlaylist: loose.id, adopting: .audio) == 1)
        #expect(store.mediaPlaylists[loose.id]?.defaultLayer == .audio)
        #expect(store.mediaPlaylists[loose.id]?.endBehavior == .playNext)
        #expect(store.addMedia([Self.a], toPlaylist: background.id, adopting: .clip) == 1)
        #expect(store.mediaPlaylists[background.id]?.defaultLayer == .background)
        await store.close()
    }
}
