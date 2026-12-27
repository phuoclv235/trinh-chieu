import AppKit
import ComposeAssistant
import CoreModel
import Importers
import SwiftUI

/// Cửa sổ Trợ lý soạn (TA.2 PR 3, mẫu đã duyệt `design/compose-assistant.html`): trái là lời gốc (hai ô Việt, Anh
/// hoặc một ô lẫn), phải là bản nháp các trang vẽ như màn LED. Bài hát chưa đổi cho tới khi bạn bấm Áp dụng.
struct ComposeAssistantWindow: View {
    static let windowID = "compose-assistant"

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        let model = environment.composeAssistant
        VStack(spacing: 0) {
            ComposeTopBar(model: model)
            switch model.tab {
            case .lyrics:
                HStack(spacing: 0) {
                    ComposeSourceColumn(model: model)
                        .frame(minWidth: 360, idealWidth: 560, maxWidth: 640)
                    Hairline(vertical: true)
                    ComposeDraftColumn(model: model)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxHeight: .infinity)
                ComposeFooter(model: model) {
                    dismissWindow(id: Self.windowID)
                }
            case .plan:
                HStack(spacing: 0) {
                    PlanSourceColumn(model: model.plan)
                        .frame(minWidth: 360, idealWidth: 560, maxWidth: 640)
                    Hairline(vertical: true)
                    PlanDraftColumn(model: model.plan)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxHeight: .infinity)
                PlanFooter(model: model.plan) {
                    dismissWindow(id: Self.windowID)
                }
            case .content:
                HStack(spacing: 0) {
                    ContentSourceColumn(model: model.content)
                        .frame(minWidth: 360, idealWidth: 560, maxWidth: 640)
                    Hairline(vertical: true)
                    ContentDraftColumn(model: model.content)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxHeight: .infinity)
                ContentFooter(model: model.content) {
                    dismissWindow(id: Self.windowID)
                }
            }
        }
        .frame(minWidth: 1100, minHeight: 640)
        .background(Palette.bgWindow)
        .onDisappear { model.windowDidClose() }
    }
}

// MARK: - Thanh trên

private struct ComposeTopBar: View {
    @Bindable var model: ComposeAssistantModel
    @Environment(AppEnvironment.self) private var environment

    private var tabBinding: Binding<ComposeAssistantModel.Tab> {
        Binding(
            get: { model.tab },
            set: { tab in
                if tab == .plan, model.tab != .plan { environment.preparePlanAssistant() }
                model.tab = tab
            })
    }

    /// Tab Nội dung chỉ có khi mở từ ô Soạn nhanh của một bộ Nội dung.
    private var tabOptions: [SegmentedChoice<ComposeAssistantModel.Tab>.Option] {
        var options: [SegmentedChoice<ComposeAssistantModel.Tab>.Option] = [
            .init(value: .lyrics, title: String(localized: "Lời bài hát")),
            .init(value: .plan, title: String(localized: "Chương trình")),
        ]
        if model.content.targetID != nil {
            options.append(.init(value: .content, title: String(localized: "Nội dung")))
        }
        return options
    }

    var body: some View {
        HStack(spacing: 12) {
            Text("Trợ lý soạn")
                .font(Typography.columnTitle)
                .foregroundStyle(Palette.text)
            SegmentedChoice(options: tabOptions, selection: tabBinding, accessibilityTitle: Text("Soạn gì"))
            Spacer(minLength: 12)
            if model.tab == .lyrics {
                titleField
            }
        }
        .padding(.horizontal, 16)
        .frame(height: Metrics.toolbarHeight)
        .background(Palette.bgPanel)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var titleField: some View {
        TextField(
            text: $model.title,
            prompt: Text("Tên bài hát (để trống thì lấy từ dòng “Tiêu đề:”)").foregroundStyle(
                Palette.text3)
        ) {
            Text("Tên bài hát")
        }
        .textFieldStyle(.plain)
        .font(Typography.body)
        .padding(.horizontal, 10)
        .frame(width: 320, height: Metrics.controlHeight)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .accessibilityLabel(Text("Tên bài hát"))
    }
}

// MARK: - Cột trái: lời gốc

private struct ComposeSourceColumn: View {
    let model: ComposeAssistantModel

    private var modeBinding: Binding<ComposeAssistantModel.SourceMode> {
        Binding(get: { model.mode }, set: { model.setMode($0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Lời gốc")
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                SegmentedChoice(
                    options: [
                        SegmentedChoice<ComposeAssistantModel.SourceMode>.Option(
                            value: .twoBoxes, title: String(localized: "Hai ô riêng")),
                        SegmentedChoice<ComposeAssistantModel.SourceMode>.Option(
                            value: .mixed, title: String(localized: "Một ô lẫn hai thứ tiếng")),
                    ],
                    selection: modeBinding, accessibilityTitle: Text("Cách dán"))
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            switch model.mode {
            case .twoBoxes:
                VStack(spacing: 12) {
                    SourceBox(
                        title: String(localized: "Tiếng Việt, lời chính"), text: model.vietnamese,
                        placeholder: String(
                            localized: """
                                Dán lời tiếng Việt vào đây. Hệ thống nhận ra Câu, Điệp khúc, Kết; \
                                không có nhãn thì chia theo khoảng trống giữa các đoạn.
                                """),
                        onChange: { model.setVietnamese($0) })
                    SourceBox(
                        title: String(localized: "Tiếng Anh, lời dịch"), text: model.english,
                        placeholder: String(
                            localized: "Dán lời tiếng Anh (không bắt buộc). Có lời dịch thì mỗi trang chiếu song ngữ."),
                        onChange: { model.setEnglish($0) })
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            case .mixed:
                SourceBox(
                    title: String(localized: "Lời Việt và Anh, dán chung"), text: model.mixed,
                    placeholder: String(
                        localized: """
                            Dán lời vào đây. Lời tiếng Anh ở cuối mỗi đoạn, hoặc sau một dòng chỉ có //, \
                            là lời dịch của đoạn đó.
                            """),
                    onChange: { model.setMixed($0) }
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.bgPanel)
    }
}

private struct SourceBox: View {
    let title: String
    let text: String
    let placeholder: String
    let onChange: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: title)
                    .font(Typography.caption.weight(.medium))
                    .foregroundStyle(Palette.text2)
                Spacer(minLength: 8)
                if !text.isEmpty {
                    Text(verbatim: UIText.s("%@ dòng", "\(Self.lineCount(text))"))
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text3)
                }
            }
            ComposeTextEditor(text: text, fontSize: 15, accessibilityLabel: title, onChange: onChange)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(verbatim: placeholder)
                            .font(.system(size: 15))
                            .foregroundStyle(Palette.text3)
                            .padding(.horizontal, 21)
                            .padding(.vertical, 12)
                            .allowsHitTesting(false)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
                .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
        }
        .frame(maxHeight: .infinity)
    }

    /// Số dòng có chữ (đếm theo byte để văn bản rất dài vẫn nhanh).
    static func lineCount(_ text: String) -> Int {
        var count = 0
        var hasText = false
        for byte in text.utf8 {
            if byte == 10 {
                if hasText { count += 1 }
                hasText = false
            } else if byte != 32, byte != 9, byte != 13 {
                hasText = true
            }
        }
        return hasText ? count + 1 : count
    }
}

// MARK: - Cột phải: bản nháp

private struct ComposeDraftColumn: View {
    let model: ComposeAssistantModel

    private var linesBinding: Binding<Int> {
        Binding(get: { model.linesPerPage }, set: { model.setLines($0) })
    }

    var body: some View {
        let options = model.options
        let groups = model.draft.pageGroups(options: options)
        VStack(alignment: .leading, spacing: 0) {
            header(groups: groups)
            notices(options: options)
            if model.draft.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(groups) { group in
                            DraftGroupView(
                                group: group, selected: model.selectedPage, dimmed: model.aiState == .running
                            ) { ref in
                                model.select(model.selectedPage == ref ? nil : ref)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 20)
                }
                // Lưới co giãn: thanh cuộn luôn giữ chỗ để khỏi vòng lặp bố cục (xem MediaPanel).
                .scrollIndicators(.visible)
                if model.selectedPage != nil {
                    PageEditor(model: model, groups: groups)
                }
            }
        }
        .background(Palette.bgStage)
    }

    private func header(groups: [LyricsDraftPageGroup]) -> some View {
        HStack(spacing: 12) {
            Text("Bản nháp")
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
            if !model.draft.isEmpty {
                Text(verbatim: summary(groups))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Text("Dòng mỗi trang")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                SegmentedChoice(
                    options: (1...4).map { SegmentedChoice<Int>.Option(value: $0, title: "\($0)") },
                    selection: linesBinding,
                    accessibilityTitle: Text("Dòng mỗi trang"))
            }
            aiButton
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var aiButton: some View {
        if model.aiState == .running {
            Button("Dừng") { model.stopAI() }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Dừng lời gọi AI; bản nháp đang hiện giữ nguyên"))
        } else {
            Button {
                model.arrangeWithAI()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "rectangle.split.2x1")
                        .accessibilityHidden(true)
                    Text("Sắp song ngữ bằng AI")
                    Text(verbatim: model.costLabel)
                        .font(Typography.numberSmall)
                        .foregroundStyle(Palette.text3)
                }
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(!model.canArrangeWithAI)
            .help(Text(verbatim: aiHelp))
        }
    }

    private var aiHelp: String {
        if !model.hasAIKey {
            return String(
                localized: "Chưa có khoá AI. Bạn thêm khoá Anthropic trong Cài đặt (dùng chung với phiên dịch).")
        }
        return
            String(
                localized: """
                    Gửi lời Việt và Anh cho AI (Claude Sonnet 5.5) để ngắt câu và ghép từng cặp. Kết quả vẫn là bản \
                    nháp. \
                    Lời bạn dán sẽ được gửi tới dịch vụ AI của Anthropic.
                    """)
    }

    private func summary(_ groups: [LyricsDraftPageGroup]) -> String {
        let pages = groups.reduce(0) { $0 + $1.pages.count }
        var parts = [UIText.s("%@ đoạn", "\(groups.count)"), "\(pages) trang"]
        if model.draft.isBilingual { parts.append(String(localized: "song ngữ")) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func notices(options: LyricsComposeOptions) -> some View {
        if model.timedOut {
            Notice(kind: .late, systemImage: "exclamationmark.triangle") {
                Text("Hệ thống chưa xử lý kịp văn bản này. Bạn thử dán từng phần.")
            }
        }
        switch model.aiState {
        case .running:
            Notice(kind: .ai, systemImage: "rectangle.split.2x1") {
                Text("AI đang đọc lời Việt và Anh để ngắt câu, ghép cặp. Thường mất 5 đến 10 giây.")
            } trailing: {
                ProgressView().progressViewStyle(.linear).frame(width: 120).tint(Palette.accent)
            }
        case .done(let changed):
            Notice(kind: .ai, systemImage: "checkmark") {
                Text(verbatim: UIText.s("AI đã sắp lại %@ trang", "\(changed)")).bold()
                    + Text(", không đổi chữ nào của lời. Bạn vẫn xem và sửa được từng trang.")
            } trailing: {
                Button {
                    model.revertToRules()
                } label: {
                    Label {
                        Text("Về bản theo luật")
                    } icon: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            }
        case .failed(let message, let isFree):
            Notice(kind: .late, systemImage: "exclamationmark.triangle") {
                // K21: không so chữ tiếng Việt (giao diện tiếng Anh thì sai); lỗi mất mạng tự nói không tốn tiền rồi.
                let free = isFree && message != BilingualArrangerError.offline.message
                Text(verbatim: free ? message + " " + String(localized: "Không tốn tiền cho lần này.") : message)
            } trailing: {
                Button("Thử lại") { model.arrangeWithAI() }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(!model.canArrangeWithAI)
            }
        case .idle:
            let review = model.draft.reviewCount(options: options)
            if model.separatedLanguages {
                Notice(kind: .late, systemImage: "exclamationmark.triangle") {
                    Text("Hệ thống đã tách lời Việt và Anh").bold()
                        + Text(
                            verbatim: String(localized: " theo dấu tiếng Việt.")
                                + (review > 0 ? UIText.s(" %@ trang cần xem lại.", "\(review)") : ""))
                }
            } else if review > 0 {
                Notice(kind: .late, systemImage: "exclamationmark.triangle") {
                    Text(verbatim: UIText.s("%@ trang cần xem lại.", "\(review)")).bold()
                        + Text(
                            verbatim: String(
                                localized:
                                    " Lời tiếng Anh ngắt khác chỗ hoặc dòng quá dài. Bạn sửa tay, hoặc để AI sắp lại.")
                        )
                }
            }
        }
        let issues = model.draft.issues.filter { $0.code != .pageOverBudget && $0.code != .translationMismatch }
        if !issues.isEmpty {
            IssueList(issues: issues)
        }
    }

    private var emptyState: some View {
        EmptyStateView(
            systemImage: "music.note",
            title: "Dán lời vào cột trái",
            message: """
                Hệ thống chia trang ngay khi bạn dán. Có cả lời tiếng Anh thì bấm “Sắp song ngữ bằng AI” \
                để ngắt câu và ghép từng cặp Việt, Anh.
                """
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Dòng báo nhỏ (`.notice`): biểu tượng, chữ, phần bên phải.
private struct Notice<Content: View, Trailing: View>: View {
    enum Kind {
        case late
        case ai
    }

    let kind: Kind
    let systemImage: String
    @ViewBuilder let content: () -> Content
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(kind == .late ? Palette.late : Palette.accent)
                .accessibilityHidden(true)
            content()
                .font(Typography.control)
                .foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }
}

extension Notice where Trailing == EmptyView {
    init(kind: Kind, systemImage: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(kind: kind, systemImage: systemImage, content: content, trailing: { EmptyView() })
    }
}

/// Những gì Hệ thống đã gỡ, đã ngắt (hợp âm, dấu lặp, đường dẫn, cắt bớt).
private struct IssueList: View {
    let issues: [ComposeIssue]
    @State private var expanded = false

    var body: some View {
        let shown = expanded ? issues : Array(issues.prefix(2))
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, issue in
                Text(verbatim: (issue.line.map { UIText.s("Dòng %@: ", "\($0)") } ?? "") + issue.message)
                    .font(Typography.caption)
                    .foregroundStyle(issue.severity == .warning ? Palette.text2 : Palette.text3)
                    .lineLimit(2)
            }
            if issues.count > 2 {
                Button {
                    expanded.toggle()
                } label: {
                    Text(
                        verbatim: expanded
                            ? String(localized: "Thu gọn") : UIText.s("Xem thêm %@ điều", "\(issues.count - 2)"))
                }
                .buttonStyle(.plain)
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }
}

private struct DraftGroupView: View {
    let group: LyricsDraftPageGroup
    let selected: LyricsDraft.PageRef?
    let dimmed: Bool
    let onSelect: (LyricsDraft.PageRef) -> Void

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(GroupColors.color(kind: group.label.kind, custom: nil))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(verbatim: group.name)
                    .font(Typography.caption.weight(.semibold))
                    .foregroundStyle(Palette.text2)
                Text(verbatim: "\(group.pages.count) trang")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                ForEach(group.pages) { page in
                    DraftPageView(page: page, isSelected: page.ref == selected, isDimmed: dimmed) {
                        onSelect(page.ref)
                    }
                }
            }
        }
    }
}

/// Một trang vẽ như màn LED: lời Việt đậm ở trên, lời Anh nhạt ở dưới, vạch đứt phần khuất 1/6 dưới.
private struct DraftPageView: View {
    let page: LyricsDraftPage
    let isSelected: Bool
    let isDimmed: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: action) { screen }
                .buttonStyle(.plain)
                .help(Text("Bấm để sửa trang này"))
                .accessibilityLabel(Text(verbatim: "Trang \(page.number): \(page.main)"))
            HStack(spacing: 6) {
                Text(verbatim: Self.twoDigits(page.number))
                    .font(Typography.numberSmall)
                    .foregroundStyle(Palette.text2)
                if let reason = page.reason {
                    Text(verbatim: reason)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.late)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(Text(verbatim: reason))
                }
                Spacer(minLength: 4)
                if page.aiChanged {
                    Text("AI đã sửa")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                }
            }
        }
    }

    private var screen: some View {
        Color.clear
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    let height = proxy.size.height
                    ZStack {
                        VStack(spacing: width * 0.024) {
                            Text(verbatim: page.main)
                                .font(.system(size: max(6, width * 0.056), weight: .semibold))
                                .foregroundStyle(Color.white)
                            if !page.translation.isEmpty {
                                Text(verbatim: page.translation)
                                    .font(.system(size: max(5, width * 0.041)))
                                    .foregroundStyle(Color.white.opacity(0.72))
                            }
                        }
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.4)
                        .padding(.horizontal, width * 0.06)
                        .frame(width: width, height: height)
                        Path { path in
                            let y = (height * 5 / 6).rounded() + 0.5
                            path.move(to: CGPoint(x: 0, y: y))
                            path.addLine(to: CGPoint(x: width, y: y))
                        }
                        .stroke(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                }
            }
            .background(Self.screenBackground)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(borderColor, lineWidth: isSelected ? 2 : (page.reason != nil ? 1.5 : 1))
            )
            .opacity(isDimmed ? 0.45 : 1)
            .contentShape(Rectangle())
    }

    static func twoDigits(_ number: Int) -> String {
        number < 10 ? "0\(number)" : "\(number)"
    }

    private var borderColor: Color {
        if isSelected { return Palette.accent }
        if page.reason != nil { return Palette.late }
        return Palette.line
    }

    /// Nền giả màn LED của mẫu (`.pg__screen`).
    private static var screenBackground: RadialGradient {
        RadialGradient(
            colors: [
                Color(red: 38.0 / 255, green: 48.0 / 255, blue: 74.0 / 255),
                Color(red: 17.0 / 255, green: 23.0 / 255, blue: 36.0 / 255),
                Color(red: 7.0 / 255, green: 9.0 / 255, blue: 13.0 / 255),
            ],
            center: UnitPoint(x: 0.3, y: 0.2), startRadius: 0, endRadius: 320)
    }
}

/// Ô sửa một trang: hai ô chữ Việt và Anh cạnh nhau, ngay dưới lưới.
private struct PageEditor: View {
    let model: ComposeAssistantModel
    let groups: [LyricsDraftPageGroup]

    var body: some View {
        let ref = model.selectedPage
        let page = groups.lazy.flatMap(\.pages).first { $0.ref == ref }
        let groupName = groups.first { $0.section == ref?.section }?.name ?? ""
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(verbatim: "Trang \(DraftPageView.twoDigits(page?.number ?? 0)) · \(groupName)")
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                Button("Tách trang") { model.splitSelectedPage() }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                Button("Gộp với trang sau") { model.mergeSelectedPage() }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                    .disabled(ref.map { !model.draft.canMergeWithNext($0) } ?? true)
                Button("Xong") { model.select(nil) }
                    .buttonStyle(ControlButtonStyle(small: true))
            }
            HStack(spacing: 12) {
                editorField(title: String(localized: "Tiếng Việt"), text: model.editMain) { model.editMain = $0 }
                editorField(title: String(localized: "Tiếng Anh"), text: model.editTranslation) {
                    model.editTranslation = $0
                }
            }
            .frame(height: 110)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(Palette.bgPanel)
        .overlay(alignment: .top) { Hairline() }
    }

    private func editorField(title: String, text: String, onChange: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title)
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
            ComposeTextEditor(text: text, fontSize: 15, accessibilityLabel: title, onChange: onChange)
                .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
                .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
        }
    }
}

// MARK: - Chân cửa sổ

private struct ComposeFooter: View {
    @Bindable var model: ComposeAssistantModel
    let close: () -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let onAir = environment.composeTargetIsOnAir
        let missing = environment.composeTargetIsMissing
        let blocked = model.draft.isEmpty || model.aiState == .running || model.isComposing || model.timedOut
        HStack(spacing: 12) {
            orderView
            Spacer(minLength: 12)
            if onAir {
                Text("Bài này đang lên màn. Bạn áp dụng sau khi rời bài, hoặc lưu thành bài mới.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.late)
                    .lineLimit(2)
                Button("Lưu thành bài mới") {
                    if environment.saveComposeAsNewSong() { close() }
                }
                .buttonStyle(ControlButtonStyle())
                .disabled(blocked)
            } else if missing {
                Text("Bài này không còn trong thư viện. Bạn lưu thành bài mới.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.late)
                    .lineLimit(2)
                Button("Lưu thành bài mới") {
                    if environment.saveComposeAsNewSong() { close() }
                }
                .buttonStyle(ControlButtonStyle())
                .disabled(blocked)
            } else {
                Text("Bài hát chưa đổi cho tới khi bạn bấm Áp dụng.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Button("Huỷ") { close() }
                .buttonStyle(ControlButtonStyle())
                .keyboardShortcut(.cancelAction)
            Button {
                if environment.applyComposeAssistant() { close() }
            } label: {
                HStack(spacing: 6) {
                    Text("Áp dụng")
                    KeyCap(keys: "⌘↩", bare: true)
                }
            }
            .buttonStyle(ControlButtonStyle(kind: .primary))
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(blocked || onAir || missing)
        }
        .padding(.horizontal, 20)
        .frame(height: 56)
        .background(Palette.bgPanel)
        .overlay(alignment: .top) { Hairline() }
    }

    private var orderView: some View {
        let hasSuggestion = model.draft.suggestedOrder != nil
        let names = model.draft.orderNames(suggested: hasSuggestion && model.useSuggestedOrder)
        return HStack(spacing: 6) {
            Text("Thứ tự hát")
                .font(Typography.control)
                .foregroundStyle(Palette.text2)
            ForEach(Array(names.prefix(12).enumerated()), id: \.offset) { _, name in
                Text(verbatim: name)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.line, lineWidth: 1))
            }
            if names.count > 12 {
                Text(verbatim: "…").foregroundStyle(Palette.text3)
            }
            if hasSuggestion {
                Toggle(isOn: $model.useSuggestedOrder) {
                    Text("Dùng thứ tự hát gợi ý")
                }
                .toggleStyle(.checkbox)
                .font(Typography.caption)
                .help(Text("Thứ tự hát đề nghị, sửa được sau trong Soạn thảo"))
            }
        }
        .lineLimit(1)
        .layoutPriority(-1)
    }
}

// MARK: - Ô chữ

/// `NSTextView` chữ thường cho lời bài hát: không tự sửa chính tả, không đổi dấu ngoặc kép, gạch nối.
private struct ComposeTextEditor: NSViewRepresentable {
    let text: String
    let fontSize: CGFloat
    let accessibilityLabel: String
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = true
        scroll.backgroundColor = NSColor(Palette.bgStage)
        scroll.borderType = .noBorder
        context.coordinator.onChange = onChange
        guard let textView = scroll.documentView as? NSTextView else { return scroll }
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.drawsBackground = true
        textView.backgroundColor = NSColor(Palette.bgStage)
        textView.insertionPointColor = NSColor(Palette.accent)
        textView.textContainerInset = NSSize(width: 16, height: 12)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.35
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: NSColor(Palette.text),
            .paragraphStyle: paragraph,
        ]
        textView.typingAttributes = attributes
        textView.defaultParagraphStyle = paragraph
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.textColor = NSColor(Palette.text)
        textView.string = text
        textView.textStorage?.setAttributes(
            attributes, range: NSRange(location: 0, length: (text as NSString).length))
        textView.delegate = context.coordinator
        textView.setAccessibilityLabel(accessibilityLabel)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.onChange = onChange
        guard let textView = scroll.documentView as? NSTextView, textView.string != text else { return }
        let selection = textView.selectedRange()
        textView.string = text
        textView.textStorage?.setAttributes(
            textView.typingAttributes, range: NSRange(location: 0, length: (text as NSString).length))
        let length = (text as NSString).length
        textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: ((String) -> Void)?

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            onChange?(textView.string)
        }
    }
}

// MARK: - Tab Chương trình

private struct PlanSourceColumn: View {
    let model: PlanAssistantModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Văn bản chương trình")
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 16)
                .padding(.top, 12)
            SourceBox(
                title: String(localized: "Dán tin nhắn hoặc văn bản chương trình"), text: model.text,
                placeholder: String(
                    localized: """
                        Dán chương trình vào đây: giờ, tên mục, thánh ca số mấy, Kinh Thánh đoạn nào, \
                        người phụ trách. Mỗi mục một dòng.
                        """),
                onChange: { model.setText($0) }
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.bgPanel)
    }
}

private struct PlanDraftColumn: View {
    let model: PlanAssistantModel

    var body: some View {
        let rows = model.draft.rows
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("Bản nháp")
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
                if !rows.isEmpty {
                    Text(verbatim: summary)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if model.isPreparing {
                    Text("Đang đọc thư viện…")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            if model.timedOut {
                Notice(kind: .late, systemImage: "exclamationmark.triangle") {
                    Text("Hệ thống chưa xử lý kịp văn bản này. Bạn thử dán từng phần.")
                }
            }
            if rows.isEmpty {
                EmptyStateView(
                    systemImage: "list.bullet.rectangle",
                    title: "Dán chương trình vào cột trái",
                    message: """
                        Hệ thống dựng từng mục, nối thánh ca với thư viện và địa chỉ câu Kinh Thánh. \
                        Mục chưa khớp được đánh dấu, không bị bỏ.
                        """
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(rows) { row in
                            PlanRowView(row: row, isOpen: model.openRowID == row.id) {
                                model.openRowID = model.openRowID == row.id ? nil : row.id
                            } choose: { songID in
                                model.choose(songID, forRow: row.id)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                }
            }
        }
        .background(Palette.bgStage)
    }

    private var summary: String {
        let stats = model.draft.stats
        return
            UIText.s(
                "%@ mục · %@ đã khớp · %@ chưa chắc · %@ chưa khớp", "\(stats.rows)", "\(stats.matched)",
                "\(stats.uncertain)", "\(stats.unmatched)")
    }
}

/// Một mục của bản nháp chương trình (`.pi`): giờ, biểu tượng, tên và chi tiết, chấm trạng thái.
private struct PlanRowView: View {
    let row: PlanDraft.Row
    let isOpen: Bool
    let toggle: () -> Void
    let choose: (UUID) -> Void

    var body: some View {
        if case .header(let title) = row.content, row.time == nil, row.person == nil {
            Text(verbatim: title)
                .font(Typography.caption.weight(.semibold))
                .foregroundStyle(Palette.text2)
                .padding(.top, 12)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    Text(verbatim: row.time ?? "")
                        .font(Typography.number)
                        .foregroundStyle(Palette.text2)
                        .frame(width: 44, alignment: .leading)
                    Image(systemName: icon)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.text2)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: title)
                            .font(Typography.body.weight(.medium))
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                        Text(verbatim: detail)
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text3)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    status
                }
                if isOpen, case .song(_, _, _, let candidates) = row.content {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(candidates, id: \.entry.id) { candidate in
                            Button {
                                choose(candidate.entry.id)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(verbatim: candidate.entry.title)
                                        .foregroundStyle(Palette.text)
                                    Spacer(minLength: 8)
                                    Text(verbatim: Self.songDetail(candidate.entry))
                                        .foregroundStyle(Palette.text3)
                                }
                                .font(Typography.control)
                                .padding(.horizontal, 8)
                                .frame(height: 30)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            toggle()
                        } label: {
                            Text("Để trống, chọn sau")
                                .font(Typography.control)
                                .foregroundStyle(Palette.text2)
                                .padding(.horizontal, 8)
                                .frame(height: 30)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading, 74)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgPanel))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isOpen ? Palette.late : Palette.line, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                if row.status == .uncertain { toggle() }
            }
            .help(Text(verbatim: row.status == .uncertain ? "Bấm để chọn bài" : row.sourceText))
        }
    }

    private var icon: String {
        switch row.content {
        case .header: "text.alignleft"
        case .song: "music.note"
        case .scripture: "book"
        case .note: "note.text"
        }
    }

    private var title: String {
        switch row.content {
        case .header(let title): title
        case .song(let query, _, let match, _): match?.title ?? query
        case .scripture(let text, let reference): reference?.canonical ?? text
        case .note(let text): text
        }
    }

    private var detail: String {
        var parts: [String] = []
        switch row.content {
        case .header: parts.append(String(localized: "Tiêu đề phần"))
        case .song(let query, _, let match, let candidates):
            switch row.status {
            case .matched:
                parts.append("“\(query)” → " + (match.map(Self.songDetail) ?? String(localized: "bài trong thư viện")))
            case .uncertain: parts.append(UIText.s("“%@” khớp %@ bài, bấm để chọn", "\(query)", "\(candidates.count)"))
            default: parts.append(String(localized: "Không thấy trong thư viện"))
            }
        case .scripture(let text, _):
            parts.append(
                row.status == .matched
                    ? UIText.s("“%@” → Kinh Thánh", "\(text)") : UIText.s("Chưa nhận ra địa chỉ “%@”", "\(text)"))
        case .note: parts.append(String(localized: "Ghi chú"))
        }
        if let person = row.person, !person.isEmpty { parts.append(person) }
        return parts.joined(separator: " · ")
    }

    static func songDetail(_ entry: SongCatalog.Entry) -> String {
        let hymnal = entry.hymnal ?? String(localized: "Thư viện")
        guard let number = entry.number, !number.isEmpty else { return hymnal }
        return UIText.s("%@ · số %@", "\(hymnal)", "\(number)")
    }

    @ViewBuilder private var status: some View {
        HStack(spacing: 6) {
            switch row.status {
            case .matched:
                Circle().fill(Palette.ok).frame(width: 8, height: 8)
                Text("Đã khớp")
            case .uncertain:
                Circle().fill(Palette.late).frame(width: 8, height: 8)
                Text("Chưa chắc")
            case .unmatched:
                Circle().strokeBorder(Palette.text3, lineWidth: 1.5).frame(width: 8, height: 8)
                Text("Chưa khớp")
            case .plain:
                Text("Ghi chú")
            }
        }
        .font(Typography.caption)
        .foregroundStyle(Palette.text2)
    }
}

private struct PlanFooter: View {
    let model: PlanAssistantModel
    let close: () -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let blocked = model.draft.rows.isEmpty || model.isComposing || model.isPreparing || model.timedOut
        HStack(spacing: 12) {
            Text(
                verbatim: String(
                    localized:
                        "Hệ thống chỉ tạo bản nháp. Chương trình của bạn chưa đổi cho tới khi bạn bấm Tạo hoặc Chèn.")
            )
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
            .lineLimit(1)
            .truncationMode(.tail)
            Spacer(minLength: 12)
            Button("Huỷ") { close() }
                .buttonStyle(ControlButtonStyle())
                .keyboardShortcut(.cancelAction)
            Button("Chèn vào chương trình đang mở") {
                if environment.insertComposeAssistantIntoPlan() { close() }
            }
            .buttonStyle(ControlButtonStyle())
            .disabled(blocked || !environment.canInsertIntoOpenPlan)
            Button("Tạo chương trình mới") {
                if environment.createPlanFromComposeAssistant() { close() }
            }
            .buttonStyle(ControlButtonStyle(kind: .primary))
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(blocked)
        }
        .padding(.horizontal, 20)
        .frame(height: 56)
        .background(Palette.bgPanel)
        .overlay(alignment: .top) { Hairline() }
    }
}

// MARK: - Tab Nội dung

private struct ContentSourceColumn: View {
    let model: ContentAssistantModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Chữ thô")
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 16)
                .padding(.top, 12)
            SourceBox(
                title: String(localized: "Dán thông báo, dàn ý bài giảng hoặc bài trình bày"), text: model.text,
                placeholder: String(
                    localized: "Dán chữ vào đây. Một dòng trống tách hai trang; dòng bắt đầu bằng # là tiêu đề trang."),
                onChange: { model.setText($0) }
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.bgPanel)
    }
}

private struct ContentDraftColumn: View {
    let model: ContentAssistantModel

    var body: some View {
        let sections = model.draft.sections
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("Bản nháp")
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
                if model.draft.pageCount > 0 {
                    Text(verbatim: "\(model.draft.pageCount) trang")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                }
                Spacer(minLength: 8)
                aiButton
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            notices
            if model.draft.pageCount == 0 {
                EmptyStateView(
                    systemImage: "text.alignleft",
                    title: "Dán chữ vào cột trái",
                    message: """
                        Hệ thống chia trang ngay khi bạn dán. Bấm “Trình bày bằng AI” để AI đặt tiêu đề, gom ý, \
                        rút gọn câu; tên người, giờ, ngày, câu Kinh Thánh giữ nguyên.
                        """
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                            if let name = section.name {
                                Text(verbatim: name)
                                    .font(Typography.caption)
                                    .foregroundStyle(Palette.text2)
                            }
                            ForEach(Array(section.pages.enumerated()), id: \.offset) { _, page in
                                ContentPageCard(page: page)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                }
            }
        }
        .background(Palette.bgStage)
    }

    private var aiButton: some View {
        Button {
            model.arrangeWithAI()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "text.badge.star")
                Text("Trình bày bằng AI")
                Text(verbatim: model.costLabel).foregroundStyle(Palette.text3)
            }
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .disabled(!model.canArrangeWithAI)
        .help(
            Text(
                verbatim: model.hasAIKey
                    ? String(localized: "AI chia trang, đặt tiêu đề")
                    : String(localized: "Chưa có khoá AI trong Cài đặt")))
    }

    @ViewBuilder private var notices: some View {
        if model.timedOut {
            Notice(kind: .late, systemImage: "exclamationmark.triangle") {
                Text("Hệ thống chưa xử lý kịp chữ này. Bạn thử dán từng phần.")
            }
        }
        switch model.aiState {
        case .running:
            Notice(kind: .ai, systemImage: "text.badge.star") {
                Text("AI đang đọc và chia trang. Thường mất 5 đến 10 giây.")
            } trailing: {
                Button("Dừng") { model.stopAI() }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            }
        case .done:
            Notice(kind: .ai, systemImage: "checkmark") {
                Text("AI đã trình bày lại").bold()
                    + Text(", giữ nguyên mọi con số. Bạn vẫn xem lại trước khi Áp dụng.")
            } trailing: {
                Button {
                    model.revertToRules()
                } label: {
                    Label {
                        Text("Về bản theo luật")
                    } icon: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            }
        case .failed(let message, let isFree):
            Notice(kind: .late, systemImage: "exclamationmark.triangle") {
                // K21: không so chữ tiếng Việt (giao diện tiếng Anh thì sai); lỗi mất mạng tự nói không tốn tiền rồi.
                let free = isFree && message != BilingualArrangerError.offline.message
                Text(verbatim: free ? message + " " + String(localized: "Không tốn tiền cho lần này.") : message)
            } trailing: {
                Button("Thử lại") { model.arrangeWithAI() }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(!model.canArrangeWithAI)
            }
        case .idle:
            EmptyView()
        }
        // K3: câu báo của bộ làm sạch (đoạn, bài quá dài bị cắt) hiện như ở tab Lời bài hát.
        if !model.draft.issues.isEmpty {
            IssueList(issues: model.draft.issues)
                .padding(.horizontal, 20)
                .padding(.bottom, 6)
        }
    }
}

/// Một trang của bản nháp: tiêu đề đậm, các dòng thân.
private struct ContentPageCard: View {
    let page: ContentText.Page

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(page.title.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line).font(Typography.bodyStrong).foregroundStyle(Palette.text)
            }
            ForEach(Array(page.body.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line).font(Typography.body).foregroundStyle(Palette.text2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
    }
}

private struct ContentFooter: View {
    let model: ContentAssistantModel
    let close: () -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let onAir = environment.contentTargetIsOnAir
        let missing = environment.contentTargetIsMissing
        let blocked = model.draft.pageCount == 0 || model.aiState == .running || model.isComposing || model.timedOut
        HStack(spacing: 12) {
            Text(
                verbatim: onAir
                    ? String(
                        localized: "Bộ này đang lên màn. Bạn áp dụng sau khi rời bộ, hoặc bật Live trong Soạn thảo.")
                    : missing
                        ? String(localized: "Bộ này không còn trong thư viện.")
                        : String(
                            localized:
                                "Bộ trình chiếu chưa đổi cho tới khi bạn bấm Áp dụng. Trang ảnh, video giữ nguyên.")
            )
            .font(Typography.caption)
            .foregroundStyle(onAir || missing ? Palette.late : Palette.text3)
            .lineLimit(2)
            Spacer(minLength: 12)
            Button("Huỷ") { close() }
                .buttonStyle(ControlButtonStyle())
                .keyboardShortcut(.cancelAction)
            Button {
                if environment.applyContentAssistant() { close() }
            } label: {
                HStack(spacing: 6) {
                    Text("Áp dụng")
                    KeyCap(keys: "⌘↩", bare: true)
                }
            }
            .buttonStyle(ControlButtonStyle(kind: .primary))
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(blocked || onAir || missing)
        }
        .padding(.horizontal, 20)
        .frame(height: 56)
        .background(Palette.bgPanel)
        .overlay(alignment: .top) { Hairline() }
    }
}
