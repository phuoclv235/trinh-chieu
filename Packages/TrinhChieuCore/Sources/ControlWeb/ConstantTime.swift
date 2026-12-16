import Foundation

/// So chuỗi bí mật (mã ghép, mã thiết bị) trong thời gian không phụ thuộc vị trí byte khác đầu tiên.
public enum ConstantTime {
    /// Bằng nhau từng byte UTF-8. Khác độ dài thì trả `false` ngay: độ dài mã là công khai.
    public static func equal(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8)
        let right = Array(rhs.utf8)
        guard left.count == right.count else {
            return false
        }
        var difference: UInt8 = 0
        for index in left.indices {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }
}
