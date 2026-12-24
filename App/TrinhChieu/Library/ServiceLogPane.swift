import CoreModel
import LibraryStore
import SwiftUI

/// Mục "Nhật ký buổi nhóm" (TS.1 PR 2, mẫu `design/service-log.html`): danh sách buổi theo tháng, chi tiết gồm bốn ô
/// số, dòng thời gian (lố hơn 2 phút tô vàng chanh, sự cố là vạch đỏ), bài hát đã dùng, sự cố; Xuất và Xoá có hoàn tác.
struct ServiceLogPane: View {
    let browser: ServiceLogBrowser
    let library: LibraryStore
    /// Mở bộ trình chiếu của một đoạn trong Soạn thảo.
    let onOpen: (UUID) -> Void

    @State private var confirmTrash: ServiceLogSummary?
    @State private var exporting = false
    @State private var exportKind: ServiceLogBrowser.ExportKind = .summary
    /// Yêu cầu mở hộp Xuất Bản chép từ bảng Phiên dịch (giây kể từ 1970; 0 là không có).
    @AppStorage(ServiceLogPane.transcriptRequestKey) private var transcriptRequest: Double = 0
    @State private var waitsForTranscript = false
    @Environment(AppEnvironment.self) private var environment

    /// Khoá UserDefaults nút "Xuất lời buổi này…" đặt giờ bấm (TA.3).
    static let transcriptRequestKey = "serviceLog.transcriptRequest"

    var body: some View {
        HStack(spacing: 0) {
            sessions
                .frame(width: 300)
                .background(Palette.bgPanel)
            Hairline(vertical: true)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .bottom) { banner }
        .task {
            if takeTranscriptRequest() {
                browser.refresh(library: library, selectNewest: true)
            } else {
                browser.refresh(library: library)
            }
        }
        .onChange(of: transcriptRequest) {
            if takeTranscriptRequest() { browser.refresh(library: library, selectNewest: true) }
        }
        .onChange(of: browser.loadedID) { openWaitingTranscript() }
        .confirmationDialog(
            "Xoá nhật ký buổi này?",
            isPresented: Binding(get: { confirmTrash != nil }, set: { if !$0 { confirmTrash = nil } }),
            presenting: confirmTrash
        ) { summary in
            Button(role: .destructive) {
                browser.trash(summary, library: library)
            } label: {
                Text("Chuyển vào Thùng rác")
            }
        } message: { _ in
            Text("Tệp vào Thùng rác của thư viện, tự dọn sau 30 ngày. Bấm Hoàn tác (⌘Z) để lấy lại ngay.")
        }
        .sheet(isPresented: $exporting) {
            if case .loaded(let summary, let report) = browser.detail {
                ServiceLogExportSheet(
                    browser: browser, report: report, title: title(summary), initialKind: exportKind,
                    recordingStart: recordingStart(sameDayAs: report.startedAt))
            }
        }
    }

    /// Nhận yêu cầu còn mới (dưới 2 phút) rồi xoá, để mở lại cửa sổ sau đó không bật hộp Xuất lần nữa.
    private func takeTranscriptRequest() -> Bool {
        guard transcriptRequest > 0 else { return false }
        let fresh = Date().timeIntervalSince1970 - transcriptRequest < 120
        transcriptRequest = 0
        waitsForTranscript = fresh
        if fresh { openWaitingTranscript() }
        return fresh
    }

    /// Mở hộp Xuất ở mục Bản chép khi buổi mới nhất đã đọc xong (không có tệp lời thì mở ở Tóm tắt).
    private func openWaitingTranscript() {
        guard waitsForTranscript, !browser.isScanning, browser.loadedID != nil else { return }
        waitsForTranscript = false
        exportKind = browser.transcriptFiles.isEmpty ? .summary : .transcript
        exporting = true
    }

    /// Lúc bắt đầu ghi hình của lần ghi gần nhất trong phiên app này, nếu cùng ngày với buổi.
    private func recordingStart(sameDayAs date: Date) -> Date? {
        guard let start = environment.recording.startedAt,
            Calendar.current.isDate(start, inSameDayAs: date)
        else { return nil }
        return start
    }

    private func title(_ summary: ServiceLogSummary) -> String {
        ServiceLogBrowser.title(for: summary, library: library)
    }

    // MARK: - Danh sách buổi

    private var sessions: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Nhật ký").font(Typography.columnTitle).foregroundStyle(Palette.text)
                Spacer()
                if browser.isScanning {
                    ProgressView().controlSize(.small)
                } else {
                    Text(verbatim: UIText.s("%@ buổi", "\(browser.summaries.count)")).font(Typography.caption)
                        .foregroundStyle(
                            Palette.text3)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 40)
            .padding(.bottom, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(groups, id: \.title) { group in
                        Text(verbatim: group.title.uppercased())
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.text3)
                            .padding(.horizontal, 8)
                            .padding(.top, 12)
                            .padding(.bottom, 4)
                        ForEach(group.items) { summary in
                            sessionRow(summary)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 16)
            }
        }
    }

    private struct SessionGroup {
        let title: String
        var items: [ServiceLogSummary]
    }

    private var groups: [SessionGroup] {
        var result: [SessionGroup] = []
        for summary in browser.summaries {
            let month = ServiceLogFormat.monthTitle(summary.startedAt)
            if result.last?.title == month {
                result[result.count - 1].items.append(summary)
            } else {
                result.append(SessionGroup(title: month, items: [summary]))
            }
        }
        return result
    }

    private func sessionRow(_ summary: ServiceLogSummary) -> some View {
        let selected = browser.selectedID == summary.id
        return Button {
            browser.select(summary, library: library)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(verbatim: ServiceLogFormat.dayTitle(summary.startedAt))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(summary.problem == nil ? Palette.text : Palette.text2)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(verbatim: ServiceLogFormat.clock(summary.startedAt))
                        .font(Typography.number)
                        .foregroundStyle(Palette.text2)
                }
                HStack(spacing: 6) {
                    if let problem = summary.problem {
                        Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                        Text(verbatim: problem).lineLimit(1)
                    } else {
                        Text(verbatim: title(summary)).lineLimit(1)
                        if summary.isCurrent {
                            Pill(
                                text: String(localized: "Đang ghi"), foreground: Palette.text,
                                background: Palette.bgHover)
                        }
                    }
                }
                .font(Typography.caption)
                .foregroundStyle(summary.problem == nil ? Palette.text3 : Palette.late)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(selected ? Palette.bgPressed : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            if !summary.isCurrent {
                Button {
                    confirmTrash = summary
                } label: {
                    Text("Xoá…")
                }
            }
        }
    }

    // MARK: - Chi tiết

    @ViewBuilder private var detail: some View {
        switch browser.detail {
        case .none:
            if browser.hasScanned {
                EmptyStateView(
                    systemImage: "clock", title: "Chưa có nhật ký buổi nhóm nào",
                    message:
                        "Mỗi lần bấm Lên màn đầu tiên trong ngày, Hệ thống tự ghi nhật ký: mục nào chạy lúc nào, bài hát đã dùng, sự cố. Không ghi gì khi Tập dượt."
                )
            } else {
                ProgressView().controlSize(.small)
            }
        case .loading(let summary):
            VStack(alignment: .leading, spacing: 0) {
                head(summary, report: nil)
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(verbatim: UIText.s("Đang đọc nhật ký (%@ sự kiện)…", "\(summary.eventCount)"))
                        .font(Typography.caption).foregroundStyle(Palette.text3)
                }
                .padding(20)
                Spacer()
            }
        case .unreadable(let summary, let reason):
            VStack(alignment: .leading, spacing: 0) {
                head(summary, report: nil)
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late).accessibilityHidden(
                        true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Không đọc được nhật ký này.").font(Typography.bodyStrong)
                        Text(
                            verbatim: reason
                                + String(
                                    localized: " Thường do máy tắt đột ngột; buổi chiếu khi đó không bị ảnh hưởng.")
                        )
                        .font(Typography.control).foregroundStyle(Palette.text2)
                    }
                }
                .padding(20)
                Spacer()
            }
        case .loaded(let summary, let report):
            VStack(alignment: .leading, spacing: 0) {
                head(summary, report: report)
                ScrollView {
                    ServiceLogReportView(report: report, onOpen: onOpen)
                        .padding(20)
                }
            }
        }
    }

    private func head(_ summary: ServiceLogSummary, report: ServiceLogReport?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(verbatim: ServiceLogFormat.dayTitle(summary.startedAt))
                        .font(Typography.sourceTitle)
                        .foregroundStyle(Palette.text)
                    if report?.rehearsal == true {
                        Pill(text: String(localized: "Tập dượt"), foreground: Palette.text, background: Palette.bgHover)
                    }
                }
                Text(verbatim: subtitle(summary, report: report))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.text2)
            }
            Spacer(minLength: 12)
            if !summary.isCurrent {
                Button {
                    confirmTrash = summary
                } label: {
                    Label {
                        Text("Xoá…")
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
                .buttonStyle(ControlButtonStyle())
            }
            if report != nil {
                Button {
                    exportKind = .summary
                    exporting = true
                } label: {
                    Label {
                        Text("Xuất…")
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut("e", modifiers: .command)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func subtitle(_ summary: ServiceLogSummary, report: ServiceLogReport?) -> String {
        var parts = [title(summary)]
        if let report {
            parts.append(
                UIText.s(
                    "%@ đến %@", "\(ServiceLogFormat.clock(report.startedAt))",
                    "\(ServiceLogFormat.clock(report.endedAt))"))
        } else {
            parts.append(ServiceLogFormat.clock(summary.startedAt))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Dải báo

    @ViewBuilder private var banner: some View {
        if let undo = browser.undo {
            bannerRow(text: UIText.s("Đã chuyển nhật ký “%@” vào Thùng rác", "\(undo.title)")) {
                Button {
                    browser.undoTrash(library: library)
                } label: {
                    Text("Hoàn tác")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .keyboardShortcut("z", modifiers: .command)
                IconButton(systemImage: "xmark", label: "Đóng", small: true) { browser.dismissUndo() }
            }
        } else if let note = browser.note {
            bannerRow(text: note) {
                IconButton(systemImage: "xmark", label: "Đóng", small: true) { browser.note = nil }
            }
            .task(id: note) {
                try? await Task.sleep(for: .seconds(6))
                if browser.note == note { browser.note = nil }
            }
        }
    }

    private func bannerRow<Actions: View>(text: String, @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: text).font(Typography.control).foregroundStyle(Palette.text).lineLimit(2)
            actions()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgOverlay))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .padding(.bottom, 16)
    }
}
