import AppKit
import CoreModel
import ImageIO
import Importers
import SwiftUI
import UniformTypeIdentifiers
import os

private let imageLog = Logger(.lib, "SlideImageExport")

/// Hộp "Ảnh các trang" trong cửa sổ Xuất tờ (TN.4 PR 2, mẫu `design/library-meaning.html` trạng thái `images`):
/// dựng từng trang của một bộ trình chiếu thành ảnh PNG hay JPEG đúng như trên màn, hoặc gộp thành một PDF.
struct SlideImageExportPane: View {
    let presentationID: UUID

    @Environment(AppEnvironment.self) private var environment
    @State private var exporter = SlideImageExporter()
    @State private var size = SizeChoice.fullHD
    @State private var format = SlideImageExporter.Format.png
    @State private var mergePDF = false

    enum SizeChoice: Hashable {
        case fullHD, uhd, led
    }

    var body: some View {
        HStack(spacing: 0) {
            form
                .frame(width: 320)
                .background(Palette.bgPanel)
            Hairline(vertical: true)
            preview
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.bgWindow)
        }
        .onAppear(perform: prepareThumbnails)
        .onChange(of: presentationID) { prepareThumbnails() }
    }

    // MARK: - Dữ liệu

    private var presentation: Presentation? {
        environment.library?.presentations[presentationID]
    }

    private var provider: EditorContentProvider? {
        guard let base = environment.content, let presentation else { return nil }
        return EditorContentProvider(base: base, presentation: presentation)
    }

    private var plan: SlideImagePlan? {
        presentation.map { SlideImagePlan.build($0, order: .asWritten, fileExtension: format.fileExtension) }
    }

    private var ledCanvas: PixelSize? {
        environment.outputCanvas(for: .program)
    }

    private var pixelSize: PixelSize {
        switch size {
        case .fullHD: .fullHD
        case .uhd: PixelSize(width: 3840, height: 2160)
        case .led: ledCanvas ?? .fullHD
        }
    }

    private var isLocked: Bool {
        environment.show?.state.isLocked == true
    }

    private func prepareThumbnails() {
        guard let provider else { return }
        let theme = provider.theme(provider.sequence.themeID)
        let cards = SlideCards.make(provider.sequence, theme: theme)
        environment.thumbnails.prepare(cards, sequence: provider.sequence, provider: provider)
    }

    // MARK: - Biểu mẫu

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: UIText.s("Ảnh các trang · %@", "\(presentation?.title ?? "")"))
                .font(Typography.columnTitle).foregroundStyle(Palette.text).lineLimit(2)
                .padding(.top, 40)
            if presentation == nil {
                Text("Không tìm thấy bài cần xuất. Bạn mở lại từ menu Tệp › Xuất.")
                    .font(Typography.control).foregroundStyle(Palette.late)
            }
            labeled(String(localized: "Cỡ ảnh")) {
                Picker(selection: $size) {
                    Text(verbatim: "1920 × 1080").tag(SizeChoice.fullHD)
                    Text(verbatim: "3840 × 2160").tag(SizeChoice.uhd)
                    if let ledCanvas {
                        Text(
                            verbatim: UIText.s(
                                "Như Màn LED (%@ × %@)", "\(Int(ledCanvas.width))", "\(Int(ledCanvas.height))")
                        )
                        .tag(SizeChoice.led)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .accessibilityLabel(Text("Cỡ ảnh"))
            }
            labeled(String(localized: "Định dạng")) {
                SegmentedChoice(
                    options: SlideImageExporter.Format.allCases.map {
                        SegmentedChoice<SlideImageExporter.Format>.Option(value: $0, title: $0.title)
                    },
                    selection: $format, accessibilityTitle: Text("Định dạng ảnh")
                )
                .disabled(mergePDF)
            }
            Toggle(isOn: $mergePDF) { Text("Gộp thành một PDF") }
            Text(
                verbatim:
                    "Dựng đúng như trên màn, kể cả nền và mẫu. Đang Trực tiếp thì Hệ thống dựng chậm lại để không giật màn LED."
            )
            .font(Typography.caption).foregroundStyle(Palette.text3)
            .fixedSize(horizontal: false, vertical: true)
            if isLocked {
                Text("Đang Khoá khi đang nhóm. Bạn mở khoá rồi xuất ảnh.")
                    .font(Typography.caption).foregroundStyle(Palette.late)
            }
            Spacer()
            status
            HStack {
                Spacer()
                if exporter.isRunning {
                    Button {
                        exporter.cancel()
                    } label: {
                        Text("Dừng")
                    }
                    .buttonStyle(ControlButtonStyle(kind: .standard))
                } else {
                    Button {
                        start()
                    } label: {
                        Text(verbatim: saveTitle)
                    }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(plan?.pages.isEmpty != false || isLocked)
                }
            }
        }
        .toggleStyle(.checkbox)
        .font(Typography.control)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    @ViewBuilder private var status: some View {
        if exporter.isRunning {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(exporter.done), total: Double(max(1, exporter.total)))
                Text(
                    verbatim: UIText.s(
                        "Đang dựng trang %@ / %@", "\(min(exporter.done + 1, exporter.total))", "\(exporter.total)")
                )
                .font(Typography.caption).foregroundStyle(Palette.text2)
            }
        } else if let note = exporter.note {
            Text(verbatim: note).font(Typography.caption).foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var saveTitle: String {
        let count = plan?.pages.count ?? 0
        return mergePDF ? UIText.s("Lưu PDF %@ trang…", "\(count)") : UIText.s("Lưu %@ ảnh…", "\(count)")
    }

    private func labeled<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: label).font(Typography.caption).foregroundStyle(Palette.text3)
            control()
        }
    }

    // MARK: - Xem trước

    private var preview: some View {
        // Đọc số đếm để vẽ lại khi ảnh thu nhỏ dựng xong.
        _ = environment.thumbnails.renderedCount
        let cards = previewCards
        return ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 240), spacing: 12)], spacing: 14) {
                ForEach(cards, id: \.page.slideID) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        ZStack {
                            Color.black
                            if let image = entry.key.flatMap({ environment.thumbnails.image(for: $0) }) {
                                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                            }
                        }
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
                        Text(verbatim: mergePDF ? "Trang \(entry.page.index)" : entry.page.fileName)
                            .font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            .padding(20)
        }
    }

    private struct PreviewEntry {
        let page: SlideImagePlan.Page
        let key: ThumbnailKey?
    }

    private var previewCards: [PreviewEntry] {
        guard let plan, let provider else { return [] }
        let theme = provider.theme(provider.sequence.themeID)
        var keys: [UUID: ThumbnailKey] = [:]
        for card in SlideCards.make(provider.sequence, theme: theme) {
            keys[card.slideID] = card.thumbnail
        }
        return plan.pages.map { PreviewEntry(page: $0, key: keys[$0.slideID]) }
    }

    // MARK: - Lưu

    private func start() {
        guard let plan, let provider, !plan.pages.isEmpty else { return }
        let destination: SlideImageExporter.Destination
        if mergePDF {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "\(plan.folderName).pdf"
            panel.allowedContentTypes = [.pdf]
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destination = .pdf(url)
        } else {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.prompt = String(localized: "Lưu vào đây")
            panel.message = UIText.s("Hệ thống tạo thư mục \"%@\" trong thư mục bạn chọn.", "\(plan.folderName)")
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destination = .folder(url)
        }
        exporter.run(
            plan: plan, provider: provider, thumbnails: environment.thumbnails, size: pixelSize,
            format: mergePDF ? .png : format, destination: destination,
            isLive: { [weak environment] in environment?.show?.state.live != nil })
    }
}

/// Ảnh vừa dựng, đưa sang luồng ghi tệp. `CGImage` không đổi sau khi tạo nên chuyển an toàn.
private final class ImageBox: @unchecked Sendable {
    let image: CGImage

    init(image: CGImage) {
        self.image = image
    }
}

/// Dựng và ghi ảnh từng trang ở nền: tuần tự, ưu tiên thấp, nhường máy cho đầu ra; có Dừng. Ghi vào thư mục tạm
/// cạnh đích rồi đổi tên, nên dừng giữa chừng hay lỗi đĩa không để lại tệp dở.
@MainActor @Observable final class SlideImageExporter {
    enum Format: String, CaseIterable, Hashable {
        case png, jpeg

        var title: String { self == .png ? "PNG" : "JPEG" }
        var fileExtension: String { self == .png ? "png" : "jpg" }
        var type: UTType { self == .png ? .png : .jpeg }
    }

    enum Destination {
        /// Thư mục cha: Hệ thống tạo thư mục con mang tên bài.
        case folder(URL)
        /// Một tệp PDF, mỗi trang một ảnh.
        case pdf(URL)
    }

    private(set) var isRunning = false
    private(set) var done = 0
    private(set) var total = 0
    private(set) var note: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    func cancel() {
        task?.cancel()
    }

    func run(
        plan: SlideImagePlan, provider: EditorContentProvider, thumbnails: SlideThumbnailCache, size: PixelSize,
        format: Format, destination: Destination, isLive: @escaping @MainActor @Sendable () -> Bool
    ) {
        guard !isRunning else { return }
        isRunning = true
        done = 0
        total = plan.pages.count
        note = nil
        task = Task(priority: .utility) { [weak self] in
            let outcome = await Self.export(
                plan: plan, provider: provider, thumbnails: thumbnails, size: size, format: format,
                destination: destination, isLive: isLive
            ) { [weak self] in self?.done += 1 }
            self?.finish(outcome)
        }
    }

    private enum Outcome {
        case saved(name: String, count: Int, failedPages: [Int])
        case cancelled
        case failed(String)
    }

    private func finish(_ outcome: Outcome) {
        isRunning = false
        task = nil
        switch outcome {
        case .saved(let name, let count, let failedPages):
            var text = UIText.s("Đã lưu %@ trang vào %@.", "\(count)", "\(name)")
            if !failedPages.isEmpty {
                let list = failedPages.prefix(8).map(String.init).joined(separator: ", ")
                text += UIText.s(" Trang %@ dựng lỗi nên để nền đen.", "\(list)")
            }
            note = text
        case .cancelled:
            note = String(localized: "Đã dừng. Không giữ lại tệp nào.")
        case .failed(let message):
            note = message
        }
    }

    private static func export(
        plan: SlideImagePlan, provider: EditorContentProvider, thumbnails: SlideThumbnailCache, size: PixelSize,
        format: Format, destination: Destination, isLive: @MainActor () -> Bool, progress: @MainActor () -> Void
    ) async -> Outcome {
        let fileManager = FileManager.default
        let parent: URL =
            switch destination {
            case .folder(let url): url
            case .pdf(let url): url.deletingLastPathComponent()
            }
        let staging = parent.appendingPathComponent(".trinhchieu-xuat-\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        } catch {
            imageLog.error("Không tạo được thư mục tạm: \(String(describing: error), privacy: .public)")
            return .failed(String(localized: "Không ghi được vào thư mục đã chọn. Bạn chọn thư mục khác thử lại."))
        }
        defer { try? fileManager.removeItem(at: staging) }

        var failedPages: [Int] = []
        var written: [URL] = []
        // Gộp PDF: ghi từng trang ra PNG trước (không giữ cả bộ ảnh lớn trong bộ nhớ), cuối lượt mới gộp.
        var pageFormat = format
        if case .pdf = destination { pageFormat = .png }
        for page in plan.pages {
            if Task.isCancelled { return .cancelled }
            let image = await renderPage(page, provider: provider, thumbnails: thumbnails, size: size)
            if image == nil { failedPages.append(page.index) }
            guard let output = image ?? blankImage(size) else {
                return .failed(String(localized: "Không dựng được ảnh. Bạn thử cỡ ảnh nhỏ hơn."))
            }
            let url = staging.appendingPathComponent(page.fileName)
            let box = ImageBox(image: output)
            let ok = await Task.detached(priority: .utility) { write(box.image, to: url, format: pageFormat) }.value
            guard ok else {
                imageLog.error("Không ghi được ảnh trang \(page.index, privacy: .public)")
                return .failed(String(localized: "Không ghi được ảnh (có thể đĩa đầy). Hệ thống đã xoá phần dở."))
            }
            written.append(url)
            progress()
            // Nhường máy cho đầu ra: đang họp thì nghỉ theo `MeetingLoad`, đang Trực tiếp thì nghỉ thêm một nhịp.
            await MeetingLoadProbe.shared.pauseIfUnderLoad()
            if isLive() { try? await Task.sleep(for: .milliseconds(150)) }
        }
        if Task.isCancelled { return .cancelled }

        let pdfURL = staging.appendingPathComponent("xuat.pdf")
        if case .pdf = destination {
            let pages = written
            let ok = await Task.detached(priority: .utility) { makePDF(pages, size: size, to: pdfURL) }.value
            guard ok else {
                return .failed(String(localized: "Không tạo được tệp PDF (có thể đĩa đầy). Hệ thống đã xoá phần dở."))
            }
            for url in written { try? fileManager.removeItem(at: url) }
        }

        do {
            switch destination {
            case .folder(let url):
                let taken = Set((try? fileManager.contentsOfDirectory(atPath: url.path)) ?? [])
                let name = ExportFileNamer.unique(plan.folderName, extension: "", taken: taken)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                try fileManager.moveItem(at: staging, to: url.appendingPathComponent(name, isDirectory: true))
                return .saved(name: name, count: plan.pages.count, failedPages: failedPages)
            case .pdf(let url):
                if fileManager.fileExists(atPath: url.path) {
                    _ = try fileManager.replaceItemAt(url, withItemAt: pdfURL)
                } else {
                    try fileManager.moveItem(at: pdfURL, to: url)
                }
                return .saved(name: url.lastPathComponent, count: plan.pages.count, failedPages: failedPages)
            }
        } catch {
            imageLog.error("Không đổi tên tệp xuất: \(String(describing: error), privacy: .public)")
            return .failed(String(localized: "Không lưu được vào thư mục đã chọn. Bạn chọn thư mục khác thử lại."))
        }
    }

    private static func renderPage(
        _ page: SlideImagePlan.Page, provider: EditorContentProvider, thumbnails: SlideThumbnailCache,
        size: PixelSize
    ) async -> CGImage? {
        guard let index = provider.sequence.index(ofSlide: page.slideID) else { return nil }
        let slide = provider.sequence.slides[index].slide
        return await thumbnails.renderLarge(slide, at: index, in: provider.sequence, provider: provider, size: size)
    }

    private static func blankImage(_ size: PixelSize) -> CGImage? {
        let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        context?.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context?.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        return context?.makeImage()
    }

    nonisolated private static func makePDF(_ pages: [URL], size: PixelSize, to url: URL) -> Bool {
        var box = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return false }
        for page in pages {
            guard let source = CGImageSourceCreateWithURL(page as CFURL, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else {
                pdf.closePDF()
                return false
            }
            pdf.beginPage(mediaBox: &box)
            pdf.draw(image, in: box)
            pdf.endPage()
        }
        pdf.closePDF()
        return true
    }

    nonisolated private static func write(_ image: CGImage, to url: URL, format: Format) -> Bool {
        guard
            let target = CGImageDestinationCreateWithURL(
                url as CFURL, format.type.identifier as CFString, 1, nil)
        else { return false }
        let properties: [CFString: Any] = format == .jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.9] : [:]
        CGImageDestinationAddImage(target, image, properties as CFDictionary)
        return CGImageDestinationFinalize(target)
    }
}
