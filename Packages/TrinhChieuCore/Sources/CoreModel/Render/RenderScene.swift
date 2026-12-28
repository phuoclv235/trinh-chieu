import Foundation

// Hợp đồng giữa lõi và lõi dựng hình (tệp nguy hiểm, xem docs/kien-truc.md mục 5).
// Mọi kiểu ở đây Codable, không chứa đường dẫn tệp hay giá trị phụ thuộc máy, để gửi được sang máy khác.

/// Cảnh cần vẽ cho một đầu ra.
public struct RenderScene: Sendable, Equatable, Codable {
    /// Tăng dần mỗi lần xuất.
    public var revision: UInt64
    /// Kích thước khung vẽ của mẫu, ví dụ 1920x1080.
    public var canvasSize: PixelSize
    /// Các lớp theo thứ tự vẽ, dưới lên trên.
    public var layers: [RenderLayer]
    /// Cách chuyển từ cảnh trước sang cảnh này.
    public var transition: TransitionSpec
    /// Số lần "cắt nốt ngay" từ lúc mở app (bấm F1 hay phím xoá lần nữa khi đang mờ). Số này đổi thì bộ trộn kết thúc
    /// ngay mọi chuyển cảnh đang chạy. Tách khỏi `transition`: `cut` cũng đi kèm các lần xuất không liên quan (Đồng hồ,
    /// lời nhắn), những lần đó không được làm đứt lượt mờ. Mọi cảnh sau đó mang tiếp số này, nên cảnh "cắt nốt" bị cảnh
    /// sau đè trước khi vẽ thì vẫn cắt. `nil`: chưa lần nào, không ghi ra JSON; bộ vẽ cũ bỏ qua.
    public var cutSerial: UInt64?
    /// Morph lớp khi lớp chỉ đổi chỗ, đổi cỡ (Phuoc chọn A 2026-12-28, ``LayerMorph``): trượt và co giãn từ chỗ cũ
    /// sang chỗ mới thay vì nhảy. `nil`: không morph (màn hình nhắc, bộ vẽ cũ); không ghi ra JSON, bộ vẽ cũ bỏ qua.
    public var morph: LayerMorph?

    public init(
        revision: UInt64 = 0, canvasSize: PixelSize, layers: [RenderLayer], transition: TransitionSpec = .cut,
        cutSerial: UInt64? = nil, morph: LayerMorph? = nil
    ) {
        self.cutSerial = cutSerial
        self.morph = morph
        self.revision = revision
        self.canvasSize = canvasSize
        self.layers = layers
        self.transition = transition
    }

    /// Mã nội dung cố định của lớp nền đen trong cảnh trống.
    public static let emptyContentID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// Cảnh nền đen trống.
    public static func empty(canvas: PixelSize) -> RenderScene {
        let black = RenderItem.color(.black, frame: PixelRect(size: canvas))
        let layer = RenderLayer(kind: .background, contentID: emptyContentID, items: [black])
        return RenderScene(canvasSize: canvas, layers: [layer])
    }
}

/// Lớp trong bộ trộn, theo thứ tự vẽ dưới lên trên. `clip` (2026-12-03): clip ghim từ khung Media, trên chữ, dưới
/// lớp phủ. `zoom` (T1.25, Phuoc 2026-12-15): nguồn vào đang ghim (Zoom, cửa sổ, màn hình), trên chữ, dưới Clip.
/// Thứ tự khai báo là thứ tự chồng (bộ trộn xếp lớp đang biến mất theo thứ tự này): thêm loại mới phải đặt đúng tầng.
public enum LayerKind: String, Sendable, Hashable, Codable, CaseIterable {
    case background
    case slide
    case zoom
    case clip
    case overlay
    case message
    case mask
}

/// Một lớp của cảnh.
///
/// `key` và `effects` có từ TB.3, cộng thêm: `nil` thì không ghi ra JSON, nên cảnh không dùng chúng giống hệt trước.
public struct RenderLayer: Sendable, Equatable, Codable {
    public var kind: LayerKind
    /// Đổi khi nội dung đổi; dùng để quyết định chuyển cảnh theo lớp.
    public var contentID: UUID
    public var items: [RenderItem]
    /// Mã khe của lớp trong bộ trộn. `nil`: khe theo `kind` như trước. Khác `nil`: khe riêng (mã vùng của Cảnh đầu
    /// ra), để một cảnh có nhiều lớp cùng `kind` và mỗi lớp tự hoà tan khi `contentID` của nó đổi.
    public var key: UUID?
    /// Bộ lọc áp lên cả lớp sau khi vẽ các mục của nó. `nil`: không lọc.
    public var effects: LayerEffects?
    /// Cách lớp này hiện, ẩn và đổi nội dung (TB.5). `nil`: theo chuyển cảnh của cảnh như trước. Chỉ có nghĩa với
    /// lớp có `key`. Không ghi ra JSON khi `nil`; bộ giải mã cũ gặp khoá này thì bỏ qua (lớp vẫn vẽ, không chuyển động).
    public var motion: LayerMotion?
    /// Hiệu ứng chữ khi lớp đổi `contentID` (TE.1): chỉ lớp Trang chiếu mang, lấy từ Mẫu trình bày. `nil`: theo chuyển
    /// cảnh như trước. Không ghi ra JSON khi `nil`; bộ vẽ cũ bỏ qua (về mờ chéo).
    public var textMotion: TextMotion?

    public init(
        kind: LayerKind, contentID: UUID, items: [RenderItem], key: UUID? = nil, effects: LayerEffects? = nil,
        motion: LayerMotion? = nil, textMotion: TextMotion? = nil
    ) {
        self.kind = kind
        self.contentID = contentID
        self.items = items
        self.key = key
        self.effects = effects
        self.motion = motion
        self.textMotion = textMotion
    }
}

/// Chuyển động riêng của một lớp có `key` (TB.5): chạy khi lớp mới xuất hiện, biến mất, hoặc đổi `contentID`; cả cảnh
/// vẫn có thể là `cut`. Đường cong `cubic-bezier(0.2, 0.8, 0.2, 1)`.
public struct LayerMotion: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        /// Mờ chéo.
        case dissolve
        /// Nội dung cũ trượt lên ra, mới trượt lên vào, cắt trong khung các mục của lớp.
        case roll
        /// Nội dung mới từ 150% về 100%, mờ vào.
        case pop
        /// Hiện: 82% lên 100%, mờ vào; ẩn thì ngược lại.
        case zoom
        /// Hiện: trượt lên 18% chiều cao lớp, mờ vào; ẩn thì ngược lại.
        case rise
    }

    public var kind: Kind
    /// Giây, kẹp 0...1; không phải số thì 0.
    public var duration: Double {
        didSet { duration = Self.clamp(duration) }
    }

    public init(kind: Kind, duration: Double) {
        self.kind = kind
        self.duration = Self.clamp(duration)
    }

    /// Thời lượng khi lớp biến mất: 0,38 / 0,52 của thời lượng hiện (mẫu TB.5 đã duyệt).
    public var hideDuration: Double {
        duration * 0.38 / 0.52
    }

    private enum CodingKeys: String, CodingKey {
        case kind, duration
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(Kind.self, forKey: .kind)
        duration = Self.clamp(try container.decode(Double.self, forKey: .duration))
    }

    private static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}

/// Bộ lọc của một lớp (TB.3), tính sẵn theo điểm ảnh của khung vẽ thật. Cắt và lật không nằm ở đây: chúng là vùng
/// nguồn (`source`) của từng mục ảnh, video, nguồn vào.
public struct LayerEffects: Sendable, Equatable, Codable {
    /// 0...1.
    public var opacity: Double
    /// Chỉnh màu; `nil` là giữ nguyên.
    public var colorAdjust: ColorAdjust?
    /// Bán kính làm mờ Gauss, điểm ảnh của khung vẽ thật; 0 là không mờ.
    public var blurRadius: Double
    /// Bán kính bo góc của `clip`, điểm ảnh; 0 là góc vuông.
    public var cornerRadius: Double
    /// Vùng của lớp: bo góc theo vùng này, làm mờ không lan ra ngoài, phần ngoài vùng bị cắt. `nil`: cả khung vẽ.
    public var clip: PixelRect?
    /// Viền nằm trong mép `clip`. `nil`: không viền.
    public var border: LayerBorder?
    /// Bóng đổ dưới `clip`. `nil`: không bóng.
    public var shadow: LayerShadow?

    public init(
        opacity: Double = 1, colorAdjust: ColorAdjust? = nil, blurRadius: Double = 0, cornerRadius: Double = 0,
        clip: PixelRect? = nil, border: LayerBorder? = nil, shadow: LayerShadow? = nil
    ) {
        self.opacity = opacity
        self.colorAdjust = colorAdjust
        self.blurRadius = blurRadius
        self.cornerRadius = cornerRadius
        self.clip = clip
        self.border = border
        self.shadow = shadow
    }
}

/// Viền của một lớp, điểm ảnh của khung vẽ thật.
public struct LayerBorder: Sendable, Hashable, Codable {
    public var width: Double
    public var color: RGBA

    public init(width: Double, color: RGBA) {
        self.width = width
        self.color = color
    }
}

/// Bóng đổ mềm của một lớp, điểm ảnh của khung vẽ thật.
public struct LayerShadow: Sendable, Hashable, Codable {
    /// Độ mềm (bề rộng vùng nhoè ở mép bóng).
    public var radius: Double
    /// Lệch xuống dưới.
    public var offset: Double
    /// 0...1.
    public var opacity: Double

    public init(radius: Double, offset: Double, opacity: Double) {
        self.radius = radius
        self.offset = offset
        self.opacity = opacity
    }
}

/// Chỉnh màu của một lớp: sáng cộng thêm (-1...1), tương phản và bão hoà nhân (0...2, 1 là giữ nguyên).
public struct ColorAdjust: Sendable, Hashable, Codable {
    public var brightness: Double
    public var contrast: Double
    public var saturation: Double

    public init(brightness: Double = 0, contrast: Double = 1, saturation: Double = 1) {
        self.brightness = brightness
        self.contrast = contrast
        self.saturation = saturation
    }
}

/// Một thứ cần vẽ trong lớp. Mã hoá JSON với khoá phân biệt `"type"`.
public enum RenderItem: Sendable, Equatable, Codable {
    case color(RGBA, frame: PixelRect)
    case image(MediaRef, frame: PixelRect, fit: ContentFit)
    case video(VideoRef, frame: PixelRect, fit: ContentFit)
    case text(TextBlock, frame: PixelRect)
    /// Nguồn vào trực tiếp (cửa sổ Zoom, sau này camera, NDI), TZ.3. Bộ giải mã cũ gặp `"type": "input"` sẽ lỗi:
    /// đây là thay đổi hợp đồng có thêm case.
    case input(InputRef, frame: PixelRect, fit: ContentFit)

    private enum CodingKeys: String, CodingKey {
        case type
        case color
        case media
        case video
        case text
        case input
        case frame
        case fit
    }

    private enum Kind: String, Codable {
        case color
        case image
        case video
        case text
        case input
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let frame = try container.decode(PixelRect.self, forKey: .frame)
        switch try container.decode(Kind.self, forKey: .type) {
        case .color:
            self = .color(try container.decode(RGBA.self, forKey: .color), frame: frame)
        case .image:
            let media = try container.decode(MediaRef.self, forKey: .media)
            self = .image(media, frame: frame, fit: try container.decode(ContentFit.self, forKey: .fit))
        case .video:
            let video = try container.decode(VideoRef.self, forKey: .video)
            self = .video(video, frame: frame, fit: try container.decode(ContentFit.self, forKey: .fit))
        case .text:
            self = .text(try container.decode(TextBlock.self, forKey: .text), frame: frame)
        case .input:
            let input = try container.decode(InputRef.self, forKey: .input)
            self = .input(input, frame: frame, fit: try container.decode(ContentFit.self, forKey: .fit))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .color(let color, let frame):
            try container.encode(Kind.color, forKey: .type)
            try container.encode(color, forKey: .color)
            try container.encode(frame, forKey: .frame)
        case .image(let media, let frame, let fit):
            try container.encode(Kind.image, forKey: .type)
            try container.encode(media, forKey: .media)
            try container.encode(frame, forKey: .frame)
            try container.encode(fit, forKey: .fit)
        case .video(let video, let frame, let fit):
            try container.encode(Kind.video, forKey: .type)
            try container.encode(video, forKey: .video)
            try container.encode(frame, forKey: .frame)
            try container.encode(fit, forKey: .fit)
        case .text(let text, let frame):
            try container.encode(Kind.text, forKey: .type)
            try container.encode(text, forKey: .text)
            try container.encode(frame, forKey: .frame)
        case .input(let input, let frame, let fit):
            try container.encode(Kind.input, forKey: .type)
            try container.encode(input, forKey: .input)
            try container.encode(frame, forKey: .frame)
            try container.encode(fit, forKey: .fit)
        }
    }
}

/// Tham chiếu một nguồn vào trực tiếp. Chỉ có nghĩa trên máy đang có nguồn đó; nút trình chiếu không có nguồn thì
/// giữ khung cuối của lớp (truyền hình sang nút là việc của 2b).
public struct InputRef: Sendable, Hashable, Codable {
    public var id: InputSourceID
    /// Vùng cắt trên hình nguồn, toạ độ chuẩn hoá 0...1. Mặc định toàn hình.
    public var crop: UnitRect

    /// Vùng nguồn của lớp (TB.3): phần hình lấy ra sau `crop`, theo tỉ lệ 0...1 của phần đã cắt; bề rộng âm là lật
    /// ngang. `nil`: toàn phần, không lật. Không ghi ra JSON khi `nil`.
    public var source: UnitRect?

    /// Tách nền (TV.5): `nil` vẽ nguyên khung như cũ. `.person` thì mục `.input` này **không đục**, kể cả khi phủ kín
    /// khung vẽ; `.blur` (TV.6) vẫn đục vì phông chỉ bị làm mờ. Lõi dựng hình chưa có mặt nạ (máy con, bản cũ) vẫn vẽ
    /// nguyên khung. Không ghi ra JSON khi `nil`.
    public var cutout: InputCutout?

    /// Mức mờ phông khi `cutout == .blur` (TV.6). `nil`: mức Vừa. Không ghi ra JSON khi `nil`.
    public var backdropBlur: BackdropBlur?

    public init(
        id: InputSourceID, crop: UnitRect = .full, source: UnitRect? = nil, cutout: InputCutout? = nil,
        backdropBlur: BackdropBlur? = nil
    ) {
        self.id = id
        self.crop = crop.clamped
        self.source = source
        self.cutout = cutout
        self.backdropBlur = backdropBlur
    }

    /// Mức mờ phông thật khi vẽ: chỉ có nghĩa khi `cutout == .blur`.
    public var effectiveBackdropBlur: BackdropBlur? {
        cutout == .blur ? (backdropBlur ?? .medium) : nil
    }

    // Mã hoá viết tay (TV.5): ba khoá cũ ghi đúng như bản tự sinh trước đây (cảnh cũ giống từng byte); `cutout` chỉ ghi
    // khi khác `nil`, giá trị lạ đọc thành `nil` để không làm hỏng cả cảnh.
    private enum CodingKeys: String, CodingKey {
        case id, crop, source, cutout, backdropBlur
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(InputSourceID.self, forKey: .id)
        crop = try container.decode(UnitRect.self, forKey: .crop)
        source = try container.decodeIfPresent(UnitRect.self, forKey: .source)
        cutout = (try? container.decodeIfPresent(InputCutout.self, forKey: .cutout)) ?? nil
        backdropBlur = (try? container.decodeIfPresent(BackdropBlur.self, forKey: .backdropBlur)) ?? nil
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(crop, forKey: .crop)
        try container.encodeIfPresent(source, forKey: .source)
        try container.encodeIfPresent(cutout, forKey: .cutout)
        try container.encodeIfPresent(backdropBlur, forKey: .backdropBlur)
    }
}

/// Kiểu tách nền của một nguồn vào (TV.5, TV.6). Bản cũ gặp giá trị lạ thì đọc thành `nil` (nguyên khung).
public enum InputCutout: String, Sendable, Hashable, Codable {
    /// Giữ người, bỏ phông.
    case person
    /// Giữ người nét, làm mờ phông phía sau (TV.6), dùng chung mặt nạ của bộ tách người. Vùng vẫn đục.
    case blur
}

/// Mức mờ phông camera (TV.6). Bán kính tính ở khung 1080 dòng, đổi theo cỡ khung thật; phông tối đi một chút để
/// người nổi hơn.
public enum BackdropBlur: String, Sendable, Hashable, Codable, CaseIterable {
    case light
    case medium
    case strong

    /// Bán kính nhoè (điểm ảnh) ở khung cao 1080.
    public var radiusAt1080: Double {
        switch self {
        case .light: return 12
        case .medium: return 24
        case .strong: return 40
        }
    }

    /// Bán kính nhoè cho khung cao `height` điểm ảnh.
    public func radius(forHeight height: Double) -> Double {
        guard height.isFinite, height > 0 else { return 0 }
        return radiusAt1080 * height / 1080
    }

    /// Hệ số nhân độ sáng của phông đã mờ.
    public static let darken = 0.85
}

/// Kiểu chữ đã giải xong (không còn tham chiếu tới mẫu), mọi trường bắt buộc.
public struct ResolvedTextStyle: Sendable, Hashable, Codable {
    public var fontFamily: String
    public var fontWeight: Int
    public var fontSize: Double
    public var color: RGBA
    public var alignment: TextAlignment
    public var verticalAlignment: VerticalAlignment
    public var lineHeight: Double
    public var letterSpacing: Double
    public var stroke: TextStroke
    public var shadow: TextShadow
    public var box: TextBox
    /// Chữ số rộng bằng nhau (TD.5): ô chữ có đồng hồ, đếm ngược không nhảy ngang mỗi giây. Mặc định `false`; không ghi
    /// ra JSON khi `false`, nên cảnh cũ mã hoá giống hệt.
    public var tabularDigits: Bool = false

    public init(
        fontFamily: String, fontWeight: Int, fontSize: Double, color: RGBA, alignment: TextAlignment,
        verticalAlignment: VerticalAlignment, lineHeight: Double, letterSpacing: Double, stroke: TextStroke,
        shadow: TextShadow, box: TextBox
    ) {
        self.fontFamily = fontFamily
        self.fontWeight = fontWeight
        self.fontSize = fontSize
        self.color = color
        self.alignment = alignment
        self.verticalAlignment = verticalAlignment
        self.lineHeight = lineHeight
        self.letterSpacing = letterSpacing
        self.stroke = stroke
        self.shadow = shadow
        self.box = box
    }

    /// Lấy các trường vẽ từ một `TextStyle` (bỏ `transform`, `autoFit`, `maxLines` vì `TextBlock` mang riêng).
    public init(_ style: TextStyle) {
        self.init(
            fontFamily: style.fontFamily, fontWeight: style.fontWeight, fontSize: style.fontSize, color: style.color,
            alignment: style.alignment, verticalAlignment: style.verticalAlignment, lineHeight: style.lineHeight,
            letterSpacing: style.letterSpacing, stroke: style.stroke, shadow: style.shadow, box: style.box
        )
    }

    private enum CodingKeys: String, CodingKey {
        case fontFamily
        case fontWeight
        case fontSize
        case color
        case alignment
        case verticalAlignment
        case lineHeight
        case letterSpacing
        case stroke
        case shadow
        case box
        case tabularDigits
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fontFamily = try container.decode(String.self, forKey: .fontFamily)
        fontWeight = try container.decode(Int.self, forKey: .fontWeight)
        fontSize = try container.decode(Double.self, forKey: .fontSize)
        color = try container.decode(RGBA.self, forKey: .color)
        alignment = try container.decode(TextAlignment.self, forKey: .alignment)
        verticalAlignment = try container.decode(VerticalAlignment.self, forKey: .verticalAlignment)
        lineHeight = try container.decode(Double.self, forKey: .lineHeight)
        letterSpacing = try container.decode(Double.self, forKey: .letterSpacing)
        stroke = try container.decode(TextStroke.self, forKey: .stroke)
        shadow = try container.decode(TextShadow.self, forKey: .shadow)
        box = try container.decode(TextBox.self, forKey: .box)
        tabularDigits = try container.decodeIfPresent(Bool.self, forKey: .tabularDigits) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(fontFamily, forKey: .fontFamily)
        try container.encode(fontWeight, forKey: .fontWeight)
        try container.encode(fontSize, forKey: .fontSize)
        try container.encode(color, forKey: .color)
        try container.encode(alignment, forKey: .alignment)
        try container.encode(verticalAlignment, forKey: .verticalAlignment)
        try container.encode(lineHeight, forKey: .lineHeight)
        try container.encode(letterSpacing, forKey: .letterSpacing)
        try container.encode(stroke, forKey: .stroke)
        try container.encode(shadow, forKey: .shadow)
        try container.encode(box, forKey: .box)
        if tabularDigits {
            try container.encode(tabularDigits, forKey: .tabularDigits)
        }
    }
}

/// Khối chữ cần vẽ.
public struct TextBlock: Sendable, Equatable, Codable {
    /// Chuỗi NFC, đã áp `transform` (ví dụ chữ hoa).
    public var string: String
    public var style: ResolvedTextStyle
    public var autoFit: AutoFit
    public var maxLines: Int?

    public init(string: String, style: ResolvedTextStyle, autoFit: AutoFit, maxLines: Int? = nil) {
        self.string = string
        self.style = style
        self.autoFit = autoFit
        self.maxLines = maxLines
    }
}

/// Tham chiếu media. **Không** chứa đường dẫn: mỗi máy tự tìm tệp qua `MediaLocator`.
public struct MediaRef: Sendable, Hashable, Codable {
    public var id: MediaID
    /// Vùng nguồn (TB.3): phần ảnh hoặc khung video lấy ra, theo tỉ lệ 0...1; bề rộng âm là lật ngang. `nil`: toàn
    /// hình, không lật. Không ghi ra JSON khi `nil`. Bộ dựng hình nạp ảnh theo `id`, rồi lấy vùng này khi vẽ.
    public var source: UnitRect?

    public init(id: MediaID, source: UnitRect? = nil) {
        self.id = id
        self.source = source
    }
}

/// Tham chiếu video cùng cách phát.
public struct VideoRef: Sendable, Hashable, Codable {
    public var media: MediaRef
    public var loop: Bool
    public var muted: Bool
    /// Mỗi lần lên màn một giá trị mới, để video phát lại từ đầu.
    public var playbackID: UUID
    /// Thời điểm (đồng hồ máy chủ) video bắt đầu phát; máy con dùng để khớp vị trí phát.
    public var startedAt: Date
    /// Đang tạm dừng ở vị trí này (giây từ đầu clip), T1.22. `nil`: đang chạy. Cảnh cũ không có khoá này: đang chạy.
    public var pausedAt: Double?
    /// Lần tua gần nhất của lần phát này (T1.24). `nil`: chưa tua. Bộ phát tua khi `seek.id` khác lần trước đã áp.
    /// Cảnh cũ không có khoá này: không tua.
    public var seek: VideoSeek?

    public init(
        media: MediaRef, loop: Bool, muted: Bool, playbackID: UUID, startedAt: Date, pausedAt: Double? = nil,
        seek: VideoSeek? = nil
    ) {
        self.media = media
        self.loop = loop
        self.muted = muted
        self.playbackID = playbackID
        self.startedAt = startedAt
        self.pausedAt = pausedAt
        self.seek = seek
    }
}

/// Một lần tua video (T1.24): vị trí `offset` (giây từ đầu clip) tại thời điểm `at` (đồng hồ máy chủ). Đang chạy thì
/// vị trí lúc `now` là `offset + (now − at)`; đang tạm dừng thì đứng ở `pausedAt`.
public struct VideoSeek: Sendable, Hashable, Codable {
    /// Đổi mỗi lần tua; tạm dừng, phát tiếp giữ nguyên.
    public var id: UUID
    public var offset: Double
    public var at: Date

    public init(id: UUID, offset: Double, at: Date) {
        self.id = id
        self.offset = offset
        self.at = at
    }

    /// Vị trí (giây từ đầu clip, chưa quấn vòng, chưa kẹp theo độ dài) lúc `now`. Số hỏng (remote, tệp trạng thái) thì
    /// coi như 0; thời gian lùi thì không trừ.
    public func position(at now: Date, paused: Bool) -> Double {
        let base = offset.isFinite && offset > 0 ? offset : 0
        guard !paused else {
            return base
        }
        let elapsed = now.timeIntervalSince(at)
        return base + (elapsed.isFinite ? max(0, elapsed) : 0)
    }
}

/// Tìm tệp của media trên máy đang chạy. `RenderEngine` nhận qua `init`.
public protocol MediaLocator: Sendable {
    func url(for id: MediaID) -> URL?
}

/// Cách chuyển cảnh.
public enum TransitionKind: String, Sendable, Hashable, Codable, CaseIterable {
    case cut
    case dissolve
}

/// Chuyển cảnh và thời lượng (giây).
public struct TransitionSpec: Sendable, Hashable, Codable {
    public var kind: TransitionKind
    public var duration: Double

    public init(kind: TransitionKind, duration: Double) {
        self.kind = kind
        self.duration = duration
    }

    /// Đổi tức thì.
    public static let cut = TransitionSpec(kind: .cut, duration: 0)
}
