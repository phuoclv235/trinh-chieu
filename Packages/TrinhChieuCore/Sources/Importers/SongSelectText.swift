import CoreModel
import Foundation
import VietText

/// Bộ nhập tệp lời tải từ CCLI SongSelect (`.txt`, TN.2): tên bài ở dòng đầu, các khối có nhãn "Verse 1", "Chorus",
/// chân trang có "CCLI Song # …". Không đăng nhập, không gọi API của CCLI.
///
/// Dòng "CCLI License # …" (số giấy phép của Hội Thánh) bị bỏ, không lưu ở đâu.
public struct SongSelectTextImporter: DocumentImporter {
    public static let displayName = "SongSelect (văn bản)"
    public static let fileExtensions = ["txt"]

    public var now: @Sendable () -> Date

    public init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    /// Văn bản không quá 1 MB, có dòng "CCLI Song #" kèm chữ số.
    public static func canImport(_ data: Data, filename: String) -> Bool {
        guard !data.isEmpty, data.count <= PlainLyricsImporter.maxBytes, !TextDecoding.looksBinary(data),
            !TextDecoding.looksLikeXML(data)
        else { return false }
        let text = TextDecoding.decode(data).text
        return text.split(separator: "\n").contains { SongSelectParser.songNumber(String($0)) != nil }
    }

    public func importDocuments(from data: Data, filename: String) throws -> ImportOutcome {
        guard !data.isEmpty else { throw ImportError.empty(filename: filename) }
        guard !TextDecoding.looksBinary(data) else { throw ImportError.unsupportedFormat(filename: filename) }
        guard data.count <= PlainLyricsImporter.maxBytes else {
            throw ImportError.invalidContent(
                filename: filename, reason: UIText.t("Tệp quá lớn để là lời bài hát (trên 1 MB)."))
        }
        let (text, encoding) = TextDecoding.decode(data)
        let (lyrics, info) = SongSelectParser.parse(text)
        guard !lyrics.sections.isEmpty else {
            // Có dòng "CCLI Song #" nhưng không theo bố cục SongSelect: đọc như tệp lời thường thay vì báo rỗng
            // (dò lỗi 25/12, T18).
            return try PlainLyricsImporter(now: now).importDocuments(from: data, filename: filename)
        }
        var warnings: [ImportWarning] = []
        if encoding == .windows1258 {
            let message = UIText.t("Tệp không phải UTF-8 hay UTF-16; Hệ thống đọc theo bảng mã Windows-1258.")
            warnings.append(ImportWarning(filename: filename, message: message))
        }
        for issue in lyrics.issues {
            warnings.append(
                ImportWarning(
                    filename: filename, location: issue.line.map { UIText.s("dòng %@", "\($0)") },
                    message: issue.message))
        }
        let presentation = ChordProParser.presentation(
            lyrics, info: info, fallbackTitle: filename.deletingFileExtension, now: now())
        return ImportOutcome(presentations: [presentation], warnings: warnings)
    }
}

/// Phân tích tệp lời SongSelect thuần.
public enum SongSelectParser {
    /// Số bài trong dòng "CCLI Song # 1234567" (không phân biệt hoa thường, cho phép thiếu dấu cách).
    public static func songNumber(_ line: String) -> String? {
        let folded = line.lowercased().replacingOccurrences(of: " ", with: "")
        guard let range = folded.range(of: "cclisong#") else { return nil }
        let digits = folded[range.upperBound...].prefix { $0.isASCII && $0.isNumber }
        return digits.isEmpty ? nil : String(digits)
    }

    public static func parse(_ text: String) -> (lyrics: ParsedLyrics, info: SongInfo) {
        let lines = VietText.normalize(text).splitLines().map { $0.trimmingSpaces() }
        var lyrics = ParsedLyrics()
        var info = SongInfo()
        guard let titleIndex = lines.firstIndex(where: { !$0.isEmpty }) else { return (lyrics, info) }
        lyrics.title = lines[titleIndex]
        let footer = lines.firstIndex { songNumber($0) != nil } ?? lines.count
        if footer < lines.count { info.ccli = songNumber(lines[footer]) }
        // Dòng tác giả: ngay trên dòng CCLI, hoặc dòng có "|".
        var bodyEnd = footer
        if footer < lines.count, footer - 1 > titleIndex, !lines[footer - 1].isEmpty {
            lyrics.authors = lines[footer - 1].split(separator: "|")
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            bodyEnd = footer - 1
        }
        for line in lines[min(footer + 1, lines.count)...] {
            let lower = line.lowercased()
            if lower.hasPrefix("ccli license") || lower.hasPrefix("for use solely") || line.isEmpty { continue }
            if line.hasPrefix("©") || lower.hasPrefix("copyright") || lower.hasPrefix("(c)") {
                lyrics.copyright = line
            }
        }
        // Khối lời cách nhau bằng dòng trống; dòng đầu khối là nhãn nếu nhận được.
        var blocks: [(label: GroupLabel?, lines: [String], line: Int)] = []
        var current: [String] = []
        var start = titleIndex + 2
        func flush() {
            guard !current.isEmpty else { return }
            var label: GroupLabel?
            var body = current
            if let first = body.first, let known = LyricsText.knownLabel(Self.withoutRepeat(first)) {
                label = known
                body.removeFirst()
            }
            blocks.append((label, body, start))
            current = []
        }
        if titleIndex + 1 < bodyEnd {
            for index in (titleIndex + 1)..<bodyEnd {
                if lines[index].isEmpty {
                    flush()
                    start = index + 2
                } else {
                    current.append(lines[index])
                }
            }
        }
        flush()
        var verse = 0
        var byKey: [String: Int] = [:]
        for block in blocks {
            let text = block.lines.joined(separator: "\n")
            if block.lines.isEmpty {
                // Nhãn đứng một mình (lặp lại đoạn đã có): đưa vào thứ tự hát.
                if let label = block.label, let index = lyrics.sections.firstIndex(where: { $0.label == label }) {
                    lyrics.order.append(index)
                }
                continue
            }
            let label: GroupLabel
            if let explicit = block.label {
                label = explicit
            } else {
                verse += 1
                label = GroupLabel(kind: .verse, number: verse)
            }
            let key = "\(label.kind.rawValue)|\(label.number ?? 0)|\(text)"
            if let index = byKey[key] {
                lyrics.order.append(index)
                continue
            }
            lyrics.sections.append(ParsedLyrics.Section(label: label, slides: [text], line: block.line))
            byKey[key] = lyrics.sections.count - 1
            lyrics.order.append(lyrics.sections.count - 1)
        }
        return (lyrics, info)
    }

    /// Bỏ "(Repeat)" ở cuối nhãn.
    static func withoutRepeat(_ line: String) -> String {
        var text = line
        for suffix in ["(repeat)", "(lặp lại)"] where text.lowercased().hasSuffix(suffix) {
            text = String(text.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
        }
        return text
    }
}
