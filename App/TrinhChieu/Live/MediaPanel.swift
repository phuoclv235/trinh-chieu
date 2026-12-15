import AppKit
import CoreModel
import LibraryStore
import SwiftUI

/// Khung Media cạnh khung Trang chiếu ở chế độ Trực tiếp (T1.17, sắp lại theo ngăn ở T1.23, mẫu
/// `design/media-roles.html`).
///
/// Một hàng đầu khung với bốn ngăn Nền, Clip, Lớp phủ, Âm thanh. Mỗi ảnh, video thuộc đúng một ngăn
/// (``MediaAssetInfo/role``, chưa xếp thì theo ngăn gợi ý); bấm thẻ là lên đúng lớp của ngăn, chữ trên màn giữ nguyên.
/// Dưới đầu khung là dải Bảng bấm nhanh (`⌃1` đến `⌃9`, TD.7), chung cho mọi ngăn. Bên trái là cột Danh sách phát
/// (T1.21), đếm theo ngăn đang mở.
struct MediaPanel: View {
    /// Ẩn khung (`⌥⌘M`).
    let onHide: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @AppStorage("live.media.tab") private var tabRaw = MediaRoleTab.background.rawValue
    @State private var query = ""
    @State private var items: [MediaAssetInfo] = []
    /// Ô của danh sách phát đang chọn, theo thứ tự danh sách (kể cả media đã xoá khỏi thư viện).
    @State private var rows: [MediaPlaylistRow] = []
    /// Phần đang chọn ở cột Danh sách phát (``MediaListSelection/raw``).
    @AppStorage("live.media.list") private var listRaw = ""
    @AppStorage("live.media.listsFolded") private var listsFolded = false
    @State private var playlists: [MediaPlaylist] = []
    /// Số media mỗi ngăn trong phạm vi đang xem (cả thư viện hoặc danh sách đang chọn), không tính chữ tìm.
    @State private var tabCounts: [MediaRoleTab: Int] = [:]
    /// Số media khớp chữ tìm ở mỗi ngăn (dòng "Cũng có ở ngăn khác").
    @State private var queryCounts: [MediaRoleTab: Int] = [:]
    /// Số media của ngăn đang mở trong từng danh sách phát.
    @State private var playlistCounts: [UUID: Int] = [:]
    @State private var libraryTabCount = 0
    @State private var panelWidth: CGFloat = 800
    @State private var isDropTargeted = false
    @FocusState private var searchFocused: Bool

    private var tab: MediaRoleTab {
        MediaRoleTab(rawValue: tabRaw) ?? .background
    }

    /// Danh sách đã bị xoá (máy khác, thùng rác) thì về "Tất cả". Mục Bảng bấm nhanh cũ của cột trái (trước T1.23)
    /// nay là dải riêng: cũng về "Tất cả".
    private var selection: MediaListSelection {
        let value = MediaListSelection(raw: listRaw)
        if let id = value.playlistID, !playlists.contains(where: { $0.id == id }) {
            return .all
        }
        return value == .quick ? .all : value
    }

    private var currentPlaylist: MediaPlaylist? {
        selection.playlistID.flatMap { id in playlists.first { $0.id == id } }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            QuickBoardStrip()
            HStack(spacing: 0) {
                PlaylistColumn(
                    selectionRaw: $listRaw, folded: $listsFolded, playlists: playlists,
                    width: MediaPlaylistRules.columnWidth(panelWidth: panelWidth, folded: listsFolded),
                    allCount: libraryTabCount, counts: playlistCounts)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        content
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
                // Thanh cuộn luôn giữ chỗ: với "Luôn hiện thanh cuộn" của macOS, thanh cuộn tự ẩn hiện làm lưới
                // co giãn đổi số cột, đổi chiều cao, lại ẩn hiện thanh cuộn: vòng lặp bố cục làm app tự thoát (2026-12-10).
                .scrollIndicators(.visible)
            }
        }
        .background(Palette.bgPanel)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            panelWidth = width
        }
        .overlay {
            if isDropTargeted {
                ZStack {
                    RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                        .strokeBorder(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    Text(verbatim: "Thả vào ngăn \(tab.title)")
                        .font(Typography.controlStrong)
                        .foregroundStyle(Palette.text)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgOverlay))
                }
                .padding(6)
                .allowsHitTesting(false)
            }
        }
        // Kéo tệp hoặc thư mục từ Finder vào: nhập vào thư viện, vào ngăn đang mở (và danh sách đang chọn).
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            let playlist = selection.playlistID
            let role = tab.role
            Task { await environment.reportImport(files, playlist: playlist, role: role) }
            return true
        } isTargeted: {
            isDropTargeted = $0
        }
        .task {
            environment.convertLegacyEmptyMediaGroups()
        }
        .task(id: Reload(tab: tab, query: query, list: listRaw, revision: environment.contentRevision)) {
            reload()
        }
        // Ảnh vừa đọc xong mà có kênh trong suốt: ghi ngăn Lớp phủ (chỉ ảnh chưa xếp tay).
        .onChange(of: environment.mediaThumbnails.revision) {
            environment.saveDetectedOverlayRoles()
        }
        .onChange(of: listRaw) {
            followPlaylistLayer()
        }
    }

    @ViewBuilder private var content: some View {
        if tab == .background && selection == .all && query.isEmpty {
            InputSourcesSection(columns: Self.columns)
        }
        sectionTitle
        if items.isEmpty && rows.isEmpty {
            EmptyStateView(
                systemImage: query.isEmpty ? "photo.on.rectangle" : "magnifyingglass",
                title: query.isEmpty ? emptyTitle : "No results",
                message: query.isEmpty ? emptyMessage : "Try fewer words."
            )
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
        } else {
            mediaGrid
        }
        if !query.isEmpty {
            otherTabs
        }
    }

    private var emptyTitle: LocalizedStringKey {
        currentPlaylist == nil ? "Ngăn trống" : "Danh sách trống"
    }

    private var emptyMessage: LocalizedStringKey {
        if currentPlaylist != nil {
            return "Danh sách này chưa có media của ngăn này. Kéo thẻ vào dòng danh sách bên trái."
        }
        return "Thả tệp vào đây hoặc bấm Nhập: tệp vào ngăn đang mở. Chuột phải thẻ ở ngăn khác › Chuyển sang."
    }

    // MARK: - Đầu khung

    /// Một hàng: tiêu đề, bốn ngăn, ô tìm, Nhập, Ẩn. Khung hẹp thì bỏ tiêu đề, ô tìm xuống dòng riêng.
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Text("Media").font(Typography.columnTitle).foregroundStyle(Palette.text).fixedSize()
                tabSwitch
                Spacer(minLength: 8)
                searchField.frame(minWidth: 150, maxWidth: 240)
                tools
            }
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    tabSwitch
                    Spacer(minLength: 4)
                    tools
                }
                searchField
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var tabSwitch: some View {
        RoleTabs(tab: Binding(get: { tab }, set: { tabRaw = $0.rawValue }), counts: tabCounts)
    }

    private var tools: some View {
        HStack(spacing: 6) {
            IconButton(systemImage: "square.and.arrow.down", label: "Nhập vào ngăn đang mở…", small: true) {
                environment.chooseLibraryMedia(playlist: selection.playlistID, role: tab.role)
            }
            IconButton(systemImage: "xmark", label: "Hide the media panel", shortcutHint: "⌥⌘M", small: true) {
                onHide()
            }
        }
        .fixedSize()
    }

    private var searchField: some View {
        SearchField(text: $query, prompt: "Search without accents", isFocused: $searchFocused, shortcut: false)
    }

    private var sectionTitle: some View {
        HStack(spacing: 8) {
            if let role = tab.role {
                LayerGlyph(role: role).foregroundStyle(Palette.accent)
            }
            Text(verbatim: currentPlaylist?.name ?? tab.title)
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                .lineLimit(1)
                .fixedSize()
            Text(verbatim: tab.hint)
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(Text(verbatim: tab.hint))
            Spacer(minLength: 0)
            if currentPlaylist != nil, rows.count > 1 {
                Text(verbatim: "Kéo thẻ để đổi thứ tự").font(Typography.caption).foregroundStyle(Palette.text3)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    /// Đang tìm: ngăn khác cũng có media khớp thì có nút sang ngăn đó.
    @ViewBuilder private var otherTabs: some View {
        let others = MediaRoleTab.allCases.filter { $0 != tab && (queryCounts[$0] ?? 0) > 0 }
        if !others.isEmpty {
            HStack(spacing: 8) {
                Text(verbatim: "Cũng có ở ngăn khác:").font(Typography.caption).foregroundStyle(Palette.text2)
                ForEach(others) { other in
                    Button {
                        tabRaw = other.rawValue
                    } label: {
                        Text(verbatim: "\(other.title) · \(queryCounts[other] ?? 0)")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.lineStrong, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 16)
        }
    }

    // MARK: - Lưới

    private static let columns = [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 12, alignment: .top)]

    @ViewBuilder private var mediaGrid: some View {
        if tab == .audio {
            AudioList(items: items, playlistID: currentPlaylist?.id)
        } else if let playlist = currentPlaylist {
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 14) {
                ForEach(rows) { row in
                    playlistCell(row, playlist: playlist)
                }
            }
        } else {
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 14) {
                ForEach(items) { info in
                    MediaCard(info: info, playlists: playlists) {
                        send(info)
                    }
                }
            }
        }
    }

    /// Thẻ trong danh sách phát: thả thẻ khác lên để đổi thứ tự (hoặc thêm media kéo từ chỗ khác).
    @ViewBuilder private func playlistCell(_ row: MediaPlaylistRow, playlist: MediaPlaylist) -> some View {
        Group {
            switch row {
            case .media(let info):
                MediaCard(info: info, playlists: playlists, inPlaylist: playlist.id) {
                    send(info)
                }
            case .removed(let id):
                RemovedMediaCard(mediaID: id, playlistID: playlist.id)
            }
        }
        .dropDestination(for: String.self) { values, _ in
            let dragged = values.map { MediaID($0) }.filter { !$0.rawValue.isEmpty && $0 != row.id }
            guard !dragged.isEmpty else { return false }
            environment.dropMedia(dragged, onto: row.id, inPlaylist: playlist.id)
            return true
        }
    }

    /// Bấm thẻ: lên lớp của ngăn media đó. Media đang chiếu (ở bất kỳ lớp nào): phát lại từ đầu ở lớp đó; đang tạm
    /// dừng thì phát tiếp (T1.22).
    private func send(_ info: MediaAssetInfo) {
        guard environment.content?.mediaURL(info.id) != nil else { return }
        if let state = environment.show?.state {
            var live: MediaTarget?
            if state.clipMedia == info.id {
                live = .clip
            } else if state.overlayMedia == info.id {
                live = .overlay
            } else if state.backgroundOverride == info.id {
                live = .background
            }
            if let live {
                environment.resumeOrRestartMedia(on: live)
                return
            }
        }
        guard let role = environment.mediaRole(of: info) else { return }
        environment.putMedia(info.id, on: MediaTarget(role: role))
    }

    /// Chọn một danh sách không có media nào ở ngăn đang mở mà danh sách có lớp mặc định (đặt trước T1.23): mở ngăn
    /// theo lớp đó, để khỏi thấy lưới trống.
    private func followPlaylistLayer() {
        guard let id = selection.playlistID, let library = environment.library,
            let playlist = library.mediaPlaylists[id], (playlistCounts[id] ?? 0) == 0
        else { return }
        switch playlist.defaultLayer {
        case .background: tabRaw = MediaRoleTab.background.rawValue
        case .clip: tabRaw = MediaRoleTab.clip.rawValue
        case .overlay: tabRaw = MediaRoleTab.overlay.rawValue
        case .audio: tabRaw = MediaRoleTab.audio.rawValue
        case nil: break
        }
    }

    // MARK: - Nạp

    private struct Reload: Equatable {
        let tab: MediaRoleTab
        let query: String
        let list: String
        let revision: Int
    }

    private func reload() {
        guard let library = environment.library else {
            items = []
            rows = []
            playlists = []
            tabCounts = [:]
            queryCounts = [:]
            playlistCounts = [:]
            libraryTabCount = 0
            return
        }
        let thumbs = environment.mediaThumbnails
        let hasAlpha: (MediaID) -> Bool? = { thumbs.hasAlpha($0) }
        let all = Array(library.media.values)
        playlists = library.sortedMediaPlaylists
        libraryTabCount = all.filter { tab.includes($0, hasAlpha: hasAlpha($0.id)) }.count
        var perPlaylist: [UUID: Int] = [:]
        for playlist in playlists {
            perPlaylist[playlist.id] =
                playlist.items.filter { id in
                    library.media[id].map { tab.includes($0, hasAlpha: hasAlpha(id)) } ?? false
                }
                .count
        }
        playlistCounts = perPlaylist
        let scope: [MediaAssetInfo]
        if let id = MediaListSelection(raw: listRaw).playlistID, let playlist = library.mediaPlaylists[id] {
            rows = MediaPlaylistRules.filter(
                playlist.items, media: library.media, tab: tab, hasAlpha: hasAlpha, query: query)
            items = rows.compactMap(\.info)
            scope = playlist.items.compactMap { library.media[$0] }
        } else {
            rows = []
            items = MediaPanelRules.filter(all, tab: tab, hasAlpha: hasAlpha, query: query)
            scope = all
        }
        tabCounts = MediaPanelRules.counts(scope, hasAlpha: hasAlpha, query: "")
        queryCounts = query.isEmpty ? [:] : MediaPanelRules.counts(scope, hasAlpha: hasAlpha, query: query)
        // Ảnh có thể trong suốt mà chưa đọc: đọc ở nền (hàng đợi ảnh thu nhỏ có thời hạn) để xếp đúng ngăn.
        for info in all where MediaPanelRules.needsAlphaProbe(info, hasAlpha: hasAlpha(info.id)) {
            thumbs.request(info, file: environment.content?.mediaURL(info.id), libraryRoot: library.root)
        }
    }
}

/// Bốn ngăn ở đầu khung Media (mẫu `.roles`): biểu tượng tầng, tên, số media, phím; chấm cam khi lớp của ngăn đang
/// có trên màn. Kéo thẻ media thả lên một ngăn hình là chuyển media sang ngăn đó.
private struct RoleTabs: View {
    @Binding var tab: MediaRoleTab
    let counts: [MediaRoleTab: Int]
    @Environment(AppEnvironment.self) private var environment
    @State private var dropTarget: MediaRoleTab?

    var body: some View {
        HStack(spacing: 3) {
            ForEach(MediaRoleTab.allCases) { value in
                segment(value)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: Metrics.radius + 3).fill(Palette.bgWindow))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius + 3).strokeBorder(Palette.line, lineWidth: 1))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "Ngăn media"))
    }

    private func isLive(_ value: MediaRoleTab) -> Bool {
        guard let state = environment.show?.state else { return false }
        switch value {
        case .background: return state.backgroundOverride != nil
        case .clip: return state.clipMedia != nil
        case .overlay: return state.overlayMedia != nil
        case .audio: return state.audio != nil
        }
    }

    private func segment(_ value: MediaRoleTab) -> some View {
        let selected = value == tab
        let targeted = dropTarget == value
        return Button {
            tab = value
        } label: {
            HStack(spacing: 6) {
                if let role = value.role {
                    LayerGlyph(role: role).foregroundStyle(selected ? Palette.accent : Palette.text2)
                } else {
                    Image(systemName: "speaker.wave.2").font(.system(size: 10)).accessibilityHidden(true)
                }
                Text(verbatim: value.title)
                    .font(selected ? Typography.controlStrong : Typography.control)
                Text(verbatim: "\(counts[value] ?? 0)")
                    .font(Typography.numberSmall)
                    .foregroundStyle(Palette.text3)
                KeyCap(keys: value.key)
            }
            .foregroundStyle(selected || targeted ? Palette.text : Palette.text2)
            .padding(.horizontal, 9)
            .frame(height: Metrics.controlHeightSmall + 4)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill(targeted ? Palette.accentSoft : (selected ? Palette.bgPressed : Color.clear))
            )
            .overlay(alignment: .bottom) {
                if selected {
                    Rectangle().fill(Palette.accent).frame(height: 2)
                        .clipShape(RoundedRectangle(cornerRadius: 1))
                }
            }
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.accent, lineWidth: 1)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isLive(value) {
                    Circle().fill(Palette.accent).frame(width: 6, height: 6).padding(3)
                        .accessibilityLabel(Text(verbatim: "Đang có trên màn"))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: value.hint))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .modifier(RoleDropModifier(role: value.role, environment: environment, target: $dropTarget, tab: value))
    }
}

/// Thả thẻ media lên một ngăn hình: chuyển sang ngăn đó (có Hoàn tác). Ngăn Âm thanh không nhận thả.
private struct RoleDropModifier: ViewModifier {
    let role: MediaRole?
    let environment: AppEnvironment
    @Binding var target: MediaRoleTab?
    let tab: MediaRoleTab

    @ViewBuilder func body(content: Content) -> some View {
        if let role {
            content.dropDestination(for: String.self) { values, _ in
                let media = values.map { MediaID($0) }.filter { !$0.rawValue.isEmpty }
                guard !media.isEmpty else { return false }
                environment.setMediaRole(media, role)
                return true
            } isTargeted: { inside in
                if inside {
                    target = tab
                } else if target == tab {
                    target = nil
                }
            }
        } else {
            content
        }
    }
}

/// Biểu tượng tầng của một lớp (như `.lvl` của mẫu và dải lớp): bốn vạch từ trên xuống Lớp phủ, Clip, chữ, Nền;
/// vạch của lớp này đậm màu chữ hiện tại.
struct LayerGlyph: View {
    let role: MediaRole

    private var index: Int {
        switch role {
        case .overlay: return 0
        case .clip: return 1
        case .background: return 3
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<4, id: \.self) { row in
                RoundedRectangle(cornerRadius: 1)
                    .fill(row == index ? AnyShapeStyle(ForegroundStyle()) : AnyShapeStyle(Palette.lineStrong))
                    .frame(width: 10, height: 2)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Cột Danh sách phát bên trái khung Media (T1.21; T1.23 đếm theo ngăn đang mở): Tất cả, các danh sách, "+ Danh sách
/// mới". Kéo media thả vào một dòng để thêm vào danh sách đó; chuột phải dòng để đổi tên, nhân bản, xoá.
private struct PlaylistColumn: View {
    @Binding var selectionRaw: String
    @Binding var folded: Bool
    let playlists: [MediaPlaylist]
    let width: CGFloat
    let allCount: Int
    /// Số media của ngăn đang mở trong từng danh sách.
    let counts: [UUID: Int]
    @Environment(AppEnvironment.self) private var environment

    private var selection: MediaListSelection {
        MediaListSelection(raw: selectionRaw)
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    folded.toggle()
                } label: {
                    Text(verbatim: folded ? "›" : "‹ Thu gọn")
                        .font(folded ? .system(size: 14) : Typography.small)
                        .foregroundStyle(Palette.text3)
                        .frame(maxWidth: .infinity, alignment: folded ? .center : .trailing)
                        .padding(.horizontal, folded ? 0 : 12)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Text(verbatim: folded ? "Mở cột danh sách phát" : "Thu gọn cột danh sách phát"))
                if !folded {
                    rows
                }
            }
            .padding(.vertical, 6)
        }
        .scrollIndicators(.never)
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .background(Palette.bgPanel)
        .overlay(alignment: .trailing) { Rectangle().fill(Palette.line).frame(width: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "Danh sách phát"))
    }

    @ViewBuilder private var rows: some View {
        PlaylistRowView(
            title: "Tất cả", meta: nil, count: allCount, isSelected: selection == .all || selection == .quick
        ) {
            selectionRaw = MediaListSelection.all.raw
        }
        Text(verbatim: "Danh sách phát")
            .font(Typography.small)
            .foregroundStyle(Palette.text3)
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 4)
        ForEach(playlists) { playlist in
            PlaylistRowView(
                title: playlist.name, meta: nil, count: counts[playlist.id] ?? 0,
                isSelected: selection.playlistID == playlist.id, isDimmed: (counts[playlist.id] ?? 0) == 0,
                onDrop: { environment.setMedia($0, inPlaylist: playlist.id, true) }
            ) {
                selectionRaw = MediaListSelection.playlist(playlist.id).raw
            }
            .contextMenu { menu(for: playlist) }
        }
        PlaylistRowView(
            title: "+ Danh sách mới", meta: nil, count: nil, isSelected: false, isSecondary: true,
            onDrop: { media in
                if let id = environment.newMediaPlaylist(items: media) {
                    selectionRaw = id.uuidString
                }
            }
        ) {
            if let id = environment.newMediaPlaylist() {
                selectionRaw = id.uuidString
            }
        }
        .help(Text(verbatim: "Tạo danh sách phát mới. Kéo media thả vào đây để tạo danh sách có sẵn media đó."))
        .padding(.top, 6)
    }

    @ViewBuilder private func menu(for playlist: MediaPlaylist) -> some View {
        let isSelected = selection.playlistID == playlist.id
        Button {
            environment.renameMediaPlaylist(playlist.id)
        } label: {
            Text(verbatim: "Đổi tên…")
        }
        Button {
            if let copy = environment.library?.duplicateMediaPlaylist(playlist.id) {
                selectionRaw = copy.id.uuidString
            }
        } label: {
            Text(verbatim: "Nhân bản")
        }
        Picker(
            selection: Binding(
                get: { playlist.endBehavior },
                set: { environment.library?.setEndBehavior($0, ofPlaylist: playlist.id) })
        ) {
            Text(verbatim: "Theo từng media").tag(PlaylistEndBehavior.perMedia)
            Text(verbatim: "Phát tiếp mục kế").tag(PlaylistEndBehavior.playNext)
            Text(verbatim: "Lặp cả danh sách").tag(PlaylistEndBehavior.loopAll)
        } label: {
            // Video phát tiếp theo danh sách cần tín hiệu hết video từ bộ phát (T1.19 PR 3): hiện chỉ áp cho âm thanh.
            Text(verbatim: "Khi phát hết (âm thanh)")
        }
        .pickerStyle(.menu)
        Divider()
        Button {
            environment.appendPlaylistToPlan(playlist.id)
        } label: {
            Text(verbatim: "Thêm cả danh sách vào Chương trình")
        }
        .disabled(playlist.items.isEmpty)
        // TD.6: mỗi ảnh, video của danh sách thành một trang của vòng.
        Button {
            environment.beginPreServiceLoop(media: playlist.items)
        } label: {
            Text(verbatim: "Tạo Vòng trước giờ nhóm từ danh sách…")
        }
        .disabled(playlist.items.isEmpty)
        Divider()
        Button {
            if environment.deleteMediaPlaylist(playlist.id), isSelected {
                selectionRaw = MediaListSelection.all.raw
            }
        } label: {
            Text(verbatim: "Xoá danh sách…")
        }
    }
}

/// Một dòng của cột Danh sách phát: tên, nhãn lớp mặc định, số mục; dòng đang chọn nền `accentSoft`, vạch trái 2.
private struct PlaylistRowView: View {
    let title: String
    let meta: String?
    let count: Int?
    let isSelected: Bool
    var isDimmed = false
    var isSecondary = false
    /// Thả media (mã dạng chữ, như ``MediaCard``) lên dòng; `nil` thì không nhận thả.
    var onDrop: (([MediaID]) -> Void)?
    let action: () -> Void
    @State private var isHovered = false
    @State private var isTargeted = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title)
                    .font(Typography.control.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if meta != nil || count != nil {
                    HStack(spacing: 4) {
                        if let meta {
                            Text(verbatim: meta)
                        }
                        Spacer(minLength: 0)
                        if let count {
                            Text(verbatim: "\(count)").font(Typography.numberSmall)
                        }
                    }
                    .font(Typography.small)
                    .foregroundStyle(Palette.text3)
                }
            }
            .foregroundStyle(isSelected || isHovered ? Palette.text : (isSecondary ? Palette.text3 : Palette.text2))
            .opacity(isDimmed && !isSelected && !isHovered ? 0.5 : 1)
            .padding(.leading, 14)
            .padding(.trailing, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Palette.accentSoft : (isHovered ? Palette.bgHover : Color.clear))
            .overlay(alignment: .leading) {
                if isSelected {
                    Rectangle().fill(Palette.accent).frame(width: 2)
                }
            }
            .overlay {
                if isTargeted {
                    Rectangle().strokeBorder(Palette.accent, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(Text(verbatim: title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .modifier(MediaDropModifier(onDrop: onDrop, isTargeted: $isTargeted))
    }
}

/// Nhận thả media (mã dạng chữ) khi có `onDrop`.
private struct MediaDropModifier: ViewModifier {
    let onDrop: (([MediaID]) -> Void)?
    @Binding var isTargeted: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if let onDrop {
            content.dropDestination(for: String.self) { values, _ in
                let media = values.map { MediaID($0) }.filter { !$0.rawValue.isEmpty }
                guard !media.isEmpty else { return false }
                onDrop(media)
                return true
            } isTargeted: {
                isTargeted = $0
            }
        } else {
            content
        }
    }
}

/// Mục của danh sách trỏ tới media đã xoá khỏi thư viện: giữ chỗ để khôi phục media thì hiện lại; chuột phải để bỏ.
private struct RemovedMediaCard: View {
    let mediaID: MediaID
    let playlistID: UUID
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Palette.bgStage
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
            Text(verbatim: "Đã xoá khỏi thư viện")
                .font(Typography.control)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
        }
        .opacity(0.7)
        .contextMenu {
            Button {
                environment.setMedia([mediaID], inPlaylist: playlistID, false)
            } label: {
                Text(verbatim: "Bỏ khỏi danh sách này")
            }
        }
        .draggable(mediaID.rawValue)
        .help(Text(verbatim: "Media này đã bị xoá khỏi thư viện. Khôi phục từ thùng rác thì hiện lại."))
    }
}

/// Thẻ media (`.mcard`): hình thu nhỏ 16:9, nhãn "Trên nền" hoặc "Trên lớp phủ", tên, thời lượng.
struct MediaCard: View {
    let info: MediaAssetInfo
    /// Các danh sách phát (menu "Danh sách phát" khi chuột phải).
    var playlists: [MediaPlaylist] = []
    /// Danh sách đang xem có thẻ này: chuột phải có "Bỏ khỏi danh sách này".
    var inPlaylist: UUID?
    /// Bấm thẻ (lên lớp của ngăn).
    let onSend: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let state = environment.show?.state
        let onBackground = state?.backgroundOverride == info.id
        let onOverlay = state?.overlayMedia == info.id
        let onClip = state?.clipMedia == info.id
        let isLive = onBackground || onOverlay || onClip
        // Tạm dừng (T1.22): huy hiệu "Tạm dừng" thay nhãn lớp.
        let isPaused =
            (onBackground && state?.isLayerMediaPaused(.background) == true)
            || (onOverlay && state?.isLayerMediaPaused(.overlay) == true)
            || (onClip && state?.isLayerMediaPaused(.clip) == true)
        let fileURL = environment.content?.mediaURL(info.id)
        let isMissing = fileURL == nil
        let thumbs = environment.mediaThumbnails
        let role = environment.mediaRole(of: info)
        VStack(alignment: .leading, spacing: 6) {
            MediaThumbnailView(info: info, isMissing: isMissing, checkerboard: role == .overlay)
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .strokeBorder(
                            isLive ? Palette.accent : (isHovered && !isMissing ? Palette.text3 : Palette.lineStrong),
                            lineWidth: isLive ? 2 : 1)
                )
                .overlay(alignment: .topTrailing) {
                    if isMissing {
                        Pill(
                            text: String(localized: "Missing file"), foreground: Palette.text2,
                            background: Palette.bgRaised
                        )
                        .padding(6)
                    } else if isPaused {
                        Pill(text: "Tạm dừng", foreground: Palette.bgWindow, background: Palette.late)
                            .padding(6)
                    } else if onBackground {
                        Pill(
                            text: String(localized: "On background"), foreground: Palette.onAccent,
                            background: Palette.accent
                        )
                        .padding(6)
                    } else if onOverlay {
                        Pill(
                            text: String(localized: "On overlay"), foreground: Palette.onAccent,
                            background: Palette.accent
                        )
                        .padding(6)
                    } else if onClip {
                        Pill(text: "Trên lớp Clip", foreground: Palette.onAccent, background: Palette.accent)
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if info.kind == .video && !isMissing {
                        LoopToggle(isOn: environment.isLooping(info)) { environment.toggleLoop(info) }
                            .padding(6)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if environment.isQuickPinned(info.id) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Palette.text2)
                            .padding(5)
                            .background(Circle().fill(Palette.bgStage.opacity(0.85)))
                            .padding(6)
                            .accessibilityLabel(Text("Pinned to the quick board"))
                    }
                }
            HStack(spacing: 6) {
                Image(systemName: info.kind == .video ? "film" : "photo")
                    .font(.system(size: 11))
                    .foregroundStyle(isLive ? Palette.accent : Palette.text3)
                    .accessibilityHidden(true)
                Text(verbatim: info.originalName)
                    .font(Typography.control)
                    .foregroundStyle(isMissing ? Palette.text3 : (isLive ? Palette.accent : Palette.text))
                    .strikethrough(isMissing)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if let duration = info.duration, info.kind == .video {
                    Text(verbatim: LibraryRows.duration(duration))
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text3)
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            onSend()
        }
        .contextMenu {
            if isLive {
                let target: MediaTarget = onClip ? .clip : (onOverlay ? .overlay : .background)
                if environment.canPauseMedia(on: target) {
                    Button {
                        environment.toggleMediaPause(on: target)
                    } label: {
                        Text(verbatim: isPaused ? "Phát tiếp" : "Tạm dừng")
                    }
                }
                Button {
                    environment.restartMedia(on: target)
                } label: {
                    Text(verbatim: "Phát lại từ đầu")
                }
                Divider()
            }
            if let role, !isLive {
                Button {
                    onSend()
                } label: {
                    Text(verbatim: "Lên \(MediaRoleTab(role: role).title) ngay")
                }
                .disabled(isMissing)
            }
            if let role {
                Menu {
                    ForEach(MediaRole.allCases, id: \.self) { choice in
                        Button {
                            environment.setMediaRole([info.id], choice)
                        } label: {
                            Text(verbatim: MediaRoleTab(role: choice).title + (choice == role ? " (đang ở đây)" : ""))
                        }
                        .disabled(choice == role)
                    }
                } label: {
                    Text(verbatim: "Chuyển sang")
                }
                Divider()
            }
            if info.kind == .video {
                Toggle(
                    "Loop when it ends",
                    isOn: Binding(get: { environment.isLooping(info) }, set: { _ in environment.toggleLoop(info) })
                )
                .disabled(isMissing)
                thumbnailMenu.disabled(isMissing)
            }
            if info.kind != .audio {
                Button {
                    environment.beginPreServiceLoop(media: [info.id])
                } label: {
                    Text(verbatim: "Tạo Vòng trước giờ nhóm…")
                }
            }
            Menu {
                ForEach(playlists) { playlist in
                    Toggle(
                        isOn: Binding(
                            get: { playlist.items.contains(info.id) },
                            set: { environment.setMedia([info.id], inPlaylist: playlist.id, $0) })
                    ) {
                        Text(verbatim: playlist.name)
                    }
                }
                if !playlists.isEmpty {
                    Divider()
                }
                Button {
                    environment.newMediaPlaylist(items: [info.id])
                } label: {
                    Text(verbatim: "Danh sách mới…")
                }
            } label: {
                Text(verbatim: "Danh sách phát")
            }
            if let inPlaylist {
                Button {
                    environment.setMedia([info.id], inPlaylist: inPlaylist, false)
                } label: {
                    Text(verbatim: "Bỏ khỏi danh sách này")
                }
            }
            Divider()
            Button {
                if let item = environment.planItem(for: LibraryRows.row(for: info)) {
                    environment.appendToPlan(item)
                }
            } label: {
                Text(verbatim: "Thêm vào chương trình")
            }
            .disabled(isMissing || environment.activePlan == nil)
            if environment.isQuickPinned(info.id) {
                Button("Unpin from the quick board") { environment.toggleQuickPin(info.id, layer: .background) }
            } else {
                Button("Pin to the quick board") {
                    environment.toggleQuickPin(info.id, layer: role == .overlay ? .overlay : .background)
                }
            }
        }
        .help(Text(verbatim: info.originalName))
        .draggable(info.id.rawValue)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isLive ? [.isButton, .isSelected] : .isButton)
        .onAppear {
            thumbs.request(info, file: fileURL, libraryRoot: environment.library?.root)
        }
    }
}

/// Menu "Ảnh đại diện" của thẻ video: lấy khung đang chiếu, lấy khung ở một mốc, chọn ảnh từ tệp, dùng lại mặc định.
extension MediaCard {
    @ViewBuilder var thumbnailMenu: some View {
        Menu {
            if let position = environment.liveMediaPosition(of: info.id) {
                Button {
                    environment.setMediaThumbnail(info, frameAt: position)
                } label: {
                    Text(verbatim: "Lấy khung đang chiếu (\(MediaThumbnailMarks.clock(position)))")
                }
            }
            ForEach(MediaThumbnailMarks.marks(duration: info.duration), id: \.self) { mark in
                Button {
                    environment.setMediaThumbnail(info, frameAt: mark)
                } label: {
                    Text(verbatim: "Lấy khung ở \(MediaThumbnailMarks.clock(mark))")
                }
            }
            Button {
                environment.chooseMediaThumbnailImage(info)
            } label: {
                Text(verbatim: "Chọn ảnh từ tệp…")
            }
            Divider()
            Button {
                environment.resetMediaThumbnail(info)
            } label: {
                Text(verbatim: "Dùng lại ảnh mặc định (giây thứ 3)")
            }
            .disabled(!environment.mediaThumbnails.isCustom(info.id))
        } label: {
            Text(verbatim: "Ảnh đại diện")
        }
    }
}

/// Hình thu nhỏ 16:9 của một media; chưa có ảnh thì nền tối với biểu tượng loại.
struct MediaThumbnailView: View {
    let info: MediaAssetInfo
    var isMissing = false
    /// Nền ô cờ (ngăn Lớp phủ, T1.23) để thấy phần trong suốt.
    var checkerboard = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let thumbs = environment.mediaThumbnails
        let _ = thumbs.revision
        ZStack {
            Palette.bgStage
            if checkerboard && !isMissing {
                CheckerboardView()
            }
            if let image = thumbs.image(for: info.id), !isMissing {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: (thumbs.hasAlpha(info.id) ?? false) ? .fit : .fill)
            } else {
                Image(systemName: isMissing ? "exclamationmark.triangle" : (info.kind == .video ? "film" : "photo"))
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
            }
            if thumbs.settingCustom.contains(info.id) {
                ProgressView().controlSize(.small)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if thumbs.customFailed.contains(info.id) {
                Pill(text: "Không lấy được ảnh", foreground: Palette.text2, background: Palette.bgRaised)
                    .padding(6)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
    }
}

/// Nền ô cờ 6 điểm, hai sắc xám tối (mẫu `.is-alpha`).
private struct CheckerboardView: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 6
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.115)))
            var path = Path()
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = row % 2 == 0 ? 0 : cell
                while x < size.width {
                    path.addRect(CGRect(x: x, y: y, width: cell, height: cell))
                    x += cell * 2
                }
                y += cell
                row += 1
            }
            context.fill(path, with: .color(Color(white: 0.17)))
        }
        .accessibilityHidden(true)
    }
}

/// Thẻ Nguồn Zoom trong ngăn Nền: bấm là bật, tắt (cùng việc với `F5`).
struct ZoomSourceCard: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let isLive = environment.isZoomSourceLive
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Palette.bgStage
                if let image = environment.zoomSource.previewImage {
                    Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "person.3").font(.system(size: 18, weight: .light)).foregroundStyle(Palette.text3)
                        .accessibilityHidden(true)
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(
                        isLive ? Palette.accent : (isHovered ? Palette.text3 : Palette.lineStrong),
                        lineWidth: isLive ? 2 : 1)
            )
            .overlay(alignment: .topTrailing) {
                if isLive {
                    Pill(
                        text: String(localized: "On background"), foreground: Palette.onAccent,
                        background: Palette.accent
                    )
                    .padding(6)
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "person.3").font(.system(size: 11)).foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
                Text("Zoom source").font(Typography.control).foregroundStyle(isLive ? Palette.accent : Palette.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                KeyCap(keys: "F5", bare: true)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
            if hovering { Task { await environment.zoomSource.refreshPreview() } }
        }
        .onTapGesture { Task { await environment.toggleZoomSource() } }
        .help(Text("Turn the Zoom source on or off as the background") + Text(verbatim: " (F5)"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isLive ? [.isButton, .isSelected] : .isButton)
    }
}

/// Dải Bảng bấm nhanh dưới đầu khung Media (TD.7; T1.23 thành dải gọn chung cho mọi ngăn): chín ô cùng cỡ, `⌃1` đến
/// `⌃9`, tên ô ở chú giải khi rê chuột.
private struct QuickBoardStrip: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let slots = environment.quickSlots
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Quick board").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                Text("⌃1 to ⌃9").font(Typography.caption).foregroundStyle(Palette.text3)
            }
            .fixedSize()
            if slots.isEmpty {
                Text("Media in today's service plan appears here. Right-click a media card to pin it.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 6) {
                    ForEach(0..<QuickBoardResolver.rowSize, id: \.self) { index in
                        if let slot = slots.first(where: { $0.index == index }) {
                            QuickSlotCard(slot: slot, compact: true)
                        } else {
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(Palette.line, lineWidth: 1)
                                .aspectRatio(16 / 9, contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .help(Text(verbatim: "Ô trống: chuột phải thẻ media, Ghim vào Bảng bấm nhanh"))
                        }
                    }
                }
                .frame(maxWidth: 760)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Palette.bgWindow)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// Một ô của Bảng bấm nhanh.
private struct QuickSlotCard: View {
    let slot: QuickBoardResolver.Slot
    /// Dải gọn: không có dòng tên dưới hình.
    var compact = false
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let title = Self.title(for: slot, environment: environment)
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                Palette.bgStage
                content
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(
                        slot.isActive ? Palette.accent : (isHovered ? Palette.text3 : Palette.lineStrong),
                        lineWidth: slot.isActive ? 2 : 1)
            )
            .overlay(alignment: .topLeading) {
                Text(verbatim: "⌃\(slot.index + 1)")
                    .font(Typography.numberSmall)
                    .foregroundStyle(Palette.text)
                    .padding(.horizontal, 4)
                    .frame(height: 16)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Palette.bgStage.opacity(0.85)))
                    .padding(4)
            }
            .overlay(alignment: .bottomTrailing) {
                if let role = slotRole {
                    LayerGlyph(role: role)
                        .foregroundStyle(Palette.text)
                        .padding(.horizontal, 3).frame(height: 14)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Palette.bgStage.opacity(0.85)))
                        .padding(3)
                }
            }
            if !compact {
                HStack(spacing: 4) {
                    Text(verbatim: title)
                        .font(Typography.small)
                        .foregroundStyle(
                            slot.isActive ? Palette.accent : (slot.isAvailable ? Palette.text2 : Palette.text3)
                        )
                        .strikethrough(!slot.isAvailable)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if slot.isPinned {
                        Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(Palette.text3)
                            .accessibilityLabel(Text("Pinned"))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .opacity(slot.isAvailable ? 1 : 0.55)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { environment.runQuickSlot(slot.index) }
        // Kéo ô media lên hàng Lớp phủ, Clip, Nền của ô Lớp như thẻ media bên dưới (thử trên Mac 2026-12-03).
        .draggableMedia(mediaID)
        .help(Text(verbatim: "\(title) (⌃\(slot.index + 1))"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(slot.isActive ? [.isButton, .isSelected] : .isButton)
    }

    private var mediaID: String? {
        if case .media(let id, _) = slot.item.target { return id.rawValue }
        return nil
    }

    /// Ngăn của media trong ô (biểu tượng tầng ở góc). Ô âm thanh, trang, bài, Thao tác nhanh: `nil`.
    private var slotRole: MediaRole? {
        guard case .media(let id, let layer) = slot.item.target, layer != .audio,
            let info = environment.library?.media[id]
        else { return nil }
        if info.role == nil && layer == .overlay { return .overlay }
        return environment.mediaRole(of: info)
    }

    @ViewBuilder private var content: some View {
        switch slot.item.target {
        case .media(let id, _):
            if let info = environment.library?.media[id] {
                MediaThumbnailView(info: info, isMissing: !slot.isAvailable)
                    .onAppear {
                        environment.mediaThumbnails.request(
                            info, file: environment.content?.mediaURL(id), libraryRoot: environment.library?.root)
                    }
            } else {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.text3)
            }
        case .slide, .document:
            Image(systemName: "text.alignleft").font(.system(size: 16, weight: .light)).foregroundStyle(Palette.text3)
        case .macro:
            Image(systemName: "bolt").font(.system(size: 16, weight: .light)).foregroundStyle(Palette.text3)
        }
    }

    @MainActor static func title(for slot: QuickBoardResolver.Slot, environment: AppEnvironment) -> String {
        if let title = slot.item.title, !title.isEmpty {
            return title
        }
        switch slot.item.target {
        case .media(let id, _):
            return environment.library?.media[id]?.originalName ?? String(localized: "Missing file")
        case .slide(let document, _), .document(let document):
            return environment.library?.presentations[document]?.title ?? String(localized: "Missing")
        case .macro(let id):
            return environment.content?.macro(id)?.name ?? String(localized: "Missing")
        }
    }
}

/// Danh sách âm thanh của khung Media (T1.18): bấm là phát ngay (mờ chéo bản đang phát), `⌥` bấm thêm vào hàng chờ.
private struct AudioList: View {
    let items: [MediaAssetInfo]
    /// Danh sách phát đang xem: bấm một bản thì phát tiếp hoặc lặp theo danh sách (T1.21), kéo dòng để đổi thứ tự.
    var playlistID: UUID?
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let state = environment.show?.state
        VStack(alignment: .leading, spacing: 6) {
            if let playing = state?.audio {
                NowPlayingBar(playing: playing, queueCount: state?.audioQueue.count ?? 0)
            }
            ForEach(items) { info in
                AudioRow(
                    info: info, isPlaying: state?.audio?.mediaID == info.id,
                    queuePosition: state?.audioQueue.firstIndex(of: info.id), playlistID: playlistID)
            }
            if items.isEmpty {
                Text("No audio files. Import MP3, M4A or WAV into the library.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .padding(.vertical, 12)
            }
        }
    }
}

/// Bản đang phát: tạm dừng, lặp, mờ dần.
private struct NowPlayingBar: View {
    let playing: AudioLayerState
    let queueCount: Int
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let name = environment.library?.media[playing.mediaID]?.originalName ?? ""
        HStack(spacing: 8) {
            Button {
                environment.toggleAudioPause()
            } label: {
                Image(systemName: playing.isPaused ? "play.fill" : "pause.fill").frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(Text(playing.isPaused ? "Resume" : "Pause") + Text(verbatim: " (⌥Space)"))
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name).font(Typography.controlStrong).lineLimit(1).truncationMode(.middle)
                Group {
                    if playing.fadeOutUntil != nil {
                        Text("Fading out")
                    } else if queueCount > 0 {
                        Text("\(queueCount) in queue")
                    } else {
                        Text(playing.loop ? "Playing on loop" : "Playing")
                    }
                }
                .font(Typography.caption).foregroundStyle(Palette.text3)
            }
            Spacer(minLength: 4)
            Button {
                environment.clearAudio()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "speaker.slash").font(.system(size: 11))
                    KeyCap(keys: "F4", bare: true)
                }
                .frame(height: 24)
                .padding(.horizontal, 4)
            }
            .buttonStyle(.plain)
            .help(Text("Fade out the music") + Text(verbatim: " (F4, ⇧F4)"))
        }
        .foregroundStyle(Palette.text)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.accentSoft))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.accentLine, lineWidth: 1))
    }
}

/// Một tệp âm thanh.
private struct AudioRow: View {
    let info: MediaAssetInfo
    let isPlaying: Bool
    let queuePosition: Int?
    var playlistID: UUID?
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let isMissing = environment.content?.mediaURL(info.id) == nil
        HStack(spacing: 8) {
            Image(systemName: isPlaying ? "speaker.wave.2.fill" : "music.note")
                .font(.system(size: 12))
                .foregroundStyle(isPlaying ? Palette.accent : Palette.text3)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(verbatim: info.originalName)
                .font(Typography.control)
                .foregroundStyle(isMissing ? Palette.text3 : (isPlaying ? Palette.accent : Palette.text))
                .strikethrough(isMissing)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            if let queuePosition {
                Pill(
                    text: String(localized: "Queue") + " \(queuePosition + 1)", foreground: Palette.text2,
                    background: Palette.bgRaised)
            }
            if let duration = info.duration {
                Text(verbatim: LibraryRows.duration(duration))
                    .font(Typography.numberSmall)
                    .foregroundStyle(Palette.text3)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radius).fill(
                isHovered && !isMissing ? Palette.bgRaised : Palette.bgStage)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(
                isPlaying ? Palette.accent : Palette.line, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            guard !isMissing, !isPlaying else { return }
            environment.playAudio(
                info.id, inPlaylist: playlistID, enqueue: NSEvent.modifierFlags.contains(.option))
        }
        .contextMenu {
            Button("Play now") { environment.send(.playAudio(info.id, loop: false)) }
                .disabled(isMissing)
            Button("Play on loop") { environment.send(.playAudio(info.id, loop: true)) }
                .disabled(isMissing)
            Button("Add to queue") { environment.playAudioMedia(info.id, enqueue: true) }
                .disabled(isMissing)
            if let playlistID {
                Divider()
                Button {
                    environment.setMedia([info.id], inPlaylist: playlistID, false)
                } label: {
                    Text(verbatim: "Bỏ khỏi danh sách này")
                }
            }
        }
        .draggable(info.id.rawValue)
        .dropDestination(for: String.self) { values, _ in
            guard let playlistID else { return false }
            let dragged = values.map { MediaID($0) }.filter { !$0.rawValue.isEmpty && $0 != info.id }
            guard !dragged.isEmpty else { return false }
            environment.dropMedia(dragged, onto: info.id, inPlaylist: playlistID)
            return true
        }
        .help(Text(verbatim: info.originalName) + Text(verbatim: " · ") + Text("⌥-click to add to the queue"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isPlaying ? [.isButton, .isSelected] : .isButton)
    }
}

/// Nút lặp trên thẻ video (T1.19): sáng là Lặp, tối là Dừng ở khung cuối.
private struct LoopToggle: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "repeat" : "arrow.right.to.line")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isOn ? Palette.onAccent : Palette.text)
                .frame(width: 24, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 4).fill(isOn ? Palette.accent : Palette.bgStage.opacity(0.85))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(
            Text(
                isOn
                    ? "Loops when it ends. Click to stop on the last frame." : "Stops on the last frame. Click to loop."
            )
        )
        .accessibilityLabel(Text("Loop when it ends"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension View {
    /// Cho kéo một media (mã media dạng chữ, như ``MediaCard``); `nil` thì không kéo được.
    @ViewBuilder func draggableMedia(_ id: String?) -> some View {
        if let id {
            draggable(id)
        } else {
            self
        }
    }
}
