import Foundation

/// Thứ chỉnh được của một đèn: độ sáng, một kênh màu, góc quay, gobo (TL.1 mục 2).
///
/// Là chuỗi ổn định trong tệp. Thuộc tính lạ (bản Hệ thống mới hơn ghi) giữ nguyên chuỗi, không vứt, nên đọc rồi ghi
/// lại không mất dữ liệu.
public struct LightAttribute: RawRepresentable, Sendable, Hashable, Codable, CustomStringConvertible {
    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        rawValue = try container.decode(String.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var description: String { rawValue }

    public static let dimmer = LightAttribute(rawValue: "dimmer")
    public static let red = LightAttribute(rawValue: "red")
    public static let green = LightAttribute(rawValue: "green")
    public static let blue = LightAttribute(rawValue: "blue")
    public static let white = LightAttribute(rawValue: "white")
    public static let amber = LightAttribute(rawValue: "amber")
    public static let lime = LightAttribute(rawValue: "lime")
    public static let uv = LightAttribute(rawValue: "uv")
    public static let cyan = LightAttribute(rawValue: "cyan")
    public static let magenta = LightAttribute(rawValue: "magenta")
    public static let yellow = LightAttribute(rawValue: "yellow")
    public static let warmWhite = LightAttribute(rawValue: "warmWhite")
    public static let coolWhite = LightAttribute(rawValue: "coolWhite")
    public static let colorTemperature = LightAttribute(rawValue: "colorTemperature")
    public static let colorWheel = LightAttribute(rawValue: "colorWheel")
    public static let colorMacro = LightAttribute(rawValue: "colorMacro")
    public static let pan = LightAttribute(rawValue: "pan")
    public static let tilt = LightAttribute(rawValue: "tilt")
    public static let panTiltSpeed = LightAttribute(rawValue: "panTiltSpeed")
    public static let zoom = LightAttribute(rawValue: "zoom")
    public static let focus = LightAttribute(rawValue: "focus")
    public static let iris = LightAttribute(rawValue: "iris")
    public static let frost = LightAttribute(rawValue: "frost")
    public static let prism = LightAttribute(rawValue: "prism")
    public static let prismRotation = LightAttribute(rawValue: "prismRotation")
    public static let gobo = LightAttribute(rawValue: "gobo")
    public static let goboRotation = LightAttribute(rawValue: "goboRotation")
    public static let shutter = LightAttribute(rawValue: "shutter")
    public static let strobe = LightAttribute(rawValue: "strobe")
    public static let effectMacro = LightAttribute(rawValue: "effectMacro")
    public static let effectSpeed = LightAttribute(rawValue: "effectSpeed")
    /// Kênh điều khiển: đặt lại đèn, bật tắt bóng.
    public static let control = LightAttribute(rawValue: "control")
    /// Thuộc tính ảo: màu trộn của cả một đầu (``LightValue/color(_:)``). Không có kênh DMX nào mang tên này; máy đèn
    /// đổi nó ra các kênh màu thật của chế độ (RGB, RGBW, RGBA, CMY, trắng ấm lạnh).
    public static let color = LightAttribute(rawValue: "color")
    /// Kênh chưa biết là gì (người dùng tạo loại đèn mà không gọi tên được).
    public static let other = LightAttribute(rawValue: "other")

    /// Mọi thuộc tính Hệ thống hiểu, theo thứ tự hiện trên giao diện.
    public static let known: [LightAttribute] = [
        .dimmer, .red, .green, .blue, .white, .amber, .lime, .uv, .cyan, .magenta, .yellow, .warmWhite, .coolWhite,
        .colorTemperature, .colorWheel, .colorMacro, .pan, .tilt, .panTiltSpeed, .zoom, .focus, .iris, .frost, .prism,
        .prismRotation, .gobo, .goboRotation, .shutter, .strobe, .effectMacro, .effectSpeed, .control, .other, .color,
    ]

    /// Thuộc tính do bản Hệ thống này định nghĩa (không phải chuỗi lạ đọc từ tệp).
    public var isKnown: Bool { Self.known.contains(self) }

    /// Nhóm của thuộc tính. Thuộc tính lạ xếp vào `control` để không bao giờ bị trộn như độ sáng hay màu.
    public var family: AttributeFamily {
        switch self {
        case .dimmer, .shutter, .strobe:
            return .intensity
        case .red, .green, .blue, .white, .amber, .lime, .uv, .cyan, .magenta, .yellow, .warmWhite, .coolWhite,
            .colorTemperature, .colorWheel, .colorMacro, .color:
            return .color
        case .pan, .tilt, .panTiltSpeed:
            return .position
        case .zoom, .focus, .iris, .frost, .prism, .prismRotation, .gobo, .goboRotation:
            return .beam
        default:
            return .control
        }
    }
}

/// Nhóm thuộc tính, dùng để chia thẻ trên Bàn chỉnh đèn và để chọn cách trộn.
public enum AttributeFamily: String, Sendable, Codable, CaseIterable {
    case intensity
    case color
    case position
    case beam
    case control
}
