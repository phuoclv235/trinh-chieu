import CoreModel
import Foundation
import Importers
import VietText

/// Chia trang lời bài hát dán vào (TA.2 mục 4.4). Thuần, tất định, không ném lỗi, không đọc đĩa, không gọi mạng.
public enum LyricsComposer {
    /// Văn bản dán tới bản nháp.
    public static func compose(_ text: String, options: LyricsComposeOptions = .init()) -> LyricsDraft {
        var builder = LyricsDraftBuilder(options: options.validated)
        return builder.run(text)
    }

    /// Chia lại các trang của một bài có sẵn theo cùng luật (ngắt dòng dài, chia theo số dòng, song ngữ đi cùng trang).
    /// Giữ mã trang đầu của mỗi trang bị chia, như `LyricsSplit.splitLongSlides`; trang sau là bản sao cùng bố cục, mã
    /// mới, không ghi chú. Bài không cần chia thì trả đúng giá trị cũ (không sinh bước hoàn tác).
    public static func repaginate(_ presentation: Presentation, options: LyricsComposeOptions) -> Presentation {
        let options = options.validated
        return repaginate(presentation) { _ in options }
    }

    /// Chia lại theo trang gọn của Trợ lý soạn (Phuoc 20/12, "Chia trang gọn" trong trình soạn): mỗi trang tối đa
    /// `LyricsComposeOptions.compactLinesPerLanguage` dòng, trang song ngữ là chừng ấy dòng mỗi thứ tiếng; không quá
    /// số dòng mẫu cho phép (`themeMaxLines`, song ngữ là một nửa).
    public static func repaginateCompact(_ presentation: Presentation, themeMaxLines: Int) -> Presentation {
        let theme = max(1, themeMaxLines)
        let compact = LyricsComposeOptions.compactLinesPerLanguage
        let single = LyricsComposeOptions(maxLinesPerSlide: min(theme, compact)).validated
        let bilingual = LyricsComposeOptions(maxLinesPerSlide: min(max(1, theme / 2), compact) * 2).validated
        return repaginate(presentation) { unit in
            unit.main.isEmpty || unit.translation.isEmpty ? single : bilingual
        }
    }

    private static func repaginate(
        _ presentation: Presentation, options optionsFor: (PageUnit) -> LyricsComposeOptions
    ) -> Presentation {
        var result = presentation
        for groupIndex in result.groups.indices {
            var slides: [Slide] = []
            for slide in result.groups[groupIndex].slides {
                guard let text = slide.primaryText else {
                    slides.append(slide)
                    continue
                }
                let unit = PageUnit(text: text)
                let options = optionsFor(unit)
                var counter = PageCounter()
                let pages = Paginator(options: options).pages(unit, counter: &counter)
                if pages.count <= 1 {
                    if let page = pages.first, page != LyricsText.slideText(slide) {
                        var changed = slide
                        changed.setPrimaryText(page)
                        slides.append(changed)
                    } else {
                        slides.append(slide)
                    }
                    continue
                }
                for (index, page) in pages.enumerated() {
                    var piece = index == 0 ? slide : slide.copyWithNewIDs()
                    if index > 0 {
                        piece.label = nil
                        piece.notes = ""
                    }
                    piece.setPrimaryText(page)
                    slides.append(piece)
                }
            }
            if slides != result.groups[groupIndex].slides {
                result.groups[groupIndex].slides = slides
            }
        }
        return result
    }

    /// Thứ tự hát gợi ý, hoặc `nil`. Chỉ khi văn bản không có dòng "Thứ tự:" và bài có đúng một Điệp khúc xuất hiện
    /// đúng một lần trong thứ tự hát, cùng ít nhất hai Câu: Dạo (nếu có), rồi với mỗi Câu theo số: Câu, Tiền điệp khúc
    /// (nếu có), Điệp khúc; Cầu nối sau lần Điệp khúc của Câu cuối, rồi thêm một lần Điệp khúc; đoạn khác (Tag, nhãn
    /// tự đặt) sau đó; Kết ở cuối. Kết quả bằng đúng `lyrics.order` thì trả `nil`.
    public static func suggestOrder(for lyrics: ParsedLyrics) -> [Int]? {
        guard !lyrics.hasExplicitOrder else { return nil }
        let sections = lyrics.sections
        let choruses = sections.indices.filter { sections[$0].label.kind == .chorus }
        guard choruses.count == 1, let chorus = choruses.first,
            lyrics.order.filter({ $0 == chorus }).count == 1
        else { return nil }
        let verses = sections.indices.filter { sections[$0].label.kind == .verse }.sorted { lhs, rhs in
            let left = sections[lhs].label.number ?? 0
            let right = sections[rhs].label.number ?? 0
            return left != right ? left < right : lhs < rhs
        }
        guard verses.count >= 2 else { return nil }
        let prechorus = sections.indices.first { sections[$0].label.kind == .prechorus }
        let bridges = sections.indices.filter { sections[$0].label.kind == .bridge }
        let endings = sections.indices.filter { sections[$0].label.kind == .ending }
        var order = sections.indices.filter { sections[$0].label.kind == .intro }
        for verse in verses {
            order.append(verse)
            if let prechorus { order.append(prechorus) }
            order.append(chorus)
        }
        if !bridges.isEmpty {
            order += bridges
            order.append(chorus)
        }
        let used = Set(order).union(endings)
        order += sections.indices.filter { !used.contains($0) }
        order += endings
        return order == lyrics.order ? nil : order
    }
}

// MARK: - Chia trang

/// Một khối để chia trang: lời chính và lời dịch (rỗng khi không song ngữ).
struct PageUnit {
    var main: [String]
    var translation: [String]

    /// Dòng `//` không bao giờ nằm trong lời chính hay lời dịch.
    init(main: [String], translation: [String]) {
        self.main = main.filter { $0 != BilingualLyrics.separator }
        self.translation = translation.filter { $0 != BilingualLyrics.separator }
    }

    /// Từ chữ một trang có sẵn: dòng `//` đầu tiên tách lời chính và lời dịch.
    init(text: String) {
        let lines = LyricsText.cleanLines(text)
        self.init(lines: lines)
    }

    /// Từ các dòng: dòng `//` đầu tiên tách; dòng `//` sau đó bị bỏ.
    init(lines: [String]) {
        guard let separator = lines.firstIndex(of: BilingualLyrics.separator) else {
            self.init(main: lines, translation: [])
            return
        }
        let translation = lines[(separator + 1)...].filter { $0 != BilingualLyrics.separator }
        self.init(main: Array(lines[..<separator]), translation: translation)
    }
}

/// Đếm những điều cần báo khi chia trang.
struct PageCounter {
    var longLinesBroken = 0
    var pagesOverBudget = 0
    var translationMismatch = false
}

struct Paginator {
    let options: LyricsComposeOptions

    /// Chữ các trang của một khối, theo luật của mục 4.4 bước 7.
    ///
    /// Song ngữ (cùng luật với kho lời, Phuoc 20/12): lời chính và lời dịch cùng số dòng gốc thì đi theo cặp dòng gốc:
    /// mỗi cặp ngắt dòng dài riêng (Việt theo `maxCharactersPerLine`, Anh theo `maxTranslationCharactersPerLine`), rồi
    /// gom cặp vào trang khi cả hai thứ tiếng còn chỗ. Một dòng gốc dài ra nhiều trang thì chia theo tỉ lệ. Khác số dòng thì
    /// chia đều như trước.
    func pages(_ unit: PageUnit, counter: inout PageCounter) -> [String] {
        if unit.translation.isEmpty || unit.main.isEmpty {
            // Chỉ có lời dịch (thiếu lời chính) thì chia như lời chính, như `LyricsSplit.bilingualPages`, để soạn lại
            // từ bản nháp cho đúng các trang cũ.
            let lines = breakLines(
                unit.main.isEmpty ? unit.translation : unit.main, translation: false, counter: &counter)
            let maxCharacters = options.characterLimit(translation: false)
            let pages = LyricsSplit.pages(lines, maxLines: options.maxLinesPerSlide).filter { !$0.isEmpty }
            for page in pages where maxCharacters > 0 && page.contains(where: { $0.count > maxCharacters }) {
                counter.pagesOverBudget += 1
            }
            return pages.map { $0.joined(separator: "\n") }
        }
        let limit = max(1, options.maxLinesPerSlide / 2)
        let pages: [String]
        if unit.main.count == unit.translation.count {
            pages = pairedPages(unit, limit: limit, counter: &counter)
        } else {
            counter.translationMismatch = true
            let main = breakLines(unit.main, translation: false, counter: &counter)
            let translation = breakLines(unit.translation, translation: true, counter: &counter)
            pages = LyricsSplit.bilingualPages(main: main, translation: translation, maxMainLines: limit)
        }
        let mainWidth = options.characterLimit(translation: false)
        let translationWidth = options.characterLimit(translation: true)
        for page in pages {
            let parts = PageUnit(lines: page.splitLines())
            let tooWide =
                (mainWidth > 0 && parts.main.contains { $0.count > mainWidth })
                || (translationWidth > 0 && parts.translation.contains { $0.count > translationWidth })
            if tooWide || parts.main.count > limit || parts.translation.count > limit {
                counter.pagesOverBudget += 1
            }
        }
        return pages
    }

    /// Cặp dòng gốc (Việt, Anh) đã ngắt, gom vào trang khi cả hai thứ tiếng còn chỗ (không quá `limit` dòng mỗi thứ).
    /// Một dòng gốc Anh ngắt ra hơn `limit` dòng thì nối lại thành `limit` dòng (có cảnh báo vượt khung), không bỏ chữ.
    private func pairedPages(_ unit: PageUnit, limit: Int, counter: inout PageCounter) -> [String] {
        var groups: [(main: [String], translation: [String])] = []
        var main: [String] = []
        var translation: [String] = []
        for index in unit.main.indices {
            let mainPieces = breakLines([unit.main[index]], translation: false, counter: &counter)
            let translationPieces = breakLines([unit.translation[index]], translation: true, counter: &counter)
            let full = main.count + mainPieces.count > limit || translation.count + translationPieces.count > limit
            if !main.isEmpty, full {
                groups.append((main, translation))
                main = []
                translation = []
            }
            main += mainPieces
            translation += translationPieces
        }
        if !main.isEmpty { groups.append((main, translation)) }

        var pages: [String] = []
        for group in groups {
            if group.main.count > limit {
                // Một dòng gốc rất dài: chia lời chính đều, lời dịch theo tỉ lệ.
                pages += LyricsSplit.bilingualPages(
                    main: group.main, translation: group.translation, maxMainLines: limit)
                continue
            }
            let translationLines = fitted(group.translation, limit: limit)
            pages.append(
                (group.main + [BilingualLyrics.separator] + translationLines).joined(separator: "\n"))
        }
        return pages
    }

    /// Lời dịch tối đa `limit` dòng: nhiều hơn thì nối lại thành `limit` dòng gần bằng nhau (theo số dòng).
    private func fitted(_ lines: [String], limit: Int) -> [String] {
        guard lines.count > limit else { return lines }
        let base = lines.count / limit
        let extra = lines.count % limit
        var result: [String] = []
        var start = 0
        for part in 0..<limit {
            let size = base + (part < extra ? 1 : 0)
            result.append(lines[start..<(start + size)].joined(separator: " "))
            start += size
        }
        return result
    }

    private func breakLines(_ lines: [String], translation: Bool, counter: inout PageCounter) -> [String] {
        let limit = options.characterLimit(translation: translation)
        guard options.breakLongLines, limit > 0 else { return lines }
        var result: [String] = []
        for line in lines {
            let pieces = LineBreaker.lines(line, maxCharacters: limit)
            if pieces.count > 1 { counter.longLinesBroken += 1 }
            result += pieces
        }
        return result
    }
}
