import CoreModel
import Foundation
import LibraryStore
import SwiftUI
import VietText
import os

private let mediaTrashLog = Logger(.lib, "MediaTrash")

/// Ngăn Thùng rác ở khung Media (Phuoc chọn A 2026-12-29, mẫu `design/media-trash.html` phương án A1).
///
/// Thay phần lưới media khi bấm nút thùng rác ở đầu khung: media đã xoá nhóm theo lần xoá, mỗi thẻ có hình, tên, ngăn
/// cũ, số ngày còn giữ (vạch mảnh ở đáy thẻ, hồng khi còn dưới 3 ngày). Rê chuột để Khôi phục từng tệp, bấm ô góc để
/// chọn nhiều, Khôi phục cả lần xoá; Xoá hẳn luôn hỏi lại. `‹ Media` hoặc `Esc` để về.
struct MediaTrashPane: View {
    let onClose: () -> Void
    let onHide: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var items: [TrashedMediaItem] = []
    @State private var loaded = false
    @State private var query = ""
    @State private var selected: Set<MediaID> = []
    /// Chỗ dùng (tên chương trình, bộ) của media trong thùng rác, quét ở nền sau khi hiện danh sách.
    @State private var usedIn: [MediaID: String] = [:]
    @State private var purgeTarget: [TrashedMediaItem]?
    @State private var notice: Notice?
    @State private var noticeTask: Task<Void, Never>?

    /// Thông báo cuối ngăn; `undo` là các media vừa khôi phục (Hoàn tác thì đưa lại vào thùng rác).
    struct Notice: Equatable {
        var text: String
        var undo: [MediaID] = []
    }

    private var now: Date { Date() }

    private var filtered: [TrashedMediaItem] {
        let words = VietText.fold(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return items }
        return items.filter { item in
            let name = VietText.fold(item.info.originalName)
            return words.allSatisfy { name.contains($0) }
        }
    }

    /// Một lần xoá và các media của nó.
    struct Batch: Identifiable {
        var folder: String
        var deletedAt: Date
        var items: [TrashedMediaItem]
        var id: String { folder }
    }

    /// Các lần xoá theo thứ tự mới nhất trước.
    private var groups: [Batch] {
        var order: [String] = []
        var byFolder: [String: [TrashedMediaItem]] = [:]
        for item in filtered {
            if byFolder[item.folder] == nil { order.append(item.folder) }
            byFolder[item.folder, default: []].append(item)
        }
        return order.compactMap { folder in
            guard let list = byFolder[folder], let first = list.first else { return nil }
            return Batch(folder: folder, deletedAt: first.deletedAt, items: list)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !selected.isEmpty { selectionBar }
            if loaded && items.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(groups) { group in
                            section(deletedAt: group.deletedAt, items: group.items)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .scrollIndicators(.visible)
                footer
            }
        }
        .overlay(alignment: .bottom) {
            if let notice { noticeView(notice).padding(.bottom, 48) }
        }
        .background(Palette.bgPanel)
        .task(id: environment.contentRevision) { await reload() }
        .onExitCommand {
            if selected.isEmpty { onClose() } else { selected.removeAll() }
        }
        .confirmationDialog(
            Text(verbatim: purgeTitle),
            isPresented: Binding(
                get: { purgeTarget != nil }, set: { if !$0 { purgeTarget = nil } })
        ) {
            Button(role: .destructive) {
                if let target = purgeTarget { purge(target) }
            } label: {
                Text(verbatim: purgeButton)
            }
            Button(role: .cancel) {
            } label: {
                Text("Giữ lại")
            }
        } message: {
            Text(verbatim: purgeMessage)
        }
    }

    // MARK: - Đầu ngăn

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: onClose) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                    Text("Media")
                }
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            .help(Text("Về khung Media") + Text(verbatim: " (Esc)"))
            HStack(spacing: 6) {
                Image(systemName: "trash").font(.system(size: 13)).foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
                Text("Thùng rác").font(Typography.columnTitle).foregroundStyle(Palette.text)
            }
            .fixedSize()
            ViewThatFits(in: .horizontal) {
                Text(verbatim: UIText.s("%@ tệp · tự xoá hẳn sau 30 ngày", "\(items.count)"))
                    .font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1).fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
            Spacer(minLength: 8)
            if !items.isEmpty {
                TextField(text: $query) {
                    Text("Tìm trong thùng rác")
                }
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 120, maxWidth: 200)
            }
            IconButton(systemImage: "xmark", label: "Hide the media panel", shortcutHint: "⌥⌘M", small: true) {
                onHide()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var selectionBar: some View {
        HStack(spacing: 8) {
            Text(verbatim: UIText.s("Đã chọn %@ tệp", "\(selected.count)"))
                .font(Typography.controlStrong).foregroundStyle(Palette.text)
            Spacer(minLength: 8)
            Button {
                selected.removeAll()
            } label: {
                Text("Bỏ chọn")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            Button {
                purgeTarget = items.filter { selected.contains($0.id) }
            } label: {
                Text("Xoá hẳn")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            Button {
                restore(items.filter { selected.contains($0.id) })
            } label: {
                Label {
                    Text(verbatim: UIText.s("Khôi phục %@ tệp", "\(selected.count)"))
                } icon: {
                    Image(systemName: "arrow.uturn.backward")
                }
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(Palette.accentSoft)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func section(deletedAt: Date, items list: [TrashedMediaItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(verbatim: MediaTrashText.when(deletedAt, now: now))
                    .font(Typography.controlStrong).foregroundStyle(Palette.text2)
                Text(verbatim: UIText.s("· %@ tệp", "\(list.count)"))
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                Spacer(minLength: 8)
                Button {
                    restore(list)
                } label: {
                    Label {
                        Text("Khôi phục cả lần này")
                    } icon: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 12, alignment: .top)], spacing: 16) {
                ForEach(list) { item in
                    MediaTrashCard(
                        item: item, daysLeft: item.daysLeft(now: now), usedIn: usedIn[item.id],
                        isSelected: selected.contains(item.id), selecting: !selected.isEmpty,
                        onToggle: { toggle(item.id) }, onRestore: { restore([item]) },
                        onPurge: { purgeTarget = [item] })
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text("Khôi phục đưa tệp về đúng ngăn và các trang đã dùng nó.")
                .font(Typography.small).foregroundStyle(Palette.text3).lineLimit(1)
            Spacer(minLength: 8)
            Button {
                purgeTarget = items
            } label: {
                Text("Xoá hẳn tất cả…").font(Typography.small).foregroundStyle(Palette.danger).underline()
            }
            .buttonStyle(.plain)
            .disabled(items.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Hairline() }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "trash").font(.system(size: 26, weight: .light)).foregroundStyle(Palette.text3)
                .padding(.bottom, 6).accessibilityHidden(true)
            Text("Thùng rác trống").font(Typography.bodyStrong).foregroundStyle(Palette.text2)
            Text("Media bạn xoá sẽ nằm đây 30 ngày.").font(Typography.body).foregroundStyle(Palette.text3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func noticeView(_ notice: Notice) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark").foregroundStyle(Palette.ok).accessibilityHidden(true)
            Text(verbatim: notice.text).font(Typography.body).foregroundStyle(Palette.text).lineLimit(1)
            if !notice.undo.isEmpty {
                Button {
                    undoRestore(notice.undo)
                } label: {
                    Text("Hoàn tác")
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: 40)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.bgOverlay))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
        .transition(.opacity)
    }

    // MARK: - Hộp Xoá hẳn

    private var purgeTitle: String {
        let target = purgeTarget ?? []
        if target.count == 1, let first = target.first {
            return UIText.s("Xoá hẳn “%@” khỏi máy?", "\(first.info.originalName)")
        }
        return UIText.s("Xoá hẳn %@ tệp khỏi máy?", "\(target.count)")
    }

    private var purgeButton: String {
        let count = purgeTarget?.count ?? 0
        return count == 1 ? String(localized: "Xoá hẳn") : UIText.s("Xoá hẳn %@ tệp", "\(count)")
    }

    private var purgeMessage: String {
        let names = (purgeTarget ?? []).map(\.info.originalName)
        let shown = names.prefix(5).joined(separator: ", ")
        let more = names.count > 5 ? UIText.s(" và %@ tệp khác", "\(names.count - 5)") : ""
        let lead = names.count > 1 ? shown + more + ". " : ""
        return lead + String(localized: "Không khôi phục được nữa.")
    }

    // MARK: - Việc

    private func toggle(_ id: MediaID) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func reload() async {
        guard let library = environment.library else {
            items = []
            loaded = true
            return
        }
        items = await library.trashedMediaItems()
        loaded = true
        selected.formIntersection(Set(items.map(\.id)))
        guard !items.isEmpty else { return }
        let ids = Set(items.map(\.id))
        let report = await library.scanMediaUsage(graceDays: 0)
        var names: [MediaID: String] = [:]
        for id in ids {
            let references = report.used[id] ?? []
            if let reference = references.first(where: { $0.owner == .plan })
                ?? references.first(where: {
                    $0.owner == .presentation
                })
            {
                names[id] = reference.title
            }
        }
        usedIn = names
    }

    private func restore(_ list: [TrashedMediaItem]) {
        guard let library = environment.library, !list.isEmpty else { return }
        Task {
            var restored: [MediaID] = []
            var failed = false
            for (folder, group) in Dictionary(grouping: list, by: \.folder) {
                do {
                    restored += try await library.restoreMedia(group.map(\.id), from: folder)
                } catch {
                    failed = true
                    mediaTrashLog.error("Không khôi phục được media: \(String(describing: error), privacy: .public)")
                }
            }
            selected.subtract(restored)
            await reload()
            if failed {
                show(Notice(text: String(localized: "Có tệp chưa khôi phục được. Bạn thử lại.")))
            } else if restored.count == 1, let item = list.first(where: { $0.id == restored[0] }) {
                let role = MediaTrashText.place(item.info)
                show(
                    Notice(
                        text: UIText.s("Đã khôi phục %@ về ngăn %@", "\(item.info.originalName)", "\(role)"),
                        undo: restored))
            } else if !restored.isEmpty {
                show(Notice(text: UIText.s("Đã khôi phục %@ tệp", "\(restored.count)"), undo: restored))
            }
        }
    }

    private func undoRestore(_ ids: [MediaID]) {
        guard let library = environment.library else { return }
        Task {
            do {
                _ = try await library.deleteMedia(ids, liveState: environment.show?.state)
                show(nil)
            } catch let error as MediaCleanupError {
                show(Notice(text: error.message))
            } catch {
                show(Notice(text: String(localized: "Hệ thống chưa hoàn tác được. Bạn thử lại.")))
            }
            await reload()
        }
    }

    private func purge(_ list: [TrashedMediaItem]) {
        guard let library = environment.library else { return }
        var failed = false
        for (folder, group) in Dictionary(grouping: list, by: \.folder) {
            do {
                try library.purgeTrashedMedia(group.map(\.id), from: folder)
            } catch {
                failed = true
                mediaTrashLog.error("Không xoá hẳn được media: \(String(describing: error), privacy: .public)")
            }
        }
        mediaTrashLog.notice("Đã xoá hẳn \(list.count, privacy: .public) media trong thùng rác")
        selected.subtract(list.map(\.id))
        purgeTarget = nil
        if failed { show(Notice(text: String(localized: "Có tệp chưa xoá hẳn được. Bạn thử lại."))) }
        Task { await reload() }
    }

    private func show(_ value: Notice?) {
        noticeTask?.cancel()
        withAnimation(.easeOut(duration: 0.16)) { notice = value }
        guard value != nil else { return }
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.16)) { notice = nil }
        }
    }
}

/// Thẻ một media trong thùng rác: ảnh thu nhỏ mờ bớt (rõ khi rê chuột hay đã chọn), ô chọn ở góc trái, nút Khôi phục
/// ở góc phải khi rê chuột, vạch hạn giữ ở đáy.
private struct MediaTrashCard: View {
    let item: TrashedMediaItem
    let daysLeft: Int
    let usedIn: String?
    let isSelected: Bool
    let selecting: Bool
    let onToggle: () -> Void
    let onRestore: () -> Void
    let onPurge: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    private var soon: Bool { daysLeft <= 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack {
                MediaThumbnailView(info: item.info, checkerboard: item.info.effectiveRole(hasAlpha: nil) == .overlay)
                    .saturation(isHovered || isSelected ? 1 : 0.55)
                    .brightness(isHovered || isSelected ? 0 : -0.12)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isSelected ? Palette.accent : Palette.lineStrong, lineWidth: isSelected ? 2 : 1)
            )
            .overlay(alignment: .bottom) { lifeBar }
            .overlay(alignment: .bottomLeading) { durationBadge }
            .overlay(alignment: .topLeading) {
                if isHovered || selecting || isSelected { checkbox }
            }
            .overlay(alignment: .topTrailing) {
                if isHovered { restoreButton }
            }
            HStack(spacing: 5) {
                LayerTag(kind: MediaTrashText.tab(item.info).layerTag, size: 11)
                Text(verbatim: item.info.originalName)
                    .font(Typography.caption).foregroundStyle(Palette.text2).lineLimit(1).truncationMode(.middle)
            }
            HStack(spacing: 5) {
                Text(verbatim: MediaTrashText.place(item.info))
                Text(verbatim: "·")
                Text(verbatim: UIText.s("Còn %@ ngày", "\(daysLeft)"))
                    .foregroundStyle(soon ? Palette.warn : Palette.text3)
            }
            .font(Typography.small).foregroundStyle(Palette.text3).lineLimit(1)
            if let usedIn {
                HStack(spacing: 4) {
                    Image(systemName: "list.bullet").font(.system(size: 9)).accessibilityHidden(true)
                    Text(verbatim: UIText.s("Dùng ở %@", "\(usedIn)")).lineLimit(1).truncationMode(.tail)
                }
                .font(Typography.small).foregroundStyle(Palette.text3)
                .help(Text("Các trang dùng tệp này đang báo thiếu tệp; khôi phục thì hiện lại."))
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { if selecting { onToggle() } }
        .contextMenu {
            Button(action: onRestore) {
                Text("Khôi phục")
            }
            Button(action: onToggle) {
                if isSelected { Text("Bỏ chọn") } else { Text("Chọn") }
            }
            Divider()
            Button(role: .destructive, action: onPurge) {
                Text("Xoá hẳn…")
            }
        }
        .help(Text(verbatim: item.info.originalName))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: item.info.originalName))
        .onAppear {
            environment.mediaThumbnails.request(
                item.info, file: item.fileURL, libraryRoot: environment.library?.root)
        }
    }

    private var lifeBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.08))
                Rectangle().fill(soon ? Palette.warn : Palette.text3)
                    .frame(width: proxy.size.width * min(1, max(0, Double(daysLeft) / 30)))
            }
        }
        .frame(height: 3)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: Metrics.radius, bottomTrailingRadius: Metrics.radius))
        .help(Text(verbatim: UIText.s("Còn %@ ngày rồi tự xoá hẳn", "\(daysLeft)")))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var durationBadge: some View {
        if let duration = item.info.duration, item.info.kind != .image {
            Text(verbatim: MediaTrashText.duration(duration))
                .font(Typography.numberSmall).foregroundStyle(.white)
                .padding(.horizontal, 5)
                .frame(height: 16)
                .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.66)))
                .padding(.leading, 4)
                .padding(.bottom, 7)
        }
    }

    private var checkbox: some View {
        Button(action: onToggle) {
            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(isSelected ? Palette.accent : Color.black.opacity(0.45))
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(isSelected ? Palette.accent : Color.white.opacity(0.7), lineWidth: 1.5)
                if isSelected {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.onAccent)
                }
            }
            .frame(width: 18, height: 18)
        }
        .buttonStyle(.plain)
        .padding(5)
        .accessibilityLabel(Text(verbatim: UIText.s("Chọn %@", "\(item.info.originalName)")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var restoreButton: some View {
        Button(action: onRestore) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.uturn.backward").font(.system(size: 10, weight: .semibold))
                Text("Khôi phục").font(Typography.small.weight(.medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.72)))
        }
        .buttonStyle(.plain)
        .padding(5)
        .accessibilityLabel(Text(verbatim: UIText.s("Khôi phục %@", "\(item.info.originalName)")))
    }
}

/// Chữ của ngăn Thùng rác (thuần).
enum MediaTrashText {
    /// Ngăn cũ của media (âm thanh vào ngăn Âm thanh).
    static func tab(_ info: MediaAssetInfo) -> MediaRoleTab {
        if info.kind == .audio { return .audio }
        return MediaRoleTab(role: info.effectiveRole(hasAlpha: nil) ?? .background)
    }

    static func place(_ info: MediaAssetInfo) -> String {
        tab(info).title
    }

    /// "Hôm nay, 16:42", "Hôm qua, 09:15", hoặc ngày "20/12".
    static func when(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        if calendar.isDate(date, inSameDayAs: now) {
            return UIText.s("Hôm nay, %@", time)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return UIText.s("Hôm qua, %@", time)
        }
        return date.formatted(.dateTime.day(.twoDigits).month(.twoDigits))
    }

    static func duration(_ seconds: Double) -> String {
        let total = max(0, Int(saturating: seconds.rounded()))
        return total >= 3_600
            ? String(format: "%d:%02d:%02d", total / 3_600, total / 60 % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}

extension Notification.Name {
    /// Mở ngăn Thùng rác của khung Media (nút "Mở thùng rác" ở thông báo vừa xoá, Dọn media).
    static let mediaTrashOpen = Notification.Name("TrinhChieu.mediaTrashOpen")
}

/// Thông báo sau khi xoá một media ở khung Media (mẫu `design/media-trash.html` trạng thái `deleted`): Mở thùng rác,
/// Hoàn tác (`⌘Z`). Tự ẩn sau 6 giây.
struct MediaDeletedToast: View {
    /// Câu báo đã soạn sẵn (``MediaDeleteText/deleted(count:name:)``).
    let message: String
    let onOpen: () -> Void
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash").foregroundStyle(Palette.text3).accessibilityHidden(true)
            Text(verbatim: message)
                .font(Typography.body).foregroundStyle(Palette.text).lineLimit(1).truncationMode(.middle)
            Button(action: onOpen) {
                Text("Mở thùng rác")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            Button(action: onUndo) {
                HStack(spacing: 6) {
                    Text("Hoàn tác")
                    Text(verbatim: "⌘Z").font(Typography.numberSmall).foregroundStyle(Palette.text3)
                }
            }
            .buttonStyle(ControlButtonStyle(small: true))
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(minHeight: 40)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.bgOverlay))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
        .transition(.opacity)
    }
}
