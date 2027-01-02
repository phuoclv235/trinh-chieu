import CoreModel
import SwiftUI

/// Một dòng của ô chọn nội dung cho Bảng bấm nhanh: media, bài hát, bộ trình chiếu, Thao tác nhanh, Nguồn vào.
struct QuickContentChoice: Identifiable, Hashable {
    enum Category: Hashable, CaseIterable {
        case all
        case media
        case document
        case macro
        case input
    }

    let id: String
    let target: QuickTarget
    let title: String
    let systemImage: String
    let group: Category
}

extension AppEnvironment {
    /// Đích ô của một media: âm thanh lên lớp Âm thanh, media ngăn Lớp phủ lên Lớp phủ, còn lại lên Nền.
    func quickMediaTarget(_ info: MediaAssetInfo) -> QuickTarget {
        let layer: QuickMediaLayer = info.kind == .audio ? .audio : (info.role == .overlay ? .overlay : .background)
        return .media(info.id, layer: layer)
    }

    /// Mọi nội dung ghim được từ ô "+", mỗi nhóm xếp theo tên.
    var quickContentChoices: [QuickContentChoice] {
        guard let library else { return [] }
        func byName(_ lhs: QuickContentChoice, _ rhs: QuickContentChoice) -> Bool {
            lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        let media = library.media.values.map { info in
            QuickContentChoice(
                id: "m:" + info.id.rawValue, target: quickMediaTarget(info), title: info.originalName,
                systemImage: info.kind == .audio ? "music.note" : (info.kind == .video ? "film" : "photo"),
                group: .media)
        }
        let documents = library.presentations.values.map { presentation in
            QuickContentChoice(
                id: "d:" + presentation.id.uuidString, target: .document(presentation.id), title: presentation.title,
                systemImage: presentation.kind == .song ? "music.quarternote.3" : "rectangle.stack", group: .document)
        }
        let macros = quickMacroChoices.map { macro in
            QuickContentChoice(
                id: "q:" + macro.id.uuidString, target: .macro(macro.id), title: macro.name,
                systemImage: "bolt", group: .macro)
        }
        var inputs = captureSources.list.sources.map { source in
            QuickContentChoice(
                id: "i:" + source.id.rawValue, target: .input(source.id, layer: .zoom), title: source.name,
                systemImage: "video", group: .input)
        }
        inputs.append(
            QuickContentChoice(
                id: "z:ribbon", target: .zoomRibbon, title: String(localized: "Dải Zoom dưới LED"),
                systemImage: "rectangle.bottomthird.inset.filled", group: .input))
        return media.sorted(by: byName) + documents.sorted(by: byName) + macros + inputs
    }
}

/// Ô chọn nội dung: tìm không dấu, lọc theo nhóm, nội dung đã có ô thì mờ kèm số phím của ô đó.
struct QuickContentPicker: View {
    /// Đích đang là nội dung của ô (đổi nội dung); `nil` khi thêm ô.
    let current: QuickTarget?
    let onPick: (QuickTarget) -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var query = ""
    @State private var group: QuickContentChoice.Category = .all
    @FocusState private var searchFocused: Bool

    var body: some View {
        let results = filtered
        VStack(alignment: .leading, spacing: 8) {
            TextField(text: $query, prompt: Text("Tìm media, bài, Thao tác nhanh")) {
                Text("Tìm nội dung")
            }
            .textFieldStyle(.roundedBorder)
            .focused($searchFocused)
            .onSubmit {
                if let first = results.first(where: { pinnedKey($0) == nil }) { onPick(first.target) }
            }
            SegmentedChoice(
                options: [
                    // Chỉ biểu tượng, tên nhóm ở chú giải: năm nhóm chia đều 292 điểm thì chữ tiếng Việt bị cắt
                    // ("Thao t…", "Nguồ…", Mac Studio 01/01).
                    .init(value: .all, title: UIText.s("Tất cả"), systemImage: "square.grid.2x2"),
                    .init(value: .media, title: UIText.s("Media"), systemImage: "photo.on.rectangle"),
                    .init(value: .document, title: UIText.s("Bài"), systemImage: "music.quarternote.3"),
                    .init(value: .macro, title: UIText.s("Thao tác"), systemImage: "bolt"),
                    .init(value: .input, title: UIText.s("Nguồn vào"), systemImage: "video"),
                ],
                selection: $group,
                accessibilityTitle: Text("Nhóm nội dung"),
                small: true,
                fills: true
            )
            .frame(maxWidth: .infinity)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if results.isEmpty {
                        Text("Không có nội dung khớp.")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text3)
                            .padding(.vertical, 6)
                    }
                    ForEach(results) { choice in
                        row(choice)
                    }
                }
            }
            .frame(height: 200)
            .thinScrollers()
        }
        .onAppear {
            // Đợi một nhịp: mở từ nút "Đổi…" của bảng Sửa ô thì ô Tên nhãn vừa nhả con trỏ (Mac Studio 02/01).
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private func row(_ choice: QuickContentChoice) -> some View {
        let pinned = pinnedKey(choice)
        let isCurrent = current.map { QuickBoardEdit.sameTarget($0, choice.target) } ?? false
        return Button {
            onPick(choice.target)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: choice.systemImage)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.text3)
                    .frame(width: 16)
                Text(verbatim: choice.title)
                    .font(Typography.control)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                } else if let pinned {
                    Text(verbatim: pinned)
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text3)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .disabled(pinned != nil || isCurrent)
        .opacity(pinned != nil && !isCurrent ? 0.45 : 1)
        .help(pinned.map { Text(verbatim: UIText.s("Đã có ô %@", $0)) } ?? Text(verbatim: choice.title))
    }

    private var filtered: [QuickContentChoice] {
        // Khớp từng từ riêng lẻ, không dấu, không theo thứ tự: "bia 24" ra "Ảnh bìa chương trình… 24.png".
        let words = CuePickerSheet.fold(query).split(whereSeparator: \.isWhitespace)
        return environment.quickContentChoices.filter { choice in
            guard group == .all || choice.group == group else { return false }
            let title = CuePickerSheet.fold(choice.title)
            return words.allSatisfy { title.contains($0) }
        }
    }

    /// Phím của ô đang giữ nội dung này ("Trang 2 · ⌃3" hay "⌃3"), hoặc `nil` nếu chưa có ô.
    private func pinnedKey(_ choice: QuickContentChoice) -> String? {
        guard let board = environment.library?.quickBoard,
            let item = board.pinned.first(where: { QuickBoardEdit.sameTarget($0.target, choice.target) }),
            let position = item.position
        else { return nil }
        let key = "⌃\(position % QuickBoard.pageSize + 1)"
        let page = position / QuickBoard.pageSize
        return page == 0 ? key : UIText.s("Trang %@ · %@", "\(page + 1)", key)
    }
}

/// Bảng nổi của ô "+": bấm vào đâu trên ô cũng mở (Phuoc 01/01: "chưa cho click vào ô có dấu +"). Chọn nội dung là
/// thêm ô vào đúng vị trí; cuối bảng là các lối tắt cũ của menu "+".
struct QuickAddPanel: View {
    let position: Int
    let onDone: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var kind = QuickKind.shortcut

    var body: some View {
        let editable = environment.canEditQuickBoard
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: UIText.s("Thêm ô ⌃%@", "\(position % QuickBoard.pageSize + 1)"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.text)
            if !editable {
                Text("Đang khoá: mở khoá để thêm ô.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.lock)
            }
            HStack(spacing: 8) {
                Text("Loại ô")
                    .font(Typography.control)
                    .foregroundStyle(Palette.text2)
                    .frame(width: 84, alignment: .leading)
                QuickKindChoice(selection: $kind)
            }
            .disabled(!editable)
            QuickContentPicker(current: nil) { target in
                if environment.pinQuickTarget(target, at: position, kind: kind) { onDone() }
            }
            .disabled(!editable)
            Divider()
            HStack(spacing: 6) {
                Button {
                    onDone()
                    environment.openMacroCapture(pinAt: position)
                } label: {
                    Text("Lưu đang chiếu thành ô…")
                }
                .buttonStyle(.hoverPlain)
                .disabled(environment.library == nil)
                .help(Text("⌃⌥⌘S"))
                Spacer(minLength: 4)
                if environment.quickHiddenCount > 0 {
                    Button {
                        environment.showHiddenQuickMedia()
                    } label: {
                        Text(verbatim: UIText.s("Hiện lại ô đã ẩn (%@)", "\(environment.quickHiddenCount)"))
                    }
                    .buttonStyle(.hoverPlain)
                    .disabled(!editable)
                }
            }
            .font(Typography.control)
            .foregroundStyle(Palette.text2)
        }
        .frame(width: Self.contentWidth, alignment: .leading)
        .padding(12)
    }

    /// Bề ngang nội dung bảng nổi (mẫu `design/quick-cell-editor.html`, kiểu A rộng 316 kể cả lề).
    static let contentWidth: CGFloat = 292
}

/// Bảng nổi "Sửa ô ⌃n" (kiểu A, mẫu `design/quick-cell-editor.html`, Phuoc chọn 2027-01-01): tên nhãn, đổi nội
/// dung, hình ô, cách chạy khi bấm (lớp đích, Khi phát hết của media), trang, gỡ. Mọi thay đổi áp ngay, `⌘Z` hoàn tác;
/// Đang khoá thì xem được mà không sửa. Mở bằng chuột phải › Sửa ô… (không dùng nhấp đúp: nhận nhấp đúp làm bấm đơn
/// lên màn chậm đi).
struct QuickCellEditor: View {
    let itemID: UUID
    let onClose: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var draftTitle = ""
    @State private var isChangingContent = false
    @State private var isPickingCue = false
    @FocusState private var titleFocused: Bool

    private var item: QuickItem? {
        environment.library?.quickBoard.pinned.first { $0.id == itemID }
    }

    var body: some View {
        let editable = environment.canEditQuickBoard
        VStack(alignment: .leading, spacing: 10) {
            header
            if !editable {
                Text("Đang khoá: mở khoá để sửa ô.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.lock)
            }
            if let item {
                VStack(alignment: .leading, spacing: 10) {
                    field(String(localized: "Tên nhãn")) {
                        TextField(text: $draftTitle, prompt: Text(verbatim: targetTitle(item))) {
                            Text("Tên nhãn")
                        }
                        .textFieldStyle(.roundedBorder)
                        .focused($titleFocused)
                        .onSubmit(commitTitle)
                    }
                    field(String(localized: "Nội dung")) {
                        contentRow(item)
                    }
                    if isChangingContent {
                        QuickContentPicker(current: item.target) { target in
                            if environment.replaceQuickTarget(itemID, with: target) { isChangingContent = false }
                        }
                    }
                    field(String(localized: "Loại ô")) {
                        QuickKindChoice(
                            selection: Binding(
                                get: { item.kind ?? .shortcut }, set: { environment.setQuickKind(itemID, $0) }))
                    }
                    if item.isPackage {
                        packageSection(item)
                    }
                    Divider()
                    sectionTitle(String(localized: "Hình ô"))
                    QuickAppearanceSection(itemID: itemID)
                    pressSection(item)
                }
                .disabled(!editable)
                .opacity(editable ? 1 : 0.5)
                Divider()
                footer(item, editable: editable)
            }
        }
        .frame(width: QuickAddPanel.contentWidth, alignment: .leading)
        .padding(12)
        .onAppear { draftTitle = item?.title ?? "" }
        .onDisappear(perform: commitTitle)
        .onChange(of: item == nil) { _, gone in
            if gone { onClose() }
        }
        .sheet(isPresented: $isPickingCue) {
            if let info = mediaInfo {
                CuePickerSheet(sourceID: info.id, title: UIText.s("Hết “%@” thì phát tiếp", "\(info.originalName)")) {
                    target in
                    environment.setQuickEndAction(itemID, .cue(target))
                }
            }
        }
    }

    private var header: some View {
        let position = item?.position ?? 0
        let page = position / QuickBoard.pageSize
        return HStack(alignment: .firstTextBaseline) {
            Text(verbatim: UIText.s("Sửa ô ⌃%@", "\(position % QuickBoard.pageSize + 1)"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.text)
            Spacer(minLength: 4)
            Text(verbatim: UIText.s("Trang %@", "\(page + 1)"))
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
        }
    }

    private func contentRow(_ item: QuickItem) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: targetTitle(item))
                .font(Typography.control)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Button {
                if !isChangingContent {
                    commitTitle()
                    titleFocused = false
                }
                isChangingContent.toggle()
            } label: {
                if isChangingContent { Text("Xong") } else { Text("Đổi…") }
            }
            .buttonStyle(.hoverPlain)
            .font(Typography.control)
            .foregroundStyle(Palette.text2)
            .help(Text("Đổi nội dung, giữ tên, hình, vị trí và phím tắt của ô"))
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgStage))
    }

    /// Khi bấm: ô media có lớp đích (hình, video), Khi phát hết riêng của ô (video) và Bấm lần nữa (mọi ô media).
    @ViewBuilder private func pressSection(_ item: QuickItem) -> some View {
        if case .media(_, let layer) = item.target, let info = mediaInfo {
            Divider()
            sectionTitle(String(localized: "Khi bấm"))
            if layer != .audio {
                let followsRole = info.role != nil
                field(String(localized: "Lên lớp")) {
                    SegmentedChoice(
                        options: [
                            .init(value: QuickMediaLayer.background, title: UIText.s("Nền")),
                            .init(value: QuickMediaLayer.overlay, title: UIText.s("Lớp phủ")),
                        ],
                        selection: Binding(
                            get: { layer }, set: { environment.setQuickLayer(itemID, layer: $0) }),
                        accessibilityTitle: Text("Lên lớp"),
                        small: true,
                        fills: true,
                        disabled: followsRole ? [.background, .overlay] : [],
                        disabledHelp: String(localized: "Đang theo ngăn của media")
                    )
                }
            }
            if info.kind == .video {
                field(String(localized: "Khi phát hết ô")) {  // bản Việt "Khi phát hết", bản Anh ngắn "At end"
                    Menu {
                        cellEndActionItems(item, info: info)
                    } label: {
                        Text(verbatim: cellEndActionLabel(item, info: info))
                            .font(Typography.control)
                            .lineLimit(1)
                    }
                    .menuStyle(.borderlessButton)
                    .menuHover()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            field(String(localized: "Bấm lần nữa")) {
                SegmentedChoice(
                    options: [
                        .init(value: QuickRepress.nothing, title: UIText.s("Giữ")),
                        .init(value: QuickRepress.off, title: UIText.s("Tắt lớp")),
                        .init(value: QuickRepress.restart, title: UIText.s("Phát lại")),
                    ],
                    selection: Binding(
                        get: { item.repress ?? QuickRepress.default(for: item.target, kind: item.kind) },
                        set: { environment.setQuickRepress(itemID, $0) }),
                    accessibilityTitle: Text("Bấm lần nữa"),
                    small: true,
                    fills: true,
                    disabled: info.kind == .image ? [.restart] : [],
                    disabledHelp: String(localized: "Ảnh không phát lại được")
                )
            }
        }
    }

    /// Trình đơn Khi phát hết của ô: "Theo media" (cài đặt của media) hay một chế độ riêng chỉ cho lần phát do ô mở.
    @ViewBuilder private func cellEndActionItems(_ item: QuickItem, info: MediaAssetInfo) -> some View {
        Toggle(
            isOn: Binding(
                get: { item.endAction == nil }, set: { _ in environment.setQuickEndAction(itemID, nil) })
        ) {
            Text(verbatim: UIText.s("Theo media · %@", EndActionText.title(info.effectiveEndAction)))
        }
        Divider()
        let current = item.endAction ?? info.effectiveEndAction
        ForEach(Array(EndActionText.choices(current: current).enumerated()), id: \.offset) { _, choice in
            Toggle(
                isOn: Binding(
                    get: { item.endAction.map { EndActionText.sameMode(choice, $0) } ?? false },
                    set: { _ in
                        if case .cue = choice {
                            isPickingCue = true
                        } else {
                            environment.setQuickEndAction(itemID, choice)
                        }
                    })
            ) {
                Label {
                    Text(verbatim: EndActionText.title(choice))
                } icon: {
                    Image(systemName: EndActionText.icon(choice))
                }
            }
        }
    }

    private func footer(_ item: QuickItem, editable: Bool) -> some View {
        let page = (item.position ?? 0) / QuickBoard.pageSize
        return HStack(spacing: 4) {
            Text("Trang ô")  // bản Việt hiện "Trang", bản Anh "Page" (khoá "Trang" đã là "Slide")
                .font(Typography.control)
                .foregroundStyle(Palette.text2)
                .padding(.trailing, 2)
            ForEach(0..<QuickBoard.pageCount, id: \.self) { target in
                let count = environment.library?.quickBoard.items(onPage: target).count ?? 0
                let full = target != page && count >= QuickBoard.pageSize
                Button {
                    environment.moveQuickItem(itemID, to: target * QuickBoard.pageSize + count)
                } label: {
                    Text(verbatim: "\(target + 1)")
                        .font(Typography.controlStrong)
                        .foregroundStyle(target == page ? Palette.accent : Palette.text2)
                        .frame(width: 24, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(target == page ? Palette.accentSoft : Palette.bgRaised))
                }
                .buttonStyle(.hoverPlain)
                .disabled(!editable || target == page || full)
                .opacity(full ? 0.4 : 1)
                .help(
                    Text(
                        verbatim: full
                            ? String(localized: "Trang này đã đủ 9 ô")
                            : UIText.s("Chuyển sang trang %@", "\(target + 1)")))
            }
            Spacer(minLength: 4)
            Button {
                onClose()
                environment.unpinQuickItem(itemID)
            } label: {
                Text("Gỡ ô")
                    .font(Typography.control)
                    .foregroundStyle(Palette.danger)
            }
            .buttonStyle(.hoverPlain)
            .disabled(!editable)
        }
    }

    /// Khối "Gói gồm" của ô Gói: từng lớp hình và nhạc khi bấm gói. Lớp gói không dùng ghi "gỡ" (mờ); gói không có
    /// nhạc thì nhạc đang phát dừng (chữ cam, vì đây là thứ dễ bất ngờ nhất).
    @ViewBuilder private func packageSection(_ item: QuickItem) -> some View {
        if let content = environment.content {
            let uses = QuickBoardResolver.packageUses(item.target, provider: content)
            let own: String = {
                if case .macro = item.target { return String(localized: "Theo các bước") }
                return targetTitle(item)
            }()
            VStack(alignment: .leading, spacing: 4) {
                // Bản Việt "Gói gồm"; khoá "Gói gồm" đã là của gói chẩn đoán.
                sectionTitle(String(localized: "Gói gồm (ô)"))
                ForEach(Self.packageRows, id: \.layer) { row in
                    packageLine(
                        row.title, value: uses.layers.contains(row.layer) ? own : nil, removed: String(localized: "gỡ"))
                }
                packageLine(
                    String(localized: "Nhạc"), value: uses.audio ? own : nil,
                    removed: String(localized: "dừng nhạc đang phát"), warns: true)
            }
        }
    }

    private struct PackageRow {
        let layer: LayerKind
        let title: String
    }

    private static var packageRows: [PackageRow] {
        [
            PackageRow(layer: .background, title: String(localized: "Nền")),
            PackageRow(layer: .slide, title: String(localized: "Trang")),
            PackageRow(layer: .clip, title: String(localized: "Clip")),
            PackageRow(layer: .overlay, title: String(localized: "Lớp phủ")),
        ]
    }

    private func packageLine(_ title: String, value: String?, removed: String, warns: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: title)
                .foregroundStyle(Palette.text2)
                .frame(width: 84, alignment: .leading)
            if let value {
                Text(verbatim: value).foregroundStyle(Palette.text).lineLimit(1).truncationMode(.middle)
            } else if warns {
                Text(verbatim: removed).foregroundStyle(Palette.accent)
            } else {
                Text(verbatim: removed).foregroundStyle(Palette.text3)
            }
        }
        .font(Typography.control)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: label)
                .font(Typography.control)
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: 84, alignment: .leading)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(verbatim: text.uppercased())
            .font(.system(size: 10, weight: .bold))
            .kerning(0.4)
            .foregroundStyle(Palette.text3)
    }

    private var mediaInfo: MediaAssetInfo? {
        guard case .media(let id, _) = item?.target else { return nil }
        return environment.library?.media[id]
    }

    private func targetTitle(_ item: QuickItem) -> String {
        var copy = item
        copy.title = nil
        return QuickBoardEdit.title(
            for: QuickBoardResolver.Slot(
                index: item.position ?? 0, item: copy, isPinned: true, isAvailable: true, isActive: false),
            environment: environment)
    }

    /// Nhãn nút Khi phát hết của ô: chế độ riêng của ô, hay "Theo media · <chế độ của media>".
    private func cellEndActionLabel(_ item: QuickItem, info: MediaAssetInfo) -> String {
        if let own = item.endAction {
            if case .cue(let next) = own, let name = environment.library?.media[next]?.originalName {
                return "→ " + name
            }
            return Self.shortTitle(own)
        }
        return UIText.s("Theo media · %@", Self.shortTitle(info.effectiveEndAction))
    }

    /// Tên chế độ cho nút hẹp của bảng: "Dừng ở khung cuối" bản Anh rút còn "Hold last frame" (Mac Studio 02/01, 1180).
    private static func shortTitle(_ action: EndAction) -> String {
        if case .hold = action { return String(localized: "Dừng ở khung cuối (ngắn)") }
        return EndActionText.title(action)
    }

    private func commitTitle() {
        guard let item, (item.title ?? "") != draftTitle else { return }
        environment.renameQuickItem(itemID, to: draftTitle)
    }
}

/// Chọn loại ô (Phuoc 2027-01-02: "Phân loại theo kiểu package và short cut"): Lối tắt chỉ đổi lớp của ô, Gói dọn các
/// lớp không dùng và nhạc theo gói.
struct QuickKindChoice: View {
    @Binding var selection: QuickKind

    var body: some View {
        SegmentedChoice(
            options: [
                .init(value: QuickKind.shortcut, title: UIText.s("Lối tắt")),
                .init(value: QuickKind.package, title: UIText.s("Gói")),
            ],
            selection: $selection,
            accessibilityTitle: Text("Loại ô"),
            small: true,
            fills: true
        )
        .help(
            selection == .package
                ? Text("Gói: gỡ các lớp ô không dùng, nhạc theo gói") : Text("Lối tắt: chỉ đổi lớp của ô"))
    }
}
