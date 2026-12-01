import Foundation
import VietText

/// Lý do một kết quả của bộ dịch không được lên phụ đề.
public enum TranslationOutputError: Error, Sendable, Equatable {
    /// Rỗng sau khi làm sạch. Đây cũng là cách bộ dịch báo đoạn nguồn không có nghĩa: bên gọi bỏ qua, không coi là
    /// hỏng.
    case empty
    /// Dài hơn `max(3 × số ký tự nguồn, 80)` ký tự.
    case tooLong
    /// Trùng nguồn (sau khi gộp dấu) mà nguồn dài từ 4 từ trở lên.
    case unchanged
    /// Không phải ngôn ngữ đích.
    case wrongLanguage
}

/// Làm sạch và kiểm kết quả của bộ dịch.
public enum TranslationOutput {
    /// Tiền tố nhãn mà mô hình hay tự thêm, so không phân biệt hoa thường.
    public static let labelPrefixes = [
        "translation:", "translated text:", "english translation:", "english:", "vietnamese translation:",
        "vietnamese:", "bản dịch:", "dịch:", "tiếng anh:", "tiếng việt:",
    ]
    /// Cặp ngoặc kép bọc ngoài được bỏ.
    static let quotePairs: [(open: Character, close: Character)] = [
        ("\"", "\""), ("\u{201C}", "\u{201D}"), ("'", "'"), ("\u{2018}", "\u{2019}"), ("\u{00AB}", "\u{00BB}"),
    ]

    /// Làm sạch và kiểm kết quả của bộ dịch trước khi cho lên phụ đề.
    ///
    /// Làm sạch: gộp mọi khoảng trắng và xuống dòng thành một dấu cách; bỏ cặp ngoặc kép bọc ngoài; bỏ tiền tố kiểu
    /// "Translation:", "Bản dịch:". Sau đó ném ``TranslationOutputError`` theo thứ tự `empty`, `tooLong`,
    /// `unchanged`, `wrongLanguage`.
    public static func validated(_ raw: String, for request: TranslationRequest) throws -> String {
        let text = cleaned(raw)
        guard !text.isEmpty else { throw TranslationOutputError.empty }
        if text.count > max(3 * request.text.count, 80) {
            throw TranslationOutputError.tooLong
        }
        if TextWords.pieces(request.text).count >= 4, VietText.fold(text) == VietText.fold(request.text) {
            throw TranslationOutputError.unchanged
        }
        if isWrongLanguage(text, target: request.target) {
            throw TranslationOutputError.wrongLanguage
        }
        return text
    }

    /// Mục bảng thuật ngữ có trong nguồn mà bản dịch không dùng đúng chữ đích (so sau khi gộp dấu, bỏ hoa thường và
    /// dấu câu). Không tự sửa bản dịch.
    public static func glossaryMisses(in output: String, for request: TranslationRequest) -> [GlossaryEntry] {
        let present = Glossary(entries: request.glossary).matches(in: request.text, language: request.source)
        let keys = TextWords.split(output).map(\.key).filter { !$0.isEmpty }
        return present.filter { entry in
            let target = TextWords.keys(of: entry.text(in: request.target))
            return !target.isEmpty && !contains(keys, target)
        }
    }

    // MARK: - Nội bộ

    static func cleaned(_ raw: String) -> String {
        var text = TranslationPrompt.flatten(raw)
        while true {
            let before = text
            text = unquoted(withoutLabel(text))
            if text == before { return text }
        }
    }

    static func withoutLabel(_ text: String) -> String {
        let lower = text.lowercased()
        for prefix in labelPrefixes where lower.hasPrefix(prefix) {
            return String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    /// Bỏ một cặp ngoặc bọc ngoài khi bên trong không còn ngoặc cùng loại ("A" và "B" thì giữ).
    static func unquoted(_ text: String) -> String {
        guard text.count >= 2, let first = text.first, let last = text.last else { return text }
        for pair in quotePairs where first == pair.open && last == pair.close {
            let inner = text.dropFirst().dropLast()
            guard !inner.contains(pair.open), !inner.contains(pair.close) else { return text }
            return inner.trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    /// Đích tiếng Anh: trên 20% từ viết thường mang dấu chỉ tiếng Việt mới có (từ viết hoa là tên riêng, không tính;
    /// "café", "résumé", "señor" không tính). Đích tiếng Việt: từ 6 từ trở lên mà không từ nào có dấu. Tiếng khác
    /// không kiểm.
    static func isWrongLanguage(_ text: String, target: CaptionLanguage) -> Bool {
        let words = TextWords.pieces(text)
        switch target {
        case .english:
            let lowercase = words.filter { $0.first(where: \.isLetter)?.isLowercase == true }
            guard !lowercase.isEmpty else { return false }
            let marked = lowercase.filter(isDistinctlyVietnamese).count
            return Double(marked) > 0.2 * Double(lowercase.count)
        case .vietnamese:
            return words.count >= 6 && !words.contains(where: hasVietnameseMarks)
        default:
            return false
        }
    }

    /// Dấu thanh và dấu mũ, trăng, móc của tiếng Việt, hoặc chữ đ.
    static let vietnameseMarks: Set<Unicode.Scalar> = [
        "\u{0300}", "\u{0301}", "\u{0303}", "\u{0309}", "\u{0323}", "\u{0302}", "\u{0306}", "\u{031B}",
    ]

    static func hasVietnameseMarks(_ word: String) -> Bool {
        guard word.utf8.contains(where: { $0 >= 0x80 }) else { return false }
        return word.decomposedStringWithCanonicalMapping.unicodeScalars.contains {
            vietnameseMarks.contains($0) || $0 == "đ" || $0 == "Đ"
        }
    }

    /// Dấu chỉ tiếng Việt dùng: móc, nặng, móc râu (ơ, ư), trăng (ă).
    static let distinctlyVietnameseMarks: Set<Unicode.Scalar> = ["\u{0309}", "\u{0323}", "\u{031B}", "\u{0306}"]

    /// Từ chắc là tiếng Việt: có chữ đ, có dấu chỉ tiếng Việt dùng, hoặc một chữ cái mang hai dấu (mũ kèm thanh: "ế").
    /// Dấu sắc, huyền, ngã đơn lẻ như trong từ mượn tiếng Anh ("café", "señor") không đủ.
    static func isDistinctlyVietnamese(_ word: String) -> Bool {
        guard word.utf8.contains(where: { $0 >= 0x80 }) else { return false }
        var marksOnLetter = 0
        for scalar in word.decomposedStringWithCanonicalMapping.unicodeScalars {
            if scalar == "đ" || scalar == "Đ" || distinctlyVietnameseMarks.contains(scalar) { return true }
            if vietnameseMarks.contains(scalar) {
                marksOnLetter += 1
                if marksOnLetter >= 2 { return true }
            } else {
                marksOnLetter = 0
            }
        }
        return false
    }

    static func contains(_ keys: [String], _ phrase: [String]) -> Bool {
        guard phrase.count <= keys.count else { return false }
        return (0...(keys.count - phrase.count)).contains { start in
            zip(keys[start..<(start + phrase.count)], phrase).allSatisfy { $0 == $1 }
        }
    }
}
