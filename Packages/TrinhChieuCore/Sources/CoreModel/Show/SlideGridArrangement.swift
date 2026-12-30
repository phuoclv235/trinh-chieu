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

/// Cách xếp lưới trang chiếu (Phuoc duyệt 2026-12-30, mẫu `design/slide-section-strip.html`): thẻ cách đều nhau theo
/// hai chiều, đủ số cột, thẳng hàng dọc. Mỗi thẻ là hình 16:9 nguyên vẹn cộng một dải màu đoạn ở đáy (cao `stripHeight`),
/// nên thẻ cao hơn khung chiếu. Dải của thẻ đầu đoạn ghi tên đoạn; đoạn rớt xuống hàng dưới thì thẻ đầu hàng nhắc tên
/// mờ. Tính thuần để test được trên Linux; lưới AppKit chỉ đọc khung.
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

    /// Chữ tên đoạn trên dải đáy của một thẻ.
    public enum StripLabel: Equatable, Sendable {
        /// Chỉ màu và số trang.
        case none
        /// Thẻ đầu đoạn: tên đoạn rõ.
        case name
        /// Thẻ đầu hàng của đoạn bắt đầu từ hàng trên: tên đoạn mờ.
        case continuation
    }

    /// Khung cả thẻ (hình + dải), theo thứ tự chiếu.
    public let cards: [Frame]
    /// Chữ trên dải của từng thẻ, cùng thứ tự với `cards`.
    public let stripLabels: [StripLabel]
    /// Phần hình 16:9 ở trên; dải đáy chiếm phần còn lại của thẻ.
    public let imageHeight: Double
    public let stripHeight: Double
    /// Số thẻ mỗi hàng thật sự dùng (ít hơn `columns` khi khung quá hẹp).
    public let columns: Int
    public let contentHeight: Double

    public init(
        cardCount: Int, sections: [SlideGridSection], width: Double, columns: Int, inset: Double, gap: Double,
        stripHeight: Double, minimumCardWidth: Double = 60
    ) {
        let count = max(0, cardCount)
        let strip = max(0, stripHeight)
        let wanted = max(1, columns)
        let room = max(0, width - inset * 2)
        let cardWidth = max(minimumCardWidth, ((room - gap * Double(wanted - 1)) / Double(wanted)).rounded(.down))
        // Khung hẹp tới mức thẻ chạm bề rộng tối thiểu: bớt cột cho thẻ không tràn lề phải.
        let fits = Int(saturating: ((room + gap) / (cardWidth + gap)).rounded(.down))
        let perRow = max(1, min(wanted, fits))
        let image = (cardWidth * 9 / 16).rounded()
        let cardHeight = image + strip

        var labels = [StripLabel](repeating: .none, count: count)
        for section in sections where section.count > 0 && section.start >= 0 && section.start < count {
            let end = min(count, section.start + section.count)
            labels[section.start] = .name
            for card in (section.start + 1)..<max(section.start + 1, end) where card % perRow == 0 {
                labels[card] = .continuation
            }
        }

        cards = (0..<count).map { index in
            Frame(
                x: inset + Double(index % perRow) * (cardWidth + gap),
                y: inset + Double(index / perRow) * (cardHeight + gap), width: cardWidth, height: cardHeight)
        }
        stripLabels = labels
        imageHeight = image
        self.stripHeight = strip
        self.columns = perRow
        let rows = (count + perRow - 1) / perRow
        contentHeight = count == 0 ? inset * 2 : inset * 2 + Double(rows) * cardHeight + Double(rows - 1) * gap
    }
}

/// Màu dải đoạn trên lưới (Phuoc duyệt 2026-12-30 "tất cả đều khác để đặt ngẫu nhiên cạnh nhau vẫn phân biệt được"):
/// chín màu riêng cho chín loại đoạn. Câu 5 trở đi lặp màu từ Câu 1 (mắt người khó tách chắc chắn hơn chừng chín màu
/// tươi); tên đoạn vẫn in ở thẻ đầu đoạn. Màu cụ thể ở giao diện, lõi chỉ chọn ô màu.
public enum SectionColorSlot: Int, CaseIterable, Sendable {
    case intro
    case verse1
    case verse2
    case verse3
    case verse4
    case prechorus
    case chorus
    case bridge
    case ending

    /// Ô màu của một đoạn; `nil` cho đoạn tên riêng hay trang không thuộc đoạn nào (dải xám).
    public static func slot(kind: GroupLabelKind?, number: Int?) -> SectionColorSlot? {
        switch kind {
        case .verse:
            let verses: [SectionColorSlot] = [.verse1, .verse2, .verse3, .verse4]
            let position = max(0, (number ?? 1) - 1) % verses.count
            return verses[position]
        case .prechorus: return .prechorus
        case .chorus: return .chorus
        case .bridge: return .bridge
        case .intro: return .intro
        case .ending, .tag: return .ending
        case .custom, nil: return nil
        }
    }
}
