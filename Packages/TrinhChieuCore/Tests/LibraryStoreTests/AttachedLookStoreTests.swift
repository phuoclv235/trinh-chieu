import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// Gắn, gỡ Cảnh đi kèm trong thư viện (T1.30): trả giá trị cũ để Hoàn tác, giữ bản nháp khớp, nơi đang dùng.
@Suite("LibraryStore: Cảnh đi kèm")
@MainActor
struct AttachedLookStoreTests {
    private func open(_ dir: borrowing TemporaryDirectory) async throws -> (LibraryStore, DraftStore) {
        let root = try dir.child("thu-vien")
        let store = try await LibraryStore.open(
            at: root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        return (store, DraftStore(libraryURL: root))
    }

    private func importFile(_ name: String, _ dir: borrowing TemporaryDirectory, into store: LibraryStore)
        async throws -> MediaAssetInfo
    {
        let url = dir.url.appendingPathComponent(name)
        try Data("\(name)-noi-dung".utf8).write(to: url)
        return try await store.importMedia(from: url)
    }

    @Test("Media: gắn, đổi, gỡ, Hoàn tác; bỏ qua âm thanh, mã lạ và mục không đổi; mở lại vẫn giữ")
    func mediaLooks() async throws {
        let dir = try TemporaryDirectory()
        let (store, _) = try await open(dir)
        let clip = try await importFile("clip.mp4", dir, into: store)
        let photo = try await importFile("anh.jpg", dir, into: store)
        let audio = try await importFile("nhac.mp3", dir, into: store)
        let first = UUID()
        let second = UUID()
        await store.setMediaLooks([clip.id: first])

        let previous = await store.setMediaLooks([
            clip.id: second, photo.id: second, audio.id: second, MediaID("000000000000"): second,
        ])
        let expected: [MediaID: UUID?] = [clip.id: first, photo.id: UUID?.none]
        #expect(previous == expected)
        #expect(store.media[audio.id]?.lookID == nil)
        #expect(await store.setMediaLooks([clip.id: second]).isEmpty)

        await store.setMediaLooks(previous)
        #expect(store.media[clip.id]?.lookID == first)
        #expect(store.media[photo.id]?.lookID == nil)
        await store.close()

        let reopened = try await LibraryStore.open(
            at: store.root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        #expect(reopened.media[clip.id]?.lookID == first)
        await reopened.close()
    }

    @Test("Bài không có nháp: lưu thư viện, không tạo nháp; không đổi thì không ghi")
    func presentationLook() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts) = try await open(dir)
        let song = makeSong(1)
        store.save(song)
        let look = UUID()
        #expect(store.setPresentationLook(song.id, look, drafts: drafts))
        #expect(store.presentations[song.id]?.lookID == look)
        #expect(drafts.load(song.id) == nil)
        #expect(!store.setPresentationLook(song.id, look, drafts: drafts))
        #expect(!store.setPresentationLook(UUID(), look, drafts: drafts))
        #expect(store.setPresentationLook(song.id, nil, drafts: drafts))
        #expect(store.presentations[song.id]?.lookID == nil)
        await store.close()
    }

    @Test("Bài có nháp: nháp nhận Cảnh mới, chữ đang sửa còn nguyên, nháp vẫn khớp thư viện")
    func keepsDraftRestorable() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts) = try await open(dir)
        let song = makeSong(1)
        store.save(song)
        let stored = try #require(store.presentations[song.id])
        var edited = stored
        edited.title = "Tên đang sửa"
        try drafts.save(
            EditingDraft(
                presentationID: song.id, baseFingerprint: DraftStore.fingerprint(of: stored), savedAt: Date(),
                changeCount: 1, presentation: edited))
        let look = UUID()
        #expect(store.setPresentationLook(song.id, look, drafts: drafts))

        let current = try #require(store.presentations[song.id])
        let draft = try #require(drafts.load(song.id))
        #expect(current.title == stored.title)
        #expect(draft.presentation.title == "Tên đang sửa" && draft.presentation.lookID == look)
        #expect(drafts.status(for: current) == .restorable(draft))
        await store.close()
    }

    @Test("Nháp đã lệch thư viện từ trước thì vẫn báo lệch")
    func keepsConflict() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts) = try await open(dir)
        let song = makeSong(1)
        store.save(song)
        try drafts.save(
            EditingDraft(
                presentationID: song.id, baseFingerprint: "ban-khac", savedAt: Date(), changeCount: 1,
                presentation: song))
        store.setPresentationLook(song.id, UUID(), drafts: drafts)
        let current = try #require(store.presentations[song.id])
        let draft = try #require(drafts.load(song.id))
        #expect(drafts.status(for: current) == .conflicting(draft))
        await store.close()
    }

    @Test("Nơi đang dùng một Cảnh")
    func users() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts) = try await open(dir)
        let song = makeSong(1)
        store.save(song)
        let clip = try await importFile("clip.mp4", dir, into: store)
        let look = UUID()
        #expect(store.attachedLookUsers(of: look).isEmpty)
        store.setPresentationLook(song.id, look, drafts: drafts)
        await store.setMediaLooks([clip.id: look])
        let expected = AttachedLookUsers(presentations: [song.title], media: ["clip.mp4"])
        #expect(store.attachedLookUsers(of: look) == expected)
        await store.close()
    }
}
