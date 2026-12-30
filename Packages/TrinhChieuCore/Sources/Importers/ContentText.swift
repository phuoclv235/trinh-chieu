import CoreModel
import Foundation
import VietText

/// Chữ của ô Soạn nhanh cho bộ ở kệ Nội dung (T1.26 mục 4.2b), cùng cách với ô soạn lời của bài hát.
///
/// Cú pháp:
///
/// ```
/// # Chào mừng bạn
/// đến với buổi nhóm Chúa Nhật
///
/// # Nhóm cầu nguyện
/// Thứ Tư · 19:00 · phòng 2
///
/// [Mục vụ]
/// # Lớp Kinh Thánh
/// ...
/// ```
///
/// - Một dòng trống tách hai trang. Dòng bắt đầu bằng `#` là tiêu đề trang (phần tử chữ ở ô `title`); các dòng khác
///   vào ô Thân (phần tử ô `body`, không có thì phần tử chữ đầu tiên không phải tiêu đề). Dòng `#` đứng sau dòng thân
///   mà không có dòng trống cũng mở trang mới.
/// - `[Tên đoạn]` mở một đoạn mới (không bắt buộc). Bộ chỉ có một đoạn không tên thì không ghi dòng này.
/// - Trang không có chữ (chỉ ảnh, video) không hiện trong chữ và được giữ nguyên chỗ khi khớp.
public enum ContentText {
    /// Một trang đã phân tích: các dòng tiêu đề và các dòng thân.
    public struct Page: Sendable, Hashable {
        public var title: [String]
        public var body: [String]

        public init(title: [String] = [], body: [String] = []) {
            self.title = title
            self.body = body
        }

        var isEmpty: Bool { title.isEmpty && body.isEmpty }
    }

    /// Một đoạn: tên (`nil` là đoạn không ghi tên, chỉ có ở đầu chữ) và các trang.
    public struct Section: Sendable, Hashable {
        public var name: String?
        public var pages: [Page]

        public init(name: String?, pages: [Page]) {
            self.name = name
            self.pages = pages
        }
    }

    // MARK: - Đọc

    /// Phân tích chữ. Không ném lỗi; luôn có ít nhất một đoạn (chữ trống là một đoạn không tên, không trang).
    public static func parse(_ text: String) -> [Section] {
        parseTracingPages(text).sections
    }

    /// Như ``parse(_:)``, kèm chỗ đứng của từng trang trong chữ (cho ``SlideTextMap``).
    static func parseTracingPages(_ text: String) -> (sections: [Section], traces: [PageTrace]) {
        var sections: [Section] = [Section(name: nil, pages: [])]
        var traces: [PageTrace] = []
        var page = Page()
        var pageStart: Int?
        var pageEnd = 0
        var labelLine: Int?

        func flushPage() {
            if !page.isEmpty {
                let index = sections[sections.count - 1].pages.count
                sections[sections.count - 1].pages.append(page)
                let lines = (pageStart ?? pageEnd)...pageEnd
                traces.append(PageTrace(section: sections.count - 1, page: index, lines: lines, labelLine: labelLine))
                labelLine = nil
            }
            page = Page()
            pageStart = nil
        }

        func flushLabel() {
            // Đoạn chỉ có dòng tên: dòng đó thuộc trang đầu (trống) của đoạn.
            if let line = labelLine {
                let section = sections.count - 1
                traces.append(PageTrace(section: section, page: 0, lines: line...line, labelLine: line))
            }
            labelLine = nil
        }

        for (number, raw) in VietText.normalize(text).splitLines().enumerated() {
            let line = raw.trimmingSpaces()
            if line.isEmpty {
                flushPage()
            } else if line.count > 2, line.hasPrefix("["), line.hasSuffix("]") {
                flushPage()
                flushLabel()
                let name = String(line.dropFirst().dropLast()).trimmingSpaces()
                // Đoạn không tên ở đầu chưa có gì thì bỏ, để "[Tên]" đứng đầu không sinh đoạn thừa.
                if sections.count == 1, sections[0].name == nil, sections[0].pages.isEmpty {
                    sections.removeAll()
                }
                sections.append(Section(name: name, pages: []))
                labelLine = number
            } else if line.hasPrefix("#") {
                if !page.body.isEmpty { flushPage() }
                let title = String(line.drop(while: { $0 == "#" })).trimmingSpaces()
                if !title.isEmpty { page.title.append(title) }
                if pageStart == nil { pageStart = number }
                pageEnd = number
            } else {
                page.body.append(line)
                if pageStart == nil { pageStart = number }
                pageEnd = number
            }
        }
        flushPage()
        flushLabel()
        return (sections, traces)
    }

    // MARK: - Viết

    /// Dựng chữ từ bộ trình chiếu, ổn định: `merge(render(p), into: p) == p`.
    public static func render(_ presentation: Presentation) -> String {
        let named = showsNames(presentation)
        var blocks: [String] = []
        for group in presentation.groups {
            var lines: [String] = []
            if named { lines.append("[\(LyricsText.labelName(group.label))]") }
            let pages = group.slides.map(page(of:)).filter { !$0.isEmpty }
            for (index, page) in pages.enumerated() {
                if index > 0 { lines.append("") }
                lines += page.title.map { "# " + $0 } + page.body
            }
            if !lines.isEmpty { blocks.append(lines.joined(separator: "\n")) }
        }
        return blocks.joined(separator: "\n\n") + "\n"
    }

    /// Chữ tiêu đề và thân của một trang (mỗi dòng bỏ khoảng trắng đầu cuối, bỏ dòng trống).
    public static func page(of slide: Slide) -> Page {
        let titleText = slide.contentTitleIndex.flatMap { slide.textValue(at: $0) } ?? ""
        let bodyText = slide.contentBodyIndex.flatMap { slide.textValue(at: $0) } ?? ""
        return Page(title: LyricsText.cleanLines(titleText), body: LyricsText.cleanLines(bodyText))
    }

    /// Ghi tên đoạn khi bộ có nhiều đoạn, hoặc đoạn duy nhất có tên tự đặt.
    static func showsNames(_ presentation: Presentation) -> Bool {
        guard presentation.groups.count == 1, let group = presentation.groups.first else {
            return presentation.groups.count > 1
        }
        return !(group.label.kind == .custom && (group.label.custom ?? "").trimmingSpaces().isEmpty)
    }

    // MARK: - Khớp

    /// Phân tích `text` rồi khớp vào `presentation`. Chữ không đổi gì so với ``render(_:)`` thì trả đúng
    /// `presentation`, để trình soạn không tạo bước hoàn tác thừa.
    ///
    /// - Đoạn khớp theo tên (không dấu), đoạn không tên khớp đoạn đầu chưa dùng; trang có chữ khớp theo vị trí.
    /// - Trang khớp giữ mã, nền, ảnh, ghi chú; chỉ đổi chữ tiêu đề và thân. Trang mới theo bố cục trang đầu của đoạn
    ///   (đoạn mới: `defaultSlide`), chữ trống. Trang có chữ không còn trong chữ thì bị xoá; trang chỉ có ảnh, video
    ///   giữ nguyên. Đoạn không còn trong chữ bị xoá khỏi bộ và mọi thứ tự hát.
    public static func merge(_ text: String, into presentation: Presentation, defaultSlide: Slide? = nil)
        -> Presentation
    {
        let sections = parse(text)
        var result = presentation
        var used = Set<Int>()
        var groups: [SlideGroup] = []
        for section in sections {
            let match = matchGroup(section, in: presentation.groups, used: used)
            if let match {
                used.insert(match)
                groups.append(mergeGroup(presentation.groups[match], pages: section.pages))
            } else {
                let label = GroupLabel(kind: .custom, custom: section.name)
                let pages = section.pages.isEmpty ? [Page()] : section.pages
                let template = defaultSlide ?? presentation.groups.first?.slides.first(where: { $0.hasTextElement })
                groups.append(SlideGroup(label: label, slides: pages.map { newSlide($0, like: template) }))
            }
        }
        if groups != result.groups { result.groups = groups }
        let kept = Set(groups.map(\.id))
        let added = groups.map(\.id).filter { id in !presentation.groups.contains { $0.id == id } }
        for index in result.arrangements.indices {
            var ids = result.arrangements[index].groupIDs.filter { kept.contains($0) }
            if index == result.defaultArrangementIndex { ids += added }
            if ids != result.arrangements[index].groupIDs { result.arrangements[index].groupIDs = ids }
        }
        return result
    }

    static func matchGroup(_ section: Section, in groups: [SlideGroup], used: Set<Int>) -> Int? {
        let free = groups.indices.filter { !used.contains($0) }
        guard let name = section.name else {
            return free.first { index in
                let label = groups[index].label
                return label.kind == .custom && (label.custom ?? "").trimmingSpaces().isEmpty
            } ?? free.first
        }
        let folded = VietText.fold(name)
        return free.first { VietText.fold(LyricsText.labelName(groups[$0].label)) == folded }
    }

    /// Trang của đoạn ứng với các trang trong chữ, theo vị trí. Đoạn chưa có chữ nào (bộ mới): trang có phần tử chữ
    /// đầu tiên, để được điền trước khi tạo trang mới.
    static func writtenSlides(of group: SlideGroup) -> [Int] {
        let written = group.slides.indices.filter { !page(of: group.slides[$0]).isEmpty }
        if !written.isEmpty { return written }
        return Array(group.slides.indices.filter { group.slides[$0].hasTextElement }.prefix(1))
    }

    private static func mergeGroup(_ group: SlideGroup, pages: [Page]) -> SlideGroup {
        var slides = group.slides
        let candidates = writtenSlides(of: group)
        let pages = pages.isEmpty && !candidates.isEmpty ? [Page()] : pages
        for (position, index) in candidates.enumerated() where position < pages.count {
            apply(pages[position], to: &slides[index])
        }
        let template = group.slides.first(where: { $0.hasTextElement })
        if pages.count > candidates.count {
            let insertAt = (candidates.last.map { $0 + 1 }) ?? slides.count
            let extra = pages[candidates.count...].map { newSlide($0, like: template) }
            slides.insert(contentsOf: extra, at: insertAt)
        } else if candidates.count > pages.count {
            let removed = Set(candidates[pages.count...].map { slides[$0].id })
            slides.removeAll { removed.contains($0.id) }
        }
        var merged = group
        if merged.slides != slides { merged.slides = slides }
        return merged
    }

    /// Trang mới theo bố cục `template` (mã mới, chữ trống), rồi điền `page`.
    static func newSlide(_ page: Page, like template: Slide?) -> Slide {
        var slide: Slide
        if let template {
            slide = template.copyWithNewIDs()
            slide.label = nil
            slide.notes = ""
            slide.enabled = true
            for index in slide.elements.indices {
                if case .text(var text) = slide.elements[index], !text.text.isEmpty {
                    text.text = ""
                    slide.elements[index] = .text(text)
                }
            }
        } else {
            slide = Slide(elements: [])
        }
        apply(page, to: &slide)
        if !slide.hasTextElement { slide.elements.append(.text(TextElement(slot: .body, text: ""))) }
        return slide
    }

    /// Đặt chữ tiêu đề và thân; chỉ ghi khi khác, thêm phần tử ô mẫu khi cần.
    static func apply(_ page: Page, to slide: inout Slide) {
        let title = page.title.joined(separator: "\n")
        let body = page.body.joined(separator: "\n")
        if let index = slide.contentTitleIndex {
            slide.setTextValue(title, at: index)
        } else if !title.isEmpty {
            slide.elements.append(.text(TextElement(slot: .title, text: title)))
        }
        if let index = slide.contentBodyIndex {
            slide.setTextValue(body, at: index)
        } else if !body.isEmpty {
            slide.elements.append(.text(TextElement(slot: .body, text: body)))
        }
    }
}

extension Slide {
    /// Phần tử chữ ở ô `title`.
    var contentTitleIndex: Int? {
        elements.firstIndex { element in
            if case .text(let text) = element { return text.slot == .title }
            return false
        }
    }

    /// Phần tử thân của bộ Nội dung: ô `body`, không có thì phần tử chữ đầu tiên không ở ô `title` hay `reference`.
    var contentBodyIndex: Int? {
        var first: Int?
        for (index, element) in elements.enumerated() {
            guard case .text(let text) = element else { continue }
            if text.slot == .body { return index }
            if first == nil, text.slot == nil { first = index }
        }
        return first
    }

    var hasTextElement: Bool {
        elements.contains { if case .text = $0 { true } else { false } }
    }

    func textValue(at index: Int) -> String? {
        guard case .text(let text) = elements[index] else { return nil }
        return text.text
    }

    mutating func setTextValue(_ value: String, at index: Int) {
        guard case .text(var text) = elements[index], text.text != value else { return }
        text.text = value
        elements[index] = .text(text)
    }
}
