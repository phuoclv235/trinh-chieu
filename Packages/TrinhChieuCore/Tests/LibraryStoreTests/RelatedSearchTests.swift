import CoreModel
import Foundation
import LibraryIndex
import Scripture
import Testing

@testable import LibraryStore

@Suite("Tìm gần nghĩa qua thư viện thật (TA.5 PR 1)")
@MainActor
struct RelatedSearchTests {
    @Test("Nhóm Gần nghĩa ra bài nói về yên ủi khi gõ \"bình an\", không lặp bài đã khớp chữ, tìm thường không đổi")
    func relatedSongs() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        store.save(makeSong(1, title: "Bình An Thay", lyrics: "Bình an trong Chúa\nLòng con an vui"))
        store.save(makeSong(2, title: "Đấng Yên Ủi", lyrics: "Khi lo lắng Ngài yên ủi\nNgài ở cùng con"))
        store.save(makeSong(3, title: "Ngày Mới", lyrics: "Nắng lên trên đồi"))
        var generic = makeSong(4, title: "Thông báo yên ủi", lyrics: "Yên ủi")
        generic.kind = .generic
        store.save(generic)
        await store.waitForIndexing()

        let exact = await store.searchEverything("bình an")
        let exactSongs = exact.sections.first { $0.group == .songs }?.rows.map(\.title) ?? []
        #expect(exactSongs == ["Bình An Thay"])

        let related = await store.searchRelated("bình an", translation: nil, excluding: exact)
        #expect(related.songs.map(\.title) == ["Đấng Yên Ủi"])
        #expect(related.songs.first?.snippet?.contains("yên ủi") == true)
        #expect(related.verses.isEmpty)

        // Không loại trừ gì: bài khớp chữ đứng đầu.
        let all = await store.searchRelated("bình an", translation: nil, excluding: .empty)
        #expect(all.songs.first?.title == "Bình An Thay")
        #expect(await store.searchRelated("   ", translation: nil, excluding: .empty) == .empty)
        #expect(await store.searchRelated("bình an", translation: nil, excluding: .empty, limit: 0) == .empty)
    }

    @Test("Câu Kinh Thánh gần nghĩa khi có bản dịch; mã câu đúng bản dịch")
    func relatedVerses() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        let translation = try await SampleBible.open(in: try dir.child("bibles"))
        store.indexScripture(translation)
        await store.waitForIndexing()
        let related = await store.searchRelated("tình yêu", translation: translation, excluding: .empty)
        #expect(!related.verses.isEmpty)
        #expect(related.verses.count <= 12)
        #expect(related.verses.allSatisfy { $0.group == .scripture && $0.snippet != nil })
    }
}
