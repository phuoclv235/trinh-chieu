import CoreModel
import Foundation

/// Một phụ đề đã định giờ (giây tính từ mốc gốc của bản ghi hình).
public struct SubtitleCue: Sendable, Hashable {
    public var index: Int
    public var start: Double
    public var end: Double
    public var text: String

    public init(index: Int, start: Double, end: Double, text: String) {
        self.index = index
        self.start = start
        self.end = end
        self.text = text
    }
}

/// Cách chia phụ đề.
public struct SubtitleOptions: Sendable, Hashable {
    public var maxCharactersPerLine = 42
    public var maxLines = 2
    public var minDuration = 1.2
    public var maxDuration = 7.0
    /// Khoảng hở tối thiểu giữa hai phụ đề.
    public var gap = 0.08
    /// Tốc độ đọc dùng khi phải tự tính lúc hết.
    public var charactersPerSecond = 17.0

    public init() {}
}

/// Xuất Bản chép buổi nhóm (TA.3): phụ đề `.srt`, `.vtt`; văn bản song ngữ `.txt`, `.md`.
public enum TranscriptExport {
    /// Phụ đề của một ngôn ngữ: lời gốc nói bằng ngôn ngữ đó và bản dịch sang ngôn ngữ đó. `origin` là lúc bản ghi
    /// hình bắt đầu; dòng hết trước `origin` bị bỏ, dòng vắt qua thì cắt về 0. Hai phụ đề không bao giờ chồng giờ;
    /// "Tạm dừng" chặn mọi phụ đề đang mở.
    public static func cues(
        _ document: TranscriptDocument, language: CaptionLanguage, origin: Date, options: SubtitleOptions = .init()
    ) -> [SubtitleCue] {
        let lines = mergedParts(
            document.entries.filter {
                ($0.kind == .source || $0.kind == .translation) && $0.language == language
                    && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })
        let pauses = document.entries.filter { $0.kind == .mark && TranscriptEntry.isPauseNote($0.note) }.map(\.time)
        let base = origin.timeIntervalSince1970
        var cues: [SubtitleCue] = []
        var lastEnd = -Double.infinity
        for (position, line) in lines.enumerated() {
            let start = max(line.time.timeIntervalSince1970 - base, lastEnd + options.gap)
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let chunks = chunk(text, options: options)
            let reading = max(options.minDuration, Double(text.count) / max(1, options.charactersPerSecond))
            var end =
                line.end.map { $0.timeIntervalSince1970 - base } ?? (line.time.timeIntervalSince1970 - base + reading)
            // Mỗi phần tách tối đa maxDuration.
            end = min(end, start + options.maxDuration * Double(chunks.count))
            if position + 1 < lines.count {
                end = min(end, lines[position + 1].time.timeIntervalSince1970 - base - options.gap)
            }
            let lineStart = line.time.timeIntervalSince1970 - base
            if let pause = pauses.first(where: {
                let offset = $0.timeIntervalSince1970 - base
                return offset >= lineStart && offset < end
            }) {
                end = pause.timeIntervalSince1970 - base
            }
            guard end > 0 else { continue }
            let clippedStart = max(0, start)
            guard end - clippedStart >= 0.05 else { continue }
            let total = Double(chunks.reduce(0) { $0 + $1.count })
            var cursor = clippedStart
            for (index, piece) in chunks.enumerated() {
                let share = (end - clippedStart) * Double(piece.count) / max(1, total)
                let pieceEnd = index == chunks.count - 1 ? end : cursor + share
                cues.append(SubtitleCue(index: 0, start: cursor, end: pieceEnd, text: wrap(piece, options: options)))
                cursor = pieceEnd
            }
            lastEnd = end
        }
        for index in cues.indices { cues[index].index = index + 1 }
        return cues
    }

    /// Gộp các phần liền nhau của cùng một câu dài (bộ chia dòng cho các phần chung một mốc giờ, `CaptionComposer`):
    /// không gộp thì phần sau cắt phần trước về độ dài 0 và chỉ còn phần cuối (K4, dò lỗi 25/12). Lời gộp được chia lại
    /// theo ``SubtitleOptions`` ở bước sau.
    static func mergedParts(_ lines: [TranscriptEntry]) -> [TranscriptEntry] {
        var result: [TranscriptEntry] = []
        for line in lines {
            if var last = result.last, last.kind == line.kind,
                abs(line.time.timeIntervalSince(last.time)) < 0.001
            {
                last.text =
                    last.text.trimmingCharacters(in: .whitespacesAndNewlines) + " "
                    + line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if let end = line.end { last.end = max(last.end ?? end, end) }
                result[result.count - 1] = last
            } else {
                result.append(line)
            }
        }
        return result
    }

    /// `.srt`: CRLF, mốc `00:01:02,345`.
    public static func srt(_ cues: [SubtitleCue]) -> String {
        cues.map { cue in
            let text = clean(cue.text).replacingOccurrences(of: "\n", with: "\r\n")
            return "\(cue.index)\r\n\(stamp(cue.start, separator: ","))"
                + " --> \(stamp(cue.end, separator: ","))\r\n\(text)\r\n\r\n"
        }.joined()
    }

    /// `.vtt`: `WEBVTT`, mốc `00:01:02.345`, thẻ `<…>` và `&` trong lời được thoát.
    public static func vtt(_ cues: [SubtitleCue]) -> String {
        "WEBVTT\n\n"
            + cues.map { cue in
                let text = clean(cue.text).replacingOccurrences(of: "&", with: "&amp;")
                    .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
                return
                    "\(cue.index)\n\(stamp(cue.start, separator: ".")) --> \(stamp(cue.end, separator: "."))\n\(text)\n\n"
            }.joined()
    }

    /// Văn bản song ngữ: mỗi câu gốc một đoạn có mốc `[09:12:05]`, bản dịch ngay dưới (`→`); dòng đánh dấu thành
    /// `--- … ---`.
    public static func text(_ document: TranscriptDocument, timeZone: TimeZone) -> String {
        var lines: [String] = []
        for block in blocks(document) {
            switch block {
            case .mark(let entry):
                lines.append("--- \(entry.note ?? entry.text) · \(clock(entry.time, timeZone)) ---")
            case .unit(let source, let translations):
                let speaker = source.speaker.map { "\($0): " } ?? ""
                lines.append("[\(clock(source.time, timeZone))] \(speaker)\(source.text)")
                for translation in translations { lines.append("    → \(translation.text)") }
                lines.append("")
            case .orphan(let entry):
                lines.append("[\(clock(entry.time, timeZone))] → \(entry.text)")
                lines.append("")
            }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n"
    }

    /// Markdown: bảng ba cột Giờ | Gốc | Dịch; mỗi người nói mới một tiêu đề khi có `speaker`.
    public static func markdown(_ document: TranscriptDocument, timeZone: TimeZone) -> String {
        var lines = [UIText.t("# Bản chép buổi nhóm"), ""]
        var speaker: String?
        var tableOpen = false
        func openTable() {
            guard !tableOpen else { return }
            lines.append(UIText.t("| Giờ | Gốc | Dịch |"))
            lines.append("| --- | --- | --- |")
            tableOpen = true
        }
        func closeTable() {
            guard tableOpen else { return }
            lines.append("")
            tableOpen = false
        }
        for block in blocks(document) {
            switch block {
            case .mark(let entry):
                closeTable()
                lines.append("*\(cell(entry.note ?? entry.text)) · \(clock(entry.time, timeZone))*")
                lines.append("")
            case .unit(let source, let translations):
                if let name = source.speaker, name != speaker {
                    closeTable()
                    lines.append("## \(cell(name))")
                    lines.append("")
                    speaker = name
                }
                openTable()
                let translated = translations.map { cell($0.text) }.joined(separator: "<br>")
                lines.append("| \(clock(source.time, timeZone)) | \(cell(source.text)) | \(translated) |")
            case .orphan(let entry):
                openTable()
                lines.append("| \(clock(entry.time, timeZone)) |  | \(cell(entry.text)) |")
            }
        }
        closeTable()
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n"
    }

    // MARK: - Ghép câu gốc với bản dịch

    enum Block {
        case mark(TranscriptEntry)
        case unit(TranscriptEntry, [TranscriptEntry])
        case orphan(TranscriptEntry)
    }

    /// Câu gốc kèm bản dịch: theo `unitID` khi có; thiếu thì dòng dịch thuộc câu gốc gần nhất bắt đầu trước nó, khác
    /// ngôn ngữ.
    static func blocks(_ document: TranscriptDocument) -> [Block] {
        let entries = document.entries
        var translations: [Int: [TranscriptEntry]] = [:]
        var orphans: Set<Int> = []
        var positionOfUnit: [UUID: Int] = [:]
        for (position, entry) in entries.enumerated() where entry.kind == .source {
            if let unit = entry.unitID, positionOfUnit[unit] == nil { positionOfUnit[unit] = position }
        }
        for (position, entry) in entries.enumerated() where entry.kind == .translation {
            if let unit = entry.unitID, let owner = positionOfUnit[unit] {
                translations[owner, default: []].append(entry)
                continue
            }
            var owner: Int?
            var search = position - 1
            while search >= 0 {
                let candidate = entries[search]
                if candidate.kind == .source, candidate.language != entry.language {
                    owner = search
                    break
                }
                search -= 1
            }
            if let owner {
                translations[owner, default: []].append(entry)
            } else {
                orphans.insert(position)
            }
        }
        var result: [Block] = []
        for (position, entry) in entries.enumerated() {
            switch entry.kind {
            case .mark: result.append(.mark(entry))
            case .source: result.append(.unit(entry, translations[position] ?? []))
            case .translation where orphans.contains(position): result.append(.orphan(entry))
            case .translation, .header, .partial: break
            }
        }
        return result
    }

    // MARK: - Chia chữ

    /// Chia một dòng dài thành các phần không quá `maxCharactersPerLine × maxLines` ký tự, ngắt ở dấu cách, ưu tiên
    /// sau dấu câu; không cắt giữa một chữ (chữ dài hơn trần đứng riêng một phần).
    static func chunk(_ text: String, options: SubtitleOptions) -> [String] {
        let limit = max(1, options.maxCharactersPerLine * max(1, options.maxLines))
        guard text.count > limit else { return [text] }
        let words = TextWords.split(text).map { String(text[$0.range]) }
        var chunks: [String] = []
        var current = ""
        for word in words {
            let candidate = current.isEmpty ? word : current + " " + word
            if candidate.count > limit, !current.isEmpty {
                chunks.append(current)
                current = word
            } else {
                current = candidate
                if let last = word.last, ".!?;:".contains(last), current.count >= limit * 2 / 3 {
                    chunks.append(current)
                    current = ""
                }
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    /// Xuống dòng trong một phụ đề, mỗi dòng không quá `maxCharactersPerLine` khi được.
    static func wrap(_ text: String, options: SubtitleOptions) -> String {
        guard text.count > options.maxCharactersPerLine else { return text }
        let words = TextWords.split(text).map { String(text[$0.range]) }
        // Chia đôi cân: dòng đầu dài nhất có thể mà dòng sau vẫn vừa.
        var lines: [String] = []
        var current = ""
        for word in words {
            let candidate = current.isEmpty ? word : current + " " + word
            if candidate.count > options.maxCharactersPerLine, !current.isEmpty,
                lines.count < max(1, options.maxLines) - 1
            {
                lines.append(current)
                current = word
            } else {
                current = candidate
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines.joined(separator: "\n")
    }

    static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "-->", with: "->")
    }

    static func cell(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
    }

    /// `HH:MM:SS,mmm` (hoặc dấu chấm). Ghép tay, không qua `String(format:)` (chậm trên Linux).
    static func stamp(_ seconds: Double, separator: String) -> String {
        let total = Int64((max(0, seconds.isFinite ? seconds : 0) * 1_000).rounded())
        let millis = total % 1_000
        let secs = total / 1_000
        return pad(secs / 3_600, 2) + ":" + pad(secs / 60 % 60, 2) + ":" + pad(secs % 60, 2) + separator
            + pad(millis, 3)
    }

    private static func pad(_ value: Int64, _ width: Int) -> String {
        let text = String(value)
        return text.count >= width ? text : String(repeating: "0", count: width - text.count) + text
    }

    static func clock(_ date: Date, _ timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d:%02d:%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }
}
