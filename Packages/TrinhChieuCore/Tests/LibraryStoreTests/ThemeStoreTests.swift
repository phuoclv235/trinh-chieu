import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// Thêm, sửa, xoá Mẫu trình bày (Phuoc 2026-12-20, mẫu `design/theme-edit.html`) và Mẫu chữ khi chiếu.
@Suite("LibraryStore: mẫu trình bày, Mẫu chữ khi chiếu")
@MainActor
struct ThemeStoreTests {
    static func fixture(_ dir: borrowing TemporaryDirectory) async throws -> ShowLibraryFixture {
        try await ShowLibraryFixture.make(
            root: try dir.child("thu-vien"), scratch: try dir.child("nguon"), bibles: try dir.child("kinh-thanh"))
    }

    @Test("Nhân bản: mã mới, tên '(bản sao)', trùng thì thêm số; đổi tên trùng thêm số, rỗng bỏ qua")
    func duplicateAndRename() async throws {
        let dir = try TemporaryDirectory()
        let fixture = try await Self.fixture(dir)
        let store = fixture.store
        let copy = try #require(store.duplicateTheme(DefaultThemes.lyricsCenterID))
        #expect(copy.id != DefaultThemes.lyricsCenterID)
        #expect(copy.name == "Lời bài hát giữa màn (bản sao)")
        #expect(copy.slots == store.themes[DefaultThemes.lyricsCenterID]?.slots)
        let second = try #require(store.duplicateTheme(DefaultThemes.lyricsCenterID))
        #expect(second.name == "Lời bài hát giữa màn (bản sao) 2")
        #expect(store.renameTheme(second.id, to: "  Kinh Thánh  "))
        #expect(store.themes[second.id]?.name == "Kinh Thánh 2")
        #expect(!store.renameTheme(second.id, to: "   "))
        #expect(store.themes[second.id]?.name == "Kinh Thánh 2")
        #expect(store.duplicateTheme(fixedID(999)) == nil)
        #expect(!store.isBuiltInTheme(copy.id))
        #expect(store.isBuiltInTheme(DefaultThemes.scriptureID))
        await store.close()
    }

    @Test("Trả về bản dựng sẵn giữ tên đang đặt; mẫu tự tạo thì không")
    func resetBuiltIn() async throws {
        let dir = try TemporaryDirectory()
        let fixture = try await Self.fixture(dir)
        let store = fixture.store
        var theme = try #require(store.themes[DefaultThemes.lyricsLowerThirdID])
        let original = theme
        theme.name = "Lời Chúa Nhật"
        theme.lyrics.maxLinesPerSlide = 4
        store.save(theme)
        #expect(store.resetBuiltInTheme(theme.id))
        #expect(store.themes[theme.id]?.lyrics == original.lyrics)
        #expect(store.themes[theme.id]?.name == "Lời Chúa Nhật")
        let copy = try #require(store.duplicateTheme(theme.id))
        #expect(!store.resetBuiltInTheme(copy.id))
        await store.close()
    }

    @Test("Đếm chỗ dùng: chọn thẳng, theo mặc định, mục chương trình")
    func usage() async throws {
        let dir = try TemporaryDirectory()
        let fixture = try await Self.fixture(dir)
        let store = fixture.store
        let defaultID = try #require(store.info.defaultThemeID)
        let videoUsage = store.themeUsage(fixture.videoTheme.id)
        #expect(videoUsage.presentations == 1)
        #expect(videoUsage.byDefault == 0)
        let defaultUsage = store.themeUsage(defaultID)
        #expect(defaultUsage.byDefault == store.presentations.values.filter { $0.themeID == nil }.count)
        var plan = fixture.plan
        plan.items[0] = LibraryStore.withTheme(plan.items[0], fixture.videoTheme.id)
        store.save(plan)
        #expect(store.themeUsage(fixture.videoTheme.id).planItems == 1)
        await store.close()
    }

    @Test("Xoá: bài và mục chương trình chuyển sang mẫu thay; Hoàn tác lấy lại cả mẫu lẫn mẫu cũ")
    func trashAndRestore() async throws {
        let dir = try TemporaryDirectory()
        let fixture = try await Self.fixture(dir)
        let store = fixture.store
        let themeID = fixture.videoTheme.id
        var plan = fixture.plan
        plan.items[0] = LibraryStore.withTheme(plan.items[0], themeID)
        store.save(plan)

        let removal = try store.trashTheme(themeID, replacement: DefaultThemes.lyricsLowerThirdID)
        #expect(store.themes[themeID] == nil)
        #expect(removal.presentationIDs == [fixture.videoSong.id])
        #expect(store.presentations[fixture.videoSong.id]?.themeID == DefaultThemes.lyricsLowerThirdID)
        #expect(LibraryStore.themeID(of: store.plans[plan.id]!.items[0]) == DefaultThemes.lyricsLowerThirdID)

        try store.restoreTheme(removal)
        #expect(store.themes[themeID] != nil)
        #expect(store.presentations[fixture.videoSong.id]?.themeID == themeID)
        #expect(LibraryStore.themeID(of: store.plans[plan.id]!.items[0]) == themeID)
        await store.close()
    }

    @Test("Dò lỗi T23: đổi bài và mục sang mẫu khác sau khi xoá thì Hoàn tác giữ lựa chọn mới")
    func restoreKeepsLaterChoice() async throws {
        let dir = try TemporaryDirectory()
        let fixture = try await Self.fixture(dir)
        let store = fixture.store
        let themeID = fixture.videoTheme.id
        var plan = fixture.plan
        plan.items[0] = LibraryStore.withTheme(plan.items[0], themeID)
        store.save(plan)
        let removal = try store.trashTheme(themeID, replacement: DefaultThemes.lyricsLowerThirdID)
        var song = try #require(store.presentations[fixture.videoSong.id])
        song.themeID = DefaultThemes.scriptureID
        store.save(song)
        var edited = try #require(store.plans[plan.id])
        edited.items[0] = LibraryStore.withTheme(edited.items[0], DefaultThemes.scriptureID)
        store.save(edited)

        try store.restoreTheme(removal)
        #expect(store.themes[themeID] != nil)
        #expect(store.presentations[fixture.videoSong.id]?.themeID == DefaultThemes.scriptureID)
        #expect(LibraryStore.themeID(of: store.plans[plan.id]!.items[0]) == DefaultThemes.scriptureID)
        await store.close()
    }

    @Test("Xoá vào mặc định thư viện (thay bằng nil); mẫu mặc định và mẫu cuối cùng không xoá được")
    func trashRules() async throws {
        let dir = try TemporaryDirectory()
        let fixture = try await Self.fixture(dir)
        let store = fixture.store
        let defaultID = try #require(store.info.defaultThemeID)
        #expect(throws: LibraryStoreError.themeIsDefault(defaultID)) {
            try store.trashTheme(defaultID, replacement: nil)
        }
        #expect(throws: LibraryStoreError.documentNotFound(fixedID(999))) {
            try store.trashTheme(fixedID(999), replacement: nil)
        }
        _ = try store.trashTheme(fixture.videoTheme.id, replacement: nil)
        #expect(store.presentations[fixture.videoSong.id]?.themeID == nil)
        // Xoá hết mẫu không phải mặc định, còn lại mẫu mặc định không xoá được dù chỉ còn một.
        try await store.setDefaultThemes(presentation: defaultID, scripture: defaultID)
        for id in store.themes.keys where id != defaultID {
            _ = try store.trashTheme(id, replacement: defaultID)
        }
        #expect(store.themes.count == 1)
        try await store.setDefaultThemes(presentation: nil, scripture: nil)
        #expect(throws: LibraryStoreError.lastTheme) {
            try store.trashTheme(defaultID, replacement: nil)
        }
        await store.close()
    }

    @Test("Mẫu chữ khi chiếu: đổi kiểu ô lời chính của mọi bài, không sửa thư viện; Kinh Thánh theo công tắc")
    func liveTextStyle() async throws {
        let dir = try TemporaryDirectory()
        let fixture = try await Self.fixture(dir)
        let provider = fixture.provider
        let songSource = LiveSource.presentation(id: fixture.song.id, arrangementID: nil)
        let before = try #require(provider.sequence(for: songSource))
        var style = provider.theme(before.themeID).slots.body.style
        style.fontSize = 96
        style.color = RGBA(red: 255, green: 230, blue: 50, alpha: 255)

        provider.liveTextStyle = LiveTextStyle(style: style, lyrics: true, scripture: false)
        let after = try #require(provider.sequence(for: songSource))
        for entry in after.slides {
            for case .text(let text) in entry.slide.elements where text.slot == .body {
                #expect(text.resolvedStyle(in: provider.theme(after.themeID)) == style)
            }
        }
        #expect(fixture.store.presentations[fixture.song.id] == fixture.song)
        // Bài có mẫu khác cũng ra cùng kiểu chữ.
        let video = try #require(provider.sequence(for: .presentation(id: fixture.videoSong.id, arrangementID: nil)))
        for entry in video.slides {
            for case .text(let text) in entry.slide.elements where text.slot == .body {
                #expect(text.resolvedStyle(in: provider.theme(video.themeID)).fontSize == 96)
            }
        }
        // Kinh Thánh không đổi khi công tắc Kinh Thánh tắt.
        let scriptureBefore = provider.sequence(for: fixture.item(203))
        provider.liveTextStyle = LiveTextStyle(style: style, lyrics: true, scripture: true)
        let scriptureAfter = provider.sequence(for: fixture.item(203))
        if let scriptureAfter, scriptureAfter.slides.contains(where: { $0.slide.elements.contains(where: Self.isBody) })
        {
            #expect(scriptureAfter != scriptureBefore)
        }
        // Về "Theo từng bài".
        provider.liveTextStyle = nil
        #expect(provider.sequence(for: songSource) == before)
        await fixture.store.close()
    }

    static func isBody(_ element: Element) -> Bool {
        if case .text(let text) = element { return text.slot == .body }
        return false
    }
}
