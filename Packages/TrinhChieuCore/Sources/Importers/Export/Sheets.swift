import CoreModel
import Foundation

/// Tuỳ chọn tờ lời và tờ chương trình (TN.4).
public struct SheetOptions: Sendable, Hashable, Codable {
    public enum Paper: String, Sendable, Codable, CaseIterable { case a4, a5, letter }
    /// Theo thứ tự hát (lặp điệp khúc) hay mỗi đoạn một lần như khi soạn.
    public enum Order: String, Sendable, Codable { case asSung, asWritten }

    public static let fontSizeRange: ClosedRange<Double> = 8...28

    public var paper = Paper.a4
    /// 1 hoặc 2.
    public var columns = 1
    /// Cỡ chữ (pt), kẹp ``fontSizeRange``.
    public var fontSize = 12.0
    public var order = Order.asWritten
    /// `asSung`: lần lặp sau của một đoạn ghi "(Điệp khúc)" thay vì chép lại lời.
    public var collapseRepeats = true
    /// Số, tác giả, khoá, bản quyền, CCLI.
    public var includeSongInfo = true
    /// Lời dịch của trang song ngữ (phần sau dòng `//`).
    public var includeSecondaryText = true
    /// Mỗi bài một trang giấy.
    public var onePerPage = false
    /// Tiêu đề chung của tờ.
    public var title: String?

    public init() {}

    /// Số cột và cỡ chữ đã kẹp vào dải dùng được.
    public var normalized: SheetOptions {
        var copy = self
        copy.columns = min(max(columns, 1), 2)
        copy.fontSize =
            fontSize.isFinite ? min(max(fontSize, Self.fontSizeRange.lowerBound), Self.fontSizeRange.upperBound) : 12
        return copy
    }
}

/// Tờ lời: lời một hay nhiều bài, để gửi ban hát hoặc in.
public struct LyricsSheet: Sendable, Hashable {
    public struct Song: Sendable, Hashable {
        public var title: String
        public var info: [String]
        public var sections: [Section]
    }

    public struct Section: Sendable, Hashable {
        public var label: String
        /// Các trang của đoạn, mỗi trang một mảng dòng.
        public var pages: [[String]]
        /// Lời dịch theo trang (rỗng khi không có hay đã tắt).
        public var secondary: [[String]]
        /// Lần lặp sau của một đoạn: chỉ ghi nhãn.
        public var isRepeatMarker: Bool

        /// Mọi dòng lời, các trang cách nhau một dòng trống.
        public var lines: [String] {
            pages.enumerated().flatMap { index, page in index == 0 ? page : [""] + page }
        }
    }

    /// Trần số bài mỗi tờ và số dòng mỗi bài.
    public static let maxSongs = 500
    public static let maxLinesPerSong = 2_000

    public var title: String?
    public var songs: [Song]
    /// Ghi chú cuối tờ khi đã cắt bớt.
    public var notes: [String]

    public static func build(_ presentations: [Presentation], options: SheetOptions) -> LyricsSheet {
        var notes: [String] = []
        if presentations.count > maxSongs {
            notes.append(
                UIText.s("Tờ chỉ gồm %@ bài đầu trong %@ bài đã chọn.", "\(maxSongs)", "\(presentations.count)"))
        }
        var songs: [Song] = []
        for presentation in presentations.prefix(maxSongs) {
            let (song, truncated) = buildSong(presentation, options: options)
            if truncated {
                notes.append(
                    UIText.s("Bài \"%@\" dài quá %@ dòng nên đã bị cắt bớt.", "\(song.title)", "\(maxLinesPerSong)"))
            }
            songs.append(song)
        }
        return LyricsSheet(title: options.title, songs: songs, notes: notes)
    }

    private static func buildSong(_ presentation: Presentation, options: SheetOptions) -> (Song, Bool) {
        let isGeneric = presentation.kind == .generic
        var sections: [Section] = []
        var lineCount = 0
        var truncated = false
        var seen: Set<UUID> = []
        var emitted: [UUID: String] = [:]
        let groups =
            options.order == .asSung ? presentation.orderedGroups() : presentation.groups
        for group in groups {
            if options.order == .asSung, options.collapseRepeats, seen.contains(group.id) {
                if let label = emitted[group.id] {
                    sections.append(Section(label: label, pages: [], secondary: [], isRepeatMarker: true))
                }
                continue
            }
            seen.insert(group.id)
            var pages: [[String]] = []
            var secondary: [[String]] = []
            var genericSections: [Section] = []
            for slide in group.slides where slide.enabled {
                let raw = slide.primaryText ?? ""
                var main = raw
                var translation: String?
                if let split = BilingualLyrics.split(raw) {
                    main = split.main
                    translation = split.translation
                }
                let lines = LyricsText.cleanLines(main)
                guard !lines.isEmpty else { continue }
                let other = options.includeSecondaryText ? LyricsText.cleanLines(translation ?? "") : []
                if isGeneric {
                    let label =
                        slide.label.map(LyricsText.cleanLines)?.first
                        ?? "Trang \(sections.count + genericSections.count + 1)"
                    genericSections.append(
                        Section(
                            label: label, pages: [lines], secondary: other.isEmpty ? [] : [other], isRepeatMarker: false
                        ))
                } else {
                    pages.append(lines)
                    if !other.isEmpty { secondary.append(other) }
                }
            }
            for section in genericSections
                + (pages.isEmpty
                    ? []
                    : [
                        Section(
                            label: LyricsText.labelName(group.label), pages: pages, secondary: secondary,
                            isRepeatMarker: false)
                    ])
            {
                let count = section.lines.count
                if lineCount + count > maxLinesPerSong {
                    truncated = true
                    break
                }
                lineCount += count
                sections.append(section)
                if !isGeneric { emitted[group.id] = section.label }
            }
            if truncated { break }
        }
        let info = options.includeSongInfo ? songInfo(presentation.song) : []
        return (
            Song(
                title: LyricsText.cleanLines(presentation.title).joined(separator: " "), info: info, sections: sections),
            truncated
        )
    }

    /// "Số 123 · Thánh ca", "Tác giả: …", "Khoá: G", "© …", "CCLI …"; trường trống thì bỏ.
    static func songInfo(_ song: SongInfo?) -> [String] {
        guard let song else { return [] }
        var info: [String] = []
        func clean(_ value: String?) -> String? {
            let text = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        let number = clean(song.number).map { UIText.s("Số %@", "\($0)") }
        let hymnal = clean(song.hymnal)
        let numberLine = [number, hymnal].compactMap { $0 }.joined(separator: " · ")
        if !numberLine.isEmpty { info.append(numberLine) }
        let authors = song.authors.compactMap(clean)
        if !authors.isEmpty { info.append(UIText.t("Tác giả: ") + authors.joined(separator: ", ")) }
        if let key = clean(song.key) { info.append(UIText.s("Khoá: %@", "\(key)")) }
        if let copyright = clean(song.copyright) {
            info.append(copyright.hasPrefix("©") ? copyright : "© \(copyright)")
        }
        if let ccli = clean(song.ccli) { info.append("CCLI \(ccli)") }
        return info
    }
}

/// Tờ chương trình: thứ tự buổi nhóm để in hoặc gửi.
public struct PlanSheet: Sendable, Hashable {
    public struct Row: Sendable, Hashable {
        public var time: String?
        public var title: String
        public var detail: String?
        public var isHeader: Bool
    }

    public var title: String
    public var dateText: String
    public var rows: [Row]

    /// `titles` tra tên bộ trình chiếu; mục Kinh Thánh hiện địa chỉ; giờ từng mục = `plannedStart` + cộng dồn
    /// `plannedDuration` của các mục trước (một mục thiếu thời lượng thì các mục sau để trống giờ).
    public static func build(
        _ plan: ServicePlan, titles: (UUID) -> String?, mediaNames: (MediaID) -> String?
    ) -> PlanSheet {
        var minutes: Double? = plan.plannedStart.flatMap(startMinutes)
        var rows: [Row] = []
        for item in plan.items {
            let time = minutes.map(clock)
            switch item {
            case .header(let header):
                rows.append(Row(time: time, title: oneLine(header.title), detail: nil, isHeader: true))
            case .presentation(let entry):
                let title = titles(entry.presentationID).map(oneLine) ?? UIText.t("Không tìm thấy")
                rows.append(Row(time: time, title: title, detail: nil, isHeader: false))
            case .scripture(let entry):
                rows.append(
                    Row(
                        time: time, title: oneLine(entry.reference), detail: oneLine(entry.translation), isHeader: false
                    ))
            case .media(let entry):
                let name = mediaNames(entry.mediaID).map(oneLine) ?? UIText.t("Media không tìm thấy")
                rows.append(Row(time: time, title: name, detail: nil, isHeader: false))
            case .note(let note):
                rows.append(Row(time: time, title: UIText.t("Ghi chú"), detail: oneLine(note.text), isHeader: false))
            }
            if let duration = item.plannedDuration, duration.isFinite, duration >= 0, let current = minutes {
                minutes = current + duration / 60
            } else {
                minutes = nil
            }
        }
        return PlanSheet(title: oneLine(plan.title), dateText: plan.date, rows: rows)
    }

    private static func startMinutes(_ text: String) -> Double? {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]), (0...23).contains(hour),
            (0...59).contains(minute)
        else { return nil }
        return Double(hour * 60 + minute)
    }

    private static func clock(_ minutes: Double) -> String {
        // Thời lượng cực lớn hay âm trong tệp chương trình không được làm văng app (dò lỗi 25/12, T17).
        let day = 24 * 60
        let total = (Int(saturating: minutes.rounded(.down)) % day + day) % day
        let hour = total / 60
        let minute = total % 60
        return (hour < 10 ? "0" : "") + String(hour) + ":" + (minute < 10 ? "0" : "") + String(minute)
    }

    private static func oneLine(_ text: String) -> String {
        LyricsText.cleanLines(text).joined(separator: " ")
    }
}
