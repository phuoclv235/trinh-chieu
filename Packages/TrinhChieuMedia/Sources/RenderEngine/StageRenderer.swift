import CoreGraphics
import CoreModel
import CoreText
import Foundation
import Metal

/// Vẽ Sân khấu Zoom (TZ.8 + TZ.12 đợt 1b, phần lõi của TZ.11): một mẫu ``StageVisual`` của ``StageTransition`` thành
/// một texture. Mỗi khung là hình của người dự phủ kín ô bo góc; người nói có viền sáng; khung khác tối theo
/// `brightness`; người tắt camera hoặc chưa có hình là thẻ tên (tắt camera thì hình mờ hẳn về thẻ ngay, không chờ khung cuối hết hạn). Nhãn tên nhỏ ở góc dưới trái khi khung đủ lớn.
///
/// Dùng lại các pipeline của ``Compositor`` và đệm chữ ``TextTextureCache`` (chữ dựng ở nền, chưa xong thì khung chưa
/// có nhãn, không bao giờ chờ). Không cấp phát gì lớn mỗi khung. Chỉ vẽ trong `clip` (vùng xem chính): phần khuất 1/6
/// dưới của LED luôn trống.
public final class StageRenderer: @unchecked Sendable {
    /// Một khung cần vẽ: mẫu chuyển động, khung hình mới nhất (nếu có) và tên hiện.
    public struct Tile: @unchecked Sendable {
        public var visual: StageVisual
        public var frame: InputFrame?
        public var name: String
        /// Độ rõ hình trên thẻ tên (``StageVideoLevels``): 1 chỉ hình, 0 chỉ thẻ tên (dù còn khung cuối, khi người dự
        /// đã tắt camera), giữa là hình mờ dần trên thẻ.
        public var videoLevel: Double

        public init(visual: StageVisual, frame: InputFrame?, name: String, videoLevel: Double = 1) {
            self.visual = visual
            self.frame = frame
            self.name = name
            self.videoLevel = videoLevel.isFinite ? min(max(videoLevel, 0), 1) : 1
        }
    }

    /// Kiểu vẽ; số theo tỉ lệ cạnh ngắn của khung để giống nhau ở mọi cỡ.
    public struct Style: Sendable, Equatable {
        /// Bán kính bo góc theo cạnh ngắn của khung.
        public var cornerFraction: Double
        /// Màu viền người nói (thẳng, chưa nhân alpha).
        public var speakerBorder: SIMD4<Float>
        /// Độ dày viền người nói theo chiều cao khung, tối thiểu 2 điểm ảnh.
        public var borderFraction: Double
        /// Nền thẻ tên khi chưa có hình.
        public var cardColor: SIMD4<Float>
        /// Nền nhãn tên trên hình.
        public var labelColor: SIMD4<Float>
        /// Khung thấp hơn chừng này (điểm ảnh) thì không có nhãn tên trên hình.
        public var minLabelHeight: Double

        public static let standard = Style(
            cornerFraction: 0.035, speakerBorder: SIMD4(1, 1, 1, 0.92), borderFraction: 0.006,
            cardColor: SIMD4(0.105, 0.11, 0.125, 1), labelColor: SIMD4(0, 0, 0, 0.55), minLabelHeight: 110)
    }

    /// Tên dài hơn chừng này ký tự thì cắt, thêm "…".
    static let maxNameLength = 28

    public var style: Style
    private let compositor: Compositor
    private let texts: TextTextureCache
    /// Cỡ chữ đã đo, theo tên và cỡ chữ (chỉ dùng trên hàng đợi vẽ của người gọi).
    private var metrics: [MetricsKey: TextMetrics] = [:]

    private struct MetricsKey: Hashable {
        var text: String
        var size: Int
    }

    /// Bề rộng và chiều cao dòng thật của một tên (kể cả phông thay thế cho emoji, chữ Hán...).
    struct TextMetrics: Equatable {
        var width: Double
        var lineHeight: Double
    }

    public init(gpu: GPUContext, style: Style = .standard) throws {
        self.style = style
        compositor = try Compositor(gpu: gpu)
        texts = TextTextureCache(gpu: gpu)
    }

    /// Xoá `target` thành trong suốt rồi vẽ `tiles` (khung tiêu điểm trên cùng). Không gọi đồng thời từ hai luồng.
    /// `clip`: vùng được vẽ (điểm ảnh của `target`). `snapshot`: khung Sân khấu đóng băng lúc đổi phòng
    /// (``ZoomSwitchHold``), phủ lên trên cùng cả mặt với độ đục `snapshotOpacity` để chuyển mờ.
    public func encode(
        _ tiles: [Tile], into target: any MTLTexture, clip: PixelRect, commandBuffer: any MTLCommandBuffer,
        snapshot: (any MTLTexture)? = nil, snapshotOpacity: Float = 0
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = "Sân khấu Zoom"
        let size = CGSize(width: target.width, height: target.height)
        guard let scissor = Self.scissor(clip, in: size) else {
            encoder.endEncoding()
            return
        }
        encoder.setScissorRect(scissor)
        let ordered = tiles.filter { !$0.visual.isFocus } + tiles.filter(\.visual.isFocus)
        for tile in ordered {
            draw(tile, encoder: encoder, targetSize: size)
        }
        if let snapshot, snapshotOpacity > 0.002 {
            compositor.drawQuad(
                encoder, texture: snapshot, rect: CGRect(origin: .zero, size: size), targetSize: size,
                opacity: min(snapshotOpacity, 1))
        }
        encoder.endEncoding()
    }

    // MARK: Một khung

    private func draw(_ tile: Tile, encoder: any MTLRenderCommandEncoder, targetSize: CGSize) {
        let visual = tile.visual
        let rect = CGRect(x: visual.rect.x, y: visual.rect.y, width: visual.rect.width, height: visual.rect.height)
        let opacity = Float(min(max(visual.opacity, 0), 1))
        guard opacity > 0.002, rect.width >= 2, rect.height >= 2, rect.width.isFinite, rect.height.isFinite else {
            return
        }
        let radius = Double(min(rect.width, rect.height)) * style.cornerFraction
        let dim = Float(min(max(visual.brightness, 0), 1)) - 1
        let adjust: SIMD3<Float>? = dim < -0.002 ? SIMD3(dim, 1, 1) : nil

        let frame = tile.frame.flatMap { $0.texture.width > 0 && $0.texture.height > 0 ? $0 : nil }
        let level = frame == nil ? 0 : Float(tile.videoLevel)
        if level < 0.998 {
            // Thẻ tên nằm dưới; hình đang mờ dần (tắt camera) hay rõ dần (khung đầu tiên tới) thì phủ lên trên.
            let light = Float(min(max(visual.brightness, 0), 1))
            var card = style.cardColor
            card = SIMD4(card.x * light, card.y * light, card.z * light, card.w)
            fill(rect, color: card, opacity: opacity, radius: radius, encoder: encoder, targetSize: targetSize)
            drawCardName(
                tile.name, in: rect, opacity: opacity * light * (1 - level), encoder: encoder, targetSize: targetSize)
        }
        if let frame, level > 0.002 {
            let mask = MaskParams(rect: rect, radius: radius, opacity: 1, adjust: adjust)
            compositor.drawQuad(
                encoder, texture: frame.texture, rect: rect, targetSize: targetSize, fit: .fill,
                opacity: opacity * level, mask: mask)
            if rect.height >= style.minLabelHeight {
                drawLabel(tile.name, in: rect, opacity: opacity * level, encoder: encoder, targetSize: targetSize)
            }
        }

        if visual.emphasis > 0.002 {
            let stroke = max(2, Double(rect.height) * style.borderFraction)
            let alpha = style.speakerBorder.w * Float(min(visual.emphasis, 1)) * opacity
            let border = style.speakerBorder
            let color = SIMD4(border.x * alpha, border.y * alpha, border.z * alpha, alpha)
            let shape = ShapeParams(
                rect: Self.vector(rect), color: color, radius: Float(radius), stroke: Float(stroke), softness: 0)
            compositor.drawShape(encoder, shape: shape, bounds: rect, targetSize: targetSize)
        }
    }

    /// Nhãn tên nhỏ ở góc dưới trái của hình.
    private func drawLabel(
        _ name: String, in rect: CGRect, opacity: Float, encoder: any MTLRenderCommandEncoder, targetSize: CGSize
    ) {
        let text = Self.shortened(name)
        guard !text.isEmpty else { return }
        let fontSize = Self.bucket(Double(rect.height) * 0.055, range: 14...30)
        let padding = (Double(fontSize) * TextRasterizer.paddingRatio).rounded(.up)
        let margin = max(6, Double(rect.height) * 0.03)
        let size = measure(text, size: fontSize)
        let width = min(size.width + padding * 2 + 4, Double(rect.width) - margin * 2)
        let height = Self.boxHeight(lineHeight: size.lineHeight, padding: padding)
        guard width > padding * 2 + 8, height < Double(rect.height) - margin * 2 else { return }
        let box = CGRect(
            x: (Double(rect.minX) + margin).rounded(), y: (Double(rect.maxY) - margin - height).rounded(),
            width: width.rounded(.up), height: height)
        fill(
            box, color: style.labelColor, opacity: opacity, radius: height * 0.3, encoder: encoder,
            targetSize: targetSize)
        drawText(text, size: fontSize, in: box, opacity: opacity, encoder: encoder, targetSize: targetSize)
    }

    /// Tên giữa thẻ khi chưa có hình.
    private func drawCardName(
        _ name: String, in rect: CGRect, opacity: Float, encoder: any MTLRenderCommandEncoder, targetSize: CGSize
    ) {
        let text = Self.shortened(name)
        guard !text.isEmpty else { return }
        // Thẻ dẹt của "Dải người tắt camera" thì chữ theo chiều cao thẻ; khung 16:9 thì chữ vừa phải giữa khung.
        let isChip = rect.width > rect.height * 2.4
        let fontSize = Self.bucket(Double(rect.height) * (isChip ? 0.4 : 0.09), range: 14...48)
        let padding = (Double(fontSize) * TextRasterizer.paddingRatio).rounded(.up)
        let size = measure(text, size: fontSize)
        let width = min(size.width + padding * 2 + 4, Double(rect.width) * 0.92)
        let height = Self.boxHeight(lineHeight: size.lineHeight, padding: padding)
        guard width > padding * 2 + 8, height < Double(rect.height) else { return }
        let box = CGRect(
            x: (Double(rect.midX) - width / 2).rounded(), y: (Double(rect.midY) - height / 2).rounded(),
            width: width.rounded(.up), height: height)
        drawText(text, size: fontSize, in: box, opacity: opacity * 0.9, encoder: encoder, targetSize: targetSize)
    }

    private func drawText(
        _ text: String, size: Int, in box: CGRect, opacity: Float, encoder: any MTLRenderCommandEncoder,
        targetSize: CGSize
    ) {
        let key = TextKey(
            text: text, style: TextStyle(fontSize: CGFloat(size), lineHeightMultiple: 1),
            width: Int(box.width), height: Int(box.height), scale: 1)
        guard let texture = texts.texture(for: key) else { return }
        compositor.drawQuad(encoder, texture: texture, rect: box, targetSize: targetSize, opacity: opacity)
    }

    private func fill(
        _ rect: CGRect, color: SIMD4<Float>, opacity: Float, radius: Double, encoder: any MTLRenderCommandEncoder,
        targetSize: CGSize
    ) {
        let alpha = color.w * opacity
        let premultiplied = SIMD4(color.x * alpha, color.y * alpha, color.z * alpha, alpha)
        let shape = ShapeParams(
            rect: Self.vector(rect), color: premultiplied, radius: Float(radius), stroke: 0, softness: 0)
        compositor.drawShape(encoder, shape: shape, bounds: rect, targetSize: targetSize)
    }

    /// Bề rộng và chiều cao dòng của một tên, cùng phông với ``TextRasterizer`` (đo một lần mỗi tên và cỡ).
    /// Chiều cao lấy từ chính dòng chữ: tên có emoji hay chữ Hán dùng phông thay thế cao hơn phông hệ thống.
    private func measure(_ text: String, size: Int) -> TextMetrics {
        let key = MetricsKey(text: text, size: size)
        if let known = metrics[key] { return known }
        let font =
            CTFontCreateUIFontForLanguage(.emphasizedSystem, CGFloat(size), "vi" as CFString)
            ?? CTFontCreateWithName("Helvetica Neue" as CFString, CGFloat(size), nil)
        let attributes = [kCTFontAttributeName: font] as CFDictionary
        var result = TextMetrics(
            width: Double(size) * Double(text.count) * 0.6,
            lineHeight: Double(CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)))
        let normalized = text.precomposedStringWithCanonicalMapping
        if let attributed = CFAttributedStringCreate(nil, normalized as CFString, attributes) {
            let line = CTLineCreateWithAttributedString(attributed)
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            let width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            result.width = Double(width).rounded(.up)
            result.lineHeight = max(result.lineHeight, Double(ascent + descent + leading))
        }
        if metrics.count > 2_000 { metrics.removeAll(keepingCapacity: true) }
        metrics[key] = result
        return result
    }

    // MARK: Phụ trợ (kiểm được không cần GPU)

    /// Tên gọn: bỏ khoảng trắng hai đầu, dài quá ``maxNameLength`` ký tự thì cắt và thêm "…".
    static func shortened(_ name: String) -> String {
        var text = Substring(name)
        while let first = text.first, first.isWhitespace { text = text.dropFirst() }
        while let last = text.last, last.isWhitespace { text = text.dropLast() }
        guard text.count > maxNameLength else { return String(text) }
        return String(text.prefix(maxNameLength - 1)) + "…"
    }

    /// Chiều cao ô chữ một dòng: đủ cả dòng chữ thật (phông hệ thống cao khoảng 1,19 lần cỡ chữ) cộng lề hai đầu.
    /// Ô thấp hơn dòng chữ thì Core Text bỏ cả dòng và nhãn hiện trống (lỗi tên người dự Zoom bị mất 15/12).
    static func boxHeight(lineHeight: Double, padding: Double) -> Double {
        let line = lineHeight.isFinite && lineHeight > 0 ? lineHeight : 0
        return (line + 1).rounded(.up) + padding * 2
    }

    /// Cỡ chữ làm tròn theo bậc 2 điểm ảnh để đệm chữ không phình khi khung đang phóng.
    static func bucket(_ value: Double, range: ClosedRange<Int>) -> Int {
        guard value.isFinite else { return range.lowerBound }
        let even = Int((value / 2).rounded()) * 2
        return min(max(even, range.lowerBound), range.upperBound)
    }

    /// Vùng cắt của bộ vẽ: `clip` giao với texture; rỗng thì `nil`.
    static func scissor(_ clip: PixelRect, in size: CGSize) -> MTLScissorRect? {
        guard clip.x.isFinite, clip.y.isFinite, clip.width.isFinite, clip.height.isFinite else { return nil }
        let minX = max(0, Int(clip.x.rounded(.down)))
        let minY = max(0, Int(clip.y.rounded(.down)))
        let maxX = min(Int(size.width), Int((clip.x + clip.width).rounded(.up)))
        let maxY = min(Int(size.height), Int((clip.y + clip.height).rounded(.up)))
        guard maxX > minX, maxY > minY else { return nil }
        return MTLScissorRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private static func vector(_ rect: CGRect) -> SIMD4<Float> {
        SIMD4(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
    }
}
