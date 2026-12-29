/// Chia dòng cân cho chữ trên nút trang của lưới Slides (Phuoc 2026-12-30: "Text cho canh giữa và cân đối xuống dòng
/// cho phù hợp luôn, tránh bị rớt 1 chữ làm chênh lệch dòng quá dài dòng quá ngắn"). Chỉ dùng để hiện trên nút; lời gốc
/// và chữ trên LED không đổi. Thuần, đo chữ qua hàm truyền vào để test được trên Linux; mẫu `design/slide-text-font.html`
/// chạy cùng thuật toán bằng JavaScript.
///
/// Mỗi dòng lời (ngăn bằng xuống dòng có sẵn) vừa bề ngang thì giữ nguyên. Dòng dài phải xuống dòng thì giữ đúng số dòng
/// ít nhất cần có, rồi chọn chỗ ngắt để các dòng dài gần bằng nhau (bình phương phần hụt so với dòng dài nhất nhỏ nhất),
/// ưu tiên ngắt sau dấu câu, tránh tách hai chữ viết hoa liền nhau. Không bao giờ để một dòng chỉ còn một chữ khi dòng lời có từ ba chữ trở lên.
public enum SlideTextBalance {
    /// - Parameters:
    ///   - text: lời của trang, có thể nhiều dòng.
    ///   - maxWidth: bề ngang chỗ vẽ chữ.
    ///   - width: bề ngang của một đoạn chữ (một từ, hay khoảng trắng " ").
    /// - Returns: các dòng đã chia, theo thứ tự.
    public static func lines(_ text: String, maxWidth: Double, width: (String) -> Double) -> [String] {
        let space = width(" ")
        return text.split(separator: "\n", omittingEmptySubsequences: false).flatMap { line -> [String] in
            let words = line.split(separator: " ").map(String.init)
            guard words.count > 1, maxWidth > 0 else { return [words.joined(separator: " ")] }
            let sizes = words.map(width)
            return balance(words: words, sizes: sizes, space: space, maxWidth: maxWidth)
        }
    }

    static func balance(words: [String], sizes: [Double], space: Double, maxWidth: Double) -> [String] {
        let count = words.count
        // Bề ngang đoạn từ i đến j - 1.
        func span(_ i: Int, _ j: Int) -> Double {
            sizes[i..<j].reduce(0, +) + space * Double(j - i - 1)
        }
        if span(0, count) <= maxWidth { return [words.joined(separator: " ")] }
        // Số dòng ít nhất theo cách ngắt tham lam (một từ dài hơn bề ngang vẫn chiếm một dòng).
        var target = 0
        var start = 0
        while start < count {
            var end = start + 1
            while end < count, span(start, end + 1) <= maxWidth { end += 1 }
            target += 1
            start = end
        }
        guard target > 1 else { return [words.joined(separator: " ")] }
        // Quy hoạch động: cost[k][j] = chia j từ đầu thành k dòng; mỗi dòng không quá bề ngang (trừ từ đơn quá dài).
        let infinity = Double.greatestFiniteMagnitude
        var cost = Array(repeating: Array(repeating: infinity, count: count + 1), count: target + 1)
        var from = Array(repeating: Array(repeating: 0, count: count + 1), count: target + 1)
        cost[0][0] = 0
        for k in 1...target {
            for j in k...count {
                for i in (k - 1)..<j where cost[k - 1][i] < infinity {
                    let w = span(i, j)
                    guard w <= maxWidth || j - i == 1 else { continue }
                    // Dòng một chữ khi dòng lời có từ ba chữ: phạt nặng, chỉ dùng khi không còn cách khác.
                    let orphan = (j - i == 1 && count >= 3) ? maxWidth * maxWidth * 4 : 0
                    // Ngắt ngay sau dấu câu được thưởng nhẹ.
                    let punctuation = (j < count && words[j - 1].last.map { ",;:.!?—–".contains($0) } == true)
                    // Không tách hai chữ viết hoa liền nhau (Thánh Linh, Tin Lành, Đức Chúa Trời).
                    let name = j < count && isCapitalized(words[j - 1]) && isCapitalized(words[j])
                    let slack = maxWidth - min(w, maxWidth)
                    let bonus = punctuation ? maxWidth * maxWidth * 0.04 : 0
                    let value = cost[k - 1][i] + slack * slack + orphan + (name ? maxWidth * maxWidth * 0.5 : 0) - bonus
                    if value < cost[k][j] {
                        cost[k][j] = value
                        from[k][j] = i
                    }
                }
            }
        }
        guard cost[target][count] < infinity else { return [words.joined(separator: " ")] }
        var result: [String] = []
        var end = count
        for k in stride(from: target, to: 0, by: -1) {
            let begin = from[k][end]
            result.append(words[begin..<end].joined(separator: " "))
            end = begin
        }
        return result.reversed()
    }

    private static func isCapitalized(_ word: String) -> Bool {
        guard let first = word.first, first.isLetter else { return false }
        return first.isUppercase
    }
}
