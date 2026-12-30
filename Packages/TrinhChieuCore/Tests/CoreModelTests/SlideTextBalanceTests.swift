import Testing

@testable import CoreModel

@Suite("SlideTextBalance: chia dòng cân trên nút trang")
struct SlideTextBalanceTests {
    /// Mỗi ký tự rộng 1, khoảng trắng rộng 1: dễ tính tay.
    private func lines(_ text: String, _ width: Double) -> [String] {
        SlideTextBalance.lines(text, maxWidth: width) { Double($0.count) }
    }

    @Test("Dòng vừa bề ngang giữ nguyên, xuống dòng có sẵn giữ nguyên")
    func keepsShortLines() {
        #expect(lines("A-men", 20) == ["A-men"])
        #expect(lines("Hát lên\nHa-lê-lu-gia", 20) == ["Hát lên", "Ha-lê-lu-gia"])
    }

    @Test("Không rớt một chữ xuống dòng cuối")
    func noOrphan() {
        // Tham lam ở bề ngang 22: "Ngợi khen Chúa, Đấng tạo" / "dựng trời cao" là được, nhưng cần cân.
        let result = lines("Ngợi khen Chúa, Đấng tạo dựng trời cao", 24)
        #expect(result.count == 2)
        for line in result { #expect(line.split(separator: " ").count > 1) }
        let sizes = result.map(\.count)
        #expect(Double(sizes.min() ?? 0) >= Double(sizes.max() ?? 0) * 0.5)
    }

    @Test("Câu rớt một chữ ở cách ngắt tham lam được chia lại")
    func greedyOrphanFixed() {
        // Tham lam: "Tôn vinh Vua trên muôn vua đời" (30) / "đời" — rớt một chữ.
        let result = lines("Tôn vinh Vua trên muôn vua đời đời", 30)
        #expect(result.count == 2)
        #expect(result.allSatisfy { $0.split(separator: " ").count >= 3 })
    }

    @Test("Ưu tiên ngắt sau dấu câu khi độ dài gần bằng nhau")
    func prefersPunctuation() {
        let result = lines("Hát lên, hát lên, danh Jêsus cao vời", 22)
        #expect(result.first?.hasSuffix(",") == true)
    }

    @Test("Không tách hai chữ viết hoa liền nhau khi còn cách ngắt khác")
    func keepsNamesTogether() {
        let result = lines("Xin Thánh Linh ngự đến đây", 14)
        #expect(!result.contains { $0.hasSuffix("Thánh") })
    }

    @Test("Mọi dòng không quá bề ngang và giữ đủ chữ, nhiều bề ngang")
    func respectsWidth() {
        let text = "Vì Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài"
        for width in stride(from: 12.0, through: 60, by: 3) {
            let result = lines(text, width)
            #expect(result.joined(separator: " ") == text)
            for line in result { #expect(Double(line.count) <= width) }
        }
    }

    @Test("Từ dài hơn bề ngang, bề ngang 0, chuỗi rỗng không lỗi")
    func degenerate() {
        #expect(lines("Ha-lê-lu-gia-a-men", 5) == ["Ha-lê-lu-gia-a-men"])
        #expect(lines("Một hai ba", 0) == ["Một hai ba"])
        #expect(lines("", 10) == [""])
    }
}
