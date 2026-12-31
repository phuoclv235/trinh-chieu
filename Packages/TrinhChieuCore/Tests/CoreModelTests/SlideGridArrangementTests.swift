import Foundation
import Testing

@testable import CoreModel

/// Lưới trang chiếu có dải màu đoạn ở đáy thẻ (Phuoc duyệt 2026-12-30): lưới đều, tên đoạn ở thẻ đầu đoạn, nhắc tên
/// khi đoạn rớt hàng, màu riêng cho từng loại đoạn.
@Suite("SlideGridArrangement: xếp thẻ và dải đoạn")
struct SlideGridArrangementTests {
    private static let labels = [
        "Dạo đầu", "Câu 1", "Câu 1", "Điệp khúc", "Điệp khúc", "Điệp khúc", "Câu 2", "Câu 2", "Kết",
    ]

    private func arrange(_ labels: [String], width: Double = 1000, columns: Int = 4) -> SlideGridArrangement {
        SlideGridArrangement(
            cardCount: labels.count, sections: SlideGridSection.runs(labels: labels), width: width,
            columns: columns, inset: 20, gap: 10, stripHeight: 22)
    }

    @Test("Gom nhãn liền nhau thành đoạn, nhãn rỗng không thành đoạn")
    func runs() {
        let runs = SlideGridSection.runs(labels: ["A", "A", "", "", "B", "A"])
        #expect(
            runs == [
                SlideGridSection(start: 0, count: 2), SlideGridSection(start: 4, count: 1),
                SlideGridSection(start: 5, count: 1),
            ])
        #expect(SlideGridSection.runs(labels: []).isEmpty)
    }

    @Test("Lưới đủ cột, thẳng hàng dọc, cách đều 10 điểm hai chiều")
    func uniformGrid() {
        let grid = arrange(Self.labels, columns: 4)
        #expect(grid.columns == 4)
        #expect(grid.cards.prefix(4).allSatisfy { $0.y == 20 })
        #expect(grid.cards[4].x == 20)
        let xs = Set(grid.cards.map(\.x))
        #expect(xs.count == 4)
        for (a, b) in zip(grid.cards.prefix(3), grid.cards.dropFirst().prefix(3)) {
            #expect(b.x - a.maxX == 10)
        }
        #expect(grid.cards[4].y - grid.cards[0].y == grid.cards[0].height + 10)
    }

    @Test("Thẻ = hình 16:9 nguyên vẹn + dải đáy")
    func cardHeight() {
        let grid = arrange(Self.labels)
        let card = grid.cards[0]
        #expect(grid.imageHeight == (card.width * 9 / 16).rounded())
        #expect(card.height == grid.imageHeight + 22)
        #expect(grid.stripHeight == 22)
    }

    @Test("Tên đoạn ở thẻ đầu đoạn; đoạn rớt xuống hàng dưới thì thẻ đầu hàng nhắc tên mờ")
    func stripLabels() {
        // 4 cột: hàng 2 mở đầu bằng thẻ 4 (Điệp khúc thứ hai), hàng 3 bằng thẻ 8 (Kết, đầu đoạn).
        let grid = arrange(Self.labels, columns: 4)
        #expect(
            grid.stripLabels == [
                .name, .name, .none, .name, .continuation, .none, .name, .none, .name,
            ])
    }

    @Test("Thẻ không thuộc đoạn nào không có tên")
    func unlabeled() {
        let grid = arrange(["", "", "", "", ""], columns: 2)
        #expect(grid.stripLabels.allSatisfy { $0 == .none })
    }

    @Test("Không thẻ nào tràn lề phải, kể cả khung hẹp")
    func staysInside() {
        for columns in 1...8 {
            for width in [200.0, 500, 900] {
                let grid = arrange(Self.labels, width: width, columns: columns)
                for frame in grid.cards {
                    #expect(frame.x >= 20)
                    #expect(frame.maxX <= width - 20 + 0.5 || grid.columns == 1)
                }
            }
        }
    }

    @Test("Chiều cao nội dung khớp số hàng")
    func contentHeight() {
        let grid = arrange(Self.labels, columns: 4)
        let last = grid.cards[grid.cards.count - 1]
        #expect(grid.contentHeight == last.y + last.height + 20)
    }

    @Test("Khung quá hẹp hay danh sách rỗng không văng")
    func degenerate() {
        let empty = arrange([])
        #expect(empty.cards.isEmpty)
        #expect(empty.contentHeight == 40)
        let narrow = arrange(Self.labels, width: 50, columns: 8)
        #expect(narrow.cards.count == Self.labels.count)
        #expect(narrow.columns == 1)
        #expect(narrow.contentHeight > 0)
        let odd = SlideGridArrangement(
            cardCount: 3, sections: [SlideGridSection(start: 1, count: 9), SlideGridSection(start: 7, count: 2)],
            width: 600, columns: 0, inset: 0, gap: 0, stripHeight: -4)
        #expect(odd.cards.count == 3)
        #expect(odd.stripHeight == 0)
        #expect(odd.stripLabels == [.none, .name, .continuation])
    }

    @Test("Mỗi loại đoạn một màu; Câu 5 trở đi lặp từ Câu 1; tên riêng không màu")
    func colorSlots() {
        #expect(SectionColorSlot.slot(kind: .intro, number: nil) == .intro)
        #expect(SectionColorSlot.slot(kind: .verse, number: nil) == .verse1)
        #expect(SectionColorSlot.slot(kind: .verse, number: 1) == .verse1)
        #expect(SectionColorSlot.slot(kind: .verse, number: 2) == .verse2)
        #expect(SectionColorSlot.slot(kind: .verse, number: 3) == .verse3)
        #expect(SectionColorSlot.slot(kind: .verse, number: 4) == .verse4)
        #expect(SectionColorSlot.slot(kind: .verse, number: 5) == .verse1)
        #expect(SectionColorSlot.slot(kind: .verse, number: 0) == .verse1)
        #expect(SectionColorSlot.slot(kind: .prechorus, number: nil) == .prechorus)
        #expect(SectionColorSlot.slot(kind: .chorus, number: 2) == .chorus)
        #expect(SectionColorSlot.slot(kind: .bridge, number: nil) == .bridge)
        #expect(SectionColorSlot.slot(kind: .ending, number: nil) == .ending)
        #expect(SectionColorSlot.slot(kind: .tag, number: nil) == .ending)
        #expect(SectionColorSlot.slot(kind: .custom, number: nil) == nil)
        #expect(SectionColorSlot.slot(kind: nil, number: nil) == nil)
        let used = Set(
            [GroupLabelKind.intro, .prechorus, .chorus, .bridge, .ending].compactMap {
                SectionColorSlot.slot(kind: $0, number: nil)
            } + (1...4).compactMap { SectionColorSlot.slot(kind: .verse, number: $0) })
        #expect(used.count == SectionColorSlot.allCases.count)
    }
}
