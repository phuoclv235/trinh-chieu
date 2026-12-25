import Foundation

// Đếm ngược trên LED (TB.5, đặc tả `plans/giai-doan-2/TB.5-dem-nguoc-tren-led.md`, mẫu `design/countdown-led.html`):
// một khối riêng vẽ trong vòng Metal, nằm trên Trang chiếu, Zoom, Clip, Lớp phủ, dưới phụ đề. Phần thuần: kiểu,
// trạng thái và cách dựng lớp. Lệnh `setLedCountdown`, việc khi hết giờ ở `ShowController`.

/// Nền sau khối đếm ngược.
public enum CountdownBox: String, Sendable, Hashable, Codable, CaseIterable {
    case none
    /// Kính mờ. Lõi dựng hình chưa làm mờ hình bên dưới thì là nền tối 46%.
    case glass
    case solid
}

/// Điểm neo của khối trong Vùng xem chính (lưới 3 x 3).
public enum CountdownAnchor: String, Sendable, Hashable, Codable, CaseIterable {
    case topLeft, top, topRight
    case left, center, right
    case bottomLeft, bottom, bottomRight

    /// Cột 0...2, trái sang phải.
    public var column: Int { Self.allCases.firstIndex(of: self).map { $0 % 3 } ?? 1 }
    /// Hàng 0...2, trên xuống dưới.
    public var row: Int { Self.allCases.firstIndex(of: self).map { $0 / 3 } ?? 1 }
}

/// Chuyển động khi một chữ số đổi.
public enum CountdownTick: String, Sendable, Hashable, Codable, CaseIterable {
    case cut
    case fade
    case roll
    case pop
}

/// Chuyển động khi khối hiện, ẩn.
public enum CountdownShow: String, Sendable, Hashable, Codable, CaseIterable {
    case fade
    case zoom
    case rise
}

/// 10 giây cuối.
public enum CountdownLastSeconds: String, Sendable, Hashable, Codable, CaseIterable {
    case none
    /// Mọi chữ số nảy nhẹ mỗi giây.
    case beat
    /// Chỉ còn số giây, rất lớn, giữa Vùng xem chính.
    case big
}

/// Việc khối làm khi đồng hồ đếm ngược về 0.
public enum CountdownEnd: Sendable, Hashable, Codable {
    /// Gỡ khối khỏi LED; Đồng hồ vẫn chạy ở màn điều khiển.
    case hide
    /// Dừng Đồng hồ, giữ 00:00.
    case hold
    /// Dừng Đồng hồ, khối đổi thành dòng chữ này.
    case text(String)
    /// Đếm âm, chữ đỏ.
    case overrun

    /// Độ dài tối đa của dòng chữ khi hết giờ.
    public static let maxText = 120

    private enum CodingKeys: String, CodingKey {
        case type
        case text
    }

    private enum Kind: String, Codable {
        case hide, hold, text, overrun
    }

    /// Đọc khoan dung: loại lạ là `hide`; dòng chữ dài quá thì cắt.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch (try? container.decode(Kind.self, forKey: .type)) ?? .hide {
        case .hide:
            self = .hide
        case .hold:
            self = .hold
        case .overrun:
            self = .overrun
        case .text:
            let text = (try? container.decodeIfPresent(String.self, forKey: .text)) ?? nil
            self = .text(String((text ?? "").prefix(Self.maxText)))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .hide:
            try container.encode(Kind.hide, forKey: .type)
        case .hold:
            try container.encode(Kind.hold, forKey: .type)
        case .overrun:
            try container.encode(Kind.overrun, forKey: .type)
        case .text(let text):
            try container.encode(Kind.text, forKey: .type)
            try container.encode(text, forKey: .text)
        }
    }
}

/// Kiểu đếm ngược (TB.5 mục 3): phông, cỡ, màu, vị trí và chuyển động của khối trên LED. Lưu theo máy trong
/// ``ShowSettings/countdownStyles``, không nằm trong tệp buổi nhóm.
public struct CountdownStyle: Sendable, Hashable, Codable, Identifiable {
    /// Khoảng nhận của ``size``, phần trăm chiều cao khung vẽ.
    public static let sizeRange: ClosedRange<Double> = 5...60
    /// Độ dài tối đa của ``label`` và ``name``.
    public static let maxLabel = 60
    /// Các độ đậm có trên bảng kiểu.
    public static let weights = [200, 400, 600, 800]

    public var id: UUID
    public var name: String
    /// `"system"` là phông hệ thống; tên khác là họ phông đã cài. Phông không còn trên máy: lõi dựng hình rơi về phông
    /// hệ thống.
    public var fontFamily: String
    public var fontWeight: Int
    /// Cỡ chữ số, phần trăm chiều cao khung vẽ (``sizeRange``).
    public var size: Double {
        didSet { size = Self.clampedSize(size) }
    }
    public var color: RGBA
    /// Dòng chữ trên số; rỗng thì không hiện.
    public var label: String {
        didSet { label = String(label.prefix(Self.maxLabel)) }
    }
    public var box: CountdownBox
    public var anchor: CountdownAnchor
    public var tick: CountdownTick
    public var show: CountdownShow
    public var lastSeconds: CountdownLastSeconds
    /// Chữ vàng ở phút cuối (đồng hồ đặt dưới 60 giây thì ở 10 giây cuối).
    public var warnColor: Bool
    public var end: CountdownEnd

    public init(
        id: UUID = UUID(), name: String, fontFamily: String = "system", fontWeight: Int = 600, size: Double = 34,
        color: RGBA = .white, label: String = "Buổi nhóm bắt đầu sau", box: CountdownBox = .none,
        anchor: CountdownAnchor = .center, tick: CountdownTick = .roll, show: CountdownShow = .zoom,
        lastSeconds: CountdownLastSeconds = .beat, warnColor: Bool = true, end: CountdownEnd = .hide
    ) {
        self.id = id
        self.name = String(name.prefix(Self.maxLabel))
        self.fontFamily = fontFamily.isEmpty ? "system" : fontFamily
        self.fontWeight = Self.clampedWeight(fontWeight)
        self.size = Self.clampedSize(size)
        self.color = color
        self.label = String(label.prefix(Self.maxLabel))
        self.box = box
        self.anchor = anchor
        self.tick = tick
        self.show = show
        self.lastSeconds = lastSeconds
        self.warnColor = warnColor
        self.end = end
    }

    // MARK: Kiểu dựng sẵn

    /// Giữa màn: 34%, không nền.
    public static let center = CountdownStyle(
        id: UUID(hashing: "countdown-style:built-in:center"), name: UIText.t("Giữa màn"))
    /// Góc: 9%, phải trên, kính mờ, không dòng chữ.
    public static let corner = CountdownStyle(
        id: UUID(hashing: "countdown-style:built-in:corner"), name: UIText.t("Góc"), size: 9, label: "",
        box: .glass, anchor: .topRight)
    /// Dải dưới: 12%, giữa dưới, kính mờ.
    public static let band = CountdownStyle(
        id: UUID(hashing: "countdown-style:built-in:band"), name: UIText.t("Dải dưới"), size: 12,
        label: "Bắt đầu sau", box: .glass, anchor: .bottom)

    /// Ba kiểu dựng sẵn, theo thứ tự trên bảng kiểu.
    public static let builtIns: [CountdownStyle] = [center, corner, band]

    // MARK: Mã hoá

    private enum CodingKeys: String, CodingKey {
        case id, name, fontFamily, fontWeight, size, color, label, box, anchor, tick, show, lastSeconds, warnColor, end
    }

    /// Giải mã khoan dung (TB.5 mục 4): thiếu trường hay giá trị lạ thì lấy mặc định, cỡ ngoài khoảng thì kẹp, chữ
    /// dài thì cắt. Thiếu `id` thì băm từ tên để cùng tệp luôn cho cùng mã.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ type: T.Type) -> T? {
            (try? container.decodeIfPresent(type, forKey: key)) ?? nil
        }
        let name = value(.name, String.self) ?? "Kiểu đếm ngược"
        let base = CountdownStyle(name: name)
        self.init(
            id: value(.id, UUID.self) ?? UUID(hashing: "countdown-style:\(name)"), name: name,
            fontFamily: value(.fontFamily, String.self) ?? base.fontFamily,
            fontWeight: value(.fontWeight, Int.self) ?? base.fontWeight,
            size: value(.size, Double.self) ?? base.size, color: value(.color, RGBA.self) ?? base.color,
            label: value(.label, String.self) ?? base.label, box: value(.box, CountdownBox.self) ?? base.box,
            anchor: value(.anchor, CountdownAnchor.self) ?? base.anchor,
            tick: value(.tick, CountdownTick.self) ?? base.tick, show: value(.show, CountdownShow.self) ?? base.show,
            lastSeconds: value(.lastSeconds, CountdownLastSeconds.self) ?? base.lastSeconds,
            warnColor: value(.warnColor, Bool.self) ?? base.warnColor, end: value(.end, CountdownEnd.self) ?? base.end)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(fontFamily, forKey: .fontFamily)
        try container.encode(fontWeight, forKey: .fontWeight)
        try container.encode(size, forKey: .size)
        try container.encode(color, forKey: .color)
        try container.encode(label, forKey: .label)
        try container.encode(box, forKey: .box)
        try container.encode(anchor, forKey: .anchor)
        try container.encode(tick, forKey: .tick)
        try container.encode(show, forKey: .show)
        try container.encode(lastSeconds, forKey: .lastSeconds)
        try container.encode(warnColor, forKey: .warnColor)
        try container.encode(end, forKey: .end)
    }

    static func clampedSize(_ value: Double) -> Double {
        guard value.isFinite else {
            return 34
        }
        return min(max(value, sizeRange.lowerBound), sizeRange.upperBound)
    }

    static func clampedWeight(_ value: Int) -> Int {
        min(max(value, 100), 900)
    }

    /// Chuỗi tất định của các trường làm đổi hình chữ số, để băm `contentID` (``Hasher`` đổi hạt giống mỗi lần chạy).
    var renderKey: String {
        "\(id.uuidString)|\(fontFamily)|\(fontWeight)|\(size)|\(color.hexString)|\(box.rawValue)|\(anchor.rawValue)"
    }
}

/// Khối đếm ngược đang trên LED (trong ``ShowState/ledCountdown``). Khôi phục sau crash.
public struct LedCountdown: Sendable, Hashable, Codable {
    /// Khe Đồng hồ 1...4.
    public var slot: Int
    /// Kiểu đang dùng; kiểu đã bị xoá thì vẽ theo kiểu đầu tiên.
    public var styleID: UUID
    /// Đã hết giờ, đang hiện dòng chữ của ``CountdownEnd/text(_:)``.
    public var finishedText: Bool

    public init(slot: Int, styleID: UUID, finishedText: Bool = false) {
        self.slot = slot
        self.styleID = styleID
        self.finishedText = finishedText
    }

    private enum CodingKeys: String, CodingKey {
        case slot, styleID, finishedText
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        slot = try container.decode(Int.self, forKey: .slot)
        styleID = try container.decode(UUID.self, forKey: .styleID)
        finishedText = (try? container.decodeIfPresent(Bool.self, forKey: .finishedText)) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(slot, forKey: .slot)
        try container.encode(styleID, forKey: .styleID)
        if finishedText {
            try container.encode(true, forKey: .finishedText)
        }
    }
}

extension ShowSettings {
    /// Kiểu có mã `id`, hoặc `nil`.
    public func countdownStyle(_ id: UUID) -> CountdownStyle? {
        countdownStyles.first { $0.id == id }
    }

    /// Kiểu để vẽ: kiểu có mã `id`, không có thì kiểu đầu tiên (luôn còn ít nhất một kiểu).
    public func resolvedCountdownStyle(_ id: UUID?) -> CountdownStyle {
        id.flatMap(countdownStyle) ?? countdownStyles.first ?? .center
    }
}

/// Cách dựng khối đếm ngược thành lớp của cảnh (TB.5 mục 4). Thuần, không I/O.
///
/// Mỗi ký tự là một lớp `.overlay` có `key` cố định theo vị trí ô tính từ phải (giây luôn cùng khe, kể cả khi qua mốc
/// một giờ), `contentID` băm từ ký tự và kiểu: chỉ ô đổi số mới đổi `contentID`, lõi dựng hình chạy `motion` cho riêng
/// ô đó. Nền và dòng chữ là hai lớp riêng. Hình học theo mẫu đã duyệt: ô chữ số 0,64 em, dấu hai chấm 0,3 em, dấu trừ
/// 0,42 em; lề trong 0,16 em x 0,34 em; dòng chữ 0,2 em, cách số 0,12 em.
public enum LedCountdownLayout {
    /// Số ô tối đa (`-HH:MM:SS`).
    public static let maxCells = 10
    /// Lề tới mép khung vẽ, theo bề rộng.
    static let margin = 0.032
    /// Khoảng hở trên mép dưới Vùng xem chính, theo chiều cao khung vẽ.
    static let bottomGap = 0.025
    /// Cỡ của "Số lớn", theo chiều cao khung vẽ.
    static let bigSize = 0.62

    static let red = RGBA(red: 0xF4, green: 0x72, blue: 0x72)
    static let yellow = RGBA(red: 0xE8, green: 0xCF, blue: 0x55)
    static let glass = RGBA(red: 16, green: 17, blue: 21, alpha: 117)
    static let solid = RGBA(red: 8, green: 9, blue: 11, alpha: 224)

    /// Thời lượng chuyển động theo mẫu đã duyệt (đặc tả mục 8).
    public enum Duration {
        public static let fade = 0.42
        public static let roll = 0.46
        public static let pop = 0.42
        public static let show = 0.52
        /// Ẩn: lõi dựng hình dùng ``LayerMotion/hideDuration``.
        public static let hide = 0.38
    }

    /// Những gì khối hiện lúc `now`.
    public enum Content: Equatable, Sendable {
        /// Chuỗi số (đã định dạng), chế độ 10 giây cuối.
        case digits(String, big: Bool, beat: Bool, second: Int)
        case text(String)
    }

    /// Giây hiện trên khối: đếm ngược làm tròn lên (như ô đếm ngược của màn hình nhắc), đếm lên làm tròn xuống.
    public static func shownSeconds(_ timer: TimerState, now: Date, timeZone: TimeZone = .current) -> Int {
        let value = timer.value(at: now, timeZone: timeZone)
        guard value.isFinite else {
            return 0
        }
        let rounded = timer.countsDown ? value.rounded(.up) : value.rounded(.down)
        return Int(max(min(rounded, 359_999), -359_999))
    }

    /// `M:SS` thành `MM:SS`, có giờ thì `H:MM:SS`, âm thì thêm `-`. Giờ kẹp 99.
    public static func format(_ seconds: Int) -> String {
        let negative = seconds < 0
        let total = min(abs(seconds), 99 * 3600 + 59 * 60 + 59)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        let body = hours > 0 ? "\(hours):\(two(minutes)):\(two(secs))" : "\(two(minutes)):\(two(secs))"
        return negative ? "-" + body : body
    }

    /// Nội dung lúc `now`.
    public static func content(
        style: CountdownStyle, timer: TimerState, finishedText: Bool, now: Date, timeZone: TimeZone = .current
    ) -> Content {
        if finishedText, case .text(let text) = style.end, timer.countsDown {
            return .text(text)
        }
        var shown = shownSeconds(timer, now: now, timeZone: timeZone)
        guard timer.countsDown else {
            return .digits(format(shown), big: false, beat: false, second: shown)
        }
        if style.end != .overrun {
            shown = max(shown, 0)
        }
        let last = timer.isTicking && (1...10).contains(shown)
        if last && style.lastSeconds == .big {
            return .digits(String(shown), big: true, beat: false, second: shown)
        }
        return .digits(format(shown), big: false, beat: last && style.lastSeconds == .beat, second: shown)
    }

    /// Màu chữ số: quá giờ đỏ; phút cuối vàng khi bật (đồng hồ đặt dưới 60 giây thì 10 giây cuối); còn lại theo kiểu.
    public static func color(style: CountdownStyle, timer: TimerState, second: Int) -> RGBA {
        guard timer.countsDown else {
            return style.color
        }
        if second < 0 {
            return red
        }
        guard style.warnColor else {
            return style.color
        }
        var short = false
        if case .countdown(let duration) = timer.setup, duration <= 60 {
            short = true
        }
        return second <= (short ? 10 : 60) ? yellow : style.color
    }

    /// Các lớp của khối, dưới lên trên: nền, dòng chữ, từng ô số (hoặc dòng chữ khi hết giờ).
    public static func layers(
        style: CountdownStyle, timer: TimerState, finishedText: Bool, canvas: PixelSize, area: ViewingArea,
        now: Date, timeZone: TimeZone = .current
    ) -> [RenderLayer] {
        guard canvas.width > 0, canvas.height > 0, canvas.width.isFinite, canvas.height.isFinite else {
            return []
        }
        let content = content(style: style, timer: timer, finishedText: finishedText, now: now, timeZone: timeZone)
        let view = area.rect(in: canvas)
        switch content {
        case .text(let text):
            return textLayers(text, style: style, canvas: canvas, view: view)
        case .digits(let string, let big, let beat, let second):
            let color = color(style: style, timer: timer, second: second)
            return digitLayers(
                Array(string), big: big, beat: beat, second: second, color: color, style: style, canvas: canvas,
                view: view)
        }
    }

    // MARK: - Dựng

    private static func digitLayers(
        _ characters: [Character], big: Bool, beat: Bool, second: Int, color: RGBA, style: CountdownStyle,
        canvas: PixelSize, view: PixelRect
    ) -> [RenderLayer] {
        let characters = Array(characters.suffix(maxCells))
        let label = big ? "" : style.label
        let widths = characters.map(cellWidth)
        let digitsEm = widths.reduce(0, +)
        let labelEm = label.isEmpty ? 0 : Double(label.count) * 0.2 * 0.52
        let contentEm = max(digitsEm, labelEm)
        let widthEm = contentEm + 0.68
        let heightEm = 1 + 0.32 + (label.isEmpty ? 0 : 0.25 + 0.12)
        let em = fittedEm(
            requested: (big ? bigSize : style.size / 100) * canvas.height, widthEm: widthEm, heightEm: heightEm,
            canvas: canvas, view: view)
        let block = blockFrame(
            width: widthEm * em, height: heightEm * em, anchor: big ? .center : style.anchor, canvas: canvas,
            view: view)
        let key = style.renderKey
        var layers: [RenderLayer] = []
        let box = big ? CountdownBox.none : style.box
        let showMotion = motion(for: style.show)
        if let boxLayer = boxLayer(box, frame: block, em: em, canvas: canvas, key: key, motion: showMotion) {
            layers.append(boxLayer)
        }
        let shadow = box == .none ? shadow(em: em) : TextShadow.none
        var top = block.y + 0.16 * em
        if !label.isEmpty {
            let labelFrame = PixelRect(x: block.x + 0.34 * em, y: top, width: contentEm * em, height: 0.25 * em)
            var labelColor = style.color
            labelColor.alpha = UInt8((Double(labelColor.alpha) * 0.92).rounded())
            let labelStyle = textStyle(style, size: 0.2 * em, weight: 500, color: labelColor, shadow: shadow)
            let text = TextBlock(string: label, style: labelStyle, autoFit: AutoFit(mode: .shrink, minScale: 0.5))
            layers.append(
                RenderLayer(
                    kind: .overlay, contentID: UUID(hashing: "led-countdown:label:\(label):\(key)"),
                    items: [.text(text, frame: labelFrame)], key: keys.label, motion: showMotion))
            top += (0.25 + 0.12) * em
        }
        let digitStyle = textStyle(style, size: em, weight: style.fontWeight, color: color, shadow: shadow)
        var x = block.x + 0.34 * em + (contentEm - digitsEm) * em / 2
        let tickMotion: LayerMotion? =
            big || beat ? LayerMotion(kind: .pop, duration: Duration.pop) : motion(for: style.tick)
        for (index, character) in characters.enumerated() {
            let width = widths[index] * em
            let frame = PixelRect(x: x, y: top, width: width, height: em)
            x += width
            let fromRight = characters.count - 1 - index
            let beatTag = beat ? ":\(second)" : ""
            let text = TextBlock(string: String(character), style: digitStyle, autoFit: .none, maxLines: 1)
            layers.append(
                RenderLayer(
                    kind: .overlay,
                    contentID: UUID(hashing: "led-countdown:cell:\(big):\(character)\(beatTag):\(key)"),
                    items: [.text(text, frame: frame)], key: big ? keys.big[fromRight] : keys.cells[fromRight],
                    motion: tickMotion))
        }
        return layers
    }

    private static func textLayers(
        _ text: String, style: CountdownStyle, canvas: PixelSize, view: PixelRect
    ) -> [RenderLayer] {
        let em = style.size / 100 * canvas.height
        let font = min(max(0.34 * em, 0.04 * canvas.height), 0.11 * canvas.height)
        let maxWidth = 0.84 * canvas.width
        let natural = Double(max(text.count, 1)) * 0.52 * font
        let lines = max(1, (natural / maxWidth).rounded(.up))
        let textWidth = min(natural, maxWidth)
        let textHeight = min(lines * 1.2 * font + 0.4 * font, view.height * 0.9)
        let padX = 0.34 * font
        let padY = 0.16 * font
        let block = blockFrame(
            width: textWidth + 2 * padX, height: textHeight + 2 * padY, anchor: style.anchor, canvas: canvas,
            view: view)
        let key = style.renderKey
        let showMotion = motion(for: style.show)
        var layers: [RenderLayer] = []
        if let boxLayer = boxLayer(style.box, frame: block, em: font, canvas: canvas, key: key, motion: showMotion) {
            layers.append(boxLayer)
        }
        let shadow = style.box == .none ? shadow(em: font) : TextShadow.none
        var resolved = textStyle(style, size: font, weight: 600, color: style.color, shadow: shadow)
        resolved.lineHeight = 1.2
        resolved.fontFamily = "system"
        let frame = PixelRect(x: block.x + padX, y: block.y + padY, width: textWidth, height: textHeight)
        let item = TextBlock(string: text, style: resolved, autoFit: AutoFit(mode: .shrink, minScale: 0.4))
        layers.append(
            RenderLayer(
                kind: .overlay, contentID: UUID(hashing: "led-countdown:text:\(text):\(key)"),
                items: [.text(item, frame: frame)], key: keys.text, motion: showMotion))
        return layers
    }

    private static func boxLayer(
        _ box: CountdownBox, frame: PixelRect, em: Double, canvas: PixelSize, key: String, motion: LayerMotion?
    ) -> RenderLayer? {
        let color: RGBA
        var border: LayerBorder?
        switch box {
        case .none:
            return nil
        case .glass:
            color = glass
            border = LayerBorder(
                width: max(1, canvas.height / 1080), color: RGBA(red: 255, green: 255, blue: 255, alpha: 36))
        case .solid:
            color = solid
        }
        let effects = LayerEffects(cornerRadius: 0.14 * em, clip: frame, border: border)
        return RenderLayer(
            kind: .overlay, contentID: UUID(hashing: "led-countdown:box:\(key)"),
            items: [.color(color, frame: frame)], key: keys.box, effects: effects, motion: motion)
    }

    /// Bề rộng ô theo em.
    static func cellWidth(_ character: Character) -> Double {
        switch character {
        case ":": return 0.3
        case "-": return 0.42
        default: return 0.64
        }
    }

    /// Cỡ em: cỡ đặt, thu nhỏ khi khối không vừa bề rộng (trừ lề) hay chiều cao Vùng xem chính.
    private static func fittedEm(
        requested: Double, widthEm: Double, heightEm: Double, canvas: PixelSize, view: PixelRect
    ) -> Double {
        let maxWidth = canvas.width * (1 - 2 * margin)
        let maxHeight = max(view.height - 2 * bottomGap * canvas.height, view.height * 0.5)
        return max(1, min(requested, maxWidth / widthEm, maxHeight / heightEm))
    }

    /// Khung khối theo neo: lề 3,2% bề rộng ở trái, phải, trên; hàng dưới cách mép dưới Vùng xem chính 2,5% chiều cao
    /// (không bao giờ xuống phần khuất); hàng giữa ở giữa Vùng xem chính.
    static func blockFrame(
        width: Double, height: Double, anchor: CountdownAnchor, canvas: PixelSize, view: PixelRect
    ) -> PixelRect {
        let inset = margin * canvas.width
        let x: Double
        switch anchor.column {
        case 0: x = inset
        case 2: x = canvas.width - inset - width
        default: x = (canvas.width - width) / 2
        }
        var y: Double
        switch anchor.row {
        case 0: y = view.y + inset
        case 2: y = view.y + view.height - bottomGap * canvas.height - height
        default: y = view.y + (view.height - height) / 2
        }
        // Khối cao hơn chỗ còn lại: không bao giờ lấn xuống phần khuất, không vượt mép trên.
        y = max(view.y, min(y, view.y + view.height - height))
        return PixelRect(x: x, y: y, width: width, height: height)
    }

    private static func textStyle(
        _ style: CountdownStyle, size: Double, weight: Int, color: RGBA, shadow: TextShadow
    ) -> ResolvedTextStyle {
        var resolved = ResolvedTextStyle(
            fontFamily: style.fontFamily, fontWeight: weight, fontSize: size, color: color, alignment: .center,
            verticalAlignment: .middle, lineHeight: 1, letterSpacing: 0, stroke: .none, shadow: shadow, box: .none)
        resolved.tabularDigits = true
        return resolved
    }

    private static func shadow(em: Double) -> TextShadow {
        TextShadow(
            color: RGBA(red: 0, green: 0, blue: 0, alpha: 153), radius: 0.12 * em,
            offset: PixelPoint(x: 0, y: 0.03 * em))
    }

    static func motion(for tick: CountdownTick) -> LayerMotion? {
        switch tick {
        case .cut: return nil
        case .fade: return LayerMotion(kind: .dissolve, duration: Duration.fade)
        case .roll: return LayerMotion(kind: .roll, duration: Duration.roll)
        case .pop: return LayerMotion(kind: .pop, duration: Duration.pop)
        }
    }

    static func motion(for show: CountdownShow) -> LayerMotion {
        switch show {
        case .fade: return LayerMotion(kind: .dissolve, duration: Duration.show)
        case .zoom: return LayerMotion(kind: .zoom, duration: Duration.show)
        case .rise: return LayerMotion(kind: .rise, duration: Duration.show)
        }
    }

    /// Mã khe cố định của các lớp, băm từ không gian tên riêng.
    static let keys = Keys()

    struct Keys: Sendable {
        let box = UUID(hashing: "led-countdown:key:box")
        let label = UUID(hashing: "led-countdown:key:label")
        let text = UUID(hashing: "led-countdown:key:text")
        /// Ô số, chỉ số tính từ phải.
        let cells = (0..<LedCountdownLayout.maxCells).map { UUID(hashing: "led-countdown:key:cell:\($0)") }
        let big = (0..<LedCountdownLayout.maxCells).map { UUID(hashing: "led-countdown:key:big:\($0)") }
    }
}
