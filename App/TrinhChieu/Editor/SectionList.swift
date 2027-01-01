import CoreGraphics
import CoreModel
import Importers
import SwiftUI

/// Cột Trang của chế độ Thiết kế (mẫu `design/editor-lean.html`): đoạn dạng nhóm có nhãn và màu, trang là hình thu nhỏ
/// rộng trọn cột nên cột rộng ra thì slide lớn lên (thanh kéo ở đáy, hoặc kéo mép cột). Kéo thả trang trong đoạn và giữa
/// các đoạn; kéo tiêu đề đoạn để đổi thứ tự gốc.
struct SectionList: View {
    let presentation: Presentation
    /// Bề rộng cột.
    @Binding var width: Double
    @Environment(AppEnvironment.self) private var environment
    @FocusState private var isFocused: Bool
    @State private var relabeling: SlideGroup?

    var body: some View {
        let editing = environment.presentationEditing
        let cards = environment.editorCards()
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(presentation.groups.enumerated()), id: \.element.id) { groupIndex, group in
                            GroupSection(
                                group: group, groupIndex: groupIndex, firstNumber: firstNumber(of: groupIndex),
                                cards: cards, selectedSlideID: editing.selectedSlideID, width: CGFloat(width),
                                onSelect: { select($0) }, onRelabel: { relabeling = $0 })
                        }
                        // Thả vào cuối danh sách: đoạn kéo tới cuối thứ tự gốc.
                        Color.clear
                            .frame(height: 40)
                            .contentShape(Rectangle())
                            .dropDestination(for: DropItem.self) { items, _ in
                                SlideActions.dropAtEnd(items, in: presentation, environment: environment)
                            }
                    }
                }
                .thinScrollers()
                .onChange(of: editing.selectedSlideID) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
            SlideSizeControl(value: $width, range: EditorLayout.pageColumnRange, step: EditorLayout.pageColumnStep)
                .padding(.horizontal, SlideRow.margin)
                .frame(height: 36)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onKeyPress(.delete) {
            deleteSelected()
            return .handled
        }
        .onKeyPress(.upArrow) {
            moveSelection(by: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            moveSelection(by: 1)
            return .handled
        }
        .background { shortcuts }
        .sheet(item: $relabeling) { group in
            GroupLabelSheet(group: group) { label in
                environment.editPresentation(String(localized: "Rename section")) { $0.setGroupLabel(group.id, label) }
            }
        }
        .onAppear { prepareThumbnails(cards) }
        .onChange(of: cards?.cards ?? []) { _, _ in prepareThumbnails(cards) }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Trang").blockTitleStyle().lineLimit(1)
            Spacer(minLength: 4)
            Text(verbatim: "\(presentation.slideCount)")
                .font(Typography.numberSmall)
                .foregroundStyle(Palette.text3)
                .accessibilityLabel(
                    Text(verbatim: String(format: String(localized: "%lld slides"), presentation.slideCount)))
            IconButton(systemImage: "plus", label: "Add slide", shortcutHint: "⌘↩", small: true) {
                SlideActions.add(environment: environment)
            }
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.horizontal, SlideRow.margin)
        .frame(height: InspectorMetrics.columnHeader)
    }

    /// Phím tắt không có nút riêng: `⌘D` nhân đôi trang đang chọn.
    private var shortcuts: some View {
        Button {
            if let id = environment.presentationEditing.selectedSlideID {
                SlideActions.duplicate(id, environment: environment)
            }
        } label: {
            EmptyView()
        }
        .keyboardShortcut("d", modifiers: .command)
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func firstNumber(of groupIndex: Int) -> Int {
        presentation.groups.prefix(groupIndex).reduce(1) { $0 + $1.slides.count }
    }

    private func prepareThumbnails(_ cards: (cards: [SlideCard], provider: EditorContentProvider)?) {
        guard let cards else { return }
        environment.thumbnails.prepare(cards.cards, sequence: cards.provider.sequence, provider: cards.provider)
    }

    // MARK: - Thao tác

    private func select(_ id: UUID) {
        environment.presentationEditing.selectedSlideID = id
        isFocused = true
    }

    private func moveSelection(by step: Int) {
        SlideActions.moveSelection(in: presentation, environment: environment) { $0 + step }
    }

    private func deleteSelected() {
        guard let id = environment.presentationEditing.selectedSlideID else { return }
        SlideActions.delete(slideID: id, in: presentation, environment: environment)
    }
}

/// Nội dung kéo thả trong trình soạn, dạng chuỗi để dùng `Transferable` có sẵn của `String`.
enum DragPayload: Equatable {
    case slide(UUID)
    case group(UUID)

    init?(_ string: String) {
        let parts = string.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]) else { return nil }
        switch parts[0] {
        case "slide": self = .slide(id)
        case "group": self = .group(id)
        default: return nil
        }
    }

    var string: String {
        switch self {
        case .slide(let id): return "slide:\(id.uuidString)"
        case .group(let id): return "group:\(id.uuidString)"
        }
    }
}

/// Một đoạn: tiêu đề (kéo để đổi thứ tự gốc) và các trang.
private struct GroupSection: View {
    let group: SlideGroup
    let groupIndex: Int
    let firstNumber: Int
    let cards: (cards: [SlideCard], provider: EditorContentProvider)?
    let selectedSlideID: UUID?
    let width: CGFloat
    let onSelect: (UUID) -> Void
    let onRelabel: (SlideGroup) -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            groupHeader
            ForEach(Array(group.slides.enumerated()), id: \.element.id) { index, slide in
                SlideRow(
                    slide: slide, number: firstNumber + index, card: card(for: slide.id),
                    isSelected: slide.id == selectedSlideID, width: width
                )
                .id(slide.id)
                .onTapGesture { onSelect(slide.id) }
                .draggable(DragPayload.slide(slide.id).string)
                .dropDestination(for: DropItem.self) { items, location in
                    let half = SlideRow.height(column: width) / 2
                    return SlideActions.drop(
                        items, into: group, groupIndex: groupIndex, at: location.y > half ? index + 1 : index,
                        environment: environment)
                }
                .contextMenu { SlideMenu(slide: slide, group: group, onRelabel: onRelabel) }
            }
        }
        .padding(.bottom, 6)
    }

    private var groupHeader: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(GroupColors.color(group))
                .frame(width: 8, height: 8)
            Text(verbatim: group.label.displayName)
                .font(Typography.controlStrong)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SlideRow.margin)
        .frame(height: 26)
        .background(isTargeted ? Palette.accentSoft : Color.clear)
        .contentShape(Rectangle())
        .draggable(DragPayload.group(group.id).string) {
            Text(verbatim: group.label.displayName)
                .font(Typography.controlStrong)
                .padding(6)
                .background(Palette.bgRaised)
        }
        .dropDestination(for: String.self) { items, _ in
            SlideActions.dropOnHeader(items, of: group, groupIndex: groupIndex, environment: environment)
        } isTargeted: {
            isTargeted = $0
        }
        .contextMenu { GroupMenu(group: group, onRelabel: onRelabel) }
        .accessibilityAddTraits(.isHeader)
    }

    private func card(for slideID: UUID) -> SlideCard? {
        cards?.cards.first { $0.slideID == slideID }
    }
}

/// Một trang trong cột Trang: hình rộng trọn cột, số ở góc, viền cam và nền cam nhạt khi đang chọn.
private struct SlideRow: View {
    static let margin: CGFloat = 12
    private static let gap: CGFloat = 4

    static func height(column width: CGFloat) -> CGFloat {
        ((width - 2 * margin) * 9 / 16).rounded() + 2 * gap
    }

    let slide: Slide
    let number: Int
    let card: SlideCard?
    let isSelected: Bool
    /// Bề rộng cột.
    let width: CGFloat
    @State private var isHovered = false

    var body: some View {
        SlideThumbnail(slide: slide, card: card)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay { SlideHoverLift(isHovered: isHovered) }
            .opacity(slide.enabled ? 1 : 0.45)
            .overlay(alignment: .topLeading) { PageNumberTag(number: number) }
            .overlay { SlideSelectionRing(isSelected: isSelected) }
            .padding(.horizontal, Self.margin)
            .padding(.vertical, Self.gap)
            .frame(height: Self.height(column: width))
            .background(isSelected ? Palette.accentSoft : .clear)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(number). \(SlideThumbnail.summary(slide))"))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Hình thu nhỏ của một trang (cột Trang, lưới trang chế độ Lời). Hình chưa dựng xong hay dựng lỗi thì là nền đen với
/// chữ của trang. Ảnh trong bộ đệm rộng 320 điểm ảnh; hình kéo lớn hơn thì dựng thêm một ảnh nét riêng, bỏ đi khi hình
/// cuộn khỏi khung nhìn. Dựng ảnh nét hỏng thì vẫn còn ảnh thường.
struct SlideThumbnail: View {
    let slide: Slide
    let card: SlideCard?
    @Environment(AppEnvironment.self) private var environment
    @State private var sharp: SharpImage?
    /// Bề rộng ảnh nét cần dựng (điểm ảnh); 0 là ảnh trong bộ đệm đủ nét.
    @State private var sharpWidth = 0

    private struct SharpImage {
        let key: ThumbnailKey
        let image: CGImage
    }

    private struct SharpRequest: Equatable {
        let key: ThumbnailKey?
        let width: Int
    }

    /// Hình rộng tới 220 điểm dùng ảnh bộ đệm; lớn hơn thì dựng gấp đôi cho màn Retina, làm tròn theo bậc 80 điểm để kéo
    /// cỡ slide không dựng lại liên tục.
    nonisolated static func sharpPixelWidth(for width: CGFloat) -> Int {
        guard width.isFinite, width > 220 else { return 0 }
        return Int(saturating: Double(min(width / 80, 12).rounded(.up))) * 160
    }

    var body: some View {
        picture
            .onGeometryChange(for: Int.self) {
                Self.sharpPixelWidth(for: $0.size.width)
            } action: {
                sharpWidth = $0
            }
            .task(id: SharpRequest(key: card?.thumbnail, width: sharpWidth)) { await renderSharp() }
            .onDisappear { sharp = nil }
    }

    private func renderSharp() async {
        guard let card, sharpWidth > 0 else {
            sharp = nil
            return
        }
        // Chờ thôi gõ, thôi kéo rồi mới dựng.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled, let provider = environment.editorContent(),
            let index = provider.sequence.index(ofSlide: slide.id)
        else { return }
        let width = Double(sharpWidth)
        let image = await environment.thumbnails.renderLarge(
            slide, at: index, in: provider.sequence, provider: provider,
            size: PixelSize(width: width, height: (width * 9 / 16).rounded()))
        guard !Task.isCancelled, let image else { return }
        sharp = SharpImage(key: card.thumbnail, image: image)
    }

    @ViewBuilder private var picture: some View {
        // Đọc số ảnh đã dựng để gán ảnh ngay khi dựng xong.
        let _ = environment.thumbnails.renderedCount
        if let card, let sharp, sharp.key == card.thumbnail {
            Image(decorative: sharp.image, scale: 1)
                .resizable()
                .interpolation(.high)
        } else if let card, let image = environment.thumbnails.image(for: card.thumbnail) {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
        } else {
            ZStack {
                Color.black
                Text(verbatim: Self.summary(slide))
                    .font(.system(size: 6, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(4)
            }
        }
    }

    /// Hai dòng đầu nối bằng " / ", như mẫu.
    static func summary(_ slide: Slide) -> String {
        let text = SlideCards.plainText(slide)
        if text.isEmpty {
            return slide.elements.isEmpty ? String(localized: "Media slide") : String(localized: "Empty slide")
        }
        return text.split(separator: "\n").prefix(2).joined(separator: " / ")
    }
}

/// Thao tác trang dùng chung cho cột Trang, lưới trang, menu ngữ cảnh và phím.
@MainActor enum SlideActions {
    /// Thêm trang sau trang đang chọn (`⌘↩`).
    static func add(environment: AppEnvironment) {
        var newID: UUID?
        let anchor = environment.presentationEditing.selectedSlideID
        environment.editPresentation(String(localized: "Add slide")) { newID = $0.addSlide(after: anchor) }
        if let newID { environment.presentationEditing.selectedSlideID = newID }
    }

    /// Nhân đôi trang (`⌘D`).
    static func duplicate(_ id: UUID, environment: AppEnvironment) {
        var newID: UUID?
        environment.editPresentation(String(localized: "Duplicate slide")) { newID = $0.duplicateSlide(id) }
        if let newID { environment.presentationEditing.selectedSlideID = newID }
    }

    /// Đổi trang đang chọn theo chỉ số (đếm qua các đoạn); chưa chọn trang nào thì chọn trang đầu.
    static func moveSelection(
        in presentation: Presentation, environment: AppEnvironment, _ next: (Int) -> Int
    ) {
        let ids = presentation.groups.flatMap { $0.slides.map(\.id) }
        guard !ids.isEmpty else { return }
        let editing = environment.presentationEditing
        guard let current = editing.selectedSlideID.flatMap({ ids.firstIndex(of: $0) }) else {
            editing.selectedSlideID = ids[0]
            return
        }
        editing.selectedSlideID = ids[min(max(0, next(current)), ids.count - 1)]
    }

    /// Thả vào một trang của đoạn: trang kéo trong app thì dời, ảnh từ Finder thì thành trang mới tại chỗ thả (TN.1).
    static func drop(
        _ items: [DropItem], into group: SlideGroup, groupIndex: Int, at index: Int, environment: AppEnvironment
    ) -> Bool {
        let (texts, files) = DropItem.split(items)
        if !files.isEmpty {
            let location = SlideLocation(group: groupIndex, slide: index)
            Task { await environment.insertImageSlides(from: files, at: location) }
            return true
        }
        return dropSlide(texts, into: group, at: index, environment: environment)
    }

    /// Thả lên dòng đầu đoạn: đoạn thì chuyển tới trước đoạn này, trang thì thành trang đầu của đoạn.
    static func dropOnHeader(
        _ items: [String], of group: SlideGroup, groupIndex: Int, environment: AppEnvironment
    ) -> Bool {
        guard let item = items.first, case .group(let id)? = DragPayload(item) else {
            return dropSlide(items, into: group, at: 0, environment: environment)
        }
        environment.editPresentation(String(localized: "Move section")) { $0.moveGroup(id, to: groupIndex) }
        return true
    }

    /// Thả vào khoảng trống cuối danh sách: đoạn, trang hoặc ảnh về cuối bài.
    static func dropAtEnd(_ items: [DropItem], in presentation: Presentation, environment: AppEnvironment) -> Bool {
        let (texts, files) = DropItem.split(items)
        if !files.isEmpty {
            let end = SlideLocation(group: presentation.groups.count - 1, slide: Int.max)
            Task { await environment.insertImageSlides(from: files, at: end) }
            return true
        }
        guard let item = texts.first else { return false }
        if case .group(let id)? = DragPayload(item) {
            let end = presentation.groups.count
            environment.editPresentation(String(localized: "Move section")) { $0.moveGroup(id, to: end) }
            return true
        }
        guard let last = presentation.groups.last else { return false }
        return dropSlide(texts, into: last, at: last.slides.count, environment: environment)
    }

    private static func dropSlide(
        _ items: [String], into group: SlideGroup, at index: Int, environment: AppEnvironment
    ) -> Bool {
        guard let item = items.first, case .slide(let id)? = DragPayload(item) else { return false }
        environment.editPresentation(String(localized: "Move slide")) { $0.moveSlide(id, toGroup: group.id, at: index) }
        return true
    }

    /// Xoá trang sau khi hỏi. Trang cuối của đoạn thì hỏi xoá cả đoạn.
    static func delete(slideID: UUID, in presentation: Presentation, environment: AppEnvironment) {
        guard let location = presentation.location(ofSlide: slideID) else { return }
        let group = presentation.groups[location.group]
        if group.slides.count == 1 {
            deleteGroup(group, environment: environment)
            return
        }
        let title = String(
            format: String(localized: "Delete slide %lld of \"%@\"?"), location.slide + 1, group.label.displayName)
        let message = String(localized: "You can undo right after deleting.")
        guard DeleteConfirmation.ask(title: title, message: message, confirm: String(localized: "Delete slide"))
        else { return }
        environment.editPresentation(String(localized: "Delete slide")) { $0.deleteSlide(slideID) }
    }

    /// "Xoá đoạn 'Điệp khúc' và 3 trang?", có Hoàn tác.
    static func deleteGroup(_ group: SlideGroup, environment: AppEnvironment) {
        let title = String(
            format: String(localized: "Delete section \"%@\" and %lld slides?"), group.label.displayName,
            group.slides.count)
        let message = String(localized: "It is also removed from every arrangement. You can undo right after deleting.")
        guard DeleteConfirmation.ask(title: title, message: message, confirm: String(localized: "Delete section"))
        else { return }
        environment.editPresentation(String(localized: "Delete section")) { $0.deleteGroup(group.id) }
    }
}

/// Menu ngữ cảnh của một trang (mẫu `design/editor.html`, trạng thái "Menu ngữ cảnh").
struct SlideMenu: View {
    let slide: Slide
    let group: SlideGroup
    let onRelabel: (SlideGroup) -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let presentation = environment.editingPresentation
        let lineCount = LyricsText.cleanLines(slide.primaryText ?? "").count
        let isLast = group.slides.last?.id == slide.id
        Button("Add slide") {
            var newID: UUID?
            environment.editPresentation(String(localized: "Add slide")) { newID = $0.addSlide(after: slide.id) }
            environment.presentationEditing.selectedSlideID = newID ?? slide.id
        }
        Button("Duplicate") {
            var newID: UUID?
            environment.editPresentation(String(localized: "Duplicate slide")) { newID = $0.duplicateSlide(slide.id) }
            environment.presentationEditing.selectedSlideID = newID ?? slide.id
        }
        Button(slide.enabled ? LocalizedStringKey("Disable slide") : LocalizedStringKey("Enable slide")) {
            let enabled = !slide.enabled
            let name = enabled ? String(localized: "Enable slide") : String(localized: "Disable slide")
            environment.editPresentation(name) { $0.setSlideEnabled(slide.id, enabled) }
        }
        Divider()
        Button("Split slide in half") {
            guard let line = Presentation.defaultSplitLine(lineCount: lineCount) else { return }
            environment.editPresentation(String(localized: "Split slide")) { presentation in
                // Tách theo dòng đã bỏ dòng trống: chuẩn hoá chữ trước để chỉ số dòng khớp.
                if let location = presentation.location(ofSlide: slide.id) {
                    let clean = LyricsText.cleanLines(slide.primaryText ?? "").joined(separator: "\n")
                    presentation.groups[location.group].slides[location.slide].setPrimaryText(clean)
                }
                presentation.splitSlide(slide.id, atLine: line)
            }
        }
        .disabled(lineCount < 2)
        Button("Merge with next slide") {
            environment.editPresentation(String(localized: "Merge slides")) { $0.mergeSlideWithNext(slide.id) }
        }
        .disabled(isLast)
        Divider()
        SectionAssignMenu(slide: slide, group: group, presentation: presentation)
        GroupMenuItems(group: group, onRelabel: onRelabel)
        Divider()
        Button("Delete slide…", role: .destructive) {
            if let presentation {
                SlideActions.delete(slideID: slide.id, in: presentation, environment: environment)
            }
        }
        Button(
            String(format: String(localized: "Delete section \"%@\"…"), group.label.displayName), role: .destructive
        ) {
            SlideActions.deleteGroup(group, environment: environment)
        }
    }
}

/// Mục "Đoạn ›" của trang (Phuoc 2026-12-30): chọn nhãn có sẵn, trang này mở đầu đoạn đó tới hết đoạn cũ; chọn lại nhãn
/// đoạn trước là gộp về. Cùng danh sách với chuột phải thẻ trang ở màn Trực tiếp.
private struct SectionAssignMenu: View {
    let slide: Slide
    let group: SlideGroup
    let presentation: Presentation?
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Menu("Đoạn") {
            ForEach(Array((presentation?.sectionChoices ?? []).enumerated()), id: \.offset) { _, label in
                if label == GroupLabel(kind: .chorus) { Divider() }
                Toggle(
                    isOn: Binding(
                        get: { group.label.isSameSection(as: label) },
                        set: { _ in
                            environment.editPresentation(String(localized: "Đổi đoạn")) {
                                $0.assignSection(label, startingAt: slide.id)
                            }
                        })
                ) {
                    Text(verbatim: label.displayName)
                }
            }
            Divider()
            Text("Áp từ trang này đến hết đoạn")
        }
    }
}

/// Menu ngữ cảnh của tiêu đề đoạn.
struct GroupMenu: View {
    let group: SlideGroup
    let onRelabel: (SlideGroup) -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        GroupMenuItems(group: group, onRelabel: onRelabel)
        Divider()
        Button(
            String(format: String(localized: "Delete section \"%@\"…"), group.label.displayName), role: .destructive
        ) {
            SlideActions.deleteGroup(group, environment: environment)
        }
    }
}

/// "Đổi nhãn đoạn…", "Đổi màu đoạn".
struct GroupMenuItems: View {
    let group: SlideGroup
    let onRelabel: (SlideGroup) -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Button("Rename section…") { onRelabel(group) }
        Menu("Section color") {
            Button("By section type") { setColor(nil) }
            Divider()
            ForEach(GroupColors.choices.indices, id: \.self) { index in
                let choice = GroupColors.choices[index]
                Button {
                    setColor(choice.color)
                } label: {
                    Text(LocalizedStringKey(choice.name))
                }
            }
        }
    }

    private func setColor(_ color: RGBA?) {
        environment.editPresentation(String(localized: "Change section color")) { $0.setGroupColor(group.id, color) }
    }
}

/// Hộp đổi nhãn đoạn: loại, số, tên tự đặt.
struct GroupLabelSheet: View {
    let group: SlideGroup
    let onSave: (GroupLabel) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind: GroupLabelKind
    @State private var number: String
    @State private var custom: String

    init(group: SlideGroup, onSave: @escaping (GroupLabel) -> Void) {
        self.group = group
        self.onSave = onSave
        _kind = State(initialValue: group.label.kind)
        _number = State(initialValue: group.label.number.map(String.init) ?? "")
        _custom = State(initialValue: group.label.custom ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename section").font(Typography.blockTitle).foregroundStyle(Palette.text)
            Picker("Section type", selection: $kind) {
                ForEach(GroupLabelKind.allCases, id: \.self) { kind in
                    Text(verbatim: Self.kindName(kind)).tag(kind)
                }
            }
            if kind == .custom {
                TextField("Section name", text: $custom)
            } else {
                TextField("Number (optional)", text: $number)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button("Rename") {
                    onSave(label)
                    dismiss()
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            }
        }
        .font(Typography.body)
        .padding(20)
        .frame(width: 320)
        .background(Palette.bgOverlay)
    }

    private var label: GroupLabel {
        if kind == .custom {
            let name = custom.trimmingCharacters(in: .whitespacesAndNewlines)
            return GroupLabel(kind: .custom, custom: name.isEmpty ? nil : name)
        }
        let value = Int(number.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil }
        return GroupLabel(kind: kind, number: value)
    }

    /// Tên loại đoạn như trong văn bản lời ("Câu", "Điệp khúc"...), tên tự đặt là "Tên riêng".
    static func kindName(_ kind: GroupLabelKind) -> String {
        kind == .custom ? String(localized: "Custom name") : GroupLabel(kind: kind).displayName
    }
}
