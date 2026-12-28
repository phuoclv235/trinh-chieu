import CoreModel
import SwiftUI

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
                        dragPayload: { environment.slideDragPayload(sequence, index: $0) }
                    ) { index, bare in
                        environment.goLive(source, slideIndex: index, runActions: !bare)
                    }
                    // G22: nguồn khác là lưới mới, cuộn từ đầu; không giữ vị trí cuộn của nguồn trước.
                    .id(source)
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
                EmptyStateView(
                    systemImage: "rectangle.on.rectangle", title: "Nothing selected",
                    message: "Choose a song, Bible passage or media in the library to see its slides here."
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.bgStage)
        .background(PageTimingTicker())
        .overlay(alignment: .bottom) {
            if let notice = environment.slideAttachNotice {
                SlideAttachNoticeBar(notice: notice)
            }
        }
        .overlay {
            // Viền theo nguồn (mục 5 mẫu `design/ui-fix-0926.html`): cam Chương trình, tím Thư viện.
            if let origin = source.map(BrowseOrigin.init) {
                Rectangle().strokeBorder(origin.color.opacity(0.7), lineWidth: 1).allowsHitTesting(false)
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

    private func liveIndex(of source: LiveSource, in sequence: SlideSequence) -> Int? {
        guard let live = environment.show?.state.live, live.source == source else { return nil }
        return sequence.index(of: live)
    }
}

/// Thanh trên lưới (`.src-head`): tiêu đề nguồn 26, dòng thông tin, thứ tự hát, nút Soạn.
struct SourceHeader: View {
    let source: LiveSource
    let sequence: SlideSequence
    let liveIndex: Int?
    let onEdit: (UUID) -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let presentation = presentationID.flatMap { environment.library?.presentations[$0] }
        // Khung Trang chiếu hẹp lại khi khung Media hiện cạnh (T1.17): tên bài một dòng, thứ tự hát xuống dòng dưới
        // như mẫu, không chen ngang làm chữ "Thứ tự hát" bị bẻ dọc.
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 10) {
                    let origin = BrowseOrigin(source)
                    BrowseOriginChip(origin: origin, position: environment.planPosition(of: origin))
                    Text(verbatim: sequence.title)
                        .font(Typography.sourceTitle)
                        .tracking(-0.6)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(Text(verbatim: sequence.title))
                }
                Text(verbatim: meta(presentation))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
            }
            HStack(spacing: 6) {
                if let presentation, !presentation.arrangements.isEmpty {
                    ArrangementControls(
                        presentation: presentation, sequence: sequence, liveIndex: liveIndex,
                        current: currentArrangementID(presentation)
                    ) { arrangementID in
                        environment.selectArrangement(arrangementID, for: source)
                    }
                }
                if let presentationID {
                    IconButton(
                        systemImage: "pencil", label: "Edit this presentation", shortcutHint: "⌘E", small: true
                    ) {
                        onEdit(presentationID)
                    }
                    .keyboardShortcut("e", modifiers: .command)
                    // Nút không đổi nhãn khi sang bộ khác nên SwiftUI giữ hành động cũ cho ⌘E: chọn bộ trống sau khi
                    // xem bài đang chiếu thì ⌘E mở bài cũ (thử tay PR 547 bước 4). Đổi định danh theo bộ để dựng lại.
                    .id(presentationID)
                }
                Spacer(minLength: 0)
                if let presentationID {
                    LyricFollowBadge(presentationID: presentationID)
                    PageTimingStrip(presentationID: presentationID)
                }
                RevealLiveButton()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .background(Palette.bgPanel)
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

    /// G28: lấy theo nguồn, không theo trang đầu: bộ chưa có trang vẫn có nút Soạn và `⌘E`.
    private var presentationID: UUID? {
        sequence.slides.first?.presentationID ?? environment.presentationID(for: source)
    }

    private func currentArrangementID(_ presentation: Presentation) -> UUID? {
        environment.arrangementID(for: source) ?? presentation.activeArrangementID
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

/// Thứ tự hát: chip từng đoạn theo thứ tự (đoạn đang chiếu viền cam đất) và menu chọn thứ tự hát.
private struct ArrangementControls: View {
    let presentation: Presentation
    let sequence: SlideSequence
    let liveIndex: Int?
    let current: UUID?
    let onSelect: (UUID) -> Void

    var body: some View {
        let groups = presentation.orderedGroups(arrangementID: current)
        let liveChip = chipIndex(containing: liveIndex, groups: groups)
        HStack(spacing: 6) {
            Text("Song order").font(Typography.caption).foregroundStyle(Palette.text3).fixedSize()
            // Đủ chỗ thì hiện trọn chuỗi chip (tối đa 320); khung hẹp thì dải chip co lại và cuộn ngang, không đẩy
            // hàng nút tràn khỏi khung Trang chiếu (Phuoc 2026-12-28 "Giao diện bị cắt, bể, chồng lấn").
            ViewThatFits(in: .horizontal) {
                chips(groups: groups, liveChip: liveChip)
                    .frame(maxWidth: 320)
                    .fixedSize(horizontal: true, vertical: false)
                chips(groups: groups, liveChip: liveChip)
                    .frame(minWidth: 60, maxWidth: 320)
            }
            .layoutPriority(-1)
            Menu {
                ForEach(presentation.arrangements) { arrangement in
                    Button {
                        onSelect(arrangement.id)
                    } label: {
                        if arrangement.id == current {
                            Label(arrangement.displayName, systemImage: "checkmark")
                        } else {
                            Text(verbatim: arrangement.displayName)
                        }
                    }
                }
            } label: {
                Text(verbatim: currentName)
            }
            .menuStyle(.button)
            .buttonStyle(ControlButtonStyle(small: true))
            .fixedSize()
            .accessibilityLabel(Text("Choose song order"))
        }
    }

    private func chips(groups: [SlideGroup], liveChip: Int?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                    GroupChip(
                        label: group.label.displayName, color: group.color, kind: group.label.kind,
                        isSelected: index == liveChip)
                }
            }
        }
        .scrollIndicators(.never)
    }

    private var currentName: String {
        presentation.arrangements.first(where: { $0.id == current })?.displayName ?? String(localized: "Default")
    }

    /// Chip của đoạn chứa trang `index` (đếm cả các lần lặp).
    private func chipIndex(containing index: Int?, groups: [SlideGroup]) -> Int? {
        guard let index else { return nil }
        var start = 0
        for (position, group) in groups.enumerated() {
            if index >= start && index < start + group.slides.count {
                return position
            }
            start += group.slides.count
        }
        return nil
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

    private var tint: Color {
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
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.lineStrong, lineWidth: 1))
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
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var cardSlider: some View {
        Slider(
            value: Binding(get: { Double(cardSize) }, set: { cardSize = Int($0.rounded()) }),
            in: 3...8, step: 1
        )
        .controlSize(.small)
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
        .buttonStyle(.plain)
        .keyboardShortcut(key, modifiers: .command)
        .help(Text(label) + Text(verbatim: " (\(keys))"))
        .accessibilityLabel(Text(label))
    }
}

/// Nút "Về đang chiếu" (Phuoc 2026-12-20, `⌃⌘L`): đưa lưới trang, Chương trình, khung Media về thứ đang lên màn. Chỉ
/// hiện khi có gì đang chiếu; viền và chữ cam đất khi đang xem chỗ khác, mờ khi đã đúng chỗ (bấm vẫn được: khung
/// Media sang lớp media kế).
struct RevealLiveButton: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if environment.canRevealLive {
            let away = environment.isAwayFromLive
            // Phím theo bảng phím của máy này (gán lại được ở Cài đặt › Phím tắt); gỡ phím thì không hiện ô phím.
            let key = environment.keyLabel(.revealLive)
            let keyNote = key.map { " (\($0))" } ?? ""
            // Khung Trang chiếu hẹp (cửa sổ 1180, khung Media mở cạnh): bỏ ô phím rồi bỏ chữ, giữ biểu tượng, để hàng
            // nút không đẩy cả khung lấn sang khung Media (Phuoc 2026-12-28 "Giao diện bị cắt, bể, chồng lấn").
            ViewThatFits(in: .horizontal) {
                button(away: away, title: true, key: key)
                button(away: away, title: true, key: nil)
                button(away: away, title: false, key: nil)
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
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(away ? Palette.accent : Palette.lineStrong, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}
