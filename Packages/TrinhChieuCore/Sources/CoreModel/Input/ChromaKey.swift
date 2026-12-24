import Foundation

/// Khoá màu (TV.7): bỏ phông một màu (xanh lá, xanh dương) của một Nguồn vào, để người hay đồ hoạ đứng trên nền của
/// Hệ thống. Là cách thứ hai của Tách nền (``InputSource/matteMode``); tính trong shader `source_chroma_fragment` theo
/// ``parameters``. Đọc khoan dung: trường thiếu hay hỏng lấy mặc định.
public struct ChromaKey: Sendable, Hashable, Codable {
    /// Xanh lá phông chuẩn `#00B140`.
    public static let green = RGBA(red: 0x00, green: 0xB1, blue: 0x40)
    /// Xanh dương phông chuẩn `#0047BB`.
    public static let blue = RGBA(red: 0x00, green: 0x47, blue: 0xBB)
    public static let similarityRange = 0.0...1.0
    public static let smoothnessRange = 0.0...0.5
    public static let spillRange = 0.0...1.0
    /// Bề rộng viền mềm nhỏ nhất (theo đơn vị Cb, Cr), để shader không bao giờ chia cho 0.
    public static let minimumSoftness = 0.001
    /// Một đơn vị `similarity` hay `smoothness` ứng với chừng này khoảng cách Cb, Cr. Chọn để mặc định 0,40 giữ lại
    /// da người, trắng, đen (cách phông xanh lá trên 0,35) mà vẫn ăn hết nếp nhăn, chỗ tối của phông (dưới 0,10).
    public static let distanceScale = 0.3

    /// Màu phông (bỏ qua alpha).
    public var color: RGBA
    /// Màu lệch dưới mức này là phông, trong ``similarityRange``.
    public var similarity: Double
    /// Bề rộng viền mềm, trong ``smoothnessRange``.
    public var smoothness: Double
    /// Khử ánh màu phông hắt lên người, trong ``spillRange``.
    public var spill: Double
    /// Tắt tạm mà không mất tham số.
    public var enabled: Bool

    public init(
        color: RGBA = ChromaKey.green, similarity: Double = 0.40, smoothness: Double = 0.08, spill: Double = 0.10,
        enabled: Bool = true
    ) {
        func clamp(_ value: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback
        }
        self.color = RGBA(red: color.red, green: color.green, blue: color.blue)
        self.similarity = clamp(similarity, Self.similarityRange, 0.40)
        self.smoothness = clamp(smoothness, Self.smoothnessRange, 0.08)
        self.spill = clamp(spill, Self.spillRange, 0.10)
        self.enabled = enabled
    }

    /// Bộ số cho shader (bố cục khớp cấu trúc `ChromaParams` của Metal, 32 byte).
    public struct Parameters: Sendable, Hashable {
        /// Cb, Cr của màu phông theo BT.709 (−0,5...0,5).
        public var keyCb: Float
        public var keyCr: Float
        /// Khoảng cách Cb, Cr dưới `lower` là phông (trong suốt), trên `upper` là giữ nguyên.
        public var lower: Float
        public var upper: Float
        public var spill: Float
        /// Kênh trội của màu phông (0 đỏ, 1 lục, 2 lam) để khử ám.
        public var dominantChannel: Int32
    }

    public var parameters: Parameters {
        let rgb = Self.unit(color)
        let (cb, cr) = Self.chroma(rgb)
        let lower = similarity * Self.distanceScale
        let upper = lower + max(smoothness * Self.distanceScale, Self.minimumSoftness)
        let dominant = rgb.indices.max { rgb[$0] < rgb[$1] } ?? 1
        return Parameters(
            keyCb: Float(cb), keyCr: Float(cr), lower: Float(lower), upper: Float(upper), spill: Float(spill),
            dominantChannel: Int32(dominant))
    }

    /// Bản tham chiếu của shader trên CPU: độ giữ lại (0 là phông, 1 là giữ) và màu sau khử ám của một điểm ảnh RGB
    /// (0...1). Dùng cho test và ống hút xem trước.
    public func apply(red: Double, green: Double, blue: Double) -> (alpha: Double, rgb: [Double]) {
        let input = [red, green, blue].map { $0.isFinite ? min(max($0, 0), 1) : 0 }
        guard enabled else { return (1, input) }
        let parameters = parameters
        let (cb, cr) = Self.chroma(input)
        let distance =
            ((cb - Double(parameters.keyCb)) * (cb - Double(parameters.keyCb))
            + (cr - Double(parameters.keyCr)) * (cr - Double(parameters.keyCr))).squareRoot()
        let alpha = Self.smoothstep(Double(parameters.lower), Double(parameters.upper), distance)
        var output = input
        let dominant = Int(parameters.dominantChannel)
        let others = (0..<3).filter { $0 != dominant }.map { input[$0] }
        let average = others.reduce(0, +) / 2
        if output[dominant] > average {
            output[dominant] -= (output[dominant] - average) * spill
        }
        return (alpha, output)
    }

    static func unit(_ color: RGBA) -> [Double] {
        [Double(color.red) / 255, Double(color.green) / 255, Double(color.blue) / 255]
    }

    /// Cb, Cr theo BT.709.
    static func chroma(_ rgb: [Double]) -> (cb: Double, cr: Double) {
        let luma = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]
        return ((rgb[2] - luma) / 1.8556, (rgb[0] - luma) / 1.5748)
    }

    static func smoothstep(_ lower: Double, _ upper: Double, _ value: Double) -> Double {
        let t = min(max((value - lower) / max(upper - lower, minimumSoftness), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private enum CodingKeys: String, CodingKey {
        case color, similarity, smoothness, spill, enabled
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) -> Double? { (try? container.decodeIfPresent(Double.self, forKey: key)) ?? nil }
        self.init(
            color: ((try? container.decodeIfPresent(RGBA.self, forKey: .color)) ?? nil) ?? Self.green,
            similarity: number(.similarity) ?? 0.40, smoothness: number(.smoothness) ?? 0.08,
            spill: number(.spill) ?? 0.10,
            enabled: ((try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? nil) ?? true)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(color, forKey: .color)
        try container.encode(similarity, forKey: .similarity)
        try container.encode(smoothness, forKey: .smoothness)
        try container.encode(spill, forKey: .spill)
        if !enabled { try container.encode(false, forKey: .enabled) }
    }
}

/// Cách tách nền đang dùng của một Nguồn vào (TV.5, TV.7). Tính ra, không lưu.
public enum MatteMode: Sendable, Hashable {
    case none
    /// Tách người bằng mô hình (TV.5).
    case person
    /// Khoá màu (TV.7). Thắng Tách người khi cả hai cùng bật: người dùng đã chủ động dựng phông.
    case chroma
}
