import Foundation

/// Chỉnh hình một Nguồn vào (N3a = TV.3, ĐC11; `plans/giai-doan-3/N3-chinh-hinh-nguon-va-moc-video.md` phần A):
/// sáng, tương phản, bão hoà, cân trắng (nhiệt màu, sắc), xoay 180 độ. Lưu trên ``InputSource/adjust`` (cài đặt của
/// máy), áp một lần lúc bộ trộn vẽ ô nguồn vào nên LED, hình gửi Zoom, xem trước, bản ghi cùng thấy một hình.
///
/// Phép chỉnh màu theo đúng nghĩa của bộ lọc vùng (`Compose.metal`, `adjust_color`) để hai chỗ cho cùng cảm giác:
/// độ sáng âm làm tối theo tỉ lệ, dương kéo về trắng; tương phản quanh 0,5; bão hoà trộn với độ chói Rec. 709. Cân
/// trắng là hệ số nhân từng kênh, áp trước. Mọi bước đều affine nên gộp thành một ``ColorMatrix3x4``. Lật gương vẫn là
/// ``InputSource/mirrored``, không lặp lại ở đây.
public struct SourceAdjust: Sendable, Hashable, Codable {
    public var rotate180: Bool
    /// -1...1, 0 là không đổi (cùng biên với ``LookFilters``).
    public var brightness: Double
    /// 0...2, 1 là không đổi.
    public var contrast: Double
    /// 0...2, 1 là không đổi.
    public var saturation: Double
    /// -1...1: âm lạnh hơn (xanh), dương ấm hơn (vàng cam).
    public var temperature: Double
    /// -1...1: âm ngả xanh lá, dương ngả tím.
    public var tint: Double

    public static let brightnessRange: ClosedRange<Double> = -1...1
    public static let contrastRange: ClosedRange<Double> = 0...2
    public static let saturationRange: ClosedRange<Double> = 0...2
    public static let temperatureRange: ClosedRange<Double> = -1...1
    public static let tintRange: ClosedRange<Double> = -1...1
    /// Hệ số nhân kênh lớn nhất của cân trắng ở đầu thang (±1 → ±35%).
    public static let whiteBalanceStrength = 0.35

    public init(
        rotate180: Bool = false, brightness: Double = 0, contrast: Double = 1, saturation: Double = 1,
        temperature: Double = 0, tint: Double = 0
    ) {
        self.rotate180 = rotate180
        self.brightness = brightness
        self.contrast = contrast
        self.saturation = saturation
        self.temperature = temperature
        self.tint = tint
    }

    /// Không chỉnh gì.
    public static let none = SourceAdjust()

    /// Không chỉnh gì (sau khi kẹp biên): bộ trộn bỏ qua, tệp cài đặt không ghi.
    public var isNone: Bool { clamped() == .none }

    /// Chỉ chỉnh hình học (xoay), màu giữ nguyên.
    public var changesColor: Bool {
        var colorOnly = clamped()
        colorOnly.rotate180 = false
        return colorOnly != .none
    }

    /// Mọi giá trị về trong biên; `NaN`, vô cùng về giá trị không đổi.
    public func clamped() -> SourceAdjust {
        SourceAdjust(
            rotate180: rotate180,
            brightness: Self.clamp(brightness, Self.brightnessRange, neutral: 0),
            contrast: Self.clamp(contrast, Self.contrastRange, neutral: 1),
            saturation: Self.clamp(saturation, Self.saturationRange, neutral: 1),
            temperature: Self.clamp(temperature, Self.temperatureRange, neutral: 0),
            tint: Self.clamp(tint, Self.tintRange, neutral: 0))
    }

    static func clamp(_ value: Double, _ range: ClosedRange<Double>, neutral: Double) -> Double {
        guard value.isFinite else { return neutral }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    // MARK: - Ma trận màu

    /// Hệ số nhân từng kênh (đỏ, xanh lá, xanh dương) của cân trắng.
    public var whiteBalanceGains: (red: Double, green: Double, blue: Double) {
        let value = clamped()
        let k = Self.whiteBalanceStrength
        return (1 + k * value.temperature, 1 - k * value.tint, 1 - k * value.temperature)
    }

    /// Mọi phép chỉnh màu gộp thành một ma trận cho shader, trên màu chưa nhân alpha, giá trị 0...1. Kết quả shader
    /// phải kẹp về 0...1 như `adjust_color`.
    public var colorMatrix: ColorMatrix3x4 {
        let value = clamped()
        let gains = whiteBalanceGains
        var matrix = ColorMatrix3x4.diagonal(gains.red, gains.green, gains.blue)
        let b = value.brightness
        if b < 0 {
            matrix = ColorMatrix3x4.diagonal(1 + b, 1 + b, 1 + b).concatenating(matrix)
        } else if b > 0 {
            matrix = ColorMatrix3x4.scaleOffset(1 - b, b).concatenating(matrix)
        }
        let c = value.contrast
        matrix = ColorMatrix3x4.scaleOffset(c, 0.5 - 0.5 * c).concatenating(matrix)
        matrix = ColorMatrix3x4.saturation(value.saturation).concatenating(matrix)
        return matrix
    }

    // MARK: - Lấy trắng

    /// "Lấy trắng": người trực bấm vào một chỗ lẽ ra trắng hoặc xám trong hình **chưa chỉnh**; trả phép chỉnh có
    /// nhiệt màu và sắc mới để chỗ đó thành xám trung tính, giữ nguyên các thanh khác của `keeping`.
    ///
    /// Mẫu quá tối (kênh lớn nhất dưới 8%) hoặc cháy trắng (có kênh trên 98%) không đủ tin: trả `keeping` y nguyên.
    /// Ám màu mạnh hơn thang chỉnh thì kẹp ở đầu thang (sửa được một phần).
    public static func whiteBalance(sample: RGBA, keeping: SourceAdjust) -> SourceAdjust {
        let r = Double(sample.red) / 255
        let g = Double(sample.green) / 255
        let b = Double(sample.blue) / 255
        guard max(r, g, b) >= 0.08, max(r, g, b) <= 0.98, min(r, g, b) > 0 else {
            return keeping
        }
        let k = whiteBalanceStrength
        // r(1 + k·t) = b(1 − k·t)  →  t = (b − r) / (k(r + b)); mức đích là giá trị chung của đỏ và xanh dương.
        let temperature = (b - r) / (k * (r + b))
        let target = 2 * r * b / (r + b)
        // g(1 − k·u) = target  →  u = (1 − target / g) / k.
        let tint = (1 - target / g) / k
        var result = keeping
        result.temperature = clamp(temperature, temperatureRange, neutral: 0)
        result.tint = clamp(tint, tintRange, neutral: 0)
        return result
    }

    // MARK: - Mã hoá

    private enum CodingKeys: String, CodingKey {
        case rotate180
        case brightness
        case contrast
        case saturation
        case temperature
        case tint
    }

    /// Giải mã khoan dung: khoá thiếu hay sai kiểu lấy giá trị không đổi, ngoài biên bị kẹp.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys, _ neutral: Double) -> Double {
            ((try? container.decodeIfPresent(Double.self, forKey: key)) ?? nil) ?? neutral
        }
        self = SourceAdjust(
            rotate180: ((try? container.decodeIfPresent(Bool.self, forKey: .rotate180)) ?? nil) ?? false,
            brightness: number(.brightness, 0), contrast: number(.contrast, 1),
            saturation: number(.saturation, 1), temperature: number(.temperature, 0), tint: number(.tint, 0)
        )
        .clamped()
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rotate180, forKey: .rotate180)
        try container.encode(brightness, forKey: .brightness)
        try container.encode(contrast, forKey: .contrast)
        try container.encode(saturation, forKey: .saturation)
        try container.encode(temperature, forKey: .temperature)
        try container.encode(tint, forKey: .tint)
    }
}

/// Ma trận màu affine 3×4: `ra = m·[r, g, b, 1]`, hàng theo kênh ra (đỏ, xanh lá, xanh dương). Gửi vào shader bằng
/// ``rows`` (ba `float4`).
public struct ColorMatrix3x4: Sendable, Hashable {
    /// 12 số, theo hàng: `[m00, m01, m02, o0, m10, m11, m12, o1, m20, m21, m22, o2]`.
    public var values: [Double]

    /// Thiếu thì lấy phần còn lại của ma trận đơn vị, thừa thì cắt (không bao giờ sập).
    public init(values: [Double]) {
        let identity: [Double] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0]
        self.values = (0..<12).map { $0 < values.count ? values[$0] : identity[$0] }
    }

    public static let identity = ColorMatrix3x4.diagonal(1, 1, 1)

    public static func diagonal(_ r: Double, _ g: Double, _ b: Double) -> ColorMatrix3x4 {
        ColorMatrix3x4(values: [r, 0, 0, 0, 0, g, 0, 0, 0, 0, b, 0])
    }

    /// `c·x + offset` cho cả ba kênh.
    public static func scaleOffset(_ scale: Double, _ offset: Double) -> ColorMatrix3x4 {
        ColorMatrix3x4(values: [scale, 0, 0, offset, 0, scale, 0, offset, 0, 0, scale, offset])
    }

    /// Trộn với độ chói Rec. 709: `luma + s·(x − luma)`.
    public static func saturation(_ s: Double) -> ColorMatrix3x4 {
        let w = (0.2126, 0.7152, 0.0722)
        let t = 1 - s
        return ColorMatrix3x4(values: [
            t * w.0 + s, t * w.1, t * w.2, 0,
            t * w.0, t * w.1 + s, t * w.2, 0,
            t * w.0, t * w.1, t * w.2 + s, 0,
        ])
    }

    /// Ma trận làm `other` trước rồi tới `self`.
    public func concatenating(_ other: ColorMatrix3x4) -> ColorMatrix3x4 {
        let a = values
        let b = other.values
        var result = [Double](repeating: 0, count: 12)
        for row in 0..<3 {
            for column in 0..<4 {
                var sum = 0.0
                for k in 0..<3 {
                    sum += a[row * 4 + k] * b[k * 4 + column]
                }
                if column == 3 {
                    sum += a[row * 4 + 3]
                }
                result[row * 4 + column] = sum
            }
        }
        return ColorMatrix3x4(values: result)
    }

    /// Áp lên một màu 0...1 rồi kẹp về 0...1 (như shader).
    public func apply(_ r: Double, _ g: Double, _ b: Double) -> (red: Double, green: Double, blue: Double) {
        let v = values
        func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }
        return (
            clamp01(v[0] * r + v[1] * g + v[2] * b + v[3]),
            clamp01(v[4] * r + v[5] * g + v[6] * b + v[7]),
            clamp01(v[8] * r + v[9] * g + v[10] * b + v[11])
        )
    }

    /// Ba hàng cho shader (`float4` mỗi hàng: ba hệ số rồi độ dời).
    public var rows: [[Float]] {
        (0..<3).map { row in (0..<4).map { Float(values[row * 4 + $0]) } }
    }
}
