import CoreModel
import Foundation

/// Tên tệp xuất an toàn trên macOS, Windows, ổ FAT (TN.4).
public enum ExportFileNamer {
    public static let maxBytes = 120

    /// Bỏ `/ \ : * ? " < > |` và ký tự điều khiển, bỏ dấu chấm và dấu cách ở đầu cuối, NFC, giữ dấu tiếng Việt, tối đa
    /// 120 byte UTF-8 (cắt không vỡ ký tự), rỗng thì `fallback`.
    public static func clean(_ name: String, fallback: String) -> String {
        let forbidden: Set<Character> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]
        var result = ""
        var lastWasSpace = false
        for character in name.precomposedStringWithCanonicalMapping {
            let isControl = character.unicodeScalars.contains { $0.properties.generalCategory == .control }
            if forbidden.contains(character) || isControl || character.isWhitespace {
                if !lastWasSpace, !result.isEmpty {
                    result.append(" ")
                    lastWasSpace = true
                }
                continue
            }
            result.append(character)
            lastWasSpace = false
        }
        func trimEnds(_ text: String) -> String {
            var text = Substring(text)
            while let first = text.first, first == "." || first == " " { text = text.dropFirst() }
            while let last = text.last, last == "." || last == " " { text = text.dropLast() }
            return String(text)
        }
        result = trimEnds(result)
        while result.utf8.count > maxBytes, !result.isEmpty {
            result.removeLast()
        }
        result = trimEnds(result)
        return result.isEmpty ? fallback : result
    }

    /// `name.ext`, thêm " 2", " 3"… khi `taken` đã có (so không phân biệt hoa thường).
    public static func unique(_ name: String, extension ext: String, taken: Set<String>) -> String {
        let lowered = Set(taken.map { $0.lowercased() })
        let suffix = ext.isEmpty ? "" : "." + ext
        var candidate = name + suffix
        var number = 2
        while lowered.contains(candidate.lowercased()) {
            candidate = "\(name) \(number)\(suffix)"
            number += 1
        }
        return candidate
    }
}

/// Kế hoạch đặt tên khi xuất ảnh từng trang (TN.4 mục 4.3). Ảnh do phía Mac dựng.
public struct SlideImagePlan: Sendable, Hashable {
    public struct Page: Sendable, Hashable {
        public var slideID: UUID
        /// Thứ tự, từ 1.
        public var index: Int
        public var fileName: String
    }

    public var folderName: String
    public var pages: [Page]

    /// "001 Câu 1.png": số thứ tự 3 chữ số (nhiều hơn 999 trang thì thêm chữ số) + nhãn nhóm + số trang trong nhóm
    /// khi nhóm có nhiều trang. Chỉ trang bật.
    public static func build(_ presentation: Presentation, order: SheetOptions.Order, fileExtension: String)
        -> SlideImagePlan
    {
        let groups = order == .asSung ? presentation.orderedGroups() : presentation.groups
        var entries: [(slideID: UUID, label: String)] = []
        for group in groups {
            let slides = group.slides.filter(\.enabled)
            for (position, slide) in slides.enumerated() {
                var label =
                    presentation.kind == .generic
                    ? (slide.label.map { LyricsText.cleanLines($0).joined(separator: " ") } ?? "")
                    : LyricsText.labelName(group.label)
                if slides.count > 1, presentation.kind != .generic {
                    label += " (\(position + 1))"
                }
                entries.append((slide.id, label))
            }
        }
        let width = max(3, String(entries.count).count)
        var taken: Set<String> = []
        var pages: [Page] = []
        for (offset, entry) in entries.enumerated() {
            let number = String(offset + 1)
            let prefix = String(repeating: "0", count: max(0, width - number.count)) + number
            let base = clean(entry.label.isEmpty ? prefix : "\(prefix) \(entry.label)", fallback: prefix)
            let name = ExportFileNamer.unique(base, extension: fileExtension, taken: taken)
            taken.insert(name)
            pages.append(Page(slideID: entry.slideID, index: offset + 1, fileName: name))
        }
        let folder = ExportFileNamer.clean(presentation.title, fallback: UIText.t("Trang chiếu"))
        return SlideImagePlan(folderName: folder, pages: pages)
    }

    private static func clean(_ name: String, fallback: String) -> String {
        ExportFileNamer.clean(name, fallback: fallback)
    }
}
