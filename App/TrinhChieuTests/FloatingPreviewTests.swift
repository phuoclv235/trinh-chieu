import CoreGraphics
import Testing

@testable import TrinhChieu

@Suite("Khung LED nổi khi ẩn dải: kéo về góc gần nhất")
struct FloatingPreviewTests {
    private let item = CGSize(width: 264, height: 159)
    private let area = CGSize(width: 1280, height: 700)

    @Test("Kéo ngắn thì ở nguyên góc, kéo qua nửa vùng thì sang góc bên kia")
    func snapping() {
        let start = FloatingPreviewCorner.bottomLeading
        #expect(start.snapped(translation: CGSize(width: 40, height: -30), item: item, area: area) == .bottomLeading)
        #expect(start.snapped(translation: CGSize(width: 900, height: 0), item: item, area: area) == .bottomTrailing)
        #expect(start.snapped(translation: CGSize(width: 0, height: -500), item: item, area: area) == .topLeading)
        let right = FloatingPreviewCorner.topTrailing
        #expect(right.snapped(translation: CGSize(width: -1000, height: 600), item: item, area: area) == .bottomLeading)
    }
}
