import CoreModel
import Foundation

/// Chỗ đứng của một trang trong chữ, do bộ phân tích ghi lại. Số dòng đếm từ 0, theo văn bản đã chuẩn hoá (chuẩn hoá
/// không đổi số dòng).
struct PageTrace: Sendable, Hashable {
    /// Đoạn chứa trang, theo chỗ xuất hiện trong chữ.
    var section: Int
    /// Vị trí của trang trong đoạn.
    var page: Int
    /// Các dòng của trang; đoạn chỉ có dòng nhãn thì là chính dòng đó.
    var lines: ClosedRange<Int>
    /// Dòng nhãn đứng riêng phía trên, chỉ ở trang đầu của đoạn.
    var labelLine: Int?
}

/// Nối ô soạn dạng văn bản với các trang chiếu (T1.32 mục 3.3): con trỏ ở khối nào thì ra trang nào, chọn trang nào thì
/// ra khối chữ nào. Tách khối và khớp trang bằng đúng luật của ``LyricsText``, ``LyricsMerge`` (bài hát) và
/// ``ContentText`` (bộ Nội dung), không có bộ tách thứ hai.
///
/// Vị trí trong chữ tính bằng đơn vị UTF-16 của chuỗi gốc, dùng thẳng được với `NSRange` của ô soạn.
public struct SlideTextMap: Sendable, Hashable {
    /// Một khối chữ thành một trang.
    public struct Block: Sendable, Hashable {
        /// Chữ của trang, từ đầu dòng đầu tới cuối dòng cuối (không gồm dấu xuống dòng cuối). Đoạn chỉ có dòng nhãn
        /// thì là dòng nhãn.
        public var range: Range<Int>
        /// Chỗ khối bắt đầu nhận con trỏ: đầu dòng nhãn đứng ngay trên, không có thì đầu ``range``.
        public var start: Int
        /// Trang ứng với khối; `nil` khi chữ vừa gõ chưa thành trang.
        public var slideID: UUID?

        public init(range: Range<Int>, start: Int, slideID: UUID?) {
            self.range = range
            self.start = start
            self.slideID = slideID
        }
    }

    /// Các khối theo thứ tự trong chữ.
    public var blocks: [Block]

    public init(blocks: [Block] = []) {
        self.blocks = blocks
    }

    /// Bản đồ của `text` theo `presentation`. Chữ chưa kịp hợp nhất thì khối thừa có `slideID` là `nil`.
    public init(text: String, presentation: Presentation) {
        let traces: [PageTrace]
        /// Mã các trang có chữ của từng đoạn trong chữ, theo thứ tự.
        let slides: [[UUID]]
        if presentation.kind == .song {
            let parsed = LyricsText.parseTracingPages(text)
            traces = parsed.traces
            slides = Self.lyricsSlides(parsed.lyrics, in: presentation)
        } else {
            let parsed = ContentText.parseTracingPages(text)
            traces = parsed.traces
            slides = Self.contentSlides(parsed.sections, in: presentation)
        }
        let lines = Self.lineRanges(text)
        blocks = traces.compactMap { trace in
            guard lines.indices.contains(trace.lines.lowerBound), lines.indices.contains(trace.lines.upperBound) else {
                return nil
            }
            let range = lines[trace.lines.lowerBound].lowerBound..<lines[trace.lines.upperBound].upperBound
            var start = range.lowerBound
            if let label = trace.labelLine, lines.indices.contains(label) { start = lines[label].lowerBound }
            var slideID: UUID?
            if slides.indices.contains(trace.section), slides[trace.section].indices.contains(trace.page) {
                slideID = slides[trace.section][trace.page]
            }
            return Block(range: range, start: start, slideID: slideID)
        }
    }

    /// Khối chứa con trỏ ở `offset`. Con trỏ ở dòng trống giữa hai khối thì là khối phía trên; ở phần đầu bài (tiêu
    /// đề, tác giả) thì `nil`.
    public func block(at offset: Int) -> Block? {
        var low = 0
        var high = blocks.count
        while low < high {
            let middle = (low + high) / 2
            if blocks[middle].start <= offset { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? blocks[low - 1] : nil
    }

    /// Khối của trang `slideID`; đoạn chép lại nhiều lần thì là lần đầu. Trang không có chữ thì `nil`.
    public func block(for slideID: UUID) -> Block? {
        blocks.first { $0.slideID == slideID }
    }

    // MARK: - Nội bộ

    private static func lyricsSlides(_ parsed: ParsedLyrics, in presentation: Presentation) -> [[UUID]] {
        // Đoạn chép lại chỉ để hát lại thì ra trang của lần chép đầu.
        var firstGroup: [Int: Int] = [:]
        return LyricsMerge.matches(of: parsed, in: presentation).map { match in
            if let group = match.group, firstGroup[match.section] == nil { firstGroup[match.section] = group }
            guard let index = match.group ?? firstGroup[match.section] else { return [] }
            let group = presentation.groups[index]
            return LyricsMerge.writtenSlides(of: group).map { group.slides[$0].id }
        }
    }

    private static func contentSlides(_ sections: [ContentText.Section], in presentation: Presentation) -> [[UUID]] {
        var used = Set<Int>()
        return sections.map { section in
            guard let index = ContentText.matchGroup(section, in: presentation.groups, used: used) else { return [] }
            used.insert(index)
            let group = presentation.groups[index]
            return ContentText.writtenSlides(of: group).map { group.slides[$0].id }
        }
    }

    /// Khoảng UTF-16 của từng dòng trong chuỗi gốc, không gồm dấu xuống dòng. Xuống dòng là LF, CR hoặc CRLF, đúng như
    /// `VietText.normalize` rồi `splitLines`.
    static func lineRanges(_ text: String) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var start = 0
        var offset = 0
        var previousWasCR = false
        for unit in text.utf16 {
            if unit == 0x0A, previousWasCR {
                // Phần LF của CRLF: dòng đã kết thúc ở CR.
                start = offset + 1
            } else if unit == 0x0A || unit == 0x0D {
                ranges.append(start..<offset)
                start = offset + 1
            }
            previousWasCR = unit == 0x0D
            offset += 1
        }
        ranges.append(start..<offset)
        return ranges
    }
}
