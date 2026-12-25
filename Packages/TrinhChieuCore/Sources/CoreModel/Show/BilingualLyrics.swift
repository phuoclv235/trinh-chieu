import Foundation
import Synchronization

/// Lời song ngữ (sự kiện 2026-12-03, chưa đổi định dạng tệp): trong ô chữ của trang, một dòng chỉ có `//` tách lời
/// chính (trên) và lời dịch (dưới). Trang có dấu tách thì chiếu hai khối liền nhau: lời chính ở trên, lời dịch nhỏ hơn
/// và dịu hơn ở dưới. Cả cụm hai khối đặt theo căn dọc của Mẫu (trên, giữa, dưới khung) như trang một ngôn ngữ
/// (Phuoc 2026-12-23: "nếu có tiếng Anh thì không đi theo template… bị giữ ở giữa màn"). Không có dấu tách, hoặc
/// một bên rỗng, thì chiếu như cũ.
public enum BilingualLyrics {
    /// Dòng tách lời chính và lời dịch (bỏ khoảng trắng hai đầu).
    public static let separator = "//"
    /// Phần chiều cao khung dành cho lời chính; lời dịch lấy phần còn lại.
    public static let mainShare = 0.58
    /// Cỡ chữ lời dịch so với lời chính.
    public static let translationScale = 0.7
    /// Độ đậm màu lời dịch so với lời chính.
    public static let translationOpacity = 0.74
    /// Khoảng hở giữa hai khối, theo cỡ chữ lời chính (Phuoc 2026-12-10: "Chữ Việt - Anh bị dính nhau"). Hai khối
    /// căn sát vạch giữa theo độ cao (ascent) và độ sâu (descent) mà phông khai báo; nhiều phông trình bày khai báo
    /// thấp hơn phần dấu tiếng Việt thật (dấu nặng dưới "Ợ", dấu chồng trên "Ẳ"), nên dòng dịch chạm dấu dòng cuối.
    /// Khoảng hở này đủ chứa dấu nặng dưới (khoảng 0,15 cỡ chữ) và vẫn chừa một quãng thở, không phụ thuộc phông.
    public static let gapRatio = 0.35
    /// Khoảng hở không vượt phần này của chiều cao khung, để chữ quá to trong khung thấp không mất chỗ cho lời.
    public static let maxGapShare = 0.2

    /// Lời chính và lời dịch, hoặc `nil` khi không có dòng tách hoặc một bên rỗng. Chỉ dòng tách đầu tiên được dùng.
    public static func split(_ text: String) -> (main: String, translation: String)? {
        // L26: "\r\n" là một ký tự (Character) trong Swift, tách theo "\n" không thấy; dán từ Windows hay web hay có.
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard
            let index = lines.firstIndex(where: {
                $0.trimmingCharacters(in: .whitespaces) == separator
            })
        else { return nil }
        let main = lines[..<index].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let translation = lines[(index + 1)...].joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !main.isEmpty, !translation.isEmpty else { return nil }
        return (main, translation)
    }

    /// Chữ chỉ còn lời chính khi tắt song ngữ (``Presentation/translationHidden``); chữ không song ngữ giữ nguyên.
    public static func mainOnly(_ text: String) -> String {
        split(text)?.main ?? text
    }

    /// Trang có lời song ngữ ở ít nhất một ô chữ.
    public static func hasTranslation(_ slide: Slide) -> Bool {
        slide.elements.contains { element in
            guard case .text(let text) = element else { return false }
            return text.text.contains(separator) && split(text.text) != nil
        }
    }

    /// Bài có ít nhất một trang song ngữ (công tắc song ngữ chỉ có nghĩa với bài này).
    public static func hasTranslation(_ presentation: Presentation) -> Bool {
        presentation.groups.contains { $0.slides.contains(where: hasTranslation) }
    }

    /// Trang chỉ còn lời chính ở mọi ô chữ song ngữ; mã trang, mã phần tử, kiểu chữ, ảnh, nền giữ nguyên.
    public static func withoutTranslation(_ slide: Slide) -> Slide {
        var copy = slide
        copy.elements = slide.elements.map { element in
            guard case .text(var text) = element, let parts = split(text.text) else { return element }
            text.text = parts.main
            return .text(text)
        }
        return copy
    }

    /// Khoảng hở giữa hai khối cho lời chính cỡ `mainFontSize` trong khung cao `frameHeight` (cùng đơn vị khung vẽ).
    public static func gap(mainFontSize: Double, frameHeight: Double) -> Double {
        max(0, min(mainFontSize * gapRatio, frameHeight * maxGapShare)).rounded()
    }

    /// Khung của lời chính (trên) và lời dịch (dưới) trong `frame`, cách nhau ``gap(mainFontSize:frameHeight:)``
    /// chia đều hai bên vạch giữa (vạch giữa vẫn ở `mainShare` chiều cao khung).
    public static func frames(in frame: PixelRect, mainFontSize: Double) -> (main: PixelRect, translation: PixelRect) {
        let divider = (frame.height * mainShare).rounded()
        let spacing = gap(mainFontSize: mainFontSize, frameHeight: frame.height)
        let half = (spacing / 2).rounded(.down)
        let mainHeight = divider - half
        let translationTop = divider + (spacing - half)
        let main = PixelRect(x: frame.x, y: frame.y, width: frame.width, height: mainHeight)
        let translation = PixelRect(
            x: frame.x, y: frame.y + translationTop, width: frame.width, height: frame.height - translationTop)
        return (main, translation)
    }

    // MARK: - Đặt cụm hai khối theo căn dọc của Mẫu

    /// Đo chiều cao tự nhiên (cỡ chữ gốc, chưa co) của một khối chữ khi ngắt dòng trong bề rộng cho trước, cùng đơn vị
    /// khung vẽ. Tầng Mac gắn bộ đo Core Text của lõi dựng hình (``setHeightMeasure(_:)``) để vị trí đúng như trên màn;
    /// chưa gắn (Linux, công cụ dòng lệnh) thì dùng ước lượng ``estimatedHeight(_:width:)``.
    public typealias HeightMeasure = @Sendable (_ block: TextBlock, _ width: Double) -> Double

    /// Bọc hàm trong kiểu có tên. Không để thẳng kiểu hàm làm tham số của `Mutex`: mỗi lần `withLock({ $0 })` trả hàm ra,
    /// trình biên dịch bọc thêm một lớp vào hàm đang cất, gọi nhiều thì chậm dần rồi tràn ngăn xếp (N1, 2026-12-25).
    private struct MeasureBox: Sendable {
        let run: HeightMeasure
    }

    private static let measure = Mutex<MeasureBox?>(nil)

    /// Gắn bộ đo chiều cao chữ (gọi một lần lúc mở app); `nil` trở về ước lượng.
    public static func setHeightMeasure(_ measure: HeightMeasure?) {
        let box = measure.map(MeasureBox.init(run:))
        self.measure.withLock { $0 = box }
    }

    /// Chiều cao tự nhiên của khối theo bộ đo đã gắn, hoặc ước lượng. Bộ đo trả số không hợp lệ thì dùng ước lượng.
    static func naturalHeight(_ block: TextBlock, width: Double) -> Double {
        if let measured = measure.withLock({ $0 })?.run(block, width), measured.isFinite, measured >= 0 {
            return measured.rounded(.up)
        }
        return estimatedHeight(block, width: width).rounded(.up)
    }

    /// Ước lượng chiều cao khi chưa có bộ đo thật: mỗi ký tự rộng khoảng 0,55 cỡ chữ, dòng cao khoảng 1,2 cỡ chữ
    /// nhân giãn dòng; khối cao từ đỉnh dòng đầu tới đáy dòng cuối.
    public static func estimatedHeight(_ block: TextBlock, width: Double) -> Double {
        let size = max(1, block.style.fontSize)
        let glyph = max(1, size * 0.55 + block.style.letterSpacing)
        let perLine = max(1, Int((max(1, width) / glyph).rounded(.down)))
        var lines = block.string.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) {
            $0 + max(1, ($1.count + perLine - 1) / perLine)
        }
        if let maxLines = block.maxLines { lines = min(lines, max(1, maxLines)) }
        guard lines > 0 else { return 0 }
        return size * (1 + 1.2 * max(0.1, block.style.lineHeight) * Double(lines - 1))
    }

    /// Khung của hai khối đã dựng sẵn kiểu (``styles(_:)``) trong `frame`, cụm đặt theo `alignment` của Mẫu: lời chính
    /// lấy toàn bộ phần trên vạch, căn đáy; lời dịch lấy toàn bộ phần dưới, căn đỉnh; vạch đặt sao cho cụm (cao tự
    /// nhiên hai khối cộng khoảng hở) nằm trên, giữa hoặc dưới khung. Mỗi khối có thừa chỗ phía ngoài nên đo lệch
    /// vài điểm ảnh cũng không cắt chữ. Cụm cao hơn khung thì chia theo ``frames(in:mainFontSize:)`` để hai khối tự co.
    public static func frames(
        in frame: PixelRect, main: TextBlock, translation: TextBlock, alignment: VerticalAlignment
    ) -> (main: PixelRect, translation: PixelRect) {
        let spacing = gap(mainFontSize: main.style.fontSize, frameHeight: frame.height)
        let mainHeight = naturalHeight(main, width: frame.width)
        let translationHeight = naturalHeight(translation, width: frame.width)
        let total = mainHeight + spacing + translationHeight
        guard total <= frame.height else {
            return frames(in: frame, mainFontSize: main.style.fontSize)
        }
        let start: Double
        switch alignment {
        case .top: start = 0
        case .middle: start = ((frame.height - total) / 2).rounded()
        case .bottom: start = frame.height - total
        }
        let divider = start + mainHeight
        let translationTop = divider + spacing
        return (
            PixelRect(x: frame.x, y: frame.y, width: frame.width, height: divider),
            PixelRect(
                x: frame.x, y: frame.y + translationTop, width: frame.width, height: frame.height - translationTop)
        )
    }

    /// Kiểu chữ của hai khối: lời chính dồn xuống sát vạch giữa, lời dịch nhỏ hơn, dịu hơn, dồn lên sát vạch giữa.
    public static func styles(_ style: ResolvedTextStyle) -> (main: ResolvedTextStyle, translation: ResolvedTextStyle) {
        var main = style
        main.verticalAlignment = .bottom
        var translation = style
        translation.verticalAlignment = .top
        translation.fontSize = style.fontSize * translationScale
        translation.fontWeight = min(style.fontWeight, 400)
        translation.color.alpha = UInt8((Double(style.color.alpha) * translationOpacity).rounded())
        return (main, translation)
    }
}
