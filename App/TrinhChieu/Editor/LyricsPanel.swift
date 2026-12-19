import AppKit
import CoreModel
import Importers
import SwiftUI

/// Ô soạn dạng văn bản dưới khung vẽ (mẫu `design/editor.html`, `.lyrics`): lời bài hát, hoặc ô Soạn nhanh của bộ
/// Nội dung (T1.26 mục 4.2b: dòng `#` là tiêu đề trang). Dừng gõ 400 ms thì chữ được hợp nhất vào bộ trình chiếu
/// (một bước hoàn tác); sửa ở nơi khác thì ô tự cập nhật. "Phóng to ô soạn" (`⌥⌘T`) đưa ô sang trái cột giữa.
struct LyricsPanel: View {
    let presentation: Presentation
    @Binding var isOpen: Bool
    @Binding var isWide: Bool
    @Environment(AppEnvironment.self) private var environment

    private var isContent: Bool { presentation.kind != .song }

    var body: some View {
        VStack(spacing: 0) {
            header
            if isOpen || isWide {
                Hairline()
                if isWide {
                    VStack(spacing: 0) {
                        textView.frame(maxWidth: .infinity, maxHeight: .infinity)
                        Hairline()
                        help(wide: true)
                    }
                } else {
                    HStack(spacing: 0) {
                        textView.frame(maxWidth: .infinity)
                        Hairline(vertical: true)
                        help(wide: false).frame(width: 220, alignment: .topLeading)
                    }
                    .frame(height: 196)
                }
            }
        }
        .background(Palette.bgPanel)
        .overlay(alignment: isWide ? .trailing : .top) { Hairline(vertical: isWide) }
    }

    private var textView: some View {
        LyricsTextView(
            text: environment.editingLyricsText,
            revision: environment.presentationEditing.lyricsRevision,
            focusRequest: environment.presentationEditing.lyricsFocusRequest,
            labelColors: labelColors,
            fontSize: isWide ? 15 : 13,
            accessibilityLabel: isContent ? "Soạn nhanh dạng văn bản" : String(localized: "Lyrics as text"),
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
                Text(verbatim: "Soạn nhanh").font(Typography.controlStrong).foregroundStyle(Palette.text)
            } else {
                Text("Lyrics").font(Typography.controlStrong).foregroundStyle(Palette.text)
            }
            Text("Edit here or on the canvas; both stay in sync")
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
                .layoutPriority(-1)
            Spacer(minLength: 8)
            if isContent {
                ComposeContentOpenButton(presentationID: presentation.id) {
                    Label {
                        Text(verbatim: "Trình bày bằng AI…")
                    } icon: {
                        Image(systemName: "text.badge.star")
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text(verbatim: "Dán chữ thô, AI chia trang, đặt tiêu đề"))
            } else {
                ComposeAssistantOpenButton(presentationID: presentation.id) {
                    Label {
                        Text(verbatim: "Dán lời…")
                    } icon: {
                        Image(systemName: "doc.on.clipboard")
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text(verbatim: "Dán lời, AI sắp song ngữ"))
            }
            IconButton(
                systemImage: "rectangle.split.2x1",
                label: isWide ? "Thu nhỏ ô soạn" : "Phóng to ô soạn", shortcutHint: "⌥⌘T", isOn: isWide, small: true
            ) {
                isWide.toggle()
            }
            .keyboardShortcut("t", modifiers: [.option, .command])
            if !isContent {
                Button {
                    environment.splitSlidesByTheme()
                } label: {
                    Label("Split slides by theme", systemImage: "rectangle.split.1x2")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Split long slides by the theme's line count"))
            }
            if !isWide {
                IconButton(
                    systemImage: isOpen ? "chevron.down" : "chevron.up",
                    label: isOpen ? "Collapse lyrics" : "Expand lyrics", small: true
                ) {
                    isOpen.toggle()
                }
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(height: 40)
    }

    @ViewBuilder private func help(wide: Bool) -> some View {
        let lines: [Text] =
            isContent
            ? [
                Text(verbatim: "Một dòng trống tách hai trang. Dòng bắt đầu bằng # là tiêu đề trang."),
                Text(verbatim: "[Tên đoạn] mở một đoạn mới (không bắt buộc)."),
                Text(verbatim: "Dừng gõ 0,4 giây là trang cập nhật; trang ảnh, video giữ nguyên; ⌘Z hoàn tác."),
            ]
            : [
                Text("[Verse 1], [Chorus], [Bridge], [Ending] start a new section."),
                Text("One blank line separates two slides."),
                Text("Stop typing for 0.4 s and the slides update; ⌘Z undoes the whole sync."),
            ]
        Group {
            if wide {
                HStack(alignment: .top, spacing: 20) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in line }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in line }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .font(Typography.caption)
        .foregroundStyle(Palette.text3)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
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

/// `NSTextView` chữ thường cho lời bài hát: nhãn "[...]" tô màu đoạn, không tự sửa chính tả, không hoàn tác riêng
/// (`⌘Z` của trình soạn hoàn tác cả lần hợp nhất).
private struct LyricsTextView: NSViewRepresentable {
    let text: String
    let revision: Int
    let focusRequest: Int
    let labelColors: [String: NSColor]
    let fontSize: CGFloat
    let accessibilityLabel: String
    let onChange: (String) -> Void
    let onEndEditing: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = true
        scroll.backgroundColor = NSColor(Palette.bgStage)
        scroll.borderType = .noBorder
        guard let textView = scroll.documentView as? NSTextView else { return scroll }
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
        textView.textContainerInset = NSSize(width: 16, height: 12)
        textView.font = LyricsStyle.bodyFont(fontSize)
        textView.textColor = NSColor(Palette.text)
        textView.delegate = context.coordinator
        textView.setAccessibilityLabel(accessibilityLabel)
        context.coordinator.textView = textView
        context.coordinator.parent = self
        context.coordinator.fontSize = fontSize
        context.coordinator.load(text, colors: labelColors)
        context.coordinator.revision = revision
        context.coordinator.focusRequest = focusRequest
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let textView = coordinator.textView else { return }
        if coordinator.fontSize != fontSize {
            // Phóng to, thu nhỏ ô soạn: đổi cỡ chữ, giữ nguyên chữ và con trỏ.
            coordinator.fontSize = fontSize
            coordinator.restyle()
        }
        let isFocused = textView.window?.firstResponder === textView
        if coordinator.revision != revision || (!isFocused && textView.string != text) {
            coordinator.revision = revision
            if textView.string != text {
                coordinator.load(text, colors: labelColors)
            }
        }
        if coordinator.focusRequest != focusRequest {
            coordinator.focusRequest = focusRequest
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
                textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
            }
        }
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        weak var textView: NSTextView?
        var parent: LyricsTextView?
        var revision = 0
        var focusRequest = 0
        var fontSize: CGFloat = 13
        private var isLoading = false

        /// Thay toàn bộ chữ, giữ vị trí con trỏ (cắt cho vừa) và vị trí cuộn.
        func load(_ text: String, colors: [String: NSColor]) {
            guard let textView, let storage = textView.textStorage else { return }
            isLoading = true
            defer { isLoading = false }
            let selection = textView.selectedRange()
            let visible = textView.enclosingScrollView?.contentView.bounds.origin
            storage.setAttributedString(
                NSAttributedString(string: text, attributes: LyricsStyle.bodyAttributes(fontSize)))
            LyricsStyle.highlightLabels(in: storage, colors: colors, size: fontSize)
            let length = (text as NSString).length
            textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
            if let visible {
                textView.enclosingScrollView?.contentView.scroll(to: visible)
            }
        }

        /// Tô lại toàn bộ theo cỡ chữ hiện tại.
        func restyle() {
            guard let textView, let storage = textView.textStorage else { return }
            isLoading = true
            defer { isLoading = false }
            textView.font = LyricsStyle.bodyFont(fontSize)
            textView.typingAttributes = LyricsStyle.bodyAttributes(fontSize)
            LyricsStyle.highlightLabels(in: storage, colors: parent?.labelColors ?? [:], size: fontSize)
        }

        func textDidChange(_ notification: Notification) {
            guard !isLoading, let textView, let storage = textView.textStorage else { return }
            LyricsStyle.highlightLabels(in: storage, colors: parent?.labelColors ?? [:], size: fontSize)
            parent?.onChange(textView.string)
        }

        func textDidEndEditing(_ notification: Notification) {
            parent?.onEndEditing()
        }
    }
}

/// Kiểu chữ của ô soạn lời và ô Soạn nhanh.
@MainActor private enum LyricsStyle {
    static func bodyFont(_ size: CGFloat) -> NSFont { NSFont.systemFont(ofSize: size) }
    static func labelFont(_ size: CGFloat) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size - 1, weight: .semibold)
    }
    static func titleFont(_ size: CGFloat) -> NSFont { NSFont.systemFont(ofSize: size, weight: .semibold) }

    static func bodyAttributes(_ size: CGFloat) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = size > 13 ? 1.45 : 1.3
        return [.font: bodyFont(size), .foregroundColor: NSColor(Palette.text), .paragraphStyle: paragraph]
    }

    /// Tô dòng nhãn "[...]" bằng màu đoạn (nhãn chưa có đoạn thì chữ phụ), dòng tiêu đề "# ..." đậm với dấu `#` mờ,
    /// các dòng khác về kiểu thân.
    static func highlightLabels(in storage: NSTextStorage, colors: [String: NSColor], size: CGFloat) {
        let string = storage.string as NSString
        storage.beginEditing()
        storage.addAttributes(bodyAttributes(size), range: NSRange(location: 0, length: string.length))
        let whole = NSRange(location: 0, length: string.length)
        string.enumerateSubstrings(in: whole, options: .byLines) { line, range, _, _ in
            guard let line else { return }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                storage.addAttributes([.font: titleFont(size)], range: range)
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
            storage.addAttributes([.font: labelFont(size), .foregroundColor: color], range: range)
        }
        storage.endEditing()
    }
}
