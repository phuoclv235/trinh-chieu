import Foundation

/// Chế độ của cửa sổ Soạn thảo (T1.32, Phuoc chọn 2026-12-30): mỗi lúc một việc, ba vùng.
public enum EditorMode: String, Sendable, Hashable, CaseIterable {
    /// Gõ, dán, chia trang, xếp thứ tự hát: Thư viện, cột lời, lưới trang.
    case lyrics
    /// Kiểu chữ, vị trí, nền, hành động của trang: cột Trang, khung vẽ, Thuộc tính.
    case design

    /// Chế độ kia (`⌥⌘T`).
    public var toggled: EditorMode { self == .lyrics ? .design : .lyrics }
}

/// Phép tính bố cục của cửa sổ Soạn thảo. Bề rộng tính bằng điểm; bề rộng đã lưu bằng 0 là chưa kéo.
public enum EditorLayout {
    // MARK: Chế độ

    /// Bài hát mở ở Lời, bộ Nội dung mở ở Thiết kế.
    public static func defaultMode(kind: PresentationKind) -> EditorMode {
        kind == .song ? .lyrics : .design
    }

    /// Chế độ khi mở một bộ. `stored` là giá trị đã nhớ cho loại đó (trống hay lạ thì bỏ qua); `migratingQuickWide` là
    /// cửa sổ cũ đang "Phóng to ô soạn", nay coi như đang ở Lời.
    public static func mode(stored: String?, kind: PresentationKind, migratingQuickWide: Bool = false) -> EditorMode {
        if let mode = stored.flatMap(EditorMode.init(rawValue:)) { return mode }
        return migratingQuickWide ? .lyrics : defaultMode(kind: kind)
    }

    // MARK: Khung hai bên

    /// Khung Thư viện và Thuộc tính đang mở hay gập; mỗi chế độ nhớ riêng.
    public struct PaneVisibility: Sendable, Hashable {
        public var library: Bool
        public var inspector: Bool

        public init(library: Bool, inspector: Bool) {
            self.library = library
            self.inspector = inspector
        }

        /// Lời: Thư viện mở, Thuộc tính gập. Thiết kế: ngược lại.
        public static func standard(for mode: EditorMode) -> PaneVisibility {
            PaneVisibility(library: mode == .lyrics, inspector: mode == .design)
        }
    }

    /// Thư viện có tự hiện khi vào Soạn thảo. Cửa sổ hẹp thì Thư viện là ngăn trượt đè lên vùng bên cạnh, nên chỉ tự
    /// hiện khi chưa mở bài nào.
    public static func showsLibraryOnEntry(mode: EditorMode, isDrawer: Bool, hasDocument: Bool) -> Bool {
        guard hasDocument else { return true }
        return !isDrawer && PaneVisibility.standard(for: mode).library
    }

    // MARK: Chế độ Lời

    public static let lyricsColumnRange: ClosedRange<Double> = 380...640
    static let lyricsColumnShare = 0.38

    /// Bề rộng cột lời: 38% phần còn lại (`available`: cửa sổ trừ Thư viện, Thuộc tính), kẹp 380…640. Lưới trang luôn
    /// còn chỗ cho một thẻ, trừ khi cột lời đã ở mức hẹp nhất.
    public static func lyricsColumnWidth(available: Double, stored: Double = 0) -> Double {
        let wanted = stored.isFinite && stored > 0 ? stored : available * lyricsColumnShare
        let limit = min(lyricsColumnRange.upperBound, available - gridMinimumCard - 2 * gridMargin)
        return max(min(wanted, limit), lyricsColumnRange.lowerBound).rounded()
    }

    /// Bề rộng thẻ tối thiểu khi người dùng chưa chọn cỡ slide.
    public static let gridMinimumCard: Double = 176
    public static let gridSpacing: Double = 10
    public static let gridMargin: Double = 16
    /// Thẻ nhỏ nhất ở nấc nhỏ nhất của thanh kéo cỡ slide.
    static let gridSmallestCard: Double = 112
    /// Lưới còn xếp được hai thẻ rộng chừng này thì nấc lớn nhất là hai cột, hẹp hơn thì là một cột.
    static let gridLargePair: Double = 240

    private static func columns(inner: Double, card: Double) -> Int {
        guard inner.isFinite, inner > card else { return 1 }
        return max(1, Int((inner + gridSpacing) / (card + gridSpacing)))
    }

    /// Các số cột thanh kéo cỡ slide đi qua trên lưới rộng `width` (gồm lề): mỗi nấc thêm hay bớt đúng một cột.
    public static func gridColumnRange(width: Double) -> ClosedRange<Int> {
        let inner = width - 2 * gridMargin
        let most = columns(inner: inner, card: gridSmallestCard)
        return min(most, columns(inner: inner, card: gridLargePair) >= 2 ? 2 : 1)...most
    }

    /// Số cột thẻ của lưới trang rộng `width` (gồm lề hai bên); luôn ít nhất một. `card` là bề rộng thẻ người dùng đã
    /// chọn (0 hay lạ là chưa chọn), nên kéo rộng cửa sổ thì thêm cột chứ slide giữ cỡ.
    public static func gridColumns(width: Double, card: Double = 0) -> Int {
        let wanted = card.isFinite && card > 0 ? card : gridMinimumCard
        let range = gridColumnRange(width: width)
        let count = columns(inner: width - 2 * gridMargin, card: wanted)
        return min(max(count, range.lowerBound), range.upperBound)
    }

    /// Bề rộng thẻ để nhớ khi người dùng chọn `columns` cột trên lưới rộng `width`; ``gridColumns(width:card:)`` với
    /// giá trị này trả lại đúng số cột đó.
    public static func gridCard(columns: Int, width: Double) -> Double {
        let range = gridColumnRange(width: width)
        let count = Double(min(max(columns, range.lowerBound), range.upperBound))
        let card = (width - 2 * gridMargin - gridSpacing * (count - 1)) / count
        // Làm tròn xuống để phép chia ngược không hụt một cột; thẻ một cột thì nhỏ hơn cả vùng.
        return max(1, (card * 10).rounded(.down) / 10 - 0.1)
    }

    /// Trang cách trang `index` `rows` hàng trên lưới có `columns` cột, các đoạn có `groupSizes` trang; mỗi đoạn bắt đầu
    /// một hàng mới. Giữ cột, hàng ngắn hơn thì là trang cuối của hàng; hết lưới thì đứng yên ở hàng đầu, hàng cuối.
    public static func gridIndex(from index: Int, movingRows rows: Int, groupSizes: [Int], columns: Int) -> Int {
        let columns = max(1, columns)
        var starts: [Range<Int>] = []
        var first = 0
        for size in groupSizes where size > 0 {
            for start in stride(from: first, to: first + size, by: columns) {
                starts.append(start..<min(start + columns, first + size))
            }
            first += size
        }
        guard let row = starts.firstIndex(where: { $0.contains(index) }) else { return index }
        let target = starts[min(max(0, row + rows), starts.count - 1)]
        return min(target.lowerBound + index - starts[row].lowerBound, target.upperBound - 1)
    }

    // MARK: Chế độ Thiết kế

    public static let pageColumnRange: ClosedRange<Double> = 132...320
    public static let pageColumnDefault: Double = 148
    /// Một nấc của nút − và + cỡ slide dưới cột Trang.
    public static let pageColumnStep: Double = 24

    /// Bề rộng cột Trang đã kẹp.
    public static func pageColumnWidth(stored: Double = 0) -> Double {
        guard stored.isFinite, stored > 0 else { return pageColumnDefault }
        return min(max(stored, pageColumnRange.lowerBound), pageColumnRange.upperBound).rounded()
    }

}
