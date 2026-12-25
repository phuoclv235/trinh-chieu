import Foundation

extension Int {
    /// Đổi số thực sang số nguyên không bao giờ văng app: NaN thành 0, số ngoài khoảng của `Int` (kể cả vô hạn) kẹp ở
    /// `Int.min` hoặc `Int.max`, còn lại cắt phần lẻ như `Int(_:)`. Dùng cho mọi số đọc từ tệp, mạng hay thiết bị
    /// (dò lỗi 25/12: C2, T17); `Int(x)` với x quá lớn làm văng cả app.
    @inlinable
    public init(saturating value: Double) {
        if value.isNaN {
            self = 0
        } else if value >= Double(Int.max) {
            // Double(Int.max) làm tròn lên 2^63, đã ngoài khoảng của Int.
            self = .max
        } else if value <= Double(Int.min) {
            self = .min
        } else {
            self = Int(value)
        }
    }
}
