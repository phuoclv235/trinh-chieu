import Foundation

/// Giá trị sống đặt vào ô chữ (TD.5): thẻ dạng `{{clock}}` nằm ngay trong chuỗi chữ. Tên thẻ ASCII, cố định, là hợp
/// đồng trong tệp (`docs/dinh-dang-tep.md`, "Thẻ chữ động"). Thẻ lạ giữ nguyên văn; `\{{` là hai dấu ngoặc thật.
public enum DynamicText {
    /// Một đoạn của chuỗi: chữ thường hoặc thẻ.
    public enum Segment: Sendable, Hashable {
        case text(String)
        case tag(Tag)
    }

    /// Các thẻ.
    public enum Tag: Sendable, Hashable {
        /// Giờ hiện tại, `HH:mm` (mặc định) hoặc `HH:mm:ss`.
        case clock(seconds: Bool)
        case date
        /// Đếm ngược tới giờ bắt đầu của chương trình đang chạy.
        case countdown
        /// Đồng hồ 1 đến 4.
        case timer(Int)
        /// Video còn lại.
        case video
        /// Nhạc còn lại (lớp Âm thanh).
        case audio
        case item
        case next
        case ref
        case slide

        /// Nhịp cần dựng lại cảnh, `nil` khi thẻ chỉ đổi theo trạng thái.
        var refresh: RefreshInterval? {
            switch self {
            case .clock(let seconds):
                return seconds ? .second : .minute
            case .date:
                return .minute
            case .countdown, .timer, .video, .audio:
                return .second
            case .item, .next, .ref, .slide:
                return nil
            }
        }

        init?(name: String) {
            switch name {
            case "clock", "clock:HH:mm":
                self = .clock(seconds: false)
            case "clock:HH:mm:ss":
                self = .clock(seconds: true)
            case "date":
                self = .date
            case "countdown":
                self = .countdown
            case "video":
                self = .video
            case "audio":
                self = .audio
            case "item":
                self = .item
            case "next":
                self = .next
            case "ref":
                self = .ref
            case "slide":
                self = .slide
            default:
                guard name.hasPrefix("timer:"), let slot = Int(name.dropFirst(6)), TimerState.slots.contains(slot)
                else {
                    return nil
                }
                self = .timer(slot)
            }
        }
    }

    /// Nhịp dựng lại cảnh.
    public enum RefreshInterval: Sendable, Comparable {
        case second
        case minute
    }

    /// Tên thẻ dài hơn thì không phải thẻ: giữ chi phí tách chuỗi tuyến tính.
    static let maxTagLength = 32

    /// Chuỗi có thể chứa thẻ (kiểm nhanh trước khi tách).
    public static func mayContainTags(_ text: String) -> Bool {
        text.contains("{{")
    }

    /// Tách chuỗi thành chữ thường và thẻ. Tuyến tính theo độ dài chuỗi, kể cả chuỗi toàn `{`.
    public static func parse(_ text: String) -> [Segment] {
        guard mayContainTags(text) else {
            return text.isEmpty ? [] : [.text(text)]
        }
        let scalars = Array(text.unicodeScalars)
        var segments: [Segment] = []
        var literal = String.UnicodeScalarView()
        var index = 0
        // Vị trí `}}` gần nhất từ `index` trở đi; -1 là chưa tìm, `count` là không còn.
        var close = -1
        func flush() {
            if !literal.isEmpty {
                segments.append(.text(String(literal)))
                literal = String.UnicodeScalarView()
            }
        }
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "\\", index + 2 < scalars.count, scalars[index + 1] == "{", scalars[index + 2] == "{" {
                literal.append("{")
                literal.append("{")
                index += 3
                continue
            }
            guard scalar == "{", index + 1 < scalars.count, scalars[index + 1] == "{" else {
                literal.append(scalar)
                index += 1
                continue
            }
            if close < index + 2 {
                close = Self.findClose(scalars, from: index + 2)
            }
            let nameLength = close - (index + 2)
            guard close < scalars.count, nameLength <= maxTagLength else {
                literal.append(scalar)
                index += 1
                continue
            }
            var name = String.UnicodeScalarView()
            name.append(contentsOf: scalars[(index + 2)..<close])
            guard let tag = Tag(name: String(name)) else {
                literal.append(scalar)
                index += 1
                continue
            }
            flush()
            segments.append(.tag(tag))
            index = close + 2
        }
        flush()
        return segments
    }

    private static func findClose(_ scalars: [Unicode.Scalar], from start: Int) -> Int {
        var position = start
        while position + 1 < scalars.count {
            if scalars[position] == "}", scalars[position + 1] == "}" {
                return position
            }
            position += 1
        }
        return scalars.count
    }

    /// Chuỗi đã thay thẻ bằng giá trị lúc `context.now`. Giá trị chưa có thì chuỗi rỗng.
    public static func resolve(_ text: String, context: DynamicContext) -> String {
        guard mayContainTags(text) else {
            return text
        }
        var result = ""
        for segment in parse(text) {
            switch segment {
            case .text(let value):
                result += value
            case .tag(let tag):
                result += value(of: tag, context: context)
            }
        }
        return result
    }

    /// Nhịp nhanh nhất mà chuỗi cần dựng lại; `nil` khi không có thẻ đổi theo thời gian.
    public static func refreshInterval(_ text: String) -> RefreshInterval? {
        guard mayContainTags(text) else {
            return nil
        }
        var fastest: RefreshInterval?
        for case .tag(let tag) in parse(text) {
            guard let refresh = tag.refresh else {
                continue
            }
            fastest = min(fastest ?? refresh, refresh)
        }
        return fastest
    }

    /// Chuỗi có thẻ thời lượng (đếm số mỗi giây): ô chữ cần chữ số đều.
    public static func hasTimeTags(_ text: String) -> Bool {
        refreshInterval(text) != nil
    }

    static func value(of tag: Tag, context: DynamicContext) -> String {
        switch tag {
        case .clock(let seconds):
            let parts = context.calendar.dateComponents([.hour, .minute, .second], from: context.now)
            var fields = [parts.hour ?? 0, parts.minute ?? 0]
            if seconds {
                fields.append(parts.second ?? 0)
            }
            return fields.map(twoDigits).joined(separator: ":")
        case .date:
            let parts = context.calendar.dateComponents([.weekday, .day, .month, .year], from: context.now)
            let weekday = weekdayName(parts.weekday ?? 1)
            let day = twoDigits(parts.day ?? 1)
            let month = twoDigits(parts.month ?? 1)
            return "\(weekday), \(day)/\(month)/\(parts.year ?? 0)"
        case .countdown:
            guard let start = context.plannedStart else {
                return ""
            }
            return duration(max(0, start.timeIntervalSince(context.now)), roundingUp: true)
        case .timer(let slot):
            guard let timer = context.timers[slot] else {
                return ""
            }
            let value = timer.value(at: context.now, timeZone: context.calendar.timeZone)
            return duration(value, roundingUp: timer.countsDown)
        case .video:
            return context.videoRemaining.map { duration(max(0, $0), roundingUp: true) } ?? ""
        case .audio:
            return context.audioRemaining.map { duration(max(0, $0), roundingUp: true) } ?? ""
        case .item:
            return context.itemTitle ?? ""
        case .next:
            return context.nextTitle ?? ""
        case .ref:
            return context.reference ?? ""
        case .slide:
            guard let position = context.slidePosition else {
                return ""
            }
            return "\(position.index + 1)/\(position.count)"
        }
    }

    /// Thời lượng: từ 1 giờ trở lên `H:MM:SS`, dưới thì `MM:SS`, âm có dấu trừ. Đếm ngược làm tròn lên (còn 0,4 giây
    /// vẫn hiện `00:01`), đếm lên làm tròn xuống. Giá trị không hữu hạn: chuỗi rỗng.
    public static func duration(_ seconds: Double, roundingUp: Bool) -> String {
        guard seconds.isFinite else {
            return ""
        }
        let magnitude = min(abs(seconds), 359_999_999)
        let negative = seconds < 0
        // Số âm (quá giờ): đếm phần đã quá, làm tròn xuống, để `-00:00` không xuất hiện trước giây quá đầu tiên.
        let whole = Int(roundingUp && !negative ? magnitude.rounded(.up) : magnitude.rounded(.down))
        let hours = whole / 3_600
        let minutes = (whole % 3_600) / 60
        let secs = whole % 60
        let clock = "\(twoDigits(minutes)):\(twoDigits(secs))"
        let body = hours > 0 ? "\(hours):" + clock : clock
        return negative && whole > 0 ? "-" + body : body
    }

    static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(max(0, value))" : "\(value)"
    }

    /// Tên thứ theo cách Hội Thánh gọi; `weekday` theo lịch Gregory (1 là Chúa Nhật).
    static func weekdayName(_ weekday: Int) -> String {
        let names = ["Chúa Nhật", "Thứ Hai", "Thứ Ba", "Thứ Tư", "Thứ Năm", "Thứ Sáu", "Thứ Bảy"]
        return names[(max(1, min(7, weekday))) - 1]
    }
}

/// Dữ liệu để tính giá trị các thẻ chữ động lúc dựng cảnh.
public struct DynamicContext: Sendable {
    public var now: Date
    public var calendar: Calendar
    public var timers: [Int: TimerState]
    /// Giờ bắt đầu của chương trình đang chạy (`plannedStart` theo ngày của chương trình).
    public var plannedStart: Date?
    /// Giây còn lại của video đang phát; bộ phát báo về (PR 2). `nil`: chưa biết.
    public var videoRemaining: Double?
    /// Giây còn lại của bản nhạc ở lớp Âm thanh; `nil`: chưa biết.
    public var audioRemaining: Double?
    public var itemTitle: String?
    public var nextTitle: String?
    public var reference: String?
    /// Trang đang chiếu (chỉ số từ 0) trên tổng số trang.
    public var slidePosition: (index: Int, count: Int)?

    public init(
        now: Date, calendar: Calendar, timers: [Int: TimerState] = [:], plannedStart: Date? = nil,
        videoRemaining: Double? = nil, audioRemaining: Double? = nil, itemTitle: String? = nil,
        nextTitle: String? = nil, reference: String? = nil, slidePosition: (index: Int, count: Int)? = nil
    ) {
        self.now = now
        self.calendar = calendar
        self.timers = timers
        self.plannedStart = plannedStart
        self.videoRemaining = videoRemaining
        self.audioRemaining = audioRemaining
        self.itemTitle = itemTitle
        self.nextTitle = nextTitle
        self.reference = reference
        self.slidePosition = slidePosition
    }
}
