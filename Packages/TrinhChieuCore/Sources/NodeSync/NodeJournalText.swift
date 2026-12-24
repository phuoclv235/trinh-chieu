import CoreModel
import Foundation

/// Một dòng của "Nhật ký phòng phụ" hay "Gần đây" (TM.18, mẫu TM.18m): giờ và các phần chữ thường, chữ đậm.
public struct NodeJournalLine: Sendable, Hashable, Identifiable {
    public struct Part: Sendable, Hashable {
        public var text: String
        public var isStrong: Bool

        public init(_ text: String, strong: Bool = false) {
            self.text = text
            isStrong = strong
        }
    }

    /// Theo thứ tự trong danh sách, không trùng.
    public var id: Int
    /// `10:41:25`; rỗng ở dòng cuối của buổi còn đang ghi.
    public var time: String
    public var parts: [Part]

    public var text: String { parts.map(\.text).joined() }
}

extension NodeServiceJournal {
    /// Số dòng "Gần đây" trên thẻ máy con.
    public static let recentCount = 5
    /// Buổi đã hết quá chừng này giây thì thẻ thôi hiện việc của nó.
    static let recentLifetime: TimeInterval = 43_200
    /// Hình hạ trong chừng này giây sau khi đường yếu bắt đầu, hay lúc còn yếu, thì ghi chung một dòng.
    static let weakDropWithin: TimeInterval = 10

    /// Cách ghi: bảng cả buổi (kể cả kéo dài bao lâu) hay "Gần đây" trên thẻ (ngắn).
    private enum Style {
        case service
        case card
    }

    // MARK: - Khối "Nhật ký phòng phụ"

    /// "Chúa Nhật 20/12 · 8:40 đến 11:05"; buổi đang chạy: "Chúa Nhật 20/12 · từ 8:40, đang ghi".
    public func title(timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.weekday, .day, .month], from: startedAt)
        let names = [
            UIText.t("Chúa Nhật"), UIText.t("Thứ Hai"), UIText.t("Thứ Ba"), UIText.t("Thứ Tư"), UIText.t("Thứ Năm"),
            UIText.t("Thứ Sáu"), UIText.t("Thứ Bảy"),
        ]
        let index = (day.weekday ?? 1) - 1
        let name = names.indices.contains(index) ? names[index] : ""
        let start = NodeHostText.shortTime(startedAt, timeZone: timeZone)
        let span = endedAt.map {
            UIText.s("%@ đến %@", "\(start)", "\(NodeHostText.shortTime($0, timeZone: timeZone))")
        }
        return "\(name) \(day.day ?? 0)/\(day.month ?? 0) · " + (span ?? UIText.s("từ %@, đang ghi", "\(start)"))
    }

    /// Các dòng của cả buổi, cũ trước, dòng cuối là tóm tắt. Từ hai máy con trở lên thì mỗi dòng có tên máy đứng đầu.
    public func lines(names: [NodeID: String], timeZone: TimeZone = .current) -> [NodeJournalLine] {
        let nodes = Set(entries.map(\.node))
        var result: [NodeJournalLine] = []
        for id in nodes {
            let name = names[id].map(Self.withoutAddresses) ?? UIText.t("Máy con")
            for (at, order, parts) in described(id, style: .service, name: name) {
                var parts = parts
                if nodes.count > 1, entries[order].kind != .connected {
                    parts.insert(NodeJournalLine.Part("\(name): "), at: 0)
                }
                result.append(NodeJournalLine(id: order, time: "", parts: parts))
                result[result.count - 1].time = NodeHostText.clockTime(at, timeZone: timeZone)
            }
        }
        result.sort { (entries[$0.id].at, $0.id) < (entries[$1.id].at, $1.id) }
        result.append(
            NodeJournalLine(
                id: entries.count, time: endedAt.map { NodeHostText.clockTime($0, timeZone: timeZone) } ?? "",
                parts: [NodeJournalLine.Part(summary)]))
        return result
    }

    /// "Hết buổi · 1 lần mất liên lạc, 1 lần đường yếu, tiếng hụt 0 lần ngoài lúc mất liên lạc".
    public var summary: String {
        func count(_ kind: NodeJournalEntry.Kind) -> Int { entries.filter { $0.kind == kind }.count }
        return (endedAt == nil ? UIText.t("Đang ghi") : UIText.t("Hết buổi"))
            + UIText.s(
                " · %@ lần mất liên lạc, %@ lần đường yếu, tiếng hụt %@ lần ", "\(count(.lost))", "\(count(.weak))",
                "\(count(.audioLost))")
            + UIText.t("ngoài lúc mất liên lạc")
    }

    // MARK: - "Gần đây" trên thẻ máy con

    /// Các việc mới nhất của một máy con, mới trước. Đang mất liên lạc thì máy con không báo gì: hai dòng "Giữ hình cuối" và
    /// "Đang hiện Trang chờ" suy từ độ trễ phát và số giây máy chủ đã đặt cho nó (`holdingAfter` `nil`: không hiện).
    public func recent(
        for node: NodeID, playoutMs: Int, holdingAfter: Int?, now: Date, timeZone: TimeZone = .current
    ) -> [NodeJournalLine] {
        if let endedAt, now.timeIntervalSince(endedAt) > Self.recentLifetime {
            return []
        }
        var items = described(node, style: .card, name: "").map { (at: $0.at, parts: $0.parts) }
        if endedAt == nil,
            let last = entries.last(where: { $0.node == node && ($0.kind == .lost || $0.kind == .restored) }),
            last.kind == .lost
        {
            let quiet = now.timeIntervalSince(last.at)
            let held = Double(max(playoutMs, 0)) / 1000
            if quiet >= held {
                items.append((last.at.addingTimeInterval(held), [.init(UIText.t("Giữ hình cuối, tiếng tắt dần"))]))
            }
            if let holdingAfter, quiet >= Double(holdingAfter) {
                items.append(
                    (
                        last.at.addingTimeInterval(Double(holdingAfter)),
                        [.init(UIText.t("Đang hiện Trang chờ"), strong: true)]
                    ))
            }
        }
        let count = items.count
        return items.suffix(Self.recentCount).reversed().enumerated().map { index, item in
            NodeJournalLine(
                id: count - index, time: NodeHostText.clockTime(item.at, timeZone: timeZone), parts: item.parts)
        }
    }

    // MARK: - Lời

    /// Lời của từng mục của một máy con theo giờ; mục đã gộp vào dòng khác thì không ra.
    private func described(
        _ node: NodeID, style: Style, name: String
    ) -> [(at: Date, order: Int, parts: [NodeJournalLine.Part])] {
        typealias Part = NodeJournalLine.Part
        let own = entries.enumerated().filter { $0.element.node == node }
            .sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }
        var merged = Set<Int>()
        var result: [(at: Date, order: Int, parts: [NodeJournalLine.Part])] = []
        for (index, item) in own.enumerated() where !merged.contains(item.offset) {
            let entry = item.element
            let later = own.dropFirst(index + 1)
            let length = entry.seconds.map(NodeHostText.span)
            let number = entry.value.flatMap(Int.init)
            let isStrong = style == .service
            var parts: [Part]
            switch entry.kind {
            case .connected:
                parts =
                    isStrong
                    ? [Part("\(name) "), Part(UIText.t("đã nối"), strong: true), Part(UIText.t(", đường xa"))]
                    : [Part(UIText.t("Đã nối"))]
            case .lost:
                let back = later.first { $0.element.kind == .lost || $0.element.kind == .restored }?.element
                let seconds = back?.kind == .restored ? back?.seconds : nil
                let text =
                    UIText.t("Mất liên lạc") + (isStrong ? seconds.map { " " + NodeHostText.span($0) } ?? "" : "")
                parts = [Part(text, strong: true)]
            case .restored:
                parts = [Part(UIText.t("Đã nối lại"))]
            case .weak:
                parts = [Part(UIText.t("Đường yếu") + (length.map { " \($0)" } ?? ""), strong: isStrong)]
                let until = max(Double(entry.seconds ?? .max), Self.weakDropWithin)
                let drop = later.first { $0.element.kind == .videoLevel }
                if let drop, Self.isDrop(drop.element), let height = drop.element.value,
                    drop.element.at.timeIntervalSince(entry.at) <= until
                {
                    merged.insert(drop.offset)
                    parts.append(Part(UIText.s(", hạ hình %@p", "\(height)")))
                }
            case .weakEnded:
                // Đã nằm trong số giây của dòng "Đường yếu".
                continue
            case .videoLevel:
                let level = number.map { "\($0)p" } ?? UIText.t("mức khác")
                let old = entry.from.flatMap(Int.init)
                let verb =
                    old == nil
                    ? UIText.t("Hình đổi sang") : Self.isDrop(entry) ? UIText.t("Hạ hình") : UIText.t("Lên lại hình")
                parts = [Part("\(verb) \(level)")]
            case .playoutChanged:
                let level = number.map(NodeHostText.seconds) ?? UIText.t("mức khác")
                switch (number, entry.from.flatMap(Int.init)) {
                case (let new?, let old?):
                    parts = [
                        Part(
                            (new > old ? UIText.t("Tăng độ trễ phát lên ") : UIText.t("Giảm độ trễ phát xuống "))
                                + level)
                    ]
                default:
                    parts = [Part(UIText.s("Độ trễ phát đổi thành %@", "\(level)"))]
                }
            case .audioLost:
                parts = [Part(UIText.t("Mất tiếng chương trình"), strong: true)]
            case .audioRestored:
                parts = [Part(UIText.t("Có lại tiếng chương trình") + (length.map { " sau \($0)" } ?? ""))]
            case .holdingShown:
                let back = later.first { $0.element.kind == .restored }?.element
                let shown = back.map { max(Int($0.at.timeIntervalSince(entry.at).rounded()), 0) } ?? 0
                parts = [
                    Part(UIText.t("Hiện Trang chờ") + (isStrong && shown > 0 ? " \(NodeHostText.span(shown))" : ""))
                ]
            case .mediaMissing:
                parts = [Part(UIText.t("Còn thiếu ") + (number.map { "\($0) media" } ?? "media"))]
            case .mediaReady:
                parts = [Part(UIText.t("Đã chép đủ media"))]
            case .readinessFailed:
                let check = entry.value.flatMap(NodeReadinessFinding.Check.init(rawValue:))
                parts = [
                    Part(
                        UIText.t("Kiểm tra báo Lỗi")
                            + (check.map { UIText.t(" ở dòng ") + NodeHostText.readinessTitle($0) } ?? ""))
                ]
            }
            result.append((entry.at, item.offset, parts))
        }
        return result
    }

    private static func isDrop(_ entry: NodeJournalEntry) -> Bool {
        guard let new = entry.value.flatMap(Int.init), let old = entry.from.flatMap(Int.init) else {
            return false
        }
        return new < old
    }
}

extension NodeHostText {
    /// `8:40`.
    public static func shortTime(_ date: Date, timeZone: TimeZone) -> String {
        clockTime(date, timeZone: timeZone).split(separator: ":").prefix(2).joined(separator: ":")
    }

    public static let journalTitle = UIText.t("Nhật ký phòng phụ")
    public static let journalMeta = UIText.s(
        "%@ buổi gần nhất · không ghi địa chỉ mạng", "\(NodeServiceJournalBook.maxServices)")
    public static let journalServiceField = UIText.t("Buổi nhóm")
    public static let journalServiceHint = UIText.t("Từ lúc bật LIVE tới 10 phút sau khi tắt")
    public static let journalServiceLabel = UIText.t("Chọn buổi")
    public static let journalCopy = UIText.t("Chép")
    public static let journalOpen = UIText.t("Nhật ký phòng phụ…")
    public static let journalEmpty = UIText.t("Chưa có buổi nào. Hệ thống ghi từ lúc bật LIVE khi có máy con đường xa.")
    public static let recentField = UIText.t("Gần đây")
    public static let recentEmpty = UIText.t("Chưa có việc nào trong buổi này")
}
