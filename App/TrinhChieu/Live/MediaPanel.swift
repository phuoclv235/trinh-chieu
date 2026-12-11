import AppKit
import CoreModel
import LibraryStore
import SwiftUI

/// Khung Media cạnh khung Trang chiếu ở chế độ Trực tiếp (mẫu `design/live.html`, bố trí A, T1.17).
///
/// Một lần bấm là lên lớp đang chọn ở công tắc "Nền | Clip | Lớp phủ", chữ trên màn giữ nguyên, lưới trang không đổi.
/// `⇧` bấm là lên lớp còn lại. Bên trái là cột Danh sách phát (T1.21, mẫu `?bt=b`): Tất cả, Bảng bấm nhanh
/// (`⌃1` đến `⌃9`, TD.7) và các danh sách bạn tạo.
struct MediaPanel: View {
    /// Ẩn khung (`⌥⌘M`).
    let onHide: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @AppStorage("live.media.filter") private var filterRaw = MediaFilter.all.rawValue
    @State private var target: MediaTarget = .background
    @State private var query = ""
    @State private var items: [MediaAssetInfo] = []
    /// Ô của danh sách phát đang chọn, theo thứ tự danh sách (kể cả media đã xoá khỏi thư viện).
    @State private var rows: [MediaPlaylistRow] = []
    /// Phần đang chọn ở cột Danh sách phát (``MediaListSelection/raw``).
    @AppStorage("live.media.list") private var listRaw = ""
    @AppStorage("live.media.listsFolded") private var listsFolded = false
    @State private var playlists: [MediaPlaylist] = []
    @State private var libraryCount = 0
    @State private var panelWidth: CGFloat = 800
    @State private var isDropTargeted = false
    @FocusState private var searchFocused: Bool

    private var filter: MediaFilter {
        MediaFilter(rawValue: filterRaw) ?? .all
    }

    /// Danh sách đã bị xoá (máy khác, thùng rác) thì về "Tất cả".
    private var selection: MediaListSelection {
        let value = MediaListSelection(raw: listRaw)
        if let id = value.playlistID, !playlists.contains(where: { $0.id == id }) {
            return .all
        }
        return value
    }

    private var currentPlaylist: MediaPlaylist? {
        selection.playlistID.flatMap { id in playlists.first { $0.id == id } }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if target == .overlay && currentPlaylist?.defaultLayer != .overlay {
                overlayHint
            }
            HStack(spacing: 0) {
                PlaylistColumn(
                    selectionRaw: $listRaw, folded: $listsFolded, playlists: playlists,
                    width: MediaPlaylistRules.columnWidth(panelWidth: panelWidth, folded: listsFolded),
                    allCount: libraryCount, onDefaultLayerChange: applyDefaultLayer)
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
                RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                    .strokeBorder(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        // Kéo tệp hoặc thư mục từ Finder vào: nhập vào thư viện (và danh sách đang chọn).
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            let playlist = selection.playlistID
            Task { await environment.reportImport(files, playlist: playlist) }
            return true
        } isTargeted: {
            isDropTargeted = $0
        }
        .task {
            environment.convertLegacyEmptyMediaGroups()
        }
        .task(id: Reload(filter: filter, query: query, list: listRaw, revision: environment.contentRevision)) {
            reload()
        }
        .onChange(of: listRaw) {
            applyDefaultLayer()
        }
    }

    @ViewBuilder private var content: some View {
        switch selection {
        case .quick:
            QuickBoardRow()
        case .all:
            QuickBoardRow()
            Hairline().padding(.vertical, 4)
            if filter != .inputs { sectionTitle }
            mediaContent(emptyTitle: "No media yet", emptyMessage: "Media you import into the library appears here.")
        case .playlist:
            if filter != .inputs { sectionTitle }
            mediaContent(
                emptyTitle: "Danh sách trống",
                emptyMessage: "Kéo media vào dòng danh sách bên trái, hoặc bấm Nhập… khi đang chọn danh sách này.")
        }
    }

    @ViewBuilder
    private func mediaContent(emptyTitle: LocalizedStringKey, emptyMessage: LocalizedStringKey) -> some View {
        if filter == .inputs {
            inputsGrid
        } else if items.isEmpty && rows.isEmpty {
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
    }

    // MARK: - Đầu khung

    /// Khung hẹp (kéo vạch giữa sang phải): bỏ chữ "Bấm để lên", ô tìm xuống dòng riêng, không tràn ngang.
    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Text("Media").font(Typography.columnTitle).foregroundStyle(Palette.text)
                    .fixedSize()
                Spacer(minLength: 8)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        Text("Click to send to").font(Typography.caption).foregroundStyle(Palette.text3)
                            .fixedSize()
                        TargetSwitch(target: $target)
                    }
                    TargetSwitch(target: $target)
                }
                IconButton(systemImage: "square.and.arrow.down", label: "Nhập media…", small: true) {
                    environment.chooseLibraryMedia(playlist: selection.playlistID)
                }
                IconButton(systemImage: "xmark", label: "Hide the media panel", shortcutHint: "⌥⌘M", small: true) {
                    onHide()
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    filterChoice
                    searchField.frame(minWidth: 160, maxWidth: 260)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 8) {
                    filterChoice
                    searchField
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var filterChoice: some View {
        SegmentedChoice(
            options: [
                .init(value: MediaFilter.all, title: String(localized: "All")),
                .init(value: MediaFilter.images, title: String(localized: "Pictures")),
                .init(value: MediaFilter.videos, title: String(localized: "Videos")),
                .init(value: MediaFilter.audio, title: String(localized: "Audio")),
                .init(value: MediaFilter.inputs, title: String(localized: "Inputs")),
            ],
            selection: Binding(get: { filter }, set: { filterRaw = $0.rawValue }),
            accessibilityTitle: Text("Media type"))
    }

    private var searchField: some View {
        SearchField(text: $query, prompt: "Search without accents", isFocused: $searchFocused, shortcut: false)
    }

    private var overlayHint: some View {
        HStack(spacing: 6) {
            Image(systemName: "square.3.layers.3d.top.filled").font(.system(size: 11)).accessibilityHidden(true)
            Text("Next click goes to the overlay, above the text. Then the switch returns to Background.")
                .lineLimit(2)
        }
        .font(Typography.caption)
        .foregroundStyle(Palette.accent)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.accentSoft)
    }

    private var sectionTitle: some View {
        HStack(spacing: 8) {
            if let playlist = currentPlaylist {
                Text(verbatim: playlist.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                    .lineLimit(1)
                if let layer = MediaPlaylistRules.layerLabel(playlist.defaultLayer) {
                    Text(verbatim: "Lên \(layer)").font(Typography.caption).foregroundStyle(Palette.text3)
                        .fixedSize()
                }
            } else {
                Text(filterTitle).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
            }
            if filter != .inputs {
                Text(verbatim: String(format: String(localized: "%lld items"), max(items.count, rows.count)))
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                    .fixedSize()
            }
            Spacer(minLength: 0)
            if currentPlaylist != nil, filter != .inputs, rows.count > 1 {
                Text(verbatim: "Kéo thẻ để đổi thứ tự").font(Typography.caption).foregroundStyle(Palette.text3)
                    .lineLimit(1)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var filterTitle: LocalizedStringKey {
        switch filter {
        case .all: return "All"
        case .images: return "Pictures"
        case .videos: return "Videos"
        case .audio: return "Audio"
        case .inputs: return "Inputs"
        }
    }

    // MARK: - Lưới

    private static let columns = [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 12, alignment: .top)]

    @ViewBuilder private var mediaGrid: some View {
        if filter == .audio {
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
                    MediaCard(info: info, playlists: playlists) { shift in
                        send(info, shift: shift)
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
                MediaCard(info: info, playlists: playlists, inPlaylist: playlist.id) { shift in
                    send(info, shift: shift)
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

    private var inputsGrid: some View {
        InputSourcesSection(columns: Self.columns)
    }

    private func send(_ info: MediaAssetInfo, shift: Bool) {
        guard environment.content?.mediaURL(info.id) != nil else { return }
        // Bấm media đang chiếu (ở bất kỳ lớp nào): phát lại từ đầu ở lớp đó; đang tạm dừng thì phát tiếp (T1.22).
        if !shift, let state = environment.show?.state {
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
        let alpha = environment.mediaThumbnails.hasAlpha(info.id) ?? false
        let chosen = MediaPanelRules.target(switch: target, shift: shift, hasAlpha: alpha)
        if environment.putMedia(info.id, on: chosen) {
            // Danh sách có lớp mặc định Lớp phủ: công tắc ở lại Lớp phủ (bạn chọn danh sách này để phủ).
            let keep = currentPlaylist?.defaultLayer == .overlay
            target = MediaPanelRules.switchAfterSend(target, sent: chosen, keepOverlay: keep)
        }
    }

    /// Chọn danh sách có lớp mặc định: công tắc "Bấm để lên" tự chuyển theo; danh sách Âm thanh thì lọc Âm thanh.
    private func applyDefaultLayer() {
        guard let id = selection.playlistID, let playlist = environment.library?.mediaPlaylists[id] else { return }
        if let layer = MediaTarget(playlistLayer: playlist.defaultLayer) {
            target = layer
            if filter == .audio {
                filterRaw = MediaFilter.all.rawValue
            }
        } else if playlist.defaultLayer == .audio {
            filterRaw = MediaFilter.audio.rawValue
        }
    }

    // MARK: - Nạp

    private struct Reload: Equatable {
        let filter: MediaFilter
        let query: String
        let list: String
        let revision: Int
    }

    private func reload() {
        guard let library = environment.library else {
            items = []
            rows = []
            playlists = []
            libraryCount = 0
            return
        }
        playlists = library.sortedMediaPlaylists
        libraryCount = library.media.count
        if let id = MediaListSelection(raw: listRaw).playlistID, let playlist = library.mediaPlaylists[id] {
            rows = MediaPlaylistRules.filter(playlist.items, media: library.media, filter: filter, query: query)
            items = rows.compactMap(\.info)
        } else {
            rows = []
            items = MediaPanelRules.filter(Array(library.media.values), filter: filter, query: query)
        }
    }
}

/// Cột Danh sách phát bên trái khung Media (T1.21, mẫu `?bt=b`): Tất cả, Bảng bấm nhanh, các danh sách, "+ Danh sách
/// mới". Kéo media thả vào một dòng để thêm vào danh sách đó; chuột phải dòng để đổi tên, đặt lớp mặc định, xoá.
private struct PlaylistColumn: View {
    @Binding var selectionRaw: String
    @Binding var folded: Bool
    let playlists: [MediaPlaylist]
    let width: CGFloat
    let allCount: Int
    let onDefaultLayerChange: () -> Void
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
        PlaylistRowView(title: "Tất cả", meta: nil, count: allCount, isSelected: selection == .all) {
            selectionRaw = MediaListSelection.all.raw
        }
        PlaylistRowView(
            title: "Bảng bấm nhanh", meta: "⌃1–9", count: environment.quickSlots.count,
            isSelected: selection == .quick
        ) {
            selectionRaw = MediaListSelection.quick.raw
        }
        Text(verbatim: "Danh sách phát")
            .font(Typography.small)
            .foregroundStyle(Palette.text3)
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 4)
        ForEach(playlists) { playlist in
            PlaylistRowView(
                title: playlist.name, meta: MediaPlaylistRules.layerLabel(playlist.defaultLayer),
                count: playlist.items.count, isSelected: selection.playlistID == playlist.id,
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
                get: { playlist.defaultLayer },
                set: { layer in
                    environment.library?.setDefaultLayer(layer, ofPlaylist: playlist.id)
                    if isSelected { onDefaultLayerChange() }
                })
        ) {
            Text(verbatim: "Theo công tắc").tag(PlaylistLayer?.none)
            ForEach(PlaylistLayer.allCases, id: \.self) { layer in
                Text(verbatim: MediaPlaylistRules.layerLabel(layer) ?? "").tag(PlaylistLayer?.some(layer))
            }
        } label: {
            Text(verbatim: "Lớp mặc định")
        }
        .pickerStyle(.menu)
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

/// Công tắc đích "Nền | Lớp phủ" (`.seg` có phím).
private struct TargetSwitch: View {
    @Binding var target: MediaTarget

    var body: some View {
        HStack(spacing: 0) {
            segment(.background, title: "Background", key: "B")
            Rectangle().fill(Palette.lineStrong).frame(width: 1)
            segment(.clip, title: "Clip", key: "C")
            Rectangle().fill(Palette.lineStrong).frame(width: 1)
            segment(.overlay, title: "Overlay", key: "O")
        }
        .frame(height: Metrics.controlHeightSmall + 4)
        .background(Palette.bgRaised)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Layer a click sends media to"))
    }

    private func segment(_ value: MediaTarget, title: LocalizedStringKey, key: String) -> some View {
        let selected = value == target
        return Button {
            target = value
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(selected ? Typography.controlStrong : Typography.control)
                    .foregroundStyle(selected ? Palette.text : Palette.text2)
                KeyCap(keys: key)
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(selected ? Palette.bgPressed : Color.clear)
            .overlay(alignment: .bottom) {
                if selected {
                    Rectangle().fill(Palette.accent).frame(height: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Thẻ media (`.mcard`): hình thu nhỏ 16:9, nhãn "Trên nền" hoặc "Trên lớp phủ", tên, thời lượng.
struct MediaCard: View {
    let info: MediaAssetInfo
    /// Các danh sách phát (menu "Danh sách phát" khi chuột phải).
    var playlists: [MediaPlaylist] = []
    /// Danh sách đang xem có thẻ này: chuột phải có "Bỏ khỏi danh sách này".
    var inPlaylist: UUID?
    /// Bấm; tham số là `⇧` có được giữ không.
    let onSend: (Bool) -> Void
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
        let alpha = thumbs.hasAlpha(info.id) ?? false
        VStack(alignment: .leading, spacing: 6) {
            MediaThumbnailView(info: info, isMissing: isMissing)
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
                .overlay(alignment: .bottomTrailing) {
                    if alpha && !isLive {
                        Label("Overlay", systemImage: "square.3.layers.3d.top.filled")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.text)
                            .padding(.horizontal, 6)
                            .frame(height: 20)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgStage.opacity(0.85)))
                            .padding(6)
                            .help(
                                Text("Transparent picture: goes to the overlay by default. ⇧-click for the background.")
                            )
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
            onSend(NSEvent.modifierFlags.contains(.shift))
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
            Button("Send to background") { environment.putMedia(info.id, on: .background) }
                .disabled(isMissing)
            Button("Send to overlay") { environment.putMedia(info.id, on: .overlay) }
                .disabled(isMissing)
            Button {
                environment.putMedia(info.id, on: .clip)
            } label: {
                Text(verbatim: "Chiếu ở lớp Clip (trên chữ)")
            }
            .disabled(isMissing)
            if info.kind == .video {
                Toggle(
                    "Loop when it ends",
                    isOn: Binding(get: { environment.isLooping(info) }, set: { _ in environment.toggleLoop(info) })
                )
                .disabled(isMissing)
                thumbnailMenu.disabled(isMissing)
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
                    environment.toggleQuickPin(info.id, layer: alpha ? .overlay : .background)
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
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let thumbs = environment.mediaThumbnails
        let _ = thumbs.revision
        ZStack {
            Palette.bgStage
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

/// Thẻ Nguồn Zoom trong bộ lọc "Nguồn vào": bấm là bật, tắt (cùng việc với `F5`).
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

/// Bảng bấm nhanh ở đầu khung Media (TD.7 gộp hàng "Hay dùng" của T1.17): chín ô, `⌃1` đến `⌃9`.
private struct QuickBoardRow: View {
    @Environment(AppEnvironment.self) private var environment

    private static let columns = [GridItem(.adaptive(minimum: 104, maximum: 180), spacing: 10, alignment: .top)]

    var body: some View {
        let slots = environment.quickSlots
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Quick board").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                Text("⌃1 to ⌃9").font(Typography.caption).foregroundStyle(Palette.text3)
                Spacer(minLength: 0)
            }
            if slots.isEmpty {
                Text("Media in today's service plan appears here. Right-click a media card to pin it.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 10) {
                    ForEach(slots, id: \.index) { slot in
                        QuickSlotCard(slot: slot)
                    }
                }
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
    }
}

/// Một ô của Bảng bấm nhanh.
private struct QuickSlotCard: View {
    let slot: QuickBoardResolver.Slot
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
                if case .media(_, .overlay) = slot.item.target {
                    Text("Overlay").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.text)
                        .padding(.horizontal, 4).frame(height: 16)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Palette.bgStage.opacity(0.85)))
                        .padding(4)
                }
            }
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
