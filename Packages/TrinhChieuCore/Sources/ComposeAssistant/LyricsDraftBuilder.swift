import CoreModel
import Foundation
import Importers
import VietText

/// Các bước của `LyricsComposer.compose` (TA.2 mục 4.4).
struct LyricsDraftBuilder {
    /// Một dòng đang xử lý, kèm dòng gốc.
    struct Line {
        var text: String
        var source: Int

        var isBlank: Bool { text.isEmpty }
    }

    /// Dấu lặp đã gỡ, nhớ để lặp đoạn trong thứ tự gợi ý: chỉ số dòng neo (dòng nhãn, hoặc dòng lời cuối của đoạn).
    struct RepeatAnchor {
        var line: Int
        var count: Int
    }

    let options: LyricsComposeOptions
    var issues: [ComposeIssue] = []
    var stats = LyricsDraft.Stats()
    var needsReview = false

    init(options: LyricsComposeOptions) {
        self.options = options
    }

    mutating func run(_ text: String) -> LyricsDraft {
        let cleaned = PastedText.clean(text)
        issues = cleaned.issues
        stats.junkLinesRemoved = cleaned.junkLineCount
        stats.sourceLines = cleaned.lines.filter { !$0.text.isEmpty }.count
        guard !cleaned.lines.isEmpty else {
            return LyricsDraft(issues: ComposeIssue.sorted(issues), stats: stats)
        }
        var lines = cleaned.lines.map { Line(text: $0.text, source: $0.sourceLine) }
        if options.removeChords { lines = removingChords(lines) }
        var anchors: [RepeatAnchor] = []
        lines = removingRepeatMarks(lines, anchors: &anchors)

        var lyrics: ParsedLyrics
        var units: [[PageUnit]]
        if let split = wholeSongSeparator(lines), let bilingual = wholeSongBilingual(lines, separator: split) {
            lyrics = bilingual.lyrics
            units = bilingual.units
            anchors = anchors.filter { $0.line < split }
        } else {
            lines = droppingStraySeparators(lines)
            lyrics = parse(lines)
            units = lyrics.sections.map { sectionUnits($0) }
        }
        let repeats = repeatCounts(anchors, lines: lines, lyrics: lyrics)
        // Dòng của đoạn: từ dòng trong văn bản đưa vào bộ phân tích sang dòng của văn bản bạn dán.
        for index in lyrics.sections.indices {
            let line = lyrics.sections[index].line - 1
            if lines.indices.contains(line) { lyrics.sections[index].line = lines[line].source }
        }

        var isBilingual = false
        var overBudget = 0
        for index in lyrics.sections.indices {
            var counter = PageCounter()
            let sectionUnits = index < units.count ? units[index] : []
            var pages: [String] = []
            for unit in sectionUnits {
                if !unit.translation.isEmpty && !unit.main.isEmpty { isBilingual = true }
                pages += Paginator(options: options).pages(unit, counter: &counter)
            }
            lyrics.sections[index].slides = pages
            report(counter, section: lyrics.sections[index])
            overBudget += counter.pagesOverBudget
        }
        // Đoạn không còn trang nào (chỉ có dòng `//`) bị bỏ khỏi bài và khỏi thứ tự hát.
        lyrics = droppingEmptySections(lyrics)
        lyrics.order = lyrics.order.filter { lyrics.sections.indices.contains($0) }

        stats.sections = lyrics.sections.count
        stats.slides = lyrics.sections.reduce(0) { $0 + $1.slides.count }
        if stats.slides > 0, overBudget * 3 > stats.slides { needsReview = true }
        let order = suggestedOrder(lyrics, repeats: repeats)
        return LyricsDraft(
            lyrics: lyrics, suggestedOrder: order, isBilingual: isBilingual, issues: ComposeIssue.sorted(issues),
            stats: stats, confidence: needsReview ? .needsReview : .good)
    }

    // MARK: - Hợp âm, dấu lặp

    mutating func removingChords(_ lines: [Line]) -> [Line] {
        let chordOnly = lines.map { ChordRules.chordOnlyCount($0.text) }
        let inline = lines.map { ChordRules.strippingInlineChords($0.text) }
        // Dòng chỉ gồm hợp âm trong ngoặc ("[A]") có thể là nhãn tự đặt: chỉ bỏ khi chắc có hợp âm.
        let bracketOnly = lines.indices.map { index in
            inline[index]?.isEmpty == true ? lines[index].text.filter { $0 == "[" }.count : 0
        }
        let evidence = lines.indices.filter { index in
            (inline[index].map { !$0.isEmpty } ?? false) || (chordOnly[index] ?? 0) >= 2
                || bracketOnly[index] >= 2
        }.count
        var result: [Line] = []
        var removedLines = 0
        var changedLines = 0
        var first: Int?
        for (index, line) in lines.enumerated() {
            if let count = chordOnly[index] {
                let isEvidence = count >= 2
                if count >= 2 || evidence - (isEvidence ? 1 : 0) > 0 {
                    removedLines += 1
                    first = first ?? line.source
                    continue
                }
            }
            if bracketOnly[index] == 1 && evidence == 0 {
                result.append(line)
                continue
            }
            if let stripped = inline[index] {
                changedLines += 1
                first = first ?? line.source
                if stripped.isEmpty { continue }
                result.append(Line(text: stripped, source: line.source))
                continue
            }
            result.append(line)
        }
        stats.chordLinesRemoved = removedLines
        if let first {
            let message =
                UIText.s(
                    "Hệ thống bỏ hợp âm: %@ dòng chỉ có hợp âm, %@ dòng có hợp âm trong ngoặc vuông.",
                    "\(removedLines)", "\(changedLines)")
            issues.append(.info(.chordsRemoved, line: first, message))
        }
        return result
    }

    mutating func removingRepeatMarks(_ lines: [Line], anchors: inout [RepeatAnchor]) -> [Line] {
        let labels = LabelReader(lines: lines.map { RepeatMarks.split($0.text)?.rest ?? $0.text })
        var result: [Line] = []
        var removed = 0
        var first: Int?
        for line in lines {
            guard let mark = RepeatMarks.split(line.text) else {
                result.append(line)
                continue
            }
            removed += 1
            first = first ?? line.source
            if mark.rest.isEmpty {
                if let anchor = result.lastIndex(where: { !$0.isBlank }) {
                    anchors.append(RepeatAnchor(line: anchor, count: mark.count))
                }
                continue
            }
            if labels.label(mark.rest) != nil {
                anchors.append(RepeatAnchor(line: result.count, count: mark.count))
            }
            result.append(Line(text: mark.rest, source: line.source))
        }
        if let first {
            issues.append(
                .info(.repeatMarkRemoved, line: first, UIText.s("Hệ thống bỏ %@ dấu lặp như “(x2)”.", "\(removed)")))
        }
        return result
    }

    // MARK: - Phân tích

    /// Phân tích bằng `LyricsText.parse` (đặt `.max` để bỏ cảnh báo "Hệ thống không tự chia": trợ lý tự chia), rồi
    /// tách khối lời liền.
    mutating func parse(_ lines: [Line]) -> ParsedLyrics {
        let text = lines.map(\.text).joined(separator: "\n")
        var lyrics = LyricsText.parse(text, maxLinesPerSlide: .max)
        for issue in lyrics.issues {
            let source = issue.line.flatMap { $0 - 1 < lines.count && $0 >= 1 ? lines[$0 - 1].source : nil }
            issues.append(.warning(.unknownOrderName, line: source, issue.message))
        }
        lyrics.issues = []
        let labels = LabelReader(lines: lines.map(\.text))
        let hasLabels = lines.contains { labels.label($0.text) != nil }
        if !hasLabels { lyrics = splittingContinuousBlock(lyrics, sourceLine: lines.first?.source) }
        return lyrics
    }

    /// Khối lời liền không nhãn, không dòng trống (mục 4.4 bước 6): tìm chuỗi từ hai dòng liền nhau xuất hiện lại
    /// nguyên văn làm Điệp khúc. Không có thì giữ một đoạn "Câu" và đánh dấu cần xem lại.
    mutating func splittingContinuousBlock(_ lyrics: ParsedLyrics, sourceLine: Int?) -> ParsedLyrics {
        guard lyrics.sections.count == 1, lyrics.sections[0].slides.count == 1 else { return lyrics }
        let section = lyrics.sections[0]
        let lines = section.slides[0].splitLines()
        guard lines.count > 2 * options.maxLinesPerSlide else { return lyrics }
        var result = lyrics
        guard let chorus = RepeatedRun.find(lines) else {
            result.sections[0].label = GroupLabel(kind: .verse)
            needsReview = true
            let message =
                UIText.t(
                    "Hệ thống chưa nhận ra Câu và Điệp khúc. Bạn thêm một dòng trống giữa các đoạn, hoặc dòng nhãn như [Điệp khúc]."
                )
            issues.append(.warning(.noSections, line: sourceLine, message))
            return result
        }
        var sections: [ParsedLyrics.Section] = []
        var order: [Int] = []
        var chorusIndex: Int?
        var verseByKey: [String: Int] = [:]
        func addVerse(_ part: ArraySlice<String>, at start: Int) {
            guard !part.isEmpty else { return }
            let key = VietText.fold(part.joined(separator: "\n"))
            if let existing = verseByKey[key] {
                order.append(existing)
                return
            }
            let number = sections.filter { $0.label.kind == .verse }.count + 1
            let label = GroupLabel(kind: .verse, number: number)
            sections.append(.init(label: label, slides: [part.joined(separator: "\n")], line: section.line + start))
            verseByKey[key] = sections.count - 1
            order.append(sections.count - 1)
        }
        var cursor = 0
        for start in chorus.starts {
            addVerse(lines[cursor..<start], at: cursor)
            if let chorusIndex {
                order.append(chorusIndex)
            } else {
                let text = lines[start..<(start + chorus.length)].joined(separator: "\n")
                sections.append(.init(label: GroupLabel(kind: .chorus), slides: [text], line: section.line + start))
                chorusIndex = sections.count - 1
                order.append(sections.count - 1)
            }
            cursor = start + chorus.length
        }
        addVerse(lines[cursor...], at: cursor)
        result.sections = sections
        if !result.hasExplicitOrder { result.order = order }
        return result
    }

    // MARK: - Song ngữ

    /// Dòng `//` đứng riêng giữa hai dòng trống: dấu tách lời chính (trước) và lời dịch (sau) của cả bài.
    func wholeSongSeparator(_ lines: [Line]) -> Int? {
        lines.indices.first { index in
            lines[index].text == BilingualLyrics.separator && index > 0 && index + 1 < lines.count
                && lines[index - 1].isBlank && lines[index + 1].isBlank
        }
    }

    /// Song ngữ cả bài: hai nửa phân tích riêng, ghép đoạn theo nhãn rồi theo thứ tự. `nil` khi phần sau không có nhãn
    /// và số đoạn khác phần trước (không phải dạng song ngữ cả bài).
    mutating func wholeSongBilingual(_ lines: [Line], separator: Int) -> (lyrics: ParsedLyrics, units: [[PageUnit]])? {
        let first = Array(lines[..<separator])
        let second = Array(lines[(separator + 1)...])
        let savedIssues = issues
        let savedReview = needsReview
        let main = parse(first)
        let translation = parse(second)
        let secondLabels = LabelReader(lines: second.map(\.text))
        let startsWithLabel = second.first { !$0.isBlank }.map { secondLabels.label($0.text) != nil } ?? false
        let hasLabels = second.contains { secondLabels.label($0.text) != nil }
        let mainCount = main.sections.count
        let translationCount = translation.sections.count
        guard startsWithLabel || (!hasLabels && mainCount == translationCount) else {
            issues = savedIssues
            needsReview = savedReview
            return nil
        }
        guard mainCount == translationCount else {
            needsReview = true
            let message =
                UIText.s(
                    "Lời chính có %@ đoạn, lời dịch có %@ đoạn; Hệ thống chưa ghép được lời dịch, chỉ giữ lời chính.",
                    "\(mainCount)", "\(translationCount)")
            issues.append(.warning(.translationMismatch, line: lines[separator].source, message))
            return (main, main.sections.map { sectionUnits($0) })
        }
        var used = Set<Int>()
        var units: [[PageUnit]] = []
        for (index, section) in main.sections.enumerated() {
            let sections = translation.sections
            let byLabel = sections.indices.first { !used.contains($0) && sections[$0].label == section.label }
            let pair = byLabel ?? sections.indices.first { !used.contains($0) && $0 >= index }
            guard let pair else {
                units.append(sectionUnits(section))
                continue
            }
            used.insert(pair)
            let mainSlides = section.slides.map { $0.splitLines() }
            let translationSlides = sections[pair].slides.map { $0.splitLines() }
            if mainSlides.count == translationSlides.count && options.keepManualPageBreaks {
                units.append(zip(mainSlides, translationSlides).map { PageUnit(main: $0, translation: $1) })
            } else {
                units.append([PageUnit(main: mainSlides.flatMap { $0 }, translation: translationSlides.flatMap { $0 })])
            }
        }
        return (main, units)
    }

    /// Văn bản không nhãn: dòng `//` đứng riêng thành một khối (không phải dạng song ngữ cả bài) bị bỏ, để không
    /// thành một đoạn rỗng làm lệch số Câu.
    func droppingStraySeparators(_ lines: [Line]) -> [Line] {
        let labels = LabelReader(lines: lines.map(\.text))
        guard !lines.contains(where: { labels.label($0.text) != nil }) else { return lines }
        return lines.indices.compactMap { index in
            let line = lines[index]
            guard line.text == BilingualLyrics.separator else { return line }
            let blankBefore = index == 0 || lines[index - 1].isBlank
            let blankAfter = index + 1 == lines.count || lines[index + 1].isBlank
            return blankBefore && blankAfter ? nil : line
        }
    }

    /// Khối chia trang của một đoạn: mỗi trang bạn ngắt là một khối; dòng `//` trong khối tách lời chính và lời dịch.
    /// Một trang chỉ có dòng `//` thì các trang trước là lời chính, các trang sau là lời dịch của cả đoạn.
    func sectionUnits(_ section: ParsedLyrics.Section) -> [PageUnit] {
        let slides = section.slides.map { $0.splitLines() }
        let separatorBlock = [BilingualLyrics.separator]
        // Khối `//` đứng riêng tách cả đoạn, chỉ khi các khối trước nó không có dòng `//` của riêng mình.
        if let separator = slides.firstIndex(of: separatorBlock),
            !slides[..<separator].contains(where: { $0.contains(BilingualLyrics.separator) })
        {
            let main = slides[..<separator].flatMap { $0 }
            let translation = slides[(separator + 1)...].flatMap { $0 }.filter { $0 != BilingualLyrics.separator }
            return [PageUnit(main: main, translation: translation)]
        }
        let units = slides.filter { $0 != separatorBlock }.map { PageUnit(lines: $0) }
        guard !options.keepManualPageBreaks, units.count > 1 else { return units }
        return [PageUnit(main: units.flatMap(\.main), translation: units.flatMap(\.translation))]
    }

    // MARK: - Báo cáo, thứ tự hát

    mutating func report(_ counter: PageCounter, section: ParsedLyrics.Section) {
        let name = LyricsText.labelName(section.label)
        if counter.longLinesBroken > 0 {
            stats.longLinesBroken += counter.longLinesBroken
            let limit = options.maxCharactersPerLine
            let message = UIText.s(
                "%@: Hệ thống ngắt %@ dòng dài hơn %@ ký tự.", "\(name)", "\(counter.longLinesBroken)", "\(limit)")
            issues.append(.info(.longLineBroken, line: section.line, message))
        }
        if counter.pagesOverBudget > 0 {
            let message =
                UIText.s(
                    "%@: %@ trang vẫn vượt khung (dòng không ngắt được hoặc lời dịch dài). Bạn xem lại.", "\(name)",
                    "\(counter.pagesOverBudget)")
            issues.append(.warning(.pageOverBudget, line: section.line, message))
        }
        if counter.translationMismatch {
            let message = UIText.s(
                "%@: lời dịch khác số dòng với lời chính; Hệ thống chia đều lời dịch theo trang.", "\(name)")
            issues.append(.info(.translationMismatch, line: section.line, message))
        }
    }

    /// Số lần lặp của từng đoạn theo dấu lặp đã gỡ.
    func repeatCounts(_ anchors: [RepeatAnchor], lines: [Line], lyrics: ParsedLyrics) -> [Int: Int] {
        guard !anchors.isEmpty else { return [:] }
        let texts = lines.map(\.text)
        let labels = LabelReader(lines: texts)
        var result: [Int: Int] = [:]
        for anchor in anchors where anchor.line < lines.count {
            guard let section = section(at: anchor.line, lines: lines, labels: labels, lyrics: lyrics) else { continue }
            result[section] = min(max(result[section] ?? 1, anchor.count), 4)
        }
        return result
    }

    /// Đoạn chứa dòng `index`: theo dòng nhãn gần nhất phía trên; văn bản không nhãn thì theo chữ của khối.
    func section(at index: Int, lines: [Line], labels: LabelReader, lyrics: ParsedLyrics) -> Int? {
        let sections = lyrics.sections
        if let labelLine = (0...index).reversed().first(where: { labels.label(lines[$0].text) != nil }),
            let label = labels.label(lines[labelLine].text)
        {
            let candidates = sections.indices.filter {
                sections[$0].label == label && sections[$0].line <= labelLine + 1
            }
            return candidates.last ?? sections.indices.first { sections[$0].label == label }
        }
        var start = index
        while start > 0, !lines[start - 1].isBlank { start -= 1 }
        var end = index
        while end + 1 < lines.count, !lines[end + 1].isBlank { end += 1 }
        let block = VietText.fold(lines[start...end].map(\.text).joined(separator: "\n"))
        if let match = sections.indices.first(where: {
            VietText.fold(sections[$0].slides.joined(separator: "\n")) == block
        }) {
            return match
        }
        return sections.indices.last { sections[$0].line <= index + 1 }
    }

    func suggestedOrder(_ lyrics: ParsedLyrics, repeats: [Int: Int]) -> [Int]? {
        guard !lyrics.hasExplicitOrder, !lyrics.sections.isEmpty else { return nil }
        let base = LyricsComposer.suggestOrder(for: lyrics) ?? lyrics.order
        var order: [Int] = []
        for index in base {
            order += Array(repeating: index, count: repeats[index] ?? 1)
        }
        return order == lyrics.order ? nil : order
    }

    func droppingEmptySections(_ lyrics: ParsedLyrics) -> ParsedLyrics {
        guard lyrics.sections.contains(where: { $0.slides.isEmpty }) else { return lyrics }
        var result = lyrics
        var newIndex: [Int: Int] = [:]
        result.sections = []
        for (index, section) in lyrics.sections.enumerated() where !section.slides.isEmpty {
            newIndex[index] = result.sections.count
            result.sections.append(section)
        }
        result.order = lyrics.order.compactMap { newIndex[$0] }
        return result
    }
}

/// Chuỗi dòng lặp lại dài nhất trong khối lời liền (Điệp khúc chép nhiều lần).
enum RepeatedRun {
    struct Match {
        var length: Int
        var starts: [Int]
    }

    /// Chuỗi từ hai dòng liền nhau trở lên xuất hiện lại nguyên văn (so bằng `VietText.fold`), không chồng lên nhau;
    /// dài nhất, rồi xuất hiện sớm nhất. `nil` khi không có.
    static func find(_ lines: [String]) -> Match? {
        var ids: [Int] = []
        var known: [String: Int] = [:]
        for line in lines {
            let key = VietText.fold(line)
            if let id = known[key] {
                ids.append(id)
            } else {
                known[key] = known.count
                ids.append(known.count - 1)
            }
        }
        let count = ids.count
        guard count >= 4 else { return nil }
        var next = [Int](repeating: 0, count: count + 1)
        var bestLength = 0
        var bestStart = 0
        for first in stride(from: count - 1, through: 0, by: -1) {
            var current = [Int](repeating: 0, count: count + 1)
            for second in stride(from: count - 1, to: first, by: -1) where ids[first] == ids[second] {
                current[second] = next[second + 1] + 1
                let length = min(current[second], second - first)
                if length > bestLength || (length == bestLength && length > 0 && first <= bestStart) {
                    bestLength = length
                    bestStart = first
                }
            }
            next = current
        }
        guard bestLength >= 2 else { return nil }
        let run = Array(ids[bestStart..<(bestStart + bestLength)])
        var starts: [Int] = []
        var position = 0
        while position + bestLength <= count {
            if Array(ids[position..<(position + bestLength)]) == run {
                starts.append(position)
                position += bestLength
            } else {
                position += 1
            }
        }
        return starts.count >= 2 ? Match(length: bestLength, starts: starts) : nil
    }
}
