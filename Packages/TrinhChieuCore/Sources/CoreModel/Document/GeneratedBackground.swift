import Foundation

// Tệp nguy hiểm: định dạng tệp (`media/<mã>.tcbg`, docs/dinh-dang-tep.md mục "Nền chuyển động"). Chỉ cộng thêm.

/// Nền chuyển động (N7, ĐC9): nền do Hệ thống tự vẽ bằng shader, không cần tệp video.
///
/// Là một media loại video có tệp mô tả `media/<mã>.tcbg` (JSON vài trăm byte) thay cho tệp video, nên mọi chỗ đang
/// cầm `MediaID` (lớp Nền, nền của trang và của Mẫu trình bày, Bảng bấm nhanh, hành động, Gói mang đi) dùng được ngay.
/// `SceneResolver` phát `RenderItem.video` như mọi video nền; lõi dựng hình nhìn đuôi `tcbg` để giao cho bộ vẽ shader.
///
/// Giải mã khoan dung như ``LookFilters``: khoá thiếu lấy mặc định, giá trị ngoài biên bị kẹp, kiểu lạ (bản Hệ thống
/// mới hơn ghi) rơi về ``Style/drift``, bộ màu rỗng dùng ``defaultPalette``. Chỉ tệp không đọc được thành JSON mới
/// là hỏng (``GeneratedBackgroundError``).
public struct GeneratedBackground: Sendable, Hashable, Codable {
    /// Đuôi tệp mô tả trong `media/`.
    public static let fileExtension = "tcbg"
    public static let currentSchemaVersion = 1
    /// Chu kỳ gốc của mọi kiểu (giây thời gian shader). Mọi hàm tuần hoàn trong shader có tần số là bội nguyên của
    /// `1 / basePeriod`, nên lấy dư theo chu kỳ này thì không có mối nối.
    public static let basePeriod: Double = 120
    /// Vị trí (giây thời gian thật từ lúc lên màn) của khung đứng yên trên hình gửi Zoom và của ảnh thu nhỏ.
    public static let stillPosition: Double = 12
    /// Số màu tối thiểu và tối đa của bộ màu.
    public static let paletteRange = 2...4

    /// Bốn kiểu, tiết chế, không chớp.
    public enum Style: String, Sendable, Hashable, Codable, CaseIterable {
        /// Chuyển màu chậm: các mảng màu lớn trôi rất chậm.
        case drift
        /// Vầng sáng: vài quầng sáng mềm lớn dần rồi tan.
        case glow
        /// Vân lụa: dải sóng mềm chạy ngang.
        case silk
        /// Bụi sáng: hạt sáng nhỏ trôi chậm trên nền chuyển màu.
        case dust

        /// Tên trên giao diện.
        public var displayName: String {
            switch self {
            case .drift: UIText.t("Chuyển màu chậm")
            case .glow: UIText.t("Vầng sáng")
            case .silk: UIText.t("Vân lụa")
            case .dust: UIText.t("Bụi sáng")
            }
        }

        /// Số nguyên gửi vào shader (giữ cố định, không đổi thứ tự).
        public var shaderIndex: Int32 {
            switch self {
            case .drift: 0
            case .glow: 1
            case .silk: 2
            case .dust: 3
            }
        }
    }

    public var schemaVersion: Int
    public var style: Style
    /// 2 đến 4 màu; màu đầu là màu nền chính. Kênh alpha bỏ qua khi vẽ (nền luôn đặc).
    public var palette: [RGBA]
    /// 0...2, mặc định 0,5; 0 là đứng yên.
    public var speed: Double
    /// 0...1, độ tương phản giữa các mảng màu, mặc định 0,5.
    public var depth: Double
    /// 0...0,8, làm tối để chữ nổi, mặc định 0,2.
    public var dim: Double
    /// 0...1, hạt mịn chống sọc màu trên LED, mặc định 0,3.
    public var grain: Double
    /// Hai nền cùng kiểu không giống hệt nhau.
    public var seed: UInt32
    /// Mặc định `true`: đứng yên trên Cửa sổ phát và hình gửi Zoom để chữ nét, nhẹ bộ mã hoá (đặc tả N7 mục 2.5).
    public var stillOnBroadcast: Bool

    public static let speedRange: ClosedRange<Double> = 0...2
    public static let depthRange: ClosedRange<Double> = 0...1
    public static let dimRange: ClosedRange<Double> = 0...0.8
    public static let grainRange: ClosedRange<Double> = 0...1

    /// Bộ màu khi tệp không có (Biển đêm).
    public static let defaultPalette: [RGBA] = [
        RGBA(red: 0x0B, green: 0x1A, blue: 0x2E), RGBA(red: 0x12, green: 0x3B, blue: 0x5C),
        RGBA(red: 0x1F, green: 0x6F, blue: 0x8B),
    ]

    public init(
        style: Style = .drift, palette: [RGBA] = GeneratedBackground.defaultPalette, speed: Double = 0.5,
        depth: Double = 0.5, dim: Double = 0.2, grain: Double = 0.3, seed: UInt32 = 0, stillOnBroadcast: Bool = true
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.style = style
        self.palette = Self.normalizedPalette(palette)
        self.speed = Self.clamp(speed, Self.speedRange, fallback: 0.5)
        self.depth = Self.clamp(depth, Self.depthRange, fallback: 0.5)
        self.dim = Self.clamp(dim, Self.dimRange, fallback: 0.2)
        self.grain = Self.clamp(grain, Self.grainRange, fallback: 0.3)
        self.seed = seed
        self.stillOnBroadcast = stillOnBroadcast
    }

    /// Đã kẹp mọi giá trị về biên (sau khi trình sửa đổi tay).
    public var normalized: GeneratedBackground {
        GeneratedBackground(
            style: style, palette: palette, speed: speed, depth: depth, dim: dim, grain: grain, seed: seed,
            stillOnBroadcast: stillOnBroadcast)
    }

    /// Nền đứng yên (tốc độ 0): cảnh có nó vẫn tính là đứng yên (``SceneActivity``).
    public var isStill: Bool { speed <= 0 }

    // MARK: - Thời gian

    /// Thời gian đưa vào shader, trong `0..<basePeriod`, sau `elapsed` giây thời gian thật từ lúc lên màn.
    ///
    /// Lấy dư bằng `Double` trước khi đổi sang `Float` cho GPU, nên chạy nhiều giờ không mất độ chính xác và không có
    /// mối nối. `elapsed` âm hoặc không hữu hạn coi như 0.
    public func shaderTime(elapsed: Double) -> Double {
        guard elapsed.isFinite, elapsed > 0, speed > 0 else { return 0 }
        let value = (elapsed * speed).truncatingRemainder(dividingBy: Self.basePeriod)
        return value < 0 ? value + Self.basePeriod : value
    }

    /// Chu kỳ lặp tính bằng giây thời gian thật. `nil` khi đứng yên.
    public var period: Double? {
        speed > 0 ? Self.basePeriod / speed : nil
    }

    // MARK: - Độ dễ đọc

    /// Độ sáng tương đối (WCAG) lớn nhất của nền sau khi làm tối, 0...1. Mảng sáng nhất có thể lên tới màu sáng nhất
    /// của bộ màu cộng phần "depth" đẩy lên; tính dè dặt bằng màu sáng nhất nhân `(1 − dim)`.
    public var peakLuminance: Double {
        let brightest = palette.map(Self.relativeLuminance).max() ?? 0
        return brightest * (1 - dim)
    }

    /// Tỉ lệ tương phản (WCAG) giữa màu chữ và mảng sáng nhất của nền.
    public func contrast(with text: RGBA) -> Double {
        Self.contrastRatio(Self.relativeLuminance(text), peakLuminance)
    }

    /// Ngưỡng tương phản tối thiểu để chữ thân dễ đọc.
    public static let minimumReadableContrast = 4.5

    /// Chữ màu `text` khó đọc trên nền này (dưới ``minimumReadableContrast``).
    public func isHardToRead(text: RGBA) -> Bool {
        contrast(with: text) < Self.minimumReadableContrast
    }

    public static func relativeLuminance(_ color: RGBA) -> Double {
        func channel(_ value: UInt8) -> Double {
            let c = Double(value) / 255
            return c <= 0.039_28 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(color.red) + 0.7152 * channel(color.green) + 0.0722 * channel(color.blue)
    }

    public static func contrastRatio(_ a: Double, _ b: Double) -> Double {
        let lighter = max(a, b)
        let darker = min(a, b)
        return (lighter + 0.05) / (darker + 0.05)
    }

    // MARK: - Mã hoá

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case style
        case palette
        case speed
        case depth
        case dim
        case grain
        case seed
        case stillOnBroadcast
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = GeneratedBackground()
        let rawStyle = (try? container.decodeIfPresent(String.self, forKey: .style)) ?? nil
        let colors = (try? container.decodeIfPresent([RGBA].self, forKey: .palette)) ?? nil
        func number(_ key: CodingKeys, _ value: Double) -> Double {
            ((try? container.decodeIfPresent(Double.self, forKey: key)) ?? nil) ?? value
        }
        self.init(
            style: rawStyle.flatMap(Style.init(rawValue:)) ?? fallback.style,
            palette: colors ?? fallback.palette,
            speed: number(.speed, fallback.speed),
            depth: number(.depth, fallback.depth),
            dim: number(.dim, fallback.dim),
            grain: number(.grain, fallback.grain),
            seed: ((try? container.decodeIfPresent(UInt32.self, forKey: .seed)) ?? nil) ?? 0,
            stillOnBroadcast: ((try? container.decodeIfPresent(Bool.self, forKey: .stillOnBroadcast)) ?? nil) ?? true)
        let version = ((try? container.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? nil) ?? 1
        schemaVersion = max(version, 1)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(style, forKey: .style)
        try container.encode(palette, forKey: .palette)
        try container.encode(speed, forKey: .speed)
        try container.encode(depth, forKey: .depth)
        try container.encode(dim, forKey: .dim)
        try container.encode(grain, forKey: .grain)
        try container.encode(seed, forKey: .seed)
        try container.encode(stillOnBroadcast, forKey: .stillOnBroadcast)
    }

    /// Đọc tệp `.tcbg`. Ném ``GeneratedBackgroundError`` khi tệp rỗng hoặc không phải đối tượng JSON.
    public static func decode(_ data: Data) throws -> GeneratedBackground {
        guard !data.isEmpty else { throw GeneratedBackgroundError.empty }
        do {
            return try JSONDecoder().decode(GeneratedBackground.self, from: data)
        } catch {
            throw GeneratedBackgroundError.unreadable
        }
    }

    /// Nội dung tệp `.tcbg` (khoá xếp thứ tự, dễ so sánh, dễ đọc).
    public func encodedFile() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Media có đuôi này là Nền chuyển động.
    public static func isGeneratedBackground(fileExtension: String) -> Bool {
        fileExtension.lowercased() == Self.fileExtension
    }

    // MARK: - Kẹp

    static func clamp(_ value: Double, _ range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    static func normalizedPalette(_ colors: [RGBA]) -> [RGBA] {
        guard !colors.isEmpty else { return defaultPalette }
        var result = colors.prefix(paletteRange.upperBound).map { RGBA(red: $0.red, green: $0.green, blue: $0.blue) }
        while result.count < paletteRange.lowerBound, let last = result.last {
            result.append(last)
        }
        return result
    }
}

/// Tệp `.tcbg` hỏng.
public enum GeneratedBackgroundError: Error, Sendable, Hashable {
    /// Tệp 0 byte.
    case empty
    /// Không phải đối tượng JSON (rác, cụt).
    case unreadable
}

// MARK: - Nền dựng sẵn

extension GeneratedBackground {
    /// Một Nền chuyển động dựng sẵn: mã media cố định để mọi thư viện dùng chung một mã.
    public struct BuiltIn: Sendable, Hashable, Identifiable {
        public var id: MediaID
        /// Tên tiếng Việt (tên gốc của media).
        public var name: String
        public var background: GeneratedBackground
    }

    private static func hex(_ value: String) -> RGBA {
        // Chuỗi viết sẵn trong mã, luôn đúng dạng; sai thì rơi về đen chứ không ép mở.
        (try? RGBA(hex: value)) ?? .black
    }

    /// 6 nền dựng sẵn (đặc tả N7 mục 2.2). Mã `7cb9000000xx` (12 ký tự hex, hợp lệ như mã media chép).
    public static let builtIns: [BuiltIn] = [
        BuiltIn(
            id: MediaID("7cb900000001"), name: UIText.t("Bình minh"),
            background: GeneratedBackground(
                style: .glow, palette: [hex("#2B1B2E"), hex("#8A4B4F"), hex("#A86448")], speed: 0.4, depth: 0.55,
                dim: 0.35, seed: 1)),
        BuiltIn(
            id: MediaID("7cb900000002"), name: UIText.t("Biển đêm"),
            background: GeneratedBackground(
                style: .drift, palette: defaultPalette, speed: 0.5, depth: 0.5, dim: 0.2, seed: 2)),
        BuiltIn(
            id: MediaID("7cb900000003"), name: UIText.t("Rừng thông"),
            background: GeneratedBackground(
                style: .silk, palette: [hex("#0E1F17"), hex("#1E4532"), hex("#4F7A55")], speed: 0.35, depth: 0.45,
                dim: 0.25, seed: 3)),
        BuiltIn(
            id: MediaID("7cb900000004"), name: UIText.t("Hoàng hôn"),
            background: GeneratedBackground(
                style: .drift, palette: [hex("#1E0F1F"), hex("#6B2A3A"), hex("#C2603F"), hex("#B5733F")],
                speed: 0.4, depth: 0.5, dim: 0.35, seed: 4)),
        BuiltIn(
            id: MediaID("7cb900000005"), name: UIText.t("Đá xám"),
            background: GeneratedBackground(
                style: .silk, palette: [hex("#141518"), hex("#2C2F35"), hex("#555A62")], speed: 0.3, depth: 0.4,
                dim: 0.2, seed: 5)),
        BuiltIn(
            id: MediaID("7cb900000006"), name: UIText.t("Tím nhung"),
            background: GeneratedBackground(
                style: .dust, palette: [hex("#160F24"), hex("#3B2160"), hex("#7A4FA8")], speed: 0.45, depth: 0.5,
                dim: 0.25, grain: 0.35, seed: 6)),
    ]

    /// Nền dựng sẵn theo mã, nếu `id` là một nền dựng sẵn.
    public static func builtIn(_ id: MediaID) -> BuiltIn? {
        builtIns.first { $0.id == id }
    }
}

// MARK: - Bộ màu theo Mẫu trình bày

/// Lấy bộ màu Nền chuyển động theo Mẫu trình bày (đặc tả N7 mục 2.2).
public enum GeneratedPalette {
    /// Bộ ba màu lấy tông từ màu nền và màu chữ thân của `theme`, hạ độ sáng tới khi tương phản với màu chữ thân đạt
    /// ít nhất ``GeneratedBackground/minimumReadableContrast`` (tính với `dim` mặc định 0,2).
    ///
    /// Chữ tối (Mẫu trình bày nền sáng) thì không thể làm nền tối hơn chữ: trả bộ màu sáng dịu, đã nâng sáng tới khi
    /// đạt ngưỡng tương phản với chữ tối.
    public static func derived(from theme: Theme, dim: Double = 0.2) -> [RGBA] {
        let text = theme.slots.body.style.color
        let base = theme.background.color ?? RGBA(red: 0x12, green: 0x1A, blue: 0x2A)
        let textIsLight = GeneratedBackground.relativeLuminance(text) > 0.4
        let seed = blend(base, text, 0.25)
        let candidates = [scale(base, 0.55), seed, blend(seed, text, 0.25)]
        if textIsLight {
            var factor = 1.0
            var palette = candidates
            for _ in 0..<40 {
                let probe = GeneratedBackground(palette: palette, dim: dim)
                if !probe.isHardToRead(text: text) { return probe.palette }
                factor *= 0.88
                palette = candidates.map { scale($0, factor) }
            }
            return GeneratedBackground(palette: candidates.map { scale($0, 0.1) }, dim: dim).palette
        }
        // Chữ tối: nền phải sáng; nâng về trắng tới khi màu TỐI nhất của bộ màu vẫn đủ tương phản với chữ.
        var mix = 0.5
        for _ in 0..<40 {
            let palette = candidates.map { blend($0, .white, mix) }
            let darkest = palette.map(GeneratedBackground.relativeLuminance).min() ?? 1
            let textLuminance = GeneratedBackground.relativeLuminance(text)
            if GeneratedBackground.contrastRatio(darkest * (1 - dim), textLuminance)
                >= GeneratedBackground.minimumReadableContrast
            {
                return palette
            }
            mix = min(1, mix + 0.05)
        }
        return [RGBA.white, RGBA.white]
    }

    static func scale(_ color: RGBA, _ factor: Double) -> RGBA {
        func c(_ v: UInt8) -> UInt8 { UInt8(max(0, min(255, (Double(v) * factor).rounded()))) }
        return RGBA(red: c(color.red), green: c(color.green), blue: c(color.blue))
    }

    static func blend(_ a: RGBA, _ b: RGBA, _ t: Double) -> RGBA {
        func c(_ x: UInt8, _ y: UInt8) -> UInt8 {
            UInt8(max(0, min(255, (Double(x) + (Double(y) - Double(x)) * t).rounded())))
        }
        return RGBA(red: c(a.red, b.red), green: c(a.green, b.green), blue: c(a.blue, b.blue))
    }
}
