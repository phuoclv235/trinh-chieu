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

    @Test("Khung trên dưới phủ kín khung gốc; kiểu lời dịch nhỏ và dịu hơn")
    func layout() {
        let frame = PixelRect(x: 100, y: 200, width: 3000, height: 1000)
        let frames = BilingualLyrics.frames(in: frame)
        #expect(frames.main == PixelRect(x: 100, y: 200, width: 3000, height: 580))
        #expect(frames.translation == PixelRect(x: 100, y: 780, width: 3000, height: 420))
        let base = ResolvedTextStyle(TextStyle(fontWeight: 600, fontSize: 100, shadow: TextShadow.none))
        let styles = BilingualLyrics.styles(base)
        #expect(styles.main.verticalAlignment == .bottom && styles.main.fontSize == 100)
        #expect(styles.translation.verticalAlignment == .top)
        #expect(abs(styles.translation.fontSize - 70) < 1e-9)
        #expect(styles.translation.fontWeight == 400)
        #expect(styles.translation.color.alpha < base.color.alpha)
    }
}
