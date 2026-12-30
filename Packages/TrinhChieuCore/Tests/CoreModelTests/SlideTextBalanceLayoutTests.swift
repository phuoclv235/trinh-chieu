import Foundation
import Testing

@testable import CoreModel

/// Cân dòng chữ trang chiếu (Phuoc 2026-12-30, chọn A): không còn dòng chỉ có một chữ, các dòng canh giữa dài gần
/// bằng nhau, số dòng không đổi.
@Suite("SlideTextBalance: cân dòng chữ trên LED")
struct SlideTextBalanceLayoutTests {
    /// Đo như phông đơn cách: mỗi ký tự rộng 1, khoảng trắng giữa hai chữ rộng 1.
    static func width(_ words: [String]) -> (Range<Int>) -> Double {
        { range in
            let slice = words[range]
            return Double(slice.reduce(0) { $0 + $1.count } + max(0, slice.count - 1))
        }
    }

    /// Ngắt tham lam như `CTTypesetterSuggestLineBreak`: nhồi chữ tới khi quá bề rộng.
    static func greedy(_ words: [String], maxWidth: Double) -> [Int] {
        let measure = width(words)
        var counts: [Int] = []
        var start = 0
        while start < words.count {
            var end = start + 1
            while end < words.count, measure(start..<(end + 1)) <= maxWidth { end += 1 }
            counts.append(end - start)
            start = end
        }
        return counts
    }

    static func lines(_ text: String, maxWidth: Double, mode: SlideTextBalance.Mode = .balance) -> [String] {
        let words = text.split(separator: " ").map(String.init)
        let ranges = SlideTextBalance.lines(
            words: words, greedyCounts: greedy(words, maxWidth: maxWidth), maxWidth: maxWidth, mode: mode,
            width: width(words))
        return ranges.map { words[$0].joined(separator: " ") }
    }

    @Test("Ngắt tham lam rớt một chữ thì cân lại thành hai dòng gần bằng nhau")
    func balancesOrphan() {
        let text = "Lòng đơn sơ con đây xin dâng lên Chúa hôm nay."
        let words = text.split(separator: " ").map(String.init)
        let maxWidth = Double(text.count - 3)
        #expect(Self.greedy(words, maxWidth: maxWidth).last == 1)
        let result = Self.lines(text, maxWidth: maxWidth)
        #expect(result.count == 2)
        #expect(result.allSatisfy { $0.split(separator: " ").count > 1 })
        let lengths = result.map(\.count)
        #expect(abs(lengths[0] - lengths[1]) <= 6)
        #expect(result.allSatisfy { Double($0.count) <= maxWidth })
    }

    @Test("Giữ đúng số dòng của cách ngắt tham lam, mọi dòng vẫn vừa khung")
    func keepsLineCount() {
        let text =
            "Vì Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài, hầu cho hễ ai tin Con ấy không bị hư mất mà được sự sống đời đời."
        let words = text.split(separator: " ").map(String.init)
        for maxWidth in stride(from: 24.0, through: 70, by: 3) {
            let greedyCount = Self.greedy(words, maxWidth: maxWidth).count
            let result = Self.lines(text, maxWidth: maxWidth)
            #expect(result.count == greedyCount)
            #expect(result.allSatisfy { Double($0.count) <= maxWidth })
            #expect(result.joined(separator: " ") == text)
            #expect(result.allSatisfy { $0.split(separator: " ").count > 1 })
        }
    }

    @Test("Ưu tiên ngắt sau dấu phẩy")
    func prefersPunctuation() {
        let result = Self.lines("Ngài là Vua hiển vinh trên trời cao, vì quá yêu thương tội nhân", maxWidth: 50)
        #expect(result.first?.hasSuffix(",") == true)
    }

    @Test("Không tách hai chữ viết hoa liền nhau khi có chỗ ngắt khác gần bằng")
    func keepsProperNouns() {
        let result = Self.lines("Xin Cha ban cho thêm dầu Nguyện Cha ban lửa Thánh Linh muôn muôn đời", maxWidth: 40)
        #expect(!result.contains { $0.hasSuffix("Thánh") })
    }

    @Test("Canh trái chỉ kéo chữ xuống để dòng cuối không còn một chữ, các dòng trên giữ như cũ")
    func avoidOrphanOnly() {
        let text = "Nhờ ơn Cứu Chúa dẫn dắt mỗi bước ta không nao"
        let words = text.split(separator: " ").map(String.init)
        let maxWidth = Double(text.count - 2)
        #expect(Self.greedy(words, maxWidth: maxWidth) == [10, 1])
        let result = Self.lines(text, maxWidth: maxWidth, mode: .avoidOrphan)
        #expect(result == ["Nhờ ơn Cứu Chúa dẫn dắt mỗi bước ta", "không nao"])
    }

    @Test("Một dòng, hai chữ, dữ liệu lệch thì giữ nguyên cách ngắt tham lam")
    func fallsBack() {
        let words = ["Ha-lê-lu-gia"]
        #expect(
            SlideTextBalance.lines(
                words: words, greedyCounts: [1], maxWidth: 10, mode: .balance, width: Self.width(words))
                == [0..<1])
        let pair = ["A", "B"]
        #expect(
            SlideTextBalance.lines(
                words: pair, greedyCounts: [3], maxWidth: 10, mode: .balance, width: Self.width(pair))
                == [0..<3])
        // Chữ quá dài không vừa khung: không có cách cân nào, giữ tham lam.
        let long = ["Giê-hô-va-Di-rê-Giê-hô-va", "ban"]
        #expect(
            SlideTextBalance.lines(
                words: long, greedyCounts: [1, 1], maxWidth: 8, mode: .balance, width: Self.width(long))
                == [0..<1, 1..<2])
    }

    @Test("Cách cân theo canh lề: chỉ canh giữa mới chia đều")
    func modeForAlignment() {
        #expect(SlideTextBalance.mode(for: .center) == .balance)
        #expect(SlideTextBalance.mode(for: .left) == .avoidOrphan)
        #expect(SlideTextBalance.mode(for: .right) == .avoidOrphan)
        #expect(SlideTextBalance.mode(for: .justified) == .avoidOrphan)
    }
}
