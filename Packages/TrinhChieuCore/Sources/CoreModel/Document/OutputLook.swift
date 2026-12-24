import Foundation

// Tệp nguy hiểm: định dạng tệp `looks/<uuid>.json` (docs/dinh-dang-tep.md mục 10).

/// Cách dựng chữ của vùng trang chiếu (TV.2). Mã hoá JSON thành chuỗi; giá trị lạ đọc thành "co cả trang".
public enum SlideTextLayout: String, Sendable, Hashable, Codable {
    /// "Chữ dàn theo vùng": chỉ lấy chữ của trang, dàn lại cho vừa vùng (dải chữ dưới hình camera gửi lên Zoom).
    case band
}

/// Thành phần đặt được vào một vùng của Cảnh đầu ra. Mã hoá JSON với khoá phân biệt `"type"`.
public enum LookComponent: Sendable, Hashable, Codable {
    /// Nền của trang đang chiếu (màu, ảnh, video).
    case background
    /// Chữ và phần tử của trang đang chiếu.
    case slide
    /// Phụ đề phiên dịch trực tiếp (TP.1 PR 2).
    case captions
    /// Nguồn vào trực tiếp (TZ.3). Một nguồn đặt được ở nhiều vùng (TB.3).
    case input(InputSourceID)
    /// Nơi Lớp phủ của chế độ Trực tiếp hiện ra (T1.17, TB.3). Bố cục không có vùng này thì lớp phủ phủ kín khung vẽ.
    case foreground
    /// Nơi lớp Clip của chế độ Trực tiếp hiện ra (2026-12-03): trên chữ, dưới lớp phủ. Nhân bản được (clip nhỏ rõ phía
    /// trên, chính clip đó phủ kín làm tối, làm mờ phía dưới; dùng chung một lần giải mã). Bố cục không có vùng này
    /// thì clip phủ kín khung vẽ trên nền đen.
    case clip
    /// Ảnh cố định trong thư viện: logo, khung trang trí, ảnh PNG nền trong suốt (TB.3).
    case image(MediaID)
    /// Mảng màu: tấm nền sau chữ hoặc phụ đề (TB.3).
    case color(RGBA)

    /// Màu mặc định khi thêm mảng màu: đen, độ đục 60%.
    public static let defaultColor = RGBA(red: 0, green: 0, blue: 0, alpha: 153)

    /// Cách đặt mặc định: trang chiếu, lớp phủ, ảnh nằm trọn trong vùng; nền, nguồn vào, mảng màu phủ kín vùng.
    public var defaultFit: ContentFit {
        switch self {
        case .slide, .captions, .foreground, .clip, .image:
            return .fit
        case .background, .input, .color:
            return .fill
        }
    }

    /// Vai chỉ có một vùng trong một bố cục: nền, trang chiếu, phụ đề, lớp phủ. Ảnh, mảng màu, nguồn vào thêm được
    /// nhiều lần.
    public var isSingleRole: Bool {
        switch self {
        case .background, .slide, .captions, .foreground, .clip:
            return true
        case .input, .image, .color:
            return false
        }
    }

    /// Thành phần nhân bản được thành nhiều vùng: nền (một video nhỏ phía trên và chính video đó phủ kín, làm tối
    /// phía dưới; mọi vùng dùng chung một lần giải mã), nguồn vào, ảnh, mảng màu. Trang chiếu, phụ đề, lớp phủ chỉ một.
    public var allowsCopies: Bool {
        switch self {
        case .background, .clip, .input, .image, .color:
            return true
        case .slide, .captions, .foreground:
            return false
        }
    }

    /// Vai mang chữ (trang chiếu, phụ đề): không nhận làm mờ và lật ngang, để chữ lên màn không bao giờ nhoè hay ngược.
    public var carriesText: Bool {
        self == .slide || self == .captions
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case source
        case media
        case color
    }

    private enum Kind: String, Codable {
        case background
        case slide
        case captions
        case input
        case foreground
        case clip
        case image
        case color
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .background:
            self = .background
        case .slide:
            self = .slide
        case .captions:
            self = .captions
        case .input:
            self = .input(try container.decode(InputSourceID.self, forKey: .source))
        case .foreground:
            self = .foreground
        case .clip:
            self = .clip
        case .image:
            self = .image(try container.decode(MediaID.self, forKey: .media))
        case .color:
            self = .color(try container.decode(RGBA.self, forKey: .color))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .background:
            try container.encode(Kind.background, forKey: .type)
        case .slide:
            try container.encode(Kind.slide, forKey: .type)
        case .captions:
            try container.encode(Kind.captions, forKey: .type)
        case .input(let source):
            try container.encode(Kind.input, forKey: .type)
            try container.encode(source, forKey: .source)
        case .foreground:
            try container.encode(Kind.foreground, forKey: .type)
        case .clip:
            try container.encode(Kind.clip, forKey: .type)
        case .image(let media):
            try container.encode(Kind.image, forKey: .type)
            try container.encode(media, forKey: .media)
        case .color(let color):
            try container.encode(Kind.color, forKey: .type)
            try container.encode(color, forKey: .color)
        }
    }
}

/// Bộ lọc của một vùng (TB.3): cắt, chỉnh màu, làm mờ, bo góc, lật ngang, viền, đổ bóng. Độ mờ (`opacity`) nằm riêng
/// ở vùng.
///
/// Mã hoá JSON thành đối tượng; khoá thiếu lấy mặc định. Vùng không lọc gì thì không ghi khoá `filters`.
public struct LookFilters: Sendable, Hashable, Codable {
    /// Phần cắt bỏ ở mỗi cạnh của nội dung, theo tỉ lệ cạnh tương ứng, 0...0,45 (`[trên, phải, dưới, trái]`).
    public var crop: EdgeInsets
    /// -1...1, mặc định 0.
    public var brightness: Double
    /// 0...2, mặc định 1.
    public var contrast: Double
    /// 0...2, mặc định 1 (0 là đen trắng).
    public var saturation: Double
    /// 0...40, điểm ảnh ở khung vẽ cao 1080; mặc định 0.
    public var blurRadius: Double
    /// 0...0,5, tỉ lệ theo cạnh ngắn của vùng; mặc định 0.
    public var cornerRadius: Double
    public var flipHorizontal: Bool
    /// Độ dày viền nằm trong mép vùng, 0...20 điểm ảnh ở khung vẽ cao 1080; 0 là không viền.
    public var borderWidth: Double
    /// Màu viền, kể cả độ trong (alpha).
    public var borderColor: RGBA
    /// Độ mềm của bóng đổ, 0...80 điểm ảnh ở khung vẽ cao 1080; 0 là không bóng.
    public var shadowRadius: Double
    /// Bóng lệch xuống dưới, -40...40 điểm ảnh ở khung vẽ cao 1080.
    public var shadowOffset: Double
    /// Độ đậm của bóng, 0...1.
    public var shadowOpacity: Double

    public init(
        crop: EdgeInsets = .zero, brightness: Double = 0, contrast: Double = 1, saturation: Double = 1,
        blurRadius: Double = 0, cornerRadius: Double = 0, flipHorizontal: Bool = false, borderWidth: Double = 0,
        borderColor: RGBA = LookFilters.defaultBorderColor, shadowRadius: Double = 0, shadowOffset: Double = 12,
        shadowOpacity: Double = 0.45
    ) {
        self.crop = crop
        self.brightness = brightness
        self.contrast = contrast
        self.saturation = saturation
        self.blurRadius = blurRadius
        self.cornerRadius = cornerRadius
        self.flipHorizontal = flipHorizontal
        self.borderWidth = borderWidth
        self.borderColor = borderColor
        self.shadowRadius = shadowRadius
        self.shadowOffset = shadowOffset
        self.shadowOpacity = shadowOpacity
    }

    /// Viền trắng trong suốt nhẹ.
    public static let defaultBorderColor = RGBA(red: 255, green: 255, blue: 255, alpha: 90)

    /// Không lọc gì.
    public static let none = LookFilters()

    public static let maximumCrop = 0.45
    public static let brightnessRange: ClosedRange<Double> = -1...1
    public static let contrastRange: ClosedRange<Double> = 0...2
    public static let saturationRange: ClosedRange<Double> = 0...2
    public static let blurRange: ClosedRange<Double> = 0...40
    public static let cornerRange: ClosedRange<Double> = 0...0.5
    public static let borderRange: ClosedRange<Double> = 0...20
    public static let shadowRadiusRange: ClosedRange<Double> = 0...80
    public static let shadowOffsetRange: ClosedRange<Double> = -40...40

    public var isNone: Bool {
        self == .none
    }

    /// `true` khi đang làm mờ (tốn GPU nhất, giới hạn số lớp).
    public var blurs: Bool {
        blurRadius > 0
    }

    /// Mỗi thông số kẹp trong khoảng của nó; giá trị không phải số thành mặc định.
    public func clamped() -> LookFilters {
        func clamp(_ value: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback
        }
        let cropRange = 0...Self.maximumCrop
        return LookFilters(
            crop: EdgeInsets(
                top: clamp(crop.top, cropRange, 0), right: clamp(crop.right, cropRange, 0),
                bottom: clamp(crop.bottom, cropRange, 0), left: clamp(crop.left, cropRange, 0)),
            brightness: clamp(brightness, Self.brightnessRange, 0),
            contrast: clamp(contrast, Self.contrastRange, 1),
            saturation: clamp(saturation, Self.saturationRange, 1),
            blurRadius: clamp(blurRadius, Self.blurRange, 0),
            cornerRadius: clamp(cornerRadius, Self.cornerRange, 0),
            flipHorizontal: flipHorizontal,
            borderWidth: clamp(borderWidth, Self.borderRange, 0),
            borderColor: borderColor,
            shadowRadius: clamp(shadowRadius, Self.shadowRadiusRange, 0),
            shadowOffset: clamp(shadowOffset, Self.shadowOffsetRange, 12),
            shadowOpacity: clamp(shadowOpacity, 0...1, 0.45))
    }

    /// Bản kẹp và bỏ bộ lọc `component` không nhận: trang chiếu và phụ đề không làm mờ, không lật.
    public func clamped(for component: LookComponent) -> LookFilters {
        var filters = clamped()
        if component.carriesText {
            filters.blurRadius = 0
            filters.flipHorizontal = false
        }
        return filters
    }

    private enum CodingKeys: String, CodingKey {
        case crop
        case brightness
        case contrast
        case saturation
        case blurRadius
        case cornerRadius
        case flipHorizontal
        case borderWidth
        case borderColor
        case shadowRadius
        case shadowOffset
        case shadowOpacity
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let none = Self.none
        self.init(
            crop: try container.decodeIfPresent(EdgeInsets.self, forKey: .crop) ?? none.crop,
            brightness: try container.decodeIfPresent(Double.self, forKey: .brightness) ?? none.brightness,
            contrast: try container.decodeIfPresent(Double.self, forKey: .contrast) ?? none.contrast,
            saturation: try container.decodeIfPresent(Double.self, forKey: .saturation) ?? none.saturation,
            blurRadius: try container.decodeIfPresent(Double.self, forKey: .blurRadius) ?? none.blurRadius,
            cornerRadius: try container.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? none.cornerRadius,
            flipHorizontal: try container.decodeIfPresent(Bool.self, forKey: .flipHorizontal) ?? none.flipHorizontal,
            borderWidth: try container.decodeIfPresent(Double.self, forKey: .borderWidth) ?? none.borderWidth,
            borderColor: try container.decodeIfPresent(RGBA.self, forKey: .borderColor) ?? none.borderColor,
            shadowRadius: try container.decodeIfPresent(Double.self, forKey: .shadowRadius) ?? none.shadowRadius,
            shadowOffset: try container.decodeIfPresent(Double.self, forKey: .shadowOffset) ?? none.shadowOffset,
            shadowOpacity: try container.decodeIfPresent(Double.self, forKey: .shadowOpacity) ?? none.shadowOpacity)
    }

    /// Chỉ ghi thông số khác mặc định, để tệp gọn và dễ đọc.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let none = Self.none
        if crop != none.crop {
            try container.encode(crop, forKey: .crop)
        }
        if brightness != none.brightness {
            try container.encode(brightness, forKey: .brightness)
        }
        if contrast != none.contrast {
            try container.encode(contrast, forKey: .contrast)
        }
        if saturation != none.saturation {
            try container.encode(saturation, forKey: .saturation)
        }
        if blurRadius != none.blurRadius {
            try container.encode(blurRadius, forKey: .blurRadius)
        }
        if cornerRadius != none.cornerRadius {
            try container.encode(cornerRadius, forKey: .cornerRadius)
        }
        if flipHorizontal {
            try container.encode(flipHorizontal, forKey: .flipHorizontal)
        }
        if borderWidth != none.borderWidth {
            try container.encode(borderWidth, forKey: .borderWidth)
        }
        if borderColor != none.borderColor {
            try container.encode(borderColor, forKey: .borderColor)
        }
        if shadowRadius != none.shadowRadius {
            try container.encode(shadowRadius, forKey: .shadowRadius)
        }
        if shadowOffset != none.shadowOffset {
            try container.encode(shadowOffset, forKey: .shadowOffset)
        }
        if shadowOpacity != none.shadowOpacity {
            try container.encode(shadowOpacity, forKey: .shadowOpacity)
        }
    }
}

/// Một vùng của Cảnh đầu ra dành cho một thành phần.
public struct LookRegion: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var component: LookComponent
    /// Theo tỉ lệ khung vẽ của Cảnh đầu ra.
    public var frame: UnitRect
    public var visible: Bool
    /// Chỉ có nghĩa với trình soạn Cảnh đầu ra.
    public var locked: Bool
    /// Trang chiếu: `.fit` (trình soạn không cho `.fill`). Nền, nguồn vào: `.fill`.
    public var fit: ContentFit
    /// 0...1. Vẽ từ TB.3 PR 2.
    public var opacity: Double
    /// Tên người dùng đặt ("Logo góc phải"). `nil`: giao diện dùng tên theo loại.
    public var name: String?
    /// Bộ lọc của vùng (TB.3). Vẽ từ TB.3 PR 2.
    public var filters: LookFilters
    /// "Tràn xuống phần khuất" (TB.4). `nil`: theo mặc định của thành phần (chỉ nền tràn). Chỉ có nghĩa với nền, mảng
    /// màu, ảnh, nguồn vào; xem ``bleeds``.
    public var bleed: Bool?
    /// Cách dựng chữ (TV.2). `nil`: co cả trang như cũ. Chỉ có nghĩa với ``LookComponent/slide``; vùng khác bị
    /// ``OutputLook/repaired()`` bỏ.
    public var textLayout: SlideTextLayout?
    /// Tách nền (TV.5). `nil`: nguyên khung. Chỉ có nghĩa với ``LookComponent/input(_:)`` là camera; vùng khác bị
    /// ``OutputLook/repaired()`` bỏ. Chỉ thành thật khi camera của máy cho phép (``ShowContentProvider/allowsCutout(_:)``).
    public var cutout: InputCutout?
    /// Mức mờ phông (TV.6) khi `cutout == .blur`. `nil`: mức Vừa. Vùng khác bị ``OutputLook/repaired()`` bỏ.
    public var backdropBlur: BackdropBlur?

    public init(
        id: UUID = UUID(), component: LookComponent, frame: UnitRect = .full, visible: Bool = true,
        locked: Bool = false, fit: ContentFit? = nil, opacity: Double = 1, name: String? = nil,
        filters: LookFilters = .none, bleed: Bool? = nil, textLayout: SlideTextLayout? = nil,
        cutout: InputCutout? = nil, backdropBlur: BackdropBlur? = nil
    ) {
        self.id = id
        self.component = component
        self.frame = frame
        self.visible = visible
        self.locked = locked
        self.fit = fit ?? component.defaultFit
        self.opacity = opacity
        self.name = name
        self.filters = filters
        self.bleed = bleed
        self.textLayout = textLayout
        self.cutout = cutout
        self.backdropBlur = backdropBlur
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case component
        case frame
        case visible
        case locked
        case fit
        case opacity
        case name
        case filters
        case bleed
        case textLayout
        case cutout
        case backdropBlur
    }

    /// Trường tuỳ chọn thiếu thì lấy mặc định, để tệp viết tay ngắn gọn vẫn đọc được.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let component = try container.decode(LookComponent.self, forKey: .component)
        self.init(
            id: try container.decode(UUID.self, forKey: .id), component: component,
            frame: try container.decode(UnitRect.self, forKey: .frame),
            visible: try container.decodeIfPresent(Bool.self, forKey: .visible) ?? true,
            locked: try container.decodeIfPresent(Bool.self, forKey: .locked) ?? false,
            fit: try container.decodeIfPresent(ContentFit.self, forKey: .fit),
            opacity: try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1,
            name: try container.decodeIfPresent(String.self, forKey: .name),
            filters: try container.decodeIfPresent(LookFilters.self, forKey: .filters) ?? .none,
            bleed: try container.decodeIfPresent(Bool.self, forKey: .bleed),
            // Giá trị lạ (bản sau thêm cách dựng mới) đọc thành co cả trang, không từ chối cả bố cục.
            textLayout: (try? container.decodeIfPresent(SlideTextLayout.self, forKey: .textLayout)) ?? nil,
            // Giá trị lạ (bản sau thêm kiểu tách mới) đọc thành nguyên khung.
            cutout: (try? container.decodeIfPresent(InputCutout.self, forKey: .cutout)) ?? nil,
            backdropBlur: (try? container.decodeIfPresent(BackdropBlur.self, forKey: .backdropBlur)) ?? nil)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(component, forKey: .component)
        try container.encode(frame, forKey: .frame)
        try container.encode(visible, forKey: .visible)
        try container.encode(locked, forKey: .locked)
        try container.encode(fit, forKey: .fit)
        try container.encode(opacity, forKey: .opacity)
        try container.encodeIfPresent(name, forKey: .name)
        if !filters.isNone {
            try container.encode(filters, forKey: .filters)
        }
        // Chỉ ghi khi khác mặc định của thành phần (TB.4), để tệp cũ ghi lại không đổi.
        if let bleed, bleed != component.bleedsByDefault {
            try container.encode(bleed, forKey: .bleed)
        }
        // Chỉ ghi khi có (TV.2), để tệp cũ mở rồi lưu không đổi một byte.
        try container.encodeIfPresent(textLayout, forKey: .textLayout)
        // Chỉ ghi khi có (TV.5), cùng lý do.
        try container.encodeIfPresent(cutout, forKey: .cutout)
        // Chỉ ghi khi có (TV.6), cùng lý do.
        try container.encodeIfPresent(backdropBlur, forKey: .backdropBlur)
    }

    /// Vùng camera xin tách nền (bỏ phông hay mờ phông).
    public var isCameraCutout: Bool {
        guard cutout != nil, case .input(let id) = component else { return false }
        return id.isCamera
    }
}

/// Cảnh đầu ra: thành phần nào hiện ở đâu, lớn bao nhiêu, trên dưới thế nào trên một đầu ra.
public struct OutputLook: Sendable, Hashable, Codable, Identifiable {
    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    /// Điểm ảnh thật của đầu ra, ví dụ 1920x1080, 3840x2160 (màn LED của hội trường), 3840x1152.
    public var canvasSize: PixelSize
    /// Thứ tự mảng là thứ tự vẽ, dưới lên trên.
    public var regions: [LookRegion]
    /// Bố cục dựng sẵn: không sửa, không xoá, chỉ nhân bản. Không ghi ra đĩa.
    public var builtIn: Bool
    /// "Dùng cả phần khuất" (TB.4): cảnh đặt vùng trên cả khung vẽ, bỏ qua vùng xem chính của đầu ra (chiếu một video
    /// toàn màn mà chấp nhận bị che). Mặc định `false`; chỉ ghi ra tệp khi `true`.
    public var usesBlindZone: Bool
    /// Khối màn nhắc (TB.7): chỉ có nghĩa khi Cảnh dùng cho màn hình nhắc; LED, Cửa sổ phát, hình gửi Zoom, máy con bỏ
    /// qua. Rỗng: màn nhắc dựng như trước TB.7. Rỗng thì không ghi ra tệp; bản cũ bỏ qua trường lạ nên Cảnh vẫn đọc được.
    public var stageBlocks: [StageBlockRegion]

    public init(
        schemaVersion: Int = DocumentMigration.currentSchemaVersion, id: UUID = UUID(), name: String,
        canvasSize: PixelSize, regions: [LookRegion], builtIn: Bool = false, usesBlindZone: Bool = false,
        stageBlocks: [StageBlockRegion] = []
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.canvasSize = canvasSize
        self.regions = regions
        self.builtIn = builtIn
        self.usesBlindZone = usesBlindZone
        self.stageBlocks = StageBlockRegion.normalized(stageBlocks)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case name
        case canvasSize
        case regions
        case builtIn
        case usesBlindZone
        case stageBlocks
    }

    /// Khoá `usesBlindZone` (TB.4) thiếu thì `false`, nên tệp trước TB.4 đọc như cũ. `stageBlocks` (TB.7) đọc khoan
    /// dung từng phần tử: phần tử lạ, hỏng bị bỏ riêng, không từ chối cả Cảnh.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion),
            id: try container.decode(UUID.self, forKey: .id), name: try container.decode(String.self, forKey: .name),
            canvasSize: try container.decode(PixelSize.self, forKey: .canvasSize),
            regions: try container.decode([LookRegion].self, forKey: .regions),
            builtIn: try container.decode(Bool.self, forKey: .builtIn),
            usesBlindZone: try container.decodeIfPresent(Bool.self, forKey: .usesBlindZone) ?? false,
            stageBlocks: ((try? container.decodeIfPresent([LossyStageBlock].self, forKey: .stageBlocks)) ?? [])
                .compactMap(\.value))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(canvasSize, forKey: .canvasSize)
        try container.encode(regions, forKey: .regions)
        try container.encode(builtIn, forKey: .builtIn)
        if usesBlindZone {
            try container.encode(usesBlindZone, forKey: .usesBlindZone)
        }
        if !stageBlocks.isEmpty {
            try container.encode(stageBlocks, forKey: .stageBlocks)
        }
    }

    /// Vùng đầu tiên của thành phần, kể cả vùng đang ẩn.
    public func region(for component: LookComponent) -> LookRegion? {
        regions.first { $0.component == component }
    }

    /// Mọi vùng của thành phần theo thứ tự vẽ, kể cả vùng đang ẩn (một nguồn vào đặt ở nhiều chỗ, TB.3).
    public func regions(for component: LookComponent) -> [LookRegion] {
        regions.filter { $0.component == component }
    }

    /// Khung điểm ảnh của vùng phụ đề trong `canvas`. Bố cục không có vùng phụ đề thì dải dưới mặc định của TP.1:
    /// ngang cách mép 5%, đáy cách mép dưới 5%, cao 18%. Không tính vùng xem chính; bộ dựng cảnh dùng
    /// ``captionFrame(area:)``.
    public func captionFrame(canvas: PixelSize) -> PixelRect {
        (region(for: .captions)?.frame ?? Self.defaultCaptionFrame).pixelRect(in: canvas)
    }

    /// Khung điểm ảnh của vùng nguồn vào `id` trong `canvas`. Không có vùng thì phủ kín khung (mặc định của TZ.3).
    /// Không tính vùng xem chính; bộ dựng cảnh dùng ``inputPlacement(for:area:)``.
    public func inputFrame(for id: InputSourceID, canvas: PixelSize) -> PixelRect {
        (region(for: .input(id))?.frame ?? .full).pixelRect(in: canvas)
    }

    /// Khung điểm ảnh của vùng phụ đề trên khung vẽ của cảnh, trong vùng xem chính `area` (TB.4). Bố cục không có
    /// vùng phụ đề thì dải dưới mặc định của TP.1: ngang cách mép 5%, đáy cách đáy vùng xem chính 5%, cao 18%.
    public func captionFrame(area: ViewingArea) -> PixelRect {
        let fallback = LookRegion(
            id: Self.defaultCaptionRegionID, component: .captions, frame: Self.defaultCaptionFrame)
        return placement(of: region(for: .captions) ?? fallback, area: area).frame
    }

    /// Vị trí của vùng nguồn vào `id` (vùng đầu tiên) trên khung vẽ của cảnh, trong vùng xem chính `area` (TB.4).
    /// Không có vùng thì nội dung phủ kín vùng xem chính (mặc định của TZ.3).
    public func inputPlacement(for id: InputSourceID, area: ViewingArea) -> RegionPlacement {
        guard let region = region(for: .input(id)) else {
            return implicitPlacement(for: .input(id), area: area)
        }
        return placement(of: region, area: area)
    }

    /// Mã của vùng phụ đề mặc định khi bố cục không có vùng phụ đề (chỉ dùng để tính vị trí).
    static let defaultCaptionRegionID = UUID(hashing: "look:default-captions")

    /// Dải phụ đề mặc định (TP.1).
    public static let defaultCaptionFrame = UnitRect(x: 0.05, y: 0.77, width: 0.9, height: 0.18)

    // MARK: - Sửa khi đọc

    /// Kích thước khung vẽ nhỏ nhất nhận được mỗi chiều.
    public static let minimumCanvasSide: Double = 16

    /// Bản đã sửa cho đúng ràng buộc, cùng danh sách điều đã sửa (tiếng Việt, để ghi log). Không từ chối tệp:
    /// - khung vẽ không hợp lệ (nhỏ hơn 16 điểm ảnh, không phải số) thành 1920x1080;
    /// - trang chiếu, phụ đề, lớp phủ tối đa một vùng, vùng trùng sau bị bỏ (nền, ảnh, mảng màu, nguồn vào thì được);
    /// - mã vùng trùng thì cấp mã mới tất định;
    /// - khung vùng kẹp trong 0...1, rộng và cao tối thiểu 0,02; độ mờ kẹp trong 0...1;
    /// - bộ lọc kẹp theo ``LookFilters/clamped(for:)``;
    /// - cách dựng chữ (``LookRegion/textLayout``) trên vùng không phải trang chiếu bị bỏ.
    public func repaired() -> (look: OutputLook, fixes: [String]) {
        var look = self
        var fixes: [String] = []
        let side = Self.minimumCanvasSide
        let width = canvasSize.width
        let height = canvasSize.height
        if !(width.isFinite && height.isFinite && width >= side && height >= side) {
            look.canvasSize = .fullHD
            fixes.append(UIText.s("Khung vẽ %@x%@ không hợp lệ, dùng 1920x1080.", "\(width)", "\(height)"))
        }
        var seenComponents: Set<LookComponent> = []
        var seenIDs: Set<UUID> = []
        var kept: [LookRegion] = []
        for (index, original) in regions.enumerated() {
            var region = original
            guard region.component.allowsCopies || seenComponents.insert(region.component).inserted else {
                fixes.append(UIText.s("Bỏ vùng thứ %@: thành phần đã có vùng khác.", "\(index + 1)"))
                continue
            }
            if !seenIDs.insert(region.id).inserted {
                region.id = UUID(hashing: "look:\(id.uuidString):region:\(index)")
                seenIDs.insert(region.id)
                fixes.append(UIText.s("Vùng thứ %@ trùng mã, đã cấp mã mới.", "\(index + 1)"))
            }
            if !region.frame.isClamped {
                region.frame = region.frame.clamped
                fixes.append(UIText.s("Vùng thứ %@ ra ngoài khung hoặc quá nhỏ, đã kẹp lại.", "\(index + 1)"))
            }
            let opacity = region.opacity.isFinite ? min(max(region.opacity, 0), 1) : 1
            if opacity != region.opacity {
                region.opacity = opacity
                fixes.append(UIText.s("Độ mờ của vùng thứ %@ ngoài 0...1, đã kẹp lại.", "\(index + 1)"))
            }
            let filters = region.filters.clamped(for: region.component)
            if filters != region.filters {
                region.filters = filters
                fixes.append(UIText.s("Bộ lọc của vùng thứ %@ ngoài khoảng cho phép, đã kẹp lại.", "\(index + 1)"))
            }
            if region.textLayout != nil, region.component != .slide {
                region.textLayout = nil
                fixes.append(UIText.s("Vùng thứ %@ không phải trang chiếu, bỏ cách dựng chữ.", "\(index + 1)"))
            }
            if region.cutout != nil, !region.isCameraCutout {
                region.cutout = nil
                fixes.append(UIText.s("Vùng thứ %@ không phải camera, bỏ tách nền.", "\(index + 1)"))
            }
            if region.backdropBlur != nil, region.cutout != .blur {
                region.backdropBlur = nil
                fixes.append(UIText.s("Vùng thứ %@ không mờ phông, bỏ mức mờ.", "\(index + 1)"))
            }
            kept.append(region)
        }
        look.regions = kept
        return (look, fixes)
    }
}

// MARK: - Bố cục dựng sẵn

extension OutputLook {
    /// Các bố cục dựng sẵn, mã cố định trên mọi máy. Thêm bố cục mới vào cuối để thứ tự cũ không đổi.
    public enum BuiltIn: String, Sendable, CaseIterable {
        /// Nền và trang phủ kín, phụ đề dải dưới, nguồn vào phủ kín nằm giữa nền và trang.
        case fullScreen = "full-screen"
        /// Nguồn vào 62% bên trái, trang ở cột phải, phụ đề dưới vùng nguồn.
        case sourceLeft = "source-left"
        /// Nguồn vào phủ kín, trang ở dải dưới, phụ đề ngay trên dải trang.
        case sourceFull = "source-full"
        /// Trang ở phần trên 78%, phụ đề phần dưới (không bao giờ đè chữ bài).
        case textCaptions = "text-captions"
        /// Trang ở cột trái, nguồn vào 62% bên phải, phụ đề dưới vùng nguồn (đối xứng với ``sourceLeft``).
        case textLeft = "text-left"
        /// Trang ở nửa trên, phụ đề là một khung lớn ở nửa dưới (nhiều dòng phụ đề cùng lúc, không đè chữ bài).
        case captionBlock = "caption-block"
        /// Phụ đề là dải ở mép trên (không bị đầu người hay bục che), trang chiếu ở phần dưới.
        case captionsTop = "captions-top"
        /// Chỉ nền của trang (và phụ đề khi bật), không chữ bài, không nguồn vào: thường dùng cho hình gửi lên Zoom.
        case backgroundOnly = "background-only"
        /// Camera chính phủ kín, chữ dàn ở dải dưới (TV.2): hình gửi Zoom và bản ghi. Phụ đề ở mép trên.
        case cameraLowerThird = "camera-lower-third"
        /// Chỉ camera chính phủ kín, phụ đề dải dưới (TV.2).
        case cameraOnly = "camera-only"
        /// Trang chiếu bên trái dàn theo vùng, người tách nền đứng bên phải (TV.5, khuyến nghị cho buổi nhóm).
        case personBesideText = "person-beside-text"
        /// Trang chiếu phủ kín như thường, người tách nền đứng góc phải dưới (TV.5).
        case personOverSlide = "person-over-slide"

        public var id: UUID {
            UUID(hashing: "look:builtin:" + rawValue)
        }

        public var name: String {
            switch self {
            case .fullScreen:
                return UIText.t("Toàn màn")
            case .sourceLeft:
                return UIText.t("Nguồn bên trái, chữ bên phải")
            case .sourceFull:
                return UIText.t("Nguồn toàn màn, chữ dải dưới")
            case .textCaptions:
                return UIText.t("Chữ toàn màn, phụ đề dải dưới")
            case .textLeft:
                return UIText.t("Chữ bên trái, nguồn bên phải")
            case .captionBlock:
                return UIText.t("Chữ nửa trên, phụ đề khung lớn")
            case .captionsTop:
                return UIText.t("Phụ đề trên, chữ dưới")
            case .backgroundOnly:
                return UIText.t("Chỉ nền")
            case .cameraLowerThird:
                return UIText.t("Camera, chữ dải dưới")
            case .cameraOnly:
                return UIText.t("Chỉ camera")
            case .personBesideText:
                return UIText.t("Người cạnh chữ")
            case .personOverSlide:
                return UIText.t("Người trước trang chiếu")
            }
        }

        /// Vùng theo thứ tự vẽ, cùng số liệu với mẫu `design/looks.html`.
        var layout: [(LookComponent, UnitRect)] {
            let zoom = LookComponent.input(.zoomWindow)
            switch self {
            case .fullScreen:
                return [
                    (.background, .full), (zoom, .full), (.slide, .full),
                    (.captions, OutputLook.defaultCaptionFrame),
                ]
            case .sourceLeft:
                return [
                    (.background, .full), (zoom, UnitRect(x: 0.03, y: 0.03, width: 0.62, height: 0.62)),
                    (.slide, UnitRect(x: 0.66, y: 0.03, width: 0.32, height: 0.62)),
                    (.captions, UnitRect(x: 0.03, y: 0.68, width: 0.62, height: 0.18)),
                ]
            case .sourceFull:
                return [
                    (zoom, .full), (.slide, UnitRect(x: 0, y: 0.72, width: 1, height: 0.28)),
                    (.captions, UnitRect(x: 0.05, y: 0.56, width: 0.9, height: 0.15)),
                ]
            case .textCaptions:
                return [
                    (.background, .full), (.slide, UnitRect(x: 0, y: 0, width: 1, height: 0.78)),
                    (.captions, UnitRect(x: 0.05, y: 0.79, width: 0.9, height: 0.18)),
                ]
            case .textLeft:
                return [
                    (.background, .full), (zoom, UnitRect(x: 0.35, y: 0.03, width: 0.62, height: 0.62)),
                    (.slide, UnitRect(x: 0.03, y: 0.03, width: 0.31, height: 0.62)),
                    (.captions, UnitRect(x: 0.35, y: 0.68, width: 0.62, height: 0.18)),
                ]
            case .captionBlock:
                return [
                    (.background, .full), (.slide, UnitRect(x: 0.03, y: 0.03, width: 0.94, height: 0.44)),
                    (.captions, UnitRect(x: 0.03, y: 0.5, width: 0.94, height: 0.47)),
                ]
            case .captionsTop:
                return [
                    (.background, .full), (.captions, UnitRect(x: 0.03, y: 0.03, width: 0.94, height: 0.2)),
                    (.slide, UnitRect(x: 0.03, y: 0.26, width: 0.94, height: 0.71)),
                ]
            case .backgroundOnly:
                return [(.background, .full), (.captions, OutputLook.defaultCaptionFrame)]
            case .cameraLowerThird:
                // Nền dưới camera: chưa có camera thì nền trang hiện thay vì khung đen.
                return [
                    (.background, .full), (.input(.mainCamera), .full),
                    (.captions, UnitRect(x: 0.05, y: 0.04, width: 0.9, height: 0.15)),
                    (.slide, UnitRect(x: 0.05, y: 0.68, width: 0.9, height: 0.27)),
                ]
            case .cameraOnly:
                return [
                    (.background, .full), (.input(.mainCamera), .full), (.captions, OutputLook.defaultCaptionFrame),
                ]
            case .personBesideText:
                // Camera chạm đáy khung: người đứng "trên sàn", không lơ lửng.
                return [
                    (.background, .full), (.slide, UnitRect(x: 0.04, y: 0.10, width: 0.52, height: 0.80)),
                    (.input(.mainCamera), UnitRect(x: 0.56, y: 0.06, width: 0.44, height: 0.94)),
                    (.captions, OutputLook.defaultCaptionFrame),
                ]
            case .personOverSlide:
                return [
                    (.background, .full), (.slide, .full),
                    (.input(.mainCamera), UnitRect(x: 0.62, y: 0.30, width: 0.38, height: 0.70)),
                    (.captions, OutputLook.defaultCaptionFrame),
                ]
            }
        }

        /// Vùng trang chiếu dùng "Chữ dàn theo vùng".
        var textLayout: SlideTextLayout? {
            self == .cameraLowerThird || self == .personBesideText ? .band : nil
        }

        /// Vùng camera xin tách nền (TV.5).
        var cutout: InputCutout? {
            self == .personBesideText || self == .personOverSlide ? .person : nil
        }

        public func look(canvas: PixelSize) -> OutputLook {
            let regions = layout.enumerated().map { index, entry in
                LookRegion(
                    id: UUID(hashing: "look:builtin:\(rawValue):\(index)"), component: entry.0, frame: entry.1,
                    textLayout: entry.0 == .slide ? textLayout : nil,
                    cutout: entry.0 == .input(.mainCamera) ? cutout : nil)
            }
            return OutputLook(id: id, name: name, canvasSize: canvas, regions: regions, builtIn: true)
        }
    }

    /// Mã của bố cục "Toàn màn", dùng khi đầu ra chưa chọn bố cục.
    public static var fullScreenID: UUID {
        BuiltIn.fullScreen.id
    }

    /// Bố cục "Toàn màn" trên khung vẽ `canvas`.
    public static func fullScreen(canvas: PixelSize) -> OutputLook {
        BuiltIn.fullScreen.look(canvas: canvas)
    }

    /// Các bố cục dựng sẵn sinh theo khung vẽ.
    public static func builtIns(canvas: PixelSize) -> [OutputLook] {
        BuiltIn.allCases.map { $0.look(canvas: canvas) }
    }

    /// Bố cục dựng sẵn có mã `id`, hoặc `nil`.
    public static func builtIn(id: UUID, canvas: PixelSize) -> OutputLook? {
        BuiltIn.allCases.first { $0.id == id }?.look(canvas: canvas)
    }
}
