import AppKit
import CoreModel
import LibraryStore
import SwiftUI

/// Khung Media cạnh khung Trang chiếu ở chế độ Trực tiếp (mẫu `design/live.html`, bố trí A, T1.17).
///
/// Một lần bấm là lên lớp đang chọn ở công tắc "Nền | Lớp phủ", chữ trên màn giữ nguyên, lưới trang không đổi.
/// `⇧` bấm là lên lớp còn lại. Đầu khung là Bảng bấm nhanh (`⌃1` đến `⌃9`, TD.7).
struct MediaPanel: View {
    /// Ẩn khung (`⌥⌘M`).
    let onHide: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @AppStorage("live.media.filter") private var filterRaw = MediaFilter.all.rawValue
    @State private var target: MediaTarget = .background
    @State private var query = ""
    @State private var items: [MediaAssetInfo] = []
    /// Nhóm đang lọc; rỗng là mọi nhóm.
    @AppStorage("live.media.group") private var groupRaw = ""
    @State private var groups: [String] = []
    @State private var isDropTargeted = false
    @FocusState private var searchFocused: Bool

    private var filter: MediaFilter {
        MediaFilter(rawValue: filterRaw) ?? .all
    }

    private var group: String? {
        groupRaw.isEmpty || !groups.contains(groupRaw) ? nil : groupRaw
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if target == .overlay {
                overlayHint
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    QuickBoardRow()
                    Hairline().padding(.vertical, 4)
                    sectionTitle
                    if filter == .inputs {
                        inputsGrid
                    } else if items.isEmpty {
                        EmptyStateView(
                            systemImage: query.isEmpty ? "photo.on.rectangle" : "magnifyingglass",
                            title: query.isEmpty ? "No media yet" : "No results",
                            message: query.isEmpty
                                ? "Media you import into the library appears here."
                                : "Try fewer words."
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                    } else {
                        mediaGrid
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.automatic)
        }
        .background(Palette.bgPanel)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                    .strokeBorder(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        // Kéo tệp hoặc thư mục từ Finder vào: nhập vào thư viện (và nhóm đang chọn).
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            let group = self.group
            Task { await environment.reportImport(files, group: group) }
            return true
        } isTargeted: {
            isDropTargeted = $0
        }
        .task(id: Reload(filter: filter, query: query, group: groupRaw, revision: environment.contentRevision)) {
            reload()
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
                    environment.chooseLibraryMedia(group: group)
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
            groupBar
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

    /// Hàng chip nhóm: bấm để lọc, kéo media vào chip để thêm vào nhóm, chuột phải để đổi tên hay xoá.
    private var groupBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                GroupChip(title: "Mọi nhóm", isSelected: group == nil) { groupRaw = "" }
                ForEach(groups, id: \.self) { name in
                    GroupChip(title: name, isSelected: group == name) {
                        groupRaw = group == name ? "" : name
                    }
                    .dropDestination(for: String.self) { values, _ in
                        for value in values { environment.setMedia(MediaID(value), inGroup: name, true) }
                        return !values.isEmpty
                    }
                    .contextMenu {
                        Button("Đổi tên nhóm…") {
                            if let new = MediaGroupPrompt.ask(title: "Đổi tên nhóm", value: name) {
                                environment.renameMediaGroup(name, to: new)
                                if groupRaw == name { groupRaw = new }
                            }
                        }
                        Button("Xoá nhóm (giữ media)") {
                            environment.deleteMediaGroup(name)
                            if groupRaw == name { groupRaw = "" }
                        }
                    }
                }
                Button {
                    if let name = MediaGroupPrompt.ask(title: "Nhóm mới", value: "") {
                        MediaGroups.emptyGroups.append(name)
                        groupRaw = name
                        reload()
                    }
                } label: {
                    Label("Nhóm", systemImage: "plus").font(Typography.caption)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Palette.text2)
                .help("Tạo nhóm mới. Kéo media vào chip để thêm vào nhóm.")
            }
        }
        .scrollIndicators(.never)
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
            Text(filterTitle).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
            if filter != .inputs {
                Text(verbatim: String(format: String(localized: "%lld items"), items.count))
                    .font(Typography.caption).foregroundStyle(Palette.text3)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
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
            AudioList(items: items)
        } else {
            imageGrid
        }
    }

    private var imageGrid: some View {
        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 14) {
            ForEach(items) { info in
                MediaCard(info: info, groups: groups) { shift in
                    send(info, shift: shift)
                }
            }
        }
    }

    private var inputsGrid: some View {
        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 14) {
            ZoomSourceCard()
        }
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
            target = MediaPanelRules.switchAfterSend(target, sent: chosen, keepOverlay: false)
        }
    }

    // MARK: - Nạp

    private struct Reload: Equatable {
        let filter: MediaFilter
        let query: String
        let group: String
        let revision: Int
    }

    private func reload() {
        guard let library = environment.library else {
            items = []
            return
        }
        groups = MediaGroups.all(library.media.values, empty: MediaGroups.emptyGroups)
        let inGroup = MediaGroups.filter(Array(library.media.values), group: group)
        items = MediaPanelRules.filter(inGroup, filter: filter, query: query)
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
    var groups: [String] = []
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
            }
            Menu("Nhóm") {
                ForEach(groups, id: \.self) { name in
                    Toggle(
                        name,
                        isOn: Binding(
                            get: { info.tags.contains(name) },
                            set: { environment.setMedia(info.id, inGroup: name, $0) }))
                }
                Button("Nhóm mới…") {
                    if let name = MediaGroupPrompt.ask(title: "Nhóm mới", value: "") {
                        environment.setMedia(info.id, inGroup: name, true)
                    }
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
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
    }
}

/// Thẻ Nguồn Zoom trong bộ lọc "Nguồn vào": bấm là bật, tắt (cùng việc với `F5`).
private struct ZoomSourceCard: View {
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
                    queuePosition: state?.audioQueue.firstIndex(of: info.id))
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
            environment.playAudioMedia(info.id, enqueue: NSEvent.modifierFlags.contains(.option))
        }
        .contextMenu {
            Button("Play now") { environment.send(.playAudio(info.id, loop: false)) }
                .disabled(isMissing)
            Button("Play on loop") { environment.send(.playAudio(info.id, loop: true)) }
                .disabled(isMissing)
            Button("Add to queue") { environment.playAudioMedia(info.id, enqueue: true) }
                .disabled(isMissing)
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

/// Chip một nhóm media.
private struct GroupChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(Typography.caption)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .foregroundStyle(isSelected ? Palette.onAccent : Palette.text2)
                .background(Capsule().fill(isSelected ? Palette.accent : Palette.bgRaised))
        }
        .buttonStyle(.plain)
    }
}

/// Hộp hỏi tên nhóm.
enum MediaGroupPrompt {
    @MainActor static func ask(title: String, value: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "Lưu")
        alert.addButton(withTitle: "Huỷ")
        let field = NSTextField(string: value)
        field.placeholderString = "Ví dụ: Nền thờ phượng"
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return MediaGroups.normalized(field.stringValue)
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
