import CoreModel
import SwiftUI

/// Lưới trang của chế độ Lời (mẫu `design/editor-modes.html`, T1.32 mục 3.3): mọi trang theo đoạn, thứ tự gốc. Bấm thẻ
/// thì cột lời cuộn tới khối lời của trang, bấm đúp thì sang Thiết kế. Kéo thả, menu và phím như cột Trang
/// (``SectionList``), thêm mũi tên trái phải.
struct PageGrid: View {
    let presentation: Presentation
    @Environment(AppEnvironment.self) private var environment
    @FocusState private var isFocused: Bool
    @State private var relabeling: SlideGroup?

    var body: some View {
        let cards = environment.editorCards()
        let cardByID = Dictionary(
            (cards?.cards ?? []).map { ($0.slideID, $0) }, uniquingKeysWith: { first, _ in first })
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let columns = EditorLayout.gridColumns(width: proxy.size.width)
                grid(columns: columns, cards: cardByID)
                    .focusable()
                    .focusEffectDisabled()
                    .focused($isFocused)
                    .onKeyPress(.delete) {
                        guard let id = environment.presentationEditing.selectedSlideID else { return .ignored }
                        SlideActions.delete(slideID: id, in: presentation, environment: environment)
                        return .handled
                    }
                    .onKeyPress(.leftArrow) { move { $0 - 1 } }
                    .onKeyPress(.rightArrow) { move { $0 + 1 } }
                    .onKeyPress(.upArrow) { move { row(from: $0, by: -1, columns: columns) } }
                    .onKeyPress(.downArrow) { move { row(from: $0, by: 1, columns: columns) } }
            }
            footer
        }
        .background(Palette.bgStage)
        .background { shortcuts }
        .sheet(item: $relabeling) { group in
            GroupLabelSheet(group: group) { label in
                environment.editPresentation(String(localized: "Rename section")) { $0.setGroupLabel(group.id, label) }
            }
        }
        .onAppear { prepareThumbnails(cards) }
        .onChange(of: cards?.cards ?? []) { _, _ in prepareThumbnails(cards) }
    }

    private func grid(columns: Int, cards: [UUID: SlideCard]) -> some View {
        let selected = environment.presentationEditing.selectedSlideID
        let items = Array(
            repeating: GridItem(.flexible(), spacing: CGFloat(EditorLayout.gridSpacing)), count: columns)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: items, alignment: .leading, spacing: CGFloat(EditorLayout.gridSpacing)) {
                    ForEach(Array(presentation.groups.enumerated()), id: \.element.id) { groupIndex, group in
                        let first = firstNumber(of: groupIndex)
                        Section {
                            ForEach(Array(group.slides.enumerated()), id: \.element.id) { index, slide in
                                PageCard(
                                    slide: slide, number: first + index, card: cards[slide.id],
                                    isSelected: slide.id == selected, group: group, groupIndex: groupIndex,
                                    index: index, onSelect: { select(slide.id) },
                                    onOpen: {
                                        select(slide.id)
                                        environment.setEditorMode(.design)
                                    },
                                    onRelabel: { relabeling = $0 }
                                )
                                .id(slide.id)
                            }
                        } header: {
                            PageGridHeader(
                                group: group, groupIndex: groupIndex, onRelabel: { relabeling = $0 })
                        }
                    }
                }
                .padding(.horizontal, CGFloat(EditorLayout.gridMargin))
                .padding(.vertical, 12)
                // Thả vào khoảng trống cuối lưới: đoạn, trang, ảnh về cuối bài.
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 60)
                    .contentShape(Rectangle())
                    .dropDestination(for: DropItem.self) { items, _ in
                        SlideActions.dropAtEnd(items, in: presentation, environment: environment)
                    }
            }
            .onAppear {
                if let selected { proxy.scrollTo(selected) }
            }
            .onChange(of: selected) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private var footer: some View {
        HStack {
            Text(verbatim: String(format: String(localized: "%lld slides"), presentation.slideCount))
                .font(Typography.numberSmall)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, InspectorMetrics.margin)
        .frame(height: 28)
        .background(Palette.bgPanel)
        .overlay(alignment: .top) { Hairline() }
    }

    /// `⌘↩` thêm trang sau trang đang chọn, `⌘D` nhân đôi.
    private var shortcuts: some View {
        ZStack {
            Button("Add slide") { SlideActions.add(environment: environment) }
                .keyboardShortcut(.return, modifiers: .command)
            Button("Duplicate slide") {
                if let id = environment.presentationEditing.selectedSlideID {
                    SlideActions.duplicate(id, environment: environment)
                }
            }
            .keyboardShortcut("d", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func firstNumber(of groupIndex: Int) -> Int {
        presentation.groups.prefix(groupIndex).reduce(1) { $0 + $1.slides.count }
    }

    private func select(_ id: UUID) {
        // Rời cột lời trước: chữ đang gõ được hợp nhất rồi mới đổi trang.
        isFocused = true
        environment.presentationEditing.selectedSlideID = id
    }

    private func move(_ next: (Int) -> Int) -> KeyPress.Result {
        SlideActions.moveSelection(in: presentation, environment: environment, next)
        return .handled
    }

    private func row(from index: Int, by rows: Int, columns: Int) -> Int {
        EditorLayout.gridIndex(
            from: index, movingRows: rows, groupSizes: presentation.groups.map(\.slides.count), columns: columns)
    }

    private func prepareThumbnails(_ cards: (cards: [SlideCard], provider: EditorContentProvider)?) {
        guard let cards else { return }
        environment.thumbnails.prepare(cards.cards, sequence: cards.provider.sequence, provider: cards.provider)
    }
}

/// Dòng đầu đoạn trên lưới: ô màu, tên, menu của đoạn. Kéo để đổi thứ tự gốc; thả trang vào là thành trang đầu đoạn.
private struct PageGridHeader: View {
    let group: SlideGroup
    let groupIndex: Int
    let onRelabel: (SlideGroup) -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var isTargeted = false

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 2)
                .fill(GroupColors.color(group))
                .frame(width: 8, height: 8)
            Text(verbatim: group.label.displayName)
                .font(Typography.controlStrong)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
            Menu {
                GroupMenu(group: group, onRelabel: onRelabel)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.text3)
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.hoverPlain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(Text("Đổi tên, màu, xoá đoạn"))
            .accessibilityLabel(Text("Đổi tên, màu, xoá đoạn"))
            Spacer(minLength: 0)
        }
        .frame(height: 22)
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
        .accessibilityElement(children: .contain)
    }
}

/// Thẻ trang 16:9, số trang ở góc trái trên; trang đang chọn viền cam đất.
private struct PageCard: View {
    let slide: Slide
    let number: Int
    let card: SlideCard?
    let isSelected: Bool
    let group: SlideGroup
    let groupIndex: Int
    let index: Int
    let onSelect: () -> Void
    let onOpen: () -> Void
    let onRelabel: (SlideGroup) -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false
    @State private var isTargeted = false
    @State private var width: CGFloat = 0

    var body: some View {
        let summary = SlideThumbnail.summary(slide)
        SlideThumbnail(slide: slide, card: card)
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(isHovered ? Palette.text3 : Palette.lineStrong, lineWidth: 1)
            )
            .opacity(slide.enabled ? 1 : 0.45)
            .overlay(alignment: .topLeading) {
                Text(verbatim: "\(number)")
                    .font(Typography.numberSmall)
                    .foregroundStyle(.white.opacity(0.87))
                    .padding(.horizontal, 4)
                    .background(RoundedRectangle(cornerRadius: 3).fill(.black.opacity(0.45)))
                    .padding(EdgeInsets(top: 4, leading: 5, bottom: 0, trailing: 0))
            }
            .overlay {
                if isSelected || isTargeted {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(isSelected ? Palette.accent : Palette.accentLine, lineWidth: 2)
                        .padding(-3)
                }
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                width = $0
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            // Bấm một lần chọn ngay, không chờ xem có bấm đúp hay không.
            .onTapGesture { onSelect() }
            .simultaneousGesture(TapGesture(count: 2).onEnded { onOpen() })
            .draggable(DragPayload.slide(slide.id).string)
            .dropDestination(for: DropItem.self) { items, location in
                SlideActions.drop(
                    items, into: group, groupIndex: groupIndex, at: location.x > width / 2 ? index + 1 : index,
                    environment: environment)
            } isTargeted: {
                isTargeted = $0
            }
            .contextMenu { SlideMenu(slide: slide, group: group, onRelabel: onRelabel) }
            .help(Text("Bấm đúp để sang Thiết kế"))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(number). \(summary)"))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onSelect() }
            .accessibilityAction(named: Text("Thiết kế")) { onOpen() }
    }
}
