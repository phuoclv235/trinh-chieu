import CoreModel
import Foundation
import VietText

/// Bộ nhập tệp ChordPro (`.cho`, `.crd`, `.chopro`, `.chordpro`, `.pro`, TN.2): lời có hợp âm trong ngoặc vuông và
/// chỉ thị `{title: …}`. Hợp âm bị bỏ (mô hình trang chưa có hợp âm); khoá, tempo, CCLI, tác giả vào `SongInfo`.
///
/// Nhận theo nội dung, không theo đuôi: ProPresenter 7 cũng dùng `.pro` cho tệp nhị phân.
public struct ChordProImporter: DocumentImporter {
    public static let displayName = "ChordPro"
    public static let fileExtensions = ["cho", "crd", "chopro", "chordpro", "pro"]

    public var now: @Sendable () -> Date

    public init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    /// Văn bản không quá 1 MB, trong 200 dòng đầu có ít nhất một chỉ thị đã biết đứng trọn một dòng.
    public static func canImport(_ data: Data, filename: String) -> Bool {
        guard !data.isEmpty, data.count <= PlainLyricsImporter.maxBytes, !TextDecoding.looksBinary(data),
            !TextDecoding.looksLikeXML(data)
        else { return false }
        let text = TextDecoding.decode(data.prefix(64 * 1024)).text
        var count = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            count += 1
            if count > 200 { break }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("{"), trimmed.hasSuffix("}"),
                let directive = ChordProParser.directive(String(trimmed))
            else { continue }
            if ChordProParser.knownDirectives.contains(directive.name) { return true }
        }
        return false
    }

    public func importDocuments(from data: Data, filename: String) throws -> ImportOutcome {
        guard !data.isEmpty else { throw ImportError.empty(filename: filename) }
        guard !TextDecoding.looksBinary(data) else { throw ImportError.unsupportedFormat(filename: filename) }
        guard data.count <= PlainLyricsImporter.maxBytes else {
            throw ImportError.invalidContent(filename: filename, reason: "Tệp quá lớn để là lời bài hát (trên 1 MB).")
        }
        let (text, encoding) = TextDecoding.decode(data)
        var warnings: [ImportWarning] = []
        if encoding == .windows1258 {
            let message = "Tệp không phải UTF-8 hay UTF-16; Hệ thống đọc theo bảng mã Windows-1258."
            warnings.append(ImportWarning(filename: filename, message: message))
        }
        let result = ChordProParser.parseSongs(text)
        for issue in result.issues {
            warnings.append(
                ImportWarning(filename: filename, location: issue.line.map { "dòng \($0)" }, message: issue.message))
        }
        var presentations: [Presentation] = []
        let fallback = filename.deletingFileExtension
        for (index, song) in result.songs.enumerated() {
            guard !song.lyrics.sections.isEmpty else {
                if result.songs.count > 1 {
                    let message = "Bài thứ \(index + 1) trong tệp không có lời; Hệ thống bỏ qua."
                    warnings.append(ImportWarning(filename: filename, message: message))
                }
                continue
            }
            let name = result.songs.count > 1 && song.lyrics.title == nil ? "\(fallback) \(index + 1)" : fallback
            presentations.append(
                ChordProParser.presentation(song.lyrics, info: song.info, fallbackTitle: name, now: now()))
            for issue in song.lyrics.issues {
                warnings.append(
                    ImportWarning(filename: filename, location: issue.line.map { "dòng \($0)" }, message: issue.message)
                )
            }
        }
        guard !presentations.isEmpty else {
            if result.hadChords {
                throw ImportError.invalidContent(
                    filename: filename, reason: UIText.t("Tệp chỉ có hợp âm, không có lời."))
            }
            throw ImportError.empty(filename: filename)
        }
        if result.hadChords {
            warnings.append(ImportWarning(filename: filename, message: UIText.t("Hệ thống đã bỏ hợp âm, chỉ giữ lời.")))
        }
        return ImportOutcome(presentations: presentations, warnings: warnings)
    }
}

/// Phân tích ChordPro thuần, để test không qua tệp.
public enum ChordProParser {
    /// Một bài trong tệp (`{new_song}` tách bài).
    struct Song {
        var lyrics: ParsedLyrics
        var info: SongInfo
    }

    struct Result {
        var songs: [Song]
        var issues: [ParsedLyrics.Issue]
        var hadChords: Bool
    }

    /// Dòng dài hơn mức này bị cắt.
    static let maxLineLength = 2_000
    /// Đọc tối đa số dòng này.
    static let maxLines = 5_000

    static let knownDirectives: Set<String> = [
        "title", "t", "subtitle", "st", "artist", "composer", "lyricist", "key", "tempo", "copyright", "ccli",
        "start_of_verse", "sov", "end_of_verse", "eov", "start_of_chorus", "soc", "end_of_chorus", "eoc",
        "start_of_bridge", "sob", "end_of_bridge", "eob", "comment", "c", "ci", "cb", "comment_italic",
        "comment_box", "chorus", "start_of_tab", "sot", "end_of_tab", "eot", "start_of_grid", "sog",
        "end_of_grid", "eog", "new_song", "ns", "define", "chord", "capo", "meta", "album", "year",
    ]

    /// Phân tích bài đầu tiên của văn bản.
    public static func parse(_ text: String) -> (lyrics: ParsedLyrics, info: SongInfo, warnings: [ParsedLyrics.Issue]) {
        let result = parseSongs(text)
        let first = result.songs.first(where: { !$0.lyrics.sections.isEmpty }) ?? result.songs.first
        return (
            first?.lyrics ?? ParsedLyrics(), first?.info ?? SongInfo(),
            result.issues + (first?.lyrics.issues ?? [])
        )
    }

    /// Bỏ hợp âm: "A[D]mazing [G]grace" thành "Amazing grace". `[…]` không giống hợp âm (như "[x2]") giữ chữ bên
    /// trong; ngoặc không đóng giữ nguyên. Gộp khoảng trắng thừa.
    public static func stripChords(_ line: String) -> String {
        stripChordsDetailed(line).text
    }

    static func stripChordsDetailed(_ line: String) -> (text: String, hadChord: Bool, keptBracket: Bool) {
        var output = ""
        var hadChord = false
        var kept = false
        var index = line.startIndex
        while index < line.endIndex {
            let char = line[index]
            if char == "[", let close = line[index...].firstIndex(of: "]") {
                let inner = String(line[line.index(after: index)..<close])
                if isChord(inner) {
                    hadChord = true
                } else {
                    output += inner
                    kept = true
                }
                index = line.index(after: close)
                continue
            }
            output.append(char)
            index = line.index(after: index)
        }
        let collapsed = output.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        let meaningful = collapsed.contains { !($0 == "-" || $0 == "–" || $0.isWhitespace) }
        return (meaningful ? collapsed : "", hadChord, kept)
    }

    /// `[…]` trông như hợp âm: rỗng, `N.C.`, hoặc bắt đầu bằng A đến G và chỉ gồm ký hiệu hợp âm.
    static func isChord(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return true }
        let upper = text.uppercased()
        if upper == "N.C." || upper == "NC" || upper == "N.C" { return true }
        guard text.count <= 14, let first = text.first, "ABCDEFG".contains(first) else { return false }
        let allowed = Set("ABCDEFG#b♯♭mMajindusg0123456789+-°ø()/,.")
        return text.allSatisfy { allowed.contains($0) }
    }

    /// Tên (chữ thường) và giá trị của một chỉ thị `{tên: giá trị}`, `{tên giá trị}`, `{tên}`; `nil` khi không phải.
    static func directive(_ line: String) -> (name: String, value: String)? {
        guard line.hasPrefix("{"), line.hasSuffix("}"), line.count >= 3 else { return nil }
        let body = line.dropFirst().dropLast()
        let separator = body.firstIndex(where: { $0 == ":" || $0 == " " })
        let name = String(separator.map { body[..<$0] } ?? body).lowercased().trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0 == "_" || $0.isNumber || $0 == "-" }) else {
            return nil
        }
        var value = separator.map { String(body[body.index(after: $0)...]) } ?? ""
        value = value.trimmingCharacters(in: .whitespaces)
        // `label="Câu 1"` của ChordPro 6.
        if value.hasPrefix("label=") {
            value = String(value.dropFirst(6)).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        }
        return (name, value)
    }

    static func parseSongs(_ text: String) -> Result {
        var parser = Parser()
        let lines = VietText.normalize(text).splitLines()
        for (offset, raw) in lines.enumerated() {
            if offset >= maxLines {
                parser.issues.append(
                    .init(line: offset + 1, message: "Tệp dài hơn \(maxLines) dòng; Hệ thống chỉ đọc phần đầu."))
                break
            }
            var line = raw
            if line.count > maxLineLength {
                line = String(line.prefix(maxLineLength))
                parser.issues.append(
                    .init(line: offset + 1, message: "Dòng dài hơn \(maxLineLength) ký tự bị cắt bớt."))
            }
            parser.feed(line, number: offset + 1)
        }
        parser.finishSong()
        return Result(songs: parser.songs, issues: parser.issues, hadChords: parser.hadChords)
    }

    /// Bộ trình chiếu từ lời đã phân tích: thêm tempo, CCLI vào `SongInfo`, chia trang dài theo mẫu mặc định.
    static func presentation(_ lyrics: ParsedLyrics, info: SongInfo, fallbackTitle: String, now: Date) -> Presentation {
        var presentation = lyrics.makePresentation(fallbackTitle: fallbackTitle, now: now)
        var song = presentation.song ?? SongInfo()
        song.ccli = info.ccli ?? song.ccli
        song.tempo = info.tempo ?? song.tempo
        song.hymnal = info.hymnal ?? song.hymnal
        presentation.song = song
        return LyricsSplit.splitLongSlides(presentation, maxLinesPerSlide: LyricsText.defaultMaxLinesPerSlide)
    }

    // MARK: - Trạng thái

    private struct OpenSection {
        var label: GroupLabel?
        var kind: GroupLabelKind
        var slides: [[String]] = [[]]
        var line: Int
        /// Mở bằng `start_of_*` (dòng trống chỉ ngắt trang, không đóng đoạn).
        var block: Bool
    }

    private struct Parser {
        var songs: [Song] = []
        var issues: [ParsedLyrics.Issue] = []
        var hadChords = false
        var warnedBracket = false

        var lyrics = ParsedLyrics()
        var info = SongInfo()
        var open: OpenSection?
        var skipping: String?
        var counts: [GroupLabelKind: Int] = [:]
        var lastChorus: Int?

        mutating func feed(_ line: String, number: Int) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let ending = skipping {
                if let directive = ChordProParser.directive(trimmed),
                    [ending, Self.shortEnd(ending)].contains(directive.name)
                {
                    skipping = nil
                }
                return
            }
            if trimmed.hasPrefix("#") { return }
            if trimmed.hasPrefix("{") {
                if let directive = ChordProParser.directive(trimmed) {
                    handle(directive, number: number)
                    return
                }
                if !trimmed.hasSuffix("}") {
                    issues.append(
                        .init(line: number, message: UIText.t("Chỉ thị thiếu dấu “}”; Hệ thống coi cả dòng là lời.")))
                }
            }
            if trimmed.isEmpty {
                guard var section = open else { return }
                if section.block {
                    if !(section.slides.last?.isEmpty ?? true) { section.slides.append([]) }
                    open = section
                } else {
                    close()
                }
                return
            }
            let stripped = ChordProParser.stripChordsDetailed(trimmed)
            if stripped.hadChord { hadChords = true }
            if stripped.keptBracket, !warnedBracket {
                warnedBracket = true
                issues.append(.init(line: number, message: UIText.t("Ngoặc vuông không phải hợp âm được giữ làm chữ.")))
            }
            guard !stripped.text.isEmpty else { return }
            var section = open ?? OpenSection(kind: .verse, line: number, block: false)
            if section.slides.isEmpty { section.slides.append([]) }
            section.slides[section.slides.count - 1].append(stripped.text)
            open = section
        }

        static func shortEnd(_ name: String) -> String {
            switch name {
            case "end_of_tab": return "eot"
            case "end_of_grid": return "eog"
            default: return name
            }
        }

        mutating func handle(_ directive: (name: String, value: String), number: Int) {
            let value = directive.value
            switch directive.name {
            case "title", "t":
                if !value.isEmpty { lyrics.title = value }
            case "subtitle", "st":
                if lyrics.authors.isEmpty, !value.isEmpty { lyrics.authors = [value] }
            case "artist", "composer", "lyricist":
                for name in value.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) })
                where !name.isEmpty && !lyrics.authors.contains(name) {
                    lyrics.authors.append(name)
                }
            case "key":
                if !value.isEmpty { lyrics.key = value }
            case "tempo":
                if let tempo = Int(value), tempo > 0 { info.tempo = tempo }
            case "copyright":
                if !value.isEmpty { lyrics.copyright = value }
            case "ccli":
                if !value.isEmpty { info.ccli = value }
            case "start_of_verse", "sov":
                start(.verse, value: value, number: number)
            case "start_of_chorus", "soc":
                start(.chorus, value: value, number: number)
            case "start_of_bridge", "sob":
                start(.bridge, value: value, number: number)
            case "end_of_verse", "eov", "end_of_chorus", "eoc", "end_of_bridge", "eob":
                close()
            case "comment", "c", "ci", "cb", "comment_italic", "comment_box":
                if let label = LyricsText.knownLabel(value) {
                    close()
                    open = OpenSection(label: label, kind: label.kind, line: number, block: false)
                }
            case "chorus":
                close()
                if let chorus = lastChorus { lyrics.order.append(chorus) }
            case "start_of_tab", "sot":
                close()
                skipping = "end_of_tab"
                issues.append(.init(line: number, message: UIText.t("Hệ thống bỏ khối tab (hợp âm cho nhạc công).")))
            case "start_of_grid", "sog":
                close()
                skipping = "end_of_grid"
                issues.append(.init(line: number, message: UIText.t("Hệ thống bỏ khối lưới hợp âm.")))
            case "new_song", "ns":
                finishSong()
            default:
                break
            }
        }

        mutating func start(_ kind: GroupLabelKind, value: String, number: Int) {
            if let current = open, current.block {
                issues.append(
                    .init(
                        line: current.line,
                        message: UIText.s("Đoạn chưa được đóng; Hệ thống tự đóng ở dòng %@.", "\(number)")))
            }
            close()
            let label = value.isEmpty ? nil : (LyricsText.knownLabel(value) ?? GroupLabel(kind: .custom, custom: value))
            open = OpenSection(label: label, kind: kind, line: number, block: true)
        }

        mutating func close() {
            guard var section = open else { return }
            open = nil
            section.slides.removeAll { $0.isEmpty }
            guard !section.slides.isEmpty else { return }
            let label: GroupLabel
            if let explicit = section.label {
                label = explicit
            } else {
                let next = (counts[section.kind] ?? 0) + 1
                label = GroupLabel(kind: section.kind, number: section.kind == .verse || next > 1 ? next : nil)
            }
            counts[section.kind, default: 0] += 1
            lyrics.sections.append(
                ParsedLyrics.Section(
                    label: label, slides: section.slides.map { $0.joined(separator: "\n") }, line: section.line))
            let index = lyrics.sections.count - 1
            lyrics.order.append(index)
            if label.kind == .chorus { lastChorus = index }
        }

        mutating func finishSong() {
            if let current = open, current.block {
                issues.append(
                    .init(line: current.line, message: UIText.t("Đoạn chưa được đóng; Hệ thống tự đóng ở cuối bài.")))
            }
            close()
            skipping = nil
            if !lyrics.sections.isEmpty || lyrics.title != nil {
                lyrics.number = nil
                songs.append(Song(lyrics: lyrics, info: info))
            }
            lyrics = ParsedLyrics()
            info = SongInfo()
            counts = [:]
            lastChorus = nil
        }
    }
}
