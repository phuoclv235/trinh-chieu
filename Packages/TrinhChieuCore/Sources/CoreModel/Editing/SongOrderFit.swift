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

    /// Bề rộng danh sách trong khung nổi thứ tự hát: vừa tên đoạn dài nhất cộng phần khung của dòng (⋮⋮, chấm đang
    /// chiếu, ✕, lề), kẹp trong `minimum...maximum` (Phuoc 2026-12-31: "Thu chiều ngang bảng nổi của chip thứ tự").
    /// Tên dài hơn mức trần thì dòng cắt chữ, khung không nở theo.
    public static func panelListWidth(
        longestLabel: Double, editable: Bool, minimum: Double = 168, maximum: Double = 300
    ) -> Double {
        // Lề dòng trong List 8, lề trong dòng 16, chấm đang chiếu 6 + 8, khoảng trống tối thiểu 4, chừa thanh cuộn 8;
        // sửa được thì thêm ⋮⋮ 10 + 8 và ✕ 22 + 8.
        // Tách hằng có kiểu: biểu thức số học dài làm trình biên dịch macOS hết giờ suy kiểu (CI-69).
        let fixed: Double = 50  // 8 + 16 + 14 + 4 + 8
        let editing: Double = editable ? 48 : 0
        let chrome = fixed + editing
        return min(max(longestLabel.rounded(.up) + chrome, minimum), maximum)
    }
}
