import CoreModel
import Foundation
import VietText

/// Chế độ "Lấy lời thành bài hát" (TN.1 mục 3): chữ của tệp PPTX thành một bài hát của thư viện, sửa được, đổi mẫu
/// được, tìm được theo lời. Hình nền, ảnh, bố cục của bản gốc không giữ.
public enum PPTXLyrics {
    /// Bài hát từ một tệp đã đọc. Trang ẩn và trang không có chữ bị bỏ (có cảnh báo).
    public static func importOutcome(from deck: PPTXDeck, now: Date = Date()) throws -> ImportOutcome {
        let filename = deck.filename
        var warnings: [ImportWarning] = []
        var slides = deck.slides
        let hidden = slides.filter(\.isHidden).count
        slides.removeAll(where: \.isHidden)
        if hidden > 0 {
            warnings.append(ImportWarning(filename: filename, message: UIText.s("Bỏ %@ trang ẩn.", "\(hidden)")))
        }
        // Trang đầu chỉ có tiêu đề (hoặc tiêu đề kèm phụ đề) là trang tên bài.
        // Mọi trang đều chỉ có ô tiêu đề thì lời nằm trong ô tiêu đề: trang đầu là lời, không phải tên bài (dò lỗi
        // 25/12, T39).
        let lyricsInTitles = slides.count > 1 && slides.allSatisfy { $0.contentBoxes.isEmpty }
        var title: String?
        if !lyricsInTitles, let first = slides.first, let heading = first.title,
            first.contentBoxes.allSatisfy({ $0.role == .subtitle })
        {
            title = heading
            slides.removeFirst()
        }
        var blocks: [String] = []
        var empty = 0
        for slide in slides {
            var parts = slide.contentBoxes.map(\.text)
            if parts.isEmpty, let heading = slide.textBoxes.first(where: { $0.role == .title }) {
                // Nhiều tệp thánh ca gõ lời ngay vào ô tiêu đề.
                parts = [heading.text]
            }
            let text = parts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                empty += 1
                continue
            }
            // Dòng trống trong cùng một trang PPTX không được tách trang lời.
            let lines = text.split(separator: "\n").map(String.init).filter { !$0.trimmingSpaces().isEmpty }
            blocks.append(lines.joined(separator: "\n"))
        }
        if empty > 0 {
            warnings.append(
                ImportWarning(filename: filename, message: UIText.s("Bỏ %@ trang không có chữ.", "\(empty)")))
        }
        guard !blocks.isEmpty else {
            throw ImportError.invalidContent(
                filename: filename,
                reason: UIText.t("không có chữ nào để thành lời bài hát. Bạn thử cách \"Giữ nguyên hình\"."))
        }
        var parsed = LyricsText.parse(blocks.joined(separator: "\n\n"))
        guard !parsed.sections.isEmpty else { throw ImportError.empty(filename: filename) }
        if parsed.title == nil, let title {
            parsed.title = title
        }
        for issue in parsed.issues {
            warnings.append(ImportWarning(filename: filename, message: issue.message))
        }
        let presentation = parsed.makePresentation(fallbackTitle: filename.deletingFileExtension, now: now)
        return ImportOutcome(presentations: [presentation], warnings: warnings)
    }

    /// Đọc và chuyển một tệp; mọi lỗi thành ``ImportFileResult`` thất bại, không ném.
    public static func importFile(at url: URL, now: Date = Date()) -> ImportFileResult {
        let filename = url.lastPathComponent
        do {
            let deck = try PPTXReader().read(at: url)
            return ImportFileResult(filename: filename, result: .success(try importOutcome(from: deck, now: now)))
        } catch let error as ImportError {
            return ImportFileResult(filename: filename, result: .failure(error))
        } catch {
            let wrapped = ImportError.invalidContent(filename: filename, reason: "\(error)")
            return ImportFileResult(filename: filename, result: .failure(wrapped))
        }
    }
}

/// Ghép tên trang, ghi chú, trang ẩn của tệp PPTX vào bộ trình chiếu ảnh dựng từ PDF xuất ra (chế độ "Giữ nguyên
/// hình", TN.1 mục 4). Thuần, test được trên Linux.
public enum PPTXPageMatch {
    /// Kết quả ghép.
    public enum Outcome: Sendable, Equatable {
        /// Mỗi trang PDF ứng với trang PPTX này (theo thứ tự).
        case matched([PPTXSlide])
        /// Số trang lệch, không ghép được.
        case mismatch(pdfPages: Int, slides: Int)
    }

    /// PDF có đủ mọi trang (kể cả trang ẩn) thì ghép thẳng; PDF chỉ có trang không ẩn thì ghép theo trang không ẩn.
    public static func match(pdfPageCount: Int, deck: PPTXDeck) -> Outcome {
        if pdfPageCount == deck.slides.count { return .matched(deck.slides) }
        let visible = deck.visibleSlides
        if pdfPageCount == visible.count { return .matched(visible) }
        return .mismatch(pdfPages: pdfPageCount, slides: deck.slides.count)
    }

    /// Đặt `label` (tiêu đề), `notes` (ghi chú diễn giả), `enabled` (trang ẩn tắt) cho các trang của `presentation`
    /// theo thứ tự, và trả cảnh báo theo trang (video, âm thanh, biểu đồ... không giữ được; số trang lệch).
    public static func apply(
        _ deck: PPTXDeck, to presentation: inout Presentation
    ) -> [ImportWarning] {
        var warnings: [ImportWarning] = []
        let pageCount = presentation.slideCount
        switch match(pdfPageCount: pageCount, deck: deck) {
        case .mismatch(let pages, let slides):
            let message =
                UIText.s(
                    "Bản xuất có %@ trang mà tệp có %@ trang; Hệ thống không ghép được tên trang và ghi chú.",
                    "\(pages)", "\(slides)")
            warnings.append(ImportWarning(filename: deck.filename, message: message))
        case .matched(let sources):
            var index = 0
            for group in presentation.groups.indices {
                for slide in presentation.groups[group].slides.indices {
                    let source = sources[index]
                    index += 1
                    presentation.groups[group].slides[slide].label = source.title
                    presentation.groups[group].slides[slide].notes = source.notes
                    if source.isHidden {
                        presentation.groups[group].slides[slide].enabled = false
                    }
                }
            }
        }
        for slide in deck.slides where !slide.unsupportedParts.isEmpty && !slide.isHidden {
            let parts = slide.unsupportedParts
            var message = UIText.s("Có %@; trang lên màn thành ảnh tĩnh", parts.joined(separator: ", "))
            if slide.hasVideo || slide.hasAudio {
                message += UIText.t(", bạn thêm video hoặc âm thanh từ khung Media")
            }
            let location = "trang \(slide.number)"
            warnings.append(ImportWarning(filename: deck.filename, location: location, message: message + "."))
        }
        return warnings
    }
}
