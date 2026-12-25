import Foundation

/// Tên và thông tin cần cho báo cáo nhật ký buổi nhóm (TS.1); `LibraryStore` điền từ thư viện hiện tại, test truyền tay.
/// Trả `nil` khi tài liệu không còn: báo cáo hiện "Không còn trong thư viện" nhưng vẫn tính đoạn.
public struct ServiceLogCatalog: Sendable {
    public var presentationTitle: @Sendable (UUID) -> String?
    public var presentationKind: @Sendable (UUID) -> PresentationKind?
    public var song: @Sendable (UUID) -> SongInfo?
    public var mediaName: @Sendable (MediaID) -> String?

    public init(
        presentationTitle: @escaping @Sendable (UUID) -> String? = { _ in nil },
        presentationKind: @escaping @Sendable (UUID) -> PresentationKind? = { _ in nil },
        song: @escaping @Sendable (UUID) -> SongInfo? = { _ in nil },
        mediaName: @escaping @Sendable (MediaID) -> String? = { _ in nil }
    ) {
        self.presentationTitle = presentationTitle
        self.presentationKind = presentationKind
        self.song = song
        self.mediaName = mediaName
    }

    public static let empty = ServiceLogCatalog()
}

/// Báo cáo một buổi nhóm đã qua, dựng từ nhật ký (TS.1): dòng thời gian theo mục, bài hát đã dùng, sự cố.
///
/// Kiểu giá trị, dựng đồng bộ, không ném lỗi, không đọc đĩa. Nhật ký thiếu cặp bật, tắt thì tính tới cuối nhật ký;
/// mốc giờ lùi được sắp lại, thời lượng âm kẹp về 0.
public struct ServiceLogReport: Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable, Codable {
        case song, scripture, generic, media, unknown
    }

    public enum IncidentKind: String, Sendable, Hashable, Codable {
        /// Video hỏng hẳn (`mediaEnd` có `failed`).
        case mediaFailed
        /// Đóng băng đầu ra.
        case freeze
    }

    /// Một đoạn liền trên màn của một mục (hay một bộ trình chiếu ngoài chương trình).
    public struct Segment: Sendable, Hashable, Identifiable {
        /// Thứ tự trong buổi, từ 0.
        public var id: Int
        public var itemID: UUID?
        public var presentationID: UUID?
        public var title: String
        public var kind: Kind
        public var startedAt: Date
        public var endedAt: Date
        public var slideChanges: Int
        public var plannedDuration: Double?
        /// Thời lượng thật trừ dự kiến (giây); dương là quá giờ.
        public var drift: Double?
        /// Kinh Thánh chiếu nhanh, media chiếu thẳng (ngoài chương trình): nguồn của đoạn, để không gộp nhầm (L6).
        public var reference: String? = nil
        public var mediaID: MediaID? = nil
        /// Đoạn còn trên màn tới cuối nhật ký (không có lệnh tắt hay mục kế): thời lượng thật không biết, có thể 0 (L17).
        public var reachedEnd = false

        public var duration: Double { max(0, endedAt.timeIntervalSince(startedAt)) }
    }

    public struct SongUse: Sendable, Hashable {
        public var presentationID: UUID
        public var title: String
        public var info: SongInfo?
        public var count: Int
        public var firstAt: Date
    }

    public struct Incident: Sendable, Hashable {
        public var at: Date
        public var kind: IncidentKind
        public var detail: String
    }

    /// Đoạn bài hát ngắn hơn mức này (giây) không tính là "đã dùng": bấm nhầm.
    public static let minimumSongSeconds: Double = 20
    /// Xoá rồi chiếu lại cùng mục trong khoảng này (giây) thì gộp làm một đoạn.
    public static let mergeGap: Double = 5
    /// Tên khi tài liệu không còn trong thư viện.
    public static let missingTitle = UIText.t("Không còn trong thư viện")

    public var startedAt: Date
    public var endedAt: Date
    public var planTitle: String?
    public var segments: [Segment]
    public var songs: [SongUse]
    public var incidents: [Incident]
    /// Lớp Trang chiếu trống giữa hai đoạn (giây).
    public var blankSeconds: Double
    public var frozenSeconds: Double
    /// Phiên dịch đang chạy (giây), trừ lúc tạm dừng.
    public var captionSeconds: Double
    /// Có bật Tập dượt trong buổi.
    public var rehearsal: Bool

    public init(
        startedAt: Date, endedAt: Date, planTitle: String? = nil, segments: [Segment] = [], songs: [SongUse] = [],
        incidents: [Incident] = [], blankSeconds: Double = 0, frozenSeconds: Double = 0, captionSeconds: Double = 0,
        rehearsal: Bool = false
    ) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.planTitle = planTitle
        self.segments = segments
        self.songs = songs
        self.incidents = incidents
        self.blankSeconds = blankSeconds
        self.frozenSeconds = frozenSeconds
        self.captionSeconds = captionSeconds
        self.rehearsal = rehearsal
    }

    public static func build(_ log: ServiceLog, plan: ServicePlan?, catalog: ServiceLogCatalog) -> ServiceLogReport {
        var builder = Builder(log: log, plan: plan, catalog: catalog)
        return builder.run()
    }
}

// MARK: - Dựng

private struct Builder {
    let log: ServiceLog
    let plan: ServicePlan?
    let catalog: ServiceLogCatalog

    private var segments: [ServiceLogReport.Segment] = []
    private var open: ServiceLogReport.Segment?
    /// Lúc đoạn trước bị xoá (lớp Trang chiếu trống), để tính thời gian trống và gộp đoạn.
    private var clearedAt: Date?
    private var blank: Double = 0
    private var incidents: [ServiceLogReport.Incident] = []
    private var frozenSince: Date?
    private var frozen: Double = 0
    private var captionSince: Date?
    private var captionPaused = false
    private var captions: Double = 0
    private var rehearsal = false

    init(log: ServiceLog, plan: ServicePlan?, catalog: ServiceLogCatalog) {
        self.log = log
        self.plan = plan
        self.catalog = catalog
    }

    mutating func run() -> ServiceLogReport {
        // Sắp ổn định theo mốc giờ: đồng hồ máy bị chỉnh lùi không làm thời lượng âm.
        let events = log.events.enumerated()
            .sorted { $0.element.at == $1.element.at ? $0.offset < $1.offset : $0.element.at < $1.element.at }
            .map(\.element)
        let start = min(log.startedAt, events.first?.at ?? log.startedAt)
        let end = max(log.startedAt, events.last?.at ?? log.startedAt)
        for event in events {
            handle(event)
        }
        if open != nil {
            open?.reachedEnd = true
        }
        closeSegment(at: end, cleared: false)
        if let since = frozenSince { frozen += max(0, end.timeIntervalSince(since)) }
        if let since = captionSince, !captionPaused { captions += max(0, end.timeIntervalSince(since)) }
        for index in segments.indices {
            segments[index].id = index
            if let planned = segments[index].plannedDuration {
                segments[index].drift = segments[index].duration - planned
            }
        }
        return ServiceLogReport(
            startedAt: start, endedAt: end, planTitle: plan?.title, segments: segments, songs: songUses(),
            incidents: incidents, blankSeconds: blank, frozenSeconds: frozen, captionSeconds: captions,
            rehearsal: rehearsal)
    }

    private mutating func handle(_ event: ServiceLogEvent) {
        switch event.type {
        case .goLive:
            goLive(event)
        case .clearLayer:
            if event.layer == .slide || event.layer == nil { closeSegment(at: event.at, cleared: true) }
        case .clearAll:
            closeSegment(at: event.at, cleared: true)
        case .freeze:
            if event.enabled == true {
                if frozenSince == nil {
                    frozenSince = event.at
                    incidents.append(.init(at: event.at, kind: .freeze, detail: UIText.t("Đóng băng đầu ra")))
                }
            } else if let since = frozenSince {
                frozen += max(0, event.at.timeIntervalSince(since))
                frozenSince = nil
            }
        case .rehearsal:
            if event.enabled == true { rehearsal = true }
        case .captionsStart:
            if captionSince == nil {
                captionSince = event.at
                captionPaused = false
            }
        case .captionsStop:
            if let since = captionSince, !captionPaused { captions += max(0, event.at.timeIntervalSince(since)) }
            captionSince = nil
            captionPaused = false
        case .captionsPause:
            guard let since = captionSince else { break }
            if event.enabled == true, !captionPaused {
                captions += max(0, event.at.timeIntervalSince(since))
                captionPaused = true
            } else if event.enabled == false, captionPaused {
                captionSince = event.at
                captionPaused = false
            }
        case .mediaEnd:
            if event.failed == true {
                let name = event.mediaID.flatMap(catalog.mediaName) ?? "Video"
                incidents.append(
                    .init(at: event.at, kind: .mediaFailed, detail: UIText.s("%@ không phát được", "\(name)")))
            }
        case .setLook, .inputLive, .mediaMuted, .lock, .audioPlay, .audioStop, .layerMedia, .layerPause, .layerSeek:
            break
        }
    }

    private mutating func goLive(_ event: ServiceLogEvent) {
        if let current = open, sameTarget(current, event) {
            open?.slideChanges += 1
            return
        }
        // Hành động theo trang (chiếu trang khác do trang hiện tại gây ra) không mở đoạn mới.
        if event.fromSlide == true, open != nil {
            open?.slideChanges += 1
            return
        }
        closeSegment(at: event.at, cleared: false)
        if let cleared = clearedAt {
            let gap = max(0, event.at.timeIntervalSince(cleared))
            if gap < ServiceLogReport.mergeGap, var last = segments.last, sameTarget(last, event) {
                segments.removeLast()
                last.slideChanges += 1
                open = last
                clearedAt = nil
                return
            }
            blank += gap
            clearedAt = nil
        }
        open = makeSegment(event)
    }

    private func sameTarget(_ segment: ServiceLogReport.Segment, _ event: ServiceLogEvent) -> Bool {
        if let item = event.itemID { return segment.itemID == item }
        return segment.itemID == nil && segment.presentationID == event.presentationID
            && segment.reference == event.reference && segment.mediaID == (event.type == .goLive ? event.mediaID : nil)
    }

    private mutating func closeSegment(at time: Date, cleared: Bool) {
        guard var segment = open else {
            if cleared, clearedAt == nil, !segments.isEmpty { clearedAt = time }
            return
        }
        segment.endedAt = max(segment.startedAt, time)
        segments.append(segment)
        open = nil
        clearedAt = cleared ? time : nil
    }

    private func makeSegment(_ event: ServiceLogEvent) -> ServiceLogReport.Segment {
        let planItem = event.itemID.flatMap { id in plan?.items.first { $0.id == id } }
        var kind: ServiceLogReport.Kind = .unknown
        var title: String?
        var planned: Double?
        var presentationID = event.presentationID
        switch planItem {
        case .presentation(let item):
            presentationID = presentationID ?? item.presentationID
            planned = item.plannedDuration
        case .scripture(let item):
            kind = .scripture
            title = item.reference
            planned = item.plannedDuration
        case .media(let item):
            kind = .media
            title = catalog.mediaName(item.mediaID)
            planned = item.plannedDuration
        case .header(let item):
            title = item.title
        case .note(let item):
            planned = item.plannedDuration
            title = item.text.split(separator: "\n").first.map(String.init)
        case nil:
            // Ngoài chương trình (L6): Kinh Thánh chiếu nhanh, media chiếu thẳng.
            if let reference = event.reference {
                kind = .scripture
                title = reference
            } else if let media = event.mediaID {
                kind = .media
                title = catalog.mediaName(media)
            }
        }
        if kind == .unknown, let id = presentationID {
            switch catalog.presentationKind(id) {
            case .song: kind = .song
            case .generic: kind = .generic
            case nil: break
            }
            title = title ?? catalog.presentationTitle(id)
        }
        let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ServiceLogReport.Segment(
            id: 0, itemID: event.itemID, presentationID: presentationID,
            title: cleanTitle.flatMap { $0.isEmpty ? nil : $0 } ?? ServiceLogReport.missingTitle, kind: kind,
            startedAt: event.at, endedAt: event.at, slideChanges: 1,
            plannedDuration: planned.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }, drift: nil,
            reference: event.itemID == nil ? event.reference : nil, mediaID: event.itemID == nil ? event.mediaID : nil)
    }

    private func songUses() -> [ServiceLogReport.SongUse] {
        var order: [UUID] = []
        var uses: [UUID: ServiceLogReport.SongUse] = [:]
        for segment in segments where segment.kind == .song {
            // L17: bài kết còn trên màn tới cuối nhật ký vẫn là bài đã dùng dù không đo được thời lượng.
            guard let id = segment.presentationID,
                segment.duration >= ServiceLogReport.minimumSongSeconds || segment.reachedEnd
            else {
                continue
            }
            if uses[id] == nil {
                order.append(id)
                uses[id] = .init(
                    presentationID: id, title: segment.title, info: catalog.song(id), count: 0,
                    firstAt: segment.startedAt)
            }
            uses[id]?.count += 1
        }
        return order.compactMap { uses[$0] }
    }
}

// MARK: - Xuất

/// Xuất báo cáo nhật ký buổi nhóm (TS.1): bản tóm tắt, CSV bài hát đã dùng, mốc chương.
public enum ServiceLogExport {
    /// Bản tóm tắt tiếng Việt: tên buổi, giờ, bảng mục (giờ lên, thời lượng, lệch), bài hát, sự cố.
    public static func text(_ report: ServiceLogReport, timeZone: TimeZone) -> String {
        var lines: [String] = []
        let title = report.planTitle ?? UIText.t("Buổi nhóm")
        lines.append("\(title) · \(date(report.startedAt, timeZone)) \(clock(report.startedAt, timeZone))")
        if report.rehearsal { lines.append(UIText.t("(Có Tập dượt)")) }
        lines.append(UIText.s("Thời lượng: %@", "\(duration(report.endedAt.timeIntervalSince(report.startedAt)))"))
        lines.append("")
        lines.append(UIText.t("Mục đã chiếu"))
        if report.segments.isEmpty { lines.append(UIText.t("  (không có)")) }
        for segment in report.segments {
            var line = "  \(clock(segment.startedAt, timeZone))  \(segment.title)  \(duration(segment.duration))"
            if let drift = segment.drift {
                line +=
                    drift >= 0
                    ? UIText.s("  (quá %@)", "\(duration(drift))") : UIText.s("  (sớm %@)", "\(duration(-drift))")
            }
            lines.append(line)
        }
        lines.append("")
        lines.append(UIText.t("Bài hát đã dùng"))
        if report.songs.isEmpty { lines.append(UIText.t("  (không có)")) }
        for song in report.songs {
            var parts = [song.title]
            if let number = song.info?.number, !number.isEmpty { parts.append(UIText.s("số %@", "\(number)")) }
            if let ccli = song.info?.ccli, !ccli.isEmpty { parts.append("CCLI \(ccli)") }
            if song.count > 1 { parts.append(UIText.s("%@ lần", "\(song.count)")) }
            lines.append("  " + parts.joined(separator: " · "))
        }
        if !report.incidents.isEmpty || report.frozenSeconds > 0 {
            lines.append("")
            lines.append(UIText.t("Sự cố"))
            for incident in report.incidents {
                lines.append("  \(clock(incident.at, timeZone))  \(incident.detail)")
            }
            if report.frozenSeconds > 0 {
                lines.append(UIText.s("  Tổng thời gian đóng băng: %@", "\(duration(report.frozenSeconds))"))
            }
        }
        if report.blankSeconds > 0 {
            lines.append(UIText.s("Màn trống giữa các mục: %@", "\(duration(report.blankSeconds))"))
        }
        if report.captionSeconds > 0 { lines.append(UIText.s("Phiên dịch: %@", "\(duration(report.captionSeconds))")) }
        return lines.joined(separator: "\n") + "\n"
    }

    /// CSV bài hát đã dùng: Ngày, Tên, Số, Tập, Tác giả, CCLI, Số lần. UTF-8 có BOM, phân cách dấu phẩy; trường có dấu
    /// phẩy, nháy kép, xuống dòng được bọc nháy kép; ô bắt đầu bằng `=`, `+`, `-`, `@` thêm nháy đơn phía trước.
    public static func songsCSV(_ report: ServiceLogReport, timeZone: TimeZone) -> String {
        var rows = [
            [
                UIText.t("Ngày"), UIText.t("Tên"), UIText.t("Số"), UIText.t("Tập"), UIText.t("Tác giả"), "CCLI",
                UIText.t("Số lần"),
            ]
        ]
        let day = date(report.startedAt, timeZone)
        for song in report.songs {
            rows.append([
                day, song.title, song.info?.number ?? "", song.info?.hymnal ?? "",
                song.info?.authors.joined(separator: "; ") ?? "", song.info?.ccli ?? "", String(song.count),
            ])
        }
        return "\u{FEFF}" + rows.map { $0.map(csvField).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// Mốc chương cho bản ghi hình, cùng định dạng với ``RecordingChapterLog``: mốc đầu `00:00:00`, bỏ mốc cách mốc sau
    /// dưới ``RecordingChapterLog/minimumGap`` giây. `origin` là lúc bản ghi bắt đầu; mục đang lên lúc đó là mốc đầu,
    /// mục kết thúc trước `origin` bị bỏ.
    public static func chapters(_ report: ServiceLogReport, origin: Date) -> String {
        var log = RecordingChapterLog()
        let base = origin.timeIntervalSinceReferenceDate
        var begun = false
        for (index, segment) in report.segments.enumerated() {
            let time = segment.startedAt.timeIntervalSinceReferenceDate
            if !begun, time >= base {
                log.beginPart(at: base)
                begun = true
            }
            if segment.endedAt.timeIntervalSinceReferenceDate <= base, !begun { continue }
            log.itemChanged(title: segment.title, index: index, at: max(time, base))
        }
        if !begun { log.beginPart(at: base) }
        return log.render(part: 0)
    }

    static func csvField(_ value: String) -> String {
        var value = value
        if let first = value.first, "=+-@".contains(first) { value = "'" + value }
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func components(_ date: Date, _ timeZone: TimeZone) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    }

    static func date(_ date: Date, _ timeZone: TimeZone) -> String {
        let parts = components(date, timeZone)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func clock(_ date: Date, _ timeZone: TimeZone) -> String {
        let parts = components(date, timeZone)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// `m:ss`, hoặc `h:mm:ss` khi từ 1 giờ.
    static func duration(_ seconds: Double) -> String {
        let total = seconds.isFinite ? Int(max(0, seconds).rounded()) : 0
        let hours = total / 3600
        let minutes = total / 60 % 60
        let rest = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }
}
