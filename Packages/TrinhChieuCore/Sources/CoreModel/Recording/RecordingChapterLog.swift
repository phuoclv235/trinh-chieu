import Foundation

/// Mốc chương của bản ghi (TG.1): mỗi lần mục chương trình đang lên đổi thì thêm một mốc. `render(part:)` cho văn bản
/// mỗi dòng `00:12:30 Thờ phượng`, dán thẳng được vào mô tả YouTube.
///
/// Quy tắc: mốc đầu của mỗi phần luôn `00:00:00`; hai mốc cách nhau dưới `minimumGap` giây thì giữ mốc sau; tên rỗng
/// thành "Mục N"; bản ghi nhiều phần thì mỗi phần một danh sách, giờ tính lại từ đầu phần (mục đang lên khi sang phần
/// mới thành mốc đầu của phần đó). Giờ tính bằng giây theo cùng một đồng hồ (đồng hồ máy), không cần bắt đầu từ 0.
public struct RecordingChapterLog: Sendable, Hashable {
    public struct Mark: Sendable, Hashable {
        /// Giây kể từ đầu phần.
        public var offset: Double
        public var title: String
        /// Vị trí mục trong chương trình (Z17: hai mục liền nhau trùng tên vẫn là hai chương).
        public var index: Int?

        public init(offset: Double, title: String, index: Int? = nil) {
            self.offset = offset
            self.title = title
            self.index = index
        }
    }

    /// Hai mốc gần hơn mức này (giây) thì mốc trước bị bỏ: bấm qua nhanh nhiều mục không thành chương.
    public static let minimumGap: Double = 10

    /// Mốc của từng phần, phần 1 ở đầu.
    public private(set) var parts: [[Mark]] = []
    private var partStart: Double = 0
    private var lastTime: Double = 0
    private var current: String?
    private var currentIndex: Int?

    public init() {}

    /// Bắt đầu một phần mới (cả phần 1) tại `time`. Mục đang lên (nếu có) thành mốc `00:00:00` của phần.
    public mutating func beginPart(at time: Double) {
        let time = time.isFinite ? max(time, lastTime) : lastTime
        partStart = time
        lastTime = time
        parts.append([])
        if let current {
            parts[parts.count - 1].append(Mark(offset: 0, title: current, index: currentIndex))
        }
    }

    /// Mục chương trình lên tại `time`. `index` đếm từ 0, dùng cho tên "Mục N" khi tên rỗng. Chưa có phần nào thì chỉ
    /// nhớ mục để làm mốc đầu khi phần bắt đầu.
    public mutating func itemChanged(title: String, index: Int, at time: Double) {
        let name = Self.clean(title, index: index)
        current = name
        currentIndex = index
        guard !parts.isEmpty else { return }
        let time = time.isFinite ? max(time, lastTime) : lastTime
        lastTime = time
        let offset = time - partStart
        var marks = parts[parts.count - 1]
        if let last = marks.last, offset - last.offset < Self.minimumGap {
            marks.removeLast()
        }
        if let last = marks.last, last.title == name, last.index == index {
            parts[parts.count - 1] = marks
            return
        }
        marks.append(Mark(offset: offset, title: name, index: index))
        parts[parts.count - 1] = marks
    }

    /// Văn bản của một phần (đếm từ 0), mỗi mốc một dòng; mốc đầu luôn `00:00:00`. Phần không có hay không có mốc: chuỗi
    /// rỗng.
    public func render(part: Int) -> String {
        guard parts.indices.contains(part) else { return "" }
        return parts[part].enumerated().map { position, mark in
            "\(Self.stamp(position == 0 ? 0 : mark.offset)) \(mark.title)"
        }.joined(separator: "\n")
    }

    /// `HH:MM:SS`, giờ có ít nhất hai chữ số (bản ghi dài hơn 99 giờ vẫn đúng).
    static func stamp(_ seconds: Double) -> String {
        let total = seconds.isFinite ? Int(min(max(seconds, 0), 3_600_000_000)) : 0
        let hours = total / 3600
        let minutes = total / 60 % 60
        let rest = total % 60
        let pad = { (value: Int) in value < 10 ? "0\(value)" : "\(value)" }
        return "\(pad(hours)):\(pad(minutes)):\(pad(rest))"
    }

    /// Tên một dòng: xuống dòng và ký tự điều khiển thành dấu cách, gộp khoảng trắng; rỗng thành "Mục N".
    static func clean(_ title: String, index: Int) -> String {
        let flat = String(
            String.UnicodeScalarView(
                title.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : $0 }))
        let words = flat.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.isEmpty ? UIText.s("Mục %@", "\(max(index, 0) + 1)") : words
    }
}
