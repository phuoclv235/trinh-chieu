import Foundation

/// Các dòng phụ đề gần nhất cho bảng Phiên dịch, kèm dấu "Đã sửa" (TP.4m mục 3, Phuoc duyệt 2026-12-02 "đồng ý 3").
///
/// Dòng bản dịch đã chốt sớm rồi được sửa (TP.3b) giữ cùng `id` nhưng đổi chữ. Dòng như vậy nháy nền một lần và giữ
/// nhãn "Đã sửa" trong ``labelDuration`` giây; bị sửa lần nữa trong lúc đó thì đếm lại từ đầu, nhưng không nháy quá
/// một lần mỗi ``minFlashInterval`` giây. Kiểu thuần, không đồng hồ riêng: người gọi đưa `now`.
public struct CaptionRevisionTracker: Sendable {
    /// Nhãn "Đã sửa" tự mất sau ngần này giây.
    public static let labelDuration: TimeInterval = 10
    /// Hai lần nháy cách nhau ít nhất ngần này giây.
    public static let minFlashInterval: TimeInterval = 1

    public struct Entry: Sendable, Hashable, Identifiable {
        public var id: UUID
        public var language: CaptionLanguage
        public var text: String
        public var origin: CaptionOrigin
        /// Lần sửa gần nhất; `nil` khi dòng chưa bị sửa.
        public var revisedAt: Date?
        /// Tăng mỗi lần dòng được phép nháy; giao diện nháy khi số này đổi.
        public var flashCount: Int

        public init(
            id: UUID = UUID(), language: CaptionLanguage, text: String, origin: CaptionOrigin = .machine,
            revisedAt: Date? = nil, flashCount: Int = 0
        ) {
            self.id = id
            self.language = language
            self.text = text
            self.origin = origin
            self.revisedAt = revisedAt
            self.flashCount = flashCount
        }

        /// Còn hiện nhãn "Đã sửa" ở thời điểm `now`.
        public func showsRevisedLabel(at now: Date) -> Bool {
            guard let revisedAt else { return false }
            return now.timeIntervalSince(revisedAt) < CaptionRevisionTracker.labelDuration
        }

        /// Thời điểm nhãn "Đã sửa" tự mất; `nil` khi không có nhãn.
        public var labelExpiry: Date? {
            revisedAt.map { $0.addingTimeInterval(CaptionRevisionTracker.labelDuration) }
        }
    }

    /// Số dòng giữ lại cho bảng.
    public let capacity: Int
    public private(set) var entries: [Entry] = []
    /// Chữ đã thấy của từng dòng và lần nháy gần nhất, kể cả dòng vừa rời khung (dòng bị sửa sau khi trôi khỏi màn
    /// không còn trong khung nên không cần nhớ lâu).
    private var known: [UUID: Known] = [:]

    private struct Known: Sendable {
        var text: String
        var revisedAt: Date?
        var lastFlash: Date?
        var flashCount = 0
        var lastSeen: Date
    }

    public init(capacity: Int = 4) {
        self.capacity = max(1, capacity)
    }

    /// Ghi một khung phụ đề đầy đủ. Dòng giữ `id` mà đổi chữ là dòng vừa được sửa.
    public mutating func observe(_ frame: CaptionFrame, at now: Date) {
        var current: [(line: CaptionLine, language: CaptionLanguage)] = []
        for language in frame.lines.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            for line in frame.lines[language] ?? [] where !line.text.allSatisfy(\.isWhitespace) {
                current.append((line, language))
            }
        }
        for (line, _) in current {
            if var seen = known[line.id] {
                if seen.text != line.text {
                    seen.text = line.text
                    seen.revisedAt = now
                    if seen.lastFlash.map({ now.timeIntervalSince($0) >= Self.minFlashInterval }) ?? true {
                        seen.lastFlash = now
                        seen.flashCount += 1
                    }
                }
                seen.lastSeen = now
                known[line.id] = seen
            } else {
                known[line.id] = Known(text: line.text, lastSeen: now)
            }
        }
        // Quên dòng đã rời khung quá lâu để bộ nhớ không lớn dần suốt buổi.
        known = known.filter { now.timeIntervalSince($0.value.lastSeen) < Self.labelDuration * 3 }
        let ordered = current.sorted { lhs, rhs in
            lhs.line.readyAt == rhs.line.readyAt
                ? lhs.language.rawValue < rhs.language.rawValue : lhs.line.readyAt < rhs.line.readyAt
        }
        entries = ordered.suffix(capacity).map { line, language in
            let seen = known[line.id]
            return Entry(
                id: line.id, language: language, text: line.text, origin: line.origin, revisedAt: seen?.revisedAt,
                flashCount: seen?.flashCount ?? 0)
        }
    }

    /// Tắt phiên dịch: quên hết.
    public mutating func reset() {
        entries = []
        known = [:]
    }
}
