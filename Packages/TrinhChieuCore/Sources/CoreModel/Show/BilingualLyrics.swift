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

    /// Khung của lời chính (trên) và lời dịch (dưới) trong `frame`.
    public static func frames(in frame: PixelRect) -> (main: PixelRect, translation: PixelRect) {
        let mainHeight = (frame.height * mainShare).rounded()
        let main = PixelRect(x: frame.x, y: frame.y, width: frame.width, height: mainHeight)
        let translation = PixelRect(
            x: frame.x, y: frame.y + mainHeight, width: frame.width, height: frame.height - mainHeight)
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
