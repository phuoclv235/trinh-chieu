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
        var result = presentation
        for groupIndex in result.groups.indices {
            var slides: [Slide] = []
            for slide in result.groups[groupIndex].slides {
                guard let text = slide.primaryText else {
                    slides.append(slide)
                    continue
                }
                let unit = PageUnit(text: text)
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
    func pages(_ unit: PageUnit, counter: inout PageCounter) -> [String] {
        let main = breakLines(unit.main, counter: &counter)
        let translation = breakLines(unit.translation, counter: &counter)
        let maxCharacters = options.maxCharactersPerLine
        if translation.isEmpty || main.isEmpty {
            let lines = main.isEmpty ? translation : main
            let pages = LyricsSplit.pages(lines, maxLines: options.maxLinesPerSlide).filter { !$0.isEmpty }
            for page in pages where maxCharacters > 0 && page.contains(where: { $0.count > maxCharacters }) {
                counter.pagesOverBudget += 1
            }
            return pages.map { $0.joined(separator: "\n") }
        }
        if translation.count != main.count { counter.translationMismatch = true }
        let limit = max(1, options.maxLinesPerSlide / 2)
        let pages = LyricsSplit.bilingualPages(main: main, translation: translation, maxMainLines: limit)
        for page in pages {
            let lines = page.splitLines()
            let parts = PageUnit(lines: lines)
            let tooWide = maxCharacters > 0 && lines.contains { $0.count > maxCharacters }
            if tooWide || parts.main.count > limit || parts.translation.count > limit {
                counter.pagesOverBudget += 1
            }
        }
        return pages
    }

    private func breakLines(_ lines: [String], counter: inout PageCounter) -> [String] {
        guard options.breakLongLines, options.maxCharactersPerLine > 0 else { return lines }
        var result: [String] = []
        for line in lines {
            let pieces = LineBreaker.lines(line, maxCharacters: options.maxCharactersPerLine)
            if pieces.count > 1 { counter.longLinesBroken += 1 }
            result += pieces
        }
        return result
    }
}
