import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// Thay media bằng tệp khác nội dung (Phuoc 2026-12-30).
@Suite("LibraryStore: thay media bằng tệp khác")
@MainActor
struct MediaReplaceTests {
    func bytes(_ seed: Int) -> Data {
        Data((0..<64).map { UInt8(($0 &* seed &+ seed) % 256) })
    }

    func file(_ dir: borrowing TemporaryDirectory, _ name: String, seed: Int) throws -> URL {
        let url = try dir.child("tep").appendingPathComponent(name)
        try bytes(seed).write(to: url)
        return url
    }

    func open(_ dir: borrowing TemporaryDirectory) async throws -> LibraryStore {
        try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
    }

    func song(title: String, background: MediaID) -> Presentation {
        var presentation = makeSong(1, title: title)
        presentation.groups[0].slides = [Slide(background: .media(background))]
        return presentation
    }

    @Test("Đổi mọi chỗ dùng sang media mới, giữ ngăn; thẻ cũ vào thùng rác; Hoàn tác trả hết")
    func replaceAndUndo() async throws {
        let dir = try TemporaryDirectory()
        let store = try await open(dir)
        var old = try await store.importMedia(from: try file(dir, "cu.png", seed: 3))
        old.role = .overlay
        try await store.addMediaInfo(old)
        let other = try await store.importMedia(from: try file(dir, "khac.png", seed: 5))
        let usesOld = song(title: "Bài dùng ảnh cũ", background: old.id)
        let usesOther = song(title: "Bài dùng ảnh khác", background: other.id)
        store.save(usesOld)
        store.save(usesOther)
        store.save(MediaPlaylist(name: "Danh sách", items: [other.id, old.id]))

        let ticket = try await store.replaceMedia(
            old.id, with: try file(dir, "moi.png", seed: 7), liveState: ShowState())
        let newID = ticket.newID
        #expect(newID != old.id)
        #expect(ticket.changedCount == 2)
        #expect(store.media[old.id] == nil)
        #expect(store.media[newID]?.role == .overlay)
        #expect(MediaReferences.ids(in: store.presentations[usesOld.id]!) == [newID])
        #expect(MediaReferences.ids(in: store.presentations[usesOther.id]!) == [other.id])
        #expect(store.mediaPlaylists.values.first?.items == [other.id, newID])

        try await store.undoReplaceMedia(ticket)
        #expect(store.media[old.id] != nil)
        #expect(MediaReferences.ids(in: store.presentations[usesOld.id]!) == [old.id])
        #expect(store.mediaPlaylists.values.first?.items == [other.id, old.id])
        await store.close()
    }

    @Test("Thẻ cũ thiếu tệp (trường hợp hay gặp): vẫn thay được và Hoàn tác được")
    func replaceMissing() async throws {
        let dir = try TemporaryDirectory()
        let store = try await open(dir)
        let old = try await store.importMedia(from: try file(dir, "cu.png", seed: 3))
        let usesOld = song(title: "Bài", background: old.id)
        store.save(usesOld)
        try FileManager.default.removeItem(at: store.root.appendingPathComponent("media/\(old.id.rawValue).png"))
        store.forgetMediaPresence()

        let ticket = try await store.replaceMedia(old.id, with: try file(dir, "moi.png", seed: 7), liveState: nil)
        #expect(MediaReferences.ids(in: store.presentations[usesOld.id]!) == [ticket.newID])
        #expect(store.media[old.id] == nil)
        try await store.undoReplaceMedia(ticket)
        #expect(store.media[old.id] != nil)
        await store.close()
    }

    @Test("Cùng nội dung: không đổi chỗ dùng nào, thẻ giữ nguyên")
    func sameContentIsRelink() async throws {
        let dir = try TemporaryDirectory()
        let store = try await open(dir)
        let old = try await store.importMedia(from: try file(dir, "cu.png", seed: 3))
        store.save(song(title: "Bài", background: old.id))
        let ticket = try await store.replaceMedia(old.id, with: try file(dir, "ban-sao.png", seed: 3), liveState: nil)
        #expect(ticket.newID == old.id)
        #expect(ticket.changedCount == 0)
        #expect(store.media[old.id] != nil)
        await store.close()
    }

    @Test("Khác loại hay đang trên màn: báo lỗi, không đổi gì")
    func refused() async throws {
        let dir = try TemporaryDirectory()
        let store = try await open(dir)
        let old = try await store.importMedia(from: try file(dir, "cu.png", seed: 3))
        await #expect(throws: MediaRelinkError.unsupportedType("mp3")) {
            _ = try await store.replaceMedia(old.id, with: try file(dir, "a.mp3", seed: 7), liveState: nil)
        }
        var state = ShowState()
        state.layers[.overlay] = .media(old.id, startedAt: Date())
        await #expect(throws: MediaCleanupError.onScreen([old.id])) {
            _ = try await store.replaceMedia(old.id, with: try file(dir, "moi.png", seed: 7), liveState: state)
        }
        #expect(store.media.count == 1)
        await store.close()
    }

    @Test("Đổi mã chỉ thay chuỗi đúng bằng mã, không thay chữ chứa mã")
    func remapExactOnly() {
        struct Sample: Codable, Equatable {
            var id: String
            var note: String
        }
        let sample = Sample(id: "aaaaaaaaaaaa", note: "xem aaaaaaaaaaaa")
        let changed = LibraryStore.remapMedia(sample, from: MediaID("aaaaaaaaaaaa"), to: MediaID("bbbbbbbbbbbb"))
        #expect(changed == Sample(id: "bbbbbbbbbbbb", note: "xem aaaaaaaaaaaa"))
        #expect(LibraryStore.remapMedia(sample, from: MediaID("cccccccccccc"), to: MediaID("bbbbbbbbbbbb")) == nil)
    }
}
