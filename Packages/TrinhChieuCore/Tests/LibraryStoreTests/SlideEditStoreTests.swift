import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// Gắn vào trang từ màn Trực tiếp (T1.29): đường lưu thư viện hay bản nháp, Hoàn tác, bài đổi từ chỗ khác.
@Suite("LibraryStore: sửa trang từ màn Trực tiếp")
@MainActor
struct SlideEditStoreTests {
    static let photo: MediaID = "111111111111"

    func open(_ dir: borrowing TemporaryDirectory) async throws -> (LibraryStore, DraftStore, Presentation) {
        let root = try dir.child("thu-vien")
        let store = try await LibraryStore.open(
            at: root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let song = makeSong(1)
        store.save(song)
        return (store, DraftStore(libraryURL: root), store.presentations[song.id] ?? song)
    }

    func attachBackground(_ slideID: UUID) -> (inout Presentation) -> Bool {
        { presentation in
            SlideAttachEditing.edit(slide: slideID, in: &presentation) {
                SlideAttachEditing.attach(.ownBackground(Self.photo, kind: .image), to: &$0)
            }
        }
    }

    @Test("Cảnh dựng sẵn và Cảnh tự tạo gắn được vào trang; Cảnh đã xoá thì không")
    func attachLooks() async throws {
        let dir = try TemporaryDirectory()
        let (store, _, song) = try await open(dir)
        let provider = LibraryContentProvider(store: store)
        func attach(_ lookID: UUID) -> [SlideAction]? {
            var slide = song.groups[0].slides[0]
            let done = SlideAttachEditing.attach(
                .action(.setLook(.program, lookID: lookID)), to: &slide, provider: provider)
            return done ? slide.actions : nil
        }
        for builtIn in OutputLook.BuiltIn.allCases {
            #expect(attach(builtIn.id) == [.setLook(.program, lookID: builtIn.id)])
        }
        #expect(attach(UUID()) == nil)
    }

    @Test("Đường thư viện: lưu ngay, không có nháp; Hoàn tác trả đúng bản trước")
    func libraryRouteAndUndo() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts, song) = try await open(dir)
        let slideID = song.groups[0].slides[1].id
        let outcome = try store.applySlideEdit(
            presentationID: song.id, route: .saveToLibrary, drafts: drafts, edit: attachBackground(slideID))
        #expect(outcome.destination == .library)
        #expect(store.presentations[song.id]?.groups[0].slides[1].background.mediaID == Self.photo)
        #expect(drafts.load(song.id) == nil)

        try store.undoSlideEdit(outcome, drafts: drafts)
        #expect(store.presentations[song.id]?.groups == song.groups)
        await store.close()
    }

    @Test("Đường nháp: tạo nháp với dấu vân tay bản thư viện, thư viện không đổi; lần hai cộng dồn; Hoàn tác từng bước")
    func draftRouteAndUndo() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts, song) = try await open(dir)
        let first = try store.applySlideEdit(
            presentationID: song.id, route: .holdAsDraft, drafts: drafts,
            edit: attachBackground(song.groups[0].slides[0].id))
        #expect(first.destination == .draft && first.previousDraft == nil)
        #expect(store.presentations[song.id] == song)
        let draft = try #require(drafts.load(song.id))
        #expect(draft.changeCount == 1 && draft.baseFingerprint == DraftStore.fingerprint(of: song))
        #expect(drafts.status(for: song) == .restorable(draft))

        let second = try store.applySlideEdit(
            presentationID: song.id, route: .holdAsDraft, drafts: drafts,
            edit: attachBackground(song.groups[0].slides[1].id))
        let both = try #require(drafts.load(song.id))
        #expect(both.changeCount == 2)
        #expect(both.presentation.groups[0].slides.allSatisfy { $0.background.mediaID == Self.photo })

        try store.undoSlideEdit(second, drafts: drafts)
        #expect(drafts.load(song.id) == draft)
        try store.undoSlideEdit(first, drafts: drafts)
        #expect(drafts.load(song.id) == nil)
        await store.close()
    }

    @Test("Thả nền khi bài có nháp (Phuoc 30/12): lưu thư viện, nháp cũng nhận nền, vẫn khớp; Hoàn tác trả cả hai")
    func libraryRoutePatchesDraft() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts, song) = try await open(dir)
        // Nháp có sẵn (vd lần thả cũ vào trang đang chiếu): trang 1 đã có nền trong nháp.
        _ = try store.applySlideEdit(
            presentationID: song.id, route: .holdAsDraft, drafts: drafts,
            edit: attachBackground(song.groups[0].slides[0].id))
        let draftBefore = try #require(drafts.load(song.id))

        let slideID = song.groups[0].slides[1].id
        let outcome = try store.applySlideEdit(
            presentationID: song.id, route: .saveToLibrary, drafts: drafts, edit: attachBackground(slideID))
        #expect(outcome.destination == .library)
        let stored = try #require(store.presentations[song.id])
        #expect(stored.groups[0].slides[1].background.mediaID == Self.photo)
        let patched = try #require(drafts.load(song.id))
        #expect(patched.presentation.groups[0].slides.allSatisfy { $0.background.mediaID == Self.photo })
        #expect(drafts.status(for: stored) == .restorable(patched))

        try store.undoSlideEdit(outcome, drafts: drafts)
        #expect(store.presentations[song.id]?.groups == song.groups)
        #expect(drafts.load(song.id) == draftBefore)
        await store.close()
    }

    @Test("Chuyển bộ Nội dung có nháp thành Bài hát (Phuoc 30/12): thư viện thành bài hát ngay, nháp cũng đổi theo")
    func convertContentWithDraft() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts, song) = try await open(dir)
        var content = song
        content.id = UUID()
        content.kind = .generic
        content.category = .announcement
        content.pinned = true
        content.song = nil
        content.arrangements = []
        content.activeArrangementID = nil
        store.save(content)
        let base = try #require(store.presentations[content.id])
        // Bộ đang lên màn ở chế độ nháp: lần sửa trước còn nằm trong nháp.
        _ = try store.applySlideEdit(
            presentationID: content.id, route: .holdAsDraft, drafts: drafts,
            edit: attachBackground(base.groups[0].slides[0].id))

        let convert: (inout Presentation) -> Bool = { presentation in
            let before = presentation
            presentation.convertToSong()
            return presentation != before
        }
        _ = try store.applySlideEdit(presentationID: content.id, route: .saveToLibrary, drafts: drafts, edit: convert)
        let stored = try #require(store.presentations[content.id])
        #expect(stored.kind == .song && stored.category == nil && !stored.pinned)
        #expect(stored.arrangements.count == 1 && stored.song != nil)
        #expect(stored.groups[0].slides[0].background.mediaID != Self.photo)
        let draft = try #require(drafts.load(content.id))
        #expect(draft.presentation.kind == .song)
        #expect(draft.presentation.groups[0].slides[0].background.mediaID == Self.photo)
        #expect(drafts.status(for: stored) == .restorable(draft))
        await store.close()
    }

    @Test("Nháp đã có đúng thay đổi đó: thư viện lưu, nháp không ghi lại; Hoàn tác chỉ trả thư viện")
    func libraryRouteDraftAlreadyHasChange() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts, song) = try await open(dir)
        let slideID = song.groups[0].slides[0].id
        _ = try store.applySlideEdit(
            presentationID: song.id, route: .holdAsDraft, drafts: drafts, edit: attachBackground(slideID))
        let draftBefore = try #require(drafts.load(song.id))
        let outcome = try store.applySlideEdit(
            presentationID: song.id, route: .saveToLibrary, drafts: drafts, edit: attachBackground(slideID))
        #expect(outcome.draftResultFingerprint == nil)
        #expect(drafts.load(song.id) == draftBefore)
        try store.undoSlideEdit(outcome, drafts: drafts)
        #expect(store.presentations[song.id]?.groups == song.groups)
        #expect(drafts.load(song.id) == draftBefore)
        await store.close()
    }

    @Test("Bài đổi từ chỗ khác sau khi gắn: Hoàn tác bị từ chối, không ghi đè")
    func undoRefusedWhenChangedElsewhere() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts, song) = try await open(dir)
        let outcome = try store.applySlideEdit(
            presentationID: song.id, route: .saveToLibrary, drafts: drafts,
            edit: attachBackground(song.groups[0].slides[0].id))
        var other = try #require(store.presentations[song.id])
        other.title = "Đổi ở máy khác"
        store.save(other)
        #expect(throws: SlideEditError.changedElsewhere) { try store.undoSlideEdit(outcome, drafts: drafts) }
        #expect(store.presentations[song.id]?.title == "Đổi ở máy khác")
        await store.close()
    }

    @Test("Không đổi gì, bài không còn: báo lỗi, không ghi")
    func unchangedAndMissing() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts, song) = try await open(dir)
        #expect(throws: SlideEditError.unchanged) {
            try store.applySlideEdit(presentationID: song.id, route: .saveToLibrary, drafts: drafts) { _ in false }
        }
        #expect(throws: SlideEditError.unchanged) {
            try store.applySlideEdit(presentationID: song.id, route: .holdAsDraft, drafts: drafts) { _ in true }
        }
        #expect(drafts.load(song.id) == nil)
        #expect(throws: SlideEditError.presentationMissing) {
            try store.applySlideEdit(presentationID: UUID(), route: .saveToLibrary, drafts: drafts) { _ in true }
        }
        await store.close()
    }

    @Test("Tệp nháp hỏng: coi như chưa có nháp, gắn tạo nháp mới từ bản thư viện")
    func corruptDraft() async throws {
        let dir = try TemporaryDirectory()
        let (store, drafts, song) = try await open(dir)
        try FileManager.default.createDirectory(at: drafts.directory, withIntermediateDirectories: true)
        try Data("{hỏng".utf8).write(to: drafts.url(for: song.id))
        let outcome = try store.applySlideEdit(
            presentationID: song.id, route: .holdAsDraft, drafts: drafts,
            edit: attachBackground(song.groups[0].slides[0].id))
        #expect(outcome.previousDraft == nil)
        #expect(drafts.load(song.id)?.changeCount == 1)
        #expect(store.presentations[song.id] == song)
        await store.close()
    }
}
