import AppKit
import CoreModel
import Foundation
import Importers
import LibraryStore
import MediaImport
import SwiftUI
import UniformTypeIdentifiers
import os

/// Một thứ thả vào danh sách trang hoặc Chương trình: mã kéo trong app (chữ) hoặc tệp từ Finder (TN.1).
enum DropItem: Transferable, Sendable {
    case text(String)
    case file(URL)

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (url: URL) in
            // URL không phải tệp (mã kéo dạng "slide:..." có thể được đọc thành URL): trả lại dạng chữ.
            url.isFileURL ? DropItem.file(url) : DropItem.text(url.absoluteString)
        })
        ProxyRepresentation(importing: { (text: String) in DropItem.text(text) })
    }

    static func split(_ items: [DropItem]) -> (texts: [String], files: [URL]) {
        var texts: [String] = []
        var files: [URL] = []
        for item in items {
            switch item {
            case .text(let text): texts.append(text)
            case .file(let url): files.append(url)
            }
        }
        return (texts, files)
    }
}

/// Nhập loạt ảnh thành trang chiếu, PPTX lấy lời thành bài hát (TN.1 PR 2). Ảnh vào thư viện bằng
/// `LibraryStore.importMedia` (trùng nội dung thì không chép lại); trang là ảnh `fit` phủ khung vẽ của mẫu.
extension AppEnvironment {
    /// Khung vẽ của mẫu đang soạn, không có thì của mẫu mặc định.
    var importCanvasSize: PixelSize {
        editingTheme?.canvasSize ?? content?.theme(nil).canvasSize ?? .fullHD
    }

    /// Nhập các ảnh vào thư viện theo đúng thứ tự; ảnh lỗi thành dòng báo cáo, các ảnh khác vẫn vào.
    func importImageSources(_ urls: [URL]) async -> (sources: [ImageSlideSource], rows: [EditorImportReport.Row]) {
        guard let library else { return ([], []) }
        var sources: [ImageSlideSource] = []
        var rows: [EditorImportReport.Row] = []
        for url in urls {
            do {
                let info = try await library.importMedia(from: url)
                sources.append(ImageSlideSource(mediaID: info.id, label: ImageBatch.slideLabel(for: url)))
            } catch {
                let message = (error as? LibraryStoreError)?.message ?? error.localizedDescription
                rows.append(.init(filename: url.lastPathComponent, status: .failure, message: message))
            }
        }
        return (sources, rows)
    }

    /// Bộ trình chiếu mới từ một loạt ảnh, đã lưu vào thư viện. `nil` khi không ảnh nào nhập được.
    func createImagePresentation(_ batch: ImageBatch, canvas: PixelSize) async -> (
        presentation: Presentation?, rows: [EditorImportReport.Row]
    ) {
        guard let library, !batch.images.isEmpty else { return (nil, []) }
        let imported = await importImageSources(batch.images)
        let sources = imported.sources
        var rows = imported.rows
        if batch.droppedCount > 0 {
            let message = String(
                format: String(localized: "Only the first %lld images were imported; %lld were skipped."),
                ImageBatch.maxImages, batch.droppedCount)
            rows.append(.init(filename: batch.folderName ?? "", status: .warning, message: message))
        }
        guard !sources.isEmpty else { return (nil, rows) }
        let title = batch.presentationTitle
        let presentation = Presentation.fromImages(sources, title: title, canvasSize: canvas)
        library.save(presentation)
        let message = String(format: String(localized: "%lld pages"), presentation.slideCount)
        rows.append(.init(filename: title, status: .success, message: message))
        return (presentation, rows)
    }

    /// PPTX chế độ "Lấy lời thành bài hát": đọc ở nền, lưu bài hát vào thư viện.
    func importPPTXLyrics(_ urls: [URL]) async -> (ids: [UUID], rows: [EditorImportReport.Row]) {
        guard let library else { return ([], []) }
        var ids: [UUID] = []
        var rows: [EditorImportReport.Row] = []
        for url in urls {
            let file = await Task.detached(priority: .userInitiated) { PPTXLyrics.importFile(at: url) }.value
            switch file.result {
            case .success(let outcome):
                for presentation in outcome.presentations {
                    library.save(presentation)
                    ids.append(presentation.id)
                }
                let warnings = outcome.warnings.map(\.description)
                let titles = outcome.presentations.map(\.title).joined(separator: ", ")
                rows.append(
                    .init(
                        filename: file.filename, status: warnings.isEmpty ? .success : .warning,
                        message: ([titles] + warnings).filter { !$0.isEmpty }.joined(separator: "\n")))
            case .failure(let error):
                rows.append(.init(filename: file.filename, status: .failure, message: error.message))
            }
        }
        return (ids, rows)
    }

    /// Thả ảnh vào danh sách trang: mỗi ảnh một trang mới tại `location`, một bước hoàn tác cho cả loạt.
    func insertImageSlides(from urls: [URL], at location: SlideLocation) async {
        let batch = ImageBatch.collect(urls)
        guard !batch.images.isEmpty else {
            if !urls.isEmpty {
                let rows = urls.map {
                    EditorImportReport.Row(
                        filename: $0.lastPathComponent, status: .failure,
                        message: String(localized: "Only images can be dropped here to become slides."))
                }
                presentationEditing.importReport = EditorImportReport(rows: rows)
            }
            return
        }
        let canvas = importCanvasSize
        let (sources, rows) = await importImageSources(batch.images)
        if !sources.isEmpty {
            var added: [UUID] = []
            editPresentation(String(localized: "Add image slides")) {
                added = $0.insertImageSlides(sources, at: location, canvasSize: canvas)
            }
            if let first = added.first {
                presentationEditing.selectedSlideID = first
            }
        }
        if !rows.isEmpty {
            presentationEditing.importReport = EditorImportReport(rows: rows)
        }
    }

    /// Thả tệp vào Chương trình ở Trực tiếp: loạt ảnh thành một bộ trình chiếu, PPTX thành bài hát, PDF và lời theo
    /// bộ nhập sẵn có; các bộ mới chèn vào chương trình tại `index`. Khoá khi đang nhóm vẫn cho thêm (TD.2).
    func importFilesIntoPlan(_ urls: [URL], at index: Int) async {
        // Gói mang đi thả vào chương trình: mở hộp Mở gói (G2), các tệp khác nhập như thường.
        openDroppedBundle(urls)
        let urls = urls.filter { !BundleOpenSheet.isBundle($0) }
        guard !urls.isEmpty else { return }
        let batch = ImageBatch.collect(urls)
        var ids: [UUID] = []
        var rows: [EditorImportReport.Row] = []
        let canvas = content?.theme(nil).canvasSize ?? .fullHD
        let created = await createImagePresentation(batch, canvas: canvas)
        if let presentation = created.presentation {
            ids.append(presentation.id)
        }
        rows += created.rows.filter { $0.status != .success }
        let pptx = await importPPTX(batch.others.filter(PPTXReader.isPPTX), canvas: canvas)
        ids += pptx.ids
        rows += pptx.rows.filter { $0.status != .success }
        for url in batch.others where !PPTXReader.isPPTX(url) {
            rows.append(
                .init(
                    filename: url.lastPathComponent, status: .failure,
                    message: String(localized: "Drop images or PowerPoint files here; import other files in Edit.")))
        }
        let items = ids.map { ServicePlanItem.presentation(PlanPresentationItem(presentationID: $0)) }
        insertIntoPlan(items, at: index)
        if !rows.isEmpty {
            let alert = NSAlert()
            alert.messageText = String(
                format: String(localized: "Added %lld items to the service plan"), items.count)
            alert.informativeText = rows.prefix(10).map { "\($0.filename): \($0.message)" }.joined(separator: "\n")
            alert.runModal()
        }
    }
}

/// Cách nhập một tệp PPTX (TN.1 mục 4, Phuoc chọn C 2026-12-15).
enum PPTXImportMode: Sendable {
    /// Mỗi trang thành ảnh y như bản gốc, nhờ Keynote hoặc PowerPoint xuất PDF.
    case preserve
    /// Chữ thành bài hát sửa được.
    case lyrics
}

extension AppEnvironment {
    /// Hỏi cách nhập từng tệp PPTX bằng hộp thoại chuẩn của macOS. Ô "Dùng cách này cho các tệp PPTX còn lại" áp
    /// một lần chọn cho cả loạt. Bấm Huỷ thì bỏ tệp đó.
    func choosePPTXModes(_ urls: [URL]) -> [(url: URL, mode: PPTXImportMode)] {
        let converter = PPTXConverter.available()
        var chosen: [(url: URL, mode: PPTXImportMode)] = []
        var remembered: PPTXImportMode?
        for (index, url) in urls.enumerated() {
            if let remembered {
                chosen.append((url, remembered))
                continue
            }
            let alert = NSAlert()
            alert.messageText = String(
                format: String(localized: "How should %@ be imported?"), url.lastPathComponent)
            if let converter {
                alert.informativeText = String(
                    format: String(
                        localized: """
                            Keep the look: every slide becomes a picture exactly like the original (%@ opens briefly \
                            and the Mac may slow down for a few seconds). Lyrics as a song: the text becomes an \
                            editable song that follows your theme.
                            """), converter.tool.displayName)
                alert.addButton(withTitle: String(localized: "Keep the look"))
            } else {
                alert.informativeText = String(
                    localized: """
                        Keeping the look needs Keynote (free on the App Store) or PowerPoint on this Mac. Lyrics as a \
                        song turns the text into an editable song that follows your theme.
                        """)
            }
            alert.addButton(withTitle: String(localized: "Lyrics as a song"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            if index < urls.count - 1 {
                alert.showsSuppressionButton = true
                alert.suppressionButton?.title = String(localized: "Use this for the remaining PowerPoint files")
            }
            let response = alert.runModal()
            let buttons = converter == nil ? [PPTXImportMode.lyrics] : [.preserve, .lyrics]
            let offset = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            guard buttons.indices.contains(offset) else { continue }
            chosen.append((url, buttons[offset]))
            if alert.suppressionButton?.state == .on {
                remembered = buttons[offset]
            }
        }
        return chosen
    }

    /// Nhập các tệp PPTX: hỏi cách nhập rồi chạy từng tệp. Trả mã bộ mới và dòng báo cáo.
    func importPPTX(_ urls: [URL], canvas: PixelSize) async -> (ids: [UUID], rows: [EditorImportReport.Row]) {
        guard !urls.isEmpty else { return ([], []) }
        var ids: [UUID] = []
        var rows: [EditorImportReport.Row] = []
        for (url, mode) in choosePPTXModes(urls) {
            switch mode {
            case .lyrics:
                let result = await importPPTXLyrics([url])
                ids += result.ids
                rows += result.rows
            case .preserve:
                let result = await importPPTXPreservingLook(url, canvas: canvas)
                if let id = result.id { ids.append(id) }
                rows.append(result.row)
            }
        }
        return (ids, rows)
    }

    /// "Giữ nguyên hình": app chuyển đổi xuất PDF ở tiến trình con, mỗi trang PDF thành ảnh vừa khung vẽ, rồi ghép tên
    /// trang, ghi chú diễn giả, trang ẩn từ chính tệp PPTX. Mọi việc nặng chạy ngoài luồng chính.
    func importPPTXPreservingLook(_ url: URL, canvas: PixelSize) async -> (id: UUID?, row: EditorImportReport.Row) {
        let filename = url.lastPathComponent
        guard let library else {
            return (nil, .init(filename: filename, status: .failure, message: String(localized: "No library is open.")))
        }
        guard let converter = PPTXConverter.available() else {
            let message = PPTXConvertError.noConverter(filename: filename).message
            return (nil, .init(filename: filename, status: .failure, message: message))
        }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("pptx-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }
        do {
            let pdf = try await converter.convertToPDF(url, into: work)
            let existing = Set(library.media.keys)
            let imported = try await PDFImporter(canvasSize: canvas).importPDF(
                at: pdf, workDirectory: work,
                discardMedia: { await library.discardImportedPages($0, existing: existing) },
                importMedia: { page in try await library.importMedia(from: page) })
            var presentation = imported.presentation
            presentation.title = url.deletingPathExtension().lastPathComponent
            if !presentation.groups.isEmpty {
                presentation.groups[0].label = GroupLabel(kind: .custom, custom: "PowerPoint")
            }
            // Tên trang và ghi chú là phần thêm: đọc hỏng thì vẫn giữ các trang ảnh.
            let deck = try? await Task.detached(priority: .userInitiated) { try PPTXReader().read(at: url) }.value
            let warnings = deck.map { PPTXPageMatch.apply($0, to: &presentation) } ?? []
            library.save(presentation)
            let pages = String(format: String(localized: "%lld pages"), presentation.slideCount)
            let message = ([pages] + warnings.map(\.description)).joined(separator: "\n")
            let status: EditorImportReport.Status = warnings.isEmpty ? .success : .warning
            return (presentation.id, .init(filename: filename, status: status, message: message))
        } catch {
            let message =
                (error as? PPTXConvertError)?.message ?? (error as? PDFImportError)?.message
                ?? error.localizedDescription
            return (nil, .init(filename: filename, status: .failure, message: message))
        }
    }
}

extension LibraryStore {
    /// Lần nhập PDF hỏng hay bị huỷ giữa chừng (dò lỗi 25/12, M25): chuyển vào thùng rác media những ảnh trang vừa
    /// thêm (không có trước lần nhập), để không mồ côi trong thư viện. Ảnh trùng media đã có thì giữ.
    func discardImportedPages(_ infos: [MediaAssetInfo], existing: Set<MediaID>) async {
        let fresh = infos.map(\.id).filter { !existing.contains($0) }
        guard !fresh.isEmpty else { return }
        do {
            _ = try await deleteMedia(fresh, liveState: nil)
        } catch {
            pdfImportLog.error("Không dọn được \(fresh.count) ảnh trang PDF: \(error, privacy: .public)")
        }
    }
}

private let pdfImportLog = Logger(.editor, "PDFImport")
