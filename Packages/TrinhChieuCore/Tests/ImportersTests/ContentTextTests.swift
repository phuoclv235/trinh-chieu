import CoreModel
import Foundation
import Testing

@testable import Importers

/// Ô Soạn nhanh của kệ Nội dung (T1.26 mục 4.2b): chữ ↔ trang.
@Suite("ContentText")
struct ContentTextTests {
    let sample = """
        # Chào mừng bạn
        đến với buổi nhóm Chúa Nhật

        # Nhóm cầu nguyện
        Thứ Tư · 19:00 · phòng 2
        """

    func shapes(_ presentation: Presentation) -> [[ContentText.Page]] {
        presentation.groups.map { $0.slides.map(ContentText.page(of:)) }
    }

    @Test func parsesTitlesBodiesAndPages() {
        let sections = ContentText.parse(sample)
        #expect(sections.count == 1)
        #expect(sections[0].name == nil)
        #expect(
            sections[0].pages == [
                .init(title: ["Chào mừng bạn"], body: ["đến với buổi nhóm Chúa Nhật"]),
                .init(title: ["Nhóm cầu nguyện"], body: ["Thứ Tư · 19:00 · phòng 2"]),
            ])
    }

    @Test func titleAfterBodyStartsNewPage() {
        let sections = ContentText.parse("# A\nmột\n# B\nhai")
        #expect(sections[0].pages.count == 2)
        #expect(sections[0].pages[1] == .init(title: ["B"], body: ["hai"]))
    }

    @Test func sectionsByBracketName() {
        let sections = ContentText.parse("[Thông báo]\n# A\n\n[Mục vụ]\n# B\nb")
        #expect(sections.map(\.name) == ["Thông báo", "Mục vụ"])
        #expect(sections[1].pages == [.init(title: ["B"], body: ["b"])])
    }

    @Test func emptyTextIsOneEmptySection() {
        let sections = ContentText.parse("  \n\n")
        #expect(sections == [.init(name: nil, pages: [])])
    }

    @Test func mergeIntoNewContentFillsFirstSlideThenAdds() {
        let blank = Presentation.newContent(category: .announcement, title: "Thông báo", now: fixedDate)
        let merged = ContentText.merge(sample, into: blank)
        #expect(merged.groups.count == 1)
        #expect(merged.groups[0].slides.count == 2)
        #expect(merged.groups[0].slides[0].id == blank.groups[0].slides[0].id)
        #expect(shapes(merged)[0] == ContentText.parse(sample)[0].pages)
        #expect(merged.category == .announcement)
    }

    @Test func roundTripIsIdentity() {
        let blank = Presentation.newContent(category: .sermon, title: "Bài giảng", now: fixedDate)
        let filled = ContentText.merge("[Mở đầu]\n# A\na\n\n[Chính]\n# B\nb1\nb2\n\n# C", into: blank)
        let text = ContentText.render(filled)
        #expect(text.contains("[Mở đầu]"))
        #expect(ContentText.merge(text, into: filled) == filled)
    }

    @Test func singleUnnamedGroupHasNoLabelLine() {
        let blank = Presentation.newContent(category: .announcement, now: fixedDate)
        let filled = ContentText.merge(sample, into: blank)
        let text = ContentText.render(filled)
        #expect(!text.contains("["))
        #expect(text == sample + "\n")
    }

    @Test func editingKeepsSlideIDsAndRemovesExtraPages() {
        let blank = Presentation.newContent(category: .announcement, now: fixedDate)
        let filled = ContentText.merge(sample, into: blank)
        let edited = ContentText.merge("# Chào mừng bạn\nđến với buổi nhóm", into: filled)
        #expect(edited.groups[0].slides.count == 1)
        #expect(edited.groups[0].slides[0].id == filled.groups[0].slides[0].id)
        #expect(ContentText.page(of: edited.groups[0].slides[0]).body == ["đến với buổi nhóm"])
    }

    @Test func mediaOnlySlidesStay() {
        var deck = ContentText.merge(sample, into: Presentation.newContent(category: .talk, now: fixedDate))
        let shape = ShapeElement(frame: PixelRect(x: 0, y: 0, width: 10, height: 10), fill: .white)
        let mediaSlide = Slide(elements: [.shape(shape)])
        deck.groups[0].slides.insert(mediaSlide, at: 1)
        let text = ContentText.render(deck)
        #expect(ContentText.merge(text, into: deck) == deck)
        let edited = ContentText.merge("# Một\n\n# Hai\n\n# Ba", into: deck)
        #expect(edited.groups[0].slides.count == 4)
        #expect(edited.groups[0].slides[1] == mediaSlide)
        #expect(edited.groups[0].slides.map { ContentText.page(of: $0).title.first ?? "" } == ["Một", "", "Hai", "Ba"])
    }

    @Test func newSectionGoesToDefaultArrangementAndRemovedSectionLeaves() {
        var deck = ContentText.merge(
            "[A]\n# a\n\n[B]\n# b", into: Presentation.newContent(category: nil, now: fixedDate))
        let arrangement = Arrangement(name: "Mặc định", groupIDs: deck.groups.map(\.id))
        deck.arrangements = [arrangement]
        deck.activeArrangementID = arrangement.id
        let edited = ContentText.merge("[B]\n# b\n\n[C]\n# c", into: deck)
        #expect(edited.groups.map { LyricsText.labelName($0.label) } == ["B", "C"])
        #expect(edited.groups[0].id == deck.groups[1].id)
        #expect(edited.arrangements[0].groupIDs == edited.groups.map(\.id))
    }

    @Test func bodyGoesToFirstUnslottedTextWhenNoBodySlot() {
        let slide = Slide(elements: [.text(TextElement(text: "cũ"))])
        let group = SlideGroup(label: GroupLabel(kind: .custom), slides: [slide])
        let deck = Presentation(
            kind: .generic, title: "T", createdAt: fixedDate, modifiedAt: fixedDate, groups: [group])
        let edited = ContentText.merge("mới", into: deck)
        #expect(edited.groups[0].slides[0].elements.count == 1)
        #expect(ContentText.page(of: edited.groups[0].slides[0]).body == ["mới"])
    }
}
