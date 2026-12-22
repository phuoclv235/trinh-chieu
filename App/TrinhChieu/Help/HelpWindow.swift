import AppKit
import SwiftUI

/// Trạng thái của cửa sổ Hướng dẫn (T1.11b, Phuoc chọn A 2026-12-22, mẫu `design/help-window.html`): bộ bài, bài
/// đang đọc, ô tìm, lịch sử để lùi. Một bản cho cả app để menu Trợ giúp của macOS mở đúng bài.
@MainActor @Observable final class HelpCenter {
    static let shared = HelpCenter()

    private(set) var book: HelpBook?
    var selectedID = HelpBook.groups.first?.ids.first ?? ""
    var query = ""
    private(set) var history: [String] = []
    /// Mục `##` cần cuộn tới sau khi mở bài từ kết quả tìm.
    var pendingHeading: String?

    /// Lấy từ cửa sổ chính (`HelpWindowOpener`) để menu Trợ giúp của macOS (AppKit) mở được cửa sổ SwiftUI.
    @ObservationIgnored var openWindow: OpenWindowAction?
    @ObservationIgnored private var loading = false
    @ObservationIgnored private var menuSearch: HelpMenuSearch?

    /// Đọc các bài ở nền rồi đăng ký với ô Tìm của menu Trợ giúp. Gọi nhiều lần chỉ đọc một lần.
    func load() {
        guard book == nil, !loading else { return }
        loading = true
        Task {
            let loaded = await Task.detached(priority: .utility) { HelpBook.load() }.value
            book = loaded
            let search = HelpMenuSearch(book: loaded)
            menuSearch = search
            NSApp.registerUserInterfaceItemSearchHandler(search)
        }
    }

    /// Mở bài (từ danh sách, "Xem thêm", menu Trợ giúp). Bài đang đọc vào lịch sử để nút lùi trở lại.
    func open(_ id: String, heading: String? = nil) {
        if id != selectedID {
            history.append(selectedID)
            if history.count > 50 { history.removeFirst() }
        }
        selectedID = id
        pendingHeading = heading
    }

    func back() {
        guard let previous = history.popLast() else { return }
        selectedID = previous
        pendingHeading = nil
    }

    /// Mở cửa sổ Hướng dẫn ở bài `id` (hoặc bài đang đọc).
    func show(_ id: String? = nil, heading: String? = nil) {
        load()
        if let id { open(id, heading: heading) }
        openWindow?(id: HelpWindow.windowID)
        NSApp.activate()
    }
}

/// Cửa sổ Hướng dẫn sử dụng: thanh bên (tìm, bài theo nhóm) và khung đọc. Đọc từ tệp Markdown đi kèm app, không mạng.
struct HelpWindow: View {
    static let windowID = "help"
    static let sidebarWidth: CGFloat = 272

    @State private var center = HelpCenter.shared
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: Self.sidebarWidth)
            Rectangle().fill(Palette.line).frame(width: 1)
            reader
        }
        .frame(minWidth: 820, idealWidth: 1100, minHeight: 520, idealHeight: 760)
        .background(Palette.bgPanel)
        .tint(Palette.accent)
        .navigationTitle(Text(verbatim: "Hướng dẫn sử dụng"))
        .onAppear { center.load() }
    }

    // MARK: - Thanh bên

    private var sidebar: some View {
        VStack(spacing: 0) {
            SearchField(text: $center.query, prompt: "Tìm trong hướng dẫn", isFocused: $searchFocused)
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let book = center.book {
                        if center.query.trimmingCharacters(in: .whitespaces).isEmpty {
                            articleList(book)
                        } else {
                            hitList(book)
                        }
                    } else {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 24)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            Rectangle().fill(Palette.line).frame(height: 1)
            Text(verbatim: "Hướng dẫn đi kèm app, đọc được khi không có mạng.")
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .background(Palette.bgPanel)
        .onSubmit {
            // Enter trong ô Tìm: mở kết quả đầu tiên.
            if let first = center.book?.search(center.query).first {
                center.open(first.articleID, heading: first.heading)
            }
        }
    }

    @ViewBuilder private func articleList(_ book: HelpBook) -> some View {
        ForEach(HelpBook.groups, id: \.title) { group in
            let articles = group.ids.compactMap { book.article($0) }
            if !articles.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    groupTitle(group.title)
                    ForEach(articles) { article in
                        row(
                            number: book.position(of: article.id)?.number, title: article.title,
                            detail: Text(verbatim: HelpText.plain(article.lede)),
                            selected: article.id == center.selectedID
                        ) { center.open(article.id) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func hitList(_ book: HelpBook) -> some View {
        let hits = book.search(center.query)
        if hits.isEmpty {
            Text(verbatim: "Không có bài nào khớp “\(center.query)”.")
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .padding(8)
        }
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(hits.enumerated()), id: \.offset) { _, hit in
                if let article = book.article(hit.articleID) {
                    row(
                        number: book.position(of: article.id)?.number,
                        title: hit.heading.map { "\(article.title) › \($0)" } ?? article.title,
                        detail: Self.snippetText(hit),
                        selected: article.id == center.selectedID && hit.heading == center.pendingHeading
                    ) { center.open(article.id, heading: hit.heading) }
                }
            }
        }
    }

    private func groupTitle(_ title: String) -> some View {
        Text(verbatim: title)
            .font(Typography.caption.weight(.semibold))
            .foregroundStyle(Palette.text3)
            .padding(.horizontal, 8)
            .padding(.bottom, 2)
    }

    private func row(number: Int?, title: String, detail: Text, selected: Bool, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: number.map { String($0) } ?? "")
                    .font(Typography.numberSmall)
                    .foregroundStyle(selected ? Palette.accent : Palette.text3)
                    .frame(width: 16, alignment: .trailing)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(Typography.body)
                        .foregroundStyle(selected ? Palette.text : Palette.text2)
                    detail
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius).fill(selected ? Palette.bgPressed : Color.clear)
            )
            .overlay(alignment: .leading) {
                if selected { Capsule().fill(Palette.accent).frame(width: 2).padding(.vertical, 8) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Đoạn trích với chữ khớp được tô.
    private static func snippetText(_ hit: HelpBook.Hit) -> Text {
        var text = AttributedString(hit.snippet)
        let characters = text.characters
        if hit.match.upperBound <= characters.count {
            let lower = characters.index(characters.startIndex, offsetBy: hit.match.lowerBound)
            let upper = characters.index(characters.startIndex, offsetBy: hit.match.upperBound)
            text[lower..<upper].foregroundColor = Palette.text
            text[lower..<upper].backgroundColor = Palette.accentSoft
        }
        return Text(text)
    }

    // MARK: - Khung đọc

    private var reader: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    center.back()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .disabled(center.history.isEmpty)
                .help(Text(verbatim: "Về bài vừa đọc"))
                .accessibilityLabel(Text(verbatim: "Lùi"))
                Spacer()
                Text(verbatim: "Đi kèm bản app đang dùng")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            Rectangle().fill(Palette.line).frame(height: 1)
            if let book = center.book, let article = book.article(center.selectedID) {
                HelpArticleView(
                    article: article, book: book, query: center.query, scrollTo: center.pendingHeading
                ) { id in center.open(id) }
                .id(article.id)
            } else if center.book != nil {
                Text(verbatim: "Không đọc được bài này. Bạn chọn bài khác ở thanh bên.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.text3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
            }
        }
        .background(Palette.bgWindow)
    }
}

/// Một bài: nhóm và số, tiêu đề, câu tóm tắt, các mục, "Xem thêm".
private struct HelpArticleView: View {
    let article: HelpArticle
    let book: HelpBook
    let query: String
    let scrollTo: String?
    let onOpen: (String) -> Void

    /// Cột đọc 60 đến 75 ký tự.
    private static let columnWidth: CGFloat = 640

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let position = book.position(of: article.id) {
                        Text(verbatim: "\(position.group) · Bài \(position.number)")
                            .font(Typography.caption.weight(.semibold))
                            .foregroundStyle(Palette.accent)
                    }
                    Text(verbatim: article.title)
                        .font(Typography.sourceTitle)
                        .foregroundStyle(Palette.text)
                    if !article.lede.isEmpty {
                        HelpInline.text(article.lede, query: query)
                            .font(.system(size: 15))
                            .foregroundStyle(Palette.text2)
                            .lineSpacing(3)
                    }
                    ForEach(Array(article.blocks.enumerated()), id: \.offset) { _, block in
                        blockView(block)
                    }
                    if !article.seeAlso.isEmpty { seeAlso }
                }
                .textSelection(.enabled)
                .frame(maxWidth: Self.columnWidth, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.vertical, 28)
                .frame(maxWidth: .infinity)
            }
            .onAppear {
                guard let scrollTo else { return }
                // Đợi một nhịp cho bố cục xong rồi mới cuộn.
                DispatchQueue.main.async { proxy.scrollTo(scrollTo, anchor: .top) }
            }
            .onChange(of: scrollTo) { _, heading in
                guard let heading else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(heading, anchor: .top) }
            }
        }
    }

    @ViewBuilder private func blockView(_ block: HelpBlock) -> some View {
        switch block {
        case .heading(let text, let level):
            HelpInline.text(text, query: query)
                .font(level == 2 ? Typography.blockTitle.weight(.bold) : Typography.bodyStrong)
                .foregroundStyle(Palette.text)
                .padding(.top, level == 2 ? 14 : 6)
                .id(text)
        case .paragraph(let text):
            HelpInline.text(text, query: query)
                .font(.system(size: 14))
                .foregroundStyle(Palette.text2)
                .lineSpacing(3)
        case .steps(let items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: "\(index + 1)")
                            .font(Typography.numberSmall.weight(.semibold))
                            .foregroundStyle(Palette.text2)
                            .frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(Palette.lineStrong, lineWidth: 1))
                        HelpInline.text(item, query: query)
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.text2)
                            .lineSpacing(3)
                    }
                }
            }
        case .bullets(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: "•").foregroundStyle(Palette.text3).frame(width: 20)
                        HelpInline.text(item, query: query)
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.text2)
                            .lineSpacing(3)
                    }
                }
            }
        case .table(let rows):
            table(rows)
        }
    }

    private func table(_ rows: [[String]]) -> some View {
        let columns = rows.map(\.count).max() ?? 0
        return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { column in
                        HelpInline.text(column < row.count ? row[column] : "", query: query)
                            .font(index == 0 ? Typography.caption.weight(.semibold) : .system(size: 13))
                            .foregroundStyle(index == 0 ? Palette.text3 : Palette.text2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 7)
                    }
                }
                Rectangle().fill(Palette.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
            }
        }
        .padding(.top, 2)
    }

    private var seeAlso: some View {
        HStack(spacing: 6) {
            Text(verbatim: "Xem thêm:")
                .foregroundStyle(Palette.text3)
            ForEach(Array(article.seeAlso.enumerated()), id: \.offset) { index, title in
                if index > 0 { Text(verbatim: "·").foregroundStyle(Palette.text3) }
                if let target = book.article(titled: title) {
                    Button(title) { onOpen(target.id) }
                        .buttonStyle(.link)
                        .foregroundStyle(Palette.accent)
                } else {
                    Text(verbatim: title).foregroundStyle(Palette.text2)
                }
            }
        }
        .font(.system(size: 13))
        .padding(.top, 18)
    }
}

/// Dựng chữ nội dòng của bài: `**tên nút**` hiện như nút (đậm, nền nhạt), phím tắt (⌘K, ⇧F3, F1) chữ đều cột trên nền
/// phím, chữ khớp ô Tìm được tô.
enum HelpInline {
    static func text(_ markdown: String, query: String) -> Text {
        // Regex không Sendable nên dựng tại chỗ, không để ở biến tĩnh.
        let shortcut = /[⌃⌥⇧⌘]+[^\s,.;:)·]+|\bF(?:1[0-2]|[1-9])\b|[↩⌫→←↑↓]/
        var text =
            (try? AttributedString(
                markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(markdown)
        for run in text.runs {
            guard let intent = run.inlinePresentationIntent else { continue }
            if intent.contains(.stronglyEmphasized) {
                text[run.range].foregroundColor = Palette.text
                text[run.range].backgroundColor = Palette.bgPressed
                text[run.range].font = .system(size: 13.5, weight: .semibold)
            } else if intent.contains(.code) {
                text[run.range].font = Typography.number
                text[run.range].backgroundColor = Palette.bgRaised
            }
        }
        let plain = String(text.characters)
        for match in plain.matches(of: shortcut) {
            mark(&text, plain: plain, range: match.range) { slice in
                slice.font = Typography.number.weight(.semibold)
                slice.foregroundColor = Palette.text
                slice.backgroundColor = Palette.bgRaised
            }
        }
        let needle = HelpText.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        if !needle.isEmpty {
            let folded = HelpText.fold(plain)
            var searchStart = folded.startIndex
            while let found = folded.range(of: needle, range: searchStart..<folded.endIndex) {
                // `fold` giữ số ký tự nên vị trí trong chữ gấp trùng chữ gốc.
                let lower = folded.distance(from: folded.startIndex, to: found.lowerBound)
                let upper = folded.distance(from: folded.startIndex, to: found.upperBound)
                let start = plain.index(plain.startIndex, offsetBy: lower)
                let end = plain.index(plain.startIndex, offsetBy: upper)
                mark(&text, plain: plain, range: start..<end) { slice in
                    slice.backgroundColor = Palette.accentSoft
                    slice.foregroundColor = Palette.text
                }
                searchStart = found.upperBound
            }
        }
        return Text(text)
    }

    /// Áp kiểu lên đoạn `range` của chuỗi `plain` (cùng ký tự với `text`).
    private static func mark(
        _ text: inout AttributedString, plain: String, range: Range<String.Index>,
        _ apply: (inout AttributedSubstring) -> Void
    ) {
        let lower = plain.distance(from: plain.startIndex, to: range.lowerBound)
        let upper = plain.distance(from: plain.startIndex, to: range.upperBound)
        let characters = text.characters
        guard upper <= characters.count else { return }
        let start = characters.index(characters.startIndex, offsetBy: lower)
        let end = characters.index(characters.startIndex, offsetBy: upper)
        var slice = text[start..<end]
        apply(&slice)
        text.replaceSubrange(start..<end, with: slice)
    }
}

/// Lấy `openWindow` từ cửa sổ chính cho `HelpCenter` (menu Trợ giúp của macOS gọi từ AppKit) và đọc trước bộ bài để ô
/// Tìm của menu Trợ giúp có kết quả ngay.
struct HelpWindowOpener: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onAppear {
                HelpCenter.shared.openWindow = openWindow
                HelpCenter.shared.load()
            }
    }
}

/// Mục "Hướng dẫn sử dụng" (⌘?) thay mục trợ giúp mặc định của macOS.
struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button {
                HelpCenter.shared.load()
                openWindow(id: HelpWindow.windowID)
            } label: {
                Text(verbatim: "Hướng dẫn sử dụng")
            }
            .keyboardShortcut("?", modifiers: .command)
        }
    }
}

/// Ô Tìm của menu Trợ giúp macOS ra cả bài hướng dẫn: gõ "màn đen" là thấy "Khi có sự cố › …".
@MainActor final class HelpMenuSearch: NSObject {
    private let book: HelpBook

    init(book: HelpBook) {
        self.book = book
    }

    /// Một kết quả trong menu: bài và mục.
    final class Item: NSObject {
        let articleID: String
        let heading: String?
        let title: String

        init(articleID: String, heading: String?, title: String) {
            self.articleID = articleID
            self.heading = heading
            self.title = title
        }
    }
}

extension HelpMenuSearch: @preconcurrency NSUserInterfaceItemSearching {
    func searchForItems(
        withSearch searchString: String, resultLimit: Int,
        matchedItemHandler handleMatchedItems: @escaping ([Any]) -> Void
    ) {
        var seen = Set<String>()
        let items: [Item] = book.search(searchString, limit: max(resultLimit, 1) * 2).compactMap { hit in
            guard let article = book.article(hit.articleID) else { return nil }
            let title = hit.heading.map { "\(article.title) › \($0)" } ?? article.title
            guard seen.insert(title).inserted else { return nil }
            return Item(articleID: hit.articleID, heading: hit.heading, title: title)
        }
        handleMatchedItems(Array(items.prefix(resultLimit)))
    }

    func localizedTitles(forItem item: Any) -> [String] {
        guard let item = item as? Item else { return [] }
        return [item.title]
    }

    func performAction(forItem item: Any) {
        guard let item = item as? Item else { return }
        HelpCenter.shared.query = ""
        HelpCenter.shared.show(item.articleID, heading: item.heading)
    }
}
