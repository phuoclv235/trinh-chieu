import Foundation

/// Kiểu chuyển của Sân khấu Zoom: trôi tới ô mới (mặc định), mờ chéo tại chỗ, hay cắt ngay.
public enum StageMotionStyle: String, Sendable, Hashable, Codable, CaseIterable {
    case glide
    case crossfade
    case cut

    public var title: String {
        switch self {
        case .glide: UIText.t("Trượt")
        case .crossfade: UIText.t("Mờ chéo")
        case .cut: UIText.t("Cắt")
        }
    }
}

/// Khe giữa các ô (và lề ngoài), theo bề rộng ô.
public enum StageGap: String, Sendable, Hashable, Codable, CaseIterable {
    case narrow
    case medium
    case wide

    public var title: String {
        switch self {
        case .narrow: UIText.t("Hẹp")
        case .medium: UIText.t("Vừa")
        case .wide: UIText.t("Rộng")
        }
    }

    /// `StageLayoutParameters.gapFraction`. Hẹp là mức tối thiểu để khung phóng không chồng nhau.
    public var fraction: Double {
        switch self {
        case .narrow: 0.05
        case .medium: 0.08
        case .wide: 0.12
        }
    }
}

/// Bo góc ô, theo cạnh ngắn của ô.
public enum StageCorner: String, Sendable, Hashable, Codable, CaseIterable {
    case square
    case soft
    case round

    public var title: String {
        switch self {
        case .square: UIText.t("Vuông")
        case .soft: UIText.t("Nhẹ")
        case .round: UIText.t("Tròn")
        }
    }

    public var fraction: Double {
        switch self {
        case .square: 0
        case .soft: 0.035
        case .round: 0.08
        }
    }
}

/// Chuyển động và dáng ô của Sân khấu Zoom mà người trực chỉnh ở Bảng Sân khấu (Phuoc 2026-12-10: "animation cho
/// khung zoom cố định hay có bảng chọn điều chỉnh trên app?"). Lưu theo máy và theo Bố cục sân khấu đã lưu.
public struct StageMotion: Sendable, Hashable, Codable {
    /// Tốc độ: Nhanh, Vừa (mặc định), Chậm. Kiểu Cắt thì bỏ qua.
    public var pace: StagePace
    public var style: StageMotionStyle
    public var gap: StageGap
    public var corner: StageCorner

    public init(
        pace: StagePace = .smooth, style: StageMotionStyle = .glide, gap: StageGap = .narrow,
        corner: StageCorner = .soft
    ) {
        self.pace = pace == .cut ? .smooth : pace
        self.style = style
        self.gap = gap
        self.corner = corner
    }

    public static let standard = StageMotion()

    /// Các tốc độ người trực chọn được (Cắt là một kiểu, không phải tốc độ).
    public static let paces: [StagePace] = [.fast, .smooth, .slow]

    /// `timing` với tốc độ và kiểu này.
    public func applied(to timing: StageTiming) -> StageTiming {
        var result = timing
        result.pace = style == .cut ? .cut : pace
        result.crossfades = style == .crossfade
        result.bounces = style == .glide
        return result
    }

    /// `parameters` với khe giữa ô này.
    public func applied(to parameters: StageLayoutParameters) -> StageLayoutParameters {
        var result = parameters
        result.gapFraction = gap.fraction
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case pace
        case style
        case gap
        case corner
    }

    /// Giải mã khoan dung: giá trị lạ (bản mới hơn thêm) về mặc định của trường đó.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            pace: (try? container.decodeIfPresent(StagePace.self, forKey: .pace)) ?? .smooth,
            style: (try? container.decodeIfPresent(StageMotionStyle.self, forKey: .style)) ?? .glide,
            gap: (try? container.decodeIfPresent(StageGap.self, forKey: .gap)) ?? .narrow,
            corner: (try? container.decodeIfPresent(StageCorner.self, forKey: .corner)) ?? .soft)
    }
}

extension StagePace {
    /// Tên trên Bảng Sân khấu.
    public var title: String {
        switch self {
        case .cut: UIText.t("Cắt")
        case .fast: UIText.t("Nhanh")
        case .smooth: UIText.t("Vừa")
        case .slow: UIText.t("Chậm")
        }
    }
}
