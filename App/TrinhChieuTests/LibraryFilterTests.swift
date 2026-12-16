import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Thư viện dòng một tầng và hàng lọc nhanh (T1.25 PR 4)")
@MainActor struct LibraryFilterTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func song(
        _ title: String, number: String? = nil, tags: [String] = [], kind: PresentationKind = .song,
        daysAgo: Double = 0
    ) -> Presentation {
        Presentation(
            kind: kind, title: title, createdAt: now, modifiedAt: now.addingTimeInterval(-daysAgo * 86_400),
            tags: tags, song: kind == .song ? SongInfo(number: number) : nil)
    }

    @Test("Thể loại: có số là Thánh ca, không số là Tôn vinh, thẻ thắng; bộ trình chiếu không thuộc loại nào")
    func category() {
        #expect(SongCategory.of(song("A", number: "12")) == .hymn)
        #expect(SongCategory.of(song("B")) == .worship)
        #expect(SongCategory.of(song("C", number: "5", tags: ["Tôn Vinh"])) == .worship)
        #expect(SongCategory.of(song("D", tags: ["thanh ca"])) == .hymn)
        #expect(SongCategory.of(song("E", kind: .generic)) == nil)
    }

    @Test("Dòng bài hát: loại ở mép phải, câu đầu lấy từ trang đầu có chữ")
    func row() {
        var presentation = Presentation.newSong(title: "Ân điển", now: now)
        presentation.song = SongInfo(number: "1")
        let row = LibraryRows.row(for: presentation)
        #expect(row.kindLabel == "Thánh ca")
        #expect(row.category == .hymn)
        #expect(row.presentationID == presentation.id)
        #expect(row.modifiedAt == now)
        #expect(row.detail == nil)
    }

    @Test("Lọc: Hôm nay theo chương trình, Gần đây 30 ngày mới nhất trước, Thánh ca và Tôn vinh")
    func filters() {
        let songs = [
            song("Cũ", number: "3", daysAgo: 60), song("Mới", daysAgo: 1), song("Vừa", number: "7", daysAgo: 10),
        ]
        let rows = songs.map(LibraryRows.row(for:))
        #expect(LibraryFilter.apply(.all, to: rows, today: [], now: now).count == 3)
        #expect(LibraryFilter.apply(.today, to: rows, today: [songs[0].id], now: now).map(\.title) == ["Cũ"])
        #expect(LibraryFilter.apply(.recent, to: rows, today: [], now: now).map(\.title) == ["Mới", "Vừa"])
        #expect(LibraryFilter.apply(.hymns, to: rows, today: [], now: now).map(\.title) == ["Cũ", "Vừa"])
        #expect(LibraryFilter.apply(.worship, to: rows, today: [], now: now).map(\.title) == ["Mới"])
    }

    @Test("Phím / đưa con trỏ vào ô tìm; tab có biểu tượng thể loại")
    func slashAndSymbols() {
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.slash, modifiers: []) == .focusLibrarySearch)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.slash, modifiers: .command) == nil)
        #expect(Set(LibraryTab.allCases.map(\.symbol)).count == LibraryTab.allCases.count)
    }
}
