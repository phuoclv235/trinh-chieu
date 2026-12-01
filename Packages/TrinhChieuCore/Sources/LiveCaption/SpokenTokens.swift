import Foundation
import VietText

/// Một mẩu của lời nói đã chép thành chữ, sau khi đổi số đọc thành chữ số.
struct SpokenToken: Sendable, Hashable {
    enum Kind: Sendable, Hashable {
        /// Một từ: `lower` là chữ thường giữ dấu (NFC), `folded` là chữ đã gộp dấu.
        case word(lower: String, folded: String)
        /// Một số. `fromWords` cho biết số được đọc bằng chữ ("mười sáu"); `lastWord` là chữ cuối của cách đọc đó.
        case number(Int, fromWords: Bool, lastWord: String?)
        /// Dấu ":" (hoặc ".") đứng giữa hai chữ số.
        case colon
        /// Gạch nối đứng sau một số ("16-18").
        case dash
    }

    var kind: Kind
    var range: Range<String.Index>

    var lower: String? {
        if case .word(let lower, _) = kind { return lower }
        return nil
    }

    var folded: String? {
        if case .word(_, let folded) = kind { return folded }
        return nil
    }

    var number: Int? {
        if case .number(let value, _, _) = kind { return value }
        return nil
    }

    var isDigitNumber: Bool {
        if case .number(_, let fromWords, _) = kind { return !fromWords }
        return false
    }
}

/// Tách lời nói thành từ, số và dấu; đổi số đọc thành chữ số.
enum SpokenTokenizer {
    static let dashes: Set<Character> = ["-", "\u{2010}", "\u{2011}", "\u{2012}", "\u{2013}", "\u{2014}", "\u{2212}"]

    static func tokenize(_ text: String, language: CaptionLanguage) -> [SpokenToken] {
        SpokenNumbers.normalize(scan(text), language: language)
    }

    /// NFC rồi viết thường. Chữ chỉ gồm Latin dưới U+0300 và Latin mở rộng U+1E00–U+1EFF (mọi chữ tiếng Việt dựng
    /// sẵn) đã ở dạng NFC nên bỏ qua bước chuẩn hoá của Foundation (chậm trên Linux).
    static func normalizedLowercase(_ piece: String) -> String {
        let composed = piece.unicodeScalars.allSatisfy { $0.value < 0x0300 || (0x1E00...0x1EFF).contains($0.value) }
        return (composed ? piece : piece.precomposedStringWithCanonicalMapping).lowercased()
    }

    /// Tách thô: chuỗi chữ cái liền nhau là một từ (gạch nối, dấu nháy, dấu câu đều tách từ), chuỗi chữ số là một số.
    static func scan(_ text: String) -> [SpokenToken] {
        var tokens: [SpokenToken] = []
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character.isLetter {
                var end = text.index(after: index)
                while end < text.endIndex, text[end].isLetter { end = text.index(after: end) }
                let piece = String(text[index..<end])
                let lower = normalizedLowercase(piece)
                tokens.append(SpokenToken(kind: .word(lower: lower, folded: VietText.fold(piece)), range: index..<end))
                index = end
            } else if isDigit(character) {
                var end = text.index(after: index)
                while end < text.endIndex, isDigit(text[end]) { end = text.index(after: end) }
                let value = Int(text[index..<end].prefix(4)) ?? 0
                tokens.append(SpokenToken(kind: .number(value, fromWords: false, lastWord: nil), range: index..<end))
                index = end
            } else {
                let next = text.index(after: index)
                let previousIsNumber = tokens.last?.number != nil
                if character == ":" || character == ".", previousIsNumber, next < text.endIndex, isDigit(text[next]) {
                    tokens.append(SpokenToken(kind: .colon, range: index..<next))
                } else if dashes.contains(character), previousIsNumber {
                    tokens.append(SpokenToken(kind: .dash, range: index..<next))
                }
                index = next
            }
        }
        return tokens
    }

    static func isDigit(_ character: Character) -> Bool {
        character.isASCII && character.isNumber
    }
}

/// Đổi số đọc bằng chữ thành số: tiếng Việt ("mười sáu", "hai mươi ba", "một trăm mười chín", "hăm mốt", "tư",
/// "một trăm lẻ năm"), tiếng Anh ("sixteen", "twenty-three", "one hundred nineteen").
///
/// Từ số tiếng Việt so trên chữ thường **giữ dấu**, vì gộp dấu sẽ lẫn "tư" với "từ", "năm" với "nam", "sáu" với
/// "sau".
enum SpokenNumbers {
    static func normalize(_ tokens: [SpokenToken], language: CaptionLanguage) -> [SpokenToken] {
        var result: [SpokenToken] = []
        var index = 0
        while index < tokens.count {
            let parsed = language == .english ? parseEnglish(tokens, at: index) : parseVietnamese(tokens, at: index)
            if let parsed, parsed.end > index {
                let (value, end) = parsed
                let range = tokens[index].range.lowerBound..<tokens[end - 1].range.upperBound
                let last = tokens[end - 1].lower
                result.append(SpokenToken(kind: .number(value, fromWords: true, lastWord: last), range: range))
                index = end
            } else {
                result.append(tokens[index])
                index += 1
            }
        }
        return result
    }

    // MARK: - Tiếng Việt

    static let vietnameseUnits: [String: Int] = [
        "không": 0, "một": 1, "hai": 2, "ba": 3, "bốn": 4, "tư": 4, "năm": 5, "sáu": 6, "bảy": 7, "bẩy": 7,
        "tám": 8, "chín": 9,
    ]
    /// Hàng đơn vị đứng sau hàng chục: "hai mươi mốt", "mười lăm", "hăm tư".
    static let vietnameseUnitsAfterTens: [String: Int] = [
        "mốt": 1, "một": 1, "hai": 2, "ba": 3, "bốn": 4, "tư": 4, "năm": 5, "lăm": 5, "nhăm": 5, "sáu": 6,
        "bảy": 7, "bẩy": 7, "tám": 8, "chín": 9,
    ]

    static func parseVietnamese(_ tokens: [SpokenToken], at start: Int) -> (value: Int, end: Int)? {
        func word(_ index: Int) -> String? { index < tokens.count ? tokens[index].lower : nil }
        func unit(_ index: Int) -> Int? { word(index).flatMap { vietnameseUnits[$0] } }

        var index = start
        var total = 0
        var hasHundreds = false
        if let hundreds = unit(index), hundreds > 0, word(index + 1) == "trăm" {
            total = hundreds * 100
            index += 2
            hasHundreds = true
            if let zero = word(index), zero == "lẻ" || zero == "linh", let ones = unit(index + 1), ones > 0 {
                return (total + ones, index + 2)
            }
        }
        if word(index) == "mười" {
            total += 10
            index += 1
            if let ones = word(index).flatMap({ vietnameseUnitsAfterTens[$0] }), ones != 1 || word(index) == "một" {
                total += ones
                index += 1
            }
            return (total, index)
        }
        if word(index) == "hăm" {
            total += 20
            index += 1
            if let ones = word(index).flatMap({ vietnameseUnitsAfterTens[$0] }) {
                total += ones
                index += 1
            }
            return (total, index)
        }
        if let tens = unit(index), tens >= 2, word(index + 1) == "mươi" {
            total += tens * 10
            index += 2
            if let ones = word(index).flatMap({ vietnameseUnitsAfterTens[$0] }) {
                total += ones
                index += 1
            }
            return (total, index)
        }
        if let ones = unit(index) {
            // "một trăm hai" đọc là 120 theo cách nói thường ngày.
            return (total + (hasHundreds ? ones * 10 : ones), index + 1)
        }
        return hasHundreds ? (total, index) : nil
    }

    // MARK: - Tiếng Anh

    static let englishOnes: [String: Int] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
        "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
    ]
    static let englishTens: [String: Int] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80,
        "ninety": 90,
    ]

    static func parseEnglish(_ tokens: [SpokenToken], at start: Int) -> (value: Int, end: Int)? {
        func word(_ index: Int) -> String? { index < tokens.count ? tokens[index].lower : nil }

        var index = start
        var total = 0
        var matched = false
        if let first = word(index), let hundreds = first == "a" ? Optional(1) : englishOnes[first], hundreds > 0,
            word(index + 1) == "hundred"
        {
            total = hundreds * 100
            index += 2
            matched = true
            if word(index) == "and", word(index + 1).map({ englishOnes[$0] != nil || englishTens[$0] != nil }) == true {
                index += 1
            }
        }
        if let tens = word(index).flatMap({ englishTens[$0] }) {
            total += tens
            index += 1
            matched = true
            if let ones = word(index).flatMap({ englishOnes[$0] }), (1...9).contains(ones) {
                total += ones
                index += 1
            }
        } else if let ones = word(index).flatMap({ englishOnes[$0] }) {
            total += ones
            index += 1
            matched = true
        }
        return matched ? (total, index) : nil
    }
}
