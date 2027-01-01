import Foundation

/// Một khối của bài hướng dẫn, đọc từ Markdown rút gọn theo `docs/guide-rules.md`.
enum HelpBlock: Equatable, Sendable {
    /// `##` (cấp 2) hoặc `###` (cấp 3).
    case heading(String, level: Int)
    case paragraph(String)
    /// Dòng `1. …`: mỗi bước một câu.
    case steps([String])
    /// Dòng `- …`.
    case bullets([String])
    /// Bảng `| … |`: hàng đầu là tiêu đề, dòng kẻ `---` bị bỏ.
    case table([[String]])
}

/// Một bài hướng dẫn (T1.11b). Chữ trong khối giữ cú pháp Markdown nội dòng (`**nút**`, `` `mã` ``) để giao diện dựng.
struct HelpArticle: Identifiable, Equatable, Sendable {
    /// Tên tệp không đuôi: `khi-co-su-co`.
    let id: String
    let title: String
    /// Câu tóm tắt (dòng thứ hai của tệp).
    let lede: String
    let blocks: [HelpBlock]
    /// Tên các bài ở dòng `Xem thêm:` (bản tiếng Anh: `See also:`) cuối bài, đúng thứ tự.
    let seeAlso: [String]

    /// Đọc một tệp. Tệp không có dòng `# Tiêu đề` thì lấy tên tệp làm tiêu đề, không bỏ bài.
    static func parse(id: String, markdown: String) -> HelpArticle {
        var title = id
        var lede = ""
        var blocks: [HelpBlock] = []
        var seeAlso: [String] = []
        var paragraph: [String] = []
        var steps: [String] = []
        var bullets: [String] = []
        var table: [[String]] = []

        func flush() {
            if !paragraph.isEmpty {
                let text = paragraph.joined(separator: " ")
                if lede.isEmpty, blocks.isEmpty { lede = text } else { blocks.append(.paragraph(text)) }
                paragraph = []
            }
            if !steps.isEmpty {
                blocks.append(.steps(steps))
                steps = []
            }
            if !bullets.isEmpty {
                blocks.append(.bullets(bullets))
                bullets = []
            }
            if !table.isEmpty {
                blocks.append(.table(table))
                table = []
            }
        }

        var sawTitle = false
        for raw in markdown.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
                continue
            }
            if line.hasPrefix("# "), !sawTitle {
                flush()
                title = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                sawTitle = true
            } else if line.hasPrefix("### ") {
                flush()
                blocks.append(.heading(String(line.dropFirst(4)), level: 3))
            } else if line.hasPrefix("## ") {
                flush()
                blocks.append(.heading(String(line.dropFirst(3)), level: 2))
            } else if let prefix = Self.seeAlsoPrefixes.first(where: { line.hasPrefix($0) }) {
                flush()
                seeAlso = line.dropFirst(prefix.count)
                    .split(separator: "·")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            } else if line.hasPrefix("|") {
                if !paragraph.isEmpty || !steps.isEmpty || !bullets.isEmpty { flush() }
                let cells = Self.cells(line)
                // Dòng kẻ dưới tiêu đề bảng: chỉ có gạch, hai chấm, khoảng trắng.
                if cells.allSatisfy({ $0.allSatisfy { "-: ".contains($0) } }) { continue }
                table.append(cells)
            } else if let step = Self.stepText(line) {
                if !paragraph.isEmpty || !bullets.isEmpty || !table.isEmpty { flush() }
                steps.append(step)
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                if !paragraph.isEmpty || !steps.isEmpty || !table.isEmpty { flush() }
                bullets.append(String(line.dropFirst(2)))
            } else {
                if !steps.isEmpty || !bullets.isEmpty || !table.isEmpty { flush() }
                paragraph.append(line)
            }
        }
        flush()
        return HelpArticle(id: id, title: title, lede: lede, blocks: blocks, seeAlso: seeAlso)
    }

    /// Đầu dòng liệt kê bài liên quan: bài tiếng Việt và bài tiếng Anh (TQ.1).
    private static let seeAlsoPrefixes = [String(localized: "Xem thêm:"), "See also:"]

    /// `12. Bấm …` → `Bấm …`; dòng không phải bước thì `nil`.
    private static func stepText(_ line: String) -> String? {
        guard let dot = line.firstIndex(of: "."), dot > line.startIndex,
            line[line.startIndex..<dot].allSatisfy(\.isASCII),
            line[line.startIndex..<dot].allSatisfy(\.isNumber)
        else { return nil }
        let rest = line[line.index(after: dot)...]
        guard rest.first == " " else { return nil }
        return rest.trimmingCharacters(in: .whitespaces)
    }

    private static func cells(_ line: String) -> [String] {
        var body = Substring(line)
        if body.hasPrefix("|") { body = body.dropFirst() }
        if body.hasSuffix("|") { body = body.dropLast() }
        return body.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Các đoạn đọc được (bỏ cú pháp Markdown) theo mục `##`, để tìm và trích dẫn.
    var sections: [(heading: String?, text: String)] {
        var result: [(heading: String?, text: String)] = [(nil, HelpText.plain(lede))]
        for block in blocks {
            switch block {
            case .heading(let text, _):
                result.append((HelpText.plain(text), ""))
            case .paragraph(let text):
                result[result.count - 1].text += " " + HelpText.plain(text)
            case .steps(let items), .bullets(let items):
                result[result.count - 1].text += " " + items.map(HelpText.plain).joined(separator: " ")
            case .table(let rows):
                result[result.count - 1].text += " " + rows.flatMap { $0 }.map(HelpText.plain).joined(separator: " ")
            }
        }
        return result
    }
}

/// Bộ bài đi kèm app: thứ tự, nhóm ở thanh bên và tìm toàn văn. Không đọc mạng.
struct HelpBook: Sendable {
    struct Group: Sendable, Equatable {
        let title: String
        let ids: [String]
    }

    /// Thứ tự trên thanh bên theo mẫu `design/help-window.html` (A). Bốn bài Zoom và Màn chắn viết từ trước T1.11b
    /// được thêm vào nhóm "Zoom" và "Khi cần".
    static let groups: [Group] = [
        Group(title: String(localized: "Làm quen"), ids: ["bat-dau", "chuan-bi-buoi-nhom", "soan-bai-hat"]),
        Group(
            title: String(localized: "Trong buổi nhóm"),
            ids: ["trinh-chieu", "kinh-thanh", "chieu-video-youtube", "bang-phim-tat"]),
        Group(title: "Zoom", ids: ["phat-len-zoom", "camera-va-loi-len-zoom", "cai-zoom-de-trinh-chieu-muot"]),
        Group(
            title: String(localized: "Khi cần"),
            ids: [
                "nhap-tep", "sao-luu-va-mang-sang-may-khac", "khi-co-su-co", "doc-bang-tinh-trang",
                "khi-he-thong-dung-dot-ngot",
            ]),
    ]

    let articles: [HelpArticle]

    /// Đọc các bài từ gói ứng dụng (Xcode chép `Resources/Help/*.md` vào gốc gói hoặc thư mục `Help`). Giao diện
    /// tiếng Anh (TQ.1) đọc `<id>.en.md`; bài chưa có bản Anh thì hiện bản Việt, không bỏ bài. Bài thiếu hay đọc lỗi
    /// thì bỏ qua, các bài khác vẫn hiện. Chạy ở nền: đọc đĩa.
    static func load(from bundle: Bundle = .main, language: InterfaceLanguage = .current) -> HelpBook {
        let ids = groups.flatMap(\.ids)
        let articles = ids.compactMap { id -> HelpArticle? in
            let names = language == .english ? ["\(id).en", id] : [id]
            for name in names {
                guard
                    let url = bundle.url(forResource: name, withExtension: "md")
                        ?? bundle.url(forResource: name, withExtension: "md", subdirectory: "Help"),
                    let text = try? String(contentsOf: url, encoding: .utf8)
                else { continue }
                return HelpArticle.parse(id: id, markdown: text)
            }
            return nil
        }
        return HelpBook(articles: articles)
    }

    func article(_ id: String) -> HelpArticle? {
        articles.first { $0.id == id }
    }

    /// Bài có tiêu đề này (dòng `Xem thêm:` trỏ bằng tên bài).
    func article(titled title: String) -> HelpArticle? {
        let key = HelpText.fold(title)
        return articles.first { HelpText.fold($0.title) == key }
    }

    /// Nhóm và số thứ tự hiển thị (đếm từ 1 theo thanh bên).
    func position(of id: String) -> (group: String, number: Int)? {
        var number = 0
        for group in Self.groups {
            for item in group.ids where article(item) != nil {
                number += 1
                if item == id { return (group.title, number) }
            }
        }
        return nil
    }

    struct Hit: Sendable, Equatable {
        let articleID: String
        /// Mục `##` chứa chữ khớp; `nil` khi khớp ở tiêu đề hay câu tóm tắt.
        let heading: String?
        /// Đoạn trích quanh chữ khớp (chữ thường, không Markdown).
        let snippet: String
        /// Vị trí chữ khớp trong `snippet` (theo ký tự).
        let match: Range<Int>
    }

    /// Tìm toàn văn, không phân biệt dấu và hoa thường ("man den" khớp "màn đen"). Mỗi bài trả tối đa một kết quả
    /// cho mỗi mục; bài khớp ở tiêu đề đứng trước.
    func search(_ query: String, limit: Int = 20) -> [Hit] {
        let needle = HelpText.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty else { return [] }
        var titled: [Hit] = []
        var others: [Hit] = []
        for article in articles {
            let titleFold = HelpText.fold(article.title)
            if let range = titleFold.range(of: needle) {
                titled.append(Self.hit(article.id, nil, article.title, folded: titleFold, range: range))
            }
            for section in article.sections {
                let text = section.text.trimmingCharacters(in: .whitespaces)
                let folded = HelpText.fold(text)
                if let range = folded.range(of: needle) {
                    others.append(Self.hit(article.id, section.heading, text, folded: folded, range: range))
                } else if let heading = section.heading {
                    let foldedHeading = HelpText.fold(heading)
                    if let range = foldedHeading.range(of: needle) {
                        others.append(Self.hit(article.id, heading, heading, folded: foldedHeading, range: range))
                    }
                }
            }
        }
        return Array((titled + others).prefix(limit))
    }

    /// `fold` giữ nguyên số ký tự (mỗi ký tự đổi thành đúng một ký tự), nên vị trí trong chữ đã gấp dùng được cho chữ
    /// gốc.
    private static func hit(
        _ id: String, _ heading: String?, _ text: String, folded: String, range: Range<String.Index>
    ) -> Hit {
        let start = folded.distance(from: folded.startIndex, to: range.lowerBound)
        let length = folded.distance(from: range.lowerBound, to: range.upperBound)
        let characters = Array(text)
        let from = max(0, start - 40)
        let to = min(characters.count, start + length + 60)
        var snippet = String(characters[from..<to])
        var offset = start - from
        if from > 0 {
            snippet = "…" + snippet
            offset += 1
        }
        if to < characters.count { snippet += "…" }
        return Hit(articleID: id, heading: heading, snippet: snippet, match: offset..<(offset + length))
    }
}

/// Chữ của bài: bỏ cú pháp Markdown, gấp dấu để tìm.
enum HelpText {
    /// Bỏ `**`, `` ` ``, `*` nhấn; giữ chữ.
    static func plain(_ markdown: String) -> String {
        markdown.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
    }

    /// Chữ thường không dấu, mỗi ký tự ra đúng một ký tự (`đ` → `d`), để vị trí khớp trùng chữ gốc.
    static func fold(_ text: String) -> String {
        String(
            text.map { character -> Character in
                let lowered = String(character).lowercased()
                if lowered == "đ" { return "d" }
                let stripped = lowered.folding(options: [.diacriticInsensitive], locale: nil)
                return stripped.count == 1 ? Character(stripped) : character
            })
    }
}
