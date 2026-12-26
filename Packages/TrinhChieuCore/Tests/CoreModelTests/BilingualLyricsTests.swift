import Foundation
import Synchronization
import Testing

@testable import CoreModel

@Suite("Lời song ngữ")
struct BilingualLyricsTests {
    @Test("Tách theo dòng // đầu tiên, bỏ khoảng trắng hai đầu")
    func split() {
        let text = "Ân điển lạ lùng\nCứu kẻ hư mất như tôi\n  //  \nAmazing grace\nThat saved a wretch // like me"
        let parts = BilingualLyrics.split(text)
        #expect(parts?.main == "Ân điển lạ lùng\nCứu kẻ hư mất như tôi")
        #expect(parts?.translation == "Amazing grace\nThat saved a wretch // like me")
    }

    @Test("L26: dán với xuống dòng CRLF vẫn tách được")
    func splitCRLF() {
        let parts = BilingualLyrics.split("Ân điển lạ lùng\r\n//\r\nAmazing grace\r\n")
        #expect(parts?.main == "Ân điển lạ lùng")
        #expect(parts?.translation == "Amazing grace")
        #expect(BilingualLyrics.mainOnly("Ân điển\r\n//\r\nGrace") == "Ân điển")
    }

    @Test("Không có dòng tách, hoặc một bên rỗng: chiếu như cũ")
    func noSplit() {
        #expect(BilingualLyrics.split("Ân điển lạ lùng") == nil)
        #expect(BilingualLyrics.split("Lời // giữa dòng") == nil)
        #expect(BilingualLyrics.split("//\nAmazing grace") == nil)
        #expect(BilingualLyrics.split("Ân điển\n//\n  \n") == nil)
        #expect(BilingualLyrics.split("") == nil)
    }

    @Test("Hai khung cách nhau theo cỡ chữ lời chính, chia đều quanh vạch giữa; kiểu lời dịch nhỏ và dịu hơn")
    func layout() {
        let frame = PixelRect(x: 100, y: 200, width: 3000, height: 1000)
        let frames = BilingualLyrics.frames(in: frame, mainFontSize: 100)
        // Khoảng hở 35 (0,35 cỡ chữ): 17 phía trên vạch giữa (780), 18 phía dưới.
        #expect(frames.main == PixelRect(x: 100, y: 200, width: 3000, height: 563))
        #expect(frames.translation == PixelRect(x: 100, y: 798, width: 3000, height: 402))
        #expect(frames.translation.y - (frames.main.y + frames.main.height) == 35)
        #expect(frames.translation.y + frames.translation.height == frame.y + frame.height)
        let base = ResolvedTextStyle(TextStyle(fontWeight: 600, fontSize: 100, shadow: TextShadow.none))
        let styles = BilingualLyrics.styles(base)
        #expect(styles.main.verticalAlignment == .bottom && styles.main.fontSize == 100)
        #expect(styles.translation.verticalAlignment == .top)
        #expect(abs(styles.translation.fontSize - 70) < 1e-9)
        #expect(styles.translation.fontWeight == 400)
        #expect(styles.translation.color.alpha < base.color.alpha)
    }

    @Test("Khoảng hở tỉ lệ cỡ chữ, có trần theo chiều cao khung")
    func gapScales() {
        #expect(BilingualLyrics.gap(mainFontSize: 72, frameHeight: 800) == 25)
        #expect(BilingualLyrics.gap(mainFontSize: 144, frameHeight: 1600) == 50)
        // Chữ rất to trong khung thấp: không quá 20% chiều cao khung.
        #expect(BilingualLyrics.gap(mainFontSize: 400, frameHeight: 300) == 60)
        #expect(BilingualLyrics.gap(mainFontSize: 0, frameHeight: 300) == 0)
    }
}

@Suite("Lời song ngữ theo căn dọc của Mẫu")
struct BilingualAlignmentTests {
    static let frame = PixelRect(x: 100, y: 200, width: 3000, height: 1000)

    static func blocks(_ alignment: VerticalAlignment) -> (main: TextBlock, translation: TextBlock) {
        var base = TextStyle(fontWeight: 600, fontSize: 100, shadow: TextShadow.none)
        base.verticalAlignment = alignment
        let styles = BilingualLyrics.styles(ResolvedTextStyle(base))
        let fit = AutoFit(mode: .shrink, minScale: 0.6)
        return (
            TextBlock(string: "Ân điển lạ lùng\nCứu kẻ hư mất như tôi", style: styles.main, autoFit: fit),
            TextBlock(string: "Amazing grace\nThat saved a wretch like me", style: styles.translation, autoFit: fit)
        )
    }

    /// Đỉnh chữ lời chính và đáy chữ lời dịch theo chiều cao tự nhiên (lời chính căn đáy, lời dịch căn đỉnh).
    static func ink(_ alignment: VerticalAlignment) -> (top: Double, bottom: Double, gap: Double) {
        let b = blocks(alignment)
        let f = BilingualLyrics.frames(in: frame, main: b.main, translation: b.translation, alignment: alignment)
        let mainHeight = BilingualLyrics.naturalHeight(b.main, width: frame.width)
        let translationHeight = BilingualLyrics.naturalHeight(b.translation, width: frame.width)
        #expect(f.main.y == frame.y && f.translation.y + f.translation.height == frame.y + frame.height)
        return (
            f.main.y + f.main.height - mainHeight, f.translation.y + translationHeight,
            f.translation.y - (f.main.y + f.main.height)
        )
    }

    @Test("Mẫu căn trên: cụm sát đỉnh khung")
    func top() {
        let ink = Self.ink(.top)
        #expect(ink.top == Self.frame.y)
        #expect(ink.gap == 35)
    }

    @Test("Mẫu căn dưới: cụm sát đáy khung, không bị giữ ở giữa")
    func bottom() {
        let ink = Self.ink(.bottom)
        #expect(ink.bottom == Self.frame.y + Self.frame.height)
        #expect(ink.gap == 35)
    }

    @Test("Mẫu căn giữa: cụm nằm giữa khung")
    func middle() {
        let ink = Self.ink(.middle)
        let above = ink.top - Self.frame.y
        let below = Self.frame.y + Self.frame.height - ink.bottom
        #expect(abs(above - below) <= 1)
    }

    @Test("Cụm cao hơn khung: chia khung theo tỉ lệ cũ để hai khối tự co")
    func overflowFallsBack() {
        let b = Self.blocks(.bottom)
        let small = PixelRect(x: 0, y: 0, width: 3000, height: 300)
        let f = BilingualLyrics.frames(in: small, main: b.main, translation: b.translation, alignment: .bottom)
        #expect(f == BilingualLyrics.frames(in: small, mainFontSize: 100))
    }

    @Test("Chưa gắn bộ đo: ước lượng, khung hẹp ngắt nhiều dòng hơn")
    func estimate() {
        let b = Self.blocks(.top)
        let estimate = BilingualLyrics.naturalHeight(b.main, width: 3000)
        #expect(estimate == BilingualLyrics.estimatedHeight(b.main, width: 3000).rounded(.up))
        // Bước ngắt dòng theo bề rộng: khung hẹp thì nhiều dòng hơn, cao hơn.
        #expect(
            BilingualLyrics.estimatedHeight(b.main, width: 600) > BilingualLyrics.estimatedHeight(b.main, width: 3000))
    }

    @Test("Đo chiều cao nhiều lần không ăn thêm ngăn xếp (N1)")
    func repeatedMeasureKeepsStackFlat() throws {
        // Bề rộng riêng của test này; bộ đo trả số không hợp lệ nên test khác chạy song song vẫn dùng ước lượng.
        let width = 1_234.5
        let addresses = Mutex<[UInt]>([])
        BilingualLyrics.setHeightMeasure { _, asked in
            var marker = 0
            let address = withUnsafeMutablePointer(to: &marker) { UInt(bitPattern: $0) }
            if asked == width { addresses.withLock { $0.append(address) } }
            return .nan
        }
        defer { BilingualLyrics.setHeightMeasure(nil) }
        let block = Self.blocks(.top).main
        for _ in 0..<2_000 {
            _ = BilingualLyrics.naturalHeight(block, width: width)
        }
        let seen = addresses.withLock { $0 }
        let first = try #require(seen.first)
        let last = try #require(seen.last)
        #expect(seen.count == 2_000)
        #expect(max(first, last) - min(first, last) < 1_024)
    }
}
