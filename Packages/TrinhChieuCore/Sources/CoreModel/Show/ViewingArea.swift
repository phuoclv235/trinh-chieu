import Foundation

/// Vùng xem chính của một đầu ra (TB.4): phần trên của khung vẽ mà người xem thấy rõ. Phần khuất phía dưới
/// (`bottomInset`, theo tỉ lệ chiều cao khung vẽ) bị đầu người, bục, nhạc cụ che: chỉ có nền kéo xuống, không có chữ,
/// người, phụ đề, logo.
///
/// Là cài đặt của đầu ra (một sự thật của hội trường), không của Cảnh đầu ra: cùng một cảnh dùng cho màn LED và cửa sổ
/// phát Zoom, mỗi nơi một vùng xem chính.
public struct ViewingArea: Sendable, Hashable, Codable {
    /// Phần khuất phía dưới lớn nhất nhận được.
    public static let maximumBottomInset = 0.5
    /// Chiều cao nhỏ nhất của vùng xem chính, điểm ảnh.
    public static let minimumHeight: Double = 16

    /// 0...0,5. Ngoài khoảng thì kẹp; không phải số thì 0.
    public var bottomInset: Double {
        didSet {
            bottomInset = Self.clamp(bottomInset)
        }
    }

    public init(bottomInset: Double) {
        self.bottomInset = Self.clamp(bottomInset)
    }

    /// Không có phần khuất.
    public static let full = ViewingArea(bottomInset: 0)
    /// Màn LED hội trường: cao 3 m, khuất 0,5 m dưới cùng.
    public static let hallLED = ViewingArea(bottomInset: 1.0 / 6.0)

    /// `true` khi không có phần khuất.
    public var isFull: Bool {
        bottomInset == 0
    }

    /// Khung điểm ảnh của vùng xem chính trong `canvas`: cả bề rộng, từ mép trên xuống. Không có phần khuất thì đúng
    /// bằng khung vẽ; có thì chiều cao làm tròn xuống số nguyên, tối thiểu 16 điểm ảnh (không quá khung vẽ).
    public func rect(in canvas: PixelSize) -> PixelRect {
        guard bottomInset > 0 else {
            return PixelRect(size: canvas)
        }
        // Cộng một chút để sai số dấu phẩy động không làm hụt một điểm ảnh (2160 × 5/6 là 1800, không phải 1799).
        let height = (canvas.height * (1 - bottomInset) + 1e-6).rounded(.down)
        let floor = min(Self.minimumHeight, canvas.height)
        return PixelRect(x: 0, y: 0, width: canvas.width, height: max(height, floor))
    }

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else {
            return 0
        }
        return min(max(value, 0), maximumBottomInset)
    }

    private enum CodingKeys: String, CodingKey {
        case bottomInset
    }

    /// Không bao giờ ném lỗi vì giá trị lạ: thiếu hay không phải số thì 0, ngoài khoảng thì kẹp.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let value = (try? container.decodeIfPresent(Double.self, forKey: .bottomInset)) ?? 0
        self.init(bottomInset: value)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bottomInset, forKey: .bottomInset)
    }
}

/// Vị trí thật của một vùng trên một đầu ra (TB.4).
public struct RegionPlacement: Sendable, Equatable {
    /// Nơi vẽ: vùng tràn xuống phần khuất thì kéo tới đáy khung vẽ.
    public var frame: PixelRect
    /// Nơi nội dung phải nằm trọn: luôn trong vùng xem chính (Sân khấu Zoom dàn khung người theo khung này).
    public var safeFrame: PixelRect

    public init(frame: PixelRect, safeFrame: PixelRect) {
        self.frame = frame
        self.safeFrame = safeFrame
    }

    /// Vẽ và giữ nội dung cùng một khung.
    public init(_ frame: PixelRect) {
        self.init(frame: frame, safeFrame: frame)
    }
}

extension LookComponent {
    /// Thành phần cho phép "Tràn xuống phần khuất": nền, mảng màu, ảnh, nguồn vào. Chữ, phụ đề, Clip, Lớp phủ không
    /// bao giờ xuống phần khuất.
    public var allowsBleed: Bool {
        switch self {
        case .background, .color, .image, .input:
            return true
        case .slide, .captions, .clip, .foreground:
            return false
        }
    }

    /// Mặc định của "Tràn xuống phần khuất": chỉ nền.
    public var bleedsByDefault: Bool {
        self == .background
    }
}

extension LookRegion {
    /// "Tràn xuống phần khuất" đang có hiệu lực: theo công tắc của vùng, thiếu thì theo mặc định của thành phần; thành
    /// phần không cho tràn thì luôn `false`.
    public var bleeds: Bool {
        component.allowsBleed && (bleed ?? component.bleedsByDefault)
    }
}

extension OutputLook {
    /// Ngưỡng coi mép dưới của vùng là chạm đáy khung (toạ độ đơn vị).
    static let bottomEdgeThreshold = 0.999

    /// Vùng xem chính thật dùng cho cảnh này trên đầu ra có `area`: cảnh bật "Dùng cả phần khuất" thì là cả khung vẽ.
    public func effectiveArea(_ area: ViewingArea) -> ViewingArea {
        usesBlindZone ? .full : area
    }

    /// Vị trí thật của `region` trên đầu ra có vùng xem chính `area`. Toạ độ đơn vị của vùng tính theo vùng xem chính;
    /// vùng tràn mà chạm đáy thì khung vẽ kéo tới đáy khung. Không có phần khuất (hoặc cảnh dùng cả phần khuất) thì
    /// cả hai khung là `region.frame` trên cả khung vẽ, y hệt trước TB.4.
    public func placement(of region: LookRegion, area: ViewingArea) -> RegionPlacement {
        let area = effectiveArea(area)
        guard !area.isFull else {
            return RegionPlacement(region.frame.pixelRect(in: canvasSize))
        }
        let view = area.rect(in: canvasSize)
        var safe = region.frame.pixelRect(in: PixelSize(width: view.width, height: view.height))
        safe.x += view.x
        safe.y += view.y
        guard region.bleeds, region.frame.y + region.frame.height >= Self.bottomEdgeThreshold else {
            return RegionPlacement(safe)
        }
        let frame = PixelRect(x: safe.x, y: safe.y, width: safe.width, height: canvasSize.height - safe.y)
        return RegionPlacement(frame: frame, safeFrame: safe)
    }

    /// Vị trí của phần "không có vùng thì phủ kín khung" (Clip, Lớp phủ, nguồn vào khi cảnh không có vùng cho nó):
    /// nội dung trong vùng xem chính; riêng nền (và tấm đen sau Clip) tràn tới đáy khung.
    public func implicitPlacement(for component: LookComponent, area: ViewingArea) -> RegionPlacement {
        let area = effectiveArea(area)
        let full = PixelRect(size: canvasSize)
        guard !area.isFull else {
            return RegionPlacement(full)
        }
        let view = area.rect(in: canvasSize)
        return RegionPlacement(frame: component.bleedsByDefault ? full : view, safeFrame: view)
    }
}
