import Foundation
import VietText

/// Một từ của câu tách theo khoảng trắng, kèm khoá so khớp.
///
/// Khoá là `VietText.foldLoose` của từ, bỏ hết khoảng trắng: "Giê-ru-sa-lem," → "gierusalem", "Lord's" → "lords".
/// Tiếng Việt mỗi từ là một âm tiết hoặc một tên riêng có gạch nối, nên so khớp theo khoá là so theo ranh giới âm
/// tiết; tiếng Anh là so theo ranh giới từ, không phân biệt hoa thường.
struct TextWord: Sendable, Hashable {
    var text: String
    var key: String
    var range: Range<String.Index>
}

enum TextWords {
    static func key(_ word: some StringProtocol) -> String {
        VietText.foldLoose(String(word)).replacingOccurrences(of: " ", with: "")
    }

    /// Các từ của `text` (bỏ khoảng trắng), theo thứ tự.
    static func split(_ text: String) -> [TextWord] {
        var words: [TextWord] = []
        var start: String.Index?
        var index = text.startIndex
        while index < text.endIndex {
            if text[index].isWhitespace {
                if let begin = start {
                    words.append(word(text, begin..<index))
                    start = nil
                }
            } else if start == nil {
                start = index
            }
            index = text.index(after: index)
        }
        if let begin = start {
            words.append(word(text, begin..<text.endIndex))
        }
        return words
    }

    /// Khoá của các từ trong một cụm cố định (mục bảng thuật ngữ, tên sách), bỏ từ rỗng.
    static func keys(of phrase: String) -> [String] {
        split(phrase).map(\.key).filter { !$0.isEmpty }
    }

    private static func word(_ text: String, _ range: Range<String.Index>) -> TextWord {
        let piece = text[range]
        return TextWord(text: String(piece), key: key(piece), range: range)
    }
}
