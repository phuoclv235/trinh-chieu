import Testing

@testable import Lighting

@Suite("Chữ giao diện của Đèn (TQ.1)")
struct LightingUITextTests {
    @Test("Chưa gắn bộ tra: trả câu tiếng Việt, điền %@ lần lượt, %% thành %")
    func fillsWithoutLookup() {
        #expect(LightingUIText.fill("Đèn %@ ở kênh %@", ["3", "12"]) == "Đèn 3 ở kênh 12")
        #expect(LightingUIText.fill("Mức %@%%", ["80"]) == "Mức 80%")
        #expect(LightingUIText.fill("Thiếu %@ và %@", ["1"]) == "Thiếu 1 và ")
        #expect(LightingUIText.fill("Không có chỗ điền", []) == "Không có chỗ điền")
    }
}
