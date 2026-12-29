import Foundation
import Testing

@testable import CoreModel

/// Lưới trang chiếu kiểu bàn pad (Phuoc duyệt 2026-12-29): nút đoạn, đoạn rớt hàng, khoảng cách đều.
@Suite("SlideGridArrangement: xếp thẻ và nút đoạn")
struct SlideGridArrangementTests {
    private static let labels = [
        "Dạo đầu", "Câu 1", "Câu 1", "Điệp khúc", "Điệp khúc", "Điệp khúc", "Câu 2", "Câu 2", "Kết",
    ]

    private func arrange(_ labels: [String], width: Double = 1000, columns: Int = 4) -> SlideGridArrangement {
        SlideGridArrangement(
            cardCount: labels.count, sections: SlideGridSection.runs(labels: labels), width: width,
            columns: columns, inset: 20, gap: 10, markerWidth: 30)
    }

    @Test("Gom thẻ liền nhau cùng nhãn thành đoạn, bỏ nhãn rỗng")
    func runs() {
        let runs = SlideGridSection.runs(labels: ["A", "A", "", "", "B", "A"])
        #expect(
            runs == [
                SlideGridSection(start: 0, count: 2), SlideGridSection(start: 4, count: 1),
                SlideGridSection(start: 5, count: 1),
            ])
        #expect(SlideGridSection.runs(labels: []).isEmpty)
    }

    @Test("Mỗi đoạn có một nút ở đầu, nút nằm ngay trước thẻ đầu đoạn và cao bằng thẻ")
    func markerBeforeFirstCard() {
        let grid = arrange(Self.labels)
        let starts = grid.markers.filter { !$0.isContinuation }
        #expect(starts.map(\.section) == [0, 1, 2, 3, 4])
        let sections = SlideGridSection.runs(labels: Self.labels)
        for marker in starts {
            let card = grid.cards[sections[marker.section].start]
            #expect(marker.frame.y == card.y)
            #expect(marker.frame.height == card.height)
            #expect(marker.frame.maxX + 10 == card.x)
        }
    }

    @Test("Không thẻ, nút nào tràn ra ngoài lề phải, không chồng lên nhau")
    func staysInside() {
        for columns in 3...8 {
            let grid = arrange(Self.labels, width: 900, columns: columns)
            let frames = grid.cards + grid.markers.map(\.frame)
            for frame in frames {
                #expect(frame.x >= 20)
                #expect(frame.maxX <= 900 - 20 + 0.5)
            }
            for (i, a) in frames.enumerated() {
                for b in frames[(i + 1)...] where a.y == b.y {
                    #expect(a.maxX <= b.x || b.maxX <= a.x)
                }
            }
        }
    }

    @Test("Đoạn rớt xuống hàng dưới thì hàng mới mở đầu bằng nút tiếp nối")
    func continuation() {
        let grid = arrange(Self.labels, width: 1000, columns: 3)
        let sections = SlideGridSection.runs(labels: Self.labels)
        for (index, card) in grid.cards.enumerated() where card.x == 20 {
            // Thẻ đứng sát lề trái chỉ khi hàng không có nút đoạn, mà mọi thẻ ở đây đều thuộc đoạn.
            Issue.record("Thẻ \(index) không có nút đoạn ở đầu hàng")
        }
        let rowStarts = Set(grid.cards.map(\.y))
        for y in rowStarts {
            let first = grid.markers.filter { $0.frame.y == y }.min { $0.frame.x < $1.frame.x }
            #expect(first?.frame.x == 20)
        }
        let continuations = grid.markers.filter(\.isContinuation)
        #expect(!continuations.isEmpty)
        for marker in continuations {
            let section = sections[marker.section]
            let next = grid.cards.firstIndex { $0.y == marker.frame.y && $0.x == marker.frame.maxX + 10 }
            #expect(next.map { $0 > section.start && $0 < section.start + section.count } == true)
        }
    }

    @Test("Khoảng cách giữa các ô đều nhau theo cả hai chiều")
    func equalGaps() {
        let grid = arrange(Self.labels)
        let rows = Array(Set(grid.cards.map(\.y))).sorted()
        #expect(rows.count >= 2)
        let height = grid.cards[0].height
        for (a, b) in zip(rows, rows.dropFirst()) {
            #expect(b - a == height + 10)
        }
        let frames = (grid.cards + grid.markers.map(\.frame)).filter { $0.y == rows[0] }.sorted { $0.x < $1.x }
        for (a, b) in zip(frames, frames.dropFirst()) {
            #expect(b.x - a.maxX == 10)
        }
    }

    @Test("Không có đoạn: lưới thường đủ số cột, không chừa chỗ nút")
    func noSections() {
        let grid = SlideGridArrangement(
            cardCount: 10, sections: [], width: 1000, columns: 5, inset: 20, gap: 10, markerWidth: 30)
        #expect(grid.markers.isEmpty)
        #expect(grid.cards.prefix(5).allSatisfy { $0.y == 20 })
        #expect(grid.cards[5].y > 20)
        #expect(grid.cards[5].x == 20)
        #expect(grid.cards[0].height == (grid.cards[0].width * 9 / 16).rounded())
    }

    @Test("Khung quá hẹp hay danh sách rỗng không văng")
    func degenerate() {
        let empty = arrange([])
        #expect(empty.cards.isEmpty)
        #expect(empty.contentHeight == 40)
        let narrow = arrange(Self.labels, width: 50, columns: 8)
        #expect(narrow.cards.count == Self.labels.count)
        #expect(narrow.contentHeight > 0)
        let odd = SlideGridArrangement(
            cardCount: 3, sections: [SlideGridSection(start: 1, count: 9)], width: 600, columns: 0, inset: 0,
            gap: 0, markerWidth: 30)
        #expect(odd.cards.count == 3)
    }
}
