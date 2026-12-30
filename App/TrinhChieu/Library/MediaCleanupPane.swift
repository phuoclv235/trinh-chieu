import CoreModel
import LibraryStore
import SwiftUI
import os

private let cleanupLog = Logger(.lib, "MediaCleanup")

/// Mục "Dọn media" của cửa sổ Thư viện (TS.3 PR 2, mẫu `design/library-care.html`): quét media không còn dùng ở
/// nền, chọn rồi chuyển vào thùng rác (giữ 30 ngày), Hoàn tác, khôi phục các lần dọn trước. Khoá nút dọn khi đang
/// Khoá, Tập dượt hay có nội dung trên màn chính.
struct MediaCleanupPane: View {
    let library: LibraryStore

    @Environment(AppEnvironment.self) private var environment
    @State private var report: MediaUsageReport?
    @State private var isScanning = false
    @State private var isMoving = false
    @State private var selection: Set<MediaID> = []
    @State private var lastTicket: MediaTrashTicket?
    @State private var trashed: [MediaTrashTicket] = []
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            if let report, !report.blockedBy.isEmpty {
                blockedBanner(report.blockedBy.count)
            }
            content
        }
        .overlay(alignment: .bottom) { banner }
        .task { await refreshTrash() }
    }

    // MARK: - Đầu

    private var busyReason: String? {
        guard let state = environment.show?.state else { return nil }
        if state.isLocked { return String(localized: "Đang Khoá: mở khoá rồi mới dọn được.") }
        if state.isRehearsal { return String(localized: "Đang Tập dượt: tắt Tập dượt rồi mới dọn được.") }
        if environment.isShowingOnProgram {
            return String(localized: "Đang có nội dung trên màn chính: xoá hết lớp rồi mới dọn được.")
        }
        return nil
    }

    private var selectedBytes: Int64 {
        report?.unused.filter { selection.contains($0.id) }.reduce(0) { $0 + $1.byteCount } ?? 0
    }

    private var head: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Dọn media").font(Typography.sourceTitle).foregroundStyle(Palette.text)
                Text(verbatim: subtitle).font(.system(size: 12.5)).foregroundStyle(Palette.text2)
                if let busyReason {
                    Text(verbatim: busyReason).font(Typography.caption).foregroundStyle(Palette.late)
                }
            }
            Spacer(minLength: 12)
            Button {
                Task { await scan() }
            } label: {
                Label {
                    Text(report == nil ? "Quét" : "Quét lại")
                } icon: {
                    Image(systemName: "magnifyingglass")
                }
            }
            .buttonStyle(ControlButtonStyle())
            .disabled(isScanning || isMoving)
            Button {
                Task { await moveSelected() }
            } label: {
                Label {
                    Text("Chuyển vào thùng rác")
                } icon: {
                    Image(systemName: "trash")
                }
            }
            .buttonStyle(ControlButtonStyle(kind: .primary))
            .disabled(selection.isEmpty || isMoving || busyReason != nil || report?.canClean != true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var subtitle: String {
        guard let report else {
            return String(
                localized: "Tìm ảnh, video, âm thanh không còn bài hát, chương trình, cảnh hay bảng bấm nhanh nào dùng."
            )
        }
        let count = report.unused.count
        let total = Self.bytes(report.totalUnusedBytes)
        let chosen =
            selection.isEmpty
            ? "" : UIText.s(" · đã chọn %@, giải phóng %@", "\(selection.count)", "\(Self.bytes(selectedBytes))")
        return UIText.s("%@ media không còn dùng, %@%@", "\(count)", "\(total)", "\(chosen)")
    }

    private func blockedBanner(_ count: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late).accessibilityHidden(true)
            Text(
                verbatim: UIText.s(
                    "Hệ thống chưa đọc được %@ tệp nên chưa thể dọn. Xử lý các tệp đó trước rồi quét lại.", "\(count)")
            )
            .font(Typography.control).foregroundStyle(Palette.text)
            Spacer()
            Button {
                FilePicker.revealInFinder(library.root)
            } label: {
                Text("Mở trong Finder")
            }
            .buttonStyle(ControlButtonStyle(small: true))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Palette.bgPanel)
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: - Bảng

    @ViewBuilder private var content: some View {
        if isScanning {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Đang quét thư viện…").font(Typography.caption).foregroundStyle(Palette.text3)
            }
            .padding(20)
            Spacer()
        } else if let report {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if report.unused.isEmpty {
                        Text("Không có media nào cần dọn.")
                            .font(Typography.control).foregroundStyle(Palette.text3)
                    } else {
                        table(report.unused)
                    }
                    if !trashed.isEmpty { trashSection }
                }
                .padding(20)
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    EmptyStateView(
                        systemImage: "photo.stack", title: "Chưa quét",
                        message: "Bấm Quét để tìm media không còn dùng. Media mới nhập trong 14 ngày luôn được giữ.")
                    if !trashed.isEmpty { trashSection }
                }
                .frame(maxWidth: .infinity)
                .padding(20)
            }
        }
    }

    private func table(_ rows: [MediaUsageReport.Candidate]) -> some View {
        let selectable = rows.filter { $0.protectedReason == nil }.map(\.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Toggle(
                    isOn: Binding(
                        get: { !selectable.isEmpty && Set(selectable).isSubset(of: selection) },
                        set: { selection = $0 ? Set(selectable) : [] })
                ) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .frame(width: 20)
                Text("Tên").frame(maxWidth: .infinity, alignment: .leading)
                Text("Loại").frame(width: 70, alignment: .leading)
                Text("Dung lượng").frame(width: 90, alignment: .trailing)
                Text("Nhập ngày").frame(width: 90, alignment: .trailing)
            }
            .font(Typography.caption).foregroundStyle(Palette.text3)
            .padding(.vertical, 6)
            Hairline()
            ForEach(rows) { row in
                let isProtected = row.protectedReason != nil
                HStack(spacing: 10) {
                    Toggle(
                        isOn: Binding(
                            get: { selection.contains(row.id) },
                            set: { on in
                                if on { selection.insert(row.id) } else { selection.remove(row.id) }
                            })
                    ) { EmptyView() }
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .disabled(isProtected)
                    .frame(width: 20)
                    HStack(spacing: 8) {
                        thumbnail(row)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: row.name).lineLimit(1)
                            if let reason = row.protectedReason {
                                Text(verbatim: reason).font(Typography.caption).foregroundStyle(Palette.text3)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: Self.kindName(row.kind)).frame(width: 70, alignment: .leading)
                    Text(verbatim: Self.bytes(row.byteCount)).frame(width: 90, alignment: .trailing)
                    Text(verbatim: row.importedAt.map(Self.day) ?? "–").frame(width: 90, alignment: .trailing)
                }
                .font(Typography.control)
                .foregroundStyle(isProtected ? Palette.text3 : Palette.text)
                .padding(.vertical, 6)
                Hairline()
            }
        }
    }

    /// Hình nhỏ 16:9 cao 27 (TS.3 mục PR 2): ảnh, video dùng hình của khung Media (tạo ở nền, có hạn giờ); âm thanh hay
    /// media đã mất thông tin thì biểu tượng loại.
    @ViewBuilder
    private func thumbnail(_ row: MediaUsageReport.Candidate) -> some View {
        if row.kind != .audio, let info = library.media[row.id] {
            MediaThumbnailView(info: info)
                .frame(width: 48, height: 27)
                .onAppear {
                    environment.mediaThumbnails.request(
                        info, file: environment.content?.mediaURL(row.id), libraryRoot: library.root)
                }
        } else {
            Image(systemName: Self.symbol(row.kind)).foregroundStyle(Palette.text3)
                .frame(width: 48, height: 27)
                .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgStage))
                .accessibilityHidden(true)
        }
    }

    private var trashSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Media trong thùng rác").font(Typography.blockTitle).foregroundStyle(Palette.text)
            Text("Tự dọn hẳn sau 30 ngày. Xem từng tệp, khôi phục lẻ ở nút thùng rác của khung Media.")
                .font(Typography.caption).foregroundStyle(Palette.text3)
            ForEach(trashed, id: \.folder) { ticket in
                HStack {
                    Text(verbatim: "\(Self.day(ticket.deletedAt)) · \(ticket.ids.count) media")
                        .font(Typography.control).foregroundStyle(Palette.text)
                    Spacer()
                    Button {
                        Task { await restore(ticket) }
                    } label: {
                        Text("Khôi phục")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(isMoving)
                }
                .padding(.vertical, 4)
                Hairline()
            }
        }
    }

    @ViewBuilder private var banner: some View {
        if let lastTicket {
            HStack(spacing: 10) {
                Text(verbatim: UIText.s("Đã chuyển %@ media vào thùng rác", "\(lastTicket.ids.count)"))
                    .font(Typography.control).foregroundStyle(Palette.text)
                Button {
                    Task { await restore(lastTicket) }
                } label: {
                    Text("Hoàn tác")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .keyboardShortcut("z", modifiers: .command)
                IconButton(systemImage: "xmark", label: "Đóng", small: true) { self.lastTicket = nil }
            }
            .modifier(BannerStyle())
        } else if let note {
            HStack(spacing: 10) {
                Text(verbatim: note).font(Typography.control).foregroundStyle(Palette.text).lineLimit(2)
                IconButton(systemImage: "xmark", label: "Đóng", small: true) { self.note = nil }
            }
            .modifier(BannerStyle())
        }
    }

    // MARK: - Việc

    private func scan() async {
        isScanning = true
        defer { isScanning = false }
        let found = await library.scanMediaUsage(liveState: environment.show?.state)
        report = found
        let allowed = Set(found.unused.filter { $0.protectedReason == nil }.map(\.id))
        selection = selection.intersection(allowed)
    }

    private func moveSelected() async {
        guard busyReason == nil, !selection.isEmpty else { return }
        isMoving = true
        defer { isMoving = false }
        do {
            let ticket = try await library.moveMediaToTrash(Array(selection), liveState: environment.show?.state)
            selection = []
            lastTicket = ticket.ids.isEmpty ? nil : ticket
            if ticket.ids.isEmpty {
                note = String(localized: "Không có media nào được dọn: các media đã chọn vừa được dùng lại.")
            }
        } catch let error as MediaCleanupError {
            note = error.message
        } catch {
            cleanupLog.error("Không dọn được media: \(String(describing: error), privacy: .public)")
            note = String(localized: "Hệ thống chưa dọn được media. Bạn quét lại rồi thử lần nữa.")
        }
        await refreshTrash()
        await scan()
    }

    private func restore(_ ticket: MediaTrashTicket) async {
        isMoving = true
        defer { isMoving = false }
        do {
            try await library.restoreMedia(ticket)
            if lastTicket?.folder == ticket.folder { lastTicket = nil }
            note = UIText.s("Đã khôi phục %@ media.", "\(ticket.ids.count)")
        } catch let error as MediaCleanupError {
            note = error.message
        } catch {
            cleanupLog.error(
                "Không khôi phục được media: \(String(describing: error), privacy: .public)")
            note = String(localized: "Hệ thống chưa khôi phục được media.")
        }
        await refreshTrash()
        if report != nil { await scan() }
    }

    private func refreshTrash() async {
        trashed = await library.trashedMedia().sorted { $0.deletedAt > $1.deletedAt }
    }

    // MARK: - Định dạng

    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    static func day(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.day, .month, .year], from: date)
        return String(format: "%02d/%02d/%04d", parts.day ?? 0, parts.month ?? 0, parts.year ?? 0)
    }

    static func symbol(_ kind: MediaKind) -> String {
        switch kind {
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        }
    }

    static func kindName(_ kind: MediaKind) -> String {
        switch kind {
        case .image: String(localized: "Ảnh")
        case .video: "Video"
        case .audio: String(localized: "Âm thanh")
        }
    }
}

/// Dải báo nổi ở đáy mục của cửa sổ Thư viện.
struct BannerStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgOverlay))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.lineStrong, lineWidth: 1))
            .padding(.bottom, 16)
    }
}
