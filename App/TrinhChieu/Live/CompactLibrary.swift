import CoreModel
import LibraryIndex
import LibraryStore
import SwiftUI

/// Tab của thư viện thu gọn.
enum LibraryTab: String, CaseIterable, Sendable {
    case songs
    /// Kệ Nội dung (T1.26): thông báo, bài giảng, trình bày, nhóm theo tuần.
    case content
    case scripture
    case media
    case themes

    var title: LocalizedStringKey {
        switch self {
        case .songs: return "Songs"
        case .content: return "Nội dung"
        case .scripture: return "Bible"
        case .media: return "Media"
        case .themes: return "Themes"
        }
    }

    /// Biểu tượng thể loại trên tab (T1.25 mục 5 điểm 1).
    var symbol: String {
        switch self {
        case .songs: return "music.note"
        case .content: return "display"
        case .scripture: return "book.closed"
        case .media: return "photo.on.rectangle"
        case .themes: return "paintpalette"
        }
    }
}

/// Hàng lọc nhanh của tab Bài hát (T1.25 mục 5 điểm 4).
enum LibraryFilter: String, CaseIterable, Sendable {
    case all
    case today
    case recent
    case hymns
    case worship

    var title: String {
        switch self {
        case .all: return String(localized: "Tất cả")
        case .today: return String(localized: "Hôm nay")
        case .recent: return String(localized: "Gần đây")
        case .hymns: return String(localized: "Thánh ca")
        case .worship: return String(localized: "Tôn vinh")
        }
    }

    /// "Gần đây": bài sửa trong 30 ngày, mới nhất trước, tối đa 40 bài.
    static let recentDays = 30
    static let recentLimit = 40

    /// Lọc dòng bài hát. `today` là các bài có trong chương trình đang mở.
    static func apply(_ filter: LibraryFilter, to rows: [LibraryRow], today: Set<UUID>, now: Date) -> [LibraryRow] {
        switch filter {
        case .all:
            return rows
        case .today:
            return rows.filter { $0.presentationID.map(today.contains) ?? false }
        case .recent:
            let since = now.addingTimeInterval(-Double(recentDays) * 86_400)
            return Array(
                rows.filter { ($0.modifiedAt ?? .distantPast) >= since }
                    .sorted { ($0.modifiedAt ?? .distantPast) > ($1.modifiedAt ?? .distantPast) }
                    .prefix(recentLimit))
        case .hymns:
            return rows.filter { $0.category == .hymn }
        case .worship:
            return rows.filter { $0.category == .worship }
        }
    }
}

/// Thể loại bài hát: Thánh ca (có số hoặc tên tập thánh ca, hay gắn thẻ "Thánh ca") hoặc Tôn vinh (bài hát còn lại,
/// hay gắn thẻ "Tôn vinh"). Bộ trình chiếu thường không thuộc loại nào.
enum SongCategory: String, Sendable {
    case hymn
    case worship

    static func of(_ presentation: Presentation) -> SongCategory? {
        let tags = presentation.tags.map {
            $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        if tags.contains("ton vinh") { return .worship }
        if tags.contains("thanh ca") { return .hymn }
        guard presentation.kind == .song else { return nil }
        let number = presentation.song?.number?.trimmingCharacters(in: .whitespaces) ?? ""
        let hymnal = presentation.song?.hymnal?.trimmingCharacters(in: .whitespaces) ?? ""
        return number.isEmpty && hymnal.isEmpty ? .worship : .hymn
    }

    var label: String {
        switch self {
        case .hymn: return String(localized: "Thánh ca")
        case .worship: return String(localized: "Tôn vinh")
        }
    }
}

/// Chấm trạng thái ở dòng thư viện: xám là có trong chương trình hôm nay, cam là đang lên màn.
enum LibraryRowStatus: Sendable {
    case none
    case today
    case live
}

extension Notification.Name {
    /// Phím `/` ở chế độ Trực tiếp: đưa con trỏ vào ô tìm của Thư viện.
    static let focusLibrarySearch = Notification.Name("TrinhChieu.focusLibrarySearch")
}

/// Một dòng trong thư viện thu gọn.
struct LibraryRow: Identifiable, Equatable, Sendable {
    let id: String
    /// Cột trái: số thánh ca (bài hát) hoặc tên biểu tượng SF Symbols (media, mẫu).
    let leading: Leading
    let title: String
    let subtitle: String
    /// Nguồn xem được ở lưới giữa; `nil` với mẫu trình bày.
    let source: LiveSource?
    /// Loại ở mép phải dòng một tầng ("Thánh ca", "Video"); rỗng thì lấy `subtitle`.
    var kindLabel = ""
    /// Câu đầu, hiện khi dòng đang chọn nở thành hai tầng.
    var detail: String?
    var category: SongCategory?
    var modifiedAt: Date?

    var presentationID: UUID? {
        if case .presentation(let id, _)? = source { return id }
        return nil
    }

    enum Leading: Equatable, Sendable {
        case number(String)
        case symbol(String)
    }
}

/// Thư viện thu gọn ở cột trái dưới (mẫu `design/live.html`, `.lib-body`): tab, ô tìm không dấu, danh sách.
/// Bấm một lần: xem lưới trang ở giữa (chưa lên màn). Bấm đúp: thêm vào cuối chương trình.
struct CompactLibrary: View {
    /// Khung Media đang hiện cạnh lưới trang: bỏ tab Media (một thứ một chỗ, T1.17 mục 3 điểm 11).
    var hidesMedia = false
    /// Ô tìm của Thư viện nhận `⌘F`: chỉ khi khung Media (nơi có ô Tìm mọi thứ, T1.25 PR 5) không hiện. Phím `/` luôn
    /// đưa con trỏ vào ô này.
    var ownsFindShortcut = true
    /// Nút gập ở cuối hàng tab (`⌥⌘B`): khung Chương trình cao trọn cột trái. `nil` thì không có nút.
    var onFold: (() -> Void)?
    /// Bấm đúp một dòng: thêm vào chương trình đang mở.
    var onAdd: ((LibraryRow) -> Void)?
    @Environment(AppEnvironment.self) private var environment
    @Environment(InterpretationController.self) private var interpretation
    @SceneStorage("live.libraryTab") private var tabRaw = LibraryTab.songs.rawValue
    @SceneStorage("live.libraryFilter") private var filterRaw = LibraryFilter.all.rawValue
    @State private var query = ""
    @State private var rows: [LibraryRow] = []
    /// Tab Nội dung khi không tìm: các nhóm theo tuần.
    @State private var contentGroups: [ContentShelfGroup] = []
    /// Hộp "Dọn…" nội dung cũ đang mở.
    @State private var cleaning: [UUID]?
    /// Hộp "Đổi tên…" đang mở.
    @State private var renaming: LibraryRenaming?
    /// Hộp xác nhận "Xoá vào thùng rác" đang mở.
    @State private var trashing: LibraryRenaming?
    @State private var isSearching = false
    @State private var isLoaded = false
    @FocusState private var searchFocused: Bool

    private var tab: LibraryTab {
        let stored = LibraryTab(rawValue: tabRaw) ?? .songs
        return hidesMedia && stored == .media ? .songs : stored
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                LibraryTabs(
                    selection: Binding(get: { tab }, set: { tabRaw = $0.rawValue }),
                    tabs: LibraryTab.allCases.filter { !(hidesMedia && $0 == .media) },
                    dotted: suggestionDot)
                if let onFold {
                    LibraryFoldButton(action: onFold)
                }
            }
            LibraryTitleRow(count: countText)
            if tab == .scripture {
                ScripturePanel()
            } else {
                SearchField(
                    text: $query, prompt: "Search without accents", isFocused: $searchFocused,
                    shortcut: ownsFindShortcut, tint: Palette.sourceLibrary
                )
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, tab == .songs ? 6 : 8)
                if tab == .songs {
                    LibraryFilterBar(selection: Binding(get: { filter }, set: { filterRaw = $0.rawValue }))
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                }
                list
            }
        }
        .task(
            id: Reload(tab: tab, query: query, filter: filter, today: todayIDs, revision: environment.contentRevision)
        ) {
            await reload()
        }
        .sheet(isPresented: Binding(get: { cleaning != nil }, set: { if !$0 { cleaning = nil } })) {
            ContentCleanupSheet(ids: cleaning ?? []) { cleaning = nil }
        }
        .libraryRowActions(renaming: $renaming, trashing: $trashing)
        .onReceive(NotificationCenter.default.publisher(for: .focusLibrarySearch)) { _ in
            if tab == .scripture { tabRaw = LibraryTab.songs.rawValue }
            searchFocused = true
        }
        .background {
            // ⌥G (TA.1): mở gợi ý câu mới nhất trong tab Kinh Thánh; bấm lần nữa để lên màn.
            Button {
                if interpretation.suggestions.cards.first != nil { tabRaw = LibraryTab.scripture.rawValue }
                interpretation.suggestions.quickPick(environment: environment)
            } label: {
                EmptyView()
            }
            .keyboardShortcut("g", modifiers: .option)
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    /// Số ở dòng tên "THƯ VIỆN · …": số dòng đang hiện của tab, "kết quả" khi đang tìm; tab Kinh Thánh không có.
    private var countText: String? {
        guard isLoaded, tab != .scripture else { return nil }
        let count = tab == .content && queryIsBlank ? contentGroups.reduce(0) { $0 + $1.entries.count } : rows.count
        let number = count.formatted()
        if !queryIsBlank { return UIText.s("%@ kết quả", number) }
        switch tab {
        case .songs: return UIText.s("%@ bài", number)
        case .content: return UIText.s("%@ mục", number)
        case .media: return UIText.s("%@ tệp", number)
        case .themes: return UIText.s("%@ mẫu", number)
        case .scripture: return nil
        }
    }

    private var filter: LibraryFilter {
        LibraryFilter(rawValue: filterRaw) ?? .all
    }

    /// Bài có trong chương trình đang mở (chấm xám, lọc "Hôm nay").
    private var todayIDs: Set<UUID> {
        guard let plan = environment.activePlan else { return [] }
        var ids = Set<UUID>()
        for item in plan.items {
            if case .presentation(let entry) = item { ids.insert(entry.presentationID) }
        }
        return ids
    }

    /// Bài đang lên màn (chấm cam), kể cả khi lên từ chương trình.
    private var liveID: UUID? {
        switch environment.show?.state.live?.source {
        case .presentation(let id, _)?:
            return id
        case .planItem(_, let itemID)?:
            guard let item = environment.activePlan?.items.first(where: { $0.id == itemID }),
                case .presentation(let entry) = item
            else { return nil }
            return entry.presentationID
        default:
            return nil
        }
    }

    private func status(of row: LibraryRow) -> LibraryRowStatus {
        guard let id = row.presentationID else { return .none }
        if id == liveID { return .live }
        return todayIDs.contains(id) ? .today : .none
    }

    /// Chấm trên nhãn tab Kinh Thánh khi có gợi ý câu mà đang ở tab khác.
    private var suggestionDot: Set<LibraryTab> {
        tab != .scripture && !interpretation.suggestions.cards.isEmpty ? [.scripture] : []
    }

    @ViewBuilder private var list: some View {
        if !isLoaded {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if isListEmpty && !isSearching {
            EmptyStateView(systemImage: emptySymbol, title: emptyTitle, message: emptyMessage)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if tab == .content, queryIsBlank {
                        ForEach(contentGroups) { group in
                            contentGroupHeader(group)
                            ForEach(group.entries) { entry in
                                rowView(EditorLibraryPane.row(for: entry, group: group.kind))
                            }
                        }
                    } else {
                        ForEach(rows) { row in rowView(row) }
                    }
                }
                .padding(.top, 2)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.automatic)
        }
    }

    private func rowView(_ row: LibraryRow) -> some View {
        LibraryRowView(row: row, isSelected: isSelected(row), status: status(of: row))
            .onTapGesture(count: 2) { onAdd?(row) }
            .simultaneousGesture(TapGesture().onEnded { select(row) })
            .libraryDrag(row)
            .libraryLookDrop(row, environment: environment)
            .contextMenu {
                if case .presentation(let id, _)? = row.source {
                    LibraryPresentationMenu(id: id, renaming: $renaming, trashing: $trashing)
                }
            }
    }

    private func contentGroupHeader(_ group: ContentShelfGroup) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: ContentKindStyle.groupTitle(group.kind, now: Date()))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
            Text(verbatim: "\(group.entries.count)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Palette.text3)
            Spacer(minLength: 0)
            if group.kind.canClean {
                Button {
                    cleaning = ContentShelf.cleanupCandidates([group])
                } label: {
                    Text("Dọn…").underline()
                }
                .buttonStyle(.hoverPlain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.text2)
                .help(Text("Xoá nội dung cũ vào thùng rác"))
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 12)
        .padding(.top, 8)
        .frame(height: 26, alignment: .bottom)
        .accessibilityAddTraits(.isHeader)
    }

    private func isSelected(_ row: LibraryRow) -> Bool {
        guard let source = row.source else { return false }
        return environment.show?.state.selected == source
    }

    private func select(_ row: LibraryRow) {
        guard let source = row.source else { return }
        environment.send(.selectItem(source))
    }

    // MARK: - Nạp danh sách

    private struct Reload: Equatable {
        let tab: LibraryTab
        let query: String
        let filter: LibraryFilter
        let today: Set<UUID>
        let revision: Int
    }

    /// Gõ đến đâu ra đến đó, trễ 120 ms để không tìm lại sau mỗi phím.
    private func reload() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let library = environment.library, tab != .scripture else {
            rows = []
            return
        }
        if trimmed.isEmpty, tab == .content {
            let items = library.presentations.values.filter { $0.kind == .generic }.map(ContentShelfItem.init)
            let plans = library.plans.values.map(ContentShelfPlan.init)
            // Hàm thuần, chạy ngoài luồng chính.
            let groups = await Task.detached(priority: .userInitiated) {
                ContentShelf.groups(items: items, plans: plans, now: Date(), calendar: .current)
            }.value
            guard !Task.isCancelled else { return }
            contentGroups = groups
            rows = []
            isSearching = false
            isLoaded = true
            return
        }
        if trimmed.isEmpty {
            rows = filtered(LibraryRows.all(tab, library: library))
            isSearching = false
            isLoaded = true
            return
        }
        isSearching = true
        do {
            try await Task.sleep(for: .milliseconds(120))
        } catch {
            return
        }
        let kinds: Set<IndexKind> = tab == .media ? [.media] : tab == .themes ? [.theme] : [.presentation]
        // Tab Bài hát và Nội dung cùng tìm trong bộ trình chiếu, lọc theo loại ở `LibraryRows.rows`.
        let hits = await library.search(trimmed, kinds: kinds)
        guard !Task.isCancelled else { return }
        rows = filtered(LibraryRows.rows(for: hits, tab: tab, library: library))
        isSearching = false
        isLoaded = true
    }

    private func filtered(_ rows: [LibraryRow]) -> [LibraryRow] {
        guard tab == .songs else { return rows }
        return LibraryFilter.apply(filter, to: rows, today: todayIDs, now: Date())
    }

    // MARK: - Trạng thái rỗng

    /// G33: chỉ có dấu cách cũng như ô tìm trống (tìm kiếm đã bỏ khoảng trắng), không hiện "No results".
    private var queryIsBlank: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isListEmpty: Bool {
        tab == .content && queryIsBlank ? contentGroups.isEmpty : rows.isEmpty
    }

    private var emptySymbol: String {
        queryIsBlank ? (tab == .content ? "display" : "music.note.list") : "magnifyingglass"
    }

    private var emptyTitle: LocalizedStringKey {
        guard queryIsBlank else { return "No results" }
        if tab == .songs, filter != .all { return "No results" }
        switch tab {
        case .songs: return "No songs yet"
        case .content: return "Chưa có nội dung"
        case .media: return "No media yet"
        case .themes, .scripture: return "No themes yet"
        }
    }

    private var emptyMessage: LocalizedStringKey {
        guard queryIsBlank else { return "Try fewer words, or search by hymn number." }
        if tab == .songs, filter != .all { return "Chọn Tất cả để xem mọi bài hát." }
        switch tab {
        case .songs: return "Import lyrics files from the welcome screen."
        case .content: return "Thông báo, bài giảng, bài trình bày tạo ở Soạn thảo › Mới hiện ở đây, theo tuần."
        case .media: return "Media you import into the library appears here."
        case .themes, .scripture: return "Themes control how slides look on the main output."
        }
    }
}

/// Dòng thư viện từ dữ liệu của `LibraryStore`.
@MainActor enum LibraryRows {
    static func all(_ tab: LibraryTab, library: LibraryStore) -> [LibraryRow] {
        switch tab {
        case .songs:
            return library.presentations.values.filter { $0.kind == .song }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
                .map(row(for:))
        case .content:
            return library.presentations.values.filter { $0.kind == .generic }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
                .map { EditorLibraryPane.row(for: $0, classification: ContentClassifier.classify($0)) }
        case .media:
            return library.media.values
                .sorted { $0.originalName.localizedStandardCompare($1.originalName) == .orderedAscending }
                .map(row(for:))
        case .themes:
            let defaultID = library.info.defaultThemeID
            return library.themes.values
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                .map { row(for: $0, isDefault: $0.id == defaultID) }
        case .scripture:
            return []
        }
    }

    /// Kết quả tìm, giữ thứ tự điểm của chỉ mục.
    static func rows(for hits: [SearchHit], tab: LibraryTab, library: LibraryStore) -> [LibraryRow] {
        hits.compactMap { hit in
            switch hit.kind {
            case .presentation:
                guard let presentation = UUID(uuidString: hit.id).flatMap({ library.presentations[$0] }) else {
                    return nil
                }
                // Tab Bài hát chỉ còn bài hát; bộ Nội dung ở tab Nội dung (T1.26 mục 4.3).
                switch (tab, presentation.kind) {
                case (.content, .generic):
                    return EditorLibraryPane.row(
                        for: presentation, classification: ContentClassifier.classify(presentation))
                case (.content, _), (.songs, .generic):
                    return nil
                default:
                    return row(for: presentation)
                }
            case .media:
                return library.media[MediaID(hit.id)].map(row(for:))
            case .theme:
                return UUID(uuidString: hit.id).flatMap { library.themes[$0] }.map {
                    row(for: $0, isDefault: $0.id == library.info.defaultThemeID)
                }
            case .plan, .verse:
                return nil
            }
        }
    }

    static func row(for presentation: Presentation) -> LibraryRow {
        let number = presentation.song?.number?.trimmingCharacters(in: .whitespaces) ?? ""
        let authors = presentation.song?.authors.filter { !$0.isEmpty }.joined(separator: ", ") ?? ""
        let subtitle: String
        if presentation.kind == .generic {
            subtitle = String(localized: "Presentation")
        } else {
            subtitle = authors.isEmpty ? String(localized: "Song") : authors
        }
        let category = SongCategory.of(presentation)
        let firstLine = presentation.groups.lazy.flatMap(\.slides)
            .map { SlideCards.plainText($0).split(separator: "\n").first.map(String.init) ?? "" }
            .first { !$0.isEmpty }
        return LibraryRow(
            id: presentation.id.uuidString,
            leading: .number(number.isEmpty ? "–" : number),
            title: presentation.title,
            subtitle: subtitle,
            source: .presentation(id: presentation.id, arrangementID: nil),
            kindLabel: category?.label ?? (presentation.kind == .generic ? "Trình chiếu" : "Bài hát"),
            detail: firstLine,
            category: category,
            modifiedAt: presentation.modifiedAt
        )
    }

    static func row(for media: MediaAssetInfo) -> LibraryRow {
        let symbol: String
        var parts: [String] = []
        switch media.kind {
        case .image:
            symbol = "photo"
            parts.append(String(localized: "Picture"))
        case .video:
            symbol = "film"
            parts.append(String(localized: "Video"))
        case .audio:
            symbol = "waveform"
            parts.append(String(localized: "Audio"))
        }
        if let size = media.pixelSize {
            parts.append("\(Int(size.width))×\(Int(size.height))")
        }
        if let duration = media.duration {
            parts.append(Self.duration(duration))
        }
        return LibraryRow(
            id: media.id.rawValue, leading: .symbol(symbol), title: media.originalName,
            subtitle: parts.joined(separator: " · "), source: .media(media.id),
            kindLabel: media.duration.map(Self.duration) ?? parts.first ?? "")
    }

    static func row(for theme: Theme, isDefault: Bool) -> LibraryRow {
        LibraryRow(
            id: theme.id.uuidString, leading: .symbol("paintpalette"), title: theme.name,
            subtitle: isDefault ? String(localized: "Library default") : String(localized: "Theme"), source: nil,
            kindLabel: isDefault ? "Mặc định" : "")
    }

    /// "2:05", "1:02:05".
    static func duration(_ seconds: Double) -> String {
        let total = Int(max(0, seconds).rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let rest = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%d:%02d", minutes, rest)
    }
}

/// Dòng danh sách (`.row`, T1.25 mục 5 điểm 2): một tầng 30 px gồm số, tên, chấm trạng thái, loại ở mép phải.
/// Dòng đang chọn nở thành hai tầng, hiện câu đầu; phẳng, nền cam nhạt và viền 1 px, không vạch trái.
struct LibraryRowView: View {
    let row: LibraryRow
    let isSelected: Bool
    var status: LibraryRowStatus = .none
    /// Bộ có bản nháp chưa áp dụng (khung Thư viện trong trình soạn, T1.26): bút chì trước chấm trạng thái.
    var hasDraft = false
    /// Chữ thể loại ở cuối dòng; khung Thư viện của Soạn thảo bỏ cho gọn (mẫu `design/editor-lean.html`).
    var showsKind = true
    @State private var isHovered = false

    static let height: CGFloat = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                leading
                Text(verbatim: row.title)
                    .font(Typography.control)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                if hasDraft {
                    Image(systemName: "pencil")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Palette.text2)
                        .help(Text("Có bản nháp chưa áp dụng"))
                        .accessibilityLabel(Text("Có bản nháp chưa áp dụng"))
                }
                statusDot
                let kind = row.kindLabel.isEmpty ? row.subtitle : row.kindLabel
                if showsKind, !kind.isEmpty {
                    Text(verbatim: kind)
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                        .lineLimit(1)
                        .fixedSize()
                }
                LibraryRowLookMark(presentationID: row.presentationID)
            }
            .frame(height: Self.height)
            if isSelected, let detail = row.detail, !detail.isEmpty {
                Text(verbatim: detail)
                    .font(Typography.small)
                    .foregroundStyle(Palette.text2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, leadingWidth + 8)
                    .padding(.bottom, 6)
                    .padding(.top, -4)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        // Dòng đang mở ở khung trang giữa: nền và viền tím Thư viện liền bốn góc, thụt vào trong khay (Phuoc 2026-12-30
        // "viền màu ... chưa liền lạc, bị mất ở góc"; bỏ vạch trái theo "Không dùng gạch đầu nút").
        .background {
            RowHighlight(
                fill: isSelected ? Palette.sourceLibrarySoft : (isHovered ? Palette.bgHover : Color.clear),
                stroke: isSelected ? Palette.sourceLibraryLine : nil)
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .help(Text(verbatim: row.subtitle.isEmpty ? row.title : "\(row.title) · \(row.subtitle)"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var leadingWidth: CGFloat {
        if case .number = row.leading { return 30 }
        return 18
    }

    @ViewBuilder private var leading: some View {
        switch row.leading {
        case .number(let number):
            Text(verbatim: number)
                .font(Typography.numberSmall)
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
                .frame(width: 30, alignment: .trailing)
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: 12))
                .foregroundStyle(Palette.text3)
                .frame(width: 18)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var statusDot: some View {
        switch status {
        case .none:
            EmptyView()
        case .today:
            Circle().fill(Palette.text3).frame(width: 6, height: 6)
                .accessibilityLabel(Text("Có trong chương trình hôm nay"))
        case .live:
            Circle().fill(Palette.accent).frame(width: 6, height: 6)
                .accessibilityLabel(Text("Đang lên màn"))
        }
    }
}

/// Hàng lọc nhanh (T1.25 mục 5 điểm 4): nút chữ phẳng, nút đang chọn nền cam nhạt chữ cam (Phuoc 2027-01-01).
struct LibraryFilterBar: View {
    @Binding var selection: LibraryFilter

    var body: some View {
        // Cột trái hẹp (cửa sổ 1180, 1280) không đủ chỗ cho năm nút: cuộn ngang, chữ luôn đủ, không cắt "Tất…", "Hôm…"
        // (chụp app thật 2026-12-30).
        ScrollView(.horizontal) {
            row.wheelScrollsHorizontally()
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Lọc bài hát"))
    }

    private var row: some View {
        HStack(spacing: 4) {
            ForEach(LibraryFilter.allCases, id: \.self) { filter in
                let selected = filter == selection
                Button {
                    selection = filter
                } label: {
                    Text(verbatim: filter.title)
                        .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Palette.accent : Palette.text2)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .frame(height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(selected ? Palette.accentSoft : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.vertical, 1)
    }
}

/// Hàng tab (`.tabs`): biểu tượng thể loại và tên; tab đang chọn chữ sáng, gạch chân cam như mọi tab (Phuoc chọn
/// "Cam hết" 2027-01-01, thay tím), không nền nổi. Tên khung, dòng đang mở vẫn tím Thư viện.
struct LibraryTabs: View {
    @Binding var selection: LibraryTab
    var tabs: [LibraryTab] = LibraryTab.allCases
    /// Tab có chấm báo (gợi ý câu mới ở tab Kinh Thánh).
    var dotted: Set<LibraryTab> = []
    /// Hàng tab hẹp hơn ``narrowWidth`` (cột trái ở cửa sổ 1180, 1280): tab không chọn chỉ còn biểu tượng như khi có năm
    /// tab, thay vì chữ bị cắt "Nội…", "Kinh…" (chụp app thật 2026-12-30).
    @State private var isNarrow = false

    /// Bề rộng đủ chữ cho bốn tab.
    nonisolated static let narrowWidth: CGFloat = 330

    var body: some View {
        let showsAllTitles = tabs.count <= 4 && !isNarrow
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                let selected = tab == selection
                Button {
                    selection = tab
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(selected ? Palette.accent : Palette.text3)
                            .accessibilityHidden(true)
                        // Năm tab không đủ chỗ cho chữ ở cột 280 px (T1.26 mục 4.3): tab không chọn chỉ còn biểu
                        // tượng kèm chú giải.
                        if selected || showsAllTitles {
                            Text(tab.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(selected ? Palette.text : Palette.text2)
                                .lineLimit(1)
                        }
                        if dotted.contains(tab) {
                            Circle().fill(Palette.accent).frame(width: 6, height: 6)
                                .accessibilityLabel(Text("Có gợi ý câu mới"))
                        }
                    }
                    .frame(maxWidth: selected || showsAllTitles ? .infinity : 38, maxHeight: .infinity)
                    .tabIndicatorAnchor(tab)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .help(Text(tab.title))
                .accessibilityLabel(Text(tab.title))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .frame(height: 34)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width < Self.narrowWidth
        } action: { narrow in
            isNarrow = narrow
        }
        .overlay(alignment: .bottom) { Hairline() }
        // Một vạch cam trượt giữa các tab (mẫu `design/khong-vien/`), không còn vạch riêng và đường ngăn giữa tab.
        .slidingTabIndicator(selected: selection, color: Palette.accent, inset: 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Library type"))
    }
}

/// Nút gập Thư viện ở cuối hàng tab (Phuoc 2026-12-20, mẫu `design/input-sources-compact.html` phần 2).
private struct LibraryFoldButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isHovered ? Palette.text : Palette.text3)
                .frame(width: 30, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
        .overlay(alignment: .leading) { Rectangle().fill(Palette.line).frame(width: 1) }
        .overlay(alignment: .bottom) { Hairline() }
        .help(Text("Gập Thư viện để Chương trình cao trọn cột (⌥⌘B)"))
        .accessibilityLabel(Text("Gập Thư viện"))
    }
}

/// Thanh "Thư viện" ở đáy cột trái khi khung Thư viện đang gập: bấm là mở lại (cùng việc với `⌥⌘B`, phím `/`).
struct LibraryFoldBar: View {
    static let storageKey = "live.libraryFolded"
    /// Chữ "Thư viện" cỡ tên chương trình ở đầu cột (19 đậm, Phuoc 2026-12-20 "Chữ lớn như chữ chương trình").
    static let height: CGFloat = 46
    let expand: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: expand) {
            HStack(spacing: 8) {
                // Phuoc 2026-12-20: bỏ nốt nhạc; rê chuột thì mũi tên tiến nhẹ lên gợi ý bung khung. Màu Thư viện (tím)
                // từ 2026-12-30.
                Image(systemName: "chevron.up").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Palette.sourceLibrary)
                    .offset(y: isHovered && !reduceMotion ? -3 : 0)
                    .animation(.easeOut(duration: 0.18), value: isHovered)
                    .accessibilityHidden(true)
                Text("Thư viện").font(.system(size: 19, weight: .bold)).tracking(-0.2)
                    .foregroundStyle(Palette.text)
                Spacer(minLength: 4)
                KeyCap(keys: "⌥⌘B", bare: true)
            }
            .padding(.horizontal, 12)
            .frame(height: Self.height)
            .frame(maxWidth: .infinity)
            .background(isHovered ? Palette.bgHover : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
        .help(Text("Mở lại Thư viện: bài hát, nội dung, Kinh Thánh (⌥⌘B)"))
        .accessibilityLabel(Text("Mở Thư viện"))
    }
}

/// Dải mỏng ở mép phải vùng giữa khi khung Media đang ẩn (Phuoc 2026-12-20 "Làm sao để bật lên khung Media nếu lỡ
/// đóng"): bấm là hiện lại, cùng việc với `⌥⌘M`.
struct MediaFoldRail: View {
    static let width: CGFloat = 30
    let expand: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: expand) {
            VStack(spacing: 10) {
                Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.text3)
                Image(systemName: "photo.on.rectangle").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isHovered ? Palette.text : Palette.text2)
                Text(verbatim: "Media").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isHovered ? Palette.text : Palette.text2)
                    .fixedSize()
                    .rotationEffect(.degrees(-90))
                    .frame(width: 16, height: 44)
                Spacer(minLength: 0)
            }
            .padding(.top, 14)
            .frame(width: Self.width)
            .frame(maxHeight: .infinity)
            .background(isHovered ? Palette.bgHover : Palette.bgWindow)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
        .overlay(alignment: .leading) { Rectangle().fill(Palette.line).frame(width: 1) }
        .help(Text("Hiện khung Media (⌥⌘M)"))
        .accessibilityLabel(Text("Hiện khung Media"))
    }
}

/// Ô tìm (`.search`): biểu tượng, ô gõ, phím tắt. `⌘F` đưa con trỏ vào ô.
struct SearchField: View {
    @Binding var text: String
    let prompt: LocalizedStringKey
    var isFocused: FocusState<Bool>.Binding
    var symbol = "magnifyingglass"
    var shortcut = true
    /// Màu viền khi đang gõ: ô tìm của Thư viện dùng `Palette.sourceLibrary`.
    var tint: Color = Palette.accent

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.text3)
                .accessibilityHidden(true)
            TextField(text: $text, prompt: Text(prompt).foregroundStyle(Palette.text3)) {
                Text(prompt)
            }
            .textFieldStyle(.plain)
            .font(Typography.body)
            .foregroundStyle(Palette.text)
            .focused(isFocused)
            if shortcut {
                KeyCap(keys: "⌘F")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: Metrics.controlHeight)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgStage))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(isFocused.wrappedValue ? tint : Palette.lineStrong, lineWidth: 1)
        )
        .background {
            if shortcut {
                Button("") { isFocused.wrappedValue = true }
                    .keyboardShortcut("f", modifiers: .command)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    /// Kéo dòng thư viện vào chương trình buổi nhóm hoặc lưới trang (mẫu trình bày không kéo được).
    @ViewBuilder func libraryDrag(_ row: LibraryRow) -> some View {
        if let payload = LibraryDrag.payload(for: row) {
            onDrag { NSItemProvider(object: payload as NSString) }
        } else {
            self
        }
    }
}

/// Dòng tên khung Thư viện ở cột trái Trực tiếp (Phuoc chọn A 2026-12-30, mẫu `design/plan-library-split.html`):
/// "THƯ VIỆN" chữ nhỏ in hoa màu tím, kèm số mục của tab đang mở, để không lẫn với khung Chương trình ở trên.
struct LibraryTitleRow: View {
    let count: String?

    var body: some View {
        HStack(spacing: 6) {
            Text("Thư viện")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(Palette.sourceLibrary)
            if let count {
                Text(verbatim: "· \(count)")
                    .font(Typography.numberSmall)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Nền dòng được chọn trong danh sách của khay: khối bo 4 thụt 4 điểm hai bên, viền 1 điểm liền bốn góc. Viền hình chữ
/// nhật sát mép khay bị cắt ở góc bo của khay và đứt với vạch trái cũ (Phuoc 2026-12-30).
struct RowHighlight: View {
    var fill: Color
    var stroke: Color?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        shape.fill(fill)
            .overlay {
                if let stroke {
                    shape.strokeBorder(stroke, lineWidth: 1)
                }
            }
            .padding(.horizontal, 4)
            .allowsHitTesting(false)
    }
}
