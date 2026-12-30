import AppKit
import CoreGraphics
import CoreModel
import CoreText
import Foundation
import Testing

@testable import RenderEngine

@Suite("TextRenderer")
struct TextRendererTests {
    static let frame = CGSize(width: 1680, height: 640)
    static let verse = [
        "Ẩn náu nơi Đấng Chí Cao,",
        "Ở dưới bóng Đấng Toàn Năng,",
        "Tôi nói về Đức Giê-hô-va rằng:",
        "Ngài là nơi nương náu tôi",
    ]
    .joined(separator: "\n")

    static func block(
        _ string: String,
        style: ResolvedTextStyle = SceneKit.style(),
        autoFit: AutoFit = .none,
        maxLines: Int? = nil
    ) -> TextBlock {
        TextBlock(string: string, style: style, autoFit: autoFit, maxLines: maxLines)
    }

    @Test("Dò lỗi M9: khung vẽ 0 hay số lạ từ tệp hỏng không làm văng, chữ vẫn dựng được")
    func degenerateCanvasDoesNotCrash() {
        for canvas in [CGSize.zero, CGSize(width: 0, height: 1080), CGSize(width: CGFloat.nan, height: 1080)] {
            let layout = CanvasLayout(canvasSize: canvas, targetSize: CGSize(width: 1920, height: 1080))
            #expect(layout.scale.isFinite && layout.scale > 0)
            let size = layout.pixelSize(CGSize(width: 800, height: 200))
            #expect(size.width >= 1 && size.width <= CanvasLayout.maxPixels)
        }
        #expect(CanvasLayout.pixels(.infinity) == CanvasLayout.maxPixels)
        #expect(CanvasLayout.pixels(.nan) == 1)
        let result = TextRenderer.render(
            Self.block("A"), frameSize: CGSize(width: CGFloat.infinity, height: 10), scale: .infinity)
        #expect(result.lineCount >= 0)
    }

    @Test("Chữ vừa khung: không co, không cắt, đủ 4 dòng")
    func fitsWithoutShrink() {
        let result = TextRenderer.render(Self.block(Self.verse), frameSize: Self.frame, scale: 1)
        #expect(result.fontScale == 1)
        #expect(result.lineCount == 4)
        #expect(!result.truncated)
        #expect(result.bitmap.width == 1680 + result.padding * 2)
        #expect(result.bitmap.height == 640 + result.padding * 2)
    }

    @Test("Dấu chồng ở dòng trên cùng không bị cắt: còn khoảng trống phía trên nét cao nhất")
    func diacriticsNotClipped() throws {
        let style = SceneKit.style(vertical: .top)
        let result = TextRenderer.render(Self.block(Self.verse, style: style), frameSize: Self.frame, scale: 1)
        let rows = try #require(result.bitmap.inkRows())
        #expect(rows.lowerBound > 0)
        #expect(rows.upperBound < result.bitmap.height - 1)
    }

    @Test("Co chữ theo bước 2% tới khi vừa, không thấp hơn minScale")
    func shrinksToFit() {
        let long = Array(repeating: Self.verse, count: 2).joined(separator: "\n")
        let autoFit = AutoFit(mode: .shrink, minScale: 0.5)
        let result = TextRenderer.render(Self.block(long, autoFit: autoFit), frameSize: Self.frame, scale: 1)
        #expect(result.fontScale < 1)
        #expect(result.fontScale >= 0.5)
        let steps = (1 - result.fontScale) / TextRenderer.shrinkStep
        #expect(abs(steps - steps.rounded()) < 1e-6)
        #expect(!result.truncated)
        #expect(result.lineCount == 8)
    }

    @Test("Số đo cho ô sửa chữ: cùng tỉ lệ co và cỡ chữ với lần dựng, khoảng dòng theo lineHeight")
    func metricsMatchRender() {
        let long = Array(repeating: Self.verse, count: 2).joined(separator: "\n")
        let block = Self.block(long, autoFit: AutoFit(mode: .shrink, minScale: 0.5))
        let result = TextRenderer.render(block, frameSize: Self.frame, scale: 1)
        let metrics = TextRenderer.metrics(block, frameSize: Self.frame, scale: 1)
        #expect(metrics.fontScale == result.fontScale)
        let size = CGFloat(block.style.fontSize) * CGFloat(result.fontScale)
        #expect(abs(metrics.font.pointSize - size) < 0.01)
        let natural = metrics.ascent + metrics.descent + CTFontGetLeading(metrics.font as CTFont)
        #expect(abs(metrics.lineAdvance - natural * CGFloat(block.style.lineHeight)) < 0.01)
        #expect(metrics.blockHeight(lines: 8) <= Self.frame.height + 0.5)
    }

    @Test("Co tới minScale vẫn tràn: cắt dòng cuối bằng dấu ba chấm và báo cắt")
    func truncatesWhenStillOverflowing() {
        let long = Array(repeating: Self.verse, count: 6).joined(separator: "\n")
        let autoFit = AutoFit(mode: .shrink, minScale: 0.9)
        let result = TextRenderer.render(Self.block(long, autoFit: autoFit), frameSize: Self.frame, scale: 1)
        #expect(result.truncated)
        #expect(abs(result.fontScale - 0.9) < 1e-9)
        #expect(result.lineCount < 24)
    }

    @Test("overflows trùng với render(...).truncated, không vẽ ảnh (TD.8 PR 3)")
    func overflowsMatchesRender() {
        let long = Array(repeating: Self.verse, count: 6).joined(separator: "\n")
        let blocks = [
            Self.block(Self.verse), Self.block(long), Self.block(long, autoFit: AutoFit(mode: .shrink, minScale: 0.9)),
            Self.block(long, autoFit: AutoFit(mode: .shrink, minScale: 0.2)), Self.block(Self.verse, maxLines: 2),
        ]
        for block in blocks {
            let rendered = TextRenderer.render(block, frameSize: Self.frame, scale: 1).truncated
            #expect(TextRenderer.overflows(block, frameSize: Self.frame) == rendered)
        }
    }

    @Test("maxLines giới hạn số dòng")
    func respectsMaxLines() {
        let result = TextRenderer.render(Self.block(Self.verse, maxLines: 2), frameSize: Self.frame, scale: 1)
        #expect(result.lineCount == 2)
        #expect(result.truncated)
    }

    @Test("Không co (autoFit none) mà tràn: vẫn cắt, không vẽ ra ngoài khung quá phần chừa")
    func noShrinkStillTruncates() {
        let long = Array(repeating: Self.verse, count: 4).joined(separator: "\n")
        let result = TextRenderer.render(Self.block(long), frameSize: Self.frame, scale: 1)
        #expect(result.fontScale == 1)
        #expect(result.truncated)
    }

    @Test("Căn trên và căn dưới đặt chữ ở hai đầu khung")
    func verticalAlignment() throws {
        let top = TextRenderer.render(
            Self.block("Ngợi khen Chúa", style: SceneKit.style(vertical: .top)),
            frameSize: Self.frame,
            scale: 1
        )
        let bottom = TextRenderer.render(
            Self.block("Ngợi khen Chúa", style: SceneKit.style(vertical: .bottom)),
            frameSize: Self.frame,
            scale: 1
        )
        let topRows = try #require(top.bitmap.inkRows())
        let bottomRows = try #require(bottom.bitmap.inkRows())
        #expect(topRows.lowerBound < top.padding + 60)
        #expect(bottomRows.upperBound > bottom.bitmap.height - bottom.padding - 60)
    }

    @Test("Lời song ngữ ở 4K: dòng dịch không chạm dấu nặng dưới dòng cuối lời chính")
    func bilingualBlocksDoNotTouch() throws {
        // Trường hợp Phuoc gặp 2026-12-10: "ĐƯỢC" (dấu nặng dưới) ở dòng cuối, dòng dịch chữ hoa ngay dưới.
        let text = """
            NÀY TRŨNG BÓNG TỐI ẤY, NẰM NGĂN CÁCH GIỮA ĐÂY
            VÀ NGÀN NGỌN NÚI LỚN, CON CHẲNG VƯỢT ĐƯỢC
            //
            HOW GREAT THE CHASM THAT LAY BETWEEN US
            HOW HIGH THE MOUNTAIN I COULD NOT CLIMB
            """
        let parts = try #require(BilingualLyrics.split(text))
        let frame = PixelRect(x: 120, y: 140, width: 1680, height: 800)
        let base = SceneKit.style(size: 72)
        let frames = BilingualLyrics.frames(in: frame, mainFontSize: base.fontSize)
        let styles = BilingualLyrics.styles(base)
        let scale: CGFloat = 2  // khung vẽ 1920 dựng ra 3840
        func inkRows(_ string: String, _ style: ResolvedTextStyle, _ rect: PixelRect) throws -> ClosedRange<Int> {
            let result = TextRenderer.render(
                Self.block(string, style: style),
                frameSize: CGSize(width: rect.width * scale, height: rect.height * scale),
                scale: scale
            )
            #expect(!result.truncated)
            let rows = try #require(result.bitmap.inkRows())
            let origin = Int((rect.y * scale).rounded()) - result.padding
            return (origin + rows.lowerBound)...(origin + rows.upperBound)
        }
        let main = try inkRows(parts.main, styles.main, frames.main)
        let translation = try inkRows(parts.translation, styles.translation, frames.translation)
        let clearance = translation.lowerBound - main.upperBound
        let gap = Int(BilingualLyrics.gap(mainFontSize: base.fontSize, frameHeight: frame.height) * scale)
        #expect(clearance >= gap, "Khoảng trống giữa nét thấp nhất lời chính và nét cao nhất lời dịch: \(clearance) px")
    }

    @Test("Căn trái và căn phải đặt chữ ở hai bên khung")
    func horizontalAlignment() throws {
        let left = PixelImage(
            TextRenderer.render(
                Self.block("Hallelujah", style: SceneKit.style(alignment: .left)),
                frameSize: Self.frame,
                scale: 1
            ).bitmap
        )
        let right = PixelImage(
            TextRenderer.render(
                Self.block("Hallelujah", style: SceneKit.style(alignment: .right)),
                frameSize: Self.frame,
                scale: 1
            ).bitmap
        )
        let leftInk = try #require(left.inkBounds(background: .clear))
        let rightInk = try #require(right.inkBounds(background: .clear))
        #expect(leftInk.minX < CGFloat(left.width) / 4)
        #expect(rightInk.maxX > CGFloat(right.width) * 3 / 4)
    }

    @Test("Tỉ lệ đầu ra nhân cỡ chữ: dựng ở scale 0.5 cho chữ thấp bằng nửa")
    func scaleHalvesGlyphs() throws {
        let full = TextRenderer.render(Self.block("Đấng"), frameSize: Self.frame, scale: 1)
        let half = TextRenderer.render(
            Self.block("Đấng"),
            frameSize: CGSize(width: 840, height: 320),
            scale: 0.5
        )
        let fullRows = try #require(full.bitmap.inkRows())
        let halfRows = try #require(half.bitmap.inkRows())
        let ratio = Double(halfRows.count) / Double(fullRows.count)
        #expect(abs(ratio - 0.5) < 0.06)
    }

    @Test("Chuỗi tổ hợp (NFD) cho cùng ảnh với chuỗi dựng sẵn (NFC)")
    func normalizesToNFC() {
        let composed = "Người"
        let first = TextRenderer.render(Self.block(composed), frameSize: Self.frame, scale: 1)
        let second = TextRenderer.render(
            Self.block(composed.decomposedStringWithCanonicalMapping),
            frameSize: Self.frame,
            scale: 1
        )
        #expect(first.bitmap.pixels == second.bitmap.pixels)
    }

    @Test("Phông không có trên máy thì dùng phông hệ thống và báo lại")
    func fallsBackToSystemFont() {
        let style = SceneKit.style(family: "Phông Không Tồn Tại")
        let result = TextRenderer.render(Self.block("Chúa Nhật", style: style), frameSize: Self.frame, scale: 1)
        #expect(result.usedFallbackFont)
        #expect(result.bitmap.inkRows() != nil)
        let system = TextRenderer.render(Self.block("Chúa Nhật"), frameSize: Self.frame, scale: 1)
        #expect(!system.usedFallbackFont)
    }

    @Test("Viền nằm ngoài nét: phần tô gần như giữ nguyên, có viền đen bao ngoài")
    func strokeOutsideGlyph() {
        let text = "Ẩn náu nơi Đấng Chí Cao, Người"
        let plainStyle = SceneKit.style(size: 64)
        let plain = TextRenderer.render(Self.block(text, style: plainStyle), frameSize: Self.frame, scale: 1)
        let strokedStyle = SceneKit.style(size: 64, stroke: TextStroke(color: .black, width: 4))
        let stroked = TextRenderer.render(Self.block(text, style: strokedStyle), frameSize: Self.frame, scale: 1)
        let plainFill = Self.count(plain.bitmap) { $0.alpha == 255 && $0.red >= 250 }
        let strokedFill = Self.count(stroked.bitmap) { $0.alpha == 255 && $0.red >= 250 }
        let dark = Self.count(stroked.bitmap) { $0.alpha == 255 && $0.red <= 5 }
        #expect(plainFill > 0)
        #expect(Double(strokedFill) >= Double(plainFill) * 0.9)
        #expect(dark > plainFill / 10)
        #expect(stroked.padding > plain.padding)
    }

    @Test("Bóng chữ: có điểm ảnh tối lệch theo độ dời, phần chừa nới ra")
    func shadowDrawn() {
        let text = "A-men"
        let plainStyle = SceneKit.style(size: 96)
        let plain = TextRenderer.render(Self.block(text, style: plainStyle), frameSize: Self.frame, scale: 1)
        let shadow = TextShadow(color: .black, radius: 6, offset: PixelPoint(x: 8, y: 8))
        let shadowStyle = SceneKit.style(size: 96, shadow: shadow)
        let shaded = TextRenderer.render(Self.block(text, style: shadowStyle), frameSize: Self.frame, scale: 1)
        let dark = Self.count(shaded.bitmap) { $0.alpha > 60 && $0.red < 40 }
        #expect(dark > 200)
        #expect(Self.count(plain.bitmap) { $0.alpha > 60 && $0.red < 40 } == 0)
        #expect(shaded.padding > plain.padding)
        let plainRows = plain.bitmap.inkRows()
        let shadedRows = shaded.bitmap.inkRows()
        #expect(plainRows != nil && shadedRows != nil)
        if let plainRows, let shadedRows {
            // Bóng lệch xuống dưới: nét thấp nhất của ảnh có bóng nằm thấp hơn (tính từ đỉnh ảnh).
            let plainBottom = plainRows.upperBound - plain.padding
            let shadedBottom = shadedRows.upperBound - shaded.padding
            #expect(shadedBottom > plainBottom)
        }
    }

    @Test("Hộp nền: phủ quanh chữ theo phần nới, góc bo trong suốt")
    func boxDrawn() throws {
        let navy = SceneKit.navy
        let box = TextBox(color: navy, padding: EdgeInsets(top: 20, right: 30, bottom: 20, left: 30), cornerRadius: 24)
        let style = SceneKit.style(size: 72, box: box)
        let result = TextRenderer.render(Self.block("Hallelujah", style: style), frameSize: Self.frame, scale: 1)
        let image = PixelImage(result.bitmap)
        let filled = Self.count(result.bitmap) { $0.alpha == 255 && $0.isClose(to: navy) }
        #expect(filled > 10_000)
        let bounds = try #require(image.inkBounds(background: .clear, threshold: 0))
        // Góc trên trái của hộp bo tròn: điểm ảnh đúng góc trong suốt, điểm giữa cạnh trái tô màu hộp.
        let corner = image.color(Int(bounds.minX), Int(bounds.minY))
        #expect(corner.alpha < 128)
        let middleLeft = image.color(Int(bounds.minX) + 2, Int(bounds.midY))
        #expect(middleLeft.isClose(to: navy))
    }

    @Test("Họ phông chữ số đều: không báo thiếu phông, chữ số rộng bằng nhau")
    func monospacedDigits() {
        let fonts = FontSource(family: FontSource.monospacedDigitFamily, weight: 600)
        let font = fonts.font(size: 80)
        func width(_ string: String) -> Double {
            let attributed = NSAttributedString(string: string, attributes: [.font: font as NSFont])
            return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil)
        }
        #expect(!fonts.usedFallback)
        #expect(abs(width("1111") - width("8888")) < 0.01)
        let style = SceneKit.style(size: 80, family: FontSource.monospacedDigitFamily)
        let result = TextRenderer.render(Self.block("10:58", style: style), frameSize: Self.frame, scale: 1)
        #expect(!result.usedFallbackFont)
        #expect(result.bitmap.inkRows() != nil)
    }

    @Test("Chuỗi rỗng cho ảnh trong suốt")
    func emptyString() {
        let result = TextRenderer.render(Self.block(""), frameSize: Self.frame, scale: 1)
        #expect(result.lineCount == 0)
        #expect(result.bitmap.inkRows() == nil)
    }

    @Test("Độ đậm CSS đổi sang thang macOS")
    func weightMapping() {
        #expect(FontSource.weight(100) == .ultraLight)
        #expect(FontSource.weight(400) == .regular)
        #expect(FontSource.weight(600) == .semibold)
        #expect(FontSource.weight(700) == .bold)
        #expect(FontSource.weight(900) == .black)
    }

    private static func count(_ bitmap: BGRABitmap, where predicate: (RGBA) -> Bool) -> Int {
        let image = PixelImage(bitmap)
        var total = 0
        for y in 0..<image.height {
            for x in 0..<image.width where predicate(image.color(x, y)) {
                total += 1
            }
        }
        return total
    }

    /// Bề rộng thật của chuỗi trên một dòng ở kiểu chữ của khối.
    static func singleLineWidth(_ block: TextBlock) -> CGFloat {
        let fonts = FontSource(family: block.style.fontFamily, weight: block.style.fontWeight)
        let layout = TextLayout(
            string: block.string, style: block.style, fonts: fonts, scale: 1, fontScale: 1, width: 100_000)
        let line = CTLineCreateWithAttributedString(layout.attributed)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// Chữ từng dòng sau khi dựng (đúng như lúc vẽ).
    static func renderedLines(_ block: TextBlock, frame: CGSize) -> [String] {
        let fonts = FontSource(family: block.style.fontFamily, weight: block.style.fontWeight)
        let (layout, _) = TextRenderer.fittedLayout(
            string: block.string, block: block, fonts: fonts, scale: 1, available: frame, maxLines: nil)
        let text = block.string as NSString
        return layout.lines.map {
            text.substring(with: NSRange(location: $0.range.location, length: $0.range.length))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    @Test("Cân dòng (Phuoc 2026-12-30, chọn A): không rớt một chữ, giữ số dòng, dòng không vượt khung")
    func balancesOrphanLine() {
        let lyric = "Lòng đơn sơ con đây xin dâng lên Chúa hôm nay."
        for alignment in [CoreModel.TextAlignment.center, .left] {
            let block = Self.block(lyric, style: SceneKit.style(alignment: alignment))
            // Khung hẹp hơn cả câu một chút: ngắt tham lam để "nay." một mình ở dòng dưới.
            let frame = CGSize(width: (Self.singleLineWidth(block) - 4).rounded(.down), height: 640)
            let lines = Self.renderedLines(block, frame: frame)
            #expect(lines.count == 2)
            #expect(lines.allSatisfy { $0.split(separator: " ").count >= 2 })
            #expect(lines.joined(separator: " ") == lyric)
            if alignment == .center {
                // Chia đều: hai dòng chênh nhau không quá một phần ba.
                let counts = lines.map(\.count)
                #expect(Double(counts.min() ?? 0) >= Double(counts.max() ?? 0) * 0.66)
            }
            let result = TextRenderer.render(block, frameSize: frame, scale: 1)
            #expect(result.lineCount == 2)
            #expect(!result.truncated)
        }
    }

    @Test("Cân dòng giữ chỗ xuống dòng có sẵn trong lời")
    func balanceKeepsManualBreaks() {
        let block = Self.block(Self.verse)
        let lines = Self.renderedLines(block, frame: Self.frame)
        #expect(lines == Self.verse.components(separatedBy: "\n"))
    }
}
