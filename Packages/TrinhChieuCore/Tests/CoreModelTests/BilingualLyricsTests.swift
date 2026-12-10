import Foundation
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
