import Foundation
import Testing

@testable import CoreModel

/// Bài vừa nhập: cả bài một đoạn "Câu 1" sáu trang; thứ tự hát "Mặc định" và "Ngắn" (Câu 1 hai lần).
private func imported() -> Presentation {
    let slides = (1...6).map { Slide(elements: [.text(TextElement(slot: .body, text: "Dòng \($0)"))]) }
    let verse = SlideGroup(label: GroupLabel(kind: .verse, number: 1), slides: slides)
    let main = Arrangement(name: Arrangement.defaultName, groupIDs: [verse.id])
    let twice = Arrangement(name: "Hai lần", groupIDs: [verse.id, verse.id])
    let now = Date(timeIntervalSince1970: 0)
    return Presentation(
        kind: .song, title: "Bài nhập", createdAt: now, modifiedAt: now, song: SongInfo(), groups: [verse],
        arrangements: [main, twice], activeArrangementID: main.id)
}

private func text(_ presentation: Presentation, arrangement: Int) -> [String] {
    let byID = Dictionary(uniqueKeysWithValues: presentation.groups.map { ($0.id, $0) })
    return presentation.arrangements[arrangement].groupIDs.flatMap { byID[$0]?.slides ?? [] }
        .map { $0.primaryText ?? "" }
}

@Suite("Gán nhanh đoạn cho trang")
struct SectionAssignTests {
    @Test("Trang giữa đoạn: tách từ trang đó tới hết đoạn, mọi thứ tự hát giữ đúng lời")
    func splitsFromSlide() {
        var song = imported()
        let before = (0..<2).map { text(song, arrangement: $0) }
        let third = song.groups[0].slides[2].id
        let changed1 = song.assignSection(GroupLabel(kind: .chorus), startingAt: third)
        #expect(changed1)
        #expect(song.groups.map(\.label.displayName) == ["Câu 1", "Điệp khúc"])
        #expect(song.groups.map(\.slides.count) == [2, 4])
        #expect(song.groups[1].color == nil)
        #expect(song.arrangements[1].groupIDs == [song.groups[0].id, song.groups[1].id, song.groups[0].id, song.groups[1].id])
        #expect((0..<2).map { text(song, arrangement: $0) } == before)
    }

    @Test("Trang đầu đoạn: đổi nhãn; chọn lại nhãn đoạn trước thì gộp về")
    func relabelsAndMergesBack() {
        var song = imported()
        let before = text(song, arrangement: 1)
        let fourth = song.groups[0].slides[3].id
        song.assignSection(GroupLabel(kind: .chorus), startingAt: fourth)
        let changed2 = song.assignSection(GroupLabel(kind: .bridge), startingAt: fourth)
        #expect(changed2)
        #expect(song.groups[1].label == GroupLabel(kind: .bridge))
        let changed3 = song.assignSection(GroupLabel(kind: .verse, number: 1), startingAt: fourth)
        #expect(changed3)
        #expect(song.groups.count == 1)
        #expect(song.groups[0].slides.count == 6)
        #expect(song.arrangements[1].groupIDs == [song.groups[0].id, song.groups[0].id])
        #expect(text(song, arrangement: 1) == before)
    }

    @Test("Không gộp khi đoạn sau đứng một mình ở thứ tự hát (gộp sẽ đổi lời hát)")
    func keepsWhenArrangementSeparates() {
        var song = imported()
        let fourth = song.groups[0].slides[3].id
        song.assignSection(GroupLabel(kind: .chorus), startingAt: fourth)
        let chorus = song.groups[1].id
        song.arrangements[0].groupIDs.append(chorus)
        let changed4 = song.assignSection(GroupLabel(kind: .verse, number: 1), startingAt: fourth)
        #expect(changed4)
        #expect(song.groups.count == 2)
        #expect(song.groups[1].label == GroupLabel(kind: .verse, number: 1))
    }

    @Test("Không đổi: nhãn đã đúng, trang không có")
    func unchanged() {
        var song = imported()
        let original = song
        let middle = song.assignSection(GroupLabel(kind: .verse, number: 1), startingAt: song.groups[0].slides[2].id)
        let first = song.assignSection(GroupLabel(kind: .verse, number: 1), startingAt: song.groups[0].slides[0].id)
        let missing = song.assignSection(GroupLabel(kind: .chorus), startingAt: UUID())
        #expect(!middle && !first && !missing)
        #expect(song == original)
    }

    @Test("Danh sách có sẵn: Câu tới số kế, các loại đoạn, bản có số và tên riêng đã có")
    func choices() {
        var song = imported()
        song.assignSection(GroupLabel(kind: .verse, number: 3), startingAt: song.groups[0].slides[2].id)
        song.assignSection(GroupLabel(kind: .chorus, number: 2), startingAt: song.groups[1].slides[1].id)
        song.assignSection(
            GroupLabel(kind: .custom, custom: "Cầu nguyện"), startingAt: song.groups[2].slides[1].id)
        let names = song.sectionChoices.map(\.displayName)
        #expect(
            names == [
                "Câu 1", "Câu 2", "Câu 3", "Câu 4", "Điệp khúc", "Điệp khúc 2", "Tiền điệp khúc", "Cầu nối", "Lặp cuối",
                "Dạo đầu", "Kết", "Cầu nguyện",
            ])
    }
}
