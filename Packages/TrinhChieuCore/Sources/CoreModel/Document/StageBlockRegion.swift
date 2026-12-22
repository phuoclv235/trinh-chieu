import Foundation

/// Một khối màn nhắc đặt trong Cảnh đầu ra (TB.7): Tiêu đề, Giờ, Đếm ngược, Clip còn lại, Trang kế, Ghi chú. Chữ trang
/// đang chiếu không phải khối: nó dùng vùng `slide` của Cảnh.
public struct StageBlockRegion: Sendable, Hashable, Codable, Identifiable {
    /// Các khối đặt được (mọi khối của ``StageDisplayOptions/Block`` trừ `current`).
    public static let placeable: [StageDisplayOptions.Block] = StageDisplayOptions.Block.allCases.filter {
        $0 != .current
    }
    /// Khoảng cỡ chữ riêng của khối.
    public static let scaleRange: ClosedRange<Double> = 0.5...2

    public var id: UUID
    public var block: StageDisplayOptions.Block
    /// Theo tỉ lệ khung vẽ của Cảnh, như vùng thường.
    public var frame: UnitRect
    public var visible: Bool
    /// Cỡ chữ riêng của khối, nhân với cỡ ở Cài đặt › Màn hình nhắc. `nil` là 1.
    public var scale: Double?

    public init(
        id: UUID = UUID(), block: StageDisplayOptions.Block, frame: UnitRect, visible: Bool = true,
        scale: Double? = nil
    ) {
        self.id = id
        self.block = block
        self.frame = frame.clamped
        self.visible = visible
        self.scale = Self.validatedScale(scale)
    }

    /// Khung điểm ảnh của khối trên màn hình nhắc. Màn nhắc không có phần khuất nên khối tính theo cả khung vẽ, không
    /// qua ``OutputLook/placement(of:area:)`` của vùng thường.
    public func placement(canvas: PixelSize) -> PixelRect {
        frame.pixelRect(in: canvas)
    }

    /// Cỡ hiệu lực của khối (1 khi chưa đặt).
    public var effectiveScale: Double {
        scale ?? 1
    }

    /// Cỡ hợp lệ: số hữu hạn kẹp vào ``scaleRange``; không phải số thì `nil`.
    public static func validatedScale(_ scale: Double?) -> Double? {
        guard let scale, scale.isFinite else {
            return nil
        }
        return min(max(scale, scaleRange.lowerBound), scaleRange.upperBound)
    }

    /// Danh sách như Hệ thống dùng: bỏ khối `current`, mỗi loại khối một vùng (giữ cái đầu), khung kẹp vào khung vẽ.
    public static func normalized(_ blocks: [StageBlockRegion]) -> [StageBlockRegion] {
        var seen: Set<StageDisplayOptions.Block> = []
        var kept: [StageBlockRegion] = []
        for var block in blocks where block.block != .current && seen.insert(block.block).inserted {
            block.frame = block.frame.clamped
            block.scale = validatedScale(block.scale)
            kept.append(block)
        }
        return kept
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case block
        case frame
        case visible
        case scale
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            block: try container.decode(StageDisplayOptions.Block.self, forKey: .block),
            frame: try container.decode(UnitRect.self, forKey: .frame),
            visible: try container.decodeIfPresent(Bool.self, forKey: .visible) ?? true,
            scale: (try? container.decodeIfPresent(Double.self, forKey: .scale)) ?? nil)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(block, forKey: .block)
        try container.encode(frame, forKey: .frame)
        if !visible {
            try container.encode(visible, forKey: .visible)
        }
        try container.encodeIfPresent(scale, forKey: .scale)
    }

    /// Bộ khối mặc định: sáu khối theo vị trí của bố cục màn nhắc mặc định (khung 1920x1080), tính theo tỉ lệ nên co
    /// theo khung vẽ của Cảnh.
    public static func defaultSet() -> [StageBlockRegion] {
        let canvas = StageLayout.canvas
        func unit(_ rect: PixelRect) -> UnitRect {
            UnitRect(
                x: rect.x / canvas.width, y: rect.y / canvas.height, width: rect.width / canvas.width,
                height: rect.height / canvas.height)
        }
        let widgetY = 1080.0 - 8 - 212
        let frames: [(StageDisplayOptions.Block, PixelRect)] = [
            (.title, StageLayout.Region.title.frame),
            (.clock, StageLayout.Region.clock.frame),
            (.next, StageLayout.Region.next.frame),
            (.notes, StageLayout.Region.notes.frame),
            (.countdown, PixelRect(x: 1872 - 440, y: widgetY, width: 440, height: 212)),
            (.clip, PixelRect(x: 1872 - 440 - 24 - 440, y: widgetY, width: 440, height: 212)),
        ]
        return frames.map { block, rect in
            StageBlockRegion(
                id: UUID(hashing: "stage-block:default:\(block.rawValue)"), block: block, frame: unit(rect))
        }
    }
}

/// Đọc một khối, bỏ phần tử lạ (bản sau thêm khối mới) hay hỏng.
struct LossyStageBlock: Decodable {
    let value: StageBlockRegion?

    init(from decoder: any Decoder) throws {
        value = try? StageBlockRegion(from: decoder)
    }
}
