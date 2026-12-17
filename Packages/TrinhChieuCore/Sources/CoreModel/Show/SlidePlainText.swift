import Foundation

extension Slide {
    /// Chữ của mọi phần tử chữ trên trang (NFC), mỗi phần tử một dòng, bỏ phần tử rỗng. Không gồm ghi chú trang hay
    /// nhãn: dùng chung cho Màn hình nhắc, remote web và trang hội chúng (TI.1).
    public var plainText: String {
        var lines: [String] = []
        for case .text(let element) in elements {
            let text = element.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                lines.append(text.precomposedStringWithCanonicalMapping)
            }
        }
        return lines.joined(separator: "\n")
    }
}
