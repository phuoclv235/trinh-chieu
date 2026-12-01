import Foundation

/// Hình chữ nhật theo tỉ lệ của một khung (0...1 mỗi chiều), gốc ở góc trên trái. Mã hoá JSON thành `[x, y, w, h]`.
///
/// Dùng cho vùng của Cảnh đầu ra (`LookRegion`) và vùng cắt của nguồn vào (TZ.3).
public struct UnitRect: Sendable, Hashable, Codable {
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

    /// Phủ kín khung.
    public static let full = UnitRect(x: 0, y: 0, width: 1, height: 1)

    /// Rộng và cao tối thiểu khi kẹp.
    public static let minimumSide = 0.02

    /// Kẹp trong 0...1, rộng và cao tối thiểu ``minimumSide``. Giá trị không phải số (NaN, vô cực) thành 0.
    public var clamped: UnitRect {
        let side = Self.minimumSide
        let width = min(max(Self.finite(self.width), side), 1)
        let height = min(max(Self.finite(self.height), side), 1)
        let x = min(max(Self.finite(self.x), 0), 1 - width)
        let y = min(max(Self.finite(self.y), 0), 1 - height)
        return UnitRect(x: x, y: y, width: width, height: height)
    }

    /// `true` khi đã nằm trọn trong khung và đủ cỡ tối thiểu.
    public var isClamped: Bool {
        clamped == self
    }

    /// Hình chữ nhật điểm ảnh trong khung vẽ `canvas`.
    public func pixelRect(in canvas: PixelSize) -> PixelRect {
        PixelRect(
            x: x * canvas.width, y: y * canvas.height, width: width * canvas.width, height: height * canvas.height)
    }

    /// `true` khi hai vùng có phần chung diện tích dương (chạm cạnh không tính).
    public func intersects(_ other: UnitRect) -> Bool {
        x < other.x + other.width && other.x < x + width && y < other.y + other.height && other.y < y + height
    }

    private static func finite(_ value: Double) -> Double {
        value.isFinite ? value : 0
    }

    public init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        let x = try container.decode(Double.self)
        let y = try container.decode(Double.self)
        let width = try container.decode(Double.self)
        let height = try container.decode(Double.self)
        self.init(x: x, y: y, width: width, height: height)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(x)
        try container.encode(y)
        try container.encode(width)
        try container.encode(height)
    }
}
