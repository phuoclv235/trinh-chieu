import AppKit
import CoreModel
import LibraryStore
import SwiftUI
import UniformTypeIdentifiers
import os

/// Tìm lại tệp media bị thiếu ở khung Media (Phuoc 2026-12-30: "cho phép link lại tệp bị thiếu").
///
/// Mã media là mã băm nội dung, nên tệp tìm được phải đúng nội dung tệp cũ: gắn lại xong mọi trang, danh sách phát,
/// Bảng bấm nhanh dùng lại ngay, không sửa tài liệu nào. Tệp đã sửa, xuất lại (khác nội dung) thì báo, không gắn.
@MainActor @Observable final class MediaRelinkSearch {
    /// Đang tìm trong thư mục.
    private(set) var isRunning = false
    /// Số tệp đã xem trong lần tìm đang chạy.
    private(set) var scanned = 0
    /// Câu báo kết quả lần tìm vừa xong (hộp thoại).
    var result: String?
    private var task: Task<Void, Never>?

    /// Tìm `ids` trong `folder` ở nền. Một lần một thư mục: đang tìm thì bỏ qua.
    func start(_ ids: [MediaID], in folder: URL, library: LibraryStore) {
        guard !isRunning, !ids.isEmpty else { return }
        isRunning = true
        scanned = 0
        // Giữ `self` mạnh: lần tìm có hạn (huỷ được), xong là nhả. Lớp chạy trên luồng chính nên gửi qua được.
        task = Task { [self] in
            let report = await library.findMissingMedia(ids, in: folder) { [self] count in
                Task { @MainActor in self.scanned = count }
            }
            isRunning = false
            task = nil
            result = MediaRelinkText.report(report, cancelled: Task.isCancelled)
        }
    }

    /// Dừng lần tìm đang chạy; tệp đã tìm thấy trước lúc dừng vẫn được gắn.
    func cancel() {
        task?.cancel()
    }
}

/// Câu chữ của tìm lại tệp.
enum MediaRelinkText {
    static func report(_ report: MediaRelinkReport, cancelled: Bool) -> String {
        let found = report.relinked.count
        let missing = report.notFound.count
        var lines: [String] = []
        if found > 0 {
            lines.append(UIText.s("Hệ thống đã gắn lại %@ tệp.", "\(found)"))
        } else {
            lines.append(String(localized: "Hệ thống chưa thấy tệp nào khớp trong thư mục này."))
        }
        if missing > 0 {
            lines.append(UIText.s("Còn %@ tệp chưa thấy.", "\(missing)"))
        }
        if cancelled || report.stopped {
            lines.append(UIText.s("Đã dừng sau khi xem %@ tệp.", "\(report.scannedFiles)"))
        }
        return lines.joined(separator: " ")
    }

    /// Loại tệp hộp chọn nhận cho một loại media.
    static func contentTypes(for kind: MediaKind) -> [UTType] {
        switch kind {
        case .image: return [.image]
        case .video: return [.movie, UTType(filenameExtension: GeneratedBackground.fileExtension) ?? .data]
        case .audio: return [.audio]
        }
    }
}

extension AppEnvironment {
    /// Hỏi tệp cho một media thiếu rồi gắn lại (ở nền). Tệp khác nội dung hay khác loại: báo bằng hộp thoại.
    func chooseFileToRelink(_ info: MediaAssetInfo) {
        guard let library else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = MediaRelinkText.contentTypes(for: info.kind)
        panel.message = UIText.s("Chọn tệp \"%@\" ở chỗ mới", "\(info.originalName)")
        panel.prompt = String(localized: "Gắn lại")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                try await library.relinkMedia(info.id, from: url)
            } catch {
                let alert = NSAlert()
                alert.messageText = String(localized: "Chưa gắn lại được tệp")
                alert.informativeText = MediaRelinkText.message(for: error)
                alert.runModal()
            }
        }
    }

    /// Hỏi một thư mục rồi tìm các media thiếu `ids` trong đó (cả thư mục con) ở nền.
    func chooseFolderToRelink(_ ids: [MediaID], search: MediaRelinkSearch) {
        guard let library, !ids.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = String(localized: "Chọn thư mục hay ổ có các tệp bị thiếu (Hệ thống tìm cả thư mục con)")
        panel.prompt = String(localized: "Tìm ở đây")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        search.start(ids, in: url, library: library)
    }
}

/// Thay media bằng tệp khác nội dung (Phuoc 2026-12-30, phương án A: "Thay bằng tệp khác…").
extension AppEnvironment {
    /// Hỏi tệp mới cho `info`, rồi đổi mọi chỗ dùng sang tệp đó (ở nền); `⌘Z` trả lại.
    func chooseFileToReplace(_ info: MediaAssetInfo) {
        guard let library else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = MediaRelinkText.contentTypes(for: info.kind)
        panel.message = UIText.s(
            "Chọn tệp thay cho \"%@\". Mọi trang, danh sách phát, Bảng bấm nhanh đang dùng tệp cũ sẽ dùng tệp mới.",
            "\(info.originalName)")
        panel.prompt = String(localized: "Thay")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let ticket = try await library.replaceMedia(info.id, with: url, liveState: show?.state)
                guard ticket.newID != info.id else { return }
                mediaReplaceUndo = ticket
                mediaDeleteUndo = nil
                mediaRoleUndo = nil
                let from = info.id.rawValue
                let to = ticket.newID.rawValue
                let count = ticket.changedCount
                mediaReplaceLog.notice(
                    // giữ tiếng Việt: nhật ký
                    "Thay media \(from, privacy: .public) bằng \(to, privacy: .public), \(count) tài liệu")
            } catch {
                let alert = NSAlert()
                alert.messageText = String(localized: "Chưa thay được tệp")
                alert.informativeText = MediaRelinkText.message(for: error)
                alert.runModal()
            }
        }
    }

    /// `⌘Z` ngay sau khi thay media. Không có gì để hoàn tác thì `false`.
    func undoMediaReplace() -> Bool {
        guard let library, let ticket = mediaReplaceUndo else { return false }
        mediaReplaceUndo = nil
        Task {
            do {
                try await library.undoReplaceMedia(ticket)
            } catch {
                mediaReplaceLog.error(
                    // giữ tiếng Việt: nhật ký
                    "Không hoàn tác được lần thay media: \(String(describing: error), privacy: .public)")
            }
        }
        return true
    }
}

private let mediaReplaceLog = Logger(.media, "MediaReplace")

extension MediaRelinkText {
    /// Câu báo lỗi khi gắn lại hay thay tệp.
    static func message(for error: any Error) -> String {
        if let error = error as? MediaRelinkError { return error.message }
        if let error = error as? MediaCleanupError { return error.message }
        return UIText.s("Lỗi: %@", "\(error.localizedDescription)")
    }
}
