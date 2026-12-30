import CoreModel
import LibraryIndex
import LibraryStore
import SwiftUI

/// Tên và biểu tượng của Loại nội dung (T1.26), dùng chung cho khung Thư viện, đầu khung vẽ và thẻ thuộc tính.
enum ContentKindStyle {
    static func name(_ category: PresentationCategory?) -> String {
        switch category {
        case .announcement: return String(localized: "Thông báo")
        case .sermon: return String(localized: "Bài giảng")
        case .talk: return String(localized: "Trình bày")
        case nil: return String(localized: "Khác")
        }
    }

    static func symbol(_ category: PresentationCategory?) -> String {
        switch category {
        case .announcement: return "megaphone"
        case .sermon: return "mic"
        case .talk: return "display"
        case nil: return "square"
        }
    }

    static func groupTitle(_ kind: ContentShelfGroupKind, now: Date, calendar: Calendar = .current) -> String {
        switch kind {
        case .thisWeek:
            return String(localized: "Tuần này · Chúa Nhật ")
                + dayMonth(ContentShelf.upcomingSunday(now: now, calendar: calendar))
        case .pinned: return String(localized: "Giữ lâu dài")
        case .lastWeek: return String(localized: "Tuần trước")
        case .thisMonth: return String(localized: "Trong tháng")
        case .older: return String(localized: "Cũ hơn 4 tuần")
        }
    }

    /// "20/12".
    static func dayMonth(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.day, .month], from: date)
        return String(format: "%02d/%02d", parts.day ?? 1, parts.month ?? 1)
    }
}

/// Khung Thư viện trong trình soạn (T1.26 cách A, mẫu `design/editor.html` trạng thái `lib`, `lib-content`): hai kệ
/// Bài hát và Nội dung, ô tìm không dấu, lọc nhanh; Nội dung nhóm theo tuần. Bấm một dòng là mở bộ đó để soạn;
/// bộ đang lên màn có bản nháp thì bản nháp được cất, màn không đổi.
struct EditorLibraryPane: View {
    /// Khoá lưu trạng thái đóng mở (thanh công cụ và trình soạn dùng chung).
    static let openKey = "editor.libraryOpen"
    /// Mặc định rộng 236 px, 272 px khi cửa sổ từ 1680 px; dưới 1400 px thành ngăn trượt 264 px.
    static func width(windowWidth: CGFloat) -> CGFloat { windowWidth >= 1680 ? 272 : 236 }
    /// Bề rộng người dùng kéo vạch mép phải (Phuoc 2026-12-20 "có thể co giãn"); 0 là theo mặc định ở trên.
    static let widthKey = "editor.libraryWidth"
    static let widthRange: ClosedRange<CGFloat> = 200...480
    /// Bề rộng cột: bề rộng đã kéo (giữ trong khoảng cho phép), chưa kéo thì theo cỡ cửa sổ.
    static func width(stored: Double, windowWidth: CGFloat) -> CGFloat {
        guard stored > 0, stored.isFinite else { return width(windowWidth: windowWidth) }
        return min(max(CGFloat(stored), widthRange.lowerBound), widthRange.upperBound).rounded()
    }
    static let drawerWidth: CGFloat = 264
    static let drawerBelow: CGFloat = 1400

    /// Gọi sau khi đã mở một bộ (ngăn trượt khi cửa sổ hẹp tự đóng).
    var onPicked: () -> Void = {}
    @Environment(AppEnvironment.self) private var environment
    @AppStorage("editor.libraryShelf") private var shelfRaw = LibraryShelf.songs.rawValue
    @AppStorage("editor.libraryFilter") private var filterRaw = LibraryFilter.all.rawValue
    @AppStorage("editor.contentCategory") private var categoryRaw = ""
    @State private var query = ""
    @State private var songRows: [LibraryRow] = []
    @State private var contentGroups: [ContentShelfGroup] = []
    @State private var contentHits: [LibraryRow] = []
    @State private var counts = Counts()
    @State private var isLoaded = false
    @State private var renaming: LibraryRenaming?
    @State private var trashing: LibraryRenaming?
    @FocusState private var searchFocused: Bool
    /// Bộ có tệp nháp trên đĩa (dấu bút chì ở dòng), đọc lại mỗi lần nạp.
    @State private var draftIDs: Set<UUID> = []

    private struct Counts: Equatable {
        var songs = 0
        var content = 0
        var byCategory: [String: Int] = [:]
    }

    private var shelf: LibraryShelf { LibraryShelf(rawValue: shelfRaw) ?? .songs }
    private var filter: LibraryFilter { LibraryFilter(rawValue: filterRaw) ?? .all }
    private var category: PresentationCategory? { PresentationCategory(rawValue: categoryRaw) }

    var body: some View {
        VStack(spacing: 0) {
            header
            shelfTabs
            SearchField(
                text: $query, prompt: shelf == .songs ? "Tìm không dấu: tên, số, câu đầu" : "Tìm tên, chữ trong trang",
                isFocused: $searchFocused, shortcut: false, tint: Palette.sourceLibrary
            )
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 6)
            if shelf == .songs {
                LibraryFilterBar(selection: Binding(get: { filter }, set: { filterRaw = $0.rawValue }))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
            } else {
                categoryChips
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
            }
            list
            footer
        }
        .background(Palette.bgPanel)
        .overlay(alignment: .bottom) {
            if let notice = environment.slideAttachNotice, notice.undoesAttachedLook {
                SlideAttachNoticeBar(notice: notice, stacked: true).padding(.horizontal, 8)
            }
        }
        .libraryRowActions(renaming: $renaming, trashing: $trashing)
        // Phím `/` (khi không gõ chữ): đưa con trỏ vào ô tìm của khung, như Thư viện ở màn Trực tiếp.
        .background {
            PlainKeyMonitor(keyCode: LiveKeyMap.slash) {
                searchFocused = true
            }
        }
        .task(id: Reload(shelf: shelf, query: query, filter: filter, category: categoryRaw, revision: revision)) {
            await reload()
        }
    }

    private var revision: Int { environment.contentRevision }

    // MARK: - Đầu khung

    private var header: some View {
        HStack(spacing: 8) {
            Text("Thư viện")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            Spacer(minLength: 8)
            Menu {
                Button("New song") {
                    environment.createSong()
                    onPicked()
                }
                Divider()
                Section(
                    String(localized: "Nội dung cho Chúa Nhật ")
                        + ContentKindStyle.dayMonth(ContentShelf.upcomingSunday(now: Date(), calendar: .current))
                ) {
                    ForEach([PresentationCategory.announcement, .sermon, .talk], id: \.self) { kind in
                        Button {
                            environment.createContent(category: kind)
                            shelfRaw = LibraryShelf.content.rawValue
                            onPicked()
                        } label: {
                            Label(ContentKindStyle.name(kind), systemImage: ContentKindStyle.symbol(kind))
                        }
                    }
                }
                Divider()
                Button("Import…") { EditorImport.choose(environment) }
            } label: {
                Label {
                    Text("Mới")
                } icon: {
                    Image(systemName: "plus")
                }
            }
            .menuStyle(.button)
            .controlSize(.small)
            .fixedSize()
            .help(Text("Tạo bài hát hoặc nội dung mới"))
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(height: 40)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var shelfTabs: some View {
        HStack(spacing: 0) {
            shelfTab(.songs, title: String(localized: "Bài hát"), symbol: "music.note", count: counts.songs)
            Rectangle().fill(Palette.line).frame(width: 1)
            shelfTab(.content, title: String(localized: "Nội dung"), symbol: "display", count: counts.content)
        }
        .frame(height: 34)
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Kệ thư viện"))
    }

    private func shelfTab(_ value: LibraryShelf, title: String, symbol: String, count: Int) -> some View {
        let selected = value == shelf
        return Button {
            shelfRaw = value.rawValue
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(selected ? Palette.accent : Palette.text3)
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.text : Palette.text2)
                Text(verbatim: "\(count)")
                    .font(Typography.numberSmall)
                    .foregroundStyle(Palette.text3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if selected { Rectangle().fill(Palette.accent).frame(height: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var categoryChips: some View {
        HStack(spacing: 4) {
            chip(nil, title: String(localized: "Tất cả"), symbol: nil, count: nil)
            ForEach([PresentationCategory.announcement, .sermon, .talk], id: \.self) { kind in
                chip(
                    kind, title: ContentKindStyle.name(kind), symbol: ContentKindStyle.symbol(kind),
                    count: counts.byCategory[kind.rawValue] ?? 0)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Lọc theo loại nội dung"))
    }

    private func chip(_ value: PresentationCategory?, title: String, symbol: String?, count: Int?) -> some View {
        let selected = value == category
        return Button {
            categoryRaw = value?.rawValue ?? ""
        } label: {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 9.5)).accessibilityHidden(true)
                }
                Text(verbatim: title)
                if let count {
                    Text(verbatim: "\(count)").font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Palette.text3)
                }
            }
            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? Palette.text : Palette.text2)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 4).fill(selected ? Palette.accentSoft : Color.clear))
            .overlay(
                RoundedRectangle(cornerRadius: 4).strokeBorder(
                    selected ? Palette.accentLine : Palette.line, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Danh sách

    @ViewBuilder private var list: some View {
        if !isLoaded {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if isEmpty {
            EmptyStateView(
                systemImage: query.isEmpty ? (shelf == .songs ? "music.note.list" : "display") : "magnifyingglass",
                title: LocalizedStringKey(emptyTitle), message: LocalizedStringKey(emptyMessage)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let marks = Marks(onAir: onAirIDs, today: todayIDs, drafts: currentDraftIDs)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if shelf == .songs {
                        ForEach(songRows) { row in rowView(row, marks: marks) }
                    } else if !contentHits.isEmpty || !query.isEmpty {
                        ForEach(contentHits) { row in rowView(row, marks: marks) }
                    } else {
                        ForEach(contentGroups) { group in
                            groupHeader(group)
                            ForEach(group.entries) { entry in
                                rowView(Self.row(for: entry, group: group.kind), marks: marks)
                            }
                        }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.top, 2)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.automatic)
        }
    }

    private var isEmpty: Bool {
        switch shelf {
        case .songs: return songRows.isEmpty
        case .content: return query.isEmpty ? contentGroups.isEmpty : contentHits.isEmpty
        }
    }

    private var emptyTitle: String {
        if !query.isEmpty { return String(localized: "Không có kết quả") }
        return shelf == .songs ? String(localized: "Chưa có bài hát") : String(localized: "Chưa có nội dung")
    }

    private var emptyMessage: String {
        if !query.isEmpty { return String(localized: "Bạn thử ít chữ hơn, hoặc tìm theo số thánh ca.") }
        return shelf == .songs
            ? String(localized: "Bấm Mới để tạo bài hát, hoặc Nhập tệp lời.")
            : String(localized: "Bấm Mới để tạo thông báo, bài giảng hay bài trình bày cho Chúa Nhật này.")
    }

    private func groupHeader(_ group: ContentShelfGroup) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: ContentKindStyle.groupTitle(group.kind, now: Date()))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
            Text(verbatim: "\(group.entries.count)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Palette.text3)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .frame(height: 26, alignment: .bottom)
        .accessibilityAddTraits(.isHeader)
    }

    /// Chấm ở dòng: cam là đang lên màn, xám là có trong chương trình đang mở. Tính một lần cho cả danh sách.
    private struct Marks {
        let onAir: Set<UUID>
        let today: Set<UUID>
        let drafts: Set<UUID>

        func hasDraft(_ row: LibraryRow) -> Bool {
            row.presentationID.map(drafts.contains) ?? false
        }

        func status(of row: LibraryRow) -> LibraryRowStatus {
            guard let id = row.presentationID else { return .none }
            if onAir.contains(id) { return .live }
            return today.contains(id) ? .today : .none
        }
    }

    private func rowView(_ row: LibraryRow, marks: Marks) -> some View {
        LibraryRowView(
            row: row, isSelected: row.presentationID == editingID, status: marks.status(of: row),
            hasDraft: marks.hasDraft(row)
        )
        .onTapGesture { open(row) }
        .libraryDrag(row)
        .libraryLookDrop(row, environment: environment)
        .contextMenu {
            if let id = row.presentationID {
                LibraryPresentationMenu(id: id, renaming: $renaming, trashing: $trashing, showsEdit: false)
            }
        }
    }

    private var editingID: UUID? { environment.editingPresentationID }

    /// Tệp nháp trên đĩa cộng bản giữ trong bộ nhớ chưa kịp ghi (ghi sau 1 giây ngừng sửa).
    private var currentDraftIDs: Set<UUID> {
        var ids = draftIDs
        if let held = environment.presentationEditing.heldChanges?.id { ids.insert(held) }
        return ids
    }

    private func open(_ row: LibraryRow) {
        guard let id = row.presentationID else { return }
        environment.openEditor(id)
        onPicked()
    }

    private var onAirIDs: Set<UUID> {
        guard let show = environment.show, let content = environment.content else { return [] }
        return Set(show.state.presentationsOnAir(provider: content))
    }

    private var todayIDs: Set<UUID> {
        guard let plan = environment.activePlan else { return [] }
        var ids = Set<UUID>()
        for item in plan.items {
            if case .presentation(let entry) = item { ids.insert(entry.presentationID) }
        }
        return ids
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(verbatim: footerText)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .foregroundStyle(Palette.text3)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .overlay(alignment: .top) { Hairline() }
    }

    private var footerText: String {
        switch shelf {
        case .songs:
            let today = todayIDs.count
            return UIText.s("%@ bài", "\(counts.songs)")
                + (today > 0 ? UIText.s(" · %@ trong chương trình hôm nay", "\(today)") : "")
        case .content:
            let older = contentGroups.first { $0.kind == .older }?.entries.count ?? 0
            return UIText.s("%@ bộ", "\(counts.content)")
                + (older > 0 ? UIText.s(" · %@ bộ cũ hơn 4 tuần", "\(older)") : "")
        }
    }

    // MARK: - Nạp

    private struct Reload: Equatable {
        let shelf: LibraryShelf
        let query: String
        let filter: LibraryFilter
        let category: String
        let revision: Int
    }

    private func reload() async {
        draftIDs = await environment.presentationsWithDrafts()
        guard let library = environment.library else {
            songRows = []
            contentGroups = []
            contentHits = []
            isLoaded = true
            return
        }
        let presentations = Array(library.presentations.values)
        var byCategory: [String: Int] = [:]
        var songs = 0
        var content = 0
        for presentation in presentations {
            if presentation.kind == .song {
                songs += 1
            } else {
                content += 1
                if let kind = ContentClassifier.classify(presentation).category {
                    byCategory[kind.rawValue, default: 0] += 1
                }
            }
        }
        counts = Counts(songs: songs, content: content, byCategory: byCategory)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            do {
                try await Task.sleep(for: .milliseconds(120))
            } catch {
                return
            }
            let hits = await library.search(trimmed, kinds: [.presentation])
            guard !Task.isCancelled else { return }
            let rows = LibraryRows.rows(for: hits, tab: .songs, library: library)
            if shelf == .songs {
                songRows = rows.filter { row in
                    row.presentationID.flatMap { library.presentations[$0]?.kind } == .song
                }
            } else {
                contentHits = rows.compactMap { row in
                    guard let id = row.presentationID, let presentation = library.presentations[id],
                        presentation.kind == .generic
                    else { return nil }
                    let classification = ContentClassifier.classify(presentation)
                    if let category, classification.category != category { return nil }
                    return Self.row(for: presentation, classification: classification)
                }
            }
            isLoaded = true
            return
        }
        contentHits = []
        switch shelf {
        case .songs:
            let rows = presentations.filter { $0.kind == .song }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
                .map(LibraryRows.row(for:))
            songRows = LibraryFilter.apply(filter, to: rows, today: todayIDs, now: Date())
        case .content:
            let items = presentations.filter { $0.kind == .generic }.map(ContentShelfItem.init)
            let plans = library.plans.values.map(ContentShelfPlan.init)
            let category = category
            // Hàm thuần, chạy ngoài luồng chính (thư viện lớn không làm khựng giao diện).
            let groups = await Task.detached(priority: .userInitiated) {
                ContentShelf.groups(items: items, plans: plans, now: Date(), calendar: .current, category: category)
            }.value
            guard !Task.isCancelled else { return }
            contentGroups = groups
        }
        isLoaded = true
    }

    // MARK: - Dòng

    static func row(for entry: ContentShelfEntry, group: ContentShelfGroupKind) -> LibraryRow {
        let kind = entry.classification.category
        let date = group == .pinned ? "" : ContentKindStyle.dayMonth(entry.anchor)
        return LibraryRow(
            id: entry.id.uuidString, leading: .symbol(ContentKindStyle.symbol(kind)), title: entry.title,
            subtitle: ContentKindStyle.name(kind) + (entry.inPlan ? String(localized: " · trong chương trình") : ""),
            source: .presentation(id: entry.id, arrangementID: nil),
            kindLabel: entry.classification.pinned ? String(localized: "Giữ lâu dài") : date)
    }

    static func row(for presentation: Presentation, classification: ContentClassification) -> LibraryRow {
        let kind = classification.category
        return LibraryRow(
            id: presentation.id.uuidString, leading: .symbol(ContentKindStyle.symbol(kind)),
            title: presentation.title, subtitle: ContentKindStyle.name(kind),
            source: .presentation(id: presentation.id, arrangementID: nil),
            kindLabel: ContentKindStyle.dayMonth(presentation.modifiedAt))
    }
}
