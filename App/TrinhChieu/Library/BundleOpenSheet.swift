import AppKit
import CoreModel
import LibraryStore
import SwiftUI
import UniformTypeIdentifiers
import os

private let bundleLog = Logger(.lib, "BundleOpen")

/// Một lần mở gói mang đi: tệp `.tcbundle` người trực vừa chọn.
struct BundleOpenRequest: Identifiable, Equatable {
    let id = UUID()
    let url: URL
}

/// Menu Tệp › "Mở gói mang đi…" (⌘O, G2): chọn tệp `.tcbundle` rồi mở hộp xem trước trên cửa sổ chính.
struct BundleOpenCommands: Commands {
    let environment: AppEnvironment

    var body: some Commands {
        CommandGroup(after: .importExport) {
            Button("Mở gói mang đi…") { BundleOpenSheet.choose(environment: environment) }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(environment.library == nil)
        }
    }
}

extension AppEnvironment {
    /// Kéo tệp `.tcbundle` từ Finder vào cửa sổ chính (G2, mẫu A): mở hộp xem trước của tệp gói đầu tiên. Trả `true`
    /// khi đã nhận một gói; những tệp còn lại (không phải gói) để nơi thả tự xử lý. Đang có hộp gói mở thì bỏ qua.
    @discardableResult
    func openDroppedBundle(_ urls: [URL]) -> Bool {
        guard library != nil, bundleOpen == nil,
            let url = urls.first(where: { $0.isFileURL && BundleOpenSheet.isBundle($0) })
        else { return false }
        bundleOpen = BundleOpenRequest(url: url)
        return true
    }
}

/// Hộp "Mở gói mang đi" (G2, mẫu `design/bundle-open.html` phương án A, Phuoc chọn 2026-12-23): ba ô số (sẽ thêm,
/// giống hệt, trùng khác nội dung), mục trùng chọn từng dòng (mặc định Giữ cả hai; mục đang lên màn không Thay được),
/// danh sách sẽ thêm, dòng media, bản Kinh Thánh thiếu; rồi đang nhập (tiến độ chép media), đã nhập, gói hỏng.
///
/// Đọc gói và chép media chạy ở nền (`LibraryStore`); lỗi của gói chỉ dừng ở hộp này, thư viện không đổi gì.
struct BundleOpenSheet: View {
    let request: BundleOpenRequest
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    private enum Phase {
        case reading
        case preview(BundleImportSummary)
        case importing(BundleImportSummary, BundleImportProgress?)
        case done(BundleImportSummary, BundleImportOutcome)
        case failed(String)
    }

    @State private var phase: Phase = .reading
    @State private var choices: [UUID: ConflictResolution] = [:]
    /// Việc nhập đang chạy; "Dừng" huỷ nó (thư viện không đổi, `LibraryStore.importBundle`).
    @State private var importTask: Task<Void, Never>?
    /// Vừa dừng giữa chừng: hộp quay về xem trước kèm một dòng báo.
    @State private var stopped = false

    static var fileType: UTType { UTType(filenameExtension: "tcbundle", conformingTo: .data) ?? .data }

    nonisolated static func isBundle(_ url: URL) -> Bool { url.pathExtension.lowercased() == "tcbundle" }

    /// Hộp chọn tệp gắn vào cửa sổ chính; chọn xong thì mở hộp xem trước.
    @MainActor static func choose(environment: AppEnvironment) {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Mở gói mang đi")
        panel.prompt = String(localized: "Mở gói")
        panel.allowedContentTypes = [fileType]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            environment.bundleOpen = BundleOpenRequest(url: url)
        }
        if let window = NSApp.mainWindow ?? NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            panel.begin(completionHandler: finish)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 12)
            ScrollView {
                content
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 520)
            .fixedSize(horizontal: false, vertical: true)
            Hairline()
            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Palette.bgPanel)
        }
        .frame(width: 600)
        .background(Palette.bgOverlay)
        .task { await read() }
        // Hộp đóng vì lý do khác (cửa sổ đóng) giữa lúc nhập: dừng như bấm Dừng, không để dữ liệu dở.
        .onDisappear { importTask?.cancel() }
    }

    // MARK: - Đầu hộp

    private var title: String {
        switch phase {
        case .reading, .preview: String(localized: "Mở gói mang đi")
        case .importing: String(localized: "Đang nhập gói")
        case .done: String(localized: "Đã nhập gói")
        case .failed: String(localized: "Không mở được gói")
        }
    }

    private var subtitle: String {
        switch phase {
        case .reading: String(localized: "Đang đọc gói…")
        case .preview(let summary), .importing(let summary, _), .done(let summary, _): summary.subtitle()
        case .failed: String(localized: "Gói mang đi")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title)
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            HStack(spacing: 12) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.text2)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
                    .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: request.url.lastPathComponent)
                        .font(Typography.bodyStrong)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(verbatim: subtitle)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: - Thân hộp

    @ViewBuilder private var content: some View {
        switch phase {
        case .reading:
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, minHeight: 80)
        case .preview(let summary):
            preview(summary)
        case .importing(_, let progress):
            importing(progress)
        case .done(let summary, let outcome):
            VStack(alignment: .leading, spacing: 16) {
                let done = summary.doneText(outcome)
                note("checkmark.circle", lead: done.lead, rest: done.rest, tint: Palette.ok)
                if let bible = summary.bibleNote {
                    note("book", lead: bible.lead, rest: bible.rest, tint: Palette.late)
                }
            }
        case .failed(let message):
            note(
                "exclamationmark.triangle", lead: message,
                rest: String(
                    localized: """
                        Tệp có thể chưa chép xong hoặc bị hỏng khi gửi. Bạn nhờ người gửi xuất lại gói, hoặc chép lại \
                        từ ổ USB.
                        """), tint: Palette.late)
        }
    }

    private func preview(_ summary: BundleImportSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if stopped {
                note(
                    "stop.circle", lead: String(localized: "Đã dừng nhập."),
                    rest: String(
                        localized: "Thư viện giữ nguyên như trước, không còn tệp chép dở. Bấm Nhập để làm lại từ đầu."),
                    tint: Palette.late)
            }
            counts(summary)
            if !summary.conflicts.isEmpty {
                conflicts(summary)
            }
            if !summary.additions.isEmpty {
                section(String(localized: "Sẽ thêm"), icon: "plus") {
                    rows(summary.additions) { _ in EmptyView() }
                }
            }
            if let media = summary.mediaNote {
                note("film", lead: media.lead, rest: media.rest, tint: Palette.text3)
            }
            if let bible = summary.bibleNote {
                note("book", lead: bible.lead, rest: bible.rest, tint: Palette.late)
            }
        }
    }

    private func counts(_ summary: BundleImportSummary) -> some View {
        HStack(spacing: 1) {
            count(summary.addCount, String(localized: "Sẽ thêm"), summary.addBreakdown)
            count(
                summary.unchangedCount, String(localized: "Đã có, giống hệt"),
                String(localized: "Bỏ qua, không chép lại"))
            count(
                summary.conflictCount, String(localized: "Trùng, khác nội dung"),
                summary.conflictCount > 0
                    ? String(localized: "Bạn chọn cách xử lý bên dưới") : String(localized: "Không có"),
                late: summary.conflictCount > 0)
        }
        .background(Palette.line)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusLarge))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private func count(_ value: Int, _ label: String, _ detail: String, late: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(value)")
                .font(.system(size: 26, weight: .semibold).monospacedDigit())
                .foregroundStyle(late ? Palette.late : Palette.text)
            Text(verbatim: label).font(Typography.caption).foregroundStyle(Palette.text2)
            Text(verbatim: detail).font(Typography.small).foregroundStyle(Palette.text3).lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.bgPanel)
    }

    private func conflicts(_ summary: BundleImportSummary) -> some View {
        let locked = lockedIDs
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late)
                Text("Trùng, khác nội dung")
                Spacer(minLength: 0)
                Button {
                    for row in summary.conflicts { choices[row.id] = .keepBoth }
                } label: {
                    Text("Giữ cả hai cho tất cả")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            }
            .font(Typography.caption.weight(.semibold))
            .foregroundStyle(Palette.text2)
            rows(summary.conflicts, conflict: true, locked: locked) { row in
                SegmentedChoice(
                    options: [
                        .init(value: ConflictResolution.keepBoth, title: String(localized: "Giữ cả hai")),
                        .init(value: .replace, title: String(localized: "Thay bản này")),
                        .init(value: .skip, title: String(localized: "Bỏ qua")),
                    ],
                    selection: Binding(
                        get: { summary.resolutions(choices, locked: locked)[row.id] ?? .keepBoth },
                        set: { choices[row.id] = $0 }),
                    accessibilityTitle: Text(verbatim: UIText.s("Cách xử lý “%@”", "\(row.title)")), small: true,
                    disabled: locked.contains(row.id) ? [.replace] : [],
                    disabledHelp: String(localized: "Đang lên màn: nhập xong rồi thay ở Soạn thảo"))
            }
            note(
                "arrow.uturn.backward", lead: "",
                rest: String(
                    localized: """
                        Giữ cả hai: bản trong gói thêm “(bản sao)”. Thay: bản cũ vào Thùng rác của thư viện, lấy lại \
                        được trong 30 ngày.
                        """), tint: Palette.text3)
        }
    }

    private func section<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content)
        -> some View
    {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: icon)
            }
            .font(Typography.caption.weight(.semibold))
            .foregroundStyle(Palette.text2)
            content()
        }
    }

    private func rows<Trailing: View>(
        _ rows: [BundleImportSummary.Row], conflict: Bool = false, locked: Set<UUID> = [],
        @ViewBuilder trailing: @escaping (BundleImportSummary.Row) -> Trailing
    ) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { Hairline() }
                HStack(spacing: 12) {
                    Image(systemName: Self.icon(row))
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.text3)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: row.title)
                            .font(Typography.controlStrong)
                            .foregroundStyle(Palette.text)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        let isLocked = locked.contains(row.id)
                        Text(verbatim: isLocked ? Self.lockText(row) : row.detail)
                            .font(Typography.small)
                            .foregroundStyle(isLocked ? Palette.late : Palette.text3)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    trailing(row)
                }
                .padding(.leading, 16)
                .padding(.trailing, 12)
                .padding(.vertical, 10)
                .background(Palette.bgPanel)
                .overlay(alignment: .leading) {
                    if conflict { Rectangle().fill(Palette.late).frame(width: 2) }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusLarge))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func importing(_ progress: BundleImportProgress?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(
                    verbatim: progress.map { $0.totalFiles > 0 ? $0.text : String(localized: "Đang ghi vào thư viện") }
                        ?? String(localized: "Đang đọc gói")
                )
                .font(Typography.caption.weight(.semibold))
                .foregroundStyle(Palette.text2)
                if let progress, progress.totalFiles > 0 {
                    ProgressView(value: progress.fraction)
                        .progressViewStyle(.linear)
                        .tint(Palette.accent)
                } else {
                    ProgressView().progressViewStyle(.linear).tint(Palette.accent)
                }
            }
            note(
                "dot.radiowaves.left.and.right", lead: "",
                rest: String(
                    localized: "Chép chạy ở nền, đầu ra vẫn chạy như thường. Dừng giữa chừng thì thư viện giữ nguyên."),
                tint: Palette.text3)
        }
    }

    private func note(_ icon: String, lead: String, rest: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon).foregroundStyle(tint)
            (Text(verbatim: lead.isEmpty ? "" : lead + " ").foregroundStyle(Palette.text2).fontWeight(.semibold)
                + Text(verbatim: rest).foregroundStyle(Palette.text3))
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Typography.caption)
        .lineSpacing(2)
    }

    // MARK: - Chân hộp

    @ViewBuilder private var footer: some View {
        HStack(spacing: 8) {
            switch phase {
            case .reading:
                Spacer()
                cancelButton
            case .preview(let summary):
                Text(verbatim: summary.footnote(summary.resolutions(choices, locked: lockedIDs)))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                Spacer()
                cancelButton
                Button {
                    importTask = Task { await runImport(summary) }
                } label: {
                    Label("Nhập vào thư viện", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            case .importing:
                Spacer()
                Button {
                    importTask?.cancel()
                } label: {
                    Label("Dừng nhập", systemImage: "stop.fill")
                }
                .buttonStyle(ControlButtonStyle())
                .keyboardShortcut(.cancelAction)
                .help("Dừng giữa chừng: thư viện giữ nguyên như trước khi nhập, không còn tệp chép dở.")
            case .done(_, let outcome):
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("Đóng")
                }
                .buttonStyle(ControlButtonStyle(kind: outcome.planID == nil ? .primary : .standard))
                .keyboardShortcut(outcome.planID == nil ? .defaultAction : .cancelAction)
                if let planID = outcome.planID {
                    Button {
                        environment.openPlan(planID)
                        dismiss()
                    } label: {
                        Label("Mở chương trình", systemImage: "calendar")
                    }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                }
            case .failed:
                Text("Thư viện không bị đổi gì.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                Spacer()
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([request.url])
                } label: {
                    Label("Hiện trong Finder", systemImage: "folder")
                }
                .buttonStyle(ControlButtonStyle())
                Button {
                    dismiss()
                } label: {
                    Text("Đóng")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var cancelButton: some View {
        Button {
            dismiss()
        } label: {
            Text("Huỷ")
        }
        .buttonStyle(ControlButtonStyle())
        .keyboardShortcut(.cancelAction)
    }

    // MARK: - Việc

    /// Mục đang lên màn: bộ trình chiếu trên màn chính và chương trình đang mở ở Trực tiếp.
    private var lockedIDs: Set<UUID> {
        guard let show = environment.show else { return [] }
        var ids: Set<UUID> = []
        if let content = environment.content {
            ids = show.state.presentationsOnAir(provider: content)
        }
        if let plan = show.state.activePlanID { ids.insert(plan) }
        return ids
    }

    private func read() async {
        guard let library = environment.library else {
            phase = .failed(String(localized: "Thư viện chưa mở xong."))
            return
        }
        do {
            let inspection = try await library.inspectBundle(at: request.url)
            let summary = BundleImportSummary(inspection)
            choices = summary.defaultResolutions
            phase = .preview(summary)
        } catch {
            bundleLog.error("Không đọc được gói: \(String(describing: error), privacy: .public)")
            phase = .failed(Self.message(error))
        }
    }

    private func runImport(_ summary: BundleImportSummary) async {
        guard let library = environment.library else { return }
        let resolutions = summary.resolutions(choices, locked: lockedIDs)
        stopped = false
        phase = .importing(summary, nil)
        defer { importTask = nil }
        do {
            let outcome = try await library.importBundle(at: request.url, resolutions: resolutions) { progress in
                phase = .importing(summary, progress)
            }
            bundleLog.info(
                "Đã nhập gói: \(outcome.importedIDs.count) mục, \(outcome.copiedMediaCount) tệp media")
            phase = .done(summary, outcome)
        } catch is CancellationError {
            bundleLog.info("Đã dừng nhập gói giữa chừng; thư viện không đổi")
            stopped = true
            phase = .preview(summary)
        } catch {
            bundleLog.error("Không nhập được gói: \(String(describing: error), privacy: .public)")
            phase = .failed(Self.message(error))
        }
    }

    private static func message(_ error: Error) -> String {
        if let error = error as? LibraryStoreError { return error.message }
        return String(localized: "Hệ thống không đọc được gói này.")
    }

    private static func icon(_ row: BundleImportSummary.Row) -> String {
        switch row.kind {
        case .plan: "calendar"
        case .presentation: row.isSong ? "music.note" : "doc.text"
        case .theme: "paintpalette"
        case .look: "rectangle.on.rectangle"
        default: "doc"
        }
    }

    private static func lockText(_ row: BundleImportSummary.Row) -> String {
        row.kind == .plan
            ? String(localized: "Đang mở ở Trực tiếp: chưa thay được, chọn Giữ cả hai hoặc Bỏ qua")
            : String(localized: "Đang lên màn: chưa thay được, chọn Giữ cả hai hoặc Bỏ qua")
    }
}
