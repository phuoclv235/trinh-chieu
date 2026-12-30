/// Chọn các chip thứ tự hát hiện trên một hàng (Phuoc 2026-12-30: chip "không được đẩy hàng xuống, nhưng vẫn hiện để
/// thao tác đủ"; chip thừa gom vào nút "+N" mở khung nổi). Hàm thuần để test ở mọi bề rộng; giao diện ở
/// `App/TrinhChieu/Live/SlideStage.swift` (`SongOrderRow`).
public enum SongOrderFit {
    /// Dải chip liền mạch vừa `available` điểm (đã chừa sẵn chỗ nút "+N" và "+" bên ngoài).
    ///
    /// - Bắt đầu từ chip đầu, lấy tới khi hết chỗ.
    /// - Chip đang chiếu `live` nằm ngoài thì dời dải tới vừa đủ chứa nó ở cuối, bỏ dần chip đầu.
    /// - Không vừa chip nào (hay chưa đo, `available` ≤ 0) thì rỗng: không bao giờ hiện chip bị bóp mất chữ.
    public static func visibleRange(
        widths: [Double], available: Double, spacing: Double, live: Int? = nil
    ) -> Range<Int> {
        let count = widths.count
        guard count > 0, available > 0 else { return 0..<0 }
        func fits(_ range: Range<Int>) -> Bool {
            guard !range.isEmpty else { return true }
            let total = range.reduce(0.0) { $0 + widths[$1] } + spacing * Double(range.count - 1)
            return total <= available
        }
        var end = 0
        while end < count, fits(0..<(end + 1)) { end += 1 }
        var start = 0
        if let live, live >= end, live < count {
            end = live + 1
            while start < end, !fits(start..<end) { start += 1 }
        }
        return start < end ? start..<end : 0..<0
    }
}
