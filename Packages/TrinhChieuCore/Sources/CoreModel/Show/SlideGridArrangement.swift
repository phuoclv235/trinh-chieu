import Foundation

/// Một đoạn của lưới trang chiếu: các thẻ liền nhau cùng nhãn đoạn ("Câu 1", "Điệp khúc").
public struct SlideGridSection: Equatable, Sendable {
    /// Thẻ đầu đoạn (vị trí trong chuỗi).
    public let start: Int
    public let count: Int

    public init(start: Int, count: Int) {
        self.start = start
        self.count = count
    }

    /// Gom các thẻ liền nhau cùng nhãn thành đoạn. Nhãn rỗng là thẻ không thuộc đoạn nào (không có nút đoạn).
    public static func runs(labels: [String]) -> [SlideGridSection] {
        var sections: [SlideGridSection] = []
        var index = 0
        while index < labels.count {
            let label = labels[index]
            var end = index + 1
            while end < labels.count, labels[end] == label { end += 1 }
            if !label.isEmpty {
                sections.append(SlideGridSection(start: index, count: end - index))
            }
            index = end
        }
        return sections
    }
}

/// Cách xếp lưới trang chiếu kiểu bàn pad (Phuoc duyệt 2026-12-29, mẫu `design/slide-pads.html`): thẻ 16:9 cách đều
/// nhau theo hai chiều; đầu mỗi đoạn có một nút dẹp cùng chiều cao; đoạn rớt xuống hàng dưới thì hàng mới mở đầu bằng
/// nút dẹp tiếp nối. Tính thuần để test được trên Linux; lưới AppKit chỉ đọc khung.
public struct SlideGridArrangement: Equatable, Sendable {
    public struct Frame: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var maxX: Double { x + width }
    }

    /// Nút dẹp đánh dấu đoạn.
    public struct Marker: Equatable, Sendable {
        /// Vị trí trong `sections`.
        public let section: Int
        /// Nút ở đầu hàng của đoạn đã bắt đầu từ hàng trên.
        public let isContinuation: Bool
        public let frame: Frame
    }

    /// Khung của từng thẻ, theo thứ tự chiếu.
    public let cards: [Frame]
    public let markers: [Marker]
    public let contentHeight: Double

    public init(
        cardCount: Int, sections: [SlideGridSection], width: Double, columns: Int, inset: Double, gap: Double,
        markerWidth: Double, minimumCardWidth: Double = 60
    ) {
        let count = max(0, cardCount)
        var sectionOf = [Int?](repeating: nil, count: count)
        var starts = Set<Int>()
        for (number, section) in sections.enumerated() where section.count > 0 && section.start >= 0 {
            starts.insert(section.start)
            for card in section.start..<min(count, section.start + section.count) {
                sectionOf[card] = number
            }
        }
        let columnCount = Double(max(1, columns))
        let reserve = sections.isEmpty ? 0 : markerWidth + gap
        let available = width - inset * 2 - reserve - gap * (columnCount - 1)
        let cardWidth = max(minimumCardWidth, (available / columnCount).rounded(.down))
        let cardHeight = (cardWidth * 9 / 16).rounded()
        let rightEdge = width - inset + 0.5

        var cards: [Frame] = []
        cards.reserveCapacity(count)
        var markers: [Marker] = []
        var x = inset
        var y = inset
        func newRow() {
            x = inset
            y += cardHeight + gap
        }
        func placeMarker(_ section: Int, continuation: Bool) {
            markers.append(
                Marker(
                    section: section, isContinuation: continuation,
                    frame: Frame(x: x, y: y, width: markerWidth, height: cardHeight)))
            x += markerWidth + gap
        }
        for card in 0..<count {
            if let section = sectionOf[card], starts.contains(card) {
                if x > inset, x + markerWidth + gap + cardWidth > rightEdge { newRow() }
                placeMarker(section, continuation: false)
            } else if x > inset, x + cardWidth > rightEdge {
                newRow()
                if let section = sectionOf[card] { placeMarker(section, continuation: true) }
            }
            cards.append(Frame(x: x, y: y, width: cardWidth, height: cardHeight))
            x += cardWidth + gap
        }
        self.cards = cards
        self.markers = markers
        contentHeight = count == 0 ? inset * 2 : y + cardHeight + inset
    }
}
