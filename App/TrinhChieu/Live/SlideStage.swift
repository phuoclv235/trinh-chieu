import AppKit
import CoreModel
import SwiftUI
import UniformTypeIdentifiers

/// Cột giữa của chế độ Trực tiếp: tiêu đề nguồn đang xem, lưới trang chiếu, thanh cỡ thẻ.
struct SlideStage: View {
    /// Bấm "Soạn" (`⌘E`) với bộ trình chiếu đang xem.
    let onEdit: (UUID) -> Void
    @Environment(AppEnvironment.self) private var environment
    /// Cỡ thẻ 3 (nhỏ, 8 cột) đến 8 (lớn, 3 cột).
    @AppStorage("live.cardSize") private var cardSize = 6
    /// "Chỉ chữ" (T1.25, `⌘T`): đọc rõ lời trang, không phụ thuộc bố cục mẫu.
    @AppStorage("live.slideGrid.textOnly") private var textOnly = false

    var body: some View {
        // Thư viện đổi (sửa lời, đổi mẫu) thì dựng lại thẻ.
        let _ = environment.contentRevision
        let source = environment.browsedSource
        VStack(spacing: 0) {
            if let source, let sequence = environment.sequence(for: source) {
                let cards = environment.cards(for: sequence)
                let live = liveIndex(of: source, in: sequence)
                SourceHeader(source: source, sequence: sequence, liveIndex: live, onEdit: onEdit)
                Hairline()
                if cards.isEmpty {
                    EmptyStateView(
                        systemImage: "rectangle.dashed", title: "No slides",
                        message: "This item has no slides yet. Open it in the editor to add some."
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    SlideGrid(
                        cards: cards, liveIndex: live, nextIndex: SlideCards.nextEnabled(after: live, in: cards),
                        hintIndex: environment.lyricFollow.hintIndex(for: source),
                        columns: Self.columns(forCardSize: cardSize), thumbnails: environment.thumbnails,
                        countdown: live.flatMap { cards.indices.contains($0) ? countdown(for: cards[$0]) : nil },
                        textOnly: textOnly,
                        revealToken: environment.liveReveal?.token ?? 0,
                        pinTitle: { pinTitle(sequence, index: $0) },
                        onPin: { index in
                            if sequence.slides.indices.contains(index) {
                                environment.toggleSlidePin(sequence.slides[index])
                            }
                        },
                        // T1.29: thả thẻ media, Cảnh, Cảnh đèn lên thẻ trang; chuột phải gỡ nền riêng, hành động.
                        // G23: dòng thư viện không gắn được vào trang (bài hát, chương trình) thả lên thẻ thì mở lưới
                        // của dòng đó, như thả vào khoảng trống.
                        dropHint: { index, payload, option in
                            environment.slideDropHint(sequence, index: index, payload: payload, holdsOption: option)
                                ?? (openableSource(payload) != nil ? String(localized: "Mở lưới trang") : nil)
                        },
                        onDrop: { index, payload, option in
                            if environment.slideDropHint(sequence, index: index, payload: payload, holdsOption: option)
                                == nil, let opened = openableSource(payload)
                            {
                                environment.send(.selectItem(opened))
                                return true
                            }
                            return environment.dropOnSlide(
                                sequence, index: index, payload: payload, holdsOption: option)
                        },
                        extraMenu: { environment.slideCardMenu(sequence, index: $0) },
                        dragPayload: { environment.slideDragPayload(sequence, index: $0) },
                        motionKey: sequence.slides.first?.presentationID
                    ) { index, bare in
                        environment.goLive(source, slideIndex: index, runActions: !bare)
                    }
                    // G22: nguồn khác là lưới mới, cuộn từ đầu; không giữ vị trí cuộn của nguồn trước.
                    // Cùng bài đổi thứ tự hát (nguồn thư viện đổi mã thứ tự) vẫn là lưới cũ để thẻ chuyển động về chỗ mới.
                    .id(Self.gridIdentity(source))
                    .onAppear { environment.prepareThumbnails(cards, sequence: sequence) }
                    .onChange(of: cards) { _, updated in environment.prepareThumbnails(updated, sequence: sequence) }
                }
                Hairline()
                GridFooter(count: cards.count, liveIndex: live, cardSize: $cardSize, textOnly: $textOnly)
            } else if source != nil {
                EmptyStateView(
                    systemImage: "questionmark.square.dashed", title: "Content not found",
                    message: "This item is no longer in the library, or its file is missing."
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Bớt chữ (Phuoc duyệt mẫu `design/nhan-loai-muc.html` 30/12): chỉ tiêu đề, câu hướng dẫn ở chú giải khi rê.
                EmptyStateView(systemImage: "rectangle.on.rectangle", title: "Nothing selected")
                    .help(Text("Choose a song, Bible passage or media in the library to see its slides here."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.bgPanel)
        .background(PageTimingTicker())
        .overlay(alignment: .bottom) {
            if let notice = environment.slideAttachNotice {
                SlideAttachNoticeBar(notice: notice)
            }
        }
        .overlay {
            // Viền theo nguồn (mục 5 mẫu `design/ui-fix-0926.html`): cam Chương trình, tím Thư viện. Bo theo góc khay:
            // viền chữ nhật vuông bị khay bo 10 cắt mất ở bốn góc (Phuoc 2026-12-30 "bị mất ở góc").
            if let origin = source.map(BrowseOrigin.init) {
                RoundedRectangle(cornerRadius: LiveTray.radius, style: .continuous).strokeBorder(
                    origin.color.opacity(0.7), lineWidth: 1
                ).allowsHitTesting(false)
            }
        }
        .dropDestination(for: String.self) { values, _ in
            // Thả một dòng thư viện vào giữa: xem lưới trang của nó (chưa lên màn).
            guard let source = values.lazy.compactMap(openableSource).first else { return false }
            environment.send(.selectItem(source))
            return true
        }
    }

    /// Nguồn mở được của dòng thư viện đang kéo (`nil` nếu không phải dòng thư viện có lưới trang).
    private func openableSource(_ payload: String) -> LiveSource? {
        LibraryDrag.row(from: payload, environment: environment)?.source
    }

    /// Cỡ thẻ càng lớn, càng ít cột: 3 → 8 cột, 8 → 3 cột.
    static func columns(forCardSize size: Int) -> Int {
        11 - min(8, max(3, size))
    }

    /// Vòng đếm của thẻ đang lên màn: chỉ khi hẹn giờ tự sang trang thuộc đúng trang đó.
    private func countdown(for card: SlideCard) -> SlideCountdown? {
        guard let auto = environment.show?.state.autoAdvance, auto.slideID == card.slideID else { return nil }
        return SlideCountdown(
            dueAt: auto.dueAt, remaining: auto.remaining, total: card.autoAdvanceAfter ?? max(1, auto.remaining))
    }

    /// Chữ mục ghim của thẻ (TD.7): trang không thuộc bộ trình chiếu nào (Kinh Thánh) hoặc đang Khoá: không có mục.
    private func pinTitle(_ sequence: SlideSequence, index: Int) -> String? {
        guard environment.canEditQuickBoard, sequence.slides.indices.contains(index),
            let document = sequence.slides[index].presentationID
        else { return nil }
        let pinned = environment.isQuickPinned(.slide(document: document, slideID: sequence.slides[index].slide.id))
        return pinned
            ? String(localized: "Gỡ trang khỏi Bảng bấm nhanh") : String(localized: "Ghim trang vào Bảng bấm nhanh")
    }

    /// Định danh lưới: nguồn thư viện của cùng một bài là một lưới dù đổi thứ tự hát.
    static func gridIdentity(_ source: LiveSource) -> LiveSource {
        if case .presentation(let id, _) = source {
            return .presentation(id: id, arrangementID: nil)
        }
        return source
    }

    private func liveIndex(of source: LiveSource, in sequence: SlideSequence) -> Int? {
        guard let live = environment.show?.state.live, live.source == source else { return nil }
        return sequence.index(of: live)
    }
}

/// Thanh trên lưới (`.src-head`), gọn tối đa (30/12): tên nguồn 18, nút ⓘ thông tin, thứ tự hát cùng hàng, nút Soạn.
struct SourceHeader: View {
    let source: LiveSource
    let sequence: SlideSequence
    let liveIndex: Int?
    let onEdit: (UUID) -> Void
    @Environment(AppEnvironment.self) private var environment
    /// Đầu khung hẹp hơn ``compactWidth``: nút phụ lùi về biểu tượng (chữ ở chú giải), công tắc bỏ chữ.
    @State private var isCompact = false

    /// Bề rộng đầu khung đủ cho tên bài, chip thứ tự hát và các nút có chữ (chụp app thật 2026-12-30: 1512 trở xuống
    /// thiếu chỗ, 1920 đủ).
    nonisolated static let compactWidth: CGFloat = 820
    /// Bề rộng tối thiểu của khối tên bài (cả chip nguồn, chấm phím, ⓘ): đọc được khoảng 10 chữ. Tổng tối thiểu của
    /// hàng ở cỡ hẹp (tên 150, chip 44, Mặc định ~70, công tắc 34, Về đang chiếu 30, "…" 24, khoảng cách) ~330 điểm,
    /// vừa khung giữa ở cửa sổ 1180 (~400 điểm trong lề).
    static let titleFloor: CGFloat = 150

    var body: some View {
        let presentation = presentationID.flatMap { environment.library?.presentations[$0] }
        // Đầu khung gọn tối đa (Phuoc chọn 2026-12-30, mẫu `design/status-check-button.html`): tên bài và chip thứ tự
        // hát chung một hàng; dải chip nhận phần bề rộng còn lại, luôn một hàng, chip thừa gom vào "+N". Tập thánh ca, tác giả, số
        // trang nằm ở nút ⓘ (rê chuột là hiện).
        HStack(alignment: .top, spacing: 8) {
            mainArea(presentation)
                // Phần co giãn (tên, chip, thứ tự, công tắc) lỡ rộng hơn chỗ còn lại thì bị cắt ở mép phải của nó; nút
                // bên phải (Về đang chiếu, "…") luôn thấy (chụp app thật 2026-12-30: 1180 mất Về đang chiếu).
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
            trailingButtons
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Palette.bgPanel)
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width < Self.compactWidth
        } action: { compact in
            isCompact = compact
        }
        .contextMenu {
            if let presentationID {
                Button {
                    onEdit(presentationID)
                } label: {
                    Text("Sửa bài hát…")
                }
                TextTemplateMenu(presentationID: presentationID)
                QuickPinButton(target: .document(presentationID))
            }
        }
    }

    private func mainArea(_ presentation: Presentation?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            let origin = BrowseOrigin(source)
            HStack(alignment: .center, spacing: 8) {
                BrowseOriginChip(origin: origin, position: environment.planPosition(of: origin))
                Text(verbatim: sequence.title)
                    .font(.system(size: 18, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(Text(verbatim: sequence.title))
                PaneKeyDot()
                Image(systemName: "info.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.text3)
                    .help(Text(verbatim: meta(presentation)))
                    .accessibilityLabel(Text(verbatim: meta(presentation)))
            }
            .frame(height: 26)
            // Tên bài ưu tiên hơn chip và nút phụ: luôn giữ ít nhất ``titleFloor`` (tên ngắn hơn thì đủ tên), dài thì
            // cắt đuôi "…"; không `fixedSize` nữa vì cả hàng từng tràn hai bên làm mất đầu tên (chụp app thật
            // 2026-12-30: 1280 chỉ còn "ột", rồi "Bà…").
            .modifier(TitleFloor(floor: Self.titleFloor))
            .layoutPriority(1)
            if let presentation, presentation.kind == .song || !presentation.arrangements.isEmpty,
                presentation.groups.count > 0, let target = environment.songOrderTarget(for: source)
            {
                ArrangementControls(
                    presentation: presentation, source: source, target: target, liveIndex: liveIndex,
                    showsLabel: false, compact: isCompact)
            } else {
                Spacer(minLength: 0)
            }
        }
    }

    /// Nút bên phải: đủ chỗ thì bút, Dò theo lời, Theo nhịp, Về đang chiếu như cũ; hẹp thì bút và Theo nhịp vào menu
    /// "…", Về đang chiếu chỉ còn biểu tượng nhưng luôn hiện.
    private var trailingButtons: some View {
        HStack(spacing: 6) {
            if let presentationID {
                if isCompact {
                    LyricFollowBadge(presentationID: presentationID, compact: true)
                    PageTimingStrip(presentationID: presentationID, compact: true, hidesAvailable: true)
                } else {
                    IconButton(
                        systemImage: "pencil", label: "Edit this presentation", shortcutHint: "⌘E", small: true
                    ) {
                        onEdit(presentationID)
                    }
                    LyricFollowBadge(presentationID: presentationID)
                    PageTimingStrip(presentationID: presentationID)
                }
            }
            RevealLiveButton(compact: isCompact)
            if let presentationID, isCompact {
                Menu {
                    Button {
                        onEdit(presentationID)
                    } label: {
                        Label {
                            Text("Edit this presentation")
                        } icon: {
                            Image(systemName: "pencil")
                        }
                    }
                    PageTimingMenuItem(presentationID: presentationID)
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .fixedSize()
                .menuHover()
                .help(Text("Sửa bài, Theo nhịp"))
                .accessibilityLabel(Text("Sửa bài, Theo nhịp"))
            }
        }
        .frame(height: 26)
        .fixedSize()
        .background {
            // ⌘E luôn mở trình soạn, kể cả khi nút bút nằm trong menu "…". Nút không đổi nhãn khi sang bộ khác nên
            // SwiftUI giữ hành động cũ cho ⌘E: chọn bộ trống sau khi xem bài đang chiếu thì ⌘E mở bài cũ (thử tay PR 547
            // bước 4). Đổi định danh theo bộ để dựng lại.
            if let presentationID {
                Button("") { onEdit(presentationID) }
                    .keyboardShortcut("e", modifiers: .command)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .id(presentationID)
            }
        }
    }

    /// G28: lấy theo nguồn, không theo trang đầu: bộ chưa có trang vẫn có nút Soạn và `⌘E`.
    private var presentationID: UUID? {
        sequence.slides.first?.presentationID ?? environment.presentationID(for: source)
    }

    /// "Thánh ca 47 · Tác giả · 9 trang".
    private func meta(_ presentation: Presentation?) -> String {
        var parts: [String] = []
        switch source {
        case .scripture:
            parts.append(String(localized: "Bible"))
        case .media:
            parts.append(String(localized: "Media"))
        case .planItem, .presentation:
            if let song = presentation?.song {
                if let number = song.number, !number.isEmpty {
                    let hymn = String(format: String(localized: "Hymn %@"), number)
                    parts.append(song.hymnal.map { "\($0) \(number)" } ?? hymn)
                }
                let authors = song.authors.filter { !$0.isEmpty }
                if !authors.isEmpty {
                    parts.append(authors.joined(separator: ", "))
                }
            } else if presentation != nil {
                parts.append(String(localized: "Presentation"))
            }
        }
        parts.append(String(format: String(localized: "%lld slides"), sequence.slides.count))
        return parts.joined(separator: " · ")
    }
}

/// Khối tên bài không co dưới `floor` (hay dưới bề rộng đủ chữ nếu tên ngắn hơn), không giãn quá bề rộng đủ chữ.
private struct TitleFloor: ViewModifier {
    let floor: CGFloat

    func body(content: Content) -> some View {
        TitleFloorLayout(floor: floor) { content }
    }
}

private struct TitleFloorLayout: Layout {
    let floor: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let ideal = subview.sizeThatFits(.unspecified)
        let minimum = min(ideal.width, floor)
        let width = max(minimum, min(proposal.width ?? ideal.width, ideal.width))
        return CGSize(width: width, height: subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews.first?.place(
            at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// Thứ tự hát: chip từng đoạn theo thứ tự (đoạn đang chiếu viền cam đất) và menu chọn thứ tự hát.
private struct ArrangementControls: View {
    let presentation: Presentation
    let source: LiveSource
    let target: AppEnvironment.SongOrderTarget
    let liveIndex: Int?
    /// Nhãn "Thứ tự hát" đầu dải; đầu khung gọn tối đa (30/12) bỏ nhãn vì chip nằm ngay sau tên bài.
    var showsLabel = true
    /// Đầu khung hẹp: công tắc Chiếu theo thứ tự chỉ còn núm gạt.
    var compact = false
    @Environment(AppEnvironment.self) private var environment
    @State private var naming: ArrangementNaming?

    var body: some View {
        let occurrences = self.occurrences
        let liveChip = target.follows ? chipIndex(containing: liveIndex, occurrences: occurrences) : nil
        let editable = !environment.isShowLocked
        HStack(alignment: .top, spacing: 6) {
            if showsLabel {
                Text("Song order").font(Typography.caption).foregroundStyle(Palette.text3).fixedSize()
                    .frame(height: 24)
            }
            // Chip luôn một hàng ở mọi cỡ cửa sổ (Phuoc 2026-12-30 19:49: "không được đẩy hàng xuống, nhưng vẫn hiện để
            // thao tác đủ, có thể mở ra một khung nổi"; chuột không vuốt ngang được nên không cuộn). Chip không vừa gom vào
            // nút "+N" cuối hàng, bấm mở khung nổi đủ chip. Chip đang chiếu luôn nằm trên hàng.
            SongOrderRow(
                occurrences: occurrences.map {
                    SongOrderRow.Item(position: $0.position, label: $0.group.label.displayName)
                },
                liveChip: liveChip, editable: editable,
                chip: { position in
                    chip(occurrences[position], count: occurrences.count, liveChip: liveChip, editable: editable)
                },
                addMenu: { addMenu },
                overflow: { allChips(occurrences, liveChip: liveChip, editable: editable) }
            )
            .frame(minWidth: 72, maxWidth: .infinity, alignment: .leading)
            .layoutPriority(-1)
            .animation(
                SlideGridMotion.reduceMotion ? nil : .timingCurve(0.65, 0, 0.35, 1, duration: 0.32),
                value: occurrences)
            // Đầu khung hẹp: bỏ nút chọn thứ tự khỏi hàng (khung nổi "+N"/"≡" đã có), nhường bề rộng cho tên bài
            // (ảnh app 1180, 30/12: tên rất ngắn vẫn còn "Bài t…").
            if !compact {
                orderMenu(editable: editable)
            }
            FollowSongOrderSwitch(isOn: target.follows, compact: compact) {
                environment.setFollowsSongOrder(!target.follows, for: source)
            }
        }
        .sheet(item: $naming) { naming in
            ArrangementNameSheet(naming: naming) { name in
                switch naming.mode {
                case .create:
                    environment.saveSongOrderAsNew(source, name: name)
                case .rename:
                    environment.renameSongOrder(source, to: name)
                }
            }
        }
    }

    private func chip(
        _ occurrence: Occurrence, count: Int, liveChip: Int?, editable: Bool
    ) -> some View {
        SongOrderChip(
            group: occurrence.group, position: occurrence.position, count: count,
            isLive: occurrence.position == liveChip, editable: editable, source: source,
            groups: presentation.groups
        )
        // Lưới đang hiện trang gốc: chip mờ hơn, như bản nháp của lần bật Chiếu theo thứ tự.
        .opacity(target.follows ? 1 : 0.62)
    }

    /// Khung nổi "+N" / "≡" (mẫu tổng 30/12): đủ chuỗi đoạn, mỗi dòng có tay nắm ⋮⋮ kéo đổi chỗ (danh sách sắp xếp của
    /// macOS, kéo ngay trong khung nên khung không đóng như kéo chip ra cửa sổ kéo), nút ✕ luôn bấm được, chuột phải
    /// nhân đôi, thêm đoạn sau; dưới cùng "+ Thêm đoạn", chọn thứ tự, công tắc. Không có dòng chữ hướng dẫn (Phuoc
    /// 2026-12-30: "Giảm thiểu các dòng text mô tả chức năng"); cách dùng ở chú giải.
    private func allChips(_ occurrences: [Occurrence], liveChip: Int?, editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            List {
                ForEach(occurrences) { occurrence in
                    SongOrderListRow(
                        group: occurrence.group, position: occurrence.position, count: occurrences.count,
                        isLive: occurrence.position == liveChip, editable: editable, source: source,
                        groups: presentation.groups
                    )
                    .listRowInsets(EdgeInsets(top: 1, leading: 4, bottom: 1, trailing: 4))
                }
                .onMove { from, to in
                    guard editable, let first = from.first else { return }
                    environment.moveSongOrderChip(source, from: first, to: to)
                }
                .moveDisabled(!editable)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // Bề rộng theo tên đoạn dài nhất (Phuoc 2026-12-31: "Thu chiều ngang bảng nổi của chip thứ tự"); nút bên
            // dưới rộng hơn thì danh sách giãn theo.
            .frame(idealWidth: panelListWidth(occurrences, editable: editable), maxWidth: .infinity)
            .frame(height: min(CGFloat(occurrences.count) * 30 + 8, 360))
            .help(Text("Kéo ⋮⋮ để đổi chỗ, chuột phải để nhân đôi hay thêm đoạn sau"))
            HStack(spacing: 8) {
                if editable {
                    addSectionMenu
                }
                Spacer(minLength: 8)
                orderMenu(editable: editable)
            }
            // Công tắc một dòng riêng: chung dòng với hai nút trên thì chữ bị cắt mép phải (ảnh app 30/12).
            FollowSongOrderSwitch(isOn: target.follows) {
                environment.setFollowsSongOrder(!target.follows, for: source)
            }
        }
        .padding(12)
        // Khung lấy bề rộng lý tưởng: danh sách hay hàng nút, cái nào rộng hơn.
        .fixedSize(horizontal: true, vertical: false)
    }

    private func panelListWidth(_ occurrences: [Occurrence], editable: Bool) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let longest =
            occurrences.map {
                NSAttributedString(string: $0.group.label.displayName, attributes: [.font: font]).size().width
            }.max() ?? 0
        return CGFloat(SongOrderFit.panelListWidth(longestLabel: Double(longest), editable: editable))
    }

    /// "+ Thêm đoạn" trong khung nổi: cùng danh sách với nút "+" trên hàng.
    private var addSectionMenu: some View {
        Menu {
            ForEach(presentation.groups) { group in
                Button(group.label.displayName) {
                    environment.addSongOrderChip(source, groupID: group.id)
                }
            }
        } label: {
            Label("Thêm đoạn", systemImage: "plus")
        }
        .menuStyle(.button)
        .buttonStyle(ControlButtonStyle(small: true))
        .fixedSize()
        .menuHover()
    }

    private struct Occurrence: Identifiable, Equatable {
        /// Mã đoạn và lần xuất hiện thứ mấy: giữ chip đúng chỗ khi trượt.
        let id: String
        let position: Int
        let group: SlideGroup
    }

    private var occurrences: [Occurrence] {
        var seen: [UUID: Int] = [:]
        let groups = presentation.orderedGroups(arrangementID: target.arrangementID ?? Arrangement.originalOrderID)
        return groups.enumerated().map { position, group in
            let count = (seen[group.id] ?? 0) + 1
            seen[group.id] = count
            return Occurrence(id: "\(group.id.uuidString)#\(count)", position: position, group: group)
        }
    }

    private var addMenu: some View {
        Menu {
            Section("Thêm vào cuối") {
                ForEach(presentation.groups) { group in
                    Button(group.label.displayName) {
                        environment.addSongOrderChip(source, groupID: group.id)
                    }
                }
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.text2)
                .frame(width: 24, height: 22)
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .strokeBorder(Palette.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
        }
        .menuStyle(.button)
        .buttonStyle(.hoverPlain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Text("Thêm đoạn vào thứ tự hát"))
        .accessibilityLabel(Text("Thêm đoạn vào thứ tự hát"))
    }

    private func orderMenu(editable: Bool) -> some View {
        Menu {
            ForEach(presentation.arrangements) { arrangement in
                Button {
                    environment.chooseSongOrder(arrangement.id, for: source)
                } label: {
                    if arrangement.id == target.arrangementID {
                        Label(arrangement.displayName, systemImage: "checkmark")
                    } else {
                        Text(verbatim: arrangement.displayName)
                    }
                }
            }
            if editable {
                Divider()
                Button("Lưu thành thứ tự mới…") {
                    naming = ArrangementNaming(mode: .create, name: "")
                }
                if let current {
                    Button("Rename arrangement…") {
                        naming = ArrangementNaming(mode: .rename(current.id), name: current.name)
                    }
                    Button("Xoá thứ tự này", role: .destructive) {
                        environment.deleteSongOrder(source)
                    }
                    .disabled(presentation.arrangements.count < 2)
                }
                Divider()
                Button("Về thứ tự gốc") {
                    environment.resetSongOrder(source)
                }
            }
        } label: {
            Text(verbatim: current?.displayName ?? Arrangement.defaultName)
        }
        .menuStyle(.button)
        .buttonStyle(ControlButtonStyle(small: true))
        .fixedSize()
        .menuHover()
        .accessibilityLabel(Text("Choose song order"))
    }

    private var current: Arrangement? {
        presentation.arrangements.first { $0.id == target.arrangementID }
    }

    /// Chip của đoạn chứa trang `index` (đếm cả các lần lặp).
    private func chipIndex(containing index: Int?, occurrences: [Occurrence]) -> Int? {
        guard let index else { return nil }
        var start = 0
        for occurrence in occurrences {
            if index >= start && index < start + occurrence.group.slides.count {
                return occurrence.position
            }
            start += occurrence.group.slides.count
        }
        return nil
    }
}

/// Công tắc "Chiếu theo thứ tự" (`⌃⌘O`): tắt thì lưới chỉ có trang gốc, bật thì nhân bản đoạn theo thứ tự hát.
private struct FollowSongOrderSwitch: View {
    let isOn: Bool
    /// Đầu khung hẹp: bỏ chữ, giữ núm gạt (chữ ở chú giải).
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Capsule()
                    .fill(isOn ? Palette.accent : Palette.bgPressed)
                    .frame(width: 24, height: 13)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(isOn ? Color.white : Palette.text2).frame(width: 9, height: 9).padding(2)
                    }
                if !compact {
                    Text("Chiếu theo thứ tự")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isOn ? Palette.accent : Palette.text2)
                        .lineLimit(1)
                }
            }
            .padding(.leading, 5)
            .padding(.trailing, compact ? 5 : 9)
            .frame(height: 24)
            // Nút phẳng không viền như các nút khác (mẫu `design/khong-vien/`, Phuoc duyệt 2026-12-30).
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
            .contentShape(Rectangle())
            .animation(SlideGridMotion.reduceMotion ? nil : .easeInOut(duration: 0.15), value: isOn)
        }
        .buttonStyle(.hoverPlain)
        .fixedSize()
        .keyboardShortcut("o", modifiers: [.control, .command])
        .help(Text("Chiếu theo thứ tự: lặp đoạn theo thứ tự hát đã chọn (⌃⌘O)"))
        .accessibilityLabel(Text("Chiếu theo thứ tự"))
        .accessibilityValue(Text(isOn ? "On" : "Off"))
    }
}

/// Một dòng của khung nổi thứ tự hát: ⋮⋮, tên đoạn theo màu đoạn, ✕; chuột phải như chip.
private struct SongOrderListRow: View {
    let group: SlideGroup
    let position: Int
    let count: Int
    let isLive: Bool
    let editable: Bool
    let source: LiveSource
    let groups: [SlideGroup]
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        HStack(spacing: 8) {
            if editable {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
            }
            Text(verbatim: group.label.displayName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isLive ? Palette.text : GroupChip.textTint(group.color, kind: group.label.kind))
                .lineLimit(1)
            Spacer(minLength: 4)
            if isLive {
                Circle().fill(Palette.accent).frame(width: 6, height: 6).accessibilityHidden(true)
            }
            if editable {
                Button {
                    environment.removeSongOrderChip(source, at: position)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Palette.text3)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .disabled(count < 2)
                .help(Text("Remove from arrangement"))
                .accessibilityLabel(Text("Remove from arrangement"))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .fill(Palette.bgRaised)
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .strokeBorder(isLive ? Palette.accent : .clear, lineWidth: 1))
        )
        .contextMenu {
            if editable {
                Button("Nhân đôi đoạn") {
                    environment.duplicateSongOrderChip(source, at: position)
                }
                Button("Remove from arrangement") {
                    environment.removeSongOrderChip(source, at: position)
                }
                .disabled(count < 2)
                Divider()
                // Đường dự phòng chắc chắn khi kéo không tiện (Mac Studio 30/12: kéo dòng làm khung đóng).
                Button("Đưa lên") {
                    environment.moveSongOrderChip(source, from: position, to: position - 1)
                }
                .disabled(position == 0)
                Button("Đưa xuống") {
                    environment.moveSongOrderChip(source, from: position, to: position + 2)
                }
                .disabled(position >= count - 1)
                Divider()
                Menu("Thêm đoạn sau") {
                    ForEach(groups) { group in
                        Button(group.label.displayName) {
                            environment.addSongOrderChip(source, groupID: group.id, at: position + 1)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: group.label.displayName))
    }
}

/// Hàng chip thứ tự hát một dòng: đo bề rộng chữ từng chip, hiện liền mạch các chip vừa chỗ (dời cửa sổ để chip đang
/// chiếu luôn có mặt), còn lại gom vào nút "+N" mở khung nổi đủ chip; đủ chỗ thì nút là "≡". Dùng chung với dòng Thứ tự
/// hát của Soạn thảo (`ArrangementBar`).
struct SongOrderRow<Chip: View, AddMenu: View, Overflow: View>: View {
    struct Item: Equatable {
        let position: Int
        let label: String
    }

    let occurrences: [Item]
    let liveChip: Int?
    let editable: Bool
    @ViewBuilder let chip: (Int) -> Chip
    @ViewBuilder let addMenu: () -> AddMenu
    @ViewBuilder let overflow: () -> Overflow
    /// Bề rộng thật của vùng chip (đã trừ nút "+N", "+" và cụm bên phải vì chúng nằm ngoài vùng này).
    @State private var available: CGFloat = 0
    @State private var labelWidths: [Int: CGFloat] = [:]
    @State private var showsAll = false

    private static var spacing: CGFloat { 6 }
    /// Nút mở khung nổi ("+N" hay "≡") và nút "+" cố định bề rộng, luôn có chỗ trước chip.
    private static var overflowWidth: CGFloat { 34 }
    private static var addWidth: CGFloat { 24 }

    var body: some View {
        let window = SongOrderFit.visibleRange(
            widths: occurrences.map { Double(width($0.position)) }, available: Double(available),
            spacing: Double(Self.spacing), live: liveChip)
        let hidden = occurrences.count - window.count
        HStack(spacing: Self.spacing) {
            // Vùng chip: khung rỗng co giãn (bề rộng lý tưởng 0) nên chip không bao giờ đẩy hàng tràn ra ngoài hay
            // đè công tắc (ảnh app 1285, 30/12); chip đặt chồng lên, cắt ở mép vùng.
            Color.clear
                .frame(minWidth: 0, maxWidth: .infinity)
                .frame(height: 24)
                .overlay(alignment: .leading) {
                    HStack(spacing: Self.spacing) {
                        ForEach(Array(window), id: \.self) { position in
                            // Chip không bao giờ bị bóp mất chữ: không vừa thì gom vào "+N".
                            chip(position).fixedSize()
                        }
                    }
                }
                .clipped()
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: {
                    available = $0
                }
            // Luôn có nút mở khung nổi (mẫu tổng 30/12): "+N" khi còn chip không vừa, "≡" khi hàng đủ chỗ.
            Button {
                showsAll = true
            } label: {
                Group {
                    if hidden > 0 {
                        Text(verbatim: "+\(hidden)").font(.system(size: 12, weight: .semibold))
                    } else {
                        Image(systemName: "line.3.horizontal").font(.system(size: 11, weight: .semibold))
                    }
                }
                .foregroundStyle(Palette.text2)
                .frame(width: Self.overflowWidth, height: 24)
                .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
                .contentShape(Rectangle())
                // Đổi số ngay, không theo chuyển động 0,32 s của hàng: khi khung nổi đang mở, cửa sổ phía sau không phải
                // cửa sổ chính nên khung hình chuyển động bị dồn, "+8" chờ vài giây mới thành "+7" (Mac Studio 30/12).
                .id(hidden)
                .transaction { $0.animation = nil }
            }
            .buttonStyle(.hoverPlain)
            .help(Text("Mở khung thứ tự hát"))
            .accessibilityLabel(
                hidden > 0
                    ? Text(UIText.s("Mở khung thứ tự hát, còn %@ đoạn", "\(hidden)")) : Text("Mở khung thứ tự hát")
            )
            if editable {
                addMenu().frame(width: Self.addWidth)
            }
        }
        .padding(.vertical, 1)
        // Khung nổi gắn vào cả hàng, không vào nút: nút đổi nhãn "+8" → "+7" ngay khi bỏ đoạn trong khung, khung vẫn mở.
        .popover(isPresented: $showsAll, arrowEdge: .bottom) {
            overflow()
        }
        // Đo chữ từng chip ở lớp ẩn: bề rộng chip = chữ + lề trái 9 + (✕ 14 + lề 8 khi sửa được, lề 8 khi không).
        .background(alignment: .topLeading) {
            HStack(spacing: 0) {
                ForEach(occurrences, id: \.position) { item in
                    Text(verbatim: item.label)
                        .font(.system(size: 12, weight: .semibold))
                        .fixedSize()
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.width
                        } action: {
                            labelWidths[item.position] = $0
                        }
                }
            }
            .hidden()
            .accessibilityHidden(true)
        }
    }

    private func width(_ position: Int) -> CGFloat {
        // Làm tròn lên một điểm cho khỏi hụt vì số lẻ của chữ.
        (labelWidths[position] ?? 40).rounded(.up) + 1 + 9 + (editable ? 4 + 4 + 14 : 8)
    }
}

/// Một lần xuất hiện của đoạn trên dải chip: kéo để đổi chỗ, ✕ khi rê chuột để bỏ, chuột phải để nhân đôi, dời, thêm.
private struct SongOrderChip: View {
    let group: SlideGroup
    let position: Int
    let count: Int
    let isLive: Bool
    let editable: Bool
    let source: LiveSource
    let groups: [SlideGroup]
    @Environment(AppEnvironment.self) private var environment
    @State private var hovering = false
    /// Đang kéo chip khác qua: chèn trước (`false`) hay sau (`true`) chip này.
    @State private var dropAfter: Bool?

    var body: some View {
        HStack(spacing: 4) {
            // Màu đoạn đi qua chữ, không còn vạch màu ở đầu chip ("Không dùng gạch đầu nút", mẫu `design/khong-vien/`,
            // Phuoc duyệt 2026-12-30).
            Text(verbatim: group.label.displayName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isLive ? Palette.text : GroupChip.textTint(group.color, kind: group.label.kind))
                .lineLimit(1)
            if editable {
                Button {
                    environment.removeSongOrderChip(source, at: position)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Palette.text3)
                        .frame(width: 14, height: 14)
                }
                .buttonStyle(.plain)  // tự đổi màu khi rê
                .opacity(hovering && count > 1 ? 1 : 0)
                .disabled(count < 2)
                .help(Text("Remove from arrangement"))
                .accessibilityLabel(Text("Remove from arrangement"))
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, editable ? 4 : 8)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .overlay {
            // Chỉ chip đang chiếu có viền cam (cam = đang lên màn); chip khác phẳng, không viền.
            if isLive {
                RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.accent, lineWidth: 1)
            }
        }
        .overlay(alignment: dropAfter == true ? .trailing : .leading) {
            if dropAfter != nil {
                Rectangle().fill(Palette.accent).frame(width: 2).offset(x: dropAfter == true ? 4 : -4)
            }
        }
        .onHover { hovering = $0 }
        .modifier(SongOrderChipEditing(chip: self, dropAfter: $dropAfter))
        .accessibilityLabel(Text(verbatim: group.label.displayName))
    }
}

/// Kéo thả và chuột phải của chip; không gắn khi đang Khoá.
private struct SongOrderChipEditing: ViewModifier {
    let chip: SongOrderChip
    @Binding var dropAfter: Bool?
    @Environment(AppEnvironment.self) private var environment

    func body(content: Content) -> some View {
        if chip.editable {
            content
                .draggable(SongOrderDrag.payload(chip.position))
                .onDrop(
                    of: [.text],
                    delegate: SongOrderDropDelegate(chip: chip, dropAfter: $dropAfter, environment: environment)
                )
                .contextMenu { menu }
                .help(Text("Drag to reorder"))
        } else {
            content
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Nhân đôi đoạn") {
            environment.duplicateSongOrderChip(chip.source, at: chip.position)
        }
        Button("Remove from arrangement") {
            environment.removeSongOrderChip(chip.source, at: chip.position)
        }
        .disabled(chip.count < 2)
        Divider()
        Button("Move left") {
            environment.moveSongOrderChip(chip.source, from: chip.position, to: chip.position - 1)
        }
        .disabled(chip.position == 0)
        Button("Move right") {
            environment.moveSongOrderChip(chip.source, from: chip.position, to: chip.position + 2)
        }
        .disabled(chip.position == chip.count - 1)
        Divider()
        Menu("Thêm đoạn sau") {
            ForEach(chip.groups) { group in
                Button(group.label.displayName) {
                    environment.addSongOrderChip(chip.source, groupID: group.id, at: chip.position + 1)
                }
            }
        }
    }
}

/// Mã kéo của chip thứ tự hát: riêng tiền tố để không lẫn với kéo thẻ trang, kéo nền, kéo dòng thư viện.
enum SongOrderDrag {
    static let prefix = "trinhchieu:songorder:"

    static func payload(_ position: Int) -> String { prefix + String(position) }

    static func position(_ payload: String) -> Int? {
        guard payload.hasPrefix(prefix) else { return nil }
        return Int(payload.dropFirst(prefix.count))
    }
}

/// Thả chip lên chip: nửa trái chèn trước, nửa phải chèn sau; vạch cam báo chỗ.
private struct SongOrderDropDelegate: DropDelegate {
    let chip: SongOrderChip
    @Binding var dropAfter: Bool?
    let environment: AppEnvironment

    func validateDrop(info: DropInfo) -> Bool {
        NSPasteboard(name: .drag).string(forType: .string).flatMap(SongOrderDrag.position) != nil
    }

    func dropEntered(info: DropInfo) { update(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { dropAfter = nil }

    func performDrop(info: DropInfo) -> Bool {
        let after = dropAfter ?? false
        dropAfter = nil
        // Đọc mã kéo ngay trên bảng kéo (cùng cách PlanPanel): chip kéo trong cùng cửa sổ nên có sẵn chữ.
        guard let text = NSPasteboard(name: .drag).string(forType: .string), let from = SongOrderDrag.position(text)
        else { return false }
        environment.moveSongOrderChip(chip.source, from: from, to: chip.position + (after ? 1 : 0))
        return true
    }

    private func update(_ info: DropInfo) {
        // Chip rộng khoảng 60 đến 120 điểm: lấy mốc 30 điểm như dải chip của trình soạn.
        dropAfter = info.location.x > 30
    }
}

/// Chip đoạn (`.chip`): vạch màu đoạn 2 px bên trái.
private struct GroupChip: View {
    let label: String
    let color: RGBA?
    let kind: GroupLabelKind
    let isSelected: Bool

    var body: some View {
        Text(verbatim: label)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isSelected ? Palette.text : Palette.text2)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
            .overlay(alignment: .leading) {
                Rectangle().fill(tint).frame(width: 2).padding(.vertical, 1).padding(.leading, 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isSelected ? Palette.accent : Palette.lineStrong, lineWidth: 1)
            )
    }

    private var tint: Color { Self.tint(color, kind: kind) }

    static func tint(_ color: RGBA?, kind: GroupLabelKind) -> Color {
        if let color {
            return Color(
                .sRGB, red: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255,
                opacity: Double(color.alpha) / 255)
        }
        switch kind {
        case .verse: return Palette.groupVerse
        case .chorus, .prechorus: return Palette.groupChorus
        case .bridge: return Palette.groupBridge
        case .ending, .tag: return Palette.groupEnding
        case .intro: return Palette.groupIntro
        case .custom: return .clear
        }
    }

    /// Màu chữ tên đoạn trên chip thứ tự hát và dòng khung nổi. Đoạn tự đặt tên chưa chọn màu có `tint` trong suốt
    /// (để thẻ không có dải màu), nên chữ dùng màu chữ phụ: trước đây dòng đoạn tự đặt tên hiện trống (Mac Studio
    /// 2027-01-01, "[Điệp khúc cuối hát hai lần thật chậm]").
    static func textTint(_ color: RGBA?, kind: GroupLabelKind) -> Color {
        color == nil && kind == .custom ? Palette.text2 : tint(color, kind: kind)
    }
}

/// Thanh dưới lưới (`.grid-foot`): vị trí trang, thanh trượt cỡ thẻ, `⌘−` và `⌘+`.
private struct GridFooter: View {
    let count: Int
    let liveIndex: Int?
    @Binding var cardSize: Int
    @Binding var textOnly: Bool
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        HStack(spacing: 12) {
            // Khung hẹp (cửa sổ 1280): bỏ chữ "Trang" trước, để hai nút sang trang không bị cắt thành "…".
            ViewThatFits(in: .horizontal) {
                counterText(counter)
                counterText(shortCounter)
                Color.clear.frame(width: 0, height: 0)
            }
            .layoutPriority(-1)
            // Nút sang trang cho người chưa thuộc phím (T1.20 mục 3.0): làm đúng việc của ← và Space. Khung hẹp (cửa
            // sổ 1180, khung Media mở) bỏ ô phím Space rồi bỏ chữ, Tự chạy còn biểu tượng, để thanh không tràn hai
            // bên ("Previous" mất mép trái, nút ⌘ nằm dưới khung Media; Phuoc 2026-12-28).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    pageButtons(level: 0)
                    AutoRunButton()
                }
                HStack(spacing: 6) {
                    pageButtons(level: 1)
                    AutoRunButton(compact: true)
                }
                HStack(spacing: 6) {
                    pageButtons(level: 2)
                    AutoRunButton(compact: true)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            viewSwitch
            // Khung hẹp: bỏ chữ và thanh trượt cỡ thẻ, giữ hai nút ⌘− ⌘+ (giữ phím tắt).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Text("Card size").font(Typography.caption).foregroundStyle(Palette.text3)
                    cardSlider
                }
                cardSlider
                Color.clear.frame(width: 0, height: 0)
            }
            sizeButton(keys: "⌘ −", label: "Smaller cards", delta: -1, key: "-")
            sizeButton(keys: "⌘ +", label: "Larger cards", delta: 1, key: "=")
                .background {
                    // ⌘+ trên bàn phím cần giữ Shift: nhận cả hai dạng.
                    Button("") { change(by: 1) }
                        .keyboardShortcut("+", modifiers: .command)
                        .opacity(0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        }
        .padding(.horizontal, 20)
        .frame(height: 36)
        .background(Palette.bgPanel)
    }

    /// Hai nút Trước, Kế tiếp. `level` 0: đủ chữ và ô phím Space; 1: bỏ ô phím; 2: chỉ mũi tên.
    private func pageButtons(level: Int) -> some View {
        HStack(spacing: 6) {
            Button {
                _ = environment.perform(.previous)
            } label: {
                Text(verbatim: level < 2 ? String(localized: "‹ Trước") : "‹").lineLimit(1)
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .fixedSize()
            .help(Text("Trang trước (←)"))
            Button {
                _ = environment.perform(.next)
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: level < 2 ? String(localized: "Kế tiếp ›") : "›").lineLimit(1)
                    if level == 0 {
                        KeyCap(keys: "Space", bare: true)
                    }
                }
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            .fixedSize()
            .help(Text("Trang kế tiếp (Space)"))
        }
        .disabled(environment.show == nil)
    }

    /// "Hình | Chỉ chữ" (`⌘T`).
    private var viewSwitch: some View {
        HStack(spacing: 0) {
            viewSegment(String(localized: "Hình"), selected: !textOnly) { textOnly = false }
            viewSegment(String(localized: "Chỉ chữ"), selected: textOnly) { textOnly = true }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
        .fixedSize()
        .background {
            Button("") { textOnly.toggle() }
                .keyboardShortcut("t", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .help(Text("Xem thẻ dạng hình hay chỉ chữ (⌘T)"))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Kiểu thẻ trang"))
    }

    private func viewSegment(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Palette.text : Palette.text3)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(selected ? Palette.bgPressed : .clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var cardSlider: some View {
        Slider(
            value: Binding(get: { Double(cardSize) }, set: { cardSize = Int($0.rounded()) }),
            in: 3...8, step: 1
        )
        .controlSize(.small)
        // Phần đã kéo màu cam như mọi thanh kéo (Phuoc 2027-01-01: "Thanh kéo trượt thì vẫn có màu cam").
        .tint(Palette.accent)
        .frame(width: 120)
        .accessibilityLabel(Text("Card size"))
    }

    private var counter: String {
        if let liveIndex {
            return String(format: String(localized: "Slide %@ / %@"), Self.two(liveIndex + 1), Self.two(count))
        }
        return String(format: String(localized: "%lld slides"), count)
    }

    /// "03 / 06" khi khung hẹp.
    private var shortCounter: String {
        if let liveIndex {
            return "\(Self.two(liveIndex + 1)) / \(Self.two(count))"
        }
        return "\(count)"
    }

    private func counterText(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Typography.number)
            .foregroundStyle(Palette.text3)
            .lineLimit(1)
            .fixedSize()
    }

    private static func two(_ value: Int) -> String {
        String(format: "%02d", value)
    }

    private func change(by delta: Int) {
        cardSize = min(8, max(3, cardSize + delta))
    }

    private func sizeButton(keys: String, label: LocalizedStringKey, delta: Int, key: KeyEquivalent) -> some View {
        Button {
            change(by: delta)
        } label: {
            KeyCap(keys: keys)
        }
        .buttonStyle(.hoverPlain)
        .keyboardShortcut(key, modifiers: .command)
        .help(Text(label) + Text(verbatim: " (\(keys))"))
        .accessibilityLabel(Text(label))
    }
}

/// Nút "Về đang chiếu" (Phuoc 2026-12-20, `⌃⌘L`): đưa lưới trang, Chương trình, khung Media về thứ đang lên màn. Chỉ
/// hiện khi có gì đang chiếu; viền và chữ cam đất khi đang xem chỗ khác, mờ khi đã đúng chỗ (bấm vẫn được: khung
/// Media sang lớp media kế).
struct RevealLiveButton: View {
    /// Chỗ đặt nút tự biết mình hẹp (đầu khung Trang chiếu đo bề rộng): chỉ biểu tượng. `ViewThatFits` bên dưới không
    /// dùng được khi hàng cha `fixedSize`, vì khi đó nó luôn chọn bản đầy đủ.
    var compact = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if environment.canRevealLive {
            let away = environment.isAwayFromLive
            // Phím theo bảng phím của máy này (gán lại được ở Cài đặt › Phím tắt); gỡ phím thì không hiện ô phím.
            let key = environment.keyLabel(.revealLive)
            let keyNote = key.map { " (\($0))" } ?? ""
            // Khung Trang chiếu hẹp (cửa sổ 1180, khung Media mở cạnh): bỏ ô phím rồi bỏ chữ, giữ biểu tượng, để hàng
            // nút không đẩy cả khung lấn sang khung Media (Phuoc 2026-12-28 "Giao diện bị cắt, bể, chồng lấn").
            Group {
                if compact {
                    button(away: away, title: false, key: nil)
                } else {
                    ViewThatFits(in: .horizontal) {
                        button(away: away, title: true, key: key)
                        button(away: away, title: true, key: nil)
                        button(away: away, title: false, key: nil)
                    }
                }
            }
            .help(
                Text(
                    verbatim: away
                        ? UIText.s("Đang xem chỗ khác. Về bài, trang, nền, video đang chiếu%@", "\(keyNote)")
                        : UIText.s("Về đúng thứ đang chiếu; bấm lại để khung Media sang lớp media kế%@", "\(keyNote)"))
            )
            .accessibilityLabel(Text("Về đang chiếu"))
        }
    }

    private func button(away: Bool, title: Bool, key: String?) -> some View {
        Button {
            environment.revealLive()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "scope").font(.system(size: 12, weight: .semibold))
                if title {
                    Text("Về đang chiếu").font(Typography.controlStrong).lineLimit(1)
                }
                if let key {
                    KeyCap(keys: key)
                }
            }
            .foregroundStyle(away ? Palette.accent : Palette.text3)
            .padding(.horizontal, 9)
            .frame(height: Metrics.controlHeightSmall)
            // Phẳng không viền (mẫu `design/khong-vien/`): lệch khỏi thứ đang chiếu thì chữ cam trên nền cam nhạt.
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius).fill(away ? Palette.accentSoft : Palette.bgRaised)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .fixedSize()
    }
}
