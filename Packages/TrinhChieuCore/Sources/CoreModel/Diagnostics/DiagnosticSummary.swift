import Foundation

/// Khoảng thời gian của gói chẩn đoán (mẫu `design/diagnostics.html` mục 3).
public enum DiagnosticBundleRange: String, Sendable, Hashable, CaseIterable {
    /// Từ lúc mở app lần này.
    case session
    case day
    case week

    public var vietnameseName: String {
        switch self {
        case .session: return "Buổi này"
        case .day: return "24 giờ qua"
        case .week: return "7 ngày qua"
        }
    }

    /// Mốc bắt đầu của khoảng; `launchedAt` là lúc mở app lần này.
    public func start(now: Date, launchedAt: Date) -> Date {
        switch self {
        case .session: return min(launchedAt, now)
        case .day: return now.addingTimeInterval(-24 * 60 * 60)
        case .week: return now.addingTimeInterval(-7 * 24 * 60 * 60)
        }
    }
}

/// `TOM-TAT.md` của gói chẩn đoán (TR.9 mục 2.3): tệp đầu tiên, đọc được ngay, người nhận không cần mở JSON.
///
/// Thuần: nhận dữ liệu đã đọc, trả chữ Markdown. Không có tên bài, tên tệp hay tên thiết bị: chỉ mã, vai và con số.
public struct DiagnosticSummary: Sendable {
    public struct Machine: Sendable, Hashable {
        public var appVersion: String
        public var osVersion: String
        /// Kiểu máy (`Mac16,10`), không phải tên máy.
        public var model: String?
        public var memoryGB: Double?
        public var cores: Int?

        public init(
            appVersion: String, osVersion: String, model: String? = nil, memoryGB: Double? = nil, cores: Int? = nil
        ) {
            self.appVersion = appVersion
            self.osVersion = osVersion
            self.model = model
            self.memoryGB = memoryGB
            self.cores = cores
        }
    }

    public var machine: Machine
    public var range: DiagnosticBundleRange
    public var start: Date
    public var end: Date
    public var incidents: [IncidentRecord]
    public var events: [DiagnosticEvent]
    public var samples: [HealthSample]
    /// Số chỗ đã che theo loại (điền sau khi quét các tệp khác).
    public var redactions: [DiagnosticRedactor.Kind: Int]
    /// Số dòng hỏng đã bỏ khi đọc sổ.
    public var skippedLines: Int

    public init(
        machine: Machine, range: DiagnosticBundleRange, start: Date, end: Date, incidents: [IncidentRecord],
        events: [DiagnosticEvent], samples: [HealthSample], redactions: [DiagnosticRedactor.Kind: Int] = [:],
        skippedLines: Int = 0
    ) {
        self.machine = machine
        self.range = range
        self.start = start
        self.end = end
        self.incidents = incidents
        self.events = events
        self.samples = samples
        self.redactions = redactions
        self.skippedLines = skippedLines
    }

    /// Mã xuất hiện nhiều nhất (cộng `count`), nhiều trước; bằng nhau thì theo mã.
    public var topCodes: [(code: EventCode, count: Int)] {
        var totals: [EventCode: Int] = [:]
        for event in events {
            let (sum, overflow) = totals[event.code, default: 0].addingReportingOverflow(event.count)
            totals[event.code] = overflow ? .max : sum
        }
        return totals.map { (code: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.code.rawValue < $1.code.rawValue }
            .prefix(10).map { $0 }
    }

    /// Số lần rớt theo vai, từ sự kiện rớt (gộp `count`) và bản ghi sự cố `deviceLost`, lấy số lớn hơn của hai nguồn.
    public var drops: [(role: DeviceRole, count: Int)] {
        var fromEvents: [DeviceRole: Int] = [:]
        for event in events {
            guard let role = event.role, event.code == role.lostCode else { continue }
            fromEvents[role, default: 0] += event.count
        }
        var fromIncidents: [DeviceRole: Int] = [:]
        for record in incidents where record.kind == .deviceLost {
            guard let role = record.device else { continue }
            fromIncidents[role, default: 0] += max(1, record.count)
        }
        return DeviceRole.allCases.compactMap { role in
            let count = max(fromEvents[role] ?? 0, fromIncidents[role] ?? 0)
            return count > 0 ? (role: role, count: count) : nil
        }
    }

    /// Bộ nhớ đầu, cuối, cao nhất (MB) và độ dốc trung bình (MB mỗi phút) của các mẫu trong khoảng.
    public var memory: (first: Double, last: Double, peak: Double, perMinute: Double?)? {
        let ordered = samples.sorted { $0.at < $1.at }
        guard let first = ordered.first, let last = ordered.last else { return nil }
        let peak = ordered.map(\.footprintMB).max() ?? last.footprintMB
        let minutes = last.at.timeIntervalSince(first.at) / 60
        let rate = minutes >= 1 ? (last.footprintMB - first.footprintMB) / minutes : nil
        return (first.footprintMB, last.footprintMB, peak, rate)
    }

    public func markdown(timeZone: TimeZone = .current) -> String {
        var lines: [String] = []
        lines.append("# Tóm tắt chẩn đoán TrinhChieu")
        lines.append("")
        lines.append("Gói này do Hệ thống tạo trên máy của bạn và không tự gửi đi đâu.")
        lines.append("")
        lines.append("| Mục | Giá trị |")
        lines.append("| --- | --- |")
        lines.append("| Phiên bản | \(machine.appVersion) |")
        lines.append("| macOS | \(machine.osVersion) |")
        if let model = machine.model { lines.append("| Kiểu máy | \(model) |") }
        if let memoryGB = machine.memoryGB { lines.append("| Bộ nhớ máy | \(Self.number(memoryGB)) GB |") }
        if let cores = machine.cores { lines.append("| Số nhân | \(cores) |") }
        lines.append(
            "| Khoảng thời gian | \(range.vietnameseName): \(Self.stamp(start, timeZone)) đến \(Self.stamp(end, timeZone)) |"
        )
        lines.append("")

        lines.append("## Sự cố nghiêm trọng")
        lines.append("")
        let serious = incidents.filter(\.kind.isSerious).sorted { $0.startedAt < $1.startedAt }
        if serious.isEmpty {
            lines.append("Không có.")
        } else {
            lines.append("| Lúc | Loại | Thời lượng | Việc đang chạy |")
            lines.append("| --- | --- | --- | --- |")
            for record in serious.suffix(30) {
                let duration = record.duration.map { "\(Self.number($0)) giây" } ?? ""
                let activity = Self.cell(record.activity ?? "")
                lines.append(
                    "| \(Self.stamp(record.startedAt, timeZone)) | \(record.kind.rawValue) | \(duration) | \(activity) |"
                )
            }
            if serious.count > 30 {
                lines.append("")
                lines.append("Còn \(serious.count - 30) sự cố cũ hơn trong `incidents.jsonl`.")
            }
        }
        lines.append("")

        lines.append("## Thiết bị rớt")
        lines.append("")
        let drops = drops
        if drops.isEmpty {
            lines.append("Không thiết bị nào rớt.")
        } else {
            for drop in drops { lines.append("- \(drop.role.localizedName): \(drop.count) lần") }
        }
        lines.append("")

        lines.append("## Bộ nhớ")
        lines.append("")
        if let memory {
            var text =
                "Đầu khoảng \(Self.number(memory.first)) MB, cuối \(Self.number(memory.last)) MB, cao nhất \(Self.number(memory.peak)) MB"
            if let rate = memory.perMinute { text += ", trung bình \(Self.signed(rate)) MB mỗi phút" }
            lines.append(text + ".")
            if events.contains(where: { $0.code == .diagMemoryGrowth }) {
                lines.append("")
                lines.append("Có báo bộ nhớ tăng đều (`diag-020`) trong khoảng này.")
            }
        } else {
            lines.append("Chưa có số đo sức khoẻ trong khoảng này.")
        }
        lines.append("")

        lines.append("## Mã sự kiện nhiều nhất")
        lines.append("")
        let top = topCodes
        if top.isEmpty {
            lines.append("Chưa có sự kiện.")
        } else {
            lines.append("| Mã | Số lần | Nghĩa |")
            lines.append("| --- | --- | --- |")
            for item in top {
                let meaning = EventCatalog.definition(for: item.code)?.vietnamese ?? "Mã lạ"
                lines.append("| `\(item.code.rawValue)` | \(item.count) | \(meaning) |")
            }
            lines.append("")
            lines.append("Tra nghĩa và cách xử lý của mọi mã ở `docs/ma-su-kien.md`.")
        }
        lines.append("")

        lines.append("## Riêng tư")
        lines.append("")
        let total = redactions.values.reduce(0, +)
        if total == 0 {
            lines.append("Bộ quét không phải che chỗ nào.")
        } else {
            lines.append("Đã che \(total) chỗ trước khi đóng gói:")
            for kind in redactions.keys.sorted() where (redactions[kind] ?? 0) > 0 {
                lines.append("- \(redactions[kind] ?? 0) \(kind.vietnameseName)")
            }
        }
        lines.append("")
        lines.append(
            "Gói không có lời bài hát, câu Kinh Thánh, tên bài, tên tệp, lời phiên dịch, tên người dự Zoom.")
        if skippedLines > 0 {
            lines.append("")
            lines.append("Đã bỏ \(skippedLines) dòng hỏng khi đọc sổ.")
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    private static func stamp(_ date: Date, _ timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func pad(_ value: Int?) -> String {
            let text = String(value ?? 0)
            return text.count < 2 ? "0" + text : text
        }
        return
            "\(parts.year ?? 1970)-\(pad(parts.month))-\(pad(parts.day)) \(pad(parts.hour)):\(pad(parts.minute)):\(pad(parts.second))"
    }

    /// Số thập phân kiểu Việt (dấu phẩy), một chữ số sau dấu phẩy, bỏ `,0`.
    public static func number(_ value: Double) -> String {
        guard value.isFinite else { return "?" }
        let rounded = (value * 10).rounded() / 10
        if rounded == rounded.rounded() { return String(Int(saturating: rounded)) }
        return String(format: "%.1f", rounded).replacingOccurrences(of: ".", with: ",")
    }

    private static func signed(_ value: Double) -> String {
        value > 0 ? "+" + number(value) : number(value)
    }

    /// Ô bảng Markdown: bỏ `|` và xuống dòng.
    private static func cell(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "/").replacingOccurrences(of: "\n", with: " ")
    }
}
