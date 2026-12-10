import Foundation
import VietText

/// Một dòng chữ kèm bản viết thường và bản gộp dấu cùng độ dài (mỗi ký tự ứng một ký tự), để tìm từ khoá không dấu
/// mà vẫn cắt được đúng chữ gốc.
struct FoldedLine {
    let chars: [Character]
    let lower: [Character]
    let folded: [Character]

    init(_ text: String) {
        chars = Array(text)
        lower = chars.map(Self.lowercase)
        folded = chars.map(Self.fold)
    }

    var count: Int { chars.count }
    var text: String { String(chars) }
    var isEmpty: Bool { chars.isEmpty }

    func text(_ range: Range<Int>) -> String {
        let lower = max(0, min(range.lowerBound, count))
        let upper = max(lower, min(range.upperBound, count))
        return String(chars[lower..<upper])
    }

    /// Chữ hoặc số (theo bản gộp dấu).
    func isWord(_ index: Int) -> Bool {
        guard index >= 0, index < count else { return false }
        return folded[index].isLetter || folded[index].isNumber
    }

    func isDigit(_ index: Int) -> Bool {
        guard index >= 0, index < count else { return false }
        return folded[index].isASCII && folded[index].isNumber
    }

    func character(_ index: Int) -> Character? {
        index >= 0 && index < count ? chars[index] : nil
    }

    func foldedCharacter(_ index: Int) -> Character? {
        index >= 0 && index < count ? folded[index] : nil
    }

    /// Từ khoá (đã gộp dấu, viết thường) bắt đầu ở `index`, đứng trọn từ.
    func matches(_ keyword: [Character], at index: Int) -> Bool {
        matches(keyword, at: index, in: folded)
    }

    /// Từ khoá (viết thường, giữ dấu) bắt đầu ở `index`, đứng trọn từ.
    func matchesExact(_ keyword: [Character], at index: Int) -> Bool {
        matches(keyword, at: index, in: lower)
    }

    /// Như `matches(_:at:)` nhưng được dính liền chữ đứng trước ("5phút", "8giờ").
    func matchesTail(_ keyword: [Character], at index: Int) -> Bool {
        matches(keyword, at: index, in: folded, leadingBoundary: false)
    }

    private func matches(
        _ keyword: [Character], at index: Int, in source: [Character], leadingBoundary: Bool = true
    ) -> Bool {
        guard !keyword.isEmpty, index >= 0, index + keyword.count <= count else { return false }
        if leadingBoundary, isWord(index - 1) { return false }
        for offset in keyword.indices where source[index + offset] != keyword[offset] {
            return false
        }
        return !isWord(index + keyword.count)
    }

    /// Vị trí đầu tiên từ `start` của từ khoá đã gộp dấu, đứng trọn từ.
    func find(_ keyword: [Character], from start: Int = 0) -> Int? {
        guard start < count else { return nil }
        return (max(0, start)..<count).first { matches(keyword, at: $0) }
    }

    func contains(_ keyword: [Character]) -> Bool {
        find(keyword) != nil
    }

    /// Bỏ qua dấu cách từ `index`.
    func skipSpaces(_ index: Int) -> Int {
        var index = index
        while index < count, chars[index] == " " { index += 1 }
        return index
    }

    /// Bỏ các đoạn, gộp dấu cách, bỏ khoảng trắng hai đầu.
    func removing(_ ranges: [Range<Int>]) -> FoldedLine {
        guard !ranges.isEmpty else { return self }
        var keep = [Bool](repeating: true, count: count)
        for range in ranges {
            for index in range where index >= 0 && index < count {
                keep[index] = false
            }
        }
        let kept = String(chars.indices.filter { keep[$0] }.map { chars[$0] })
        return FoldedLine(kept.split(separator: " ").joined(separator: " "))
    }

    // MARK: - Gộp dấu từng ký tự

    /// Chữ Latin có dấu (U+00C0–U+024F, U+1E00–U+1EFF) mà `VietText.fold` biến thành đúng một ký tự.
    private static let foldTable: [UInt32: Character] = {
        var table: [UInt32: Character] = [:]
        for range in [UInt32(0x00C0)...0x024F, 0x1E00...0x1EFF] {
            for value in range {
                guard let scalar = Unicode.Scalar(value) else { continue }
                let folded = VietText.fold(String(Character(scalar)))
                if folded.count == 1, let first = folded.first { table[value] = first }
            }
        }
        return table
    }()

    static func fold(_ character: Character) -> Character {
        if let ascii = character.asciiValue {
            return (65...90).contains(ascii) ? Character(Unicode.Scalar(ascii + 32)) : character
        }
        let scalars = character.unicodeScalars
        if scalars.count == 1, let first = scalars.first, let mapped = foldTable[first.value] {
            return mapped
        }
        return lowercase(character)
    }

    static func lowercase(_ character: Character) -> Character {
        if let ascii = character.asciiValue {
            return (65...90).contains(ascii) ? Character(Unicode.Scalar(ascii + 32)) : character
        }
        let lowered = String(character).lowercased()
        return lowered.count == 1 ? lowered.first ?? character : character
    }

    static func keyword(_ text: String) -> [Character] {
        Array(text)
    }
}
