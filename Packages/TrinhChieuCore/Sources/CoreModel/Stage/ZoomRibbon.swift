import Foundation

// Dải Zoom dưới màn LED (TB.6, Phuoc 2026-12-20: "Cho thêm layout các màn hình user Zoom trôi nhẹ ở phần dưới màn LED
// trong khi chiếu Slide chính"; "Có thể trôi hoặc tĩnh"; "Lớp riêng, dùng chung lớp Zoom hiện tại. Có thể tràn xuống
// vùng khuất (tuỳ chọn)"; "Cho phép điều chỉnh độ to nhỏ của khung hình"). Đặc tả:
// `plans/giai-doan-2/TB.6-dai-zoom-duoi-led.md`.
//
// Dải là một kiểu hiện của lớp Zoom: người dự Zoom thành một hàng khung nhỏ, mặc định ngay trên phần khuất, kéo tới
// chỗ khác được bằng Chỉnh vị trí (khối "Dải Zoom", nhớ theo Cảnh). Dải nằm đè, chữ trang chiếu giữ nguyên cỡ. Tệp này
// thuần: kiểu dải (lưu theo máy), chỗ đặt dải trên đầu ra, và chuyển động của các khung (hàm thuần của thời gian, bộ
// dựng ở App chỉ gọi ``ZoomRibbonReel/visuals(at:)``).

/// Dải chạy thế nào khi đông hơn chỗ.
public enum ZoomRibbonMotion: String, Sendable, Hashable, Codable, CaseIterable {
    /// Trôi chậm sang trái thành vòng lặp liền mạch, hai mép mờ dần.
    case drift
    /// Đứng yên; đông hơn chỗ thì hiện từng trang, đổi trang bằng mờ chéo.
    case still

    public var displayName: String {
        switch self {
        case .drift: UIText.t("Trôi")
        case .still: UIText.t("Tĩnh")
        }
    }
}

/// Tốc độ trôi, theo bề rộng dải mỗi giây.
public enum ZoomRibbonSpeed: String, Sendable, Hashable, Codable, CaseIterable {
    case slow
    case medium
    case fast

    public var displayName: String {
        switch self {
        case .slow: UIText.t("Chậm")
        case .medium: UIText.t("Vừa")
        case .fast: UIText.t("Nhanh")
        }
    }

    /// Phần bề rộng dải đi qua trong một giây. Chậm: khoảng 80 giây một vòng 8 người trên LED 4K.
    public var widthsPerSecond: Double {
        switch self {
        case .slow: 0.012
        case .medium: 0.02
        case .fast: 0.032
        }
    }
}

/// Kiểu dải Zoom, lưu theo máy (``ShowSettings/zoomRibbonStyle``) và trong `.tccfg`.
public struct ZoomRibbonStyle: Sendable, Hashable, Codable {
    public static let tileHeightRange: ClosedRange<Double> = 0.08...0.25
    public static let defaultTileHeight = 0.135
    public static let pageSecondsRange: ClosedRange<Double> = 4...30
    /// Nâng dải lên khỏi chỗ mặc định (sát trên phần khuất, hay sát đáy khi tràn), theo chiều cao đầu ra (TB.8).
    public static let liftRange: ClosedRange<Double> = 0...0.85

    public var motion: ZoomRibbonMotion
    public var speed: ZoomRibbonSpeed
    /// Cỡ khung người dự: chiều cao khung theo chiều cao đầu ra, ``tileHeightRange``.
    public var tileHeight: Double {
        didSet { tileHeight = Self.clamp(tileHeight, Self.tileHeightRange, fallback: Self.defaultTileHeight) }
    }
    /// Cho dải tràn xuống phần khuất của màn (TB.4). Tắt (mặc định): dải nằm ngay trên phần khuất.
    public var entersBlindZone: Bool
    /// Ẩn người tắt camera.
    public var hidesNoVideo: Bool
    /// Viền cam cho người đang nói.
    public var emphasizesSpeaker: Bool
    /// Giây mỗi trang khi Tĩnh mà đông hơn chỗ, ``pageSecondsRange``.
    public var pageSeconds: Double {
        didSet { pageSeconds = Self.clamp(pageSeconds, Self.pageSecondsRange, fallback: 8) }
    }
    /// Dải nâng lên bao nhiêu so với chỗ mặc định, ``liftRange`` (Phuoc 2026-12-24: "xê lên dịch xuống của dải").
    /// Dải không bao giờ ra khỏi mép trên màn. Từ 2026-12-31 chỉ dùng cho Cảnh chưa chỉnh khối "Dải Zoom" (đọc tệp cũ):
    /// giao diện kéo dải tự do bằng Vị trí trực tiếp.
    public var lift: Double {
        didSet { lift = Self.clamp(lift, Self.liftRange, fallback: 0) }
    }

    public init(
        motion: ZoomRibbonMotion = .drift, speed: ZoomRibbonSpeed = .slow, tileHeight: Double = Self.defaultTileHeight,
        entersBlindZone: Bool = false, hidesNoVideo: Bool = false, emphasizesSpeaker: Bool = true,
        pageSeconds: Double = 8, lift: Double = 0
    ) {
        self.motion = motion
        self.speed = speed
        self.tileHeight = Self.clamp(tileHeight, Self.tileHeightRange, fallback: Self.defaultTileHeight)
        self.entersBlindZone = entersBlindZone
        self.hidesNoVideo = hidesNoVideo
        self.emphasizesSpeaker = emphasizesSpeaker
        self.pageSeconds = Self.clamp(pageSeconds, Self.pageSecondsRange, fallback: 8)
        self.lift = Self.clamp(lift, Self.liftRange, fallback: 0)
    }

    private enum CodingKeys: String, CodingKey {
        case motion
        case speed
        case tileHeight
        case entersBlindZone
        case hidesNoVideo
        case emphasizesSpeaker
        case pageSeconds
        case lift
    }

    /// Khoan dung: thiếu hay hỏng trường nào thì lấy mặc định của trường đó.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let base = ZoomRibbonStyle()
        self.init(
            motion: (try? container.decodeIfPresent(ZoomRibbonMotion.self, forKey: .motion)) ?? base.motion,
            speed: (try? container.decodeIfPresent(ZoomRibbonSpeed.self, forKey: .speed)) ?? base.speed,
            tileHeight: (try? container.decodeIfPresent(Double.self, forKey: .tileHeight)) ?? base.tileHeight,
            entersBlindZone: (try? container.decodeIfPresent(Bool.self, forKey: .entersBlindZone))
                ?? base.entersBlindZone,
            hidesNoVideo: (try? container.decodeIfPresent(Bool.self, forKey: .hidesNoVideo)) ?? base.hidesNoVideo,
            emphasizesSpeaker: (try? container.decodeIfPresent(Bool.self, forKey: .emphasizesSpeaker))
                ?? base.emphasizesSpeaker,
            pageSeconds: (try? container.decodeIfPresent(Double.self, forKey: .pageSeconds)) ?? base.pageSeconds,
            lift: (try? container.decodeIfPresent(Double.self, forKey: .lift)) ?? base.lift)
    }

    private static func clamp(_ value: Double, _ range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else {
            return fallback
        }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// Chỗ của dải trên một đầu ra. Dải luôn nằm đè: chữ, phụ đề, đếm ngược giữ nguyên vùng xem chính (Phuoc 2026-12-31:
/// "Dải Zoom có thể thay đổi vị trí như lớp Zoom và khi bật thì không bóp lớp khác", chọn A "Luôn đè"; mẫu
/// `design/zoom-ribbon-move.html`). Trước đó dải ở nửa dưới màn làm chữ co lên trên dải.
public struct ZoomRibbonPlacement: Sendable, Hashable {
    /// Lề trái phải và lề dưới khi tràn xuống phần khuất, theo bề rộng (lề ngang) và chiều cao (lề dưới) khung vẽ.
    public static let sideMargin = 0.02
    public static let bottomMargin = 0.02
    /// Khoảng hở giữa dải với phần khuất, theo chiều cao khung vẽ.
    public static let gap = 0.025
    /// Mép dưới khối cách đáy vùng xem chính dưới mức này (theo chiều cao vùng) thì coi là chạm đáy: "Cho tràn" kéo dải
    /// xuống sát đáy màn. Nhỏ hơn bước phím mũi tên (0,5%) để một lần ↑ là dải rời đáy (thử tay PR 700); kéo chuột đã
    /// có hút mép ở ``LivePlacementSnap``.
    public static let bottomSnap = 0.001

    /// Khung dải trên khung vẽ của đầu ra.
    public let band: PixelRect

    public init(band: PixelRect) {
        self.band = band
    }

    /// Dải trên khung vẽ `canvas` có vùng xem chính `area`. `placement` là Vị trí trực tiếp của dải ở Cảnh đang dùng
    /// (khối "Dải Zoom" của Chỉnh vị trí, toạ độ đơn vị theo vùng xem chính); `nil` thì dải ở chỗ mặc định của kiểu
    /// (rộng hết màn trừ lề, sát trên phần khuất, nâng theo ``ZoomRibbonStyle/lift``).
    public static func make(
        canvas: PixelSize, area: ViewingArea, style: ZoomRibbonStyle, placement: LivePlacement? = nil
    ) -> ZoomRibbonPlacement {
        let width = max(canvas.width, 1)
        let height = max(canvas.height, 1)
        guard let placement else {
            let bandHeight = (height * style.tileHeight).rounded()
            let bottom = defaultBottom(canvas: canvas, area: area, style: style) - (height * style.lift).rounded()
            let side = (width * sideMargin).rounded()
            return ZoomRibbonPlacement(
                band: PixelRect(
                    x: side, y: max(bottom - bandHeight, 0), width: max(width - side * 2, 1), height: bandHeight))
        }
        let areaRect = area.rect(in: PixelSize(width: width, height: height))
        let frame = placement.frame
        // Cao: khung người dự đọc được trên LED (``ZoomRibbonStyle/tileHeightRange``); rộng: ít nhất một khung 16:9.
        let range = ZoomRibbonStyle.tileHeightRange
        let bandHeight = min(max(frame.height * areaRect.height, height * range.lowerBound), height * range.upperBound)
            .rounded()
        let bandWidth = min(max(frame.width * areaRect.width, bandHeight * ZoomRibbonReel.tileAspect), width).rounded()
        let x = min(max(areaRect.x + frame.x * areaRect.width, 0), width - bandWidth).rounded()
        var y = areaRect.y + frame.y * areaRect.height
        let touchesBottom = frame.y + frame.height >= 1 - bottomSnap
        if placement.bleed, touchesBottom {
            y = height - (height * bottomMargin).rounded() - bandHeight
        } else {
            let floor = placement.bleed ? height : areaRect.y + areaRect.height
            y = min(max(y, 0), max(floor - bandHeight, 0))
        }
        return ZoomRibbonPlacement(band: PixelRect(x: x, y: y.rounded(), width: bandWidth, height: bandHeight))
    }

    /// Dải `band` che lên chữ trang chiếu của cảnh `scene` (khối chữ của lớp Trang chiếu cắt khung dải). Chế độ Chỉnh
    /// vị trí báo vàng ở màn điều khiển, không có gì lên LED.
    public static func covers(text scene: RenderScene, band: PixelRect) -> Bool {
        scene.layers.contains { layer in
            layer.kind == .slide
                && layer.items.contains { item in
                    guard case .text(let block, let frame) = item, !block.string.isEmpty else { return false }
                    let ink = inkFrame(block, in: frame)
                    return ink.x < band.x + band.width && band.x < ink.x + ink.width
                        && ink.y < band.y + band.height && band.y < ink.y + ink.height
                }
        }
    }

    /// Phần có chữ ước lượng trong khung chữ (thử tay PR 700: khung chữ của Mẫu trình bày thường cao gần hết màn, so cả
    /// khung thì dải nằm dưới dòng chữ vẫn bị báo che). Số dòng theo xuống dòng và bề rộng ước (mỗi ký tự ~0,55 cỡ chữ),
    /// cao mỗi dòng `fontSize × lineHeight`, canh theo canh dọc của kiểu; không biết cỡ co thì dùng cỡ gốc, nên ước lượng
    /// chỉ lớn hơn chữ thật (không bỏ sót chỗ che). Bề ngang giữ cả khung.
    static func inkFrame(_ block: TextBlock, in frame: PixelRect) -> PixelRect {
        let size = max(block.style.fontSize, 1)
        let charsPerLine = max(frame.width / (size * 0.55), 1)
        var lines = block.string.split(separator: "\n", omittingEmptySubsequences: false).reduce(0.0) { total, line in
            total + max((Double(line.count) / charsPerLine).rounded(.up), 1)
        }
        if let maxLines = block.maxLines, maxLines > 0 { lines = min(lines, Double(maxLines)) }
        let height = min(lines * size * max(block.style.lineHeight, 1), frame.height)
        let y: Double
        switch block.style.verticalAlignment {
        case .top: y = frame.y
        case .middle: y = frame.y + (frame.height - height) / 2
        case .bottom: y = frame.y + frame.height - height
        }
        return PixelRect(x: frame.x, y: y, width: frame.width, height: height)
    }

    /// Đáy dải khi chưa nâng (điểm ảnh khung vẽ): sát trên phần khuất, hay sát đáy màn khi tràn.
    public static func defaultBottom(canvas: PixelSize, area: ViewingArea, style: ZoomRibbonStyle) -> Double {
        let height = max(canvas.height, 1)
        let safeBottom = area.rect(in: canvas).height
        return style.entersBlindZone
            ? height - (height * bottomMargin).rounded() : safeBottom - (height * gap).rounded()
    }
}

/// Chuyển động của các khung trong dải, trên mặt dựng của dải (gốc góc trên trái, cỡ ``size``). Hàm thuần của thời
/// gian: người giữ gọi ``update(tiles:speaker:at:)`` khi danh sách người đổi, bộ dựng gọi ``visuals(at:)`` mỗi khung.
///
/// - Đủ chỗ: đứng yên, canh giữa, kể cả khi chọn Trôi (không trôi vô cớ).
/// - Trôi, đông hơn chỗ: vòng lặp liền mạch sang trái; khung chạm mép thì mờ dần khi ra khỏi dải.
/// - Tĩnh, đông hơn chỗ: từng trang, mỗi ``ZoomRibbonStyle/pageSeconds`` giây đổi trang bằng mờ chéo.
/// - Người vào: mờ rõ dần; danh sách đổi: khung còn lại trượt êm tới chỗ mới (``moveSeconds``), trôi vẫn liền.
public struct ZoomRibbonReel: Sendable, Hashable {
    /// Tỉ lệ khung người.
    public static let tileAspect = 16.0 / 9.0
    /// Khe giữa hai khung, theo bề rộng khung.
    public static let gapFraction = 0.06
    /// Bề rộng vùng mờ ở hai mép khi trôi, theo bề rộng dải.
    public static let edgeFade = 0.06
    /// Thời lượng mờ chéo khi đổi trang (nửa mờ ra, nửa rõ vào).
    public static let pageFade = 0.6
    /// Thời lượng khung mới mờ rõ dần và khung cũ trượt tới chỗ mới.
    public static let moveSeconds = 0.45

    public private(set) var size: PixelSize
    public private(set) var style: ZoomRibbonStyle
    public private(set) var tiles: [StageTileID] = []
    public private(set) var speaker: StageTileID?
    /// Mốc và vị trí trôi tại mốc: trôi tiếp liền khi danh sách đổi.
    private var anchorTime: Duration = .zero
    private var anchorOffset: Double = 0
    /// Vị trí khung ngay trước lần đổi danh sách gần nhất, để trượt êm.
    private var previous: [StageTileID: Double] = [:]
    private var arrivals: [StageTileID: Duration] = [:]
    private var changedAt: Duration?

    public init(size: PixelSize, style: ZoomRibbonStyle = ZoomRibbonStyle()) {
        self.size = PixelSize(width: max(size.width, 1), height: max(size.height, 1))
        self.style = style
    }

    // MARK: Hình học

    public var tileSize: PixelSize {
        PixelSize(width: size.height * Self.tileAspect, height: size.height)
    }

    var pitch: Double {
        tileSize.width * (1 + Self.gapFraction)
    }

    /// Số khung hiện trọn trong dải.
    public var capacity: Int {
        let gap = tileSize.width * Self.gapFraction
        return max(1, Int(((size.width + gap) / pitch).rounded(.down)))
    }

    /// `true` khi mọi người vừa trong dải.
    public var fits: Bool {
        tiles.count <= capacity
    }

    /// Dải đang chuyển động lúc `now`: bộ dựng dựng đều đặn; `false` thì có thể chỉ dựng khi danh sách đổi.
    public func isAnimating(at now: Duration) -> Bool {
        if let changedAt, Self.seconds(now - changedAt) < Self.moveSeconds {
            return true
        }
        guard !fits else {
            return false
        }
        return true
    }

    // MARK: Cập nhật

    /// Danh sách người theo thứ tự hiện, người đang nói. Trôi giữ nguyên vị trí đang hiện, không giật.
    public mutating func update(tiles newTiles: [StageTileID], speaker newSpeaker: StageTileID?, at now: Duration) {
        speaker = newSpeaker
        guard newTiles != tiles else {
            return
        }
        var positions: [StageTileID: Double] = [:]
        for visual in visuals(at: now) where positions[visual.id] == nil {
            positions[visual.id] = visual.rect.x
        }
        let offset = driftOffset(at: now)
        let old = Set(tiles)
        for id in newTiles where !old.contains(id) {
            arrivals[id] = now
        }
        let kept = Set(newTiles)
        arrivals = arrivals.filter { kept.contains($0.key) && Self.seconds(now - $0.value) < Self.moveSeconds }
        // Rút độ trôi theo chu kỳ của danh sách CŨ (L5): vị trí đang hiện là theo chu kỳ cũ; rút theo chu kỳ mới thì
        // sau vòng đầu cả dải nhảy vài khung.
        let oldPeriod = Double(tiles.count) * pitch
        tiles = newTiles
        previous = positions
        changedAt = now
        if style.motion == .drift {
            anchorTime = now
            anchorOffset = oldPeriod > 0 ? offset.truncatingRemainder(dividingBy: oldPeriod) : 0
        }
        // Kiểu Tĩnh: giữ nhịp lật trang, không quay về trang 1 mỗi lần danh sách đổi (L5).
    }

    /// Đổi kiểu (Trôi, Tĩnh, tốc độ). Cỡ khung đổi thì người giữ dựng dải mới với ``resize(to:at:)``.
    public mutating func setStyle(_ newStyle: ZoomRibbonStyle, at now: Duration) {
        guard newStyle != style else {
            return
        }
        anchorOffset = driftOffset(at: now)
        anchorTime = now
        style = newStyle
    }

    /// Đổi cỡ mặt dựng (đổi cỡ khung, đổi khung vẽ đầu ra): trôi lại từ đầu, không trượt.
    public mutating func resize(to newSize: PixelSize, at now: Duration) {
        let clamped = PixelSize(width: max(newSize.width, 1), height: max(newSize.height, 1))
        guard clamped != size else {
            return
        }
        size = clamped
        anchorOffset = 0
        anchorTime = now
        previous = [:]
        changedAt = nil
    }

    // MARK: Lấy mẫu

    func driftOffset(at now: Duration) -> Double {
        guard style.motion == .drift, !fits else {
            return 0
        }
        return anchorOffset + max(Self.seconds(now - anchorTime), 0) * style.speed.widthsPerSecond * size.width
    }

    /// Các khung đang hiện lúc `now`, trong toạ độ mặt dựng của dải. Khung có thể ra ngoài mép: bộ dựng cắt theo dải.
    public func visuals(at now: Duration) -> [StageVisual] {
        guard !tiles.isEmpty else {
            return []
        }
        var placed: [(StageTileID, Double, Double)]  // mã, x, độ mờ
        if fits {
            let width = Double(tiles.count) * pitch - tileSize.width * Self.gapFraction
            let start = (size.width - width) / 2
            placed = tiles.enumerated().map { ($0.element, start + Double($0.offset) * pitch, 1) }
        } else if style.motion == .drift {
            placed = driftPlacements(at: now)
        } else {
            placed = pagePlacements(at: now)
        }
        let tile = tileSize
        return placed.map { id, x, baseOpacity in
            var x = x
            var opacity = baseOpacity
            if let changedAt, let from = previous[id] {
                let progress = Self.ease(Self.seconds(now - changedAt) / Self.moveSeconds)
                if progress < 1, abs(from - x) < size.width / 2 {
                    x = from + (x - from) * progress
                }
            }
            if let arrived = arrivals[id] {
                opacity *= Self.ease(Self.seconds(now - arrived) / Self.moveSeconds)
            }
            let emphasis = style.emphasizesSpeaker && id == speaker ? 1.0 : 0
            return StageVisual(
                id: id, rect: PixelRect(x: x, y: 0, width: tile.width, height: tile.height), opacity: opacity,
                brightness: 1, emphasis: emphasis, role: .strip, isFocus: false)
        }
    }

    private func driftPlacements(at now: Duration) -> [(StageTileID, Double, Double)] {
        let period = Double(tiles.count) * pitch
        let offset = driftOffset(at: now).truncatingRemainder(dividingBy: period)
        let fade = size.width * Self.edgeFade
        let width = tileSize.width
        var result: [(StageTileID, Double, Double)] = []
        // Đủ bản sao để phủ kín bề rộng dải trong suốt một vòng.
        let copies = Int((size.width / period).rounded(.up)) + 1
        for copy in 0..<copies {
            for (index, id) in tiles.enumerated() {
                let x = Double(copy) * period + Double(index) * pitch - offset
                guard x + width > 0, x < size.width else {
                    continue
                }
                let inner = min(x, size.width - (x + width))
                let opacity = fade > 0 ? min(max((inner + fade) / fade, 0), 1) : 1
                result.append((id, x, opacity))
            }
        }
        return result
    }

    private func pagePlacements(at now: Duration) -> [(StageTileID, Double, Double)] {
        let perPage = capacity
        let pages = (tiles.count + perPage - 1) / perPage
        let elapsed = max(Self.seconds(now - anchorTime), 0)
        let page = Int((elapsed / style.pageSeconds).rounded(.down)) % pages
        let phase = elapsed.truncatingRemainder(dividingBy: style.pageSeconds)
        let half = Self.pageFade / 2
        var opacity = 1.0
        if elapsed >= style.pageSeconds, phase < half {
            opacity = Self.ease(phase / half)
        } else if style.pageSeconds - phase < half {
            opacity = Self.ease((style.pageSeconds - phase) / half)
        }
        let members = Array(tiles[(page * perPage)..<min((page + 1) * perPage, tiles.count)])
        let width = Double(members.count) * pitch - tileSize.width * Self.gapFraction
        let start = (size.width - width) / 2
        return members.enumerated().map { ($0.element, start + Double($0.offset) * pitch, opacity) }
    }

    static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    /// Đường cong vào ra êm, kẹp 0...1.
    static func ease(_ value: Double) -> Double {
        let t = min(max(value, 0), 1)
        return t * t * (3 - 2 * t)
    }
}
