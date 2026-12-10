import Foundation

/// Câu đang được nói tới gần nhất: mốc để hiểu địa chỉ nối tiếp không có tên sách ("câu 17", "chương sau").
public struct ReferenceAnchor: Sendable, Hashable, Codable {
    /// Mốc đến từ đâu: địa chỉ nghe được, câu đọc nguyên văn, gợi ý người trực đã bấm, hay câu đang trên màn.
    public enum Source: String, Sendable, Codable { case spoken, quote, accepted, onAir }

    /// Mã sách OSIS.
    public var book: String
    public var chapter: Int
    /// Câu cuối của địa chỉ mốc; nil khi mốc là cả chương.
    public var lastVerse: Int?
    /// Giây của phiên, cùng thang với `SourceUnit.startTime`.
    public var setAt: TimeInterval
    public var source: Source

    public init(book: String, chapter: Int, lastVerse: Int?, setAt: TimeInterval, source: Source) {
        self.book = book
        self.chapter = chapter
        self.lastVerse = lastVerse
        self.setAt = setAt
        self.source = source
    }
}
