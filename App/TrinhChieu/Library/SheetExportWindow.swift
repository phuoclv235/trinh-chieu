import AppKit
import CoreModel
import Importers
import LibraryStore
import SwiftUI
import WebKit
import os

private let sheetLog = Logger(.lib, "SheetExport")

/// Cửa sổ Xuất tờ (TN.4 PR 2, mẫu `design/library-meaning.html` trạng thái Tờ lời): Tờ lời của một bài hay cả chương
/// trình, Tờ chương trình. Chọn khổ giấy, số cột, cỡ chữ, thứ tự, định dạng; bản xem trước là chính HTML sẽ in. PDF in
/// HTML bằng `WKWebView` không hiện ra màn (tắt JavaScript, chặn tải mạng) qua `NSPrintOperation` để ngắt trang đúng.
struct SheetExportWindow: View {
    static let windowID = "sheet-export"
    /// Việc đang mở: "lyrics:<mã bộ>", "planLyrics:<mã chương trình>", "plan:<mã chương trình>" hay "images:<mã bộ>".
    static let requestKey = "sheetExport.request"

    enum Format: String, CaseIterable, Identifiable {
        case pdf, html, md, txt

        var id: String { rawValue }
    }

    @Environment(AppEnvironment.self) private var environment
    @AppStorage(SheetExportWindow.requestKey) private var request = ""
    @State private var options = SheetOptions()
    @State private var format = Format.pdf
    @State private var note: String?
    @State private var isSaving = false

    var body: some View {
        Group {
            if request.hasPrefix("images:"),
                let id = UUID(uuidString: String(request.dropFirst("images:".count)))
            {
                SlideImageExportPane(presentationID: id)
            } else {
                sheetBody
            }
        }
        .background(Palette.bgWindow)
        .preferredColorScheme(.dark)
        .frame(minWidth: 900, minHeight: 600)
    }

    private var sheetBody: some View {
        HStack(spacing: 0) {
            form
                .frame(width: 320)
                .background(Palette.bgPanel)
            Hairline(vertical: true)
            SheetPreview(html: html ?? "")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white)
        }
    }

    // MARK: - Nội dung

    private enum Content {
        case lyrics(LyricsSheet)
        case plan(PlanSheet)
    }

    private var title: String {
        let parts = request.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]), let library = environment.library else {
            return String(localized: "Xuất tờ")
        }
        switch parts[0] {
        case "lyrics": return UIText.s("Tờ lời · %@", "\(library.presentations[id]?.title ?? "")")
        case "planLyrics": return UIText.s("Tờ lời cả chương trình · %@", "\(library.plans[id]?.title ?? "")")
        case "plan": return UIText.s("Tờ chương trình · %@", "\(library.plans[id]?.title ?? "")")
        default: return String(localized: "Xuất tờ")
        }
    }

    private var content: Content? {
        let parts = request.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]), let library = environment.library else {
            return nil
        }
        switch parts[0] {
        case "lyrics":
            guard let presentation = library.presentations[id] else { return nil }
            return .lyrics(LyricsSheet.build([presentation], options: options))
        case "planLyrics":
            guard let plan = library.plans[id] else { return nil }
            let presentations: [Presentation] = plan.items.compactMap { item in
                guard case .presentation(let entry) = item else { return nil }
                return library.presentations[entry.presentationID]
            }
            var sheetOptions = options
            sheetOptions.title = sheetOptions.title ?? plan.title
            return .lyrics(LyricsSheet.build(presentations, options: sheetOptions))
        case "plan":
            guard let plan = library.plans[id] else { return nil }
            let sheet = PlanSheet.build(
                plan, titles: { library.presentations[$0]?.title }, mediaNames: { library.media[$0]?.originalName })
            return .plan(sheet)
        default:
            return nil
        }
    }

    private var html: String? {
        switch content {
        case .lyrics(let sheet): SheetRenderer.html(sheet, options: options)
        case .plan(let sheet): SheetRenderer.html(sheet, options: options)
        case nil: nil
        }
    }

    private func rendered(_ format: Format) -> String? {
        switch (content, format) {
        case (.lyrics(let sheet), .md): SheetRenderer.markdown(sheet)
        case (.lyrics(let sheet), .txt): SheetRenderer.text(sheet)
        case (.plan(let sheet), .txt), (.plan(let sheet), .md): SheetRenderer.text(sheet)
        default: html
        }
    }

    // MARK: - Biểu mẫu

    private var isLyrics: Bool {
        if case .lyrics = content { return true }
        return false
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: title).font(Typography.columnTitle).foregroundStyle(Palette.text).lineLimit(2)
                .padding(.top, 40)
            if content == nil {
                Text("Không tìm thấy bài hay chương trình cần xuất. Bạn mở lại từ menu Tệp › Xuất.")
                    .font(Typography.control).foregroundStyle(Palette.late)
            }
            labeled(String(localized: "Khổ giấy")) {
                SegmentedChoice(
                    options: SheetOptions.Paper.allCases.map {
                        SegmentedChoice<SheetOptions.Paper>.Option(value: $0, title: Self.paperName($0))
                    },
                    selection: $options.paper, accessibilityTitle: Text("Khổ giấy"))
            }
            if isLyrics {
                labeled(String(localized: "Số cột")) {
                    SegmentedChoice(
                        options: [1, 2].map {
                            SegmentedChoice<Int>.Option(
                                value: $0, title: $0 == 1 ? String(localized: "1 cột") : String(localized: "2 cột"))
                        },
                        selection: $options.columns, accessibilityTitle: Text("Số cột"))
                }
                labeled(String(localized: "Cỡ chữ")) {
                    Stepper(value: $options.fontSize, in: SheetOptions.fontSizeRange, step: 1) {
                        Text(verbatim: "\(Int(options.fontSize)) pt").font(Typography.number)
                    }
                }
                labeled(String(localized: "Thứ tự")) {
                    SegmentedChoice(
                        options: [
                            SegmentedChoice<SheetOptions.Order>.Option(
                                value: .asWritten, title: String(localized: "Như đã soạn")),
                            SegmentedChoice<SheetOptions.Order>.Option(
                                value: .asSung, title: String(localized: "Thứ tự hát")),
                        ],
                        selection: $options.order, accessibilityTitle: Text("Thứ tự"))
                }
                Toggle(isOn: $options.collapseRepeats) { Text("Gộp đoạn lặp lại") }
                Toggle(isOn: $options.includeSongInfo) { Text("Ghi tác giả, CCLI") }
                Toggle(isOn: $options.includeSecondaryText) { Text("Kèm lời dịch") }
                if request.hasPrefix("planLyrics:") {
                    Toggle(isOn: $options.onePerPage) { Text("Mỗi bài một trang giấy") }
                }
            }
            labeled(String(localized: "Định dạng")) {
                SegmentedChoice(
                    options: Format.allCases.map {
                        SegmentedChoice<Format>.Option(
                            value: $0, title: $0 == .md ? "Markdown" : $0.rawValue.uppercased())
                    },
                    selection: $format, accessibilityTitle: Text("Định dạng"))
            }
            Spacer()
            if let note {
                Text(verbatim: note).font(Typography.caption).foregroundStyle(Palette.text2)
            }
            HStack {
                Spacer()
                Button {
                    save()
                } label: {
                    Text(verbatim: isSaving ? String(localized: "Đang xuất…") : String(localized: "Xuất…"))
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(content == nil || isSaving)
            }
        }
        .toggleStyle(.checkbox)
        .font(Typography.control)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    private func labeled<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: label).font(Typography.caption).foregroundStyle(Palette.text3)
            control()
        }
    }

    private static func paperName(_ paper: SheetOptions.Paper) -> String {
        switch paper {
        case .a4: "A4"
        case .a5: "A5"
        case .letter: "Letter"
        }
    }

    // MARK: - Lưu

    private func save() {
        guard let text = rendered(format), let html else { return }
        let panel = NSSavePanel()
        let base = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "\(base).\(format.rawValue)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        note = nil
        if format == .pdf {
            isSaving = true
            SheetPDFPrinter.shared.print(html: html, paper: options.paper, to: url) { error in
                isSaving = false
                note =
                    error == nil
                    ? UIText.s("Đã xuất %@.", "\(url.lastPathComponent)")
                    : String(localized: "Không tạo được PDF. Bạn thử xuất HTML rồi in.")
            }
            return
        }
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            note = UIText.s("Đã xuất %@.", "\(url.lastPathComponent)")
        } catch {
            sheetLog.error("Không ghi được tờ: \(String(describing: error), privacy: .public)")
            note = String(localized: "Không ghi được tệp. Bạn chọn thư mục khác thử lại.")
        }
    }
}

/// Bản xem trước: chính HTML sẽ in, JavaScript tắt, không tải gì từ mạng.
private struct SheetPreview: NSViewRepresentable {
    let html: String

    final class Coordinator {
        var loaded: String?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        SheetPDFPrinter.makeWebView()
    }

    /// Chỉ nạp lại khi HTML đổi (dò lỗi 25/12, T42): trạng thái khác của cửa sổ đổi thì giữ trang và chỗ đang cuộn.
    func updateNSView(_ view: WKWebView, context: Context) {
        guard context.coordinator.loaded != html else { return }
        context.coordinator.loaded = html
        view.loadHTMLString(html, baseURL: nil)
    }
}

/// In HTML ra PDF nhiều trang theo khổ giấy (`NSPrintOperation` của `WKWebView`, lưu thẳng ra tệp, không hộp in).
@MainActor final class SheetPDFPrinter: NSObject, WKNavigationDelegate {
    static let shared = SheetPDFPrinter()

    private var webView: WKWebView?
    private var pending: (paper: SheetOptions.Paper, url: URL, done: (Error?) -> Void)?

    static func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        return WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 1100), configuration: configuration)
    }

    func print(html: String, paper: SheetOptions.Paper, to url: URL, done: @escaping (Error?) -> Void) {
        pending?.done(CancellationError())
        let view = Self.makeWebView()
        view.navigationDelegate = self
        webView = view
        pending = (paper, url, done)
        view.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView, let job = pending else { return }
        pending = nil
        let info = NSPrintInfo()
        info.paperSize = Self.size(job.paper)
        info.topMargin = 36
        info.bottomMargin = 36
        info.leftMargin = 36
        info.rightMargin = 36
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = job.url
        let operation = webView.printOperation(with: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.view?.frame = NSRect(origin: .zero, size: info.paperSize)
        let ok = operation.run()
        self.webView = nil
        job.done(ok ? nil : CocoaError(.fileWriteUnknown))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView, let job = pending else { return }
        pending = nil
        self.webView = nil
        job.done(error)
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        // Chỉ nạp chính HTML của tờ; mọi đường dẫn ra ngoài bị chặn.
        let scheme = navigationAction.request.url?.scheme ?? "about"
        decisionHandler(scheme == "about" ? .allow : .cancel)
    }

    private static func size(_ paper: SheetOptions.Paper) -> NSSize {
        switch paper {
        case .a4: NSSize(width: 595, height: 842)
        case .a5: NSSize(width: 420, height: 595)
        case .letter: NSSize(width: 612, height: 792)
        }
    }
}

/// Menu Tệp › "Tờ lời…", "Tờ lời cả chương trình…", "Tờ chương trình…", "Ảnh các trang…".
struct SheetExportCommands: Commands {
    let environment: AppEnvironment

    var body: some Commands {
        CommandGroup(after: .importExport) {
            Buttons(environment: environment)
        }
    }

    private struct Buttons: View {
        let environment: AppEnvironment
        @Environment(\.openWindow) private var openWindow
        @AppStorage(SheetExportWindow.requestKey) private var request = ""

        var body: some View {
            let presentationID = environment.editingPresentationID
            let planID = environment.activePlan?.id
            Button {
                if let presentationID { open("lyrics:\(presentationID.uuidString)") }
            } label: {
                Text("Tờ lời của bài đang soạn…")
            }
            .disabled(presentationID == nil)
            Button {
                if let planID { open("planLyrics:\(planID.uuidString)") }
            } label: {
                Text("Tờ lời cả chương trình…")
            }
            .disabled(planID == nil)
            Button {
                if let planID { open("plan:\(planID.uuidString)") }
            } label: {
                Text("Tờ chương trình…")
            }
            .disabled(planID == nil)
            Button {
                if let presentationID { open("images:\(presentationID.uuidString)") }
            } label: {
                Text("Ảnh các trang của bài đang soạn…")
            }
            .disabled(presentationID == nil)
        }

        private func open(_ value: String) {
            request = value
            openWindow(id: SheetExportWindow.windowID)
        }
    }
}
