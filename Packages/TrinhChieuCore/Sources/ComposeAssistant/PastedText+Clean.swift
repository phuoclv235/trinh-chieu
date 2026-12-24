import CoreModel
import Foundation
import Importers
import VietText

/// Văn bản dán đã làm sạch, từng dòng, kèm số dòng gốc.
public struct CleanedText: Sendable, Hashable {
    public struct Line: Sendable, Hashable {
        public var text: String
        /// Dòng của văn bản bạn dán, đếm từ 1.
        public var sourceLine: Int

        public init(text: String, sourceLine: Int) {
            self.text = text
            self.sourceLine = sourceLine
        }
    }

    /// Đã bỏ khoảng trắng hai đầu; dòng trống giữ lại (chữ rỗng), không quá hai dòng trống liền nhau, không có dòng
    /// trống ở đầu và cuối.
    public var lines: [Line]
    public var issues: [ComposeIssue]
    /// Số dòng bỏ vì chỉ có đường dẫn hoặc biểu tượng.
    var junkLineCount = 0

    public init(lines: [Line], issues: [ComposeIssue]) {
        self.lines = lines
        self.issues = issues
    }
}

extension PastedText {
    /// Bước 1 chung cho cả hai khả năng của trợ lý soạn (TA.2 mục 4.2). Không bao giờ ném lỗi; văn bản rỗng (hoặc chỉ
    /// có khoảng trắng, dấu câu, biểu tượng) trả `lines` rỗng và cảnh báo `empty`.
    ///
    /// Thứ tự: cắt ở `ComposeLimits.maxCharacters` (ranh giới ký tự); `VietText.normalize` (NFC, LF, bỏ ký tự điều
    /// khiển); cắt số dòng ở `ComposeLimits.maxLines`; U+2028, U+2029 thành xuống dòng; bỏ ký tự vô hình; khoảng trắng
    /// lạ thành dấu cách; gộp dấu cách; bỏ dòng chỉ là đường dẫn hay chỉ có biểu tượng cảm xúc, bỏ biểu tượng cảm xúc
    /// đứng đầu dòng làm gạch đầu dòng; cắt dòng ở `ComposeLimits.maxLineCharacters`; gộp dòng trống.
    public static func clean(_ text: String) -> CleanedText {
        TextCleaner.clean(text)
    }
}

/// Cách viết số cho thông báo: "20 000".
enum ComposeFormat {
    static func number(_ value: Int) -> String {
        let digits = String(abs(value))
        var groups: [Substring] = []
        var end = digits.endIndex
        while end > digits.startIndex {
            let start = digits.index(end, offsetBy: -3, limitedBy: digits.startIndex) ?? digits.startIndex
            groups.insert(digits[start..<end], at: 0)
            end = start
        }
        return (value < 0 ? "-" : "") + groups.joined(separator: " ")
    }
}

enum TextCleaner {
    static func clean(_ input: String) -> CleanedText {
        var issues: [ComposeIssue] = []
        var text = input
        // Số ký tự không vượt số byte UTF-8: chỉ đếm ký tự (tốn) khi văn bản có thể quá dài.
        let characterCount = text.utf8.count > ComposeLimits.maxCharacters ? text.count : 0
        if characterCount > ComposeLimits.maxCharacters {
            text = String(text.prefix(ComposeLimits.maxCharacters))
            let total = ComposeFormat.number(characterCount)
            let kept = ComposeFormat.number(ComposeLimits.maxCharacters)
            let message = UIText.s(
                "Văn bản có %@ ký tự; Hệ thống chỉ xét %@ ký tự đầu. Bạn dán phần còn lại riêng.", "\(total)", "\(kept)"
            )
            issues.append(.warning(.truncated, line: nil, message))
        }
        var rawLines = VietText.normalize(text).split(separator: "\n", omittingEmptySubsequences: false)
        if rawLines.count > ComposeLimits.maxLines {
            let total = ComposeFormat.number(rawLines.count)
            let message = UIText.s(
                "Văn bản có %@ dòng; Hệ thống chỉ xét %@ dòng đầu.", "\(total)", "\(ComposeLimits.maxLines)")
            issues.append(.warning(.truncated, line: nil, message))
            rawLines = Array(rawLines.prefix(ComposeLimits.maxLines))
        }

        var lines: [CleanedText.Line] = []
        var junkLines: [Int] = []
        for (index, raw) in rawLines.enumerated() {
            let sourceLine = index + 1
            for piece in cleanScalars(raw) {
                var line = collapsingSpaces(piece)
                if line.isEmpty {
                    lines.append(CleanedText.Line(text: "", sourceLine: sourceLine))
                    continue
                }
                let mayHaveEmoji = line.unicodeScalars.contains { $0.value >= 0x2100 }
                if isLinkOnly(line) || (mayHaveEmoji && line.allSatisfy({ $0 == " " || isEmoji($0) })) {
                    junkLines.append(sourceLine)
                    continue
                }
                if mayHaveEmoji { line = droppingLeadingEmoji(line) }
                if line.utf8.count > ComposeLimits.maxLineCharacters, line.count > ComposeLimits.maxLineCharacters {
                    let length = ComposeFormat.number(line.count)
                    line = String(line.prefix(ComposeLimits.maxLineCharacters))
                        .trimmingSpaces()
                    let limit = ComposeLimits.maxLineCharacters
                    let message = UIText.s(
                        "Dòng %@ dài %@ ký tự; Hệ thống chỉ giữ %@ ký tự đầu.", "\(sourceLine)", "\(length)", "\(limit)"
                    )
                    issues.append(.warning(.lineCut, line: sourceLine, message))
                }
                lines.append(CleanedText.Line(text: line, sourceLine: sourceLine))
            }
        }
        if let first = junkLines.first {
            let message = UIText.s("Hệ thống bỏ %@ dòng chỉ có đường dẫn hoặc biểu tượng.", "\(junkLines.count)")
            issues.append(.info(.junkRemoved, line: first, message))
        }

        lines = collapsingBlankLines(lines)
        if !lines.contains(where: { line in line.text.contains { $0.isLetter || $0.isNumber } }) {
            lines = []
            let message = UIText.t("Văn bản trống. Bạn dán lời bài hát hoặc chương trình vào ô bên trái.")
            issues.append(.warning(.empty, line: nil, message))
        }
        var result = CleanedText(lines: lines, issues: ComposeIssue.sorted(issues))
        result.junkLineCount = junkLines.count
        return result
    }

    // MARK: - Ký tự

    /// Ký tự vô hình bị bỏ (U+200D chỉ được giữ khi nối hai biểu tượng cảm xúc).
    static let invisible: Set<UInt32> = [0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0x2060, 0xFEFF, 0x00AD]

    static func isOddSpace(_ value: UInt32) -> Bool {
        value == 0x09 || value == 0xA0 || (0x2000...0x200A).contains(value) || value == 0x202F || value == 0x205F
            || value == 0x3000
    }

    /// Bỏ ký tự vô hình, đổi khoảng trắng lạ thành dấu cách, tách dòng ở U+2028 và U+2029.
    static func cleanScalars(_ raw: Substring) -> [String] {
        // Dòng chỉ có ký tự thường (không ký tự vô hình, khoảng trắng lạ, ký tự tách dòng): giữ nguyên.
        let plain = raw.unicodeScalars.allSatisfy { scalar in
            let value = scalar.value
            if value < 0x80 { return value != 0x09 }
            return value != 0x2028 && value != 0x2029 && !invisible.contains(value) && !isOddSpace(value)
        }
        if plain { return [String(raw)] }
        var pieces: [String] = []
        var current = String.UnicodeScalarView()
        var dropped = false
        var previousIsEmoji = false
        func finish() {
            let piece = String(current)
            pieces.append(dropped ? piece.precomposedStringWithCanonicalMapping : piece)
            current = String.UnicodeScalarView()
            dropped = false
        }
        for scalar in raw.unicodeScalars {
            let value = scalar.value
            if value == 0x2028 || value == 0x2029 {
                finish()
                previousIsEmoji = false
                continue
            }
            if value == 0x200D, previousIsEmoji {
                current.append(scalar)
                continue
            }
            if invisible.contains(value) {
                dropped = true
                continue
            }
            if isOddSpace(value) {
                current.append(" ")
                previousIsEmoji = false
                continue
            }
            current.append(scalar)
            previousIsEmoji = isEmojiScalar(scalar)
        }
        finish()
        return pieces
    }

    static func isEmojiScalar(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 0x2100 && scalar.properties.isEmoji
    }

    /// Ký tự là biểu tượng cảm xúc (kể cả chuỗi nối, dấu chọn kiểu, màu da).
    static func isEmoji(_ character: Character) -> Bool {
        guard let first = character.unicodeScalars.first, isEmojiScalar(first) else { return false }
        return character.unicodeScalars.allSatisfy { scalar in
            isEmojiScalar(scalar) || scalar.value == 0xFE0F || scalar.value == 0x200D || scalar.value == 0x20E3
                || (0xE0020...0xE007F).contains(scalar.value)
        }
    }

    static func droppingLeadingEmoji(_ line: String) -> String {
        guard let first = line.first, isEmoji(first) else { return line }
        let rest = line.drop { $0 == " " || isEmoji($0) }
        return String(rest)
    }

    /// Gộp dấu cách liên tiếp, bỏ dấu cách ở hai đầu.
    static func collapsingSpaces(_ piece: String) -> String {
        var previousIsSpace = true
        var needsWork = false
        for byte in piece.utf8 {
            let isSpace = byte == 0x20
            if isSpace && previousIsSpace {
                needsWork = true
                break
            }
            previousIsSpace = isSpace
        }
        if !needsWork && !previousIsSpace { return piece }
        return piece.split(separator: " ").joined(separator: " ")
    }

    static func isLinkOnly(_ line: String) -> Bool {
        guard !line.utf8.contains(0x20) else { return false }
        let lower = line.lowercased()
        return lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("www.")
    }

    /// Bỏ dòng trống ở đầu và cuối; từ ba dòng trống liền nhau trở lên còn hai.
    static func collapsingBlankLines(_ lines: [CleanedText.Line]) -> [CleanedText.Line] {
        guard let first = lines.firstIndex(where: { !$0.text.isEmpty }),
            let last = lines.lastIndex(where: { !$0.text.isEmpty })
        else { return [] }
        var result: [CleanedText.Line] = []
        var blanks = 0
        for line in lines[first...last] {
            if line.text.isEmpty {
                blanks += 1
                if blanks > 2 { continue }
            } else {
                blanks = 0
            }
            result.append(line)
        }
        return result
    }
}
