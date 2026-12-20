import CoreModel
import Foundation
import Importers
import VietText

/// Hợp âm trong lời chép từ trang web (TA.2 mục 4.4 bước 2).
enum ChordRules {
    /// Mẫu hợp âm: `A` đến `G`, tuỳ chọn `#` hoặc `b`, tuỳ chọn `m`, `maj`, `min`, `sus`, `dim`, `aug`, `add` và số,
    /// tuỳ chọn `/` và nốt trầm. "Am", "C#m7", "Gsus4", "D/F#" là hợp âm; "Amen", "Be" thì không.
    static func isChord(_ token: Substring) -> Bool {
        let scalars = Array(token.unicodeScalars)
        var index = 0
        guard readRoot(scalars, &index) else { return false }
        var steps = 0
        while index < scalars.count, steps < 8 {
            steps += 1
            if readQuality(scalars, &index) { continue }
            if readDigits(scalars, &index) { continue }
            if index + 1 < scalars.count, isAccidental(scalars[index]), isDigit(scalars[index + 1]) {
                index += 1
                continue
            }
            break
        }
        if index < scalars.count, scalars[index] == "/" {
            index += 1
            guard readRoot(scalars, &index) else { return false }
        }
        return index == scalars.count
    }

    private static let qualities: [[Unicode.Scalar]] = ["maj", "min", "sus", "dim", "aug", "add", "m", "M"].map {
        Array($0.unicodeScalars)
    }

    private static func readRoot(_ scalars: [Unicode.Scalar], _ index: inout Int) -> Bool {
        guard index < scalars.count, ("A"..."G").contains(scalars[index]) else { return false }
        index += 1
        if index < scalars.count, isAccidental(scalars[index]) { index += 1 }
        return true
    }

    private static func readQuality(_ scalars: [Unicode.Scalar], _ index: inout Int) -> Bool {
        for quality in qualities where index + quality.count <= scalars.count {
            if Array(scalars[index..<(index + quality.count)]) == quality {
                index += quality.count
                return true
            }
        }
        return false
    }

    private static func readDigits(_ scalars: [Unicode.Scalar], _ index: inout Int) -> Bool {
        let start = index
        while index < scalars.count, isDigit(scalars[index]) { index += 1 }
        return index > start
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        ("0"..."9").contains(scalar)
    }

    private static func isAccidental(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "#" || scalar == "b" || scalar == "\u{266F}" || scalar == "\u{266D}"
    }

    /// Dấu đứng chen giữa các hợp âm trên dòng hợp âm.
    private static let fillers: Set<Substring> = ["|", "||", "-", "–", "/", "%", ".", "..."]

    /// Số hợp âm nếu cả dòng chỉ gồm hợp âm (có hay không có ngoặc vuông, ngoặc đơn; được có một chữ dẫn kết thúc
    /// bằng dấu hai chấm như "Intro:"); `nil` nếu có chữ khác.
    static func chordOnlyCount(_ line: String) -> Int? {
        // Kiểm rẻ: dòng hợp âm bắt đầu bằng nốt, ngoặc hay dấu chen, hoặc bằng một chữ dẫn kết thúc bằng ":".
        guard let firstScalar = line.unicodeScalars.first else { return nil }
        if !Self.chordStarts.contains(firstScalar) {
            guard let space = line.firstIndex(of: " "), line[..<space].hasSuffix(":") else { return nil }
        }
        var count = 0
        var tokens = line.split(separator: " ")
        if tokens.count > 1, let first = tokens.first, first.hasSuffix(":") { tokens.removeFirst() }
        for token in tokens {
            if fillers.contains(token) { continue }
            var core = token
            if let first = core.first, first == "[" || first == "(", let last = core.last, last == "]" || last == ")",
                core.count > 2
            {
                core = core.dropFirst().dropLast()
            }
            guard isChord(core) else { return nil }
            count += 1
        }
        return count > 0 ? count : nil
    }

    private static let chordStarts: Set<Unicode.Scalar> = [
        "A", "B", "C", "D", "E", "F", "G", "[", "(", "|", "-", "\u{2013}", "/", "%", ".",
    ]

    /// Bỏ hợp âm trong ngoặc vuông giữa dòng lời: "[C]Chúa là [Am]ánh sáng" thành "Chúa là ánh sáng". Trả `nil` khi
    /// dòng không có hợp âm nào trong ngoặc vuông.
    static func strippingInlineChords(_ line: String) -> String? {
        guard line.utf8.contains(0x5B) else { return nil }
        var result = ""
        var removed = false
        var rest = line[...]
        while let open = rest.firstIndex(of: "[") {
            result += rest[..<open]
            let afterOpen = rest.index(after: open)
            guard let close = rest[afterOpen...].firstIndex(of: "]") else {
                result += rest[open...]
                rest = rest[rest.endIndex...]
                break
            }
            let inner = rest[afterOpen..<close]
            if isChord(inner) {
                removed = true
            } else {
                result += rest[open...close]
            }
            rest = rest[rest.index(after: close)...]
        }
        result += rest
        guard removed else { return nil }
        return result.split(separator: " ").joined(separator: " ")
    }
}

/// Dấu lặp "(x2)", "x2", "(2 lần)", "(hát 2 lần)" (TA.2 mục 4.4 bước 3).
enum RepeatMarks {
    /// Tách dấu lặp ở cuối dòng: phần chữ còn lại (có thể rỗng khi dấu đứng riêng) và số lần (2 đến 9).
    static func split(_ line: String) -> (rest: String, count: Int)? {
        let trimmed = line.trimmingSpaces()
        guard let last = trimmed.last else { return nil }
        if last == ")" || last == "]" {
            let opener: Character = last == ")" ? "(" : "["
            if let open = trimmed.lastIndex(of: opener) {
                let inner = trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)]
                if let count = count(inParentheses: String(inner)) {
                    return (String(trimmed[..<open]).trimmingSpaces(), count)
                }
            }
        }
        // Dạng trần: từ cuối bắt đầu hoặc kết thúc bằng x/X/×; kiểm rẻ trước khi gộp dấu.
        let start = trimmed.lastIndex(of: " ").map { trimmed.index(after: $0) } ?? trimmed.startIndex
        let token = trimmed[start...]
        guard let head = token.first, let tail = token.last,
            Self.markLetters.contains(head) || Self.markLetters.contains(tail),
            let count = bareCount(VietText.fold(String(token)))
        else { return nil }
        return (String(trimmed[..<start]).split(separator: " ").joined(separator: " "), count)
    }

    static let markLetters: Set<Character> = ["x", "X", "×"]

    /// "x2", "×2", "2x".
    static func bareCount(_ folded: String) -> Int? {
        var text = Substring(folded)
        if let first = text.first, first == "x" || first == "×" {
            text = text.dropFirst()
        } else if let last = text.last, last == "x" || last == "×" {
            text = text.dropLast()
        } else {
            return nil
        }
        return smallCount(text)
    }

    /// "x2", "x 2", "2x", "2 lần", "hát 2 lần", "lặp lại 2 lần".
    static func count(inParentheses inner: String) -> Int? {
        // Kiểm rẻ: phải có một chữ số từ 2 đến 9.
        guard inner.utf8.contains(where: { $0 >= 0x32 && $0 <= 0x39 }) else { return nil }
        var folded = VietText.fold(inner)
        for prefix in ["hat lai ", "hat ", "lap lai ", "lap ", "repeat "] where folded.hasPrefix(prefix) {
            folded.removeFirst(prefix.count)
            break
        }
        let compact = folded.replacingOccurrences(of: " ", with: "")
        if let count = bareCount(compact) { return count }
        for suffix in ["lan", "times"] where compact.hasSuffix(suffix) {
            return smallCount(compact.dropLast(suffix.count))
        }
        return nil
    }

    private static func smallCount(_ text: Substring) -> Int? {
        guard text.count == 1, let value = Int(text), (2...9).contains(value) else { return nil }
        return value
    }
}

/// Nhận dòng nhãn đoạn như bộ phân tích `LyricsText` (để gắn dấu lặp vào đúng đoạn và biết văn bản có nhãn).
struct LabelReader {
    /// Văn bản đã dùng nhãn ngoặc vuông thì dòng không có ngoặc luôn là lời.
    let allowsBareLabels: Bool

    init(lines: [String]) {
        allowsBareLabels = !lines.contains { Self.isBracketLabel($0) }
    }

    static func isBracketLabel(_ line: String) -> Bool {
        line.hasPrefix("[") && line.hasSuffix("]") && line.count > 2
    }

    /// Nhãn của dòng (đứng riêng hoặc đứng đầu dòng lời), hoặc `nil`.
    func label(_ line: String) -> GroupLabel? {
        if Self.isBracketLabel(line) {
            let inner = String(line.dropFirst().dropLast()).trimmingSpaces()
            return LyricsText.knownLabel(inner) ?? GroupLabel(kind: .custom, custom: inner)
        }
        guard allowsBareLabels, !line.isEmpty else { return nil }
        if !Self.isSmallNumber(line), let label = LyricsText.knownLabel(line) { return label }
        guard let separator = line.firstIndex(where: { $0 == ":" || $0 == "." }) else { return nil }
        let after = line.index(after: separator)
        guard after < line.endIndex, line[after].isWhitespace else { return nil }
        let head = String(line[..<separator])
        if line[separator] == ".", !Self.isSmallNumber(head) { return nil }
        guard let label = LyricsText.knownLabel(head) else { return nil }
        if label.kind == .verse, label.number == nil { return nil }
        return label
    }

    static func isSmallNumber(_ text: String) -> Bool {
        (1...3).contains(text.count) && text.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

/// Ngắt dòng quá dài (TA.2 mục 4.4 bước 7).
enum LineBreaker {
    static let punctuation: Set<Character> = [",", ";", ":", ".", "!", "?"]

    /// Các dòng không dài hơn `maxCharacters` (trừ một từ dài hơn cả mức, để nguyên). Ưu tiên ngắt ngay sau dấu câu gần
    /// giữa (trong khoảng một phần tư độ dài quanh giữa), không có thì ở dấu cách gần giữa nhất. Không ngắt giữa từ.
    static func lines(_ line: String, maxCharacters: Int) -> [String] {
        guard maxCharacters > 0, line.utf8.count > maxCharacters else { return [line] }
        let characters = Array(line)
        guard characters.count > maxCharacters else { return [line] }
        // Vị trí từng ký tự trong chuỗi gốc, để cắt chuỗi con thay vì dựng lại từng ký tự.
        let positions = Array(line.indices) + [line.endIndex]
        var cuts: [Range<Int>] = []
        split(characters, 0..<characters.count, maxCharacters: maxCharacters, into: &cuts)
        return cuts.map { String(line[positions[$0.lowerBound]..<positions[$0.upperBound]]) }
    }

    private static func split(
        _ characters: [Character], _ part: Range<Int>, maxCharacters: Int, into result: inout [Range<Int>]
    ) {
        guard part.count > maxCharacters else {
            result.append(part)
            return
        }
        let middle = part.lowerBound + part.count / 2
        var bestPunctuation: Int?
        var bestSpace: Int?
        for index in part where characters[index] == " " && index > part.lowerBound {
            let distance = abs(index - middle)
            if distance < abs((bestSpace ?? Int.max / 2) - middle) { bestSpace = index }
            if punctuation.contains(characters[index - 1]), distance * 4 <= part.count,
                distance < abs((bestPunctuation ?? Int.max / 2) - middle)
            {
                bestPunctuation = index
            }
        }
        guard let cut = bestPunctuation ?? bestSpace, cut + 1 < part.upperBound else {
            result.append(part)
            return
        }
        split(characters, part.lowerBound..<cut, maxCharacters: maxCharacters, into: &result)
        split(characters, (cut + 1)..<part.upperBound, maxCharacters: maxCharacters, into: &result)
    }
}
