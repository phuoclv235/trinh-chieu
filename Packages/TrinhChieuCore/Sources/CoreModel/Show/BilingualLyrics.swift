import Foundation

/// Lời song ngữ (sự kiện 2026-12-03, chưa đổi định dạng tệp): trong ô chữ của trang, một dòng chỉ có `//` tách lời
/// chính (trên) và lời dịch (dưới). Trang có dấu tách thì chiếu hai khối: lời chính ở phần trên của khung, lời dịch
/// nhỏ hơn và dịu hơn ở phần dưới. Không có dấu tách, hoặc một bên rỗng, thì chiếu như cũ.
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
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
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
