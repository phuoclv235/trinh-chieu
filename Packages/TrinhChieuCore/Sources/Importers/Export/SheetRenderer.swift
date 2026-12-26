import CoreModel
import Foundation

/// Kết xuất tờ lời và tờ chương trình ra văn bản, Markdown, HTML in được (TN.4). Tất định, không ném.
public enum SheetRenderer {
    static let emptyMessage = UIText.t("Không có lời để xuất")

    // MARK: - Tờ lời

    public static func text(_ sheet: LyricsSheet) -> String {
        var blocks: [String] = []
        if let title = sheet.title, !title.isEmpty { blocks.append(title.uppercased()) }
        if sheet.songs.allSatisfy({ $0.sections.isEmpty }) { blocks.append(emptyMessage) }
        for song in sheet.songs {
            var lines = [song.title]
            lines.append(contentsOf: song.info)
            for section in song.sections {
                lines.append("")
                if section.isRepeatMarker {
                    lines.append("(\(section.label))")
                    continue
                }
                lines.append("[\(section.label)]")
                lines.append(contentsOf: section.lines)
                for translation in section.secondary {
                    lines.append(contentsOf: translation.map { "  \($0)" })
                }
            }
            blocks.append(lines.joined(separator: "\n"))
        }
        blocks.append(contentsOf: sheet.notes)
        return blocks.joined(separator: "\n\n") + "\n"
    }

    public static func markdown(_ sheet: LyricsSheet) -> String {
        var blocks: [String] = []
        if let title = sheet.title, !title.isEmpty { blocks.append("# " + escapeMarkdown(title)) }
        if sheet.songs.allSatisfy({ $0.sections.isEmpty }) { blocks.append("_\(emptyMessage)_") }
        for song in sheet.songs {
            var lines = ["## " + escapeMarkdown(song.title)]
            if !song.info.isEmpty {
                lines.append("")
                lines.append(song.info.map(escapeMarkdown).joined(separator: " · "))
            }
            for section in song.sections {
                lines.append("")
                if section.isRepeatMarker {
                    lines.append("_(\(escapeMarkdown(section.label)))_")
                    continue
                }
                lines.append("**\(escapeMarkdown(section.label))**")
                lines.append("")
                // Hai dấu cách cuối dòng để Markdown xuống dòng trong cùng đoạn.
                lines.append(contentsOf: section.lines.map { $0.isEmpty ? "" : escapeMarkdown($0) + "  " })
                for translation in section.secondary {
                    lines.append("")
                    lines.append(contentsOf: translation.map { "_" + escapeMarkdown($0) + "_  " })
                }
            }
            blocks.append(lines.joined(separator: "\n"))
        }
        blocks.append(contentsOf: sheet.notes.map { "> " + escapeMarkdown($0) })
        return blocks.joined(separator: "\n\n") + "\n"
    }

    /// Một tệp HTML tự đủ: CSS nhúng, không tải gì từ mạng, không có mã lệnh.
    public static func html(_ sheet: LyricsSheet, options: SheetOptions) -> String {
        let options = options.normalized
        var body: [String] = []
        if let title = sheet.title, !title.isEmpty {
            body.append("<h1>\(escapeHTML(title))</h1>")
        }
        if sheet.songs.allSatisfy({ $0.sections.isEmpty }) {
            body.append("<p class=\"empty\">\(emptyMessage)</p>")
        }
        for (index, song) in sheet.songs.enumerated() {
            let pageBreak = options.onePerPage && index > 0 ? " page" : ""
            var parts = ["<article class=\"song\(pageBreak)\">", "<h2>\(escapeHTML(song.title))</h2>"]
            if !song.info.isEmpty {
                parts.append("<p class=\"info\">\(song.info.map(escapeHTML).joined(separator: " · "))</p>")
            }
            parts.append("<div class=\"sections\">")
            for section in song.sections {
                if section.isRepeatMarker {
                    parts.append("<p class=\"repeat\">(\(escapeHTML(section.label)))</p>")
                    continue
                }
                parts.append("<section>")
                parts.append("<h3>\(escapeHTML(section.label))</h3>")
                for page in section.pages {
                    parts.append("<p>\(page.map(escapeHTML).joined(separator: "<br>"))</p>")
                }
                for translation in section.secondary {
                    parts.append("<p class=\"secondary\">\(translation.map(escapeHTML).joined(separator: "<br>"))</p>")
                }
                parts.append("</section>")
            }
            parts.append("</div>")
            parts.append("</article>")
            body.append(parts.joined(separator: "\n"))
        }
        for note in sheet.notes {
            body.append("<p class=\"note\">\(escapeHTML(note))</p>")
        }
        return document(
            title: sheet.title ?? sheet.songs.first?.title ?? UIText.t("Tờ lời"), options: options, body: body)
    }

    // MARK: - Tờ chương trình

    public static func text(_ sheet: PlanSheet) -> String {
        var lines = [sheet.title, sheet.dateText, ""]
        for row in sheet.rows {
            let time = row.time.map { $0 + "  " } ?? "       "
            let detail = row.detail.map { " · " + $0 } ?? ""
            lines.append(row.isHeader ? "\n" + row.title.uppercased() : time + row.title + detail)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func html(_ sheet: PlanSheet, options: SheetOptions) -> String {
        let options = options.normalized
        var rows: [String] = []
        for row in sheet.rows {
            if row.isHeader {
                rows.append("<tr class=\"header\"><td colspan=\"2\">\(escapeHTML(row.title))</td></tr>")
                continue
            }
            let detail = row.detail.map { " <span class=\"detail\">\(escapeHTML($0))</span>" } ?? ""
            rows.append(
                "<tr><td class=\"time\">\(escapeHTML(row.time ?? ""))</td><td>\(escapeHTML(row.title))\(detail)</td></tr>"
            )
        }
        let body = [
            "<h1>\(escapeHTML(sheet.title))</h1>", "<p class=\"info\">\(escapeHTML(sheet.dateText))</p>",
            "<table class=\"plan\">\n" + rows.joined(separator: "\n") + "\n</table>",
        ]
        return document(title: sheet.title, options: options, body: body)
    }

    // MARK: - Khung HTML và thoát ký tự

    private static func document(title: String, options: SheetOptions, body: [String]) -> String {
        let size: String
        switch options.paper {
        case .a4: size = "A4"
        case .a5: size = "A5"
        case .letter: size = "letter"
        }
        let font = formatNumber(options.fontSize)
        let css = """
            @page { size: \(size); margin: 15mm; }
            html { color: #000; background: #fff; }
            body { font-family: -apple-system, "Helvetica Neue", Arial, sans-serif; font-size: \(font)pt; line-height: 1.35; margin: 0; }
            h1 { font-size: 1.6em; margin: 0 0 0.6em; }
            h2 { font-size: 1.3em; margin: 1.2em 0 0.2em; }
            h3 { font-size: 0.85em; text-transform: uppercase; letter-spacing: 0.04em; margin: 0.8em 0 0.2em; color: #444; }
            p { margin: 0 0 0.35em; }
            .info { color: #444; font-size: 0.9em; }
            .secondary { font-style: italic; color: #333; }
            .repeat { font-style: italic; margin: 0.6em 0; }
            .note, .empty { color: #444; font-style: italic; }
            .sections { column-count: \(options.columns); column-gap: 10mm; }
            section, .repeat { break-inside: avoid; }
            .song.page { break-before: page; }
            table.plan { border-collapse: collapse; width: 100%; }
            table.plan td { padding: 0.25em 0.5em 0.25em 0; vertical-align: top; }
            td.time { width: 4em; font-variant-numeric: tabular-nums; }
            tr.header td { font-weight: 600; padding-top: 0.9em; }
            .detail { color: #444; }
            """
        return """
            <!DOCTYPE html>
            <html lang="vi">
            <head>
            <meta charset="utf-8">
            <title>\(escapeHTML(title))</title>
            <style>
            \(css)
            </style>
            </head>
            <body>
            \(body.joined(separator: "\n"))
            </body>
            </html>

            """
    }

    /// Số pt gọn: 12 thay vì 12.0.
    private static func formatNumber(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }

    /// Thoát `& < > " '` cho mọi chữ từ thư viện.
    public static func escapeHTML(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&#39;"
            default: result.append(character)
            }
        }
        return result
    }

    /// Thoát `\ * _ # | [ ]` và dấu `>` đầu dòng cho Markdown.
    public static func escapeMarkdown(_ text: String) -> String {
        var result = ""
        // Đầu mỗi dòng (sau vài dấu cách), không chỉ đầu chuỗi (dò lỗi 25/12, T43).
        var atLineStart = true
        for character in text {
            switch character {
            case "\\", "*", "_", "#", "|", "[", "]", "`":
                result.append("\\")
            case ">" where atLineStart:
                result.append("\\")
            default:
                break
            }
            result.append(character)
            if character == "\n" {
                atLineStart = true
            } else if character != " " {
                atLineStart = false
            }
        }
        return result
    }
}
