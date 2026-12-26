import CoreModel
import LiveCaption
import SwiftUI

/// Thân báo cáo một buổi (mẫu `design/service-log.html`): bốn ô số, dòng thời gian, bài hát đã dùng, sự cố.
struct ServiceLogReportView: View {
    let report: ServiceLogReport
    let onOpen: (UUID) -> Void

    /// Lố quá mức này (giây) thì tô vàng chanh.
    static let lateThreshold: Double = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            facts
            section(String(localized: "Dòng thời gian"), note: String(localized: "bấm một mục để mở bộ trình chiếu")) {
                timeline
            }
            HStack(alignment: .top, spacing: 24) {
                section(String(localized: "Bài hát đã dùng"), note: nil) { songs }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                section(String(localized: "Sự cố và ghi chú"), note: nil) { incidents }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    // MARK: - Bốn ô số

    private var plannedTotal: Double? {
        let planned = report.segments.compactMap(\.plannedDuration)
        return planned.isEmpty ? nil : planned.reduce(0, +)
    }

    private var actualTotal: Double { max(0, report.endedAt.timeIntervalSince(report.startedAt)) }

    private var facts: some View {
        let drifts = report.segments.compactMap { segment in segment.drift.map { (segment.title, $0) } }
        let late = drifts.filter { $0.1 > Self.lateThreshold }.sorted { $0.1 > $1.1 }.prefix(2)
        let totalDrift = drifts.reduce(0) { $0 + $1.1 }
        let lateNote = late.map { "\($0.0) \(ServiceLogFormat.drift($0.1))" }.joined(separator: ", ")
        let mediaFailures = report.incidents.filter { $0.kind == .mediaFailed }.count
        let freezes = report.incidents.filter { $0.kind == .freeze }.count
        var incidentParts: [String] = []
        if mediaFailures > 0 { incidentParts.append(UIText.s("%@ media hỏng", "\(mediaFailures)")) }
        if freezes > 0 { incidentParts.append(UIText.s("%@ lần đóng băng", "\(freezes)")) }
        if report.blankSeconds >= 1 {
            incidentParts.append(UIText.s("màn trống %@ giây", "\(Int(report.blankSeconds))"))
        }
        return HStack(spacing: 12) {
            fact(
                String(localized: "Thời lượng"), value: ServiceLogFormat.duration(actualTotal),
                note: plannedTotal.map { UIText.s("dự kiến %@", "\(ServiceLogFormat.duration($0))") }
                    ?? String(localized: "không có giờ dự kiến"))
            fact(
                String(localized: "Lệch giờ"), value: drifts.isEmpty ? "–" : ServiceLogFormat.drift(totalDrift),
                note: lateNote.isEmpty ? String(localized: "không mục nào lố quá 2 phút") : lateNote,
                isLate: totalDrift > Self.lateThreshold)
            fact(
                String(localized: "Bài hát"), value: "\(report.songs.count)",
                note: String(localized: "đếm bài lên màn từ 20 giây"))
            fact(
                String(localized: "Sự cố"), value: "\(report.incidents.count)",
                note: incidentParts.isEmpty ? String(localized: "không có") : incidentParts.joined(separator: ", "))
        }
    }

    private func fact(_ label: String, value: String, note: String, isLate: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: label).font(Typography.caption).foregroundStyle(Palette.text3)
            Text(verbatim: value)
                .font(.system(size: 22, weight: .semibold).monospacedDigit())
                .foregroundStyle(isLate ? Palette.late : Palette.text)
            Text(verbatim: note).font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgPanel))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func section<Content: View>(_ title: String, note: String?, @ViewBuilder content: () -> Content)
        -> some View
    {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: title).font(Typography.blockTitle).foregroundStyle(Palette.text)
                if let note {
                    Text(verbatim: note).font(Typography.caption).foregroundStyle(Palette.text3)
                }
            }
            content()
        }
    }

    // MARK: - Dòng thời gian

    private var timeline: some View {
        let start = report.startedAt
        let span = max(60, actualTotal)
        return VStack(spacing: 0) {
            ForEach(report.segments) { segment in
                let over = (segment.drift ?? 0) > Self.lateThreshold
                Button {
                    if let id = segment.presentationID { onOpen(id) }
                } label: {
                    HStack(spacing: 12) {
                        Text(verbatim: ServiceLogFormat.clock(segment.startedAt))
                            .font(Typography.number).foregroundStyle(Palette.text2)
                            .frame(width: 44, alignment: .leading)
                        Text(verbatim: segment.title)
                            .font(Typography.control).foregroundStyle(Palette.text).lineLimit(1)
                            .frame(width: 240, alignment: .leading)
                        GeometryReader { proxy in
                            let width = proxy.size.width
                            let left = segment.startedAt.timeIntervalSince(start) / span * width
                            ZStack(alignment: .leading) {
                                if let planned = segment.plannedDuration {
                                    RoundedRectangle(cornerRadius: 2)
                                        .strokeBorder(
                                            Palette.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                                        )
                                        .frame(width: max(2, planned / span * width), height: 12)
                                        .offset(x: left)
                                }
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(over ? Palette.late : Palette.text3)
                                    .frame(width: max(2, segment.duration / span * width), height: 6)
                                    .offset(x: left)
                                ForEach(incidentOffsets(in: segment), id: \.self) { at in
                                    Rectangle().fill(Palette.danger)
                                        .frame(width: 2, height: 14)
                                        .offset(x: at.timeIntervalSince(start) / span * width)
                                }
                            }
                            .frame(maxHeight: .infinity)
                        }
                        .frame(height: 16)
                        Text(verbatim: rowDuration(segment))
                            .font(Typography.number)
                            .foregroundStyle(over ? Palette.late : Palette.text2)
                            .frame(width: 96, alignment: .trailing)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(segment.presentationID == nil)
                .help(segment.presentationID == nil ? "" : "Bấm để mở bộ trình chiếu trong Soạn thảo")
                Hairline()
            }
            if report.segments.isEmpty {
                Text("Buổi này chưa có mục nào lên màn.")
                    .font(Typography.control).foregroundStyle(Palette.text3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func incidentOffsets(in segment: ServiceLogReport.Segment) -> [Date] {
        report.incidents.map(\.at).filter { $0 >= segment.startedAt && $0 <= segment.endedAt }
    }

    private func rowDuration(_ segment: ServiceLogReport.Segment) -> String {
        let minutes = Int((segment.duration / 60).rounded())
        guard let drift = segment.drift, abs(drift) >= 30 else { return UIText.s("%@ phút", "\(minutes)") }
        let delta = Int((drift / 60).rounded())
        return delta == 0 ? UIText.s("%@ phút", "\(minutes)") : "\(minutes) phút \(delta > 0 ? "+" : "")\(delta)"
    }

    // MARK: - Bài hát

    private var songs: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Bài hát").frame(maxWidth: .infinity, alignment: .leading)
                Text("Số").frame(width: 52, alignment: .trailing)
                Text("Lần").frame(width: 40, alignment: .trailing)
                Text("Lúc").frame(width: 56, alignment: .trailing)
            }
            .font(Typography.caption).foregroundStyle(Palette.text3)
            .padding(.vertical, 6)
            Hairline()
            ForEach(Array(report.songs.enumerated()), id: \.offset) { _, song in
                Button {
                    onOpen(song.presentationID)
                } label: {
                    HStack {
                        Text(verbatim: song.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        Text(verbatim: song.info?.number ?? "–").frame(width: 52, alignment: .trailing)
                        Text(verbatim: "\(song.count)").frame(width: 40, alignment: .trailing)
                        Text(verbatim: ServiceLogFormat.clock(song.firstAt)).frame(width: 56, alignment: .trailing)
                    }
                    .font(Typography.control).foregroundStyle(Palette.text)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Hairline()
            }
            Text("Chỉ đếm bài lên màn từ 20 giây trở lên. Xuất CSV để nộp báo cáo CCLI.")
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .padding(.top, 8)
        }
    }

    // MARK: - Sự cố

    private var incidents: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(report.incidents.enumerated()), id: \.offset) { _, incident in
                HStack(alignment: .top, spacing: 8) {
                    Text(verbatim: ServiceLogFormat.clock(incident.at))
                        .font(Typography.number).foregroundStyle(Palette.text2)
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.danger)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: incident.kind == .mediaFailed ? "Media không phát được" : "Đóng băng đầu ra")
                            .font(Typography.bodyStrong)
                        if !incident.detail.isEmpty {
                            Text(verbatim: incident.detail).font(Typography.control).foregroundStyle(Palette.text2)
                        }
                    }
                }
            }
            if report.captionSeconds >= 60 {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "captions.bubble").foregroundStyle(Palette.text2).accessibilityHidden(true)
                    Text(verbatim: UIText.s("Phiên dịch %@ phút", "\(Int(report.captionSeconds / 60))"))
                        .font(Typography.bodyStrong)
                }
            }
            if report.blankSeconds >= 1 {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "rectangle.dashed").foregroundStyle(Palette.text2).accessibilityHidden(true)
                    Text(verbatim: UIText.s("Màn trống tổng %@ giây", "\(Int(report.blankSeconds))"))
                        .font(Typography.bodyStrong)
                }
            }
            if report.incidents.isEmpty, report.captionSeconds < 60, report.blankSeconds < 1 {
                Text("Không có sự cố nào.").font(Typography.control).foregroundStyle(Palette.text3)
            }
        }
    }
}

/// Hộp Xuất của một buổi: Tóm tắt (`.txt`), Bài hát đã dùng (`.csv`), Mốc chương (chép vào bộ nhớ tạm).
struct ServiceLogExportSheet: View {
    let browser: ServiceLogBrowser
    let report: ServiceLogReport
    let title: String
    /// Lúc bắt đầu ghi hình cùng ngày (TG.1); có thì thêm lựa chọn mốc "Lúc bắt đầu ghi hình" và chọn sẵn.
    let recordingStart: Date?
    @Environment(\.dismiss) private var dismiss
    @State private var kind: ServiceLogBrowser.ExportKind
    @State private var transcript = ServiceLogBrowser.TranscriptChoice()

    init(
        browser: ServiceLogBrowser, report: ServiceLogReport, title: String,
        initialKind: ServiceLogBrowser.ExportKind = .summary, recordingStart: Date? = nil
    ) {
        self.browser = browser
        self.report = report
        self.title = title
        self.recordingStart = recordingStart
        _kind = State(initialValue: initialKind)
        var choice = ServiceLogBrowser.TranscriptChoice()
        if let recordingStart { choice.origin = .recordingStart(recordingStart) }
        _transcript = State(initialValue: choice)
    }

    private var kinds: [ServiceLogBrowser.ExportKind] {
        ServiceLogBrowser.ExportKind.allCases.filter { $0 != .transcript || !browser.transcriptFiles.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Xuất nhật ký buổi nhóm").font(Typography.blockTitle)
            ForEach(kinds) { option in
                Button {
                    kind = option
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: kind == option ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(kind == option ? Palette.accent : Palette.text3)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(verbatim: name(option)).font(Typography.bodyStrong)
                                Text(verbatim: ext(option)).font(Typography.number).foregroundStyle(Palette.text3)
                            }
                            Text(verbatim: detail(option)).font(Typography.control).foregroundStyle(Palette.text2)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                            .fill(kind == option ? Palette.bgPressed : Palette.bgRaised)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(kind == option ? .isSelected : [])
                if option == .transcript, kind == .transcript {
                    transcriptForm
                }
            }
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("Huỷ")
                }
                .buttonStyle(ControlButtonStyle())
                .keyboardShortcut(.cancelAction)
                Button {
                    dismiss()
                    browser.export(kind, report: report, title: title, transcript: transcript)
                } label: {
                    Text(verbatim: kind == .chapters ? "Chép" : "Xuất…")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(Palette.bgOverlay)
        .preferredColorScheme(.dark)
    }

    private var transcriptForm: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                Text("Định dạng").font(Typography.caption).foregroundStyle(Palette.text3)
                SegmentedChoice(
                    options: ServiceLogBrowser.TranscriptFormat.allCases.map {
                        SegmentedChoice<ServiceLogBrowser.TranscriptFormat>.Option(value: $0, title: ".\($0.rawValue)")
                    },
                    selection: $transcript.format, accessibilityTitle: Text("Định dạng"))
            }
            if transcript.format == .srt || transcript.format == .vtt {
                GridRow {
                    Text("Ngôn ngữ").font(Typography.caption).foregroundStyle(Palette.text3)
                    SegmentedChoice(
                        options: [
                            SegmentedChoice<CaptionLanguage>.Option(
                                value: CaptionLanguage(rawValue: "vi"), title: String(localized: "Tiếng Việt")),
                            SegmentedChoice<CaptionLanguage>.Option(
                                value: CaptionLanguage(rawValue: "en"), title: String(localized: "Tiếng Anh")),
                        ],
                        selection: $transcript.language, accessibilityTitle: Text("Ngôn ngữ"))
                }
                GridRow {
                    Text("Tính giờ từ").font(Typography.caption).foregroundStyle(Palette.text3)
                    SegmentedChoice(
                        options: originOptions, selection: $transcript.origin,
                        accessibilityTitle: Text("Mốc gốc"))
                }
            }
        }
        .padding(.leading, 34)
    }

    private var originOptions: [SegmentedChoice<ServiceLogBrowser.TranscriptOrigin>.Option] {
        var options: [SegmentedChoice<ServiceLogBrowser.TranscriptOrigin>.Option] = []
        if let recordingStart {
            options.append(.init(value: .recordingStart(recordingStart), title: "Lúc bắt đầu ghi hình"))
        }
        options.append(.init(value: .serviceStart, title: "Lúc bắt đầu buổi"))
        options.append(.init(value: .interpretationStart, title: "Lúc bật phiên dịch"))
        return options
    }

    private func name(_ kind: ServiceLogBrowser.ExportKind) -> String {
        switch kind {
        case .summary: String(localized: "Tóm tắt")
        case .songs: String(localized: "Bài hát đã dùng")
        case .chapters: String(localized: "Mốc chương")
        case .transcript: String(localized: "Bản chép buổi nhóm")
        }
    }

    private func ext(_ kind: ServiceLogBrowser.ExportKind) -> String {
        switch kind {
        case .summary: ".txt"
        case .songs: ".csv"
        case .chapters: String(localized: "bộ nhớ tạm")
        case .transcript: String(localized: "phụ đề, văn bản")
        }
    }

    private func detail(_ kind: ServiceLogBrowser.ExportKind) -> String {
        switch kind {
        case .summary: String(localized: "Giờ từng mục, lệch giờ, bài hát, sự cố; gửi cho Mục sư hay ban điều hành.")
        case .songs:
            String(
                localized: "Ngày, tên, số, tập, tác giả, CCLI, số lần; mở bằng Numbers hay Excel để nộp báo cáo CCLI.")
        case .chapters: String(localized: "Dòng \"0:00 Tên mục\" để dán vào phần mô tả video YouTube.")
        case .transcript:
            String(localized: "Lời gốc và bản dịch có mốc giờ: phụ đề cho bản ghi hình, hay văn bản song ngữ.")
        }
    }
}
