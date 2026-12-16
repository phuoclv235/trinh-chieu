import Foundation

/// Khoá của một giá trị đèn: đèn, đầu (`nil` là cả đèn) và thuộc tính.
public struct AttributeKey: Sendable, Hashable, Codable {
    public var fixtureID: UUID
    public var head: Int?
    public var attribute: LightAttribute

    public init(fixtureID: UUID, head: Int? = nil, attribute: LightAttribute) {
        self.fixtureID = fixtureID
        self.head = head
        self.attribute = attribute
    }
}

/// Màu trộn 0...1. `white == nil`: máy tự tách phần trắng khi đèn có kênh trắng.
public struct LightColor: Sendable, Hashable, Codable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var white: Double?

    public init(red: Double, green: Double, blue: Double, white: Double? = nil) {
        self.red = red
        self.green = green
        self.blue = blue
        self.white = white
    }

    public static let black = LightColor(red: 0, green: 0, blue: 0)
    public static let white = LightColor(red: 1, green: 1, blue: 1)

    /// Mọi thành phần đã kẹp 0...1; `NaN` thành 0.
    var sanitized: LightColor {
        LightColor(
            red: unitClamp(red), green: unitClamp(green), blue: unitClamp(blue), white: white.map(unitClamp))
    }

    /// Nội suy tuyến tính. Một bên có trắng tường minh thì bên kia coi trắng là 0.
    static func mix(_ from: LightColor, _ to: LightColor, _ t: Double) -> LightColor {
        let white: Double? =
            from.white == nil && to.white == nil ? nil : lerp(from.white ?? 0, to.white ?? 0, t)
        return LightColor(
            red: lerp(from.red, to.red, t), green: lerp(from.green, to.green, t), blue: lerp(from.blue, to.blue, t),
            white: white)
    }
}

/// Giá trị đặt cho một khoá.
public enum LightValue: Sendable, Hashable, Codable {
    /// 0...1 của một thuộc tính (độ sáng, pan, một kênh màu riêng).
    case level(Double)
    /// Màu cho cả họ màu của một đầu (khoá có thuộc tính ``LightAttribute/color``).
    case color(LightColor)
}

/// Một nguồn giá trị đang hoạt động: một Cảnh đèn đang chạy, hoặc Bàn chỉnh đèn.
public struct ActiveSource: Sendable, Identifiable, Hashable {
    /// Mức của Bàn chỉnh đèn: thắng mọi cảnh.
    public static let programmerPriority = Int.max

    public var id: UUID
    /// Cao thắng.
    public var priority: Int
    /// Giây theo đồng hồ của máy đèn; trong cùng mức, nguồn bật sau thắng.
    public var activatedAt: Double
    public var values: [AttributeKey: LightValue]
    /// Giây mờ vào, 0 là cắt.
    public var fadeIn: Double
    /// Giây chờ trước khi mờ vào.
    public var delay: Double
    /// Cần của nguồn 0...1, nhân vào độ sáng.
    public var level: Double
    /// Khác `nil`: đang mờ ra trong `fadeOut` giây rồi biến mất.
    public var releasingSince: Double?
    public var fadeOut: Double

    public init(
        id: UUID = UUID(), priority: Int = 0, activatedAt: Double, values: [AttributeKey: LightValue],
        fadeIn: Double = 0, delay: Double = 0, level: Double = 1, releasingSince: Double? = nil, fadeOut: Double = 0
    ) {
        self.id = id
        self.priority = priority
        self.activatedAt = activatedAt
        self.values = values
        self.fadeIn = fadeIn
        self.delay = delay
        self.level = level
        self.releasingSince = releasingSince
        self.fadeOut = fadeOut
    }

    /// Mức có mặt của nguồn lúc `now`, 0...1: 0 trước khi hết trễ, tăng tuyến tính khi mờ vào, giảm khi đang nhả.
    func presence(at now: Double) -> Double {
        let start = finiteOrZero(activatedAt) + max(0, finiteOrZero(delay))
        guard now >= start else { return 0 }
        let fade = max(0, finiteOrZero(fadeIn))
        var factor = fade > 0 ? min(1, (now - start) / fade) : 1
        if let releasingSince {
            let out = max(0, finiteOrZero(fadeOut))
            let elapsed = now - finiteOrZero(releasingSince)
            if elapsed >= 0 {
                factor *= out > 0 ? max(0, 1 - elapsed / out) : 0
            }
        }
        return unitClamp(factor)
    }

    /// Đã nhả xong lúc `now`.
    func isFinished(at now: Double) -> Bool {
        guard let releasingSince else { return false }
        return now >= finiteOrZero(releasingSince) + max(0, finiteOrZero(fadeOut))
    }
}

/// Mọi thứ máy đèn cần cho một nhịp, dựng bởi bộ điều phối và giao qua hộp thư (TL.2 mục 1.1).
public struct LightingSnapshot: Sendable {
    /// Tăng mỗi khi giàn, loại đèn hay nguồn đổi; máy dựng lại bảng tra khi số này đổi.
    public var revision: UInt64
    public var rig: LightRig
    public var profiles: [UUID: FixtureProfile]
    public var sources: [ActiveSource]
    /// Cần tổng 0...1.
    public var grandMaster: Double
    public var blackout: Bool
    public var highlighted: Set<HeadRef>

    public init(
        revision: UInt64, rig: LightRig, profiles: [UUID: FixtureProfile], sources: [ActiveSource] = [],
        grandMaster: Double = 1, blackout: Bool = false, highlighted: Set<HeadRef> = []
    ) {
        self.revision = revision
        self.rig = rig
        self.profiles = profiles
        self.sources = sources
        self.grandMaster = grandMaster
        self.blackout = blackout
        self.highlighted = highlighted
    }
}

/// 512 byte của một Đường DMX.
public struct UniverseFrame: Sendable, Hashable {
    public var universe: Int
    public var slots: [UInt8]

    public init(universe: Int, slots: [UInt8] = [UInt8](repeating: 0, count: 512)) {
        self.universe = universe
        self.slots = slots
    }
}

@inline(__always) func finiteOrZero(_ value: Double) -> Double { value.isFinite ? value : 0 }

@inline(__always) func unitClamp(_ value: Double) -> Double {
    value.isFinite ? min(max(value, 0), 1) : 0
}

/// Nội suy; `t >= 1` trả đúng `to` (không sai số làm tròn: nguồn mờ xong phải ra cùng byte dù dưới nó có gì).
@inline(__always) func lerp(_ from: Double, _ to: Double, _ t: Double) -> Double {
    t >= 1 ? to : from + (to - from) * t
}
