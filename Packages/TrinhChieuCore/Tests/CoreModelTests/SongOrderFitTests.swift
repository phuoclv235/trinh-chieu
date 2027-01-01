import Testing

@testable import CoreModel

@Suite("Hàng chip thứ tự hát: số chip vừa bề rộng")
struct SongOrderFitTests {
    /// 8 chip 60 điểm, cách 6: n chip chiếm 66n − 6.
    let widths = Array(repeating: 60.0, count: 8)

    @Test(
        "Đủ chỗ thì hiện hết; hẹp dần thì bớt chip từ cuối",
        arguments: [
            (522.0, 0..<8), (521.0, 0..<7), (456.0, 0..<7), (455.0, 0..<6), (126.0, 0..<2), (60.0, 0..<1),
        ])
    func shrinks(available: Double, expected: Range<Int>) {
        #expect(SongOrderFit.visibleRange(widths: widths, available: available, spacing: 6) == expected)
    }

    @Test("Không vừa chip nào hay chưa đo: rỗng, không hiện chip bị bóp chữ")
    func emptyWhenNothingFits() {
        #expect(SongOrderFit.visibleRange(widths: widths, available: 59, spacing: 6).isEmpty)
        #expect(SongOrderFit.visibleRange(widths: widths, available: 0, spacing: 6).isEmpty)
        #expect(SongOrderFit.visibleRange(widths: [], available: 500, spacing: 6).isEmpty)
    }

    @Test("Chip đang chiếu nằm ngoài thì dời dải để có nó ở cuối")
    func keepsLiveChip() {
        #expect(SongOrderFit.visibleRange(widths: widths, available: 200, spacing: 6, live: 6) == 4..<7)
        #expect(SongOrderFit.visibleRange(widths: widths, available: 200, spacing: 6, live: 1) == 0..<3)
        #expect(SongOrderFit.visibleRange(widths: widths, available: 60, spacing: 6, live: 7) == 7..<8)
    }

    @Test("Chip dài ngắn khác nhau: tổng đúng theo từng chip")
    func mixedWidths() {
        let mixed = [50.0, 120.0, 50.0, 80.0]
        #expect(SongOrderFit.visibleRange(widths: mixed, available: 232, spacing: 6) == 0..<3)
        #expect(SongOrderFit.visibleRange(widths: mixed, available: 231, spacing: 6) == 0..<2)
    }

    @Test("Khung nổi: bề rộng theo tên đoạn dài nhất, kẹp hai đầu")
    func panelWidth() {
        #expect(SongOrderFit.panelListWidth(longestLabel: 60, editable: true) == 168)
        #expect(SongOrderFit.panelListWidth(longestLabel: 120.2, editable: true) == 219)
        #expect(SongOrderFit.panelListWidth(longestLabel: 120, editable: false) == 170)
        #expect(SongOrderFit.panelListWidth(longestLabel: 500, editable: true) == 300)
    }
}
