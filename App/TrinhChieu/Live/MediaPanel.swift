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
    /// Khung đang nhận phím (``LivePaneKey``): ô chọn bằng phím có viền cam.
    var hasKeys = false
    /// Ẩn khung (`⌥⌘M`).
    let onHide: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @AppStorage("live.media.tab") private var tabRaw = MediaRoleTab.background.rawValue
    /// Chữ trong ô Tìm mọi thứ (`⌘F`, T1.25 PR 5). Có chữ thì kết quả gom nhóm thay lưới thẻ.
    @State private var query = ""
    @State private var everything: EverythingResult = .empty
    /// Chữ tìm mà `everything` là kết quả của nó (G4: ↩ ngay sau khi gõ không được chạy kết quả của chữ cũ).
    @State private var everythingQuery = ""
    /// Chữ bộ gõ đang ghép trong ô tìm (``MarkedTextProbe``); `nil` khi không ghép.
    @State private var composing: String?
    /// Nhóm "Gần nghĩa" (TA.5 PR 3), tìm sau kết quả khớp chữ.
    @State private var related: RelatedResult = .empty
    /// Công tắc "Tìm theo nghĩa" (nhớ theo máy, mặc định bật: chạy hoàn toàn trên máy).
    @AppStorage(EverythingResults.meaningKey) private var searchesMeaning = true
    /// Dòng kết quả đang chọn bằng phím mũi tên.
    @State private var selectedResult: String?
    @State private var items: [MediaAssetInfo] = []
    /// Ô của danh sách phát đang chọn, theo thứ tự danh sách (kể cả media đã xoá khỏi thư viện).
    @State private var rows: [MediaPlaylistRow] = []
    /// Phần đang chọn ở cột Danh sách phát (``MediaListSelection/raw``), nhớ riêng từng ngăn (``MediaListMemory``).
    @AppStorage("live.media.lists") private var listsRaw = ""
    /// Giá trị chung trước khi nhớ theo ngăn (chỉ đọc làm mặc định).
    @AppStorage("live.media.list") private var legacyListRaw = ""
    @AppStorage("live.media.listsFolded") private var listsFolded = false
    /// Ngăn "Nguồn vào" đang mở thay cho ngăn media (Phuoc 2026-12-20 chọn phương án B).
    @AppStorage(InputSourcesSection.tabOpenKey) private var inputsOpen = false
    @State private var playlists: [MediaPlaylist] = []
    /// Số media mỗi ngăn trong phạm vi đang xem (cả thư viện hoặc danh sách đang chọn), không tính chữ tìm.
    @State private var tabCounts: [MediaRoleTab: Int] = [:]
    /// Số media của ngăn đang mở trong từng danh sách phát.
    @State private var playlistCounts: [UUID: Int] = [:]
    @State private var libraryTabCount = 0
    @State private var panelWidth: CGFloat = 800
    @State private var isDropTargeted = false
    /// Bề rộng thẻ đã kéo trong lần mở này, theo ngăn (đọc lại từ cài đặt máy khi chưa có).
    @State private var cardWidths: [MediaRoleTab: Double] = [:]
    /// Tăng để ô tìm ở ngăn kéo dưới nhận con trỏ (ô tìm giữ `FocusState` riêng vì nằm ngoài cây của khung).
    @State private var searchFocusTick = 0
    /// Ô tìm đang mở. Đóng thì ngăn kéo chỉ còn biểu tượng kính lúp (Phuoc 2026-12-20 "thay bằng icon"); bấm hoặc
    /// `⌘F` mở ô, ô trống mà mất con trỏ thì thu về biểu tượng.
    @State private var isSearchOpen = false
    /// "Về đang chiếu" (`⌃⌘L`): thẻ chờ cuộn tới khi lưới có nó.
    @State private var revealScroll: MediaID?
    /// Thẻ đang nháy viền sau khi về.
    @State private var revealFlash: MediaID?
    /// Ô chọn bằng mũi tên khi khung nhận phím; `↩` mới lên màn.
    @State private var keySelection: MediaID?
    /// Ngăn Thùng rác đang mở thay phần lưới (Phuoc chọn A 2026-12-29, mẫu `design/media-trash.html`).
    @State private var trashOpen = false
    /// Chỉ hiện thẻ thiếu tệp của ngăn đang mở (chip "n tệp thiếu", Phuoc 2026-12-30).
    @State private var missingOnly = false
    /// Thẻ của ngăn đang mở mà tệp không còn trên ổ (tính lại mỗi lần nạp).
    @State private var missingIDs: Set<MediaID> = []
    /// Hộp xác nhận xoá nhiều thẻ.
    @State private var bulkDelete: MediaBulkDelete?
    @State private var bulkNote: String?
    /// Tìm lại tệp thiếu trong một thư mục (ở nền, dừng được).
    @State private var relinkSearch = MediaRelinkSearch()

    private var tab: MediaRoleTab {
        MediaRoleTab(rawValue: tabRaw) ?? .background
    }

    /// Phần đang chọn ở cột Danh sách phát của ngăn đang mở.
    private var listRaw: String {
        get { MediaListMemory.value(listsRaw, tab: tab, legacy: legacyListRaw) }
        nonmutating set { listsRaw = MediaListMemory.setting(listsRaw, tab: tab, to: newValue) }
    }

    private var listBinding: Binding<String> {
        Binding(get: { listRaw }, set: { listRaw = $0 })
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

    private var cardWidth: Double {
        cardWidths[tab] ?? MediaCardZoom.width(tab)
    }

    private func setCardWidth(_ value: Double) {
        let width = MediaCardZoom.clamp(value)
        cardWidths[tab] = width
        UserDefaults.standard.set(width, forKey: MediaCardZoom.key(tab))
    }

    /// Lưới thẻ theo bề rộng thẻ của ngăn đang mở.
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: cardWidth, maximum: cardWidth * 1.3), spacing: 12, alignment: .top)]
    }

    private var currentPlaylist: MediaPlaylist? {
        selection.playlistID.flatMap { id in playlists.first { $0.id == id } }
    }

    var body: some View {
        if trashOpen {
            MediaTrashPane(onClose: { trashOpen = false }, onHide: onHide)
                .onAppear { environment.mediaSelection.end() }
                .onReceive(NotificationCenter.default.publisher(for: .mediaTrashOpen)) { _ in trashOpen = true }
        } else {
            selectionHandling(panel)
                .onReceive(NotificationCenter.default.publisher(for: .mediaTrashOpen)) { _ in trashOpen = true }
        }
    }

    /// Chọn nhiều, xoá nhiều, tìm lại tệp (Phuoc 2026-12-30): tách khỏi chuỗi modifier của `panel` để trình biên dịch
    /// kiểm kiểu kịp.
    private func selectionHandling(_ content: some View) -> some View {
        selectionAlerts(content)
            .onChange(of: listRaw) { picks.clear() }
            .onChange(of: inputsOpen) { if inputsOpen { picks.end() } }
            // Thẻ không còn hiện hay vừa lên màn thì bỏ dấu chọn.
            .onChange(of: visibleOrder) { picks.keep(only: visibleOrder, locked: lockedIDs) }
            .onChange(of: lockedIDs) { picks.keep(only: visibleOrder, locked: lockedIDs) }
            .onChange(of: missingIDs.isEmpty) { _, empty in if empty { missingOnly = false } }
            .onChange(of: picks.isActive, initial: true) { _, active in installSelectionKeys(active) }
            .onChange(of: picks.deleteRequested) { _, asked in
                guard asked else { return }
                picks.deleteRequested = false
                askBulkDelete()
            }
            .onDisappear {
                picks.end()
                MediaSelectionKeys.handler = nil
            }
            .onReceive(NotificationCenter.default.publisher(for: .mediaSelectAll)) { _ in
                picks.selectAll(visibleOrder, locked: lockedIDs)
            }
    }

    /// Hộp xác nhận xoá nhiều, báo lỗi xoá, kết quả tìm lại tệp.
    private func selectionAlerts(_ content: some View) -> some View {
        content
            .alert(
                Text(verbatim: MediaDeleteText.title(count: bulkDelete?.ids.count ?? 0)),
                isPresented: Binding(get: { bulkDelete != nil }, set: { if !$0 { bulkDelete = nil } })
            ) {
                Button(role: .destructive) {
                    guard let request = bulkDelete else { return }
                    Task {
                        bulkNote = await environment.deleteMedia(request.ids)
                        if bulkNote == nil { picks.end() }
                    }
                } label: {
                    Text(verbatim: UIText.s("Xoá %@ tệp", "\(bulkDelete?.ids.count ?? 0)"))
                }
                Button(role: .cancel) {
                } label: {
                    Text("Giữ lại")
                }
            } message: {
                Text(
                    verbatim: MediaDeleteText.message(
                        names: bulkDelete?.names ?? [], usedCount: bulkDelete?.usedCount ?? 0))
            }
            .alert(
                Text("Chưa xoá được media"),
                isPresented: Binding(get: { bulkNote != nil }, set: { if !$0 { bulkNote = nil } })
            ) {
                Button(role: .cancel) {
                } label: {
                    Text("Đóng")
                }
            } message: {
                Text(verbatim: bulkNote ?? "")
            }
            .alert(
                Text("Tìm lại tệp"),
                isPresented: Binding(
                    get: { relinkSearch.result != nil }, set: { if !$0 { relinkSearch.result = nil } })
            ) {
                Button(role: .cancel) {
                } label: {
                    Text("Đóng")
                }
            } message: {
                Text(verbatim: relinkSearch.result ?? "")
            }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            header
            if missingOnly && !isSearching && !inputsOpen {
                missingBar
            }
            QuickBoardStrip()
            if isSearching {
                EverythingResults(
                    result: everything, related: related, searchesMeaning: $searchesMeaning,
                    selectedID: selectedResult
                ) { row, secondary in
                    perform(row, secondary: secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else if inputsOpen {
                ScrollView {
                    InputSourcesSection(columns: columns)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                        .thinScrollers()
                }
                .scrollIndicators(.visible)
            } else {
                HStack(spacing: 0) {
                    PlaylistColumn(
                        selectionRaw: listBinding, folded: $listsFolded, playlists: playlists, layer: tab.playlistLayer,
                        width: MediaPlaylistRules.columnWidth(panelWidth: panelWidth, folded: listsFolded),
                        allCount: libraryTabCount, counts: playlistCounts)
                    VStack(spacing: 0) {
                        // Thanh đang phát ghim trên ô cuộn: cuộn danh sách dài vẫn thấy và bấm được (Phuoc 2026-12-30).
                        if tab == .audio, let playing = environment.show?.state.audio {
                            NowPlayingBar(playing: playing, queueCount: environment.show?.state.audioQueue.count ?? 0)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Palette.bgPanel)
                                .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
                                .zIndex(1)
                        }
                        ScrollViewReader { proxy in
                            ScrollView {
                                VStack(alignment: .leading, spacing: 0) {
                                    content
                                }
                                .padding(.horizontal, 16)
                                .padding(.bottom, 16)
                                .thinScrollers()
                            }
                            // Thanh cuộn luôn giữ chỗ: với "Luôn hiện thanh cuộn" của macOS, thanh cuộn tự ẩn hiện
                            // làm lưới co giãn đổi số cột, đổi chiều cao, lại ẩn hiện thanh cuộn: vòng lặp bố cục làm
                            // app tự thoát (2026-12-10).
                            .scrollIndicators(.visible)
                            // "Về đang chiếu": thẻ có trong lưới (ngay, hoặc sau khi đổi ngăn nạp xong) thì cuộn tới.
                            .onChange(of: revealScroll) { scrollToRevealed(proxy) }
                            .onChange(of: items.map(\.id)) { scrollToRevealed(proxy) }
                        }
                    }
                }
            }
            // Thanh chọn ở đáy, sát nút Chọn: bấm là thấy ngay hướng dẫn (Phuoc 2026-12-31 "Nút Chọn bấm vào thì thẻ hiện
            // hướng dẫn ở đáy khung luôn"); trước đây nằm dưới đầu khung, xa nút nên dễ không thấy.
            if picks.isActive && !isSearching && !inputsOpen {
                selectionBar
            }
            mediaFooter
        }
        .background(Palette.bgPanel)
        .overlay(alignment: .bottom) {
            if let name = environment.mediaDeletedNotice {
                MediaDeletedToast(
                    message: name,
                    onOpen: {
                        environment.mediaDeletedNotice = nil
                        trashOpen = true
                    },
                    onUndo: { _ = environment.undoMediaDelete() }
                )
                .padding(
                    .bottom,
                    16 + LiveCenterDrawer.height
                        + (picks.isActive && !isSearching && !inputsOpen ? Self.selectionBarHeight : 0)
                )
                .task(id: name) {
                    try? await Task.sleep(for: .seconds(6))
                    if environment.mediaDeletedNotice == name { environment.mediaDeletedNotice = nil }
                }
            }
        }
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
                    Text(verbatim: UIText.s("Thả vào ngăn %@", "\(tab.title)"))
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
            // Gói mang đi thả vào đây cũng mở hộp Mở gói (G2), không nhập như media.
            if environment.openDroppedBundle(urls) { return true }
            let files = urls.filter { $0.isFileURL && !BundleOpenSheet.isBundle($0) }
            guard !files.isEmpty else { return false }
            let playlist = selection.playlistID
            let role = tab.role
            Task { await environment.reportImport(files, playlist: playlist, role: role) }
            return true
        } isTargeted: {
            isDropTargeted = $0
        }
        .sheet(
            item: Binding(
                get: { environment.generatedBackgroundEdit },
                set: { environment.generatedBackgroundEdit = $0 })
        ) { request in
            GeneratedBackgroundEditor(request: request) {
                environment.generatedBackgroundEdit = nil
            }
        }
        .sheet(
            item: Binding(
                get: { environment.mediaCueEdit },
                set: { environment.mediaCueEdit = $0 })
        ) { request in
            MediaCueEditor(request: request) {
                environment.mediaCueEdit = nil
            }
        }
        .sheet(
            item: Binding(
                get: { environment.audioOffsetEdit },
                set: { environment.audioOffsetEdit = $0 })
        ) { request in
            AudioOffsetEditor(media: request.media) {
                environment.audioOffsetEdit = nil
            }
        }
        .task {
            environment.convertLegacyEmptyMediaGroups()
            await environment.splitMediaPlaylistsOnce()
        }
        .task(id: Reload(tab: tab, list: listRaw, revision: environment.contentRevision)) {
            reload()
        }
        .task(id: SearchKey(query: searchText, revision: environment.contentRevision, meaning: searchesMeaning)) {
            await searchEverything()
        }
        // Chữ đã chốt (hay bị xoá từ nơi khác): bỏ phần đang ghép cũ.
        .onChange(of: query) { composing = nil }
        // Ảnh vừa đọc xong mà có kênh trong suốt: ghi ngăn Lớp phủ (chỉ ảnh chưa xếp tay).
        .onChange(of: environment.mediaThumbnails.revision) {
            environment.saveDetectedOverlayRoles()
        }
        // Đổi ngăn media từ nơi khác (ô Lớp, danh sách có lớp mặc định) thì rời ngăn Nguồn vào.
        .onChange(of: tabRaw) {
            inputsOpen = false
            missingOnly = false
            picks.end()
        }
        // Khung đang ẩn lúc bấm thì nhận khi hiện lại (`task` chạy cả lúc khung xuất hiện).
        .task(id: environment.pendingMediaReveal) {
            acceptReveal()
        }
        .onReceive(NotificationCenter.default.publisher(for: .mediaPaneKey)) { note in
            guard let key = note.object as? LivePaneKey else { return }
            handlePaneKey(key)
        }
        .onChange(of: hasKeys) { _, has in
            if !has { keySelection = nil }
        }
        .task(id: revealFlash) {
            guard revealFlash != nil else { return }
            try? await Task.sleep(for: .milliseconds(1400))
            withAnimation(.easeOut(duration: 0.4)) { revealFlash = nil }
        }
    }

    // MARK: - Chọn nhiều, tệp thiếu (Phuoc 2026-12-30)

    private var picks: MediaSelection { environment.mediaSelection }

    /// Thẻ đang hiện ở lưới (không danh sách phát), sau bộ lọc tệp thiếu.
    private var shownItems: [MediaAssetInfo] {
        missingOnly ? items.filter { missingIDs.contains($0.id) } : items
    }

    /// Ô danh sách phát đang hiện, sau bộ lọc tệp thiếu (ô đã xoá khỏi thư viện thì ẩn khi lọc).
    private var shownRows: [MediaPlaylistRow] {
        guard missingOnly else { return rows }
        return rows.filter { row in
            if case .media(let info) = row { return missingIDs.contains(info.id) }
            return false
        }
    }

    /// Thứ tự thẻ đang hiện, để `⇧` bấm chọn dãy và `⌘A` chọn hết.
    private var visibleOrder: [MediaID] {
        keyOrder.map(\.id)
    }

    /// Thẻ không chọn được: đang trên màn, hay đang Khoá. Chỉ tính khi đang chọn.
    private var lockedIDs: Set<MediaID> {
        guard picks.isActive else { return [] }
        return Set(visibleOrder.filter { !environment.canDeleteMedia($0) })
    }

    private var selectButton: some View {
        Button {
            if picks.isActive { picks.end() } else { picks.begin() }
        } label: {
            if picks.isActive {
                HStack(spacing: 5) {
                    Text("Xong")
                    Text(verbatim: "esc").font(Typography.numberSmall).foregroundStyle(Palette.text3)
                }
            } else {
                Text("Chọn")
            }
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .help(Text("Chọn nhiều thẻ để xoá một lần (⌘ bấm một thẻ cũng được)"))
    }

    /// Chip "n tệp thiếu": bấm để chỉ hiện thẻ thiếu tệp của ngăn, bấm lần nữa để về.
    private var missingChip: some View {
        Button {
            missingOnly.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 11))
                Text(verbatim: UIText.s("%@ tệp thiếu", "\(missingIDs.count)"))
                if missingOnly {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                }
            }
            .foregroundStyle(Palette.late)
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .help(missingOnly ? Text("Hiện lại mọi thẻ") : Text("Chỉ hiện thẻ thiếu tệp"))
    }

    private var selectionBar: some View {
        let count = picks.ids.count
        let chosen = items.filter { picks.ids.contains($0.id) }
        return HStack(spacing: 8) {
            if count == 0 {
                // Thẻ hướng dẫn hai dòng theo mẫu `design/media-multi-select.html`: khay Media ~385 điểm ở 1920 không đủ
                // một hàng cho cả tên, hướng dẫn và nút, nên hướng dẫn xuống dòng dưới tên thay vì bị bỏ.
                VStack(alignment: .leading, spacing: 1) {
                    Text("Chọn thẻ để xoá").font(Typography.controlStrong).foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Text("Bấm thẻ để chọn · ⇧ bấm chọn cả dãy · ⌘A chọn hết")
                        .font(Typography.caption).foregroundStyle(Palette.text3)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                // Tên nhường chỗ trước nút: đủ thì "Đã chọn n tệp · dung lượng", hẹp bớt dung lượng, hẹp nữa còn "n tệp"
                // (Mac Studio chấm PR 698: khay 1920 và 1180 cắt "Bỏ ch…", "Xo… ⌫").
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        chosenTitle(UIText.s("Đã chọn %@ tệp", "\(count)"))
                        Text(verbatim: "· " + MediaSelectionRules.size(chosen))
                            .font(Typography.caption).foregroundStyle(Palette.text3)
                            .lineLimit(1).fixedSize()
                    }
                    chosenTitle(UIText.s("Đã chọn %@ tệp", "\(count)"))
                    chosenTitle(UIText.s("%@ tệp", "\(count)"))
                }
                .layoutPriority(-1)
                Spacer(minLength: 4)
                // Nút luôn đủ chữ; khay quá hẹp thì "Xoá n tệp…" bỏ dấu ⌫ (phím vẫn ăn, có trong chú giải).
                ViewThatFits(in: .horizontal) {
                    chosenActions(count: count, showsKey: true)
                    chosenActions(count: count, showsKey: false)
                }
                .layoutPriority(1)
            }
            if count == 0 {
                Spacer(minLength: 8)
                Button {
                    picks.selectAll(visibleOrder, locked: lockedIDs)
                } label: {
                    Text("Chọn hết")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(minHeight: Self.selectionBarHeight)
        .background(Palette.accentSoft)
        .overlay(alignment: .top) { Hairline() }
        .help(Text("Bấm thẻ để chọn, không lên màn. ⇧ bấm chọn cả dãy, ⌘A chọn hết, ⌫ xoá, Esc xong."))
    }

    private func chosenTitle(_ text: String) -> some View {
        Text(verbatim: text).font(Typography.controlStrong).foregroundStyle(Palette.text).lineLimit(1).fixedSize()
    }

    /// Bỏ chọn, thêm vào danh sách phát (chỉ biểu tượng, tên ở chú giải), Xoá n tệp.
    private func chosenActions(count: Int, showsKey: Bool) -> some View {
        HStack(spacing: 6) {
            Button {
                picks.clear()
            } label: {
                Text("Bỏ chọn")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            if !playlists.isEmpty {
                Menu {
                    ForEach(playlists) { playlist in
                        Button {
                            environment.setMedia(picks.ordered(visibleOrder), inPlaylist: playlist.id, true)
                        } label: {
                            Text(verbatim: playlist.name)
                        }
                    }
                } label: {
                    Image(systemName: "text.badge.plus")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .menuHover()
                .help(Text("Thêm vào danh sách phát"))
                .accessibilityLabel(Text("Thêm vào danh sách phát"))
            }
            Button(role: .destructive) {
                askBulkDelete()
            } label: {
                HStack(spacing: 5) {
                    Text(verbatim: UIText.s("Xoá %@ tệp…", "\(count)"))
                    if showsKey {
                        Text(verbatim: "⌫").font(Typography.numberSmall)
                    }
                }
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(environment.show?.state.isLocked == true)
        }
        .fixedSize()
    }

    /// Cao thanh chọn ở đáy khung (thẻ hướng dẫn hai dòng), để thông báo vừa xoá nổi trên nó.
    private static let selectionBarHeight: CGFloat = 46

    private var missingBar: some View {
        HStack(spacing: 8) {
            let text = UIText.s(
                "%@ tệp không còn trên ổ (ổ ngoài đã tháo, hay tệp bị dời, đổi tên)", "\(missingIDs.count)")
            Text(verbatim: text)
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 8)
            if relinkSearch.isRunning {
                ProgressView().controlSize(.small)
                Text(verbatim: UIText.s("Đang tìm, đã xem %@ tệp", "\(relinkSearch.scanned)"))
                    .font(Typography.caption).foregroundStyle(Palette.text2)
                    .monospacedDigit()
                Button {
                    relinkSearch.cancel()
                } label: {
                    Text("Dừng")
                }
                .buttonStyle(ControlButtonStyle(small: true))
            } else {
                Button {
                    environment.chooseFolderToRelink(Array(missingIDs), search: relinkSearch)
                } label: {
                    Text("Tìm trong thư mục…")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Chọn thư mục hay ổ có các tệp này. Hệ thống tìm theo nội dung tệp, đổi tên vẫn nhận ra."))
            }
            Button {
                picks.selectAll(visibleOrder, locked: Set(visibleOrder.filter { !environment.canDeleteMedia($0) }))
            } label: {
                Text("Chọn hết")
            }
            .buttonStyle(ControlButtonStyle(small: true))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(Palette.late.opacity(0.07))
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// Mở hộp xác nhận xoá các thẻ đã chọn (quét chỗ dùng ở nền trước).
    private func askBulkDelete() {
        let ids = picks.ordered(visibleOrder)
        guard !ids.isEmpty, environment.show?.state.isLocked != true else { return }
        let names = ids.compactMap { environment.library?.media[$0]?.originalName }
        Task {
            let references = await environment.mediaDeleteReferences(ids)
            bulkDelete = MediaBulkDelete(ids: ids, names: names, usedCount: references.count)
        }
    }

    /// Phím Esc, `⌫`, `⌘A` của chế độ chọn (bộ nghe phím Trực tiếp hỏi ``MediaSelectionKeys`` trước).
    private func installSelectionKeys(_ active: Bool) {
        guard active else {
            MediaSelectionKeys.handler = nil
            return
        }
        let picks = self.picks
        MediaSelectionKeys.handler = { keyCode, flags in
            guard picks.isActive, let key = MediaSelectionKeys.key(keyCode: keyCode, modifiers: flags) else {
                return false
            }
            switch key {
            case .leave: picks.end()
            case .delete: picks.deleteRequested = true
            case .selectAll: NotificationCenter.default.post(name: .mediaSelectAll, object: nil)
            }
            return true
        }
    }

    // MARK: - Phím khi khung nhận phím

    /// Thứ tự thẻ trong lưới đang xem (danh sách phát: bỏ ô đã xoá khỏi thư viện).
    private var keyOrder: [MediaAssetInfo] {
        guard currentPlaylist != nil else { return shownItems }
        return shownRows.compactMap { row in
            if case .media(let info) = row { return info }
            return nil
        }
    }

    /// Số cột của lưới thẻ theo bề rộng khung, trừ cột Danh sách phát và lề.
    private var keyColumns: Int {
        guard tab != .audio else { return 1 }
        let list = MediaPlaylistRules.columnWidth(panelWidth: panelWidth, folded: listsFolded)
        return MediaKeySelection.columns(width: panelWidth - list - 32, cardWidth: cardWidth)
    }

    private func handlePaneKey(_ key: LivePaneKey) {
        switch key {
        case .role(let value):
            query = ""
            inputsOpen = false
            tabRaw = value.rawValue
            keySelection = nil
        case .move(let dx, let dy):
            guard !isSearching, !inputsOpen else { return }
            let order = keyOrder.map(\.id)
            let current = keySelection.flatMap { order.firstIndex(of: $0) }
            guard
                let index = MediaKeySelection.moved(
                    from: current, count: order.count, columns: keyColumns, dx: dx, dy: dy)
            else { return }
            keySelection = order[index]
            revealScroll = order[index]
        case .preview:
            guard !isSearching, !inputsOpen, tab != .audio, let id = keySelection,
                let info = keyOrder.first(where: { $0.id == id })
            else { return }
            environment.openPreviewTrial(for: info)
        case .activate:
            guard !isSearching, !inputsOpen, let id = keySelection,
                let info = keyOrder.first(where: { $0.id == id })
            else { return }
            if tab == .audio {
                environment.playAudio(info.id, inPlaylist: currentPlaylist?.id, enqueue: false)
            } else if let playlist = currentPlaylist {
                environment.sendMediaCard(info, inPlaylist: playlist.id)
            } else {
                send(info)
            }
        case .switchPane, .leave:
            break
        }
    }

    // MARK: - Về đang chiếu

    /// Mở ngăn chứa thẻ media đang lên (ngăn của media, không có thì theo lớp), bỏ chữ tìm, về "Tất cả" nếu danh sách
    /// đang chọn không có thẻ, rồi chờ lưới có thẻ để cuộn và nháy viền.
    private func acceptReveal() {
        guard let target = environment.pendingMediaReveal else { return }
        environment.pendingMediaReveal = nil
        let info = environment.library?.media[target.mediaID]
        let hasAlpha = environment.mediaThumbnails.hasAlpha(target.mediaID)
        let ownTab = info.flatMap { info in
            MediaRoleTab.allCases.first { $0.role != nil && $0.includes(info, hasAlpha: hasAlpha) }
        }
        guard let destination = ownTab ?? MediaRoleTab(revealing: target.layer) else { return }
        query = ""
        inputsOpen = false
        tabRaw = destination.rawValue
        // Đọc danh sách của ngăn đích từ thư viện: `playlists` còn là của ngăn cũ tới lần nạp sau.
        if let id = MediaListSelection(raw: listRaw).playlistID,
            !(environment.library?.mediaPlaylists[id]?.items.contains(target.mediaID) ?? false)
        {
            listRaw = ""
        }
        revealScroll = target.mediaID
        revealFlash = target.mediaID
    }

    private func scrollToRevealed(_ proxy: ScrollViewProxy) {
        guard let id = revealScroll, items.contains(where: { $0.id == id }) else { return }
        revealScroll = nil
        withAnimation(.easeInOut(duration: 0.25)) {
            proxy.scrollTo(id, anchor: .center)
        }
    }

    @ViewBuilder private var content: some View {
        sectionTitle
        if shownItems.isEmpty && shownRows.isEmpty {
            EmptyStateView(systemImage: "photo.on.rectangle", title: emptyTitle, message: emptyMessage)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
            // G32: ngăn Nền trống vẫn có ô tạo Nền chuyển động (không cần tệp nào).
            if tab == .background && currentPlaylist == nil {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    NewGeneratedBackgroundTile()
                }
            }
        } else {
            mediaGrid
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

    /// Một hàng: tiêu đề và năm ngăn. Nhóm nút (Tìm, tệp thiếu, Chọn, Nhập, Thùng rác, Ẩn) nằm ở thanh đáy của chính
    /// khay Media (``mediaFooter``), để đầu khung đủ chỗ cho tên ngăn (Phuoc 2026-12-30, mẫu
    /// `design/media-tools-drawer.html`; tách khỏi dải đáy chung theo việc 15 `docs/gop-y-giao-dien.md`).
    /// Tên MEDIA luôn hiện như tên các khung khác (Phuoc 2026-12-31); khung hẹp dần thì bớt chữ của ngăn: chỉ ngăn đang
    /// mở giữ tên, rồi chỉ biểu tượng (Phuoc 2026-12-28, cửa sổ 1180). Chỉ khi biểu tượng cũng không vừa mới bỏ tên.
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            titledRow(.all)
            titledRow(.selected)
            titledRow(.none)
            headerRow(.none)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// Phương án A "Giãn đều" (Phuoc chọn 2027-01-02, mẫu https://claude.ai/artifact/8fxRqseLeLXxpwuJ2KWxod): tên
    /// MEDIA và chấm nhận phím là một cụm (chấm luôn giữ chỗ), vạch dọc mảnh ngăn với hàng ngăn; hàng ngăn giãn khe đều
    /// tới mép phải (``RoleTabs``).
    private func titledRow(_ titles: RoleTabs.Titles) -> some View {
        HStack(spacing: 8) {
            Text("Media").blockTitleStyle().fixedSize()
            PaneKeyDot(active: hasKeys)
            Rectangle().fill(Palette.lineStrong).frame(width: 1, height: 16).padding(.horizontal, 4)
            tabSwitch(titles)
        }
    }

    private func headerRow(_ titles: RoleTabs.Titles) -> some View {
        tabSwitch(titles)
    }

    /// Thanh đáy của khay Media (mẫu tổng màn Trực tiếp ý 27, 28; Phuoc 2026-12-30 "Dải dưới cùng ... cần tách ra làm
    /// 2, gắn với khung tương ứng"): trái là số mục của ngăn, phải là ô tìm rồi các nút. Cao bằng thanh đáy khung giữa
    /// để hai đáy thẳng hàng.
    private var mediaFooter: some View {
        HStack(spacing: 6) {
            if !inputsOpen && !isSearching {
                Text(verbatim: UIText.s("%@ mục", "\(visibleOrder.count)"))
                    .font(Typography.small).foregroundStyle(Palette.text3).lineLimit(1)
                    .layoutPriority(-1)
            }
            Spacer(minLength: 4)
            compactSearch
            tools
        }
        .padding(.horizontal, 10)
        .frame(height: LiveCenterDrawer.height)
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    private func tabSwitch(_ titles: RoleTabs.Titles) -> some View {
        RoleTabs(
            tab: Binding(get: { tab }, set: { tabRaw = $0.rawValue }), inputsOpen: $inputsOpen, counts: tabCounts,
            titles: titles)
    }

    private var tools: some View {
        HStack(spacing: 6) {
            if !inputsOpen && !isSearching {
                if !missingIDs.isEmpty {
                    missingChip
                }
                selectButton
            }
            Rectangle().fill(Palette.line).frame(width: 1, height: 14).padding(.horizontal, 2)
            if !inputsOpen {
                IconButton(systemImage: "square.and.arrow.down", label: "Nhập vào ngăn đang mở…", small: true) {
                    environment.chooseLibraryMedia(playlist: selection.playlistID, role: tab.role)
                }
            }
            // Chỉ biểu tượng, không chữ (Phuoc 2026-12-29 "icon thôi, không cần label").
            IconButton(systemImage: "trash", label: "Thùng rác: media đã xoá, giữ 30 ngày", small: true) {
                trashOpen = true
            }
            IconButton(systemImage: "xmark", label: "Hide the media panel", shortcutHint: "⌥⌘M", small: true) {
                onHide()
            }
        }
        .fixedSize()
    }

    /// Ô Tìm mọi thứ (`⌘F`): media, bài hát, Kinh Thánh, mẫu. `↑ ↓` chọn dòng, `Enter` làm như bấm, `⌘Enter` lên màn
    /// trang đầu (bài hát, câu), `Esc` xoá chữ và trả lại lưới thẻ.
    /// Kính lúp khi ô tìm đóng, ô tìm khi đang mở hay còn chữ.
    @ViewBuilder private var compactSearch: some View {
        if isSearchOpen || !query.isEmpty {
            MediaDrawerSearch(
                query: $query, focusTick: searchFocusTick,
                onBlur: { if query.isEmpty { isSearchOpen = false } },
                onMove: { moveResult($0) }, onReturn: { searchReturn(secondary: $0) },
                onComposing: { composing = $0 }
            )
            .frame(minWidth: 150, maxWidth: 240)
        } else {
            IconButton(systemImage: "magnifyingglass", label: "Search everything", shortcutHint: "⌘F", small: true) {
                openSearch()
            }
            .keyboardShortcut("f", modifiers: .command)
        }
    }

    private func openSearch() {
        isSearchOpen = true
        requestSearchFocus()
    }

    /// Xin con trỏ cho ô tìm sau khi ô đã dựng ở thanh đáy.
    private func requestSearchFocus() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(30))
            searchFocusTick += 1
        }
    }

    /// `Enter` ở ô tìm: làm như bấm dòng đang chọn; `⌘Enter` là việc phụ.
    private func searchReturn(secondary: Bool) -> KeyPress.Result {
        guard isSearching else { return .ignored }
        guard everythingQuery == searchText else {
            // Kết quả còn của chữ cũ (đang chờ 120 ms): tìm ngay chữ đang gõ rồi mới làm (G4).
            performAfterSearch(secondary: secondary)
            return .handled
        }
        guard let row = selectedRow else { return .ignored }
        perform(row, secondary: secondary)
        return .handled
    }

    private var sectionTitle: some View {
        HStack(spacing: 8) {
            LayerTag(kind: tab.layerTag, size: 14)
            // Tên danh sách dài không được nới khung Media ra ngoài cửa sổ (1280): cắt "…", không `fixedSize`.
            // Bớt chữ mô tả (Phuoc 2026-12-30): câu gợi ý của ngăn chỉ còn ở chú giải khi rê, cùng tên đầy đủ.
            Text(verbatim: currentPlaylist?.name ?? tab.title)
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(Text(verbatim: [currentPlaylist?.name, tab.hint].compactMap { $0 }.joined(separator: " · ")))
            Spacer(minLength: 0)
            if tab != .audio {
                cardZoom
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    /// Thanh phóng thẻ: hình nhỏ, thanh trượt, hình lớn (bấm hai đầu là bước 24).
    private var cardZoom: some View {
        HStack(spacing: 5) {
            Button {
                setCardWidth(cardWidth - 24)
            } label: {
                Image(systemName: "photo").font(.system(size: 9))
            }
            .buttonStyle(.hoverPlain)
            .help(Text("Thẻ nhỏ hơn"))
            Slider(
                value: Binding(get: { cardWidth }, set: { setCardWidth($0) }), in: MediaCardZoom.range
            )
            .controlSize(.mini)
            // Phần đã kéo màu cam như mọi thanh kéo (Phuoc 2027-01-01: "Thanh kéo trượt thì vẫn có màu cam").
            .tint(Palette.accent)
            .frame(width: 80)
            .accessibilityLabel(Text("Cỡ thẻ media"))
            Button {
                setCardWidth(cardWidth + 24)
            } label: {
                Image(systemName: "photo").font(.system(size: 13))
            }
            .buttonStyle(.hoverPlain)
            .help(Text("Thẻ lớn hơn"))
        }
        .foregroundStyle(Palette.text3)
        .fixedSize()
        .help(Text("Phóng to, thu nhỏ thẻ; nhớ riêng từng ngăn"))
    }

    // MARK: - Lưới

    @ViewBuilder private var mediaGrid: some View {
        if tab == .audio {
            AudioList(items: shownItems, playlistID: currentPlaylist?.id, keySelection: hasKeys ? keySelection : nil)
        } else if let playlist = currentPlaylist {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ForEach(shownRows) { row in
                    playlistCell(row, playlist: playlist)
                        .overlay { RevealFlash(active: revealFlash == row.id) }
                        .overlay { KeySelectionRing(active: hasKeys && keySelection == row.id) }
                }
            }
        } else {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ForEach(shownItems) { info in
                    MediaCard(info: info, playlists: playlists, order: visibleOrder, locked: lockedIDs) {
                        send(info)
                    }
                    .attachedLookDrop(on: .media(info.id), environment: environment)
                    .overlay { RevealFlash(active: revealFlash == info.id) }
                    .overlay { KeySelectionRing(active: hasKeys && keySelection == info.id) }
                }
                if tab == .background && !picks.isActive && !missingOnly {
                    NewGeneratedBackgroundTile()
                }
            }
        }
    }

    /// Thẻ trong danh sách phát: thả thẻ khác lên để đổi thứ tự (hoặc thêm media kéo từ chỗ khác).
    @ViewBuilder private func playlistCell(_ row: MediaPlaylistRow, playlist: MediaPlaylist) -> some View {
        switch row {
        case .media(let info):
            MediaCard(
                info: info, playlists: playlists, inPlaylist: playlist.id, order: visibleOrder, locked: lockedIDs
            ) {
                environment.sendMediaCard(info, inPlaylist: playlist.id)
            }
            .attachedLookDrop(on: .media(info.id), environment: environment) {
                reorder($0, onto: row.id, playlist: playlist)
            }
        case .removed(let id):
            RemovedMediaCard(mediaID: id, playlistID: playlist.id)
                .dropDestination(for: String.self) { values, _ in
                    reorder(LibraryDrag.mediaIDs(in: values), onto: row.id, playlist: playlist)
                }
        }
    }

    private func reorder(_ media: [MediaID], onto target: MediaID, playlist: MediaPlaylist) -> Bool {
        let dragged = media.filter { $0 != target }
        guard !dragged.isEmpty else { return false }
        environment.dropMedia(dragged, onto: target, inPlaylist: playlist.id)
        return true
    }

    /// Bấm thẻ: lên lớp của ngăn media đó (``AppEnvironment/sendMediaCard(_:)``).
    private func send(_ info: MediaAssetInfo) {
        environment.sendMediaCard(info)
    }

    // MARK: - Nạp

    private struct Reload: Equatable {
        let tab: MediaRoleTab
        let list: String
        let revision: Int
    }

    // MARK: - Tìm mọi thứ

    private struct SearchKey: Equatable {
        let query: String
        let revision: Int
        let meaning: Bool
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Chữ để tìm: cả phần bộ gõ tiếng Việt đang ghép (chưa chốt) nếu có, để kết quả theo kịp từng chữ gõ.
    private var searchText: String { composing ?? query }

    private var selectedRow: EverythingRow? {
        let rows = keyboardRows
        return rows.first { $0.id == selectedResult } ?? rows.first
    }

    /// Dòng theo thứ tự phím mũi tên: khớp chữ trước, rồi Gần nghĩa.
    private var keyboardRows: [EverythingRow] {
        everything.rowsInKeyboardOrder + (searchesMeaning ? related.songs + related.verses : [])
    }

    /// `↩` khi kết quả chưa theo kịp chữ đang gõ: tìm ngay, không chờ, rồi làm như bấm dòng đầu. Chữ đổi tiếp trong
    /// lúc tìm thì thôi (lần tìm theo khoá sẽ cập nhật lưới).
    private func performAfterSearch(secondary: Bool) {
        let asked = searchText
        Task { @MainActor in
            let result = await environment.searchEverything(asked)
            guard searchText == asked else { return }
            everything = result
            everythingQuery = asked
            related = .empty
            selectedResult = nil
            selectRowIfNeeded()
            if let row = selectedRow {
                perform(row, secondary: secondary)
            }
        }
    }

    /// Chờ 120 ms sau phím cuối rồi mới tìm; truy vấn mới huỷ lần tìm cũ (task theo khoá), kết quả cũ giữ tới khi có
    /// kết quả mới để khỏi chớp.
    private func searchEverything() async {
        guard isSearching else {
            everything = .empty
            related = .empty
            selectedResult = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let asked = searchText
        let result = await environment.searchEverything(asked)
        guard !Task.isCancelled else { return }
        everything = result
        everythingQuery = asked
        // Gần nghĩa của câu hỏi cũ có thể trùng dòng khớp chữ mới: bỏ trước, tìm lại ngay sau.
        related = .empty
        selectRowIfNeeded()
        guard searchesMeaning else { return }
        // Gần nghĩa sau khi ngừng gõ 250 ms (tính từ phím cuối); lần gõ mới huỷ lần tìm này.
        try? await Task.sleep(for: .milliseconds(130))
        guard !Task.isCancelled else { return }
        let near = await environment.searchRelated(asked, excluding: result)
        guard !Task.isCancelled else { return }
        related = near
        selectRowIfNeeded()
    }

    private func selectRowIfNeeded() {
        let rows = keyboardRows
        if !rows.contains(where: { $0.id == selectedResult }) {
            selectedResult = rows.first?.id
        }
    }

    private func moveResult(_ delta: Int) -> KeyPress.Result {
        let rows = keyboardRows
        guard isSearching, !rows.isEmpty else { return .ignored }
        let current = rows.firstIndex { $0.id == selectedResult } ?? 0
        let next = min(max(current + delta, 0), rows.count - 1)
        selectedResult = rows[next].id
        return .handled
    }

    private func perform(_ row: EverythingRow, secondary: Bool) {
        selectedResult = row.id
        switch environment.performEverything(row, secondary: secondary) {
        case .fill(let text):
            query = text
            isSearchOpen = true
            requestSearchFocus()
        case .done, .unavailable:
            break
        }
    }

    private func reload() {
        guard let library = environment.library else {
            items = []
            rows = []
            playlists = []
            tabCounts = [:]
            playlistCounts = [:]
            libraryTabCount = 0
            return
        }
        let thumbs = environment.mediaThumbnails
        let hasAlpha: (MediaID) -> Bool? = { thumbs.hasAlpha($0) }
        let all = Array(library.media.values)
        // Mỗi ngăn danh sách riêng (Phuoc 2026-12-29); danh sách rỗng chưa có ngăn hiện ở mọi ngăn.
        let layer = tab.playlistLayer
        playlists = library.sortedMediaPlaylists.filter { MediaPlaylistSplit.belongs($0, to: layer) }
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
        if let id = selection.playlistID, let playlist = library.mediaPlaylists[id] {
            rows = MediaPlaylistRules.filter(
                playlist.items, media: library.media, tab: tab, hasAlpha: hasAlpha, query: "")
            items = rows.compactMap(\.info)
            scope = playlist.items.compactMap { library.media[$0] }
        } else {
            rows = []
            items = MediaPanelRules.filter(all, tab: tab, hasAlpha: hasAlpha, query: "")
            scope = all
        }
        tabCounts = MediaPanelRules.counts(scope, hasAlpha: hasAlpha, query: "")
        let content = environment.content
        missingIDs = Set(items.filter { content?.mediaURL($0.id) == nil }.map(\.id))
        // Ảnh có thể trong suốt mà chưa đọc: đọc ở nền (hàng đợi ảnh thu nhỏ có thời hạn) để xếp đúng ngăn.
        for info in all where MediaPanelRules.needsAlphaProbe(info, hasAlpha: hasAlpha(info.id)) {
            thumbs.request(info, file: environment.content?.mediaURL(info.id), libraryRoot: library.root)
        }
    }
}

/// Bốn ngăn ở đầu khung Media (mẫu `design/ui-fix-0926.html`, Phuoc duyệt 2026-12-20): chữ phẳng, không số, không
/// hộp phím; ngăn đang mở chữ sáng, vạch cam trượt dưới ngăn (`slidingTabIndicator`); chấm cam khi lớp của ngăn đang có trên màn. Hàng co lại
/// được khi khung hẹp (không `fixedSize`) để khung Media không rộng quá cửa sổ. Kéo thẻ media thả lên một ngăn hình
/// là chuyển media sang ngăn đó.
private struct RoleTabs: View {
    /// Ngăn nào hiện tên: tất cả, chỉ ngăn đang mở, hay không ngăn nào (chỉ biểu tượng).
    enum Titles {
        case all
        case selected
        case none
    }

    @Binding var tab: MediaRoleTab
    @Binding var inputsOpen: Bool
    let counts: [MediaRoleTab: Int]
    var titles: Titles = .all
    @Environment(AppEnvironment.self) private var environment
    @State private var dropTarget: MediaRoleTab?

    /// Khe giãn thêm tối đa giữa hai ngăn khi khay rộng (phương án A "Giãn đều", Phuoc chọn 2027-01-02).
    private static let maxStretch: CGFloat = 24

    /// Ngăn giữ bề rộng tự nhiên (vạch cam đúng chiều chữ); phần khay còn dư chia đều vào khe giữa các ngăn, mỗi khe thêm
    /// tối đa ``maxStretch``. Bề rộng lý tưởng chỉ tính ngăn, nên `ViewThatFits` ở đầu khung vẫn đo đúng.
    var body: some View {
        HStack(spacing: 2) {
            ForEach(MediaRoleTab.allCases) { value in
                segment(value)
                Spacer(minLength: 0).frame(maxWidth: Self.maxStretch)
            }
            inputsSegment
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .layoutPriority(1)
        // Vạch cam trượt giữa các ngăn (Phuoc chọn "Cam hết" 2027-01-01).
        // Ngăn Nguồn vào mở cũng có vạch như các ngăn khác (Phuoc 2026-12-31 "Nút Nguồn vào đang không có indicator").
        .slidingTabIndicator(
            selected: inputsOpen ? AnyHashable(Self.inputsAnchor) : AnyHashable(tab), color: Palette.accent, inset: 6
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Ngăn media"))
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

    /// Khoá vạch trượt của ngăn Nguồn vào (khác mọi `MediaRoleTab`).
    private static let inputsAnchor = "inputs"

    /// Ngăn thứ năm "Nguồn vào" (phương án B): Zoom, camera, bắt hình. Chấm cam khi có nguồn đang lên lớp Zoom, Nền
    /// hay Lớp phủ (T1.27).
    private var inputsSegment: some View {
        Button {
            inputsOpen = true
        } label: {
            label(
                tag: .zoom, title: String(localized: "Nguồn vào"), selected: inputsOpen, targeted: false,
                live: [LayerKind.zoom, .background, .overlay].contains {
                    if case .input? = environment.show?.state.layers[$0] { return true }
                    return false
                }
            )
            .tabIndicatorAnchor(Self.inputsAnchor)
        }
        .buttonStyle(.hoverPlain)
        .help(Text("Nguồn vào: Zoom, camera, cửa sổ, màn hình"))
        .accessibilityLabel(Text("Nguồn vào"))
        .accessibilityAddTraits(inputsOpen ? .isSelected : [])
    }

    private func segment(_ value: MediaRoleTab) -> some View {
        let selected = value == tab && !inputsOpen
        let targeted = dropTarget == value
        return Button {
            tab = value
            inputsOpen = false
        } label: {
            label(tag: value.layerTag, title: value.title, selected: selected, targeted: targeted, live: isLive(value))
                .tabIndicatorAnchor(value)
        }
        .buttonStyle(.hoverPlain)
        .help(Text(verbatim: UIText.s("%@ · phím %@", helpHint(value, selected: selected), "\(value.key)")))
        .accessibilityLabel(Text(verbatim: value.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .modifier(RoleDropModifier(role: value.role, environment: environment, target: $dropTarget, tab: value))
    }

    /// Gợi ý khi rê chuột; ngăn đang ẩn tên thì thêm tên ngăn ở đầu.
    private func helpHint(_ value: MediaRoleTab, selected: Bool) -> String {
        let showsTitle = titles == .all || (titles == .selected && selected)
        return showsTitle ? value.hint : "\(value.title): \(value.hint)"
    }

    /// Một ngăn phẳng: biểu tượng tầng + tên; đang mở thì chữ sáng, vạch cam trượt ở hàng ngăn (`slidingTabIndicator`).
    private func label(tag: LayerTagKind, title: String, selected: Bool, targeted: Bool, live: Bool) -> some View {
        HStack(spacing: 4) {
            LayerTag(kind: tag, size: 13)
            if titles == .all || (titles == .selected && selected) {
                Text(verbatim: title)
                    .font(selected ? Typography.controlStrong : Typography.control)
                    .lineLimit(1)
                    .fixedSize()
            }
            // Đèn "đang có trên màn": xanh lá như mọi đèn online (quy tắc 2026-12-31), nằm giữa dòng ngay sau tên ngăn
            // thay cho chấm cam treo góc trên (Phuoc 2027-01-02 "không cân đối").
            if live {
                Circle().fill(Palette.ok).frame(width: 6, height: 6)
                    .accessibilityLabel(Text("Đang có trên màn"))
            }
        }
        .foregroundStyle(selected || targeted ? Palette.text : Palette.text2)
        .padding(.horizontal, 4)
        .frame(height: Metrics.controlHeightSmall + 4)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radius).fill(targeted ? Palette.accentSoft : Color.clear)
        )
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.accent, lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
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
                let media = LibraryDrag.mediaIDs(in: values)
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

/// Cột Danh sách phát bên trái khung Media (T1.21; T1.23 đếm theo ngăn đang mở): Tất cả, các danh sách, "+ Danh sách
/// mới". Kéo media thả vào một dòng để thêm vào danh sách đó; chuột phải dòng để đổi tên, nhân bản, xoá.
private struct PlaylistColumn: View {
    @Binding var selectionRaw: String
    @Binding var folded: Bool
    let playlists: [MediaPlaylist]
    /// Ngăn đang mở: danh sách mới tạo ở đây thuộc ngăn này.
    let layer: PlaylistLayer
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
                if folded {
                    foldButton
                        .frame(maxWidth: .infinity)
                } else {
                    header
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
        .accessibilityLabel(Text("Danh sách phát"))
    }

    /// Tên khối in hoa đậm 11 (``docs/ui-rules.md`` mục Chữ) cạnh nút thu gọn; không thêm chữ mô tả (Phuoc 2026-12-30
    /// "giảm thiểu các dòng text mô tả chức năng", mẫu `design/media-list-column.html`).
    private var header: some View {
        HStack(spacing: 4) {
            Text("Danh sách")
                .font(.system(size: 11, weight: .bold))
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            foldButton
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 24)
        .padding(.bottom, 2)
    }

    private var foldButton: some View {
        Button {
            folded.toggle()
        } label: {
            Text(verbatim: folded ? "›" : "‹")
                .font(.system(size: 14))
                .foregroundStyle(Palette.text3)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help(Text(folded ? "Mở cột danh sách phát" : "Thu gọn cột danh sách phát"))
        .accessibilityLabel(Text(folded ? "Mở cột danh sách phát" : "Thu gọn cột danh sách phát"))
    }

    @ViewBuilder private var rows: some View {
        PlaylistRowView(
            title: String(localized: "Tất cả"), meta: nil, count: allCount,
            isSelected: selection == .all || selection == .quick
        ) {
            selectionRaw = MediaListSelection.all.raw
        }
        if !playlists.isEmpty {
            Color.clear.frame(height: 2)
        }
        // Danh sách tự tạo thụt một cấp dưới "Tất cả" (Phuoc 2026-12-30 "phân level dễ nhìn").
        ForEach(playlists) { playlist in
            PlaylistRowView(
                title: playlist.name, meta: nil, count: counts[playlist.id] ?? 0,
                isSelected: selection.playlistID == playlist.id, isDimmed: (counts[playlist.id] ?? 0) == 0,
                indent: MediaPlaylistRules.childIndent,
                onDrop: { environment.setMedia($0, inPlaylist: playlist.id, true) }
            ) {
                selectionRaw = MediaListSelection.playlist(playlist.id).raw
            }
            .contextMenu { menu(for: playlist) }
        }
        PlaylistAddButton(
            onDrop: { media in
                if let id = environment.newMediaPlaylist(items: media, layer: layer) {
                    selectionRaw = id.uuidString
                }
            }
        ) {
            if let id = environment.newMediaPlaylist(layer: layer) {
                selectionRaw = id.uuidString
            }
        }
        .padding(.top, 3)
    }

    @ViewBuilder private func menu(for playlist: MediaPlaylist) -> some View {
        let isSelected = selection.playlistID == playlist.id
        Button {
            environment.renameMediaPlaylist(playlist.id)
        } label: {
            Text("Đổi tên…")
        }
        Button {
            if let copy = environment.library?.duplicateMediaPlaylist(playlist.id) {
                selectionRaw = copy.id.uuidString
            }
        } label: {
            Text("Nhân bản")
        }
        Picker(
            selection: Binding(
                get: { playlist.endBehavior },
                set: { environment.library?.setEndBehavior($0, ofPlaylist: playlist.id) })
        ) {
            Text("Theo từng media").tag(PlaylistEndBehavior.perMedia)
            Text("Phát tiếp mục kế").tag(PlaylistEndBehavior.playNext)
            Text("Lặp cả danh sách").tag(PlaylistEndBehavior.loopAll)
        } label: {
            // Âm thanh qua hàng chờ (T1.18); video bấm từ danh sách thì lớp theo danh sách (T1.21, ``PlaylistFollow``).
            Text("Khi phát hết")
        }
        .pickerStyle(.menu)
        Divider()
        Button {
            environment.appendPlaylistToPlan(playlist.id)
        } label: {
            Text("Thêm cả danh sách vào Chương trình")
        }
        .disabled(playlist.items.isEmpty)
        // TD.6: mỗi ảnh, video của danh sách thành một trang của vòng.
        Button {
            environment.beginPreServiceLoop(media: playlist.items)
        } label: {
            Text("Tạo Vòng trước giờ nhóm từ danh sách…")
        }
        .disabled(playlist.items.isEmpty)
        Divider()
        Button {
            if environment.deleteMediaPlaylist(playlist.id), isSelected {
                selectionRaw = MediaListSelection.all.raw
            }
        } label: {
            Text("Xoá danh sách…")
        }
    }
}

/// Một dòng của cột Danh sách phát (T1.25: một tầng cao 23 cho nhiều danh sách): tên, số mục ở mép phải; nhãn lớp
/// mặc định ở chú giải. Dòng đang chọn nền `accentSoft` viền mảnh, không vạch trái.
private struct PlaylistRowView: View {
    let title: String
    let meta: String?
    let count: Int?
    let isSelected: Bool
    var isDimmed = false
    /// Thụt trái thêm cho danh sách tự tạo (cấp dưới "Tất cả").
    var indent: CGFloat = 0
    /// Thả media (mã dạng chữ, như ``MediaCard``) lên dòng; `nil` thì không nhận thả.
    var onDrop: (([MediaID]) -> Void)?
    let action: () -> Void
    @State private var isHovered = false
    @State private var isTargeted = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(verbatim: title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    // Tên bị cắt trong cột hẹp: chú giải hiện đủ tên (gắn vào chữ để chắc chắn hiện khi rê).
                    .help(Text(verbatim: [title, meta].compactMap { $0 }.joined(separator: " · ")))
                Spacer(minLength: 0)
                if let count {
                    // Số mờ (Phuoc 2026-12-20): chữ đơn cách nhỏ, màu tắt để không tranh với tên danh sách.
                    Text(verbatim: "\(count)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Palette.textDisabled)
                }
            }
            .foregroundStyle(isSelected || isHovered ? Palette.text : Palette.text2)
            .opacity(isDimmed && !isSelected && !isHovered ? 0.5 : 1)
            .padding(.leading, 8 + indent)
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, minHeight: 23, maxHeight: 23, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                    .fill(isSelected ? Palette.accentSoft : (isHovered ? Palette.bgHover : Color.clear))
            )
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                        .strokeBorder(Palette.accent, lineWidth: 1.5)
                } else if isSelected {
                    RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                        .strokeBorder(Palette.accentLine, lineWidth: 1)
                }
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
        .help(Text(verbatim: [title, meta].compactMap { $0 }.joined(separator: " · ")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .modifier(MediaDropModifier(onDrop: onDrop, isTargeted: $isTargeted))
    }
}

/// Dòng "+ Thêm" cuối cột danh sách, ngay dưới dòng cuối, gợi ý thêm dòng: chữ cam nhẹ, không nền, viền đứt (Phuoc
/// 2026-12-30 "Dấu cộng là một nút mờ, dài ngay dưới dòng cuối, gợi ý thêm dòng"; "Dấu + và chữ Thêm, màu cam nhẹ,
/// không nền, viền đứt"). Thả media lên để tạo danh sách có sẵn media đó.
private struct PlaylistAddButton: View {
    let onDrop: ([MediaID]) -> Void
    let action: () -> Void
    @State private var isHovered = false
    @State private var isTargeted = false

    var body: some View {
        let active = isHovered || isTargeted
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusLarge)
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "plus").font(.system(size: 10, weight: .semibold))
                Text("Thêm").font(.system(size: 12))
            }
            .foregroundStyle(Palette.accent.opacity(active ? 1 : 0.85))
            .padding(.leading, 8 + MediaPlaylistRules.childIndent)
            .frame(maxWidth: .infinity, minHeight: 23, maxHeight: 23, alignment: .leading)
            .background(shape.fill(active ? Palette.accentSoft : Color.clear))
            .overlay {
                if isTargeted {
                    shape.strokeBorder(Palette.accent, lineWidth: 1.5)
                } else {
                    shape.strokeBorder(Palette.accent.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 2.5]))
                }
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
        .help(Text("Danh sách mới (thả media để thêm)"))
        .accessibilityLabel(Text("Danh sách mới"))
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
                let media = LibraryDrag.mediaIDs(in: values)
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
    @State private var restoreNote: String?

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
            Text("Đã xoá khỏi thư viện")
                .font(Typography.control)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
        }
        .opacity(0.7)
        .contextMenu {
            Button {
                Task { restoreNote = await environment.restoreMediaFromTrash(mediaID) }
            } label: {
                Text("Khôi phục từ thùng rác")
            }
            Button {
                NotificationCenter.default.post(name: .mediaTrashOpen, object: nil)
            } label: {
                Text("Mở thùng rác")
            }
            Divider()
            Button {
                environment.setMedia([mediaID], inPlaylist: playlistID, false)
            } label: {
                Text("Bỏ khỏi danh sách này")
            }
        }
        .alert(
            Text("Chưa khôi phục được media"),
            isPresented: Binding(get: { restoreNote != nil }, set: { if !$0 { restoreNote = nil } })
        ) {
            Button(role: .cancel) {
            } label: {
                Text("Đóng")
            }
        } message: {
            Text(verbatim: restoreNote ?? "")
        }
        .draggable(mediaID.rawValue)
        .help(Text("Media này đã bị xoá khỏi thư viện. Khôi phục từ thùng rác thì hiện lại."))
    }
}

/// Thẻ media (`.mcard`): hình thu nhỏ 16:9 (đang lên màn thì thở như nút trang Slides), tên, thời lượng.
struct MediaCard: View {
    let info: MediaAssetInfo
    /// Các danh sách phát (menu "Danh sách phát" khi chuột phải).
    var playlists: [MediaPlaylist] = []
    /// Danh sách đang xem có thẻ này: chuột phải có "Bỏ khỏi danh sách này".
    var inPlaylist: UUID?
    /// Thứ tự thẻ đang hiện (``MediaSelection``: `⇧` bấm chọn dãy).
    var order: [MediaID] = []
    /// Thẻ không chọn được khi đang chọn nhiều (đang trên màn, Khoá).
    var locked: Set<MediaID> = []
    /// Bấm thẻ (lên lớp của ngăn).
    let onSend: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false
    @State private var picksCue = false
    /// Hộp xác nhận xoá media (2026-12-20): chỗ đang dùng, quét xong mới mở hộp.
    @State private var deleteReferences: [MediaReference] = []
    @State private var confirmsDelete = false
    @State private var deleteNote: String?

    var body: some View {
        let state = environment.show?.state
        let onBackground = state?.backgroundOverride == info.id
        let onOverlay = state?.overlayMedia == info.id
        let onClip = state?.clipMedia == info.id
        let isLive = onBackground || onOverlay || onClip
        // Tạm dừng (T1.22): huy hiệu "Tạm dừng", hình thôi thở.
        let isPaused =
            (onBackground && state?.isLayerMediaPaused(.background) == true)
            || (onOverlay && state?.isLayerMediaPaused(.overlay) == true)
            || (onClip && state?.isLayerMediaPaused(.clip) == true)
        let fileURL = environment.content?.mediaURL(info.id)
        let isMissing = fileURL == nil
        let thumbs = environment.mediaThumbnails
        let role = environment.mediaRole(of: info)
        let isPicked = environment.mediaSelection.ids.contains(info.id)
        VStack(alignment: .leading, spacing: 6) {
            MediaThumbnailView(info: info, isMissing: isMissing, checkerboard: role == .overlay)
                // Phuoc 2026-12-30: bỏ nhãn "Trên lớp Clip / Trên nền / Trên lớp phủ", hình đang lên màn thở như Slides.
                .liveBreathing(isLive && !isMissing, still: isPaused)
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .strokeBorder(
                            isLive || isPicked
                                ? Palette.accent : (isHovered && !isMissing ? Palette.text3 : Palette.lineStrong),
                            lineWidth: isLive || isPicked ? 2 : 1)
                )
                .overlay(alignment: .topTrailing) {
                    if isMissing {
                        Pill(
                            text: String(localized: "Missing file"), foreground: Palette.text2,
                            background: Palette.bgRaised
                        )
                        .padding(6)
                    } else if isPaused {
                        // Tạm dừng vẫn ghi chữ (trạng thái, không phải tên lớp); đang chạy thì chỉ thở.
                        Pill(
                            text: String(localized: "Tạm dừng"), foreground: Palette.bgWindow, background: Palette.late
                        )
                        .padding(6)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if info.kind == .video && !isMissing && !info.isGeneratedBackground {
                        EndActionBadge(info: info) { picksCue = true }
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    // Nền chuyển động (N7.3, mẫu `generated-backgrounds.html` trạng thái `panel`).
                    if info.isGeneratedBackground && !isMissing {
                        Pill(
                            text: String(localized: "∿ Chuyển động"), foreground: Palette.text,
                            background: Palette.bgStage.opacity(0.85)
                        )
                        .padding(6)
                    } else if info.effectiveAudioOffsetMilliseconds != 0 {
                        // Lệch tiếng của clip (2026-12-30): huy hiệu "♪ +80".
                        Pill(
                            text: AudioOffsetText.badge(info.effectiveAudioOffsetMilliseconds),
                            foreground: Palette.accent, background: Palette.bgStage.opacity(0.85)
                        )
                        .padding(6)
                        .help(Text("Clip này có Lệch tiếng"))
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
                Image(systemName: info.isGeneratedBackground ? "water.waves" : (info.kind == .video ? "film" : "photo"))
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
                if info.isGeneratedBackground {
                    if GeneratedBackground.builtIn(info.id) != nil {
                        Text("Dựng sẵn")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text3)
                    }
                    Text("lặp")
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text3)
                } else if let duration = info.duration, info.kind == .video {
                    Text(verbatim: LibraryRows.duration(duration))
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text3)
                }
            }
            if let lookID = info.lookID {
                AttachedLookBadge(lookID: lookID)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .background {
            // ⌥L (T1.19, mẫu duyệt 2026-12-17): bật tắt Lặp cho thẻ đang trỏ chuột; L, ⇧L đã là tua (T1.24).
            if isHovered && info.kind == .video && !isMissing {
                // G24: nút ẩn bằng `.hidden()` không nhận phím tắt trên macOS; trong suốt và không bấm được thì vẫn nhận.
                Button("") { environment.toggleLoop(info) }
                    .keyboardShortcut("l", modifiers: .option)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .sheet(isPresented: $picksCue) {
            CuePickerSheet(sourceID: info.id, title: UIText.s("Hết “%@” thì phát tiếp", "\(info.originalName)")) {
                target in
                environment.setEndAction(info, .cue(target))
            }
        }
        .overlay(alignment: .topLeading) {
            if environment.mediaSelection.isActive {
                SelectionCheck(
                    selected: environment.mediaSelection.ids.contains(info.id), locked: locked.contains(info.id)
                )
                .padding(6)
            }
        }
        .onTapGesture {
            let flags = NSEvent.modifierFlags
            let picks = environment.mediaSelection
            // Chọn nhiều (Phuoc 2026-12-30): đang chọn thì bấm chỉ đánh dấu; ⌘ bấm vào chế độ chọn.
            if picks.isActive || flags.contains(.command) {
                if picks.isActive && flags.contains(.shift) {
                    picks.extend(to: info.id, order: order, locked: locked)
                } else {
                    picks.toggle(info.id, locked: !environment.canDeleteMedia(info.id))
                }
                return
            }
            // T1.28: giữ ⌥ bấm là Xem thử (LED chưa đổi); thẻ không xem thử được thì như bấm thường.
            if flags.contains(.option), environment.openPreviewTrial(for: info) {
                return
            }
            onSend()
        }
        .popover(isPresented: environment.previewTrialBinding(.media(info.id)), arrowEdge: .bottom) {
            PreviewTrialPopover().environment(environment)
        }
        .contextMenu {
            if isMissing {
                Button {
                    environment.chooseFileToRelink(info)
                } label: {
                    Text("Tìm lại tệp…")
                }
            }
            Button {
                environment.chooseFileToReplace(info)
            } label: {
                Text("Thay bằng tệp khác…")
            }
            .disabled(environment.show?.state.isLocked == true)
            Divider()
            if info.isGeneratedBackground {
                Button {
                    environment.editGeneratedBackground(info.id)
                } label: {
                    Text("Sửa Nền chuyển động…")
                }
                Button {
                    Task { await environment.duplicateGeneratedBackground(info) }
                } label: {
                    Text("Nhân bản")
                }
                Divider()
            }
            AttachToItemMenuItem(attachment: environment.mediaAttachment(info))
            AttachToSlideMenuItems(attachment: environment.mediaAttachment(info))
            if isLive {
                let target: MediaTarget = onClip ? .clip : (onOverlay ? .overlay : .background)
                if environment.canPauseMedia(on: target) {
                    Button {
                        environment.toggleMediaPause(on: target)
                    } label: {
                        Text(verbatim: isPaused ? String(localized: "Phát tiếp") : String(localized: "Tạm dừng"))
                    }
                }
                Button {
                    environment.restartMedia(on: target)
                } label: {
                    Text("Phát lại từ đầu")
                }
                Divider()
            }
            if let role, !isLive {
                Button {
                    onSend()
                } label: {
                    Text(verbatim: UIText.s("Lên %@ ngay", "\(MediaRoleTab(role: role).title)"))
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
                    Text("Chuyển sang")
                }
                AttachedLookMenu(
                    subject: .media(info.id),
                    onSendKeeping: isLive || isMissing ? nil : { environment.keepingCurrentLook(onSend) })
                Divider()
            }
            if info.kind == .video && !info.isGeneratedBackground {
                Menu {
                    EndActionMenuItems(info: info) { picksCue = true }
                } label: {
                    Text("Khi phát hết")
                }
                .disabled(isMissing || environment.show?.state.isLocked == true)
                Button {
                    environment.editMediaCues(info.id)
                } label: {
                    Text(
                        verbatim: (info.cues?.isEmpty == false)
                            ? UIText.s("Mốc của clip (%@)…", "\(info.cues?.count ?? 0)")
                            : String(localized: "Mốc của clip…"))
                }
                .disabled(isMissing)
                Button {
                    environment.editAudioOffset(info.id)
                } label: {
                    let offset = info.effectiveAudioOffsetMilliseconds
                    Text(
                        verbatim: offset != 0
                            ? UIText.s("Lệch tiếng (%@)…", AudioOffsetText.value(offset))
                            : String(localized: "Lệch tiếng…"))
                }
                .disabled(isMissing || info.hasAudio == false)
                thumbnailMenu.disabled(isMissing)
            }
            if info.kind != .audio {
                Button {
                    environment.beginPreServiceLoop(media: [info.id])
                } label: {
                    Text("Tạo Vòng trước giờ nhóm…")
                }
            }
            Menu {
                // Chỉ danh sách của ngăn media này (mỗi ngăn danh sách riêng, 2026-12-29).
                let layer = environment.playlistLayer(of: info) ?? .background
                let ownPlaylists = playlists.filter { MediaPlaylistSplit.belongs($0, to: layer) }
                ForEach(ownPlaylists) { playlist in
                    Toggle(
                        isOn: Binding(
                            get: { playlist.items.contains(info.id) },
                            set: { environment.setMedia([info.id], inPlaylist: playlist.id, $0) })
                    ) {
                        Text(verbatim: playlist.name)
                    }
                }
                if !ownPlaylists.isEmpty {
                    Divider()
                }
                Button {
                    environment.newMediaPlaylist(items: [info.id], layer: layer)
                } label: {
                    Text("Danh sách mới…")
                }
            } label: {
                Text("Danh sách phát")
            }
            if let inPlaylist {
                Button {
                    environment.setMedia([info.id], inPlaylist: inPlaylist, false)
                } label: {
                    Text("Bỏ khỏi danh sách này")
                }
            }
            Divider()
            Button {
                if let item = environment.planItem(for: LibraryRows.row(for: info)) {
                    environment.appendToPlan(item)
                }
            } label: {
                Text("Thêm vào chương trình")
            }
            .disabled(isMissing || environment.activePlan == nil)
            if environment.isQuickPinned(info.id) {
                Button {
                    environment.toggleQuickPin(info.id, layer: .background)
                } label: {
                    Text("Gỡ khỏi Bảng bấm nhanh")
                }
                .disabled(!environment.canEditQuickBoard)
            } else {
                // TD.7 (mẫu `design/live.html`): ghim vào ô kế sau các ô đã ghim, chọn lớp đích.
                Menu {
                    Button {
                        environment.toggleQuickPin(info.id, layer: .background)
                    } label: {
                        Text("Lên Nền")
                    }
                    Button {
                        environment.toggleQuickPin(info.id, layer: .overlay)
                    } label: {
                        Text("Lên Lớp phủ")
                    }
                } label: {
                    Text("Ghim vào Bảng bấm nhanh")
                } primaryAction: {
                    environment.toggleQuickPin(info.id, layer: role == .overlay ? .overlay : .background)
                }
                .disabled(!environment.canEditQuickBoard)
            }
            Divider()
            Button(role: .destructive) {
                Task {
                    deleteReferences = await environment.mediaDeleteReferences(info.id)
                    confirmsDelete = true
                }
            } label: {
                Text(
                    verbatim: isLive
                        ? String(localized: "Xoá khỏi thư viện… (gỡ khỏi màn trước)")
                        : String(localized: "Xoá khỏi thư viện…"))
            }
            .disabled(!environment.canDeleteMedia(info.id))
        }
        .alert(
            Text(verbatim: MediaDeleteText.title(info.originalName)), isPresented: $confirmsDelete
        ) {
            Button(role: .destructive) {
                Task { deleteNote = await environment.deleteMedia(info.id) }
            } label: {
                Text("Xoá")
            }
            Button(role: .cancel) {
            } label: {
                Text("Giữ lại")
            }
        } message: {
            Text(verbatim: MediaDeleteText.message(references: deleteReferences))
        }
        .alert(
            Text("Chưa xoá được media"),
            isPresented: Binding(get: { deleteNote != nil }, set: { if !$0 { deleteNote = nil } })
        ) {
            Button(role: .cancel) {
            } label: {
                Text("Đóng")
            }
        } message: {
            Text(verbatim: deleteNote ?? "")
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
                    Text(verbatim: UIText.s("Lấy khung đang chiếu (%@)", "\(MediaThumbnailMarks.clock(position))"))
                }
            }
            ForEach(MediaThumbnailMarks.marks(duration: info.duration), id: \.self) { mark in
                Button {
                    environment.setMediaThumbnail(info, frameAt: mark)
                } label: {
                    Text(verbatim: UIText.s("Lấy khung ở %@", "\(MediaThumbnailMarks.clock(mark))"))
                }
            }
            Button {
                environment.chooseMediaThumbnailImage(info)
            } label: {
                Text("Chọn ảnh từ tệp…")
            }
            Divider()
            Button {
                environment.resetMediaThumbnail(info)
            } label: {
                Text("Dùng lại ảnh mặc định (giây thứ 3)")
            }
            .disabled(!environment.mediaThumbnails.isCustom(info.id))
        } label: {
            Text("Ảnh đại diện")
        }
    }
}

/// Hình thu nhỏ 16:9 của một media; chưa có ảnh thì nền tối với biểu tượng loại.
struct MediaThumbnailView: View {
    let info: MediaAssetInfo
    var isMissing = false
    /// Nền ô cờ (ngăn Lớp phủ, T1.23) để thấy phần trong suốt.
    var checkerboard = false
    /// Phủ kín khung chứa, không giữ tỉ lệ 16:9, không bo góc: chỗ chứa tự cắt hình (ô đầu dòng ô Lớp, Phuoc
    /// 2026-12-31 "Vẫn bị hở cam chỗ bo góc, chưa cắt thẳng ở cạnh phải thumb").
    var bare = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Group {
            if bare {
                card
            } else {
                card
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            }
        }
        // Tự xin ảnh khi hiện ra: sau khi mở lại app, ảnh đệm chưa nạp thì chỉ lưới Media xin, nên ô Lớp và kết quả
        // tìm hiện biểu tượng xám (Mac Studio 31/12, ảnh vừa nhập). Hàng đợi bỏ qua yêu cầu trùng, có thời hạn.
        .onAppear(perform: requestImage)
        .onChange(of: info.id) { requestImage() }
    }

    private func requestImage() {
        guard !isMissing, !info.isGeneratedBackground else { return }
        environment.mediaThumbnails.request(
            info, file: environment.content?.mediaURL(info.id), libraryRoot: environment.library?.root)
    }

    @ViewBuilder private var card: some View {
        let thumbs = environment.mediaThumbnails
        let _ = thumbs.revision
        ZStack {
            Palette.bgStage
            if checkerboard && !isMissing {
                CheckerboardView()
            }
            if info.isGeneratedBackground, !isMissing {
                // Nền chuyển động không có tệp hình: thẻ tô theo bộ màu của nền.
                GeneratedSwatch(palette: environment.content?.generatedBackground(info.id)?.palette ?? [])
            } else if let image = thumbs.image(for: info.id), !isMissing {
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
                Pill(
                    text: String(localized: "Không lấy được ảnh"), foreground: Palette.text2,
                    background: Palette.bgRaised
                )
                .padding(6)
            }
        }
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

/// Thẻ Nguồn Zoom trong ngăn Nền: bấm là bật, tắt (cùng việc với `F4`).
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
            .liveBreathing(isLive)
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(
                        isLive ? Palette.accent : (isHovered ? Palette.text3 : Palette.lineStrong),
                        lineWidth: isLive ? 2 : 1)
            )
            HStack(spacing: 6) {
                Image(systemName: "person.3").font(.system(size: 11)).foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
                Text("Zoom source").font(Typography.control).foregroundStyle(isLive ? Palette.accent : Palette.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                KeyCap(keys: "F4", bare: true)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
            if hovering { Task { await environment.zoomSource.refreshPreview() } }
        }
        .onTapGesture { Task { await environment.toggleZoomSource() } }
        .help(Text("Turn the Zoom source on or off as the background") + Text(verbatim: " (F4)"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isLive ? [.isButton, .isSelected] : .isButton)
    }
}

/// Danh sách âm thanh của khung Media (T1.18): bấm là phát ngay (mờ chéo bản đang phát), `⌥` bấm thêm vào hàng chờ.
private struct AudioList: View {
    let items: [MediaAssetInfo]
    /// Danh sách phát đang xem: bấm một bản thì phát tiếp hoặc lặp theo danh sách (T1.21), kéo dòng để đổi thứ tự.
    var playlistID: UUID?
    /// Dòng chọn bằng phím khi khung nhận phím.
    var keySelection: MediaID?
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let state = environment.show?.state
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items) { info in
                AudioRow(
                    info: info, isPlaying: state?.audio?.mediaID == info.id,
                    queuePosition: state?.audioQueue.firstIndex(of: info.id), playlistID: playlistID,
                    order: items.map(\.id)
                )
                .overlay { KeySelectionRing(active: keySelection == info.id) }
                .id(info.id)
            }
            if items.isEmpty {
                Text("Chưa có âm thanh")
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
            .buttonStyle(.hoverPlain)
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
                    KeyCap(keys: "F7", bare: true)
                }
                .frame(height: 24)
                .padding(.horizontal, 4)
            }
            .buttonStyle(.hoverPlain)
            .help(Text("Fade out the music") + Text(verbatim: " (F7, ⇧F7)"))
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
    /// Thứ tự dòng đang hiện (`⇧` bấm chọn dãy khi đang chọn nhiều).
    var order: [MediaID] = []
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let isMissing = environment.content?.mediaURL(info.id) == nil
        let picks = environment.mediaSelection
        let isPicked = picks.ids.contains(info.id)
        HStack(spacing: 8) {
            if picks.isActive {
                SelectionCheck(selected: isPicked, locked: !environment.canDeleteMedia(info.id))
            }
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
                isPlaying || isPicked ? Palette.accent : Palette.line, lineWidth: isPicked ? 2 : 1)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            let flags = NSEvent.modifierFlags
            if picks.isActive || flags.contains(.command) {
                let locked = Set(order.filter { !environment.canDeleteMedia($0) })
                if picks.isActive && flags.contains(.shift) {
                    picks.extend(to: info.id, order: order, locked: locked)
                } else {
                    picks.toggle(info.id, locked: locked.contains(info.id))
                }
                return
            }
            guard !isMissing, !isPlaying else { return }
            environment.playAudio(
                info.id, inPlaylist: playlistID, enqueue: NSEvent.modifierFlags.contains(.option))
        }
        .contextMenu {
            if isMissing {
                Button {
                    environment.chooseFileToRelink(info)
                } label: {
                    Text("Tìm lại tệp…")
                }
            }
            Button {
                environment.chooseFileToReplace(info)
            } label: {
                Text("Thay bằng tệp khác…")
            }
            .disabled(environment.show?.state.isLocked == true)
            Divider()
            AttachToItemMenuItem(attachment: .audio(info.id))
            AttachToSlideMenuItems(attachment: .audio(info.id))
            Button("Play now") { environment.send(.playAudio(info.id, loop: false)) }
                .disabled(isMissing)
            Button("Play on loop") { environment.send(.playAudio(info.id, loop: true)) }
                .disabled(isMissing)
            Button("Add to queue") { environment.playAudioMedia(info.id, enqueue: true) }
                .disabled(isMissing)
            Divider()
            Button {
                environment.toggleQuickPin(info.id, layer: .audio)
            } label: {
                Text(
                    verbatim: environment.isQuickPinned(info.id)
                        ? String(localized: "Gỡ khỏi Bảng bấm nhanh")
                        : String(localized: "Ghim vào Bảng bấm nhanh (bấm là phát, bấm lại là tắt)"))
            }
            .disabled(!environment.canEditQuickBoard)
            if let playlistID {
                Divider()
                Button {
                    environment.setMedia([info.id], inPlaylist: playlistID, false)
                } label: {
                    Text("Bỏ khỏi danh sách này")
                }
            }
        }
        .draggable(info.id.rawValue)
        .dropDestination(for: String.self) { values, _ in
            guard let playlistID else { return false }
            let dragged = LibraryDrag.mediaIDs(in: values).filter { $0 != info.id }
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

/// Viền nháy quanh thẻ media sau "Về đang chiếu" (`⌃⌘L`): chỉ đổi độ đục, không đổi bố cục, không chặn bấm.
/// Viền cam của ô chọn bằng phím (khung Media nhận phím).
private struct KeySelectionRing: View {
    let active: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: Metrics.radius)
            .strokeBorder(Palette.accent, lineWidth: 2)
            .opacity(active ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct RevealFlash: View {
    let active: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: Metrics.radius + 3)
            .strokeBorder(Palette.accent, lineWidth: 3)
            .padding(-4)
            .opacity(active ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Ô tick trên thẻ khi đang chọn nhiều (mẫu `design/media-multi-select.html`): khoá thì mờ, có lời "Đang trên màn".
struct SelectionCheck: View {
    let selected: Bool
    let locked: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5)
                .fill(selected ? Palette.accent : Color.black.opacity(0.45))
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(selected ? Palette.accent : Color.white.opacity(0.75), lineWidth: 1.5)
            if selected {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.onAccent)
            }
        }
        .frame(width: 19, height: 19)
        .opacity(locked ? 0.35 : 1)
        .help(locked ? Text("Đang trên màn hoặc đang Khoá, không chọn được") : Text(verbatim: ""))
        .accessibilityLabel(selected ? Text("Đã chọn") : Text("Chưa chọn"))
    }
}
