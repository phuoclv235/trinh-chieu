import ComposeAssistant
import CoreModel
import Foundation
import Importers
import Testing

@Suite("Trợ lý soạn: phần thuần của cửa sổ (trang, sửa trang, áp dụng)")
struct ComposeWorkbenchTests {
    private let bilingualText = """
        [Câu 1]
        Một hai ba
        Bốn năm sáu
        //
        One two three
        Four five six

        [Điệp khúc]
        Bảy tám
        //
        Seven eight
        Nine ten
        """

    @Test("Trang song ngữ tách lời chính, lời dịch; trang lệch dòng cần xem lại")
    func pageGroups() {
        let draft = LyricsComposer.compose(bilingualText)
        let groups = draft.pageGroups(options: LyricsComposeOptions(maxLinesPerSlide: 4))
        #expect(groups.map(\.name) == ["Câu 1", "Điệp khúc"])
        let first = groups[0].pages[0]
        #expect(first.main == "Một hai ba\nBốn năm sáu")
        #expect(first.translation == "One two three\nFour five six")
        #expect(first.reason == nil)
        #expect(first.number == 1)
        let chorus = groups[1].pages[0]
        #expect(chorus.number == 2)
        #expect(chorus.reason == "Tiếng Anh ngắt khác chỗ")
        #expect(draft.reviewCount(options: LyricsComposeOptions(maxLinesPerSlide: 4)) == 1)
        #expect(draft.pageCount == 2)
    }

    @Test("Dòng quá dài có lý do kèm số ký tự")
    func longLineReason() {
        let line = String(repeating: "chữ ", count: 15).trimmingCharacters(in: .whitespaces)
        var options = LyricsComposeOptions(maxLinesPerSlide: 4, maxCharactersPerLine: 36, breakLongLines: false)
        let draft = LyricsComposer.compose("[Kết]\n" + line, options: options)
        options.breakLongLines = true
        let reason = draft.pageGroups(options: options).first?.pages.first?.reason
        #expect(reason == "Dòng quá dài, \(line.count) ký tự")
    }

    @Test("Sửa, tách, gộp trang; cả hai ô rỗng thì bỏ trang")
    func editPages() {
        let draft = LyricsComposer.compose(bilingualText)
        let ref = LyricsDraft.PageRef(section: 0, page: 0)
        let split = draft.splittingPage(ref)
        #expect(split.lyrics.sections[0].slides == ["Một hai ba\n//\nOne two three", "Bốn năm sáu\n//\nFour five six"])
        #expect(split.canMergeWithNext(ref))
        let merged = split.mergingPageWithNext(ref)
        #expect(merged.lyrics.sections[0].slides == draft.lyrics.sections[0].slides)
        #expect(!merged.canMergeWithNext(ref))

        let edited = draft.replacingPage(ref, main: "Mười\n", translation: "Ten")
        #expect(edited.page(ref)?.main == "Mười")
        #expect(edited.page(ref)?.translation == "Ten")
        // Đoạn chỉ còn một trang: không bỏ.
        #expect(draft.replacingPage(ref, main: " ", translation: "") == draft)
        let removed = split.replacingPage(ref, main: "", translation: "")
        #expect(removed.lyrics.sections[0].slides == ["Bốn năm sáu\n//\nFour five six"])
        // Trang không có: giữ nguyên, không sập.
        let missing = LyricsDraft.PageRef(section: 9, page: 9)
        #expect(draft.splittingPage(missing) == draft)
        #expect(draft.mergingPageWithNext(missing) == draft)
        #expect(draft.replacingPage(missing, main: "a", translation: "b") == draft)
        #expect(draft.page(missing) == nil)
    }

    @Test("K12: tách trang có lời dịch nhiều dòng hơn lời chính: trang mới vẫn là lời dịch")
    func splitKeepsTranslationRole() {
        let draft = LyricsComposer.compose("Một hai ba\n//\nOne two\nThree four")
        let ref = LyricsDraft.PageRef(section: 0, page: 0)
        let split = draft.splittingPage(ref)
        let second = LyricsDraft.PageRef(section: 0, page: 1)
        #expect(split.page(second)?.main == "")
        #expect(split.page(second)?.translation == "Three four")
    }

    @Test("Hai ô dán thành một văn bản song ngữ cả bài")
    func twoBoxes() {
        let text = ComposeSourceText.twoBoxes(
            vietnamese: "[Câu 1]\nMột hai\n\n[Điệp khúc]\nBa bốn", english: "[Verse 1]\nOne two\n\n[Chorus]\nThree four"
        )
        let draft = LyricsComposer.compose(text)
        #expect(draft.isBilingual)
        #expect(pages(draft) == [["Một hai\n//\nOne two"], ["Ba bốn\n//\nThree four"]])
        #expect(ComposeSourceText.twoBoxes(vietnamese: "Một", english: "  \n") == "Một")
        #expect(ComposeSourceText.twoBoxes(vietnamese: "", english: "One") == "One")
    }

    @Test("Một ô lẫn hai thứ tiếng: tách lời Anh cuối mỗi khối")
    func separatingLanguages() {
        let mixed = "Câu 1\nNgài là Đấng chăn giữ tôi\nTôi chẳng thiếu thốn gì\nYou are my shepherd\nI shall not want"
        let result = ComposeSourceText.separatingLanguages(mixed)
        #expect(result.changed)
        #expect(
            result.text
                == "Câu 1\nNgài là Đấng chăn giữ tôi\nTôi chẳng thiếu thốn gì\n//\nYou are my shepherd\nI shall not want"
        )
        // Đã có dòng "//" hoặc chỉ một thứ tiếng: giữ nguyên.
        #expect(!ComposeSourceText.separatingLanguages("Một\n//\nOne").changed)
        #expect(!ComposeSourceText.separatingLanguages("Ngài là Đấng chăn giữ tôi\nTôi chẳng thiếu").changed)
        #expect(!ComposeSourceText.separatingLanguages("").changed)
    }

    @Test("Áp dụng: thứ tự gợi ý, tên bài, giữ thông tin bài khi bản nháp không có")
    func apply() {
        let draft = LyricsComposer.compose("[Câu 1]\nMột\n\n[Điệp khúc]\nHai\n\n[Câu 2]\nBa")
        #expect(draft.suggestedOrder == [0, 1, 2, 1])
        #expect(draft.orderNames(suggested: true) == ["Câu 1", "Điệp khúc", "Câu 2", "Điệp khúc"])
        #expect(draft.orderNames(suggested: false) == ["Câu 1", "Điệp khúc", "Câu 2"])
        let song = ComposeApply.makePresentation(
            draft, title: " Bài mới ", useSuggestedOrder: true, fallbackTitle: "Bài hát mới",
            now: Date(timeIntervalSince1970: 0))
        #expect(song.title == "Bài mới")
        #expect(song.orderedGroups().map { LyricsText.labelName($0.label) } == draft.orderNames(suggested: true))

        var existing = LyricsComposer.compose("Số: 12\nTác giả: A\n\n[Câu 1]\nCũ").lyrics.makePresentation(
            fallbackTitle: "Bài cũ")
        existing.song?.key = "G"
        let merged = ComposeApply.merge(draft, into: existing, title: nil, useSuggestedOrder: false)
        #expect(merged.title == "Bài cũ")
        #expect(merged.song?.number == "12")
        #expect(merged.song?.authors == ["A"])
        #expect(merged.song?.key == "G")
        #expect(merged.groups.first?.id == existing.groups.first?.id)
        #expect(merged.groups.map { LyricsText.labelName($0.label) } == ["Câu 1", "Điệp khúc", "Câu 2"])
    }

    @Test("Thời hạn: việc xong trước hạn trả kết quả, quá hạn trả nil")
    func deadline() async {
        let quick = await ComposeDeadline.run(seconds: 5) { 42 }
        #expect(quick == 42)
        let slow = await ComposeDeadline.run(seconds: 0.1) { () -> Int in
            Thread.sleep(forTimeInterval: 3)
            return 1
        }
        #expect(slow == nil)
    }
}

@Suite("Trợ lý soạn: chương trình trước khi Áp dụng")
struct PlanApplyTests {
    @Test("Bài đã khớp mà không còn trong thư viện thành ghi chú Chưa khớp")
    func missingSongs() {
        let catalog = SongCatalog(entries: testEntries)
        let draft = PlanComposer.compose(
            "9:00 TC 12", catalog: catalog, bounds: nil, options: PlanComposeOptions(today: "2026-12-10"))
        #expect(draft.rows.first?.status == .matched)
        let kept = draft.droppingMissingSongs(existing: Set(testEntries.map(\.id)))
        #expect(kept == draft)
        let dropped = draft.droppingMissingSongs(existing: [])
        #expect(dropped.rows.first?.status == .unmatched)
        guard case .note(let note)? = dropped.makeItems().first else {
            Issue.record("Cần một ghi chú")
            return
        }
        #expect(note.text.hasPrefix("Chưa khớp: "))
    }
}
