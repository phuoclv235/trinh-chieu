import CoreModel
import Foundation
import Importers

/// Trả lời của AI (TA.2 mục 8.3): chỉ vị trí từ, không có chữ lời.
///
/// Mỗi dòng hiện trên trang là một mảng số nguyên theo bộ ba `[dòng, từ đầu, từ cuối]` (dòng đếm từ 1 theo V1, V2…
/// hay E1, E2…; từ đếm từ 0, gồm cả hai đầu). Hai bộ ba trở lên trong một mảng là nối cuối dòng gốc này với đầu
/// dòng gốc sau.
public struct BilingualPlan: Sendable, Hashable, Codable {
    public struct Page: Sendable, Hashable, Codable {
        public var vi: [[Int]]
        public var en: [[Int]]

        public init(vi: [[Int]], en: [[Int]] = []) {
            self.vi = vi
            self.en = en
        }
    }

    public struct Section: Sendable, Hashable, Codable {
        public var label: String
        public var pages: [Page]

        public init(label: String, pages: [Page]) {
            self.label = label
            self.pages = pages
        }
    }

    public var sections: [Section]

    public init(sections: [Section]) {
        self.sections = sections
    }
}

/// Vì sao trả lời của AI bị bỏ (TA.2 mục 8.4). Không chứa chữ lời.
public enum BilingualPlanProblem: String, Error, Sendable, Hashable, Codable {
    case noSections, tooLarge, emptySection, emptyPage, emptyLine, badSpan, wordOrder, missingWords, extraWords
    case missingEnglish, unexpectedEnglish, tooManyLines, badLabel
    /// Trình bày bằng AI (T1.26): con số, giờ, ngày trong bản AI khác chữ gốc (thêm, bớt hay đổi).
    case changedNumbers
    /// Trình bày bằng AI: tiêu đề hay dòng quá dài.
    case lineTooLong
}

/// Kiểm trả lời của AI và dựng bản nháp từ chính các từ gốc. Thuần, tất định, không gọi mạng.
public enum BilingualAssembler {
    /// Giới hạn để trả lời bất thường không làm tốn bộ nhớ.
    public static let maxSections = 100
    public static let maxPages = 400

    /// Bản nháp mới từ trả lời của AI, hoặc lỗi nêu chỗ sai đầu tiên. Không có trạng thái nửa vời: hoặc mọi từ của
    /// lời Việt (và lời Anh nếu có) có mặt đúng một lần theo đúng thứ tự, hoặc bỏ toàn bộ.
    ///
    /// - `rules`: bản nháp theo luật đang hiện; lấy tiêu đề, thứ tự hát, cảnh báo làm sạch và để đánh dấu trang AI
    ///   đã đổi.
    public static func assemble(
        _ plan: BilingualPlan, source: BilingualSource, rules: LyricsDraft, options: LyricsComposeOptions
    ) -> Result<LyricsDraft, BilingualPlanProblem> {
        let options = options.validated
        let bilingual = source.hasEnglish
        let limit = bilingual ? max(1, options.maxLinesPerSlide / 2) : options.maxLinesPerSlide
        guard !plan.sections.isEmpty else { return .failure(.noSections) }
        let pageCount = plan.sections.reduce(0) { $0 + $1.pages.count }
        guard plan.sections.count <= maxSections, pageCount <= maxPages else { return .failure(.tooLarge) }

        var vietnamese = WordCursor(lines: source.vietnameseLines)
        var english = WordCursor(lines: source.english)
        var sections: [ParsedLyrics.Section] = []
        let knownLabels = Dictionary(
            source.vietnamese.map { (LyricsText.labelName($0.label), $0.label) },
            uniquingKeysWith: { first, _ in first })
        for planned in plan.sections {
            guard !planned.pages.isEmpty else { return .failure(.emptySection) }
            guard let label = label(planned.label, known: knownLabels) else { return .failure(.badLabel) }
            var slides: [String] = []
            for page in planned.pages {
                guard !page.vi.isEmpty else { return .failure(.emptyPage) }
                if bilingual && page.en.isEmpty { return .failure(.missingEnglish) }
                if !bilingual && !page.en.isEmpty { return .failure(.unexpectedEnglish) }
                guard page.vi.count <= limit, page.en.count <= limit else { return .failure(.tooManyLines) }
                var main: [String] = []
                for line in page.vi {
                    switch vietnamese.take(line) {
                    case .success(let words): main.append(display(words))
                    case .failure(let problem): return .failure(problem)
                    }
                }
                var translation: [String] = []
                for line in page.en {
                    switch english.take(line) {
                    case .success(let words): translation.append(display(words))
                    case .failure(let problem): return .failure(problem)
                    }
                }
                let lines = translation.isEmpty ? main : main + [BilingualLyrics.separator] + translation
                slides.append(lines.joined(separator: "\n"))
            }
            sections.append(ParsedLyrics.Section(label: label, slides: slides, line: 1))
        }
        guard vietnamese.isFinished, english.isFinished else { return .failure(.missingWords) }
        return .success(draft(sections, rules: rules, options: options, bilingual: bilingual))
    }

    /// Tên đoạn AI trả về: tên đã biết ("Câu 2", "Điệp khúc") hoặc đúng tên một đoạn của lời gửi đi; còn lại là sai.
    static func label(_ raw: String, known: [String: GroupLabel]) -> GroupLabel? {
        let name = LyricsText.cleanLines(raw).joined(separator: " ")
        if let label = known[name] { return label }
        return LyricsText.knownLabel(name)
    }

    /// Luật tất định sau AI: bỏ dấu phẩy, chấm phẩy ở cuối dòng; viết hoa chữ cái đầu dòng (sau dấu ngoặc, ngoặc kép mở
    /// nếu có). Dòng chỉ còn dấu câu thì giữ nguyên.
    public static func display(_ words: [String]) -> String {
        var text = words.joined(separator: " ")
        var trimmed = text
        while let last = trimmed.last, last == "," || last == ";" || last == "，" || last == "；" {
            trimmed.removeLast()
        }
        while trimmed.last == " " { trimmed.removeLast() }
        if !trimmed.isEmpty { text = trimmed }
        guard let index = text.firstIndex(where: { !openers.contains($0) }), text[index].isLetter else { return text }
        let upper = String(text[index]).uppercased()
        // Chữ viết hoa thành hai ký tự (như "ß") thì giữ nguyên, để chữ không dài ra.
        guard upper.count == 1 else { return text }
        return String(text[..<index]) + upper + String(text[text.index(after: index)...])
    }

    private static let openers: Set<Character> = ["\"", "“", "‘", "'", "(", "[", "«", "¿", "¡"]

    private static func draft(
        _ sections: [ParsedLyrics.Section], rules: LyricsDraft, options: LyricsComposeOptions, bilingual: Bool
    ) -> LyricsDraft {
        var lyrics = rules.lyrics
        var sections = sections
        let sameSections = sections.map(\.label) == rules.lyrics.sections.map(\.label)
        if sameSections {
            for index in sections.indices { sections[index].line = rules.lyrics.sections[index].line }
        } else if let first = rules.lyrics.sections.first?.line {
            for index in sections.indices { sections[index].line = first }
        }
        lyrics.sections = sections
        if !sameSections {
            lyrics.order = Array(sections.indices)
            lyrics.hasExplicitOrder = false
        }
        lyrics.order = lyrics.order.filter { sections.indices.contains($0) }
        lyrics.issues = []

        let rulePages = Set(rules.lyrics.sections.flatMap(\.slides))
        var changed: [LyricsDraft.PageRef] = []
        var wide = 0
        for (sectionIndex, section) in sections.enumerated() {
            for (pageIndex, page) in section.slides.enumerated() {
                if !rulePages.contains(page) { changed.append(.init(section: sectionIndex, page: pageIndex)) }
                let parts = PageUnit(text: page)
                let mainWidth = options.characterLimit(translation: false)
                let translationWidth = options.characterLimit(translation: true)
                if (mainWidth > 0 && parts.main.contains { $0.count > mainWidth })
                    || (translationWidth > 0 && parts.translation.contains { $0.count > translationWidth })
                {
                    wide += 1
                }
            }
        }
        // Cảnh báo làm sạch của luật vẫn đúng (AI nhận đúng chữ đã làm sạch); cảnh báo chia trang thì không còn.
        let kept: Set<ComposeIssue.Code> = [
            .empty, .truncated, .lineCut, .junkRemoved, .chordsRemoved, .repeatMarkRemoved, .unknownOrderName,
        ]
        var issues = rules.issues.filter { kept.contains($0.code) }
        issues.append(
            .info(
                .aiArranged, line: nil,
                UIText.s(
                    "AI đã sắp lại %@ trang, không đổi chữ nào của lời (chỉ viết hoa đầu dòng và bỏ dấu phẩy ",
                    "\(changed.count)")
                    + UIText.t("cuối dòng).")))
        if wide > 0 {
            issues.append(
                .info(
                    .pageOverBudget, line: nil,
                    UIText.s(
                        "Có %@ trang có dòng dài hơn %@ ký tự (lời Anh ", "\(wide)", "\(options.maxCharactersPerLine)")
                        + "\(options.characterLimit(translation: true))). "
                        + UIText.t("Bạn xem lại trên hình thu nhỏ.")
                ))
        }
        var stats = rules.stats
        stats.sections = sections.count
        stats.slides = sections.reduce(0) { $0 + $1.slides.count }
        stats.longLinesBroken = 0
        return LyricsDraft(
            lyrics: lyrics, suggestedOrder: LyricsComposer.suggestOrder(for: lyrics), isBilingual: bilingual,
            issues: ComposeIssue.sorted(issues), stats: stats, confidence: .good, origin: .ai, aiChangedPages: changed)
    }
}

/// Con trỏ đi qua các từ theo đúng thứ tự: mỗi đoạn AI trả về phải bắt đầu đúng ở từ kế tiếp.
struct WordCursor {
    let lines: [[String]]
    private(set) var line = 0
    private(set) var word = 0

    init(lines: [[String]]) {
        self.lines = lines.filter { !$0.isEmpty }
    }

    var isFinished: Bool { line >= lines.count }

    /// Các từ của một dòng hiện (mảng bộ ba), hoặc chỗ sai.
    mutating func take(_ spans: [Int]) -> Result<[String], BilingualPlanProblem> {
        guard !spans.isEmpty else { return .failure(.emptyLine) }
        guard spans.count % 3 == 0 else { return .failure(.badSpan) }
        var words: [String] = []
        var index = 0
        while index + 2 < spans.count {
            let number = spans[index]
            let first = spans[index + 1]
            let last = spans[index + 2]
            index += 3
            guard number >= 1, number <= lines.count else {
                return .failure(number > lines.count && isFinished ? .extraWords : .badSpan)
            }
            let source = lines[number - 1]
            guard first >= 0, first <= last, last < source.count else { return .failure(.badSpan) }
            guard !isFinished else { return .failure(.extraWords) }
            guard number - 1 == line, first == word else { return .failure(.wordOrder) }
            words += source[first...last]
            if last + 1 >= source.count {
                line += 1
                word = 0
            } else {
                word = last + 1
            }
        }
        return .success(words)
    }
}
