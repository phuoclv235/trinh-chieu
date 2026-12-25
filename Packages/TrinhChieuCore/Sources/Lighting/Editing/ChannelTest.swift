import Foundation

/// Thử kênh (TL.5 mục 3.9; mẫu `design/lighting.html?view=settings&state=test`): kéo từng thành phần của một đèn để
/// biết đèn nào ở địa chỉ nào. Không thêm lệnh lõi: bảng thử dựng một Cảnh đèn tạm chỉ có một dòng sửa riêng cho đèn
/// đang thử, giao cho `preview` của bộ điều phối; đóng bảng thì `preview(nil)`.
public struct ChannelTest: Sendable, Hashable {
    /// Một thanh kéo của bảng thử.
    public enum Part: String, Sendable, Hashable, CaseIterable {
        case red, green, blue, warm, cool, intensity

        /// Chữ trên bảng: "RGB 1 · đỏ".
        public var label: String {
            switch self {
            case .red: return LightingUIText.t("đỏ")
            case .green: return LightingUIText.t("lục")
            case .blue: return "lam"
            case .warm: return LightingUIText.t("trắng ấm")
            case .cool: return LightingUIText.t("trắng lạnh")
            case .intensity: return LightingUIText.t("độ sáng")
            }
        }
    }

    /// Mã cố định của cảnh tạm (không ghi ra tệp).
    public static let sceneID = UUID(uuidString: "6C1A0000-0000-4000-8006-000000000001") ?? UUID()

    /// Đèn có địa chỉ, theo số đèn.
    public private(set) var order: [UUID]
    public private(set) var index: Int
    /// Mức 0...255 của từng thành phần của đèn đang thử.
    public private(set) var levels: [Part: Int]
    public private(set) var parts: [Part]

    /// `nil` khi giàn chưa có đèn nào có địa chỉ. `start`: đèn mở bảng thử (không có thì đèn số nhỏ nhất).
    public init?(rig: LightRig, profiles: RigValidator.ProfileLookup, start: UUID? = nil) {
        let order = rig.fixtures.filter { $0.address != nil }.sorted { $0.number < $1.number }.map(\.id)
        guard !order.isEmpty else { return nil }
        self.order = order
        index = start.flatMap { order.firstIndex(of: $0) } ?? 0
        levels = [:]
        parts = []
        reset(rig: rig, profiles: profiles)
    }

    public var fixtureID: UUID { order[index] }

    /// "Đèn kế" (hết thì quay về đèn đầu); mức về mặc định.
    public mutating func next(rig: LightRig, profiles: RigValidator.ProfileLookup) {
        index = (index + 1) % order.count
        reset(rig: rig, profiles: profiles)
    }

    /// "Đèn trước".
    public mutating func previous(rig: LightRig, profiles: RigValidator.ProfileLookup) {
        index = (index - 1 + order.count) % order.count
        reset(rig: rig, profiles: profiles)
    }

    /// Kéo một thanh; kẹp 0...255.
    public mutating func set(_ part: Part, _ value: Int) {
        guard parts.contains(part) else { return }
        levels[part] = min(max(value, 0), 255)
    }

    public func level(_ part: Part) -> Int { levels[part] ?? 0 }

    /// Cách sáng tương ứng các thanh kéo.
    public var look: LightLook {
        func unit(_ part: Part) -> Double { Double(level(part)) / 255 }
        if parts.contains(.red) {
            let peak = max(level(.red), level(.green), level(.blue))
            guard peak > 0 else { return LightLook(intensity: 0) }
            let scale = Double(peak)
            return LightLook(
                intensity: scale / 255,
                tone: .color(
                    LightColor(
                        red: Double(level(.red)) / scale, green: Double(level(.green)) / scale,
                        blue: Double(level(.blue)) / scale)))
        }
        if parts.contains(.warm) {
            let warm = level(.warm)
            let cool = level(.cool)
            let peak = max(warm, cool)
            guard peak > 0 else { return LightLook(intensity: 0) }
            // Sắc trắng 0: chỉ trắng ấm; 0,5: hai kênh hết cỡ; 1: chỉ trắng lạnh (TL.3).
            let balance = warm >= cool ? 0.5 * Double(cool) / Double(warm) : 1 - 0.5 * Double(warm) / Double(cool)
            return LightLook(intensity: Double(peak) / 255, tone: .white(balance: balance))
        }
        return LightLook(intensity: unit(.intensity))
    }

    /// Cảnh tạm cho `preview`: một dòng sửa riêng cho đèn đang thử, mờ 0 giây.
    public var scene: LightScene {
        LightScene(
            id: Self.sceneID, name: LightingUIText.t("Thử kênh"), stacking: .overlay,
            fixtures: [FixtureLook(target: HeadRef(fixtureID: fixtureID), look: look)], fadeIn: 0, fadeOut: 0)
    }

    /// Thành phần kéo được của một đèn.
    public static func parts(of fixture: Fixture, profiles: RigValidator.ProfileLookup) -> [Part] {
        guard let caps = FixtureCapabilities.of(fixture, profiles: profiles) else { return [.intensity] }
        if caps.hasRGB { return [.red, .green, .blue] }
        if caps.hasWhitePair { return [.warm, .cool] }
        return [.intensity]
    }

    /// Mức mặc định khi sang đèn mới: thành phần đầu hết cỡ (đèn màu sáng đỏ, đèn hai màu sáng trắng ấm).
    private mutating func reset(rig: LightRig, profiles: RigValidator.ProfileLookup) {
        guard let fixture = rig.fixture(fixtureID) else {
            parts = [.intensity]
            levels = [.intensity: 255]
            return
        }
        parts = Self.parts(of: fixture, profiles: profiles)
        levels = Dictionary(parts.enumerated().map { ($1, $0 == 0 ? 255 : 0) }, uniquingKeysWith: { first, _ in first })
    }
}
