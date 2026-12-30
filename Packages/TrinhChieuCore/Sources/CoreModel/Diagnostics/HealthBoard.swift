import Foundation

/// Phần thuần của Bảng Tình trạng (TR.9 mục 2, mẫu `design/diagnostics.html` mục 1): từ sổ sự kiện và số đo sức khoẻ
/// dựng các hàng thiết bị có dải nhịp 10 phút, kết luận đầu bảng, các ô sức khoẻ máy và dòng thời gian. Không đọc
/// đồng hồ: `now` truyền vào, test được trên Linux.
public enum HealthBoard {
    /// Dải nhịp: 60 vạch, mỗi vạch 10 giây.
    public static let bucketCount = 60
    public static let bucketSeconds: TimeInterval = 10
    /// Còn rớt trong quãng này thì hàng vẫn là "Chập chờn".
    public static let flappingHold: TimeInterval = 120

    /// Một vạch của dải nhịp.
    public enum Mark: Sendable, Hashable {
        /// Có mặt.
        case present
        /// Vắng trong vạch này.
        case absent
        /// Đang chập chờn hay vừa nối lại.
        case unsteady
        /// Chưa có dữ liệu (trước lúc mở app).
        case unknown
    }

    public enum Level: Int, Sendable, Hashable, Comparable {
        case ok = 0
        case attention = 1
        case problem = 2

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Một hàng thiết bị.
    public struct DeviceRow: Sendable, Hashable, Identifiable {
        public var role: DeviceRole
        public var level: Level
        /// "Ổn", "Vắng", "Chập chờn", "Có lại 09:21".
        public var status: String
        /// Số lần rớt từ lúc mở app.
        public var drops: Int
        public var marks: [Mark]
        /// Lời khuyên khi hàng không ổn.
        public var hint: String?

        public var id: DeviceRole { role }
    }

    /// Kết luận đầu bảng.
    public struct Verdict: Sendable, Hashable {
        public var level: Level
        /// "Mọi thứ ổn" hay "2 việc cần xem".
        public var title: String
        /// Tên các việc, cách nhau bằng " · ".
        public var detail: String
    }

    /// Các vai luôn hiện trên bảng (đã nối vào sổ); vai khác hiện khi có sự kiện.
    public static let alwaysShown: [DeviceRole] = [.display, .audioOutput]

    /// Dựng các hàng thiết bị từ sự kiện (cũ trước) của lần chạy này.
    public static func devices(
        events: [DiagnosticEvent], launchedAt: Date, now: Date, timeZone: TimeZone = .current
    ) -> [DeviceRow] {
        let ordered = events.sorted { $0.at < $1.at }
        var seen = Set(alwaysShown)
        for event in ordered { if let role = event.role { seen.insert(role) } }
        return DeviceRole.allCases.filter(seen.contains).map { role in
            row(
                role: role, events: ordered.filter { $0.role == role }, launchedAt: launchedAt, now: now,
                timeZone: timeZone)
        }
    }

    private enum Presence { case present, absent }

    static func row(
        role: DeviceRole, events: [DiagnosticEvent], launchedAt: Date, now: Date, timeZone: TimeZone
    ) -> DeviceRow {
        // Các quãng vắng [mất, có lại) và các mốc chập chờn.
        var gaps: [(start: Date, end: Date?)] = []
        var flapping: [Date] = []
        var drops = 0
        var lastBack: Date?
        for event in events where event.at >= launchedAt {
            if event.code == role.lostCode {
                drops += event.count
                if gaps.last.map({ $0.end != nil }) ?? true { gaps.append((event.at, nil)) }
            } else if event.code == role.backCode {
                if let last = gaps.last, last.end == nil {
                    gaps[gaps.count - 1].end = event.at
                } else if let duration = event.duration, duration > 0 {
                    // Sự kiện mất bị gộp hay bị bỏ: dựng lại quãng vắng từ thời lượng.
                    gaps.append((event.at.addingTimeInterval(-duration), event.at))
                }
                lastBack = event.at
            } else if event.code == role.flappingCode {
                flapping.append(event.at)
                drops = max(drops, event.count)
            }
        }
        let absentNow = gaps.last.map { $0.end == nil } ?? false
        let recentFlap = flapping.last.map { now.timeIntervalSince($0) < flappingHold } ?? false
        let recentDrops = gaps.filter { now.timeIntervalSince($0.start) < flappingHold }.count

        var marks: [Mark] = []
        let windowStart = now.addingTimeInterval(-Double(bucketCount) * bucketSeconds)
        for index in 0..<bucketCount {
            let start = windowStart.addingTimeInterval(Double(index) * bucketSeconds)
            let end = start.addingTimeInterval(bucketSeconds)
            if end <= launchedAt {
                marks.append(.unknown)
                continue
            }
            let absent = gaps.contains { gap in gap.start < end && (gap.end ?? now) > start }
            let unsteady = flapping.contains { $0 >= start && $0 < end }
            marks.append(absent ? .absent : (unsteady ? .unsteady : .present))
        }

        let level: Level
        let status: String
        var hint: String?
        if absentNow {
            level = .problem
            status = UIText.t("Vắng")
            hint = Self.absentHint(role)
        } else if recentFlap || recentDrops >= 3 {
            level = .attention
            status = UIText.t("Chập chờn")
            hint = UIText.s(
                "Rớt %@ lần gần đây. Kiểm dây và cổng bộ chia; nên cắm thẳng vào máy.", "\(max(recentDrops, 3))")
        } else if let lastBack, drops > 0 {
            level = .ok
            status = UIText.s("Có lại %@", clock(lastBack, timeZone, seconds: false))
        } else {
            level = .ok
            status = UIText.t("Ổn")
        }
        return DeviceRow(role: role, level: level, status: status, drops: drops, marks: marks, hint: hint)
    }

    /// Kết luận đầu bảng: số việc cần xem (thiết bị không ổn, cảnh báo sức khoẻ máy còn hiệu lực).
    public static func verdict(devices: [DeviceRow], health: [MetricRow]) -> Verdict {
        let issues =
            devices.filter { $0.level > .ok }.map { "\($0.role.localizedName): \($0.status.lowercased())" }
            + health.filter { $0.level > .ok }.map(\.title)
        let level = max(
            devices.map(\.level).max() ?? .ok, health.map(\.level).max() ?? .ok)
        if issues.isEmpty {
            return Verdict(
                level: .ok, title: UIText.t("Mọi thứ ổn"), detail: UIText.t("Thiết bị và máy đang chạy bình thường"))
        }
        return Verdict(
            level: level, title: UIText.s("%@ việc cần xem", "\(issues.count)"),
            detail: issues.joined(separator: " · "))
    }

    /// Một ô sức khoẻ máy.
    public struct MetricRow: Sendable, Hashable, Identifiable {
        public var id: String
        public var title: String
        public var value: String
        public var detail: String?
        public var level: Level
    }

    /// Các ô sức khoẻ máy từ số đo gần nhất và sự kiện của lần chạy này.
    public static func metrics(
        samples: [HealthSample], events: [DiagnosticEvent], now: Date,
        timeZone: TimeZone = .current
    ) -> [MetricRow] {
        let ordered = samples.sorted { $0.at < $1.at }
        var rows: [MetricRow] = []
        let latest = ordered.last.flatMap { now.timeIntervalSince($0.at) < 60 ? $0 : nil }

        // Khung hình từng đầu ra: số khung rớt trong 1 phút qua (từ các số đo 10 giây).
        let lastMinute = ordered.filter { now.timeIntervalSince($0.at) < 60 }
        for (key, name) in frameOutputs {
            let dropped = lastMinute.reduce(0) { $0 + ($1.droppedFrames?[key] ?? 0) }
            let everDropped = ordered.contains { ($0.droppedFrames?[key] ?? 0) > 0 }
            guard dropped > 0 || (key == "program" && !ordered.isEmpty) || everDropped else { continue }
            rows.append(
                MetricRow(
                    id: "frames-\(key)", title: UIText.s("Khung hình %@", name),
                    value: dropped == 0 ? UIText.t("đều") : UIText.s("rớt %@", "\(dropped)"),
                    detail: UIText.s("Rớt %@ khung trong 1 phút qua", "\(dropped)"),
                    level: dropped >= droppedFramesAttention ? .attention : .ok))
        }

        // Màn điều khiển: lần khựng gần nhất.
        let hitches = events.filter { $0.code == .diagHitch || $0.code == .diagStall }
        if let last = hitches.max(by: { $0.at < $1.at }) {
            let recentStall = last.code == .diagStall && now.timeIntervalSince(last.at) < 600
            rows.append(
                MetricRow(
                    id: "ui", title: UIText.t("Màn điều khiển"),
                    value: recentStall ? UIText.t("vừa đứng") : UIText.t("mượt"),
                    detail: UIText.s(
                        "Lần khựng gần nhất %@ giây lúc %@", DiagnosticSummary.number(last.duration ?? 0),
                        clock(last.at, timeZone, seconds: false)),
                    level: recentStall ? .attention : .ok))
        } else {
            rows.append(
                MetricRow(id: "ui", title: UIText.t("Màn điều khiển"), value: UIText.t("mượt"), detail: nil, level: .ok)
            )
        }

        // Bộ nhớ: giá trị gần nhất, độ dốc 20 phút; cảnh báo khi có báo tăng đều hay gần hết bộ nhớ.
        if let latest {
            let growth = events.last { $0.code == .diagMemoryGrowth }
            let high = events.last { $0.code == .diagMemoryHigh }
            var detail: String?
            var level = Level.ok
            if let high, now.timeIntervalSince(high.at) < 1_800 {
                level = .problem
                detail = UIText.t("App dùng gần hết bộ nhớ máy. Giữa hai mục, thoát và mở lại app.")
            } else if let growth, now.timeIntervalSince(growth.at) < 3_600 {
                level = .attention
                detail = UIText.s(
                    "Tăng đều %@ MB mỗi phút. Chưa ảnh hưởng buổi này; hãy xuất gói chẩn đoán sau buổi.",
                    DiagnosticSummary.number(growth.value ?? 0))
            }
            rows.append(
                MetricRow(
                    id: "memory", title: UIText.t("Bộ nhớ"), value: memoryText(latest.footprintMB), detail: detail,
                    level: level))
            if let cpu = latest.cpuPercent {
                rows.append(
                    MetricRow(
                        id: "cpu", title: UIText.t("CPU của Hệ thống"), value: "\(Int(saturating: cpu.rounded()))%",
                        detail: nil, level: .ok))
            }
            if let thermal = latest.thermal {
                rows.append(
                    MetricRow(
                        id: "thermal", title: UIText.t("Nhiệt máy"), value: thermal.vietnameseName,
                        detail: thermal >= .serious ? UIText.t("Cho máy thoáng khí, tắt việc nền không cần.") : nil,
                        level: thermal >= .serious ? .attention : .ok))
            }
            if let disk = latest.diskFreeGB {
                let low = disk < HealthWatch.diskLowGB
                rows.append(
                    MetricRow(
                        id: "disk", title: UIText.t("Đĩa trống (ổ thư viện)"),
                        value: Self.diskText(disk),
                        detail: low ? UIText.t("Dọn bớt tệp hay chọn ổ khác cho thư viện, bản ghi hình.") : nil,
                        level: low ? .attention : .ok))
            }
        } else {
            rows.append(
                MetricRow(
                    id: "memory", title: UIText.t("Bộ nhớ"), value: "–",
                    detail: UIText.t("Số đo đầu tiên có sau 10 giây"), level: .ok))
        }
        return rows
    }

    /// Đầu ra có khung hình đếm được (khoá `droppedFrames` của ``HealthSample`` là `OutputRole.rawValue`).
    static let frameOutputs: [(key: String, name: String)] = [
        ("program", UIText.t("Màn LED")), ("stage", UIText.t("Màn hình nhắc")), ("broadcast", UIText.t("Cửa sổ phát")),
    ]
    /// Từ số này khung rớt trong một phút thì ô khung hình thành cần xem (khoảng nửa giây hình ở 60 khung).
    public static let droppedFramesAttention = 30

    /// Bộ lọc của dòng thời gian (mẫu: "Tất cả", "Cảnh báo và lỗi", "Chỉ lỗi").
    public enum TimelineFilter: String, Sendable, Hashable, CaseIterable {
        case all
        case warnings
        case errors

        public func includes(_ event: DiagnosticEvent) -> Bool {
            switch self {
            case .all: return true
            case .warnings: return event.severity >= .warning || event.code == .diagMark
            case .errors: return event.severity == .error || event.code == .diagMark
            }
        }
    }

    /// Một dòng của dòng thời gian, mới nhất trước.
    public struct TimelineRow: Sendable, Hashable, Identifiable {
        public var id: String
        public var time: String
        public var code: String
        public var severity: EventSeverity
        public var isMark: Bool
        public var text: String
        public var action: String
    }

    public static func timeline(
        _ events: [DiagnosticEvent], filter: TimelineFilter, limit: Int = 300, timeZone: TimeZone = .current
    ) -> [TimelineRow] {
        events.sorted { $0.at > $1.at }.filter(filter.includes).prefix(limit).enumerated().map { index, event in
            let definition = EventCatalog.definition(for: event.code)
            let english = UIText.isEnglish
            var text = event.text(english: english)
            if let role = event.role, event.code == role.backCode, let duration = event.duration {
                text += " " + UIText.s("(vắng %@ giây)", DiagnosticSummary.number(duration))
            }
            if event.count > 1 { text += " " + UIText.s("× %@", "\(event.count)") }
            return TimelineRow(
                id: "\(event.at.timeIntervalSince1970)-\(event.code.rawValue)-\(index)",
                time: clock(event.at, timeZone, seconds: true), code: event.code.rawValue, severity: event.severity,
                isMark: event.code == .diagMark, text: text, action: definition?.action(english: english) ?? "")
        }
    }

    /// Cảnh báo gộp một dòng khi một vai chập chờn (mẫu mục 2, dòng trên).
    public static func flappingWarning(role: DeviceRole, drops: Int, minutes: Int) -> String {
        UIText.s(
            "%@ chập chờn: rớt %@ lần trong %@ phút. Kiểm dây và cổng bộ chia.", role.localizedName.capitalizedFirst,
            "\(drops)", "\(max(1, minutes))")
    }

    /// Gợi ý cho hàng đang vắng. Ổ, mạng, máy con, Cầu nối Zoom không "cắm lại là gắn đúng vai cũ" như màn hay loa,
    /// nên có câu riêng (Mac Studio 26/12: hàng ổ thư viện dùng câu chung).
    static func absentHint(_ role: DeviceRole) -> String {
        switch role {
        case .libraryDrive:
            return UIText.t("Kiểm dây và nguồn của ổ, hay mạng tới NAS; gắn lại là Hệ thống tự theo dõi thư viện tiếp.")
        case .network:
            return UIText.t("Kiểm Wi-Fi hay dây mạng; có mạng lại là các dịch vụ tự nối lại.")
        case .node:
            return UIText.t("Kiểm máy con còn mở app và cùng mạng; nối lại là máy con tự đồng bộ tiếp.")
        case .zoomBridge:
            return UIText.t("Hệ thống đang chờ Cầu nối Zoom chạy lại; vẫn vắng thì mở Bảng Zoom để kiểm.")
        default:
            return UIText.t("Kiểm dây và nguồn của thiết bị; cắm lại là Hệ thống tự gắn đúng vai cũ.")
        }
    }

    /// Đĩa trống: dưới 1 GB thì hiện MB, để 46 MB không thành "0 GB" (Mac Studio 26/12).
    static func diskText(_ gigabytes: Double) -> String {
        gigabytes >= 1
            ? "\(DiagnosticSummary.number(gigabytes)) GB"
            : "\(Int(saturating: (gigabytes * 1_024).rounded())) MB"
    }

    static func memoryText(_ megabytes: Double) -> String {
        megabytes >= 1_024
            ? "\(DiagnosticSummary.number((megabytes / 1_024 * 100).rounded() / 100)) GB"
            : "\(Int(saturating: megabytes.rounded())) MB"
    }

    static func clock(_ date: Date, _ timeZone: TimeZone, seconds: Bool) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        func pad(_ value: Int?) -> String {
            let text = String(value ?? 0)
            return text.count < 2 ? "0" + text : text
        }
        let base = "\(pad(parts.hour)):\(pad(parts.minute))"
        return seconds ? base + ":\(pad(parts.second))" : base
    }
}

extension String {
    /// Viết hoa chữ đầu (tên vai đứng đầu câu).
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
