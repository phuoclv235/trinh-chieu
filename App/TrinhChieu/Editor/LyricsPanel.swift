import AppKit
import CoreModel
import Importers
import SwiftUI

/// Cột lời của chế độ Lời (mẫu `design/editor-modes.html`, T1.32 mục 3.3): lời bài hát, hoặc ô Soạn nhanh của bộ Nội
/// dung (T1.26 mục 4.2b: dòng `#` là tiêu đề trang), cao hết cửa sổ. Dừng gõ 400 ms thì chữ được hợp nhất vào bộ trình
/// chiếu (một bước hoàn tác); sửa ở nơi khác thì ô tự cập nhật. Con trỏ ở khối nào thì trang đó được chọn, chọn trang ở
/// lưới thì cột cuộn tới khối lời của trang.
struct LyricsPanel: View {
    let presentation: Presentation
    /// Bề rộng cột: dưới 440 thì nút Chia trang gọn chỉ còn biểu tượng.
    let width: CGFloat
    @Environment(AppEnvironment.self) private var environment

    private var isContent: Bool { presentation.kind != .song }

    var body: some View {
        VStack(spacing: 0) {
            header
            textView.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Palette.bgPanel)
    }

    private var textView: some View {
        let editing = environment.presentationEditing
        return LyricsTextView(
            text: environment.editingLyricsText,
            presentation: presentation,
            selectedSlideID: editing.selectedSlideID,
            revision: editing.lyricsRevision,
            focusRequest: editing.lyricsFocusRequest,
            labelColors: labelColors,
            accessibilityLabel: isContent
                ? String(localized: "Soạn nhanh dạng văn bản") : String(localized: "Lyrics as text"),
            hasPendingText: { editing.hasPendingLyrics },
            takesFocus: { request in
                guard editing.lyricsFocusHandled != request else { return false }
                editing.lyricsFocusHandled = request
                return true
            },
            onSelectSlide: { editing.selectedSlideID = $0 },
            onChange: { environment.lyricsDidChange($0) },
            onEndEditing: { environment.flushLyrics() }
        )
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: isContent ? "text.alignleft" : "music.note")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.text2)
                .accessibilityHidden(true)
            if isContent {
                Text("Soạn nhanh").font(Typography.blockTitle).foregroundStyle(Palette.text).lineLimit(1)
            } else {
                Text("Lyrics").font(Typography.blockTitle).foregroundStyle(Palette.text).lineLimit(1)
            }
            Spacer(minLength: 8)
            if isContent {
                ComposeContentOpenButton(presentationID: presentation.id) {
                    Label {
                        Text("Trình bày bằng AI…")
                    } icon: {
                        Image(systemName: "text.badge.star")
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Dán chữ thô, AI chia trang, đặt tiêu đề"))
            } else {
                ComposeAssistantOpenButton(presentationID: presentation.id) {
                    Label {
                        Text("Dán lời…")
                    } icon: {
                        Image(systemName: "doc.on.clipboard")
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Dán lời, AI sắp song ngữ"))
            }
            if !isContent {
                Button {
                    environment.splitSlidesByTheme()
                } label: {
                    if width < Self.compactBelow {
                        Image(systemName: "rectangle.split.1x2")
                    } else {
                        Label("Split slides by theme", systemImage: "rectangle.split.1x2")
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .accessibilityLabel(Text("Split slides by theme"))
                .help(Text("Split long slides by the theme's line count"))
            }
            HelpPopoverButton(lines: helpLines)
        }
        .padding(.horizontal, InspectorMetrics.margin)
        .frame(height: InspectorMetrics.columnHeader)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private static let compactBelow: CGFloat = 440

    /// Cách viết trong ô soạn, theo loại bộ; hiện ở nút "?".
    private var helpLines: [Text] {
        isContent
            ? [
                Text("Một dòng trống tách hai trang. Dòng bắt đầu bằng # là tiêu đề trang."),
                Text("[Tên đoạn] mở một đoạn mới (không bắt buộc)."),
                Text("Dừng gõ 0,4 giây là trang cập nhật; trang ảnh, video giữ nguyên; ⌘Z hoàn tác."),
            ]
            : [
                Text("[Verse 1], [Chorus], [Bridge], [Ending] start a new section."),
                Text("One blank line separates two slides."),
                Text("Stop typing for 0.4 s and the slides update; ⌘Z undoes the whole sync."),
            ]
    }

    /// Màu của từng nhãn "[Câu 1]" theo đoạn của bài.
    private var labelColors: [String: NSColor] {
        var colors: [String: NSColor] = [:]
        for group in presentation.groups {
            colors[LyricsText.labelName(group.label)] = NSColor(GroupColors.color(group))
        }
        return colors
    }
}

/// Nút "?" ở đầu ô soạn: ô nổi chứa các dòng hướng dẫn.
private struct HelpPopoverButton: View {
    let lines: [Text]
    @State private var isShown = false

    var body: some View {
        IconButton(systemImage: "questionmark", label: "Cách viết trong ô soạn", isOn: isShown, small: true) {
            isShown.toggle()
        }
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in line }
            }
            .font(Typography.control)
            .foregroundStyle(Palette.text2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(InspectorMetrics.margin)
            .frame(width: 300, alignment: .leading)
        }
    }
}

/// `NSTextView` chữ thường cho lời bài hát: nhãn "[...]" tô màu đoạn, không tự sửa chính tả, không hoàn tác riêng
/// (`⌘Z` của trình soạn hoàn tác cả lần hợp nhất). Nối con trỏ với trang bằng ``SlideTextMap``.
private struct LyricsTextView: NSViewRepresentable {
    let text: String
    let presentation: Presentation
    let selectedSlideID: UUID?
    let revision: Int
    let focusRequest: Int
    let labelColors: [String: NSColor]
    let accessibilityLabel: String
    /// Chữ đang gõ chưa hợp nhất: bản đồ khối còn cũ.
    let hasPendingText: () -> Bool
    /// Hỏi lần đưa con trỏ `focusRequest` đã làm chưa; chưa thì nhận làm.
    let takesFocus: (Int) -> Bool
    let onSelectSlide: (UUID) -> Void
    let onChange: (String) -> Void
    let onEndEditing: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator
        // TextKit 1 dựng tay: cần khung chữ của khối để tô nền cả bề ngang cột.
        let layout = NSLayoutManager()
        coordinator.storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        let textView = LyricsNSTextView(frame: .zero, textContainer: container)
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = NSColor(Palette.bgStage)
        scroll.borderType = .noBorder
        scroll.documentView = textView
        textView.isRichText = false
        textView.allowsUndo = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.drawsBackground = true
        textView.backgroundColor = NSColor(Palette.bgStage)
        textView.insertionPointColor = NSColor(Palette.accent)
        textView.textContainerInset = NSSize(width: 16, height: 14)
        textView.font = LyricsStyle.bodyFont
        textView.textColor = NSColor(Palette.text)
        textView.typingAttributes = LyricsStyle.bodyAttributes
        textView.delegate = coordinator
        textView.setAccessibilityLabel(accessibilityLabel)
        coordinator.textView = textView
        coordinator.parent = self
        coordinator.revision = revision
        coordinator.load(text, colors: labelColors)
        coordinator.syncMap()
        coordinator.showSelection(scrolls: false)
        if takesFocus(focusRequest) {
            coordinator.focusAtEnd()
        } else {
            // Vào chế độ Lời giữa bài: cuộn tới khối của trang đang chọn khi cột đã có kích thước.
            DispatchQueue.main.async { coordinator.scrollToSelection() }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let textView = coordinator.textView else { return }
        let isFocused = textView.window?.firstResponder === textView
        if coordinator.revision != revision || (!isFocused && textView.string != text) {
            coordinator.revision = revision
            if textView.string != text {
                coordinator.load(text, colors: labelColors)
            }
        }
        coordinator.syncMap()
        coordinator.showSelection(scrolls: true)
        if takesFocus(focusRequest) { coordinator.focusAtEnd() }
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        /// Giữ kho chữ: `NSTextView` dựng bằng khung chữ riêng không tự giữ.
        let storage = NSTextStorage()
        weak var textView: LyricsNSTextView?
        var parent: LyricsTextView?
        var revision = 0
        private var isLoading = false
        /// Bản đồ khối lời ↔ trang của `mappedGroups`; ``isDirty`` khi chữ đã đổi sau lần dựng.
        private var map = SlideTextMap()
        private var mappedGroups: [SlideGroup]?
        private var isDirty = true
        /// Trang đang tô trong cột.
        private var shownSlideID: UUID?
        private var textLength = 0

        /// Thay toàn bộ chữ, giữ vị trí con trỏ (cắt cho vừa) và vị trí cuộn.
        func load(_ text: String, colors: [String: NSColor]) {
            guard let textView else { return }
            isLoading = true
            defer { isLoading = false }
            let selection = textView.selectedRange()
            let visible = textView.enclosingScrollView?.contentView.bounds.origin
            storage.setAttributedString(NSAttributedString(string: text, attributes: LyricsStyle.bodyAttributes))
            LyricsStyle.highlightLabels(in: storage, colors: colors)
            let length = (text as NSString).length
            textLength = length
            mappedGroups = nil
            textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
            if let visible {
                textView.enclosingScrollView?.contentView.scroll(to: visible)
            }
        }

        // MARK: Nối lời với trang

        /// Dựng lại bản đồ khối khi trang hoặc chữ đã đổi. Đang gõ dở thì chờ hợp nhất xong.
        func syncMap() {
            guard let textView, let parent, !parent.hasPendingText() else { return }
            let groups = parent.presentation.groups
            guard isDirty || mappedGroups != groups else { return }
            let typed = isDirty && mappedGroups != nil
            map = SlideTextMap(text: textView.string, presentation: parent.presentation)
            mappedGroups = groups
            isDirty = false
            textView.blockRange = shownSlideID.flatMap { map.block(for: $0) }.map(Self.range)
            // Vừa gõ xong: trang mới của khối đang gõ thành trang được chọn. Sửa từ lưới thì giữ trang lưới đã chọn.
            if typed, textView.window?.firstResponder === textView { selectSlideAtCursor() }
        }

        /// Tô khối của trang đang chọn; trang đổi từ lưới thì cuộn tới khối.
        func showSelection(scrolls: Bool) {
            guard let textView, let parent, parent.selectedSlideID != shownSlideID else { return }
            shownSlideID = parent.selectedSlideID
            textView.blockRange = shownSlideID.flatMap { map.block(for: $0) }.map(Self.range)
            if scrolls { scrollToSelection() }
        }

        func scrollToSelection() {
            guard let textView, let range = textView.blockRange else { return }
            textView.scrollRangeToVisible(range)
        }

        /// Con trỏ sang khối khác: chọn trang của khối. Không cuộn cột lời, con trỏ đang ở đó.
        private func selectSlideAtCursor() {
            guard let textView, let parent,
                let block = map.block(at: textView.selectedRange().location), let slideID = block.slideID,
                slideID != shownSlideID
            else { return }
            shownSlideID = slideID
            textView.blockRange = Self.range(block)
            // Ngoài lượt cập nhật giao diện: đổi trang chọn làm dựng lại các cột.
            DispatchQueue.main.async { parent.onSelectSlide(slideID) }
        }

        private static func range(_ block: SlideTextMap.Block) -> NSRange {
            NSRange(location: block.range.lowerBound, length: block.range.count)
        }

        /// Đưa con trỏ vào cuối cột lời. Cột vừa dựng chưa nằm trong cửa sổ nên chờ lượt sau.
        func focusAtEnd() {
            DispatchQueue.main.async { [weak self] in
                guard let textView = self?.textView else { return }
                textView.window?.makeFirstResponder(textView)
                textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
            }
        }

        // MARK: NSTextViewDelegate

        func textDidChange(_ notification: Notification) {
            guard !isLoading, let textView else { return }
            LyricsStyle.highlightLabels(in: storage, colors: parent?.labelColors ?? [:])
            isDirty = true
            // Nền khối giãn theo chữ vừa gõ, tới khi bản đồ dựng lại.
            let length = storage.length
            if var range = textView.blockRange, textView.selectedRange().location > range.location {
                range.length = max(0, range.length + length - textLength)
                textView.blockRange = range
            }
            textLength = length
            parent?.onChange(textView.string)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isLoading, let textView, textView.window?.firstResponder === textView else { return }
            syncMap()
            if !isDirty { selectSlideAtCursor() }
        }

        func textDidEndEditing(_ notification: Notification) {
            parent?.onEndEditing()
        }
    }
}

/// Ô chữ của cột lời, tô nền khối lời ứng với trang đang chọn suốt bề ngang cột.
private final class LyricsNSTextView: NSTextView {
    var blockRange: NSRange? {
        didSet {
            if blockRange != oldValue { needsDisplay = true }
        }
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let blockRange, let layoutManager, let textContainer,
            let range = blockRange.intersection(NSRange(location: 0, length: (string as NSString).length)),
            range.length > 0
        else { return }
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let text = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        let band = NSRect(
            x: bounds.minX, y: text.minY + textContainerOrigin.y, width: bounds.width, height: text.height)
        NSColor(Palette.accentSoft).setFill()
        band.intersection(rect).fill(using: .sourceOver)
    }
}

/// Kiểu chữ của ô soạn lời và ô Soạn nhanh.
@MainActor private enum LyricsStyle {
    static let size: CGFloat = 15
    static let bodyFont = NSFont.systemFont(ofSize: size)
    static let labelFont = NSFont.monospacedSystemFont(ofSize: size - 1, weight: .semibold)
    static let titleFont = NSFont.systemFont(ofSize: size, weight: .semibold)

    static var bodyAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.45
        return [.font: bodyFont, .foregroundColor: NSColor(Palette.text), .paragraphStyle: paragraph]
    }

    /// Tô dòng nhãn "[...]" bằng màu đoạn (nhãn chưa có đoạn thì chữ phụ), dòng tiêu đề "# ..." đậm với dấu `#` mờ,
    /// các dòng khác về kiểu thân.
    static func highlightLabels(in storage: NSTextStorage, colors: [String: NSColor]) {
        let string = storage.string as NSString
        storage.beginEditing()
        storage.addAttributes(bodyAttributes, range: NSRange(location: 0, length: string.length))
        let whole = NSRange(location: 0, length: string.length)
        string.enumerateSubstrings(in: whole, options: .byLines) { line, range, _, _ in
            guard let line else { return }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                storage.addAttributes([.font: titleFont], range: range)
                let marks = (line as NSString).range(of: "^\\s*#+", options: .regularExpression)
                if marks.location != NSNotFound {
                    let markRange = NSRange(location: range.location + marks.location, length: marks.length)
                    storage.addAttributes([.foregroundColor: NSColor(Palette.text3)], range: markRange)
                }
                return
            }
            guard trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count > 2 else { return }
            let name = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            let color = colors[name] ?? NSColor(Palette.text3)
            storage.addAttributes([.font: labelFont, .foregroundColor: color], range: range)
        }
        storage.endEditing()
    }
}
