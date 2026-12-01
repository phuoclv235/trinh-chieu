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
        let folded = VietText.foldLoose(String(word))
        guard folded.utf8.contains(0x20) else { return folded }
        return String(String.UnicodeScalarView(folded.unicodeScalars.filter { $0 != " " }))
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

    /// Chữ các từ của `text` (tách như ``split(_:)``), không tính khoá.
    static func pieces(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Khoá của các từ trong một cụm cố định (mục bảng thuật ngữ, tên sách), bỏ từ rỗng.
    ///
    /// Nhớ kết quả theo cụm: bảng thuật ngữ khoảng 100 mục được so với mỗi câu, mỗi dòng phụ đề.
    static func keys(of phrase: String) -> [String] {
        if let cached = phraseKeys.value(for: phrase) { return cached }
        let keys = split(phrase).map(\.key).filter { !$0.isEmpty }
        phraseKeys.store(keys, for: phrase)
        return keys
    }

    private static let phraseKeys = PhraseKeyCache()

    /// Bộ nhớ khoá của cụm cố định, an toàn giữa các luồng; quá `limit` cụm thì xoá hết làm lại.
    private final class PhraseKeyCache: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [String: [String]] = [:]
        private let limit = 4_096

        func value(for phrase: String) -> [String]? {
            lock.lock()
            defer { lock.unlock() }
            return storage[phrase]
        }

        func store(_ keys: [String], for phrase: String) {
            lock.lock()
            defer { lock.unlock() }
            if storage.count >= limit { storage.removeAll(keepingCapacity: true) }
            storage[phrase] = keys
        }
    }

    private static func word(_ text: String, _ range: Range<String.Index>) -> TextWord {
        let piece = text[range]
        return TextWord(text: String(piece), key: key(piece), range: range)
    }
}
