import CoreModel
import Foundation
import LibraryIndex
import Scripture
import Testing

@testable import LibraryStore

private let importedAt = Date(timeIntervalSince1970: 1_790_000_000)

private func mediaInfo(
    _ id: String, _ name: String, kind: MediaKind, duration: Double? = nil, hasAudio: Bool? = nil,
    role: MediaRole? = nil
) -> MediaAssetInfo {
    MediaAssetInfo(
        id: MediaID(id), kind: kind, originalName: name, fileExtension: kind == .image ? "png" : "mov",
        duration: duration, importedAt: importedAt, hasAudio: hasAudio, role: role)
}

private func hit(_ kind: IndexKind, _ id: String, _ title: String, subtitle: String? = nil) -> SearchHit {
    SearchHit(id: id, kind: kind, title: title, subtitle: subtitle, score: -1)
}

@Suite("Tìm mọi thứ (T1.25 PR 5)")
struct EverythingSearchTests {
    let search = EverythingSearch()

    // MARK: - Media

    @Test("Media chia nhóm theo ngăn: ngăn đã xếp tay thắng ngăn gợi ý, ảnh trong suốt là Lớp phủ, âm thanh riêng")
    func mediaGroupedByLayer() {
        let items = [
            mediaInfo("a1", "Giáng Sinh logo.png", kind: .image),
            mediaInfo("a2", "Giáng Sinh sao đêm.png", kind: .image),
            mediaInfo("a3", "Phim Giáng Sinh.mov", kind: .video, duration: 760, hasAudio: true),
            mediaInfo("a4", "Giáng Sinh tuyết.mov", kind: .video, duration: 30, hasAudio: false),
            mediaInfo("a5", "Nhạc nền Giáng Sinh.m4a", kind: .audio, duration: 212),
            mediaInfo("a6", "Giáng Sinh nến.mov", kind: .video, duration: 30, role: .clip),
        ]
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let hits = items.map { hit(.media, $0.id.rawValue, $0.originalName) } + [hit(.media, "mat", "Đã xoá")]
        let result = search.build(
            query: "giang sinh", hits: hits, presentation: { _ in nil }, media: { byID[$0] },
            hasAlpha: { $0 == MediaID("a1") })

        #expect(result.sections.map(\.group) == [.overlay, .clip, .background, .audio])
        let ids = Dictionary(uniqueKeysWithValues: result.sections.map { ($0.group, $0.rows.map(\.id)) })
        #expect(ids[.overlay] == ["media:a1"])
        #expect(ids[.clip] == ["media:a3", "media:a6"])
        #expect(ids[.background] == ["media:a2", "media:a4"])
        #expect(ids[.audio] == ["media:a5"])
        #expect(result.sections.allSatisfy { $0.group.column == .media })
        #expect(result.sections.first?.rows.first?.media?.originalName == "Giáng Sinh logo.png")
        #expect(EverythingGroup.overlay.layer == .overlay && EverythingGroup.audio.layer == nil)
    }

    @Test("Mỗi nhóm tối đa theo giới hạn, totalCount giữ số tìm được, giữ thứ tự của chỉ mục")
    func limitsAndCounts() {
        let items = (1...9).map { mediaInfo("b\($0)", "Nền \($0).png", kind: .image) }
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let result = search.build(
            query: "nen", hits: items.map { hit(.media, $0.id.rawValue, $0.originalName) },
            presentation: { _ in nil }, media: { byID[$0] })
        let section = try? #require(result.sections.first)
        #expect(section?.group == .background)
        #expect(section?.rows.count == EverythingSearch.limits[.background])
        #expect(section?.totalCount == 9)
        #expect(section?.rows.first?.title == "Nền 1.png")
    }

    // MARK: - Bài hát

    @Test("Bài hát: khớp tên thì không kèm lời; khớp lời thì kèm dòng lời chứa từ đã gõ; bộ thường tách nhóm riêng")
    func songsWithLyricSnippet() {
        let byTitle = makeSong(101, title: "Đêm Giáng Sinh", lyrics: "Đêm yên lặng\nĐêm thánh")
        let byLyric = makeSong(
            102, title: "Phước Cho Nhân Loại", lyrics: "Hát lên mừng Chúa\nNgợi khen đêm giáng sinh an bình")
        var generic = makeSong(0, title: "Thông báo Giáng Sinh")
        generic.kind = .generic
        let documents = Dictionary(uniqueKeysWithValues: [byTitle, byLyric, generic].map { ($0.id, $0) })
        let hits = [byTitle, byLyric, generic].map { hit(.presentation, $0.id.uuidString, $0.title) }
        let result = search.build(
            query: "giáng sinh", hits: hits, presentation: { documents[$0] }, media: { _ in nil })

        #expect(result.sections.map(\.group) == [.songs, .presentations])
        let songs = result.sections[0].rows
        #expect(songs.map(\.title) == ["Đêm Giáng Sinh", "Phước Cho Nhân Loại"])
        #expect(songs[0].number == "101")
        #expect(songs[0].snippet == nil)
        #expect(songs[1].snippet == "Ngợi khen đêm giáng sinh an bình")
        #expect(songs[1].subtitle == "Tác giả 102")
        #expect(result.sections[1].rows.first?.number == "0")
        #expect(result.sections.allSatisfy { $0.group.column == .content })
    }

    @Test("Truy vấn toàn số: không tìm Kinh Thánh, không kèm lời")
    func numberQuery() async throws {
        let dir = try TemporaryDirectory()
        let translation = try await SampleBible.open(in: try dir.child("bibles"))
        let song = makeSong(316)
        let result = search.build(
            query: "316", hits: [hit(.presentation, song.id.uuidString, song.title, subtitle: "316")],
            translation: translation, presentation: { $0 == song.id ? song : nil }, media: { _ in nil })
        #expect(result.sections.map(\.group) == [.songs])
        #expect(result.sections[0].rows[0].snippet == nil)
        #expect(!result.scriptureSearchedButEmpty)
    }

    // MARK: - Kinh Thánh

    @Test("Kinh Thánh: địa chỉ đầy đủ một dòng kèm chữ câu; không tìm lời câu khi gõ địa chỉ")
    func scriptureReference() async throws {
        let dir = try TemporaryDirectory()
        let translation = try await SampleBible.open(in: try dir.child("bibles"))
        let result = search.build(
            query: "gi 3 16", hits: [], verseHits: [hit(.verse, "bible:thu1:John.1.1", "Lời thử")],
            translation: translation, presentation: { _ in nil }, media: { _ in nil })
        let rows = try #require(result.sections.first { $0.group == .scripture }).rows
        #expect(rows.count == 1)
        #expect(rows[0].title == "Giăng 3:16")
        #expect(rows[0].target == .scripture(translation: "thu1", reference: "Giăng 3:16"))
        #expect(rows[0].snippet?.hasPrefix("Lời thử Giăng 3:16.") == true)
    }

    @Test("Kinh Thánh: lời câu từ chỉ mục, bỏ câu của bản dịch khác; không có gì thì báo trống để gợi ý gõ địa chỉ")
    func scriptureText() async throws {
        let dir = try TemporaryDirectory()
        let translation = try await SampleBible.open(in: try dir.child("bibles"))
        let verseHits = [
            hit(.verse, "bible:thu1:John.3.16", "Đức Chúa Trời yêu thương thế gian"),
            hit(.verse, "bible:khac:John.3.17", "Bản khác"),
            hit(.verse, "bible:thu1:hong", "Mã hỏng"),
        ]
        let result = search.build(
            query: "yeu thuong", hits: [], verseHits: verseHits, translation: translation,
            presentation: { _ in nil }, media: { _ in nil })
        let rows = try #require(result.sections.first { $0.group == .scripture }).rows
        #expect(rows.map(\.title) == ["Giăng 3:16"])
        #expect(rows[0].snippet == "Đức Chúa Trời yêu thương thế gian")
        #expect(!result.scriptureSearchedButEmpty)

        let empty = search.build(
            query: "giang sinh", hits: [], translation: translation, presentation: { _ in nil },
            media: { _ in nil })
        #expect(empty.scriptureSearchedButEmpty)
        let noBible = search.build(query: "giang sinh", hits: [], presentation: { _ in nil }, media: { _ in nil })
        #expect(!noBible.scriptureSearchedButEmpty)
    }

    @Test("Kinh Thánh: mới gõ tên sách thì gợi ý sách, chọn là điền vào ô")
    func bookCompletion() async throws {
        let dir = try TemporaryDirectory()
        let translation = try await SampleBible.open(in: try dir.child("bibles"))
        let result = search.build(
            query: "Lu-ca", hits: [], translation: translation, presentation: { _ in nil }, media: { _ in nil })
        let rows = try #require(result.sections.first { $0.group == .scripture }).rows
        #expect(rows.first?.target == .bookCompletion(text: "Lu-ca "))
    }

    @Test("Ô trống hoặc chỉ khoảng trắng: kết quả rỗng")
    func emptyQuery() {
        #expect(search.build(query: "  ", hits: [], presentation: { _ in nil }, media: { _ in nil }) == .empty)
    }

    @Test("Thứ tự đi bằng phím: hết cột media rồi tới cột nội dung")
    func keyboardOrder() {
        let song = makeSong(1, title: "Nền tảng")
        let image = mediaInfo("c1", "Nền.png", kind: .image)
        let result = search.build(
            query: "nen",
            hits: [hit(.presentation, song.id.uuidString, song.title), hit(.media, "c1", "Nền.png")],
            presentation: { $0 == song.id ? song : nil }, media: { $0 == image.id ? image : nil })
        #expect(result.rowsInKeyboardOrder.map(\.id) == ["media:c1", "presentation:\(song.id.uuidString)"])
    }

    // MARK: - Tô đậm, cắt chữ

    @Test("Tô đậm: khớp đầu từ, không phân biệt dấu và hoa thường")
    func highlight() {
        let text = "Đêm Giáng Sinh, đêm thánh"
        let ranges = EverythingSearch.highlightRanges(in: text, terms: ["giang", "dem"])
        #expect(ranges.map { String(text[$0]) } == ["Đêm", "Giáng", "đêm"])
        #expect(EverythingSearch.highlightRanges(in: "thanh an", terms: ["an"]).count == 1)
        #expect(EverythingSearch.highlightRanges(in: "", terms: ["a"]).isEmpty)
        #expect(EverythingSearch.highlightRanges(in: "abc", terms: []).isEmpty)
    }

    @Test("Cắt chữ: dòng dài cắt quanh chỗ khớp, có dấu … ở đầu và cuối")
    func excerpt() throws {
        let long =
            "Ngày xưa tại thành Bết-lê-hem có các mục đồng đang thức canh bầy chiên ban đêm thì thiên sứ hiện đến "
            + "báo tin mừng lớn về Đấng Cứu Thế giáng sinh cho muôn dân trên khắp đất"
        let excerpt = try #require(EverythingSearch.excerpt(long, terms: ["giang"]))
        #expect(excerpt.hasPrefix("…"))
        #expect(excerpt.contains("giáng sinh"))
        #expect(excerpt.count <= EverythingSearch.snippetLength)
        #expect(EverythingSearch.excerpt("Ngắn  gọn", terms: ["x"]) == "Ngắn gọn")
        #expect(EverythingSearch.excerpt("   ", terms: []) == nil)
        let head = try #require(EverythingSearch.excerpt(long, terms: []))
        #expect(head.hasPrefix("Ngày xưa") && head.hasSuffix("…"))
    }

    @Test("Mã chỉ mục câu đọc ngược được")
    func verseID() {
        let id = EverythingSearch.verseIndexID(
            translation: "vi1925", verse: Verse(book: "1Cor", chapter: 13, verse: 4, text: ""))
        #expect(id == "bible:vi1925:1Cor.13.4")
        #expect(EverythingSearch.verseRange(fromIndexID: id, translation: "vi1925") == .verse("1Cor", 13, 4))
        #expect(EverythingSearch.verseRange(fromIndexID: id, translation: "kjv") == nil)
        #expect(EverythingSearch.verseRange(fromIndexID: "bible:vi1925:1Cor.0.4", translation: "vi1925") == nil)
    }
}

@Suite("Tìm mọi thứ qua thư viện thật (T1.25 PR 5)")
@MainActor
struct EverythingSearchStoreTests {
    @Test("Một truy vấn ra bài hát, media, mẫu và lời câu Kinh Thánh đã lập chỉ mục")
    func endToEnd() async throws {
        let dir = try TemporaryDirectory()
        let root = try dir.child("thu-vien")
        try writeDocument(
            mediaInfo("0123456789ab", "Yêu thương nền.png", kind: .image), to: root,
            path: "media/0123456789ab.json")
        try Data([1, 2, 3, 4]).write(to: root.appendingPathComponent("media/0123456789ab.png"))
        let store = try await LibraryStore.open(
            at: root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        store.save(makeSong(7, title: "Tình yêu thương"))
        var theme = Theme.fallback()
        theme.id = fixedID(77)
        theme.name = "Yêu thương ấm"
        store.save(theme)
        let translation = try await SampleBible.open(in: try dir.child("bibles"))
        store.indexScripture(translation)
        await store.waitForIndexing()

        let result = await store.searchEverything("yêu thương", translation: translation)
        let groups = result.sections.map(\.group)
        #expect(groups == [.background, .songs, .scripture, .themes])
        let scripture = try #require(result.sections.first { $0.group == .scripture })
        #expect(scripture.rows.count == EverythingSearch.limits[.scripture])
        #expect(scripture.totalCount == EverythingSearch.verseQueryLimit)
        #expect(scripture.rows.allSatisfy { $0.title.hasPrefix("Giăng ") && $0.snippet != nil })
        #expect(result.terms == ["yeu", "thuong"])

        // Không có bản dịch: không có nhóm Kinh Thánh.
        let noBible = await store.searchEverything("yêu thương")
        #expect(!noBible.sections.contains { $0.group == .scripture })
        #expect(await store.searchEverything("   ") == .empty)
    }

    @Test("Lập chỉ mục câu: gọi lại cùng bản dịch không ghi lại; nil xoá hết câu")
    func scriptureIndexLifecycle() async throws {
        let dir = try TemporaryDirectory()
        let root = try dir.child("thu-vien")
        let store = try await LibraryStore.open(
            at: root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        let translation = try await SampleBible.open(in: try dir.child("bibles"))
        store.indexScripture(translation)
        await store.waitForIndexing()
        let count = SampleBible.verses().count
        #expect(try await store.index.count(kind: .verse) == count)

        store.indexScripture(translation)
        await store.waitForIndexing()
        #expect(try await store.index.count(kind: .verse) == count)
        // Không làm hỏng chỉ mục thư viện: tìm bài hát vẫn ra, câu không lẫn vào.
        store.save(makeSong(9, title: "Ân điển"))
        await store.waitForIndexing()
        #expect(await store.search("an dien", kinds: [.presentation]).count == 1)

        store.indexScripture(nil)
        await store.waitForIndexing()
        #expect(try await store.index.count(kind: .verse) == 0)
        let result = await store.searchEverything("the gian", translation: translation)
        #expect(result.scriptureSearchedButEmpty)
    }
}
