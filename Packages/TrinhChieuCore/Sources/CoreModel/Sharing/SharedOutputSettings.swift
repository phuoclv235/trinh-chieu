import Foundation

/// Cài đặt Chia sẻ hình qua Syphon (TX.1, ĐC16), lưu trong cài đặt ứng dụng của máy (`AppSettings.sharedOutputs`).
/// Giải mã khoan dung: trường thiếu hay lạ về mặc định, thiếu cả khối là tắt.
public struct SharedOutputSettings: Sendable, Hashable, Codable {
    /// Cỡ hình gửi đi.
    public enum Size: String, Sendable, Hashable, Codable, CaseIterable {
        /// 1920 × 1080 (mặc định, giữ GPU cho màn LED).
        case hd1080
        /// 3840 × 2160.
        case uhd2160
        /// Bằng khung vẽ của vai đầu ra.
        case sameAsOutput
    }

    /// Một Hình chia sẻ: một máy chủ Syphon, lấy cảnh của một vai đầu ra.
    public struct Output: Sendable, Hashable, Codable {
        /// Tên hiện ở app nhận. Chuẩn hoá ở ``SharedOutputPlanner``.
        public var name: String
        /// Vai lấy cảnh: Màn LED, Hình gửi Zoom hay Màn hình nhắc.
        public var target: OutputTarget
        public var fill: SharedOutputFill
        public var size: Size
        /// 30 hoặc 60.
        public var frameRate: Int

        public static let frameRates: [Int] = [30, 60]
        public static let defaultFrameRate = 30

        public init(
            name: String, target: OutputTarget = .program, fill: SharedOutputFill = .textAndOverlays,
            size: Size = .hd1080, frameRate: Int = Output.defaultFrameRate
        ) {
            self.name = name
            self.target = target
            self.fill = fill
            self.size = size
            self.frameRate = Self.frameRates.contains(frameRate) ? frameRate : Self.defaultFrameRate
        }

        private enum CodingKeys: String, CodingKey {
            case name, target, fill, size, frameRate
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                name: (try? container.decodeIfPresent(String.self, forKey: .name)) ?? "",
                target: (try? container.decodeIfPresent(OutputTarget.self, forKey: .target)) ?? .program,
                fill: (try? container.decodeIfPresent(SharedOutputFill.self, forKey: .fill)) ?? .textAndOverlays,
                size: (try? container.decodeIfPresent(Size.self, forKey: .size)) ?? .hd1080,
                frameRate: (try? container.decodeIfPresent(Int.self, forKey: .frameRate)) ?? Self.defaultFrameRate)
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(name, forKey: .name)
            try container.encode(target, forKey: .target)
            try container.encode(fill, forKey: .fill)
            try container.encode(size, forKey: .size)
            try container.encode(frameRate, forKey: .frameRate)
        }
    }

    /// Công tắc chung. Tắt sẵn.
    public var enabled: Bool
    /// Các Hình chia sẻ, tối đa ``maxOutputs`` (phần thừa bị bỏ khi lập kế hoạch).
    public var outputs: [Output]

    public static let maxOutputs = 2
    /// Tên mặc định của hình đầu tiên và hình thứ hai. Tính mỗi lần đọc (dò lỗi 25/12, R18): hằng tĩnh từng được tính
    /// trước khi bảng dịch được cài nên luôn là tiếng Việt.
    public static var defaultNames: [String] { [UIText.t("Lời trong suốt"), UIText.t("Màn LED")] }

    /// Hình thêm mới thứ `index` (0 là hình đầu): hình đầu là lời trong suốt, hình sau là màn LED đủ nền.
    public static func suggestedOutput(index: Int) -> Output {
        if index == 0 {
            return Output(name: defaultNames[0], target: .program, fill: .textAndOverlays)
        }
        return Output(name: defaultNames[min(index, defaultNames.count - 1)], target: .program, fill: .asOutput)
    }

    public static var `default`: SharedOutputSettings {
        SharedOutputSettings(enabled: false, outputs: [suggestedOutput(index: 0)])
    }

    public init(enabled: Bool = false, outputs: [Output] = [SharedOutputSettings.suggestedOutput(index: 0)]) {
        self.enabled = enabled
        self.outputs = outputs
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, outputs
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let enabled = (try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        // Một hình hỏng không làm mất các hình khác.
        var outputs: [Output] = []
        if var list = try? container.nestedUnkeyedContainer(forKey: .outputs) {
            while !list.isAtEnd {
                if let output = try? list.decode(Output.self) {
                    outputs.append(output)
                } else if (try? list.decode(DiscardedValue.self)) == nil {
                    break
                }
            }
        } else {
            outputs = [Self.suggestedOutput(index: 0)]
        }
        self.init(enabled: enabled, outputs: outputs)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(outputs, forKey: .outputs)
    }

    /// Bỏ qua một phần tử không giải mã được.
    private struct DiscardedValue: Decodable {
        init(from decoder: any Decoder) throws {}
    }
}
