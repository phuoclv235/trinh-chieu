import CoreModel
import SwiftUI
import UniformTypeIdentifiers

/// Cửa sổ Soạn thảo hai chế độ (T1.32, Phuoc chọn 2026-12-30), mỗi khung một khay bo góc cách nhau khe đen như màn Trực
/// tiếp (mẫu `design/editor-lean.html`, Phuoc duyệt 2026-12-31). Lời: Thư viện, cột lời,
/// dòng Thứ tự hát trên lưới mọi trang. Thiết kế: cột Trang, khung vẽ, Thuộc tính. Kéo tệp vào cửa sổ để nhập.
struct EditorWorkspace: View {
    @Environment(AppEnvironment.self) private var environment
    /// "Phóng to ô soạn" của bản cũ: chỉ đọc một lần để chuyển sang chế độ Lời.
    @SceneStorage("editor.quickWide") private var quickWide = false
    /// Bề rộng khung Thư viện, cột lời, cột Trang đã kéo (0 là mặc định).
    @AppStorage(EditorLibraryPane.widthKey) private var libraryWidth: Double = 0
    @AppStorage(EditorLayoutState.lyricsWidthKey) private var lyricsWidth: Double = 0
    @AppStorage(EditorLayoutState.pageColumnWidthKey) private var pageColumnWidth: Double = 0
    /// Cột đang kéo và bề rộng tạm, chưa lưu; bề rộng lúc bắt đầu kéo.
    @State private var drag: (column: Column, width: CGFloat)?
    @State private var dragBase: CGFloat = 0
    @State private var isDropTargeted = false

    private enum Column { case library, lyrics, pages }

    var body: some View {
        @Bindable var editing = environment.presentationEditing
        Group {
            if let presentation = environment.editingPresentation {
                VStack(spacing: 0) {
                    DraftBar()
                    GeometryReader { window in
                        columns(presentation, windowWidth: window.size.width)
                    }
                }
            } else {
                GeometryReader { window in
                    HStack(spacing: 0) {
                        if environment.presentationEditing.layout.isLibraryOpen(nil) {
                            libraryColumn(windowWidth: window.size.width)
                        }
                        EditorStart()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .liveTray()
                    }
                    .padding([.horizontal, .bottom], LiveTray.gap)
                }
            }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                    .strokeBorder(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .environment(\.choiceIndicator, .underline)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            Task { await environment.importIntoEditor(files) }
            return true
        } isTargeted: {
            isDropTargeted = $0
        }
        .sheet(item: $editing.importReport) { report in
            ImportReportSheet(report: report)
        }
        .onAppear {
            let layout = environment.presentationEditing.layout
            if quickWide {
                layout.adoptQuickWide()
                quickWide = false
            }
            environment.openEditor(environment.editingPresentationID)
            layout.didEnter(presentation: environment.editingPresentation)
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: { width in
            let layout = environment.presentationEditing.layout
            let isNarrow = width < EditorLibraryPane.drawerBelow
            if layout.isNarrow != isNarrow { layout.isNarrow = isNarrow }
        }
        .onChange(of: environment.editingPresentationID) { _, id in
            environment.openEditor(id)
            environment.presentationEditing.layout.didOpen(id)
        }
        .onDisappear { environment.flushLyrics() }
    }

    /// Các cột theo chế độ. Khung Thư viện (T1.26 cách A) là cột riêng bên trái; cửa sổ dưới 1400 thì thành ngăn trượt
    /// đè lên cột bên cạnh, chọn xong tự đóng.
    @ViewBuilder private func columns(_ presentation: Presentation, windowWidth: CGFloat) -> some View {
        let layout = environment.presentationEditing.layout
        let mode = layout.mode(for: presentation)
        let isDrawer = windowWidth < EditorLibraryPane.drawerBelow
        let libraryOpen = layout.isLibraryOpen(mode)
        let inspectorOpen = layout.isInspectorOpen(mode)
        HStack(spacing: 0) {
            if libraryOpen, !isDrawer {
                libraryColumn(windowWidth: windowWidth)
            }
            GeometryReader { proxy in
                switch mode {
                case .lyrics: lyricsColumns(presentation, available: proxy.size.width)
                case .design: designColumns(presentation)
                }
            }
            if inspectorOpen {
                PresentationInspector(presentation: presentation)
                    .frame(width: Metrics.railRight)
                    .liveTray()
                    .padding(.leading, LiveTray.gap)
            }
        }
        .overlay(alignment: .leading) {
            if libraryOpen, isDrawer {
                // Che mờ phần bên dưới để thấy rõ ngăn đang nổi; bấm ra ngoài là đóng.
                // `ZStack` riêng: lớp che lấp kín khung nên lề của `overlay` không còn kéo ngăn về mép trái.
                ZStack(alignment: .leading) {
                    Color.black.opacity(0.55)
                        .contentShape(Rectangle())
                        .onTapGesture { layout.closeDrawer() }
                        .accessibilityHidden(true)
                    EditorLibraryPane(onPicked: { layout.closeDrawer() })
                        .frame(width: EditorLibraryPane.drawerWidth)
                        .liveTray()
                        .shadow(color: .black.opacity(0.6), radius: 18, x: 6)
                        .transition(.move(edge: .leading))
                }
            }
        }
        .padding([.horizontal, .bottom], LiveTray.gap)
    }

    /// Lời: cột lời cao hết cửa sổ, bên phải là dòng Thứ tự hát và lưới mọi trang.
    private func lyricsColumns(_ presentation: Presentation, available: CGFloat) -> some View {
        let stored = drag?.column == .lyrics ? Double(drag?.width ?? 0) : lyricsWidth
        let width = CGFloat(EditorLayout.lyricsColumnWidth(available: Double(available), stored: stored))
        return HStack(spacing: 0) {
            LyricsPanel(presentation: presentation)
                .frame(width: width)
                .liveTray()
            divider(
                .lyrics, width: width, range: EditorLayout.lyricsColumnRange, stored: $lyricsWidth,
                measure: UIText.s("Cột lời %@ điểm", "\(Int(width))"), label: "Bề rộng cột lời")
            VStack(spacing: 0) {
                if presentation.kind == .song || !presentation.arrangements.isEmpty {
                    ArrangementBar(presentation: presentation)
                }
                PageGrid(presentation: presentation)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .liveTray()
        }
    }

    /// Thiết kế: cột Trang hẹp, khung vẽ lấp phần còn lại.
    private func designColumns(_ presentation: Presentation) -> some View {
        let stored = drag?.column == .pages ? Double(drag?.width ?? 0) : pageColumnWidth
        let width = EditorLayout.pageColumnWidth(stored: stored)
        return HStack(spacing: 0) {
            SectionList(
                presentation: presentation,
                width: Binding(get: { width }, set: { pageColumnWidth = $0.rounded() })
            )
            .frame(width: CGFloat(width))
            .liveTray()
            divider(
                .pages, width: CGFloat(width), range: EditorLayout.pageColumnRange, stored: $pageColumnWidth,
                measure: UIText.s("Cột Trang %@ điểm", "\(Int(width))"), label: "Bề rộng cột Trang")
            EditorStage(presentation: presentation)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: LiveTray.radius, style: .continuous))
        }
    }

    /// Cột Thư viện và vạch co giãn ở mép phải.
    @ViewBuilder private func libraryColumn(windowWidth: CGFloat) -> some View {
        let dragged = drag?.column == .library ? drag?.width : nil
        let width = dragged ?? EditorLibraryPane.width(stored: libraryWidth, windowWidth: windowWidth)
        let range = EditorLibraryPane.widthRange
        EditorLibraryPane()
            .frame(width: width)
            .liveTray()
        divider(
            .library, width: width, range: Double(range.lowerBound)...Double(range.upperBound), stored: $libraryWidth,
            measure: UIText.s("Thư viện %@ điểm", "\(Int(width))"), label: "Bề rộng khung Thư viện")
    }

    /// Khe co giãn giữa hai khay: kéo để đổi bề rộng (nhớ lại cho lần sau), bấm đúp về mặc định.
    private func divider(
        _ column: Column, width: CGFloat, range: ClosedRange<Double>, stored: Binding<Double>, measure: String,
        label: LocalizedStringKey
    ) -> some View {
        PaneDivider(
            onDrag: { delta in
                let wanted = min(max(Double(dragBase + delta), range.lowerBound), range.upperBound).rounded()
                drag = (column, CGFloat(wanted))
            },
            onBegin: { dragBase = width },
            onEnd: {
                if let drag, drag.column == column { stored.wrappedValue = Double(drag.width) }
                drag = nil
            },
            onReset: {
                stored.wrappedValue = 0
                drag = nil
            },
            measure: measure,
            accessibilityLabel: label, gutter: true)
    }
}

/// Chưa mở bộ nào: tạo mới, nhập, hoặc chọn một bộ gần đây.
private struct EditorStart: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(spacing: 20) {
            EmptyStateView(
                systemImage: "square.and.pencil",
                title: "Nothing to edit yet"
            ) {
                HStack(spacing: 8) {
                    Button("New song") { environment.createSong() }
                        .buttonStyle(ControlButtonStyle(kind: .primary))
                    Button("Blank presentation") { environment.createBlankPresentation() }
                        .buttonStyle(ControlButtonStyle())
                    Button("Import…") { EditorImport.choose(environment) }
                        .buttonStyle(ControlButtonStyle())
                }
            }
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Recently edited")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                    ForEach(recent) { presentation in
                        RecentRow(presentation: presentation)
                    }
                }
                .frame(width: 420)
            }
        }
        .padding(24)
    }

    private var recent: [Presentation] {
        let all = environment.library?.presentations.values.map { $0 } ?? []
        return Array(all.sorted { $0.modifiedAt > $1.modifiedAt }.prefix(8))
    }
}

private struct RecentRow: View {
    let presentation: Presentation
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        Button {
            environment.openEditor(presentation.id)
        } label: {
            HStack(spacing: 8) {
                Text(verbatim: presentation.song?.number ?? "")
                    .font(Typography.numberSmall)
                    .foregroundStyle(Palette.text3)
                    .frame(width: 32, alignment: .leading)
                Text(verbatim: presentation.title)
                    .font(Typography.body)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(presentation.modifiedAt, style: .date)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(isHovered ? Palette.bgHover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
    }
}

/// Hộp chọn tệp để nhập (`⌘I`).
@MainActor enum EditorImport {
    static func choose(_ environment: AppEnvironment) {
        let urls = FilePicker.files(
            message: String(localized: "Choose lyrics (text, OpenLyrics), PDF, PowerPoint or image files to import"),
            prompt: String(localized: "Import"), types: AppEnvironment.importableTypes)
        guard !urls.isEmpty else { return }
        Task { await environment.importIntoEditor(urls) }
    }
}

/// Bảng kết quả nhập theo tệp: thành công, cảnh báo, lỗi.
private struct ImportReportSheet: View {
    let report: EditorImportReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(
                verbatim: String(
                    format: String(localized: "Imported %lld of %lld files"), report.successCount, report.rows.count)
            )
            .font(Typography.blockTitle)
            .foregroundStyle(Palette.text)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(report.rows) { row in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: symbol(row.status))
                                .foregroundStyle(color(row.status))
                                .frame(width: 16)
                                .accessibilityLabel(Text(statusName(row.status)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: row.filename).font(Typography.bodyStrong).foregroundStyle(Palette.text)
                                if !row.message.isEmpty {
                                    Text(verbatim: row.message)
                                        .font(Typography.caption)
                                        .foregroundStyle(Palette.text2)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 8)
                        .overlay(alignment: .bottom) { Hairline() }
                    }
                }
            }
            .frame(maxHeight: 320)
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(Palette.bgOverlay)
    }

    private func symbol(_ status: EditorImportReport.Status) -> String {
        switch status {
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .failure: return "xmark.octagon.fill"
        }
    }

    private func color(_ status: EditorImportReport.Status) -> Color {
        switch status {
        case .success: return Palette.ok
        case .warning: return Palette.late
        case .failure: return Palette.danger
        }
    }

    private func statusName(_ status: EditorImportReport.Status) -> LocalizedStringKey {
        switch status {
        case .success: return "Imported"
        case .warning: return "Imported with warnings"
        case .failure: return "Not imported"
        }
    }
}
