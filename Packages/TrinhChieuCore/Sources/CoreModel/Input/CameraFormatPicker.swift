import Foundation

/// Một định dạng hình camera khai được: kích thước điểm ảnh và tần số khung (làm tròn xuống số nguyên, 12,5 thành 12).
public struct CameraFormat: Sendable, Hashable, Codable, Comparable {
    public var width: Int
    public var height: Int
    public var frameRate: Int

    public init(width: Int, height: Int, frameRate: Int) {
        self.width = width
        self.height = height
        self.frameRate = frameRate
    }

    /// Mặc định xin thiết bị: 1080p 30 khung.
    public static let preferred = CameraFormat(width: 1920, height: 1080, frameRate: 30)
    /// Tự chọn không bao giờ lấy định dạng dưới số khung này nếu còn lựa chọn khác (FX30 qua USB khai cả 4K 15).
    public static let minimumAutoFrameRate = 24

    /// Kích thước và tần số dương, không quá 16384 px, 1000 khung.
    public var isValid: Bool {
        (1...16_384).contains(width) && (1...16_384).contains(height) && (1...1000).contains(frameRate)
    }

    /// Theo chiều cao, rồi chiều rộng, rồi tần số.
    public static func < (lhs: CameraFormat, rhs: CameraFormat) -> Bool {
        (lhs.height, lhs.width, lhs.frameRate) < (rhs.height, rhs.width, rhs.frameRate)
    }
}

/// Chọn định dạng xin camera (TV.1). Hàm thuần, tất định.
public enum CameraFormatPicker {
    /// `wanted` có trong `available` thì lấy. `wanted` là `nil` hoặc không có: trong các định dạng từ
    /// ``CameraFormat/minimumAutoFrameRate`` khung, ưu tiên 1920×1080, rồi chiều cao gần 1080 nhất (hoà thì nhỏ hơn), rồi
    /// tần số gần 30 nhất (hoà thì cao hơn). Không còn định dạng nào đủ khung: lấy định dạng tần số cao nhất (hoà thì
    /// theo cùng luật kích thước). `available` rỗng: `nil`.
    public static func pick(wanted: CameraFormat?, available: [CameraFormat]) -> CameraFormat? {
        let valid = available.filter(\.isValid)
        if let wanted, valid.contains(wanted) {
            return wanted
        }
        let smooth = valid.filter { $0.frameRate >= CameraFormat.minimumAutoFrameRate }
        if !smooth.isEmpty {
            return smooth.min(by: better)
        }
        guard let top = valid.map(\.frameRate).max() else {
            return nil
        }
        return valid.filter { $0.frameRate == top }.min(by: better)
    }

    /// `lhs` nên chọn hơn `rhs`.
    private static func better(_ lhs: CameraFormat, _ rhs: CameraFormat) -> Bool {
        let target = CameraFormat.preferred
        let lhsExact = lhs.width == target.width && lhs.height == target.height
        let rhsExact = rhs.width == target.width && rhs.height == target.height
        if lhsExact != rhsExact {
            return lhsExact
        }
        let lhsHeight = abs(lhs.height - target.height)
        let rhsHeight = abs(rhs.height - target.height)
        if lhsHeight != rhsHeight {
            return lhsHeight < rhsHeight
        }
        if lhs.height != rhs.height {
            return lhs.height < rhs.height
        }
        if lhs.width != rhs.width {
            return lhs.width < rhs.width
        }
        let lhsRate = abs(lhs.frameRate - target.frameRate)
        let rhsRate = abs(rhs.frameRate - target.frameRate)
        if lhsRate != rhsRate {
            return lhsRate < rhsRate
        }
        return lhs.frameRate > rhs.frameRate
    }
}
